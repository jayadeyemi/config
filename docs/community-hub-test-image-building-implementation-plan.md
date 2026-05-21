---
schema_version: 1
plan_id: community-hub-test-image-building
title: Add Hub-Test Image Building
status: active
created_at_utc: 2026-05-07T23:35:37Z
updated_at_utc: 2026-05-20T23:59:00Z
default_destination: local_markdown
publish_policy: draft_then_ask
update_cadence: every_small_step
targets:
  local_path: docs/community-hub-test-image-building-implementation-plan.md
  logseq_page: null
  github_issue: null
  gitlab_issue: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/work_items/5
  github_pr: null
  gitlab_mr: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/93
---

## Summary

Add image-building support to `hub-test` by copying the proven enclave pattern: `jupyterhub-fancy-profiles`, BinderHub service, an in-cluster registry, and Git-repo-driven image builds from the profile UI.

The first version is cluster-only. Built images are pushed to a registry Service inside the Community Hub cluster and launched by `community-jhub-test`.

## Problem

`hub-test` can run fixed images, but users cannot provide a Git repository as a profile option and build a single-user image from that repository.

This slows iteration on the OpenCode environment. Each image change currently needs an external build, registry publish, values update, and Helm deployment.

## Success Criteria

- `hub-test` shows a profile UI with a Git repository image-build option.
- BinderHub builds a test public Git repository and pushes the image to the cluster-local registry.
- The built image launches as a `hub-test` user server.
- Existing CPU and OpenCode choices still launch.
- The registry is cluster-only for v1.
- Rendered manifests pass image-source validation.
- Live smoke confirms registry health, successful build, pushed image, image pull, user spawn, and static home PVC health.

## Out Of Scope

- Do not expose the registry outside the cluster in v1.
- Do not replace the existing `registry-cache` chart.
- Do not add this to `community-jhub-prod`.
- Do not build a new non-BinderHub builder workflow.
- Do not move `hub-test` from direct Helm to GitOps in this task.

## Constraints

- Work in a dedicated branch or worktree from current `main`.
- Keep `hub-test` direct-Helm deployment commands explicit.
- Keep `CPU Environment` and `OpenCode Environment` available.
- Use non-Docker-Hub image references in new manifests.
- Use SOPS for registry credentials, BinderHub Hub API token, registry TLS, and registry auth.
- Use the existing enclave registry and MarketScan BinderHub manifests as the primary implementation pattern.
- Include LLM Agent Disclosure in the issue and any later MR.

## Parts

### Part 1: Baseline And Evidence

Goal: Confirm current `hub-test` state and capture the copied source patterns.
Status: done
Red Test: `hub-test` profile values have no `dynamic_image_building` entry and no BinderHub service.
Green Test: Baseline Helm render and image-source validation pass before edits.

- [x] Create a dedicated branch or worktree from current `main`.
- [x] Inspect `projects/community/values/test.yaml` for current profiles.
- [x] Inspect MarketScan BinderHub manifests and enclave registry manifests.
- [x] Render `community-jhub-test` with current values.
- [x] Run `scripts/validate_image_sources.py` against the baseline render.

Validation/Evidence: baseline Helm render with current `base.yaml`, `test.yaml`, `test-helm-smoke.yaml`, `test-helm-tls-smoke.yaml`, `test-static-homes.yaml`, and decrypted `test.sops.yaml` rendered 32 docs; `scripts/validate_image_sources.py "$tmpdir/render.yaml"` passed.

### Part 2: Add Cluster-Local Build Registry

Goal: Add a private registry for built images that is reachable by builder pods and cluster nodes.
Status: in progress
Red Test: `kubectl get ns registry-community-build` and registry `/v2/` checks fail because no build registry exists.
Green Test: Registry manifests render, dry-run, deploy, and return healthy `/v2/` inside the cluster.

- [x] Add namespace `registry-community-build`.
- [x] Add registry Deployment and Service using `ghcr.io/distribution/distribution:3.0.0`.
- [x] Configure S3-backed storage with a SOPS-managed Secret.
- [x] Configure TLS and htpasswd auth with SOPS-managed Secrets.
- [x] Add pull Secret for `jhub-test` single-user pods.
- [x] Add node trust DaemonSet based on the enclave registry trust pattern.
- [x] Document registry host `registry-community-build.registry-community-build.svc.cluster.local`.

Validation/Evidence: created bucket `community-jhub-build-registry`; added registry manifests and SOPS secrets; build manifests rendered 12 docs for image-source validation; `scripts/validate_image_sources.py "$tmpdir/build.yaml"` passed. Registry trust is constrained to `user-cpu` nodes and restarts containerd only when trust material changes. Live dry-run and deploy pending.

### Part 3: Add BinderHub Build Service

Goal: Add BinderHub service resources that build Git repositories and push images to the new registry.
Status: in progress
Red Test: No service exists at `/services/binder`, and no build pods can be created.
Green Test: BinderHub service starts, creates a build pod, and can push to the registry.

- [x] Copy the MarketScan BinderHub service pattern into Community Hub config.
- [x] Set BinderHub `base_url` to `/services/binder`.
- [x] Set BinderHub image prefix to `registry-community-build.registry-community-build.svc.cluster.local/community/build-`.
- [x] Use `quay.io/2i2c/binderhub-service:0.1.0-0.dev.git.301.h1f89f00`.
- [x] Use `mirror.gcr.io/library/docker:27.5.1-dind` for the Docker-in-Docker DaemonSet.
- [x] Add RBAC for build pod create, watch, list, delete, and log access in `jhub-test`.
- [x] Add SOPS-managed Docker config Secret for build-pod pushes.
- [x] Add SOPS-managed BinderHub Hub API token.
- [x] Add NetworkPolicies only if rendered or live policies require explicit build egress.

Validation/Evidence: added `projects/community/build/binderhub-service.yaml` and BinderHub SOPS secrets; live `jhub-test` NetworkPolicies select JupyterHub chart pods only, so no BinderHub or build-pod egress policy is required before first smoke. Public ECR rate-limited manifest checks, so Docker-in-Docker and trust utility images use verified `mirror.gcr.io` refs instead. Build pods and `docker-api` are constrained to `default-worker` nodes.

### Part 4: Enable Fancy Profiles Image Building

Goal: Let users provide a Git repository from the JupyterHub profile UI.
Status: in progress
Red Test: `profileList` has fixed CPU and OpenCode profiles only.
Green Test: The profile UI offers CPU, OpenCode, custom image, and Git repository image build options.

- [x] Set Hub image to `quay.io/yuvipanda/z2jh-hub-with-fancy-profiles:z2jh-v4.0.0-fancy-profiles-sha-6ea91b2`.
- [x] Add `jupyterhub_fancy_profiles.setup_ui(c)` under Hub `extraConfig`.
- [x] Register BinderHub as JupyterHub service `binder`.
- [x] Convert test `profileList` to `Choose Your Environment`.
- [x] Add image choices for CPU and OpenCode.
- [x] Enable `dynamic_image_building` for the image profile option.
- [x] Keep a custom image write-in option with validation regex `^.+:.+$`.
- [x] Preserve node scheduling to `user-cpu` for launched user pods.

Validation/Evidence: Helm render with `base.yaml`, `test.yaml`, smoke/TLS/static-home overlays, decrypted `test.sops.yaml`, and decrypted `binderhub-hub-service-token.values.sops.yaml` rendered 32 docs; image-source validation passed.

### Part 5: Validate, Deploy, And Smoke

Goal: Prove the feature works on live `hub-test` and record rollback commands.
Status: done
Red Test: A Git repository build cannot complete or launch before deployment.
Green Test: A small public Git repository builds, pushes, and launches on `hub-test`.

- [x] Run `docker manifest inspect` for all fixed images.
- [x] Run Helm render for `community-jhub-test`.
- [x] Run `scripts/validate_image_sources.py` on the render.
- [x] Run server-side dry-runs for new registry, BinderHub, and Secret manifests.
- [x] Deploy registry prerequisites.
- [x] Run Helm upgrade for `community-jhub-test`.
- [x] Build from a small public Git repository.
- [x] Confirm built image exists in the registry.
- [x] Confirm the spawned user Pod uses the built image.
- [x] Confirm CPU and OpenCode profile choices still launch.
- [x] Confirm `jhub-test/community-jhub-user-homes` remains `Bound`.
- [x] Capture `helm history community-jhub-test -n jhub-test` for rollback.

Validation/Evidence: local validation passed; server-side dry-runs passed; registry prerequisites and `community-jhub-test` are deployed. Full live e2e passed for `CPU Environment`, `OpenCode Environment`, `DevOps Environment`, `AI-Unlocked 26 Environment`, `Use existing image`, and `Build from Git repository`. The BinderHub path used `build_only=true`, built the Quay-based GitLab fixture, spawned the built registry image through the Hub profile API, and verified `/usr/local/share/community-binderhub-smoke.txt`. `community-jhub-user-homes` remained `Bound`; `community-jhub-test` was `Synced Healthy` at config revision `9de5710b260ccc9b45411c227a151fcf61289dcd`; Helm revision 24 is deployed.

## Step Log

- 2026-05-07T23:35:37Z | Drafted implementation plan from operator-approved scope: copy enclave BinderHub/fancy-profiles image-building pattern into `hub-test`. | status=draft | evidence=local plan file
- 2026-05-07T23:38:23Z | Created GitLab issue and verified stored issue text. | status=active | evidence=https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/work_items/5
- 2026-05-07T23:41:32Z | Pushed plan branch and opened MR with reviewer `julianpistorius`. | status=active | evidence=https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/66
- 2026-05-08T01:04:42Z | Created clean implementation worktree from merged `origin/main`; added registry, BinderHub, SOPS secrets, fancy-profiles values, docs, and CUE validation coverage. | status=active | evidence=Helm render 32 docs; build manifest image-source validation 12 docs; `./scripts/validate_cue.sh` passed
- 2026-05-08T01:09:01Z | Switched Docker-in-Docker and Alpine trust images from public ECR to `mirror.gcr.io` because public ECR returned `toomanyrequests: Rate exceeded` during manifest checks. | status=active | evidence=`docker manifest inspect mirror.gcr.io/library/docker:27.5.1-dind` and `mirror.gcr.io/library/alpine:3.20` passed
- 2026-05-08T01:10:47Z | Completed local validation and server-side dry-runs. Live apply stopped at the approval boundary for privileged DaemonSets and node containerd trust changes. | status=blocked | evidence=`image_manifests=ok`; Helm render 32 docs; build manifest validation 12 docs; `./scripts/validate_cue.sh` passed; plan doc valid
- 2026-05-08T01:16:57Z | Fixed `scripts/validate_image_sources.py` to ignore the fancy-profiles custom-image placeholder `{value}`. | status=blocked | evidence=exact failed CI command now passes locally
- 2026-05-08T01:20:16Z | Opened implementation MR and confirmed pipeline success. Reviewer assignment failed because GitLab API returned `403 Forbidden`. | status=blocked | evidence=https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/67
- 2026-05-10T17:02:38Z | Posted review comments and constrained privileged DaemonSets to worker node groups. | status=blocked | evidence=MR comments posted; `docker-api` and build pods use `default-worker`; registry trust uses `user-cpu`; trust script restarts containerd only on file changes
- 2026-05-20T23:00:54Z | Removed user-facing BinderHub output wording. The Git repository profile now describes a repository URL workflow, and `scripts/community-profile-e2e.py` tests BinderHub through its event stream instead of faking the profile with a pasted image. | status=active | evidence=`./scripts/validate_cue.sh` passed; `python3 -m py_compile scripts/community-profile-e2e.py` passed; test/prod Helm renders passed image-source validation; GitLab Markdown rendered `projects/community/README.md` and this plan
- 2026-05-20T23:42:41Z | Post-merge smoke found the e2e script used BinderHub launch mode instead of build-only mode. Follow-up changes make the e2e script call BinderHub with `build_only=true`, use the Quay-based GitLab smoke fixture by default, and spawn the built image through the Hub profile API. | status=active | evidence=community apps synced healthy at config revision `9de5710b260ccc9b45411c227a151fcf61289dcd`; failed smoke built image but launched CPU image; build-only GitLab fixture returned built registry image without Docker Hub base image
- 2026-05-20T23:55:33Z | Fixed the follow-up e2e script and ran a full live profile smoke on `hub-test`. | status=active | evidence=`scripts/community-profile-e2e.py --profiles "CPU Environment" "OpenCode Environment" "DevOps Environment" "AI-Unlocked 26 Environment" "Use existing image" "Build from Git repository"` passed; e2e user pods cleaned up; `community-jhub-user-homes` stayed `Bound`; `community-jhub-test` stayed `Synced Healthy`; `helm history community-jhub-test -n jhub-test` captured revision 24 as deployed
- 2026-05-20T23:59:00Z | Opened follow-up MR for the build-only e2e fix. | status=active | evidence=https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/93

## Validation

Required local checks:

```bash
docker manifest inspect ghcr.io/distribution/distribution:3.0.0
docker manifest inspect quay.io/2i2c/binderhub-service:0.1.0-0.dev.git.301.h1f89f00
docker manifest inspect quay.io/yuvipanda/z2jh-hub-with-fancy-profiles:z2jh-v4.0.0-fancy-profiles-sha-6ea91b2
docker manifest inspect mirror.gcr.io/library/docker:27.5.1-dind
docker manifest inspect mirror.gcr.io/library/alpine:3.20
docker manifest inspect quay.io/jupyterhub/repo2docker:2024.07.0

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT
sops -d projects/community/secrets/test.sops.yaml > "$tmpdir/test-secret.yaml"
helm template community-jhub-test jupyterhub/jupyterhub \
  --version 4.3.4 \
  --namespace jhub-test \
  --values projects/community/values/base.yaml \
  --values projects/community/values/test.yaml \
  --values projects/community/values/test-helm-smoke.yaml \
  --values projects/community/values/test-helm-tls-smoke.yaml \
  --values projects/community/values/test-static-homes.yaml \
  --values "$tmpdir/test-secret.yaml" \
  > "$tmpdir/render.yaml"
scripts/validate_image_sources.py "$tmpdir/render.yaml"
git diff --check
python3 -m py_compile scripts/community-profile-e2e.py
```

Required live checks:

```bash
kubectl --kubeconfig <community-kubeconfig> get ns registry-community-build
kubectl --kubeconfig <community-kubeconfig> -n registry-community-build get pods,svc,secrets
kubectl --kubeconfig <community-kubeconfig> -n jhub-test get pods,svc,secrets
helm --kubeconfig <community-kubeconfig> status community-jhub-test -n jhub-test
helm --kubeconfig <community-kubeconfig> history community-jhub-test -n jhub-test
KUBECONFIG=<community-kubeconfig> scripts/community-profile-e2e.py \
  --hub-url https://hub-test.jetstream-cloud.org \
  --namespace jhub-test \
  --profiles "Build from Git repository"
```

## Risks

- Risk: Docker-in-Docker requires privileged pods.
  Mitigation: Keep the feature on `hub-test` only, run build pods and Docker-in-Docker only on `default-worker`, copy the existing enclave pattern, and document the privilege boundary.
- Risk: Cluster-local registry TLS trust can fail on containerd nodes.
  Mitigation: Copy the enclave node trust DaemonSet, constrain it to `user-cpu`, restart containerd only when trust material changes, and test image pulls from user nodes.
- Risk: Build pods need broader egress than normal single-user pods.
  Mitigation: Limit explicit policy changes to build pods and document allowed paths.
- Risk: Built image names can accumulate in object storage.
  Mitigation: Use a dedicated S3 bucket or root prefix and define cleanup separately.
- Risk: Fancy Profiles hub image or BinderHub service image can drift from chart compatibility.
  Mitigation: Pin known image tags and test against JupyterHub chart `4.3.4`.
- Risk: Fancy Profiles still requires an unlisted image field for BinderHub API compatibility.
  Mitigation: Keep the field enabled, label it as an advanced admin/API fallback, and browser-test the profile UI after deployment.

## Publish Targets

- Canonical local plan: `docs/community-hub-test-image-building-implementation-plan.md`.
- GitLab issue: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/work_items/5.
- GitLab MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/93.

## Handoff

Implement in a dedicated branch or worktree. Keep this plan updated after each small step and record exact validation evidence before opening an MR.
