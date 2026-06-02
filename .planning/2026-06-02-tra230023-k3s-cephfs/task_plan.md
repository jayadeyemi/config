# TRA230023 K3s CephFS Plan

## Goal

Update the Central Hub remote OpenStack work so v1 launches all pilot notebook
servers into one fixed `TRA230023` K3s backend with static CephFS homes.

## Constraints

- Use existing MR branch `docs/central-hub-remote-openstack-plan`.
- Keep canonical implementation plan at `docs/central-hub-remote-openstack-implementation-plan.md`.
- Keep repo-local planning state in this `.planning/` directory.
- Do not add allocation membership checks in v1.
- Do not use `m3.tiny` or `m3.small` for notebook smoke.
- Preserve `/home/jovyan` persistence and per-user isolation through static CephFS PVC plus `subPath: {safe_username}`.
- No autoscale in v1.

## Phases

| Phase | Status | Goal |
| --- | --- | --- |
| 1 | complete | Initialize planning files and record current MR/worktree state |
| 2 | complete | Update canonical implementation plan for shared `TRA230023` K3s backend |
| 3 | complete | Supersede ADR 0004 with new TRA230023 direction |
| 4 | complete | Update K3s smoke script and docs for flavor policy |
| 5 | complete | Add CephFS home validation requirements |
| 6 | complete | Validate, commit, push, update MR !95, and comment on work item #21 |
| 7 | complete | Make fresh CephFS home subPath ownership self-provisioning |

## Errors Encountered

| Error | Attempt | Resolution |
| --- | --- | --- |
| Sandbox loopback failed with `bwrap: loopback: Failed RTM_NEWADDR: Operation not permitted` | Initial read-only `git`, `find`, and `date` checks | Re-ran read-only checks with approved escalation |

## Decisions

- Use `m3.medium` as default remote notebook node flavor.
- Use `m3.quad` as minimum fallback flavor.
- Reject flavors below `2 vCPU / 8192 MiB`.
- Keep max active remote notebooks at `2` for v1 until live capacity data changes it.
- Keep remote spawning disabled until CephFS CSI, static PV/PVC, persistence, and two-user isolation pass in `TRA230023`.

## Handoff

Next agent should read this file, `findings.md`, `progress.md`, and the
canonical implementation plan before editing.

## Current implementation status

- Storage and CephFS smoke gates are implemented.
- Validation passed.
- Commit `bbb6a4654c762487d574ded2cd1879531cc4a90b` was pushed to MR !95.
- MR !95 read-back verified the new SHA, reviewer `julianpistorius`, LLM
  disclosure, boot-volume text, preflight text, and cap follow-up text.
- Work item #21 note `3408992864` read-back verified the commit, preflight
  evidence, cap follow-up, and LLM disclosure.
- Production cap at `2` active remote notebooks remains a broker/profile config
  task because this MR has no production remote-spawn config surface yet.

## Current follow-up

- Implement KubeSpawner init-container ownership for fresh CephFS home subPaths.
- Validate with fresh smoke users and no manual pre-create/chown step.
- Expected ownership is `1000:100` mode `700` on `/home/jovyan`.

## Follow-up validation

- Fresh-user validation passed with users `remote-init-202606020714-a` and `remote-init-202606020714-b`.
- `OpenStack K3s smoke PASSED`.
- Postcheck verified both CephFS subPaths as `1000:100` mode `700`.
- Cleanup left no local Kind clusters and no remote smoke pods/services.
