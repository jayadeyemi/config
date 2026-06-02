# Findings

## 2026-06-02

- Target worktree:
  `/home/exouser/dev/js2/hubs/worktrees/config-central-hub-remote-openstack-plan`.
- Branch: `docs/central-hub-remote-openstack-plan`.
- Worktree was clean before edits.
- Existing MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/95
- Existing work item: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/work_items/21
- Existing canonical plan:
  `docs/central-hub-remote-openstack-implementation-plan.md`.
- Existing ADR 0004 currently chooses brokerless user-agent daemon skeleton as
  next slice. New operator direction supersedes this for v1.
- Existing one-VM K3s smoke defaults to `OPENSTACK_FLAVOR=m3.small`; this must
  change because `m3.small` has only 6144 MiB RAM.
- Flavor facts from `openstack flavor list`:
  - `m3.tiny`: 1 vCPU, 3072 MiB RAM.
  - `m3.small`: 2 vCPU, 6144 MiB RAM.
  - `m3.quad`: 4 vCPU, 15360 MiB RAM.
  - `m3.medium`: 8 vCPU, 30720 MiB RAM.
- Existing Community static-home path uses static CephFS/Manila PV/PVC,
  `singleuser.storage.type: static`, and `subPath: {safe_username}`.
- Remote backend plan must install CephFS CSI on `TRA230023` K3s and bind a
  static home PVC before enabling users.


## Work Item 21 Integration

- Work item #21 already has a detailed outline with sections for threat model,
  authorization, broker skeleton, OpenStack preflight, bootstrap, validation,
  Outpost deployment, Central Hub integration, cleanup, observability,
  documentation, rollout gates, and validation.
- The implementation update extends that outline by adding the narrowed v1
  decision: fixed `TRA230023` backend, no allocation membership check, K3s with
  Outpost, static CephFS homes, flavor floor, image-storage floor, fixed
  capacity, and two-user isolation gates.

## 2026-06-02 current TRA230023 image inventory

- Old image `a29b47ac-6a01-4506-8751-367f6360f2f0` is not visible now.
- Current visible `Featured-Minimal-Ubuntu24` image is
  `9fd63017-112e-4b6c-8b9e-238892895199`.
- `m3.medium` is `8` vCPU and `30720` MiB RAM.
- `m3.quad` is `4` vCPU and `15360` MiB RAM.
- Volume quota can cover one `220 GiB` boot volume based on `1905/50000` GiB
  used and `29/500` volumes used.

## 2026-06-02 fixed-backend validation follow-up

- MR !102 fixed-backend validation passed only after smoke user home directories
  were manually pre-created as `1000:100` mode `700`.
- Fresh CephFS `subPath` directories were observed as `root:root` mode `755`.
- Next implementation must make ownership self-provisioning inside the remote
  notebook Pod lifecycle before a Community Hub remote profile is exposed.
