---
schema_version: 1
plan_id: community-hub-rename
title: Community Hub Rename
status: active
created_at_utc: 2026-05-05T18:23:37Z
updated_at_utc: 2026-05-05T23:10:37Z
default_destination: local_markdown
publish_policy: draft_then_ask
update_cadence: every_small_step
targets:
  local_path: docs/community-hub-rename-implementation-plan.md
  logseq_page: null
  github_issue: null
  gitlab_issue: null
  github_pr: null
  gitlab_mr: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/49
---
# Community Hub Rename

## Summary
Rename the JS2 community JupyterHub slug from `ancillary` to `community`.
Use `community` for repo paths, ArgoCD identifiers, and Helm release names.
Use `community-hub` as the Magnum cluster name. Preserve `Ancillary` only when
it means the OpenStack project.

## Problem
The community JupyterHub is currently named `ancillary` in docs, config paths,
OpenTofu module paths, ArgoCD root apps, AppProjects, Application names, and
validation scripts. That name describes the OpenStack project location, not the
hub audience. Keeping it as the hub name makes operator docs and user-facing
names confusing.

## Success Criteria
- [x] Config repo uses `projects/community` for community hub values, charts, and secrets.
- [x] Config repo uses `infrastructure/opentofu/magnum/community` for the community hub cluster module.
- [x] Default Magnum cluster name is `community-hub`.
- [x] Monitoring implementation plan is renamed to `docs/community-monitoring-implementation-plan.md` and its frontmatter uses `community-monitoring`.
- [x] Docs use "Jetstream2 community hub" for the hub and preserve "Ancillary OpenStack project" only for literal project-location references.
- [x] GitOps rename MR uses `argo/apps/community` and `argo/clusters/community`.
- [x] GitOps rename MR uses `community-hubs`, `community-hub-apps`, and `community-registry-cache`.
- [x] GitOps rename MR source paths point to `projects/community/...`.
- [x] GitOps rename MR updates validation scripts to expect the renamed roots, apps, projects, and paths.
- [x] Config and GitOps MRs have Markdown descriptions rendered through GitLab before create or update.

## Out Of Scope
- Live ArgoCD sync.
- Magnum cluster creation, deletion, or rename.
- Moving workloads between clusters.
- Replacing the temporary registry cache with the Jetstream2 container image registry.
- Changing OpenStack project names, credentials, allocation names, or Jetstream2 container image registry location.
- Merging any MR.

## Constraints
- Read and follow workspace and repo `AGENTS.md` before editing.
- Use git worktrees and keep primary checkouts clean except explicit fast-forward pulls.
- Fast-forward `config/main` and `gitops/main` before starting implementation work.
- Stop and report if a live Magnum cluster named `ancillary-community-jhub` or `community-jhub` exists.
- Do not merge any MR without explicit user instruction.
- Never use Docker Hub registry for new container image sources.
- Use repo-relative paths in docs, plan evidence, and MR text.
- Verify GitLab Markdown rendering for MR descriptions or comments before create or update.
- Config MR must merge before GitOps MR because GitOps tracks config `main`.
- Update this plan after every small implementation step with exact evidence.

## Parts

### Part 1: Preflight And Inventory
Goal: Confirm the current state and classify every `ancillary` reference before
renaming anything.

Status: done

Red Test:
- `rg -n 'ancillary|Ancillary' docs projects infrastructure` in config shows hub identifiers that still use `ancillary`.
- `rg -n 'ancillary|Ancillary' argo scripts` in gitops shows Argo identifiers that still use `ancillary`.

Green Test:
- Config and GitOps main branches are fast-forwarded to remote `main`.
- No live Magnum cluster named `ancillary-community-jhub` or `community-jhub` exists, or implementation is stopped with evidence.
- Every remaining `Ancillary` reference is classified as literal OpenStack project context.

Steps:
- [x] Fast-forward primary `config/main` and `gitops/main`.
- [x] Create implementation worktrees from current `main`.
- [x] Verify config MR https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/47 and GitOps MR https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/merge_requests/17 merge commits are present.
- [x] Check Magnum clusters for `ancillary-community-jhub` and `community-jhub`.
- [x] Inventory `ancillary` and `Ancillary` references in config and gitops.
- [x] Record preserved literal `Ancillary OpenStack project` references in this plan.

Validation/Evidence:
- `git -C config log --oneline --max-count=30 --grep=!47` returned `5b2ca41 Merge branch 'docs/ancillary-monitoring-implementation-plan' into 'main'`.
- `git -C gitops log --oneline --max-count=30 --grep=!17` returned `92c736e Merge branch 'feat/ancillary-registry-cache-app' into 'main'`.
- Operator confirmed there is no Ancillary cluster.

### Part 2: Config Rename
Goal: Rename config-side hub paths, defaults, docs, and implementation plans to
the `community` slug.

Status: done

Red Test:
- `test -d projects/ancillary` succeeds and `test -d projects/community` fails.
- `test -d infrastructure/opentofu/magnum/ancillary` succeeds and `test -d infrastructure/opentofu/magnum/community` fails.
- `rg -n 'projects/ancillary|magnum/ancillary|ancillary-community-jhub|ancillary-monitoring|Ancillary community' docs projects infrastructure --glob '!docs/community-hub-rename-implementation-plan.md'` returns hub-name matches.
- `rg -n 'community-jhub' infrastructure/opentofu/magnum` returns cluster-name matches if any transitional cluster name was introduced.

Green Test:
- `test -d projects/community` succeeds and `test -d projects/ancillary` fails.
- `test -d infrastructure/opentofu/magnum/community` succeeds and `test -d infrastructure/opentofu/magnum/ancillary` fails.
- `rg -n 'projects/ancillary|magnum/ancillary|ancillary-community-jhub|ancillary-monitoring|Ancillary community' docs projects infrastructure --glob '!docs/community-hub-rename-implementation-plan.md'` returns no disallowed matches.
- `rg -n 'community-jhub' infrastructure/opentofu/magnum` returns no matches.

Steps:
- [x] Move `projects/ancillary` to `projects/community`.
- [x] Move `infrastructure/opentofu/magnum/ancillary` to `infrastructure/opentofu/magnum/community`.
- [x] Rename `docs/ancillary-monitoring-implementation-plan.md` to `docs/community-monitoring-implementation-plan.md`.
- [x] Update monitoring plan frontmatter `plan_id`, title, headings, local path, and commands to use `community`.
- [x] Update `docs/community-jupyterhub-plan.md` to use `community` for hub names and paths.
- [x] Update `projects/community/README.md` and chart metadata to use community hub language.
- [x] Change the default cluster name and examples from `ancillary-community-jhub` to `community-hub`.
- [x] Preserve `Ancillary OpenStack project` wording where it names the infrastructure project.

Validation/Evidence:
- `test -d projects/community` succeeds.
- `test -d infrastructure/opentofu/magnum/community` succeeds.
- `rg -n 'projects/ancillary|magnum/ancillary|ancillary-community-jhub|ancillary-monitoring|Ancillary community|Zach Graber|JS2-wide' docs projects infrastructure scripts AGENTS.md --glob '!docs/community-hub-rename-implementation-plan.md'` returned no matches.
- `rg -n 'community-jhub' infrastructure/opentofu/magnum` returned no matches.

### Part 3: Config Validation And MR
Goal: Prove the config rename is safe and publish a config MR without merging.

Status: done

Red Test:
- Config rename branch has no MR.
- Config validation has not run against the renamed paths.

Green Test:
- Config validation passes with evidence in this plan.
- Config MR exists against `main`, includes validation evidence, and its Markdown description was rendered through GitLab before create or update.

Steps:
- [x] Run `plan_doc.py validate docs/community-hub-rename-implementation-plan.md`.
- [x] Run `plan_doc.py validate docs/community-monitoring-implementation-plan.md`.
- [x] Render JupyterHub test values from `projects/community`.
- [x] Render JupyterHub prod values from `projects/community`.
- [x] Lint or template registry-cache from `projects/community/charts/registry-cache` with release `community-registry-cache`.
- [x] Run image-source validation on rendered manifests.
- [x] Run `terraform validate` or `tofu validate` in `infrastructure/opentofu/magnum/community`.
- [x] Run final `rg` scan for disallowed config-side `ancillary` references.
- [x] Commit and push the config branch.
- [x] Render config MR Markdown through GitLab.
- [x] Open the config MR and record the URL.

Validation/Evidence:
- `plan_doc.py validate docs/community-hub-rename-implementation-plan.md` returned `valid: true`.
- `plan_doc.py validate docs/community-monitoring-implementation-plan.md` returned `valid: true`.
- `helm template community-jhub-test jupyterhub/jupyterhub --version 4.3.4 --namespace jhub --values projects/community/values/base.yaml --values projects/community/values/test.yaml >/tmp/community-jhub-test.yaml` passed.
- `helm template community-jhub-prod jupyterhub/jupyterhub --version 4.3.4 --namespace jhub --values projects/community/values/base.yaml --values projects/community/values/prod.yaml >/tmp/community-jhub-prod.yaml` passed.
- `helm template community-registry-cache projects/community/charts/registry-cache --namespace registry-cache --values projects/community/values/registry-cache.yaml >/tmp/community-registry-cache.yaml` passed.
- `helm lint projects/community/charts/registry-cache --values projects/community/values/registry-cache.yaml` passed with informational notes only.
- `python3 scripts/validate_image_sources.py /tmp/community-registry-cache.yaml` passed.
- `terraform -chdir=infrastructure/opentofu/magnum/community validate` passed outside the sandbox after provider plugin execution failed inside the read-only sandbox.
- `git diff --check` passed.
- `rg -n 'projects/ancillary|magnum/ancillary|ancillary-community-jhub|ancillary-monitoring|Ancillary community|Zach Graber|JS2-wide' docs projects infrastructure scripts AGENTS.md --glob '!docs/community-hub-rename-implementation-plan.md'` returned no matches.
- `rg -n 'community-jhub' infrastructure/opentofu/magnum` returned no matches.
- `glab api markdown -F text=@/tmp/community-hub-config-rename-mr.md -F gfm=true -f project=jetstream-cloud/jetstream2/eot/hubs/config` returned rendered HTML before MR creation.
- Config MR opened: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/49.

### Part 4: GitOps Rename
Goal: Rename GitOps-side paths, ArgoCD identifiers, source paths, and validation
expectations after the config MR is merged.

Status: done

Red Test:
- `test -d argo/apps/ancillary` succeeds and `test -d argo/apps/community` fails.
- `test -d argo/clusters/ancillary` succeeds and `test -d argo/clusters/community` fails.
- `rg -n 'ancillary-hubs|ancillary-hub-apps|ancillary-registry-cache|argo/clusters/ancillary|argo/apps/ancillary|projects/ancillary' argo scripts` returns matches.

Green Test:
- `test -d argo/apps/community` succeeds and `test -d argo/apps/ancillary` fails.
- `test -d argo/clusters/community` succeeds and `test -d argo/clusters/ancillary` fails.
- `rg -n 'ancillary-hubs|ancillary-hub-apps|ancillary-registry-cache|argo/clusters/ancillary|argo/apps/ancillary|projects/ancillary' argo scripts` returns no matches.

Steps:
- [x] Confirm the config MR merged and gitops `main` is current.
- [x] Move `argo/apps/ancillary` to `argo/apps/community`.
- [x] Move `argo/clusters/ancillary` to `argo/clusters/community`.
- [x] Rename root app `ancillary-hub-apps` to `community-hub-apps`.
- [x] Rename AppProject `ancillary-hubs` to `community-hubs`.
- [x] Rename Application `ancillary-registry-cache` to `community-registry-cache`.
- [x] Update GitOps source paths to `projects/community/...`.
- [x] Update `scripts/validate_cluster_roots.py` expected roots, projects, app dirs, and cluster bundles.

Validation/Evidence:
- Config MR https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/49 is merged.
- `git -C gitops pull --ff-only` returned already up to date.
- `test -d argo/apps/community` passed.
- `test -d argo/clusters/community` passed.
- `test ! -d argo/apps/ancillary` passed.
- `test ! -d argo/clusters/ancillary` passed.
- `rg -n 'ancillary-hubs|ancillary-hub-apps|ancillary-registry-cache|argo/clusters/ancillary|argo/apps/ancillary|projects/ancillary|Ancillary community|Zach Graber|JS2-wide' argo scripts` returned no matches.
- `rg -n 'ancillary|Ancillary' argo scripts` returned no matches.

### Part 5: GitOps Validation And MR
Goal: Prove the GitOps rename is safe and publish a GitOps MR without merging.

Status: done

Red Test:
- GitOps rename branch has no MR.
- GitOps validation has not run against the renamed paths.

Green Test:
- `python3 scripts/validate_cluster_roots.py` passes.
- `kubectl kustomize argo/clusters/community` renders the renamed community root.
- GitOps MR exists against `main`, includes validation evidence, and its Markdown description was rendered through GitLab before create or update.

Steps:
- [x] Run `python3 scripts/validate_cluster_roots.py`.
- [x] Run `kubectl kustomize argo/clusters/community`.
- [x] Run final `rg` scan for disallowed GitOps-side `ancillary` references.
- [x] Commit and push the GitOps branch.
- [x] Render GitOps MR Markdown through GitLab.
- [x] Open the GitOps MR and record the URL.

Validation/Evidence:
- `python3 scripts/validate_cluster_roots.py` passed.
- `kubectl kustomize argo/clusters/community` rendered `community-hubs` and `community-registry-cache` with `projects/community/...` source paths.
- `git diff --check` passed.
- `rg -n 'ancillary-hubs|ancillary-hub-apps|ancillary-registry-cache|argo/clusters/ancillary|argo/apps/ancillary|projects/ancillary|Ancillary community|Zach Graber|JS2-wide' argo scripts` returned no matches.
- `rg -n 'ancillary|Ancillary' argo scripts` returned no matches.
- Config checkout: `test -d projects/community` passed.
- Config checkout: `test -f projects/community/charts/registry-cache/Chart.yaml` passed.
- Config checkout: `test -f projects/community/values/registry-cache.yaml` passed.
- `glab api markdown -F text=@/tmp/community-hub-gitops-rename-mr.md -F gfm=true -f project=jetstream-cloud/jetstream2/eot/hubs/gitops` returned rendered HTML before MR creation.
- GitOps MR opened: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/merge_requests/18.

## Step Log
- 2026-05-05T18:23:37Z | Plan created. | status=draft | evidence=local draft
- 2026-05-05T18:23:43Z | Replaced scaffold with community hub rename checklist. | status=active | evidence=docs/community-hub-rename-implementation-plan.md
- 2026-05-05T18:25:14Z | validated community hub rename implementation plan | status=active | evidence=plan_doc.py validate docs/community-hub-rename-implementation-plan.md -> valid true | validation=plan_doc.py validate docs/community-hub-rename-implementation-plan.md
- 2026-05-05T18:29:24Z | opened config plan MR after GitLab Markdown rendering check | status=active | evidence=https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/48 | validation=GitLab /markdown API returned rendered HTML before MR creation
- 2026-05-05T19:01:28Z | fixed review findings in the plan: cross-repo MR link and concrete validation commands | status=active | evidence=docs/community-hub-rename-implementation-plan.md
- 2026-05-05T19:02:04Z | added repeatable MR review lessons to config AGENTS.md | status=active | evidence=AGENTS.md
- 2026-05-05T19:02:46Z | validated review fixes and rendered plan Markdown through GitLab | status=active | evidence=plan_doc.py valid true; git diff --check clean; rg review findings no matches; GitLab render resolved GitOps MR URL to the gitops project
- 2026-05-05T19:04:14Z | rendered revised MR description through GitLab before update | status=active | evidence=GitLab /markdown render found Review Guidelines, valid true, and hubs/gitops
- 2026-05-05T21:46:44Z | renamed the future registry target and Magnum cluster target | status=active | evidence=docs/community-hub-rename-implementation-plan.md
- 2026-05-05T21:48:43Z | removed person-named registry wording from adjacent planning docs | status=active | evidence=docs/community-jupyterhub-plan.md; docs/ancillary-monitoring-implementation-plan.md; projects/ancillary/README.md
- 2026-05-05T21:49:26Z | narrowed the transitional cluster-name scan to OpenTofu cluster files | status=active | evidence=docs/community-hub-rename-implementation-plan.md
- 2026-05-05T21:50:13Z | validated and rendered changed Markdown through GitLab | status=active | evidence=plan_doc.py valid true for both plans; git diff --check clean; old registry wording scan no matches; GitLab /markdown rendered all changed Markdown files
- 2026-05-05T22:30:45Z | started config-side rename worktree, recorded operator live-cluster preflight, and moved config paths | status=active | evidence=worktree feat/community-hub-config-rename; operator confirmed no Ancillary cluster; git mv projects/community, infrastructure/opentofu/magnum/community, docs/community-monitoring-implementation-plan.md
- 2026-05-05T22:34:00Z | updated config docs, monitoring plan, OpenTofu defaults, README examples, and chart metadata to community naming | status=active | evidence=docs/community-monitoring-implementation-plan.md; docs/community-jupyterhub-plan.md; projects/community/README.md; infrastructure/opentofu/magnum/community; projects/community/charts/registry-cache/Chart.yaml
- 2026-05-05T22:37:30Z | completed config-side validation for renamed community paths and cluster name | status=active | evidence=plan_doc.py valid true for both plans; Helm test/prod/registry-cache renders passed; helm lint passed with informational notes only; image-source validation passed; terraform validate passed outside sandbox; final stale-name scans returned no matches
- 2026-05-05T22:39:11Z | fixed review issues found during diff readback before commit | status=active | evidence=removed stale historical ancillary worktree label from docs/community-jupyterhub-plan.md; clarified pending GitOps rename in docs/community-monitoring-implementation-plan.md
- 2026-05-05T22:43:49Z | pushed config rename branch and opened config MR after GitLab Markdown rendering | status=active | evidence=https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/49; validation=GitLab /markdown API returned rendered HTML before MR creation
- 2026-05-05T23:10:37Z | completed GitOps rename branch and opened GitOps MR after GitLab Markdown rendering | status=active | evidence=https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/merge_requests/18; validation=validate_cluster_roots passed; kubectl kustomize argo/clusters/community rendered community-hubs and community-registry-cache; stale-name scans returned no matches; GitLab /markdown API returned rendered HTML before MR creation

## Validation
Planned commands:
```bash
plan_doc.py validate docs/community-hub-rename-implementation-plan.md
rg -n 'projects/ancillary|magnum/ancillary|ancillary-community-jhub|ancillary-monitoring|Ancillary community' docs projects infrastructure --glob '!docs/community-hub-rename-implementation-plan.md'
rg -n 'community-jhub' infrastructure/opentofu/magnum
helm template community-jhub-test jupyterhub/jupyterhub --version 4.3.4 --namespace jhub --values projects/community/values/base.yaml --values projects/community/values/test.yaml
helm template community-jhub-prod jupyterhub/jupyterhub --version 4.3.4 --namespace jhub --values projects/community/values/base.yaml --values projects/community/values/prod.yaml
helm template community-registry-cache projects/community/charts/registry-cache --namespace registry-cache --values projects/community/values/registry-cache.yaml > /tmp/community-registry-cache.yaml
python3 scripts/validate_image_sources.py /tmp/community-registry-cache.yaml
terraform validate
python3 scripts/validate_cluster_roots.py
kubectl kustomize argo/clusters/community
rg -n 'ancillary-hubs|ancillary-hub-apps|ancillary-registry-cache|argo/clusters/ancillary|argo/apps/ancillary|projects/ancillary' argo scripts
```

## Risks
- Risk: A live Magnum cluster already uses `ancillary-community-jhub` or `community-jhub`.
  Mitigation: Stop before changing cluster identity and ask for an explicit migration or alias decision.
- Risk: GitOps branch references `projects/community` before config `main` contains that path.
  Mitigation: Merge config MR first, then branch GitOps from current `main`.
- Risk: Literal OpenStack project references are over-renamed.
  Mitigation: Preserve `Ancillary OpenStack project` wording only where it identifies the project or registry location.
- Risk: ArgoCD object rename may require prune/delete behavior during live sync.
  Mitigation: Do not live-sync in this plan; document the rollout check before deployment.

## Publish Targets
- Local Markdown: canonical at `docs/community-hub-rename-implementation-plan.md`.
- Plan MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/48.
- Config rename MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/49.
- GitOps rename MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/merge_requests/18.
- Future plan status MR: record GitOps MR merge after the operator merges it.

## Handoff
Next agent must update this plan after every small step, record exact validation
evidence, and avoid merging any MR without explicit user instruction.
