# Remote Freenet Tiny OpenStack Smoke

## Purpose
Test real Freenet installation on private-only tiny OpenStack VMs in
`CCR190024` and `TRA230023`.

This smoke gives direct Freenet fixture evidence. It does not prove brokerless
desired-state transport yet.

## Run
Read-only preflight:

```bash
PREFLIGHT_ONLY=1 scripts/remote-freenet-tiny-openstack-smoke.sh
```

Live smoke:

```bash
OPENSTACK_SMOKE_CONFIRM=live-freenet-tiny \
scripts/remote-freenet-tiny-openstack-smoke.sh
```

## Safety
- Defaults to `CCR190024` and `TRA230023`.
- Uses `m3.tiny`.
- Uses featured Ubuntu Minimal image
  `a29b47ac-6a01-4506-8751-367f6360f2f0`.
- Creates no floating IPs.
- Sends no OpenStack credentials to the VMs.
- Creates one server, one port, and one no-ingress security group per project.
- Uses the official Freenet Linux installer from
  https://freenet.org/install.sh.
- Records Freenet alpha caveats in the console log:
  auto-updates, diagnostic telemetry, and no sensitive use.
- Cleans owned servers, ports, and security groups by default.

## Evidence Gates
The harness waits for these console markers in each selected project:

- `JS2_FREENET_ALPHA_NOTES_DOCUMENTED`;
- `JS2_FREENET_BIN`;
- `JS2_FREENET_VERSION_OK`;
- `JS2_FREENET_SERVICE_OK`;
- `JS2_FREENET_SMOKE_PASS`.

It fails on `JS2_FREENET_SMOKE_FAIL`.

## Current State
Implemented:

- read-only OpenStack preflight for `CCR190024` and `TRA230023`;
- private-only `m3.tiny` VM creation;
- cloud-init Freenet install;
- user-service verification with system-service fallback;
- console-log marker polling;
- no-floating-IP check;
- default cleanup and read-back.

Passed live evidence:

- Read-only preflight passed for `CCR190024` and `TRA230023` with image
  `a29b47ac-6a01-4506-8751-367f6360f2f0`, flavor `m3.tiny`, CCR network
  `08d3f87b-0f7d-424f-92b3-f13fb61b06ae`, and TRA network
  `b1bca63f-e34b-47e5-bf96-565515f38326`.
- CCR server `9b57f21c-5427-45a1-b2e0-64009c71cb8a` and port
  `cef8e2a0-401e-4d2f-9522-dea30a13208a` installed Freenet and reached
  `JS2_FREENET_SMOKE_PASS`.
- TRA server `ee90f68b-2352-4290-898f-a12f1737b0a3` and port
  `6c2b354a-3dd1-4d31-b38b-0f6f3b87d486` installed Freenet and reached
  `JS2_FREENET_SMOKE_PASS`.
- Both VMs reported Freenet version `0.2.61 (cc209be8d069)` with build
  timestamp `2026-05-21T17:51:54Z`.
- Both VMs reported `JS2_FREENET_SERVICE_OK`.
- Floating IPs were `none`.
- Cleanup read-back found no resources with prefixes
  `js2-freenet-tiny-20260522152539-ccr` or
  `js2-freenet-tiny-20260522152539-tra`.

Track evidence in `docs/central-hub-remote-openstack-implementation-plan.md`
and GitLab work item #21.
