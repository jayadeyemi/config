---
schema_version: 1
plan_id: image-tool-update-automation
title: Image Tool Update Automation
status: active
created_at_utc: 2026-05-19T01:46:10Z
updated_at_utc: 2026-05-19T02:13:39Z
default_destination: local_markdown
publish_policy: draft_then_ask
update_cadence: every_small_step
targets:
  local_path: docs/image-tool-update-automation-implementation-plan.md
  logseq_page: null
  github_issue: null
  gitlab_issue: null
  github_pr: null
  gitlab_mr: null
---

# Image Tool Update Automation

## Summary

Add daily Renovate checks to image repos so user-facing tools get reviewed
version-update MRs. Keep existing custom scripts for image digest propagation.

## Problem

Hub images pin some tools by hand and leave other user-facing tools floating.
This makes rebuilds less reproducible and lets tools drift without review.

## Success Criteria

- [x] Each image repo has a daily Renovate job that uses a non-Docker-Hub image.
- [x] Renovate extracts all explicit tool pins and Docker base images.
- [x] Floating user-facing Python tools are pinned.
- [x] Smoke tests compare installed tool versions to image metadata.
- [x] Existing custom digest-propagation scripts remain in place.
- [x] GitLab Markdown rendering is verified for MR text before review.

## Out Of Scope

- Automerge.
- Replacing existing `docker:27` and `docker:27-dind` CI images.
- Automating individual conda package updates.

## Constraints

- Do not use Docker Hub for new container image references.
- Do not merge any MR without explicit instruction.
- Use clean git worktrees based on latest `origin/main`.
- Keep GitLab schedules token-gated with masked variables.

## Parts

### Part 1: Config Plan Tracker

Goal: Create the durable implementation plan in `config`.

Status: Done

Red Test: No local plan file exists for image tool update automation.

Green Test: Plan file validates against required implementation-plan sections.

- [x] Create clean config worktree from `origin/main`.
- [x] Add this implementation plan.
- [ ] Update status after image repo changes.

Validation: `python3 /home/exouser/.codex/skills/implementation-plan/scripts/plan_doc.py validate docs/image-tool-update-automation-implementation-plan.md` passed.

### Part 2: Base Image Repo Automation

Goal: Add Renovate and metadata-backed smoke checks to `imgs`.

Status: Done

Red Test: `opencode` uses hardcoded npm install versions and `base-notebook:latest`.

Green Test: Renovate dry-run extracts OpenCode, just-bash, and Jupyter base images.

- [x] Pin `opencode` base image by tag and digest.
- [x] Pin `binder` base image by digest.
- [x] Move OpenCode npm versions to `ARG` pins.
- [x] Write tool-version metadata into the image.
- [x] Add Renovate CI and config.
- [x] Update smoke checks to read metadata.

Validation: `docker build --pull -t community-opencode-renovate:test opencode/`, `docker build --pull -t community-binder-renovate:test binder/`, metadata smoke, `scripts/test-opencode-starter-workspace.sh community-opencode-renovate:test`, Renovate validator, and local Renovate dry-run passed.

### Part 3: Downstream OpenCode Image Automation

Goal: Add Renovate-managed pins to downstream OpenCode images.

Status: Done

Red Test: `uv tool install` packages are floating.

Green Test: Renovate dry-run extracts npm, PyPI, GitHub release, and Docker pins.

- [x] Pin uv-installed tools in `opencode-devops-image`.
- [x] Pin uv-installed tools in `ai-unlocked-26-image`.
- [x] Add metadata-backed smoke checks.
- [x] Add Renovate CI and config to both repos.
- [x] Keep existing `OPENCODE_BASE_IMAGE` digest automation.

Validation: `docker build --pull -t opencode-devops-renovate:test .`, `scripts/smoke.sh opencode-devops-renovate:test`, `docker build --pull -t ai-unlocked-renovate:test .`, `scripts/smoke.sh ai-unlocked-renovate:test`, Renovate validators, and local Renovate dry-runs passed.

### Part 4: Marimo Image Automation

Goal: Add Renovate-managed pins to `marimo-image`.

Status: Done

Red Test: `openai` is floating and version checks duplicate literals.

Green Test: Renovate dry-run extracts Marimo, extension, OpenAI, skills, and base image pins.

- [x] Pin `openai`.
- [x] Add metadata-backed smoke checks.
- [x] Add Renovate CI and config.

Validation: `docker build --pull -t marimo-renovate:test .`, `scripts/smoke.sh marimo-renovate:test`, Renovate validator, and local Renovate dry-run passed.

### Part 5: Review Handoff

Goal: Push branches and open reviewable MRs without merging.

Status: Done

Red Test: Changes are local only.

Green Test: MRs exist, pipelines start, and rendered Markdown is verified.

- [x] Run local validation.
- [x] Commit and push branches.
- [x] Open image MRs.
- [x] Verify GitLab Markdown rendering for image MR descriptions.
- [x] Record image MR URLs.
- [x] Open config plan MR.
- [x] Record pipeline state.

Validation: Image and config MR descriptions rendered through GitLab Markdown API before MR creation. MR pipelines started.

## Step Log

- 2026-05-19T01:46:10Z: Fetched latest `origin/main` for config and image repos, then created clean worktrees.
- 2026-05-19T01:46:10Z: Created implementation plan tracker.
- 2026-05-19T01:49:23Z: Added `imgs` Renovate config, Renovate CI, pinned base images, version metadata, and smoke checks.
- 2026-05-19T01:51:39Z: Added Renovate config, Renovate CI, pinned uv tools, metadata fallback, and smoke checks for downstream OpenCode images.
- 2026-05-19T01:52:41Z: Added `marimo-image` Renovate config, Renovate CI, explicit OpenAI pin, base image tag+digest, version metadata, and smoke checks.
- 2026-05-19T02:03:29Z: Ran static checks, Renovate validators, local Renovate dry-runs, Docker builds, and image smoke checks.
- 2026-05-19T02:09:04Z: Pushed image branches and opened image MRs after GitLab Markdown render checks.
- 2026-05-19T02:10:45Z: Opened config plan MR and recorded running MR pipelines.
- 2026-05-19T02:13:39Z: Verified all MR pipelines reached `success`.

## Validation

- `git diff --check` passed in all changed repos.
- `renovate-config-validator renovate.json` passed in all image repos.
- Local Renovate dry-runs extracted expected Docker, npm, PyPI, and GitHub release pins.
- `docker build --pull` passed for `opencode`, `binder`, `opencode-devops`, `ai-unlocked-26`, and `marimo`.
- Existing smoke scripts passed for `opencode`, `opencode-devops`, `ai-unlocked-26`, and `marimo`.
- Added-line audit found no new Docker Hub image references.
- GitLab Markdown API returned non-empty HTML for all MR descriptions.

## Risks

- Renovate token scope can be too broad if implemented with a group token. Use per-repo masked variables.
- Tool major updates can break image startup. Keep major updates as separate MRs.
- Existing Docker Hub CI images remain technical debt. Do not expand their use in this work.

## Publish Targets

Local Markdown only unless the operator asks to publish elsewhere.

## Handoff

Implementation branches are separate per repo. Each MR must be reviewed and merged by a human.

- `imgs`: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/imgs/-/merge_requests/14
- `opencode-devops-image`: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/opencode-devops/-/merge_requests/7
- `ai-unlocked-26-image`: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/ai-unlocked-26/-/merge_requests/7
- `marimo-image`: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/marimo/-/merge_requests/2
- `config`: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/88

Pipeline state at 2026-05-19T02:13:39Z:

- `imgs`: success, https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/imgs/-/pipelines/2535779350
- `opencode-devops-image`: success, https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/opencode-devops/-/pipelines/2535779376
- `ai-unlocked-26-image`: success, https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/ai-unlocked-26/-/pipelines/2535779359
- `marimo-image`: success, https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/marimo/-/pipelines/2535779347
- `config`: success, https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/pipelines/2535782309

This final plan update starts one more config pipeline for the metadata-only commit.
