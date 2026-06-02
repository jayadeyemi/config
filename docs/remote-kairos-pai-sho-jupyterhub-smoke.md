# Remote Kairos Pai-Sho JupyterHub Smoke

## Purpose

Test the smallest no-floating-IP introduction path for Kairos and K3s on
Jetstream2 Ubuntu Minimal VMs.

The smoke uses `CCR190024` and `TRA230023` by default. It creates private-only
OpenStack resources, installs Kairos onto blank Cinder boot volumes from
Ubuntu helper VMs, boots final Kairos VMs, starts direct single-node K3s plus
`pai-sho`, and reaches the K3s API through Iroh public relays.

## Run

Read-only preflight:

```bash
PREFLIGHT_ONLY=1 scripts/remote-kairos-pai-sho-jupyterhub-smoke.sh
```

TRA K3s over pai-sho only:

```bash
OPENSTACK_SMOKE_CONFIRM=live-kairos-pai-sho \
TARGET_PROJECTS=tra \
RUN_JUPYTERHUB_SMOKE=0 \
scripts/remote-kairos-pai-sho-jupyterhub-smoke.sh
```

CCR and TRA K3s over pai-sho:

```bash
OPENSTACK_SMOKE_CONFIRM=live-kairos-pai-sho \
RUN_JUPYTERHUB_SMOKE=0 \
scripts/remote-kairos-pai-sho-jupyterhub-smoke.sh
```

Full TRA browser and notebook slice:

```bash
OPENSTACK_SMOKE_CONFIRM=live-kairos-pai-sho \
TARGET_PROJECTS=tra \
scripts/remote-kairos-pai-sho-jupyterhub-smoke.sh
```

## Safety

- Creates no floating IPs.
- Defaults to `CCR190024` for the fixture-side VM.
- Defaults to `TRA230023` for the ephemeral VM.
- Requires `OPENSTACK_SMOKE_CONFIRM=live-kairos-pai-sho` for mutation.
- Adds same-security-group ICMP and SSH ingress for private diagnostics.
- Emits smoke-only `pai-sho` tickets and kubeconfigs to OpenStack console logs.
- Uses one private-only artifact helper VM per selected project after Kairos
  boots. The helper connects to Kairos over the same security group and prints
  ticket, kubeconfig, and service diagnostics to helper console logs.
- Tags and names resources with `js2-kairos-pai-sho-$SMOKE_ID`.
- Cleans servers, volumes, security groups, keypairs, local tunnel processes,
  and local temp files by default.

## Current State

Implemented:

- OpenStack read-only preflight.
- Attached-volume Kairos installation from Ubuntu Minimal.
- UEFI/Q35 boot-volume metadata for blank Cinder Kairos volumes.
- Direct single-node K3s with per-project API ports.
- Remote `pai-sho` daemon installation from pinned `v0.2.2` release assets.
- Console-log extraction for smoke-only `pai-sho` tickets and kubeconfigs.
- Private artifact helper collection when final Kairos console output is not
  enough for ticket extraction or failure diagnostics.
- Local `pai-sho` tunnels to K3s API ports.
- Optional JupyterHub browser-path and kernel-WebSocket smoke through
  `kubectl port-forward`.

Passed live evidence:

- TRA-only `kubectl get nodes` through `pai-sho`.
- CCR and TRA parallel `kubectl get nodes` through `pai-sho`.
- TRA browser notebook behavior through `pai-sho` plus `kubectl port-forward`.

Track evidence in `docs/central-hub-remote-openstack-implementation-plan.md`
and GitLab issue #21.
