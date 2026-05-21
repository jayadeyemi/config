# Remote Kairos EdgeVPN JupyterHub Smoke

## Purpose

Test the smallest no-floating-IP path for Kairos and K3s on Jetstream2 Ubuntu
Minimal VMs.

The smoke uses `CCR190024` and `TRA230023` by default. It creates private-only
OpenStack resources, installs Kairos onto blank Cinder boot volumes from
Ubuntu helper VMs, boots final Kairos VMs, and then tries to reach K3s through
EdgeVPN.

## Run

Read-only preflight:

```bash
PREFLIGHT_ONLY=1 scripts/remote-kairos-edgevpn-jupyterhub-smoke.sh
```

K3s and EdgeVPN slice only:

```bash
OPENSTACK_SMOKE_CONFIRM=live-kairos-edgevpn \
RUN_JUPYTERHUB_SMOKE=0 \
scripts/remote-kairos-edgevpn-jupyterhub-smoke.sh
```

Full browser and notebook slice, after K3s and EdgeVPN pass:

```bash
OPENSTACK_SMOKE_CONFIRM=live-kairos-edgevpn \
scripts/remote-kairos-edgevpn-jupyterhub-smoke.sh
```

## Safety

- Creates no floating IPs.
- Defaults to `CCR190024` for the fixture-side VM.
- Defaults to `TRA230023` for the ephemeral VM.
- Requires `OPENSTACK_SMOKE_CONFIRM=live-kairos-edgevpn` for mutation.
- Tags and names resources with `js2-kairos-edgevpn-$SMOKE_ID`.
- Cleans servers, volumes, security groups, keypairs, local containers, and
  local temp files by default.
- Keeps EdgeVPN tokens in runtime temp files and OpenStack user-data only.

## Current State

Working:

- OpenStack preflight for both projects.
- Attached-volume Kairos installation from Ubuntu Minimal.
- UEFI/Q35 boot-volume metadata for blank Cinder Kairos volumes.
- Final Kairos VM boot.
- Private-network SSH into the Kairos VM.
- Kairos `edgevpn@kairos.service` starts.

Blocked:

- Kairos provider does not assign an EdgeVPN node IP in the current no-FIP
  layout.
- `k3s.service` stays inactive.
- Browser notebook behavior is not tested yet.

Evidence is tracked in
`docs/central-hub-remote-openstack-implementation-plan.md` and GitLab issue
#21.
