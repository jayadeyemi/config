# Decision 0004: Next Remote OpenStack Control Path

## Status
Superseded (2026-06-02)

## Context
Two prototype paths have live evidence.

The central broker plus Iroh/pai-sho path reached the most complete notebook
behavior. It bootstrapped private Kairos/K3s infrastructure, reached K3s through
Iroh/pai-sho with no floating IPs, deployed JupyterHub, spawned a notebook Pod,
opened a browser path, opened a kernel WebSocket, executed code, and cleaned
resources.

The brokerless user-side agent path reached the first credential-boundary
proof. It denied unsigned, tampered, expired, replayed, project-mismatched, and
`no_floating_ip=false` desired state. It used signed desired state to create one
private Ubuntu Minimal VM in `TRA230023`, verified ownership tags, attached no
floating IP, deleted the server and port, and verified cleanup.

The operator then narrowed v1 scope: launch all pilot notebook servers in
`TRA230023` for now, without allocation membership checks.

## Decision
Do not continue the brokerless daemon path as the next v1 slice.

Use the Central Hub plus JupyterHub Outpost path for the pilot. Route all pilot
notebook spawns to one fixed `TRA230023` K3s backend. Do not perform allocation
membership checks in v1.

The `TRA230023` backend must:

- use direct K3s with JupyterHub Outpost;
- use `m3.medium` as the default node flavor;
- allow `m3.quad` only as the minimum fallback;
- reject flavors below `2` vCPU or `8192` MiB RAM;
- use fixed capacity and a max active remote notebook cap of `2`;
- provide at least `200 GiB` container image storage on K3s nodes;
- install CephFS CSI and bind a static Manila/CephFS home PVC;
- mount `/home/jovyan` through `subPath: {safe_username}`;
- create no dynamic user PVCs;
- keep OpenStack credentials, kubeconfigs, broker tokens, and Outpost keys out
  of user Pods.

## Rationale
The fixed `TRA230023` pilot removes project selection and membership checks from
v1. This reduces auth complexity and lets the team test the core notebook path,
K3s capacity, image pull storage, CephFS home persistence, user isolation,
cleanup, and repeatability.

The central Outpost path already has notebook-routing evidence. Brokerless
desired-state transport stays useful research, but it is not the next delivery
slice for this pilot.

## Implementation Notes
- Keep brokerless agent artifacts as research evidence.
- Update `scripts/remote-outpost-openstack-k3s-smoke.sh` to use `m3.medium` by
  default and reject undersized flavors.
- Treat CephFS home validation as a rollout gate.
- Keep remote spawning disabled until one-user persistence, two-user isolation,
  and cleanup repeatability pass in `TRA230023`.
- Extend the existing work item #21 outline instead of replacing it.

## Consequences
- v1 is easier to test and explain.
- v1 spends only `TRA230023` quota.
- v1 does not prove per-user allocation authorization.
- Autoscale remains out of scope until fixed-capacity pilot data exists.
- Brokerless desired-state transport work becomes future research.

## Related
- `docs/central-hub-remote-openstack-implementation-plan.md`
- `docs/remote-openstack-control-path-comparison.md`
- `docs/decisions/0002-central-hub-remote-openstack-introduction-path.md`
- `docs/decisions/0003-brokerless-user-agent-architecture.md`
- `docs/brokerless-openstack-agent-smoke.md`
- `docs/remote-kairos-pai-sho-jupyterhub-smoke.md`
- GitLab work item: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/work_items/21
- GitLab MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/95
