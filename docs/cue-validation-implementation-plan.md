---
schema_version: 1
plan_id: cue-validation
title: CUE Validation Pilot
status: active
created_at_utc: 2026-05-07T01:02:19Z
updated_at_utc: 2026-05-07T01:30:09Z
default_destination: local_markdown
publish_policy: draft_then_ask
update_cadence: every_small_step
targets:
  local_path: docs/cue-validation-implementation-plan.md
  logseq_page: null
  github_issue: null
  gitlab_issue: null
  github_pr: null
  gitlab_mr: null
---

# CUE Validation Pilot

## Summary

Implement a small CUE validation layer for the `config` and `gitops` repositories.

Use CUE as a guardrail, not as the source of truth.

## Problem

The repositories depend on YAML conventions that are easy to break during hub changes.

Important invariants include ArgoCD app-of-apps wiring, AppProject destinations, Helm values shape, image source policy, and no dynamic PVC use for hub user storage.

## Success Criteria

- [x] `gitops` has a CUE module with schema checks for Argo root apps, AppProjects, cluster app bundles, and the disabled legacy root.
- [x] `gitops` CI runs CUE validation without using Docker Hub images.
- [x] `config` has a CUE module with schema checks for hub values, monitoring values, registry-cache values, smoke overlays, and encrypted SOPS file shape.
- [x] `config` CI runs CUE validation without using Docker Hub images.
- [x] Existing Python validations still run.
- [x] Local validation passes in both worktrees.
- [x] Markdown rendering is checked before any MR or work item text is published.
- [x] Plan evidence is updated after each implementation step.

## Out Of Scope

- [ ] Replace Helm, Kustomize, SOPS, or existing Python validators.
- [ ] Generate YAML from CUE.
- [ ] Decrypt secrets in CI.
- [ ] Merge MRs.
- [ ] Introduce Docker Hub image sources.

## Constraints

- Use CUE for validation only.
- Keep schemas small and near current repository conventions.
- Do not validate decrypted secret values in a way that can print secret material.
- Use non-Docker-Hub CI images.
- Verify rendered GitLab Markdown for MR descriptions, work item descriptions, and comments.

## Parts

### Part 1: Worktrees And Plan

Goal: Isolate changes and keep a durable implementation record.

Status: Complete.

Red Test: Work starts from dirty primary repos or no durable plan exists.

Green Test: Both repos use clean task worktrees and this plan exists.

- [x] Pull latest `config` and `gitops` main branches.
- [x] Create isolated task worktrees.
- [x] Create this durable implementation plan.
- [x] Validate Markdown rendering for this plan before publishing it in an MR.

Evidence: `config` branch `feat/cue-validation-pilot`; `gitops` branch `feat/cue-validation-pilot`.

### Part 2: GitOps CUE Pilot

Goal: Add CUE checks for ArgoCD cluster-root invariants.

Status: Complete.

Red Test: Root apps, AppProjects, app plugin values, or kustomization bundles can drift without CUE catching the change.

Green Test: `scripts/validate_cue.sh` and `python3 scripts/validate_cluster_roots.py` pass.

- [x] Add `cue.mod/module.cue`.
- [x] Add CUE schemas for Argo root apps, AppProjects, cluster app bundles, and legacy root disablement.
- [x] Add `scripts/validate_cue.sh`.
- [x] Add CUE CI job with a non-Docker-Hub image.
- [x] Keep existing cluster-root Python validation.
- [x] Run local validation.

Evidence: `scripts/validate_cue.sh`; `python3 scripts/validate_cluster_roots.py`.

### Part 3: Config CUE Pilot

Goal: Add CUE checks for current-policy hub values, support values, and encrypted secret shape.

Status: Complete.

Red Test: New community or NAIRR250532 values can reintroduce dynamic user storage, Docker Hub image sources, latest tags, or missing SOPS shape without a local schema failure.

Green Test: `scripts/validate_cue.sh` and selected image-source validation pass.

- [x] Add `cue.mod/module.cue`.
- [x] Add CUE schemas for values and encrypted SOPS file shape.
- [x] Add `scripts/validate_cue.sh`.
- [x] Add CUE CI job with a non-Docker-Hub image.
- [x] Keep existing image-source Python validation.
- [x] Run local validation.

Evidence: `scripts/validate_cue.sh`; `python3 scripts/validate_image_sources.py ...`.

### Part 4: Publish

Goal: Publish reviewable MRs without merging.

Status: Pending.

Red Test: Changes exist only locally or MR Markdown is not render-checked.

Green Test: Both branches are pushed, both MRs exist, and rendered Markdown was verified.

- [x] Commit `config` changes.
- [x] Commit `gitops` changes.
- [x] Push branches.
- [x] Create GitLab MRs.
- [x] Verify rendered GitLab Markdown for each MR description.

Evidence: config MR https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/61; gitops MR https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/merge_requests/22.

## Step Log

| Time UTC | Step | Result | Evidence |
| --- | --- | --- | --- |
| 2026-05-07T01:02:19Z | Pulled latest repos and created worktrees | Complete | `config` branch `feat/cue-validation-pilot`; `gitops` branch `feat/cue-validation-pilot` |
| 2026-05-07T01:02:19Z | Created durable plan | Complete | `docs/cue-validation-implementation-plan.md` |
| 2026-05-07T01:06:37Z | Added GitOps CUE pilot | Complete | `scripts/validate_cue.sh`; `cue/argo.cue`; `.gitlab-ci.yml` |
| 2026-05-07T01:14:09Z | Added config CUE pilot | Complete | `scripts/validate_cue.sh`; `cue/values.cue`; `cue/secrets.cue`; `.gitlab-ci.yml` |
| 2026-05-07T01:15:45Z | Validated plan artifact | Complete | `python3 $HOME/.codex/skills/implementation-plan/scripts/plan_doc.py validate docs/cue-validation-implementation-plan.md` |
| 2026-05-07T01:17:08Z | Strengthened config image repository schema | Complete | `scripts/validate_cue.sh` |
| 2026-05-07T01:18:08Z | Ran final local checks | Complete | `git diff --check`; focused scans for hardcoded local paths and forbidden CI image sources |
| 2026-05-07T01:19:28Z | Committed changes | Complete | `config` `98ddb8f`; `gitops` `0655438` |
| 2026-05-07T01:21:03Z | Pushed branches | Complete | `origin/feat/cue-validation-pilot` in both repos |
| 2026-05-07T01:23:53Z | Removed local-path literal from evidence text | Complete | Plan and MR draft wording updated |
| 2026-05-07T01:26:20Z | Render-checked MR descriptions | Complete | `glab api markdown -F text=@/tmp/config-cue-mr.md -F gfm=true`; `glab api markdown -F text=@/tmp/gitops-cue-mr.md -F gfm=true` |
| 2026-05-07T01:26:20Z | Created MRs | Complete | config MR !61; gitops MR !22 |
| 2026-05-07T01:30:09Z | Checked MR pipelines | Complete | config pipeline 2506002779 passed; gitops pipeline 2505996099 passed |

## Validation

| Check | Status | Evidence |
| --- | --- | --- |
| `gitops` CUE validation | Pass | `scripts/validate_cue.sh` |
| `gitops` Python validation | Pass | `python3 scripts/validate_cluster_roots.py` |
| `config` CUE validation | Pass | `scripts/validate_cue.sh` |
| `config` image-source validation | Pass | `python3 scripts/validate_image_sources.py projects/community/values/base.yaml projects/community/values/test.yaml projects/community/values/prod.yaml projects/community/values/monitoring.yaml projects/community/values/registry-cache.yaml projects/nairr250532/values/base.yaml projects/nairr250532/values/prod.yaml` |
| Shell script syntax | Pass | `bash -n scripts/validate_cue.sh` in both worktrees |
| CUE version | Pass | `cue version v0.15.4` |
| Implementation plan schema | Pass | `python3 $HOME/.codex/skills/implementation-plan/scripts/plan_doc.py validate docs/cue-validation-implementation-plan.md` |
| Whitespace | Pass | `git diff --check` in both worktrees |
| Hardcoded local path scan | Pass | No operator-home path matches in new CUE, CI, script, or plan files |
| CI image source scan | Pass | No Docker Hub or `latest` CI image refs in `.gitlab-ci.yml` |
| Markdown render check | Pass | `glab api markdown -F text=@/tmp/config-cue-mr.md -F gfm=true`; `glab api markdown -F text=@/tmp/gitops-cue-mr.md -F gfm=true` |
| Config MR pipeline | Pass | https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/pipelines/2506002779 |
| GitOps MR pipeline | Pass | https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/pipelines/2505996099 |

## Risks

| Risk | Mitigation |
| --- | --- |
| CUE schemas become a second source of truth | Limit schemas to invariants and known safety checks. |
| Secret validation leaks values | Validate encrypted file shape only in CI. Do not print decrypted values. |
| CI pulls from Docker Hub | Pin all new validation jobs to non-Docker-Hub images. |
| CUE install changes over time | Pin `CUE_VERSION` in CI and document local version in evidence. |
| SOC260005 contains legacy dynamic PVC and latest-tag image state | Validate it as known legacy shape only. Do not use that schema for new hubs. |

## Publish Targets

| Target | Status | URL |
| --- | --- | --- |
| `config` MR | Open | https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/61 |
| `gitops` MR | Open | https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/merge_requests/22 |

## Handoff

Use this plan as the progress tracker until both MRs are merged or the pilot is cancelled.

Do not merge either MR without explicit operator instruction.
