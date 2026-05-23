# Freenet fdev Website OpenStack Smoke

## Purpose

Test a lighter Freenet path than River.

The smoke creates two private-only Ubuntu Minimal VMs:

| Role | Project | Action |
|---|---|---|
| CCR | `CCR190024` | Install Freenet and `fdev`, publish a static website contract |
| TRA | `TRA230023` | Install Freenet and `fdev`, get the contract, fetch the website through local Freenet HTTP |

## What This Proves

- Freenet `0.2.61` can start on private-only JS2 VMs.
- The prebuilt `fdev` release binary runs without installing Rust or River.
- TRA can retrieve a contract that CCR published from another OpenStack project.
- The local Freenet web route can serve the published static website content.
- The test uses no floating IPs and sends no OpenStack credentials to VMs.

## What This Does Not Prove

- River invite acceptance.
- Brokerless desired-state exchange.
- JupyterHub single-user spawn.
- Browser notebook behavior.
- Production readiness for Freenet as control-plane transport.

## Current Result

The first live run on 2026-05-23 did not pass.

CCR published the website contract successfully. TRA connected to its local
Freenet node through `fdev query`, but all `fdev execute get` attempts returned
`Contract not found`.

TRA Freenet logs showed `GET relay: all peers exhausted`,
`RING_TRANSPORT_DESYNC`, zero ring connections, and failed outbound handshakes.

The run cleaned all owned CCR and TRA resources.

## Run

Read-only preflight:

```bash
PREFLIGHT_ONLY=1 scripts/remote-freenet-fdev-website-smoke.sh
```

Live smoke:

```bash
OPENSTACK_SMOKE_CONFIRM=live-freenet-fdev-website \
  scripts/remote-freenet-fdev-website-smoke.sh
```

Default flavor is `m3.quad`.

## Safety Controls

- The script creates no floating IPs.
- Each project gets one VM, one port, and one no-ingress security group.
- OpenStack application credentials stay local to the operator machine.
- Website signing key is disposable and exists only inside the CCR VM.
- The script tags and deletes resources by default.
- Cleanup uses OpenStack read-back for servers, ports, and security groups.

## Pass Markers

The script waits for these console markers:

- `JS2_FREENET_VERSION_OK`
- `JS2_FREENET_SERVICE_OK`
- `JS2_FDEV_VERSION_OK`
- `JS2_FDEV_QUERY_OK`
- `JS2_FREENET_WEBSITE_PUBLISH_SUBMITTED`
- `JS2_FDEV_GET_OK`
- `JS2_FDEV_HTTP_OK`
- `JS2_FREENET_FDEV_WEBSITE_PASS`

Final success prints:

```text
Freenet fdev website OpenStack smoke PASSED
```

## Failure Data

On failure, console diagnostics include:

- `fdev` command output tails.
- Freenet listening sockets.
- Freenet processes.
- `systemctl status freenet`.
- `journalctl -u freenet`.
- Freenet state log tails.

Use `KEEP_CCR_RESOURCES=1` or `KEEP_TRA_RESOURCES=1` only for manual diagnosis.
