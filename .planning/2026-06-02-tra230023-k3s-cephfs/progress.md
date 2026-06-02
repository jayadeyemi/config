# Progress

## 2026-06-02T01:59:31Z

- Started implementation of TRA230023 K3s/CephFS plan.
- Confirmed target worktree is clean on branch
  `docs/central-hub-remote-openstack-plan`.
- Confirmed no existing `task_plan.md`, `findings.md`, `progress.md`, or
  `.planning/` directory in target worktree.
- Created isolated planning files under
  `.planning/2026-06-02-tra230023-k3s-cephfs/`.

## 2026-06-02T02:07:00Z

- Confirmed work item #21 already contains the plan outline.
- Direction: extend that outline and canonical implementation plan instead of
  replacing them.
- First Python edit fallback failed with `SyntaxError: unterminated
  triple-quoted string literal`; no repo content changed by that attempt.
- Updated `scripts/remote-outpost-openstack-k3s-smoke.sh` default flavor to
  `m3.medium`.
- Added `MIN_FLAVOR_VCPUS=2` and `MIN_FLAVOR_RAM_MB=8192` validation.
- Updated `docs/remote-outpost-openstack-k3s-smoke.md` for `TRA230023`,
  `m3.medium`, `m3.quad` fallback, and the flavor floor.
- Superseded ADR 0004 to choose Central Hub -> `TRA230023` K3s/Outpost pilot
  instead of brokerless daemon as next v1 slice.

## 2026-06-02T02:12:00Z

- Updated canonical implementation plan frontmatter timestamp.
- Added v1 `TRA230023` success criteria and constraints.
- Replaced persistent-home out-of-scope language with fresh-home migration out
  of scope, because CephFS home continuity is now required.
- Added Part 6G for fixed `TRA230023` K3s backend and CephFS gate.
- Updated Part 2 and Part 8 so allocation/project selection is future work, not
  v1 behavior.

## 2026-06-02T02:16:00Z

- Checked `secrets/openstack/`; no `app-cred-tra230023-openrc.env` exists in
  repo.
- Replaced missing-secret command examples with commands that require a loaded
  `TRA230023` OpenRC environment.
- Updated handoff validation command to use the installed `.agents` skill path.

## 2026-06-02T02:18:00Z

Validation passed:

- `python3 /home/exouser/.agents/skills/implementation-plan/scripts/plan_doc.py validate docs/central-hub-remote-openstack-implementation-plan.md` -> `valid: true`.
- `git diff --check` -> pass.
- `bash -n scripts/remote-outpost-openstack-k3s-smoke.sh` -> pass.
- Static scan confirmed new smoke default `m3.medium` and min flavor settings.
- Static scan found `m3.small` only in historical evidence entries.

## 2026-06-02T02:21:00Z

- A direct `python3 -c` Step Log insert used shell double quotes, so Markdown
  backticks triggered shell command substitution and damaged the new Step Log
  entry.
- Repaired the damaged `2026-06-02T02:18:00Z` Step Log line with a quoted temp
  Python script.

## 2026-06-02T02:24:00Z

Final pre-commit validation:

- `plan_doc.py validate` -> `valid: true`.
- `git diff --check` -> pass.
- `bash -n scripts/remote-outpost-openstack-k3s-smoke.sh` -> pass.
- `python3 /home/exouser/.agents/skills/writing-style/scripts/check_writing_style.py --file docs/decisions/0004-next-remote-openstack-control-path.md` -> `warnings=0`.
- `codex-writing-style` wrapper failed because it points at missing
  `/home/exouser/.codex/skills/writing-style/scripts/check_writing_style.py`;
  direct `.agents` script path worked.

## 2026-06-02T03:57:57Z

- Confirmed current `TRA230023` OpenStack inventory with read-only checks.
- The old image `a29b47ac-6a01-4506-8751-367f6360f2f0` is no longer visible.
- Current `Featured-Minimal-Ubuntu24` image UUID is
  `9fd63017-112e-4b6c-8b9e-238892895199`.
- Added `OPENSTACK_BOOT_VOLUME_SIZE_GIB=220` and quota preflight for volume
  count plus volume GiB.
- Changed VM creation to use a delete-on-termination boot volume from the
  pinned image.
- Added remote K3s image-storage gate with `MIN_IMAGE_STORAGE_GIB=200`.
- Added optional `REQUIRE_CEPHFS_HOME=1` gate for CephFS CSI, a Bound static
  home PVC, no dynamic PVCs, `/home/jovyan` persistence after restart, and
  two-user isolation.
- Updated the operator smoke doc and canonical plan with the current image UUID
  and quota evidence.
- `bash -n scripts/remote-outpost-openstack-k3s-smoke.sh` passed.

## 2026-06-02T03:59:00Z

Validation passed:

- `PREFLIGHT_ONLY=1 OPENSTACK_SOURCE_CIDR=127.0.0.1/32 OPENSTACK_IMAGE_ID=9fd63017-112e-4b6c-8b9e-238892895199 OPENSTACK_NETWORK_ID=b1bca63f-e34b-47e5-bf96-565515f38326 scripts/remote-outpost-openstack-k3s-smoke.sh` -> pass.
- Output ended with `OpenStack K3s smoke preflight PASSED`.
- Nova still emitted known non-fatal flavor-access `403` for `m3.medium`.

## 2026-06-02T04:03:49Z

Remote update completed:

- Committed `remote-openstack: add TRA storage gates` as
  `bbb6a4654c762487d574ded2cd1879531cc4a90b`.
- Pushed branch `docs/central-hub-remote-openstack-plan` to MR !95.
- MR !95 read-back verified SHA `bbb6a4654c762487d574ded2cd1879531cc4a90b`,
  reviewer `julianpistorius`, LLM disclosure, boot-volume text, preflight
  text, and active-notebook-cap follow-up text.
- Work item #21 note `3408992864` was posted and read back.
- Commit statuses for `bbb6a4654c762487d574ded2cd1879531cc4a90b` were all
  `success`: `image_source_validation`, `community_hostname_hook_validation`,
  `cue_validation`, and `secret_detection`.

## 2026-06-02T07:14:27Z

- Started follow-up branch `feat/tra230023-home-init` from `origin/main`.
- Added KubeSpawner init-container ownership plan to the smoke harness.
- Updated smoke assertions to require `/home/jovyan` ownership `1000:100` and mode `700`.

## 2026-06-02T07:24:12Z

Validation passed:

- `bash -n scripts/remote-outpost-openstack-k3s-smoke.sh` -> pass.
- `plan_doc.py validate docs/central-hub-remote-openstack-implementation-plan.md` -> `valid: true`.
- `git diff --check` -> pass.
- Read-only OpenStack preflight -> `OpenStack K3s smoke preflight PASSED`.
- Live existing-backend smoke with fresh users -> `OpenStack K3s smoke PASSED`.
- Postcheck verified `remote-init-202606020714-a` and `remote-init-202606020714-b` as `1000:100 700`.
- Cleanup verified no Kind clusters and only PVC `tra230023-jhub-user-homes` remained in `outpost`.

## 2026-06-02T08:45:00Z

- Started stacked branch `feat/tra230023-durable-outpost` from `feat/tra230023-home-init`.
- Added durable `TRA230023` Outpost values, SOPS-managed Outpost secrets, and durable-mode smoke support.
- Durable Outpost values restrict image overrides to the previously proven minimal, DevOps, and Marimo images.
- Durable Outpost values set Outpost flavor `minimal` to max `2` active remote notebooks.

## 2026-06-02T08:58:00Z

Validation passed:

- Durable Outpost release `tra230023-jupyterhub-outpost` deployed to remote namespace `outpost` and reached revision `2`.
- First durable smoke attempt failed with Outpost HTTP `419` because `allow_override` denied OutpostSpawner-managed routing keys.
- Updated durable Outpost `SAFE_MISC_KEYS` for routing keys sent by OutpostSpawner.
- Minimal durable smoke passed with users `remote-durable-202606020841-a` and `remote-durable-202606020841-b`.
- DevOps durable smoke passed with users `remote-durable-devops-202606020845-a` and `remote-durable-devops-202606020845-b`.
- Marimo durable smoke passed with users `remote-durable-marimo-202606020849-a` and `remote-durable-marimo-202606020849-b`.
- Disallowed image probe passed with `EXPECT_SPAWN_FAILURE=1` and denied image `quay.io/jupyter/base-notebook:latest`.
- Postcheck verified all six durable-smoke home directories as `1000:100 700`.
- Cleanup verified no Kind clusters and remote `outpost` retained only durable Outpost pod/services plus the static home PVC.
