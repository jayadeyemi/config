---
schema_version: 1
plan_id: opencode-image-test-hardening
title: Robust OpenCode Image Tests And Clean Admin Retest
status: done
created_at_utc: 2026-05-11T23:30:34Z
updated_at_utc: 2026-05-14T03:06:15Z
default_destination: local_markdown
publish_policy: draft_then_ask
update_cadence: every_small_step
targets:
  local_path: docs/opencode-image-test-hardening-implementation-plan.md
  logseq_page: null
  github_issue: null
  gitlab_issue: null
  github_pr: null
  gitlab_mr: jetstream-cloud/jetstream2/eot/hubs/config!68
---

# Robust OpenCode Image Tests And Clean Admin Retest

## Summary

Harden OpenCode image tests across the image and hub-test config paths. The
image CI must catch nbgitpuller clone-path, skills, ghostty, and URL-shape
regressions. The config validation must catch broken hub-test OpenCode profile
values before Helm deployment. The live admin home retest must start from a
clean persistent home.

## Problem

The previous temporary hub-test test found two gaps. A Helm `--set` update
collapsed `singleuser.profileList[0]` and caused Hub spawn `500` errors. The
nbgitpuller URL used a repository path ending in `.git`, which cloned into
`/home/jovyan/imgs.git` instead of `/home/jovyan/imgs`.

## Success Criteria

- Image CI fails if nbgitpuller creates `/home/jovyan/imgs.git`.
- Image CI asserts the canonical clone path is `/home/jovyan/imgs`.
- Image CI still verifies portable skills, `opencode debug skill`, ghostty
  websocket, tmux session, and tmux cwd.
- OpenCode README examples use the no-`.git` repository URL.
- Config CUE validation fails if hub-test OpenCode profile loses required
  profile fields.
- Config CUE validation fails if OpenCode image is not digest-pinned.
- Config CUE validation fails if OpenCode nbgitpuller URL uses `.git`,
  feature branch, wrong `targetPath`, or wrong `urlpath`.
- Config CUE validation fails if stale `OPENCODE_AUTOSTART` or
  `OPENCODE_WORKDIR` is present.
- Admin home can be cleaned and retested from empty persistent storage.

## Out Of Scope

- New live Hub API smoke script.
- New CI Kubernetes credentials.
- New image registry or BinderHub behavior.
- Merging config MR !68.

## Constraints

- Do not print tokens or decrypted secrets.
- Do not apply repo config changes to live Helm in this tranche.
- Use full values files for future temporary Helm updates; avoid Helm `--set`
  against `singleuser.profileList`.
- Treat admin home cleanup as destructive operator-approved work.

## Parts

### Part 1: Harden image nbgitpuller smoke

Goal: Catch clone-path and URL-shape regressions in `imgs` CI.

Status: done

Red Test: Image CI can pass while `repo=.../imgs.git` creates
`/home/jovyan/imgs.git`.

Green Test: Image CI strips `.git`, clones to `/home/jovyan/imgs`, and fails if
`/home/jovyan/imgs.git` exists.

- [x] Normalize `PULL_REPO_URL` by removing trailing `.git`.
- [x] Assert smoke URL uses `targetPath=imgs`.
- [x] Assert smoke URL uses `urlpath=opencode/?targetPath=imgs`.
- [x] Use `targetPath` for `/git-pull/api`.
- [x] Assert `/home/jovyan/imgs/.git` exists.
- [x] Assert `/home/jovyan/imgs.git` does not exist.
- [x] Run local Docker image smoke.

Evidence: Docker build passed. Default smoke passed. Hardened nbgitpuller smoke
passed with `/home/jovyan/imgs/.git` present and `/home/jovyan/imgs.git`
absent.

### Part 2: Update image nbgitpuller docs

Goal: Make documented OpenCode nbgitpuller links match tested behavior.

Status: done

Red Test: `opencode/README.md` examples contain `imgs.git` for nbgitpuller.

Green Test: Examples use `imgs` and document why `.git` is avoided.

- [x] Change shareable Hub link example to no `.git`.
- [x] Change `singleuser.defaultUrl` example to no `.git`.
- [x] Document that `.git` can create `/home/jovyan/imgs.git`.

Evidence: `opencode/README.md` now uses the no-`.git` repo URL and documents
the clone-path risk.

### Part 3: Harden config validation

Goal: Catch broken hub-test OpenCode profile values before deploy.

Status: done

Red Test: Current values with old digest, `.git` URL, feature branch, and stale
OpenCode env vars fail the new CUE check.

Green Test: Updated values pass `scripts/validate_cue.sh`.

- [x] Add `#CommunityTestValues` CUE schema.
- [x] Require top-level profile `display_name`.
- [x] Require OpenCode choice `display_name`.
- [x] Require digest-pinned OpenCode image.
- [x] Require no-`.git` `default_url` with `branch=main`.
- [x] Require `targetPath=imgs`.
- [x] Require `urlpath=opencode%2F%3FtargetPath%3Dimgs`.
- [x] Require `community-profile: opencode`.
- [x] Disallow `OPENCODE_AUTOSTART`.
- [x] Disallow `OPENCODE_WORKDIR`.
- [x] Run CUE validation.

Evidence: `scripts/validate_cue.sh` passed.

### Part 4: Update hub-test config values and docs

Goal: Make config MR !68 ready for post-imgs-MR merge deployment.

Status: done

Red Test: `projects/community/values/test.yaml` still points to old digest,
feature branch, `.git` URL, and stale env vars.

Green Test: Values use the new digest, `branch=main`, no-`.git` repo URL, and
no stale env vars.

- [x] Pin OpenCode image digest to
  `sha256:82341d89fb3185eb1e23fcffc280376e7e017f7ed8addb39433f528fac22e911`.
- [x] Change nbgitpuller branch to `main`.
- [x] Change repo URL to no `.git`.
- [x] Set encoded OpenCode `urlpath`.
- [x] Remove stale `OPENCODE_AUTOSTART`.
- [x] Remove stale `OPENCODE_WORKDIR`.
- [x] Update Community README OpenCode profile section.
- [x] Render hub-test Helm values.

Evidence: Helm rendered `32` docs with the full hub-test overlay stack and
`scripts/validate_image_sources.py` passed on the render.

### Part 5: Clean admin home and live retest

Goal: Retest hub-test with an empty `admin` persistent home.

Status: done

Red Test: `admin` home contains old `/home/jovyan/imgs.git`, old clones, and
runtime state.

Green Test: After cleanup and respawn, nbgitpuller creates only
`/home/jovyan/imgs`, OpenCode sees the skill, and ghostty runs.

- [x] Stop `admin` server through Hub API.
- [x] Wait for `jupyter-admin` pod deletion.
- [x] Run one-shot cleanup pod mounting PVC `community-jhub-user-homes` with
  `subPath: admin`.
- [x] Delete all top-level contents under `/home/jovyan` in that cleanup pod.
- [x] Delete cleanup pod.
- [x] Spawn OpenCode profile.
- [x] Test OpenCode nbgitpuller behavior.
- [x] Test JupyterLab nbgitpuller URL shape through saved operator link.
- [x] Verify no `/home/jovyan/imgs.git` exists.

Evidence: Clean-home smoke passed. OpenCode pod used the expected digest and
`community-profile=opencode`; in-pod nbgitpuller API returned `200`; repo
created at `/home/jovyan/imgs`; `/home/jovyan/imgs.git` absent; skill discovery
passed; ghostty-web process was running. Admin server was then stopped and
admin home cleaned again with `home_entries_after=0`.

## Step Log

- 2026-05-11T23:30:34Z | Created plan and started implementation. | status=active | evidence=plan file created
- 2026-05-11T23:40:14Z | Completed image CI hardening, config CUE validation, config value updates, Docker smoke, Helm render, clean-admin live smoke, and final admin home cleanup. | status=done | evidence=Docker smoke passed; CUE passed; Helm render passed; live clean-home smoke passed; final cleanup `home_entries_after=0`
- 2026-05-14T03:03:46Z | Rebasing config MR !68 after imgs !7 and !8 merged; refreshed hub-test OpenCode digest to the image published by imgs main pipeline 2523955813. | status=done | evidence=imgs pipeline 2523955813 passed; `opencode:latest` digest `sha256:82341d89fb3185eb1e23fcffc280376e7e017f7ed8addb39433f528fac22e911`
- 2026-05-14T03:06:15Z | Validated rebased config MR !68 against current `origin/main`. | status=done | evidence=plan doc valid; CUE passed; values image-source validation passed; pinned digest exists; Helm render produced 32 docs; rendered image-source validation passed; `git diff --check` passed

## Validation

Planned commands:

```bash
python3 /home/exouser/.codex/skills/implementation-plan/scripts/plan_doc.py validate docs/opencode-image-test-hardening-implementation-plan.md
scripts/validate_cue.sh
python3 scripts/validate_image_sources.py projects/community/values/test.yaml
python3 -c 'import yaml; yaml.safe_load(open(".gitlab/opencode-image.yml", encoding="utf-8")); print("yaml OK")'
docker build --platform linux/amd64 -t opencode:test-hardening opencode/
```

Completed validation:

- `python3 /home/exouser/.codex/skills/implementation-plan/scripts/plan_doc.py validate docs/opencode-image-test-hardening-implementation-plan.md` passed.
- `scripts/validate_cue.sh` passed.
- `python3 scripts/validate_image_sources.py projects/community/values/test.yaml` passed.
- Hub-test Helm render with base, test, smoke, TLS smoke, static-home, and decrypted temp secret overlays rendered `32` docs.
- `python3 scripts/validate_image_sources.py "$tmpdir/render.yaml"` passed.
- `python3 -c 'import yaml; yaml.safe_load(open(".gitlab/opencode-image.yml", encoding="utf-8")); print("yaml OK")'` passed.
- `git diff --check` passed in both worktrees.
- `docker build --platform linux/amd64 -t opencode:test-hardening opencode/` passed.
- Default OpenCode Docker smoke passed.
- Hardened nbgitpuller Docker smoke passed.
- Live clean-admin smoke passed.
- Final admin home cleanup returned `home_entries_after=0`.
- Rebase refresh validation on 2026-05-14 passed: plan doc validation, `scripts/validate_cue.sh`, `python3 scripts/validate_image_sources.py projects/community/values/test.yaml`, pinned digest manifest inspect, Helm render with rendered image-source validation, and `git diff --check`.

## Risks

- The digest points at imgs main commit `9cb5869`, produced after imgs !7 and
  !8 merged. If the image is rebuilt again before config !68 merges, refresh
  the digest and rerun validation.
- Full admin home cleanup removes dotfiles and runtime state. Jupyter startup
  should recreate required defaults from the image.
- CUE exact URL matching is strict by design. Future intentional URL changes
  must update validation with values.

## Publish Targets

- Canonical source: local Markdown in config repo.
- GitLab projection: config MR !68 after validation passes and user requests
  remote update.

## Handoff

Implementation is complete locally in the config and imgs worktrees. Image CI
hardening landed through imgs !7 and !8. Keep config validation and value
changes in config MR !68. Do not apply the post-merge config values to live Helm
until config MR !68 has merged.
