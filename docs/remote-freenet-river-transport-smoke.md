# Remote Freenet River Transport Smoke

## Purpose
Test a real desired-state and result exchange over River on Freenet between
private-only OpenStack VMs in `CCR190024` and `TRA230023`.

This smoke proves transport behavior beyond Freenet install and service start.
It does not prove K3s, Outpost, JupyterHub, or browser notebook behavior.

## Source Basis
- Freenet quickstart documents the Linux installer, alpha caveats, River, and
  `riverctl invite accept <code>`.
- River `riverctl` README documents `cargo install riverctl`, room creation,
  invite creation, message send/list, and JSON output for scripting.
- The awesome-iroh DevTools list includes `iroh-ssh` and `pai-sho`; use them
  only if console-driven evidence is insufficient for debugging.

## Run
Read-only preflight:

```bash
PREFLIGHT_ONLY=1 scripts/remote-freenet-river-transport-smoke.sh
```

Live smoke:

```bash
OPENSTACK_SMOKE_CONFIRM=live-freenet-river \
scripts/remote-freenet-river-transport-smoke.sh
```

## Safety
- Defaults to `CCR190024` and `TRA230023`.
- Uses `m3.medium` by default to keep `riverctl` build and Freenet startup time
  bounded. `m3.quad` is also available in both projects when a 4-vCPU run is
  preferred.
- Uses featured Ubuntu Minimal image
  `a29b47ac-6a01-4506-8751-367f6360f2f0`.
- Creates no floating IPs.
- Sends no OpenStack credentials to the VMs.
- Creates one server, one port, and one no-ingress security group per project.
- Passes the disposable River invite out of band through the CCR console log and
  TRA cloud-init user-data.
- Cleans owned servers, ports, and security groups by default.

## Evidence Gates
The harness waits for these markers:

- `JS2_RIVER_INVITE_READY` on CCR.
- `JS2_RIVER_DESIRED_STATE_SENT` on TRA.
- `JS2_RIVER_DESIRED_STATE_RECEIVED` on CCR.
- `JS2_RIVER_RESULT_SENT` on CCR.
- `JS2_RIVER_RESULT_RECEIVED` on TRA.
- `JS2_FREENET_RIVER_TRANSPORT_PASS` on both VMs.

It fails on `JS2_FREENET_RIVER_TRANSPORT_FAIL`.

## Current State
Implemented:

- read-only OpenStack preflight for `CCR190024` and `TRA230023`;
- private-only VM creation with no floating IPs;
- Freenet install and service verification;
- current stable Rust install through `rustup`;
- `riverctl` install through `cargo install riverctl`;
- manual `freenet network` fallback as user `ubuntu` when cloud-init cannot
  restart the user service;
- bounded retry for TRA invite acceptance to allow Freenet/River propagation;
- CCR room republish after invite creation and during desired-state wait;
- explicit failure context for River WebSocket, invite accept, and message-list
  failures;
- River room creation on CCR;
- disposable River invite handoff by console log and cloud-init;
- desired-state JSON message from TRA to CCR;
- result JSON message from CCR to TRA;
- default cleanup and read-back.

Pending live evidence:

- read-only preflight passed for `CCR190024` and `TRA230023` with image
  `a29b47ac-6a01-4506-8751-367f6360f2f0`, flavor `m3.tiny`, CCR network
  `08d3f87b-0f7d-424f-92b3-f13fb61b06ae`, and TRA network
  `b1bca63f-e34b-47e5-bf96-565515f38326`;
- first live attempt failed before River room creation because Ubuntu 24.04 apt
  Cargo `1.75.0` cannot build current `riverctl`; cleanup removed the CCR
  server, port, and security group, and TRA resources were not created;
- second live attempt failed before River install because Freenet user-service
  restart returned permission denied and system-service install refused direct
  root execution; cleanup removed the CCR server, port, and security group, and
  TRA resources were not created;
- third live attempt installed and started `freenet.service`, but the harness
  process check raced service readiness and failed before River install; cleanup
  removed the CCR server, port, and security group, and TRA resources were not
  created;
- fourth live attempt installed Freenet `0.2.61`, Rust `1.95.0`, Cargo
  `1.95.0`, and `riverctl 0.1.62`, but `riverctl debug websocket` failed with
  `Connection refused`; cleanup removed the CCR server, port, and security
  group, and TRA resources were not created;
- diagnostic live attempt showed `freenet.service` restart loops and
  `Permission denied` in `/home/ubuntu/.local/state/freenet/freenet.error.log`;
  cleanup removed the CCR server, port, and security group, and TRA resources
  were not created;
- an interrupted retry on `m3.tiny` created CCR server
  `f637018f-ea99-405d-a797-15c574d53f03` and CCR port
  `64cfc5e2-e5c9-4ae8-87e4-d28308504538`; the cleanup trap removed both, and
  read-back found zero matching CCR/TRA servers, ports, and security groups;
- `m3.medium` is now the default live-smoke flavor;
- `m3.medium` live attempt created private-only CCR and TRA servers, completed
  CCR room and invite creation, and built `riverctl` on TRA in `44.50s`, but
  failed before desired-state send; cleanup read-back found zero matching
  CCR/TRA servers, ports, and security groups;
- the next retry adds bounded TRA invite acceptance retries and prints the exact
  failure marker before long diagnostic tails;
- invite-accept retry attempt reached `JS2_RIVER_WEBSOCKET_OK`, then failed with
  `invite_accept_failed` after `60` retries; Freenet logs showed repeated
  `GET relay: all peers exhausted`, `NotFound`, and `RING_TRANSPORT_DESYNC`;
- the next retry runs `riverctl room republish` on CCR after invite creation and
  every minute while CCR waits for desired-state;
- republish-enabled live attempt still failed with `invite_accept_failed` after
  `60` retries. Evidence showed `JS2_RIVER_WEBSOCKET_OK`,
  repeated `JS2_RIVER_ROOM_REPUBLISH_OK`, and repeated Freenet `NotFound` plus
  `RING_TRANSPORT_DESYNC`;
- larger instances do not solve the Freenet/River transport blocker;
- live private-only River desired-state/result exchange;
- cleanup read-back after live run;
- optional no-FIP SSH debug path with `iroh-ssh`, `pai-sho`, or fowl if console
  logs are not enough.
