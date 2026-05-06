---
schema_version: 1
plan_id: community-hub-static-homes
title: Community Hub Static Homes
status: done
created_at_utc: 2026-05-06T22:11:52Z
updated_at_utc: 2026-05-06T22:36:31Z
default_destination: local_markdown
publish_policy: draft_then_ask
update_cadence: every_small_step
targets:
  local_path: docs/community-hub-static-homes-implementation-plan.md
  logseq_page: null
  github_issue: null
  gitlab_issue: null
  github_pr: null
  gitlab_mr: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/58
---

# Community Hub Static Homes

## Summary

Implement the next Community Hub storage tranche for `hub-test`: static
CephFS/Manila-backed POSIX home directories plus object scratch/export
documentation. Do not use dynamic per-user PVCs.

## Problem

Object storage is useful for scratch, export, VM interchange, and backups, but
it is not a safe transparent replacement for notebook home directories. Before
this tranche, the live `hub-test` smoke had no persistent user home and the live
cluster did not have CephFS CSI installed.

## Success Criteria

- [x] A Helm-only `hub-test` overlay configures static shared-home storage.
- [x] The overlay uses `singleuser.storage.type: static`.
- [x] The overlay uses PVC `community-jhub-user-homes`.
- [x] The overlay mounts only the KubeSpawner `{safe_username}` subPath.
- [x] A user-facing storage README is copied into `/home/jovyan`.
- [x] CephFS CSI driver values are pinned and use no Docker Hub images.
- [x] Storage templates and runbook steps document the Manila/CephFS path.
- [x] Real Manila share, CephX secret, PV, and PVC exist in the live cluster.
- [x] `hub-test` is upgraded with static homes.
- [x] Two-user isolation and persistence tests pass.

## Out Of Scope

- GitOps-managed JupyterHub app.
- Dynamic per-user PVCs.
- Object storage as authoritative `/home/jovyan`.
- Registry-cache adoption as a node runtime mirror.
- Durable Prometheus/Grafana storage.

## Constraints

- Do not use Docker Hub image sources.
- Do not commit plaintext OpenStack, CephX, kubeconfig, or object-store secrets.
- Use direct Helm for `hub-test` until storage is stable.
- Verify rendered Markdown before posting MR/work-item text.
- Stop before live storage adoption if the CSI driver or Manila path cannot bind
  a static RWX PVC.

## Parts

### Part 1: Local Config Scaffold

Goal: Add renderable config for static shared homes without live mutation.

Status: done

Red Test: `hub-test` values currently set `singleuser.storage.type: none`.

Green Test: Helm render shows `singleuser.storage.type: static` in the Hub
ConfigMap and no dynamic user PVC template.

- [x] Add `projects/community/values/test-static-homes.yaml`.
- [x] Add a user-facing storage README through `singleuser.extraFiles`.
- [x] Add `projects/community/values/ceph-csi-cephfs.yaml`.
- [x] Add `projects/community/storage/ceph/` docs and templates.
- [x] Render JupyterHub and Ceph CSI manifests.
- [x] Run image-source validation on rendered manifests.

Validation/Evidence:

- JupyterHub render passed with only PVC `hub-db-dir`.
- Rendered values set `singleuser.storage.type: static`.
- Rendered values set static PVC `community-jhub-user-homes`.
- Rendered values set static subPath `{safe_username}`.
- Ceph CSI render passed and used `quay.io` plus `registry.k8s.io` images.

### Part 2: Live Storage Bootstrap

Goal: Create and bind a static RWX CephFS home PVC for `jhub-test`.

Status: done

Red Test: Live cluster has only Cinder CSI and only `jhub-test/hub-db-dir` PVC.

Green Test: `jhub-test/community-jhub-user-homes` is `Bound` to a static
CephFS PV and `cephfs.csi.ceph.com` exists.

- [x] Confirm Manila share type `cephfsnativetype` exists.
- [x] Confirm live cluster lacks CephFS CSI.
- [x] Confirm no existing Manila share is available.
- [x] Create Manila share `community-jhub-user-homes`.
- [x] Create CephX access rule for the share.
- [x] Populate real Ceph config, encrypted secret, PV, and PVC.
- [x] Install CephFS CSI driver with pinned Helm chart.
- [x] Apply static PV/PVC manifests.

Validation/Evidence:

- `openstack share type list` showed `cephfsnativetype`.
- `openstack share create CEPHFS 400 --name community-jhub-user-homes --share-type cephfsnativetype --wait` created share `ce32b9ba-1925-47ea-b51a-64f119d49f2c`.
- CephX access rule `e0d44777-cf3b-44cc-b4dd-12483949325b` is active.
- `helm upgrade --install community-ceph-csi-cephfs ... --version 3.16.2` deployed revision `1`.
- `kubectl get csidriver cephfs.csi.ceph.com` passed.
- `kubectl -n jhub-test get pvc community-jhub-user-homes` showed `Bound`.

### Part 3: Hub Smoke

Goal: Prove static homes work before GitOps adoption.

Status: done

Red Test: User server restart loses files when `singleuser.storage.type: none`.

Green Test: Files persist after restart, notebook operations pass, and user A
cannot access user B's home.

- [x] Upgrade `community-jhub-test` with `test-static-homes.yaml`.
- [x] Spawn two Dummy-auth users for isolation tests.
- [x] Verify write/read/restart persistence.
- [x] Verify notebook save, rename, delete, checkpoint, and reopen.
- [x] Verify user A cannot list or read user B's home.
- [x] Verify object scratch/export docs are present in the home README.

Validation/Evidence:

- Helm release `community-jhub-test` is deployed at revision `5`.
- `alice` and `bob` user pods mounted PVC `community-jhub-user-homes` with
  subPaths `alice` and `bob`.
- File, notebook rename/checkpoint, and SQLite write tests passed.
- `alice` pod restart preserved `owner.txt`, notebook files, checkpoint, and
  SQLite row.
- Temporary smoke user pods were deleted after validation.

## Step Log

- 2026-05-06T22:11:52Z | Created static-home implementation plan and local storage scaffold. | status=active | evidence=docs/community-hub-static-homes-implementation-plan.md; projects/community/values/test-static-homes.yaml; projects/community/storage/ceph/README.md
- 2026-05-06T22:11:52Z | Ran live discovery and found Manila share type exists, no shares exist, and live cluster has only Cinder CSI. | status=blocked | evidence=openstack share type list; openstack share list -f yaml; kubectl get storageclass
- 2026-05-06T22:15:21Z | Rendered JupyterHub static-home overlay and Ceph CSI chart; image-source validation passed for both. | status=active | evidence=helm template; scripts/validate_image_sources.py
- 2026-05-06T22:19:16Z | Created Manila share and CephX access rule, then generated real CephFS ConfigMap, PV, PVC, and encrypted Secret. | status=active | evidence=share ce32b9ba-1925-47ea-b51a-64f119d49f2c; access e0d44777-cf3b-44cc-b4dd-12483949325b
- 2026-05-06T22:20:58Z | Installed CephFS CSI driver into the live cluster. | status=active | evidence=helm release community-ceph-csi-cephfs revision 1; CSIDriver cephfs.csi.ceph.com
- 2026-05-06T22:21:42Z | Applied encrypted CephX Secret, static PV, and static PVC; PVC bound in namespace jhub-test. | status=active | evidence=kubectl -n jhub-test get pvc community-jhub-user-homes -> Bound
- 2026-05-06T22:23:39Z | Upgraded hub-test with static-home overlay and two Dummy-auth smoke users. | status=active | evidence=helm release community-jhub-test revision 5
- 2026-05-06T22:29:36Z | Completed live two-user storage smoke and cleaned up test user pods. | status=done | evidence=alice/bob subPath mounts; persistence_ok; final pods omit jupyter-alice and jupyter-bob
- 2026-05-06T22:36:31Z | Opened GitLab MR after rendering the MR description through GitLab Markdown API. | status=done | evidence=https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/58

## Validation

Passed:

```bash
helm template community-jhub-test jupyterhub/jupyterhub --version 4.3.4 \
  --namespace jhub-test \
  --values projects/community/values/base.yaml \
  --values projects/community/values/test.yaml \
  --values projects/community/values/test-helm-smoke.yaml \
  --values projects/community/values/test-helm-tls-smoke.yaml \
  --values projects/community/values/test-static-homes.yaml \
  --values "$tmpdir/test-secret.yaml"

helm template community-ceph-csi-cephfs ceph-csi/ceph-csi-cephfs \
  --version 3.16.2 \
  --namespace ceph-csi-cephfs \
  --values projects/community/values/ceph-csi-cephfs.yaml

python3 scripts/validate_image_sources.py <rendered-jupyterhub.yaml>
python3 scripts/validate_image_sources.py <rendered-ceph-csi.yaml>
```

Observed:

- JupyterHub render PVCs: `hub-db-dir` only.
- JupyterHub rendered static storage: `community-jhub-user-homes` with
  subPath `{safe_username}`.
- Ceph CSI render: `16` resources, `6` unique images, no Docker Hub images.
- `plan_doc.py validate docs/community-hub-static-homes-implementation-plan.md`
  returned `valid: true`.
- `curl https://hub-test.jetstream-cloud.org/hub/login` returned `200`.
- `kubectl -n jhub-test get pvc community-jhub-user-homes` returned `Bound`.
- `kubectl -n jhub-test exec jupyter-alice -- ...` returned
  `persistence_ok` after pod restart.

## Risks

- Live share consumes `400Gi` of Manila quota.
- `{safe_username}` must be re-validated with the final ACCESS/CILogon username.
- A shared filesystem root mount would break user isolation.
- Same home across test and prod can cause application-level concurrent-edit
  issues if both environments are active for the same user.

## Publish Targets

- Local Markdown is canonical.
- GitLab MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/58
- Work item update should be drafted from `Summary`, `Success Criteria`,
  `Validation`, and `Risks` after operator review.

## Handoff

Static homes are live in `hub-test`. Next agent should review this MR, then
re-run the smoke after the ACCESS/CILogon branch lands so the final username
claim is validated against the `{safe_username}` home path.
