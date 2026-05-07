---
schema_version: 1
plan_id: community-hub-test-image-building
title: Add Hub-Test Image Building
status: active
created_at_utc: 2026-05-07T23:35:37Z
updated_at_utc: 2026-05-07T23:41:32Z
default_destination: local_markdown
publish_policy: draft_then_ask
update_cadence: every_small_step
targets:
  local_path: docs/community-hub-test-image-building-implementation-plan.md
  logseq_page: null
  github_issue: null
  gitlab_issue: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/work_items/5
  github_pr: null
  gitlab_mr: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/66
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
Status: pending
Red Test: `hub-test` profile values have no `dynamic_image_building` entry and no BinderHub service.
Green Test: Baseline Helm render and image-source validation pass before edits.

- [ ] Create a dedicated branch or worktree from current `main`.
- [ ] Inspect `projects/community/values/test.yaml` for current profiles.
- [ ] Inspect MarketScan BinderHub manifests and enclave registry manifests.
- [ ] Render `community-jhub-test` with current values.
- [ ] Run `scripts/validate_image_sources.py` against the baseline render.

Validation/Evidence: pending.

### Part 2: Add Cluster-Local Build Registry

Goal: Add a private registry for built images that is reachable by builder pods and cluster nodes.
Status: pending
Red Test: `kubectl get ns registry-community-build` and registry `/v2/` checks fail because no build registry exists.
Green Test: Registry manifests render, dry-run, deploy, and return healthy `/v2/` inside the cluster.

- [ ] Add namespace `registry-community-build`.
- [ ] Add registry Deployment and Service using `ghcr.io/distribution/distribution:3.0.0`.
- [ ] Configure S3-backed storage with a SOPS-managed Secret.
- [ ] Configure TLS and htpasswd auth with SOPS-managed Secrets.
- [ ] Add pull Secret for `jhub-test` single-user pods.
- [ ] Add node trust DaemonSet based on the enclave registry trust pattern.
- [ ] Document registry host `registry-community-build.registry-community-build.svc.cluster.local`.

Validation/Evidence: pending.

### Part 3: Add BinderHub Build Service

Goal: Add BinderHub service resources that build Git repositories and push images to the new registry.
Status: pending
Red Test: No service exists at `/services/binder`, and no build pods can be created.
Green Test: BinderHub service starts, creates a build pod, and can push to the registry.

- [ ] Copy the MarketScan BinderHub service pattern into Community Hub config.
- [ ] Set BinderHub `base_url` to `/services/binder`.
- [ ] Set BinderHub image prefix to `registry-community-build.registry-community-build.svc.cluster.local/community/build-`.
- [ ] Use `quay.io/2i2c/binderhub-service:0.1.0-0.dev.git.301.h1f89f00`.
- [ ] Use `public.ecr.aws/docker/library/docker:27.5.1-dind` for the Docker-in-Docker DaemonSet.
- [ ] Add RBAC for build pod create, watch, list, delete, and log access in `jhub-test`.
- [ ] Add SOPS-managed Docker config Secret for build-pod pushes.
- [ ] Add SOPS-managed BinderHub Hub API token.
- [ ] Add NetworkPolicies only if rendered or live policies require explicit build egress.

Validation/Evidence: pending.

### Part 4: Enable Fancy Profiles Image Building

Goal: Let users provide a Git repository from the JupyterHub profile UI.
Status: pending
Red Test: `profileList` has fixed CPU and OpenCode profiles only.
Green Test: The profile UI offers CPU, OpenCode, custom image, and Git repository image build options.

- [ ] Set Hub image to `quay.io/yuvipanda/z2jh-hub-with-fancy-profiles:z2jh-v4.0.0-fancy-profiles-sha-6ea91b2`.
- [ ] Add `jupyterhub_fancy_profiles.setup_ui(c)` under Hub `extraConfig`.
- [ ] Register BinderHub as JupyterHub service `binder`.
- [ ] Convert test `profileList` to `Choose Your Environment`.
- [ ] Add image choices for CPU and OpenCode.
- [ ] Enable `dynamic_image_building` for the image profile option.
- [ ] Keep a custom image write-in option with validation regex `^.+:.+$`.
- [ ] Preserve node scheduling to `user-cpu` for launched user pods.

Validation/Evidence: pending.

### Part 5: Validate, Deploy, And Smoke

Goal: Prove the feature works on live `hub-test` and record rollback commands.
Status: pending
Red Test: A Git repository build cannot complete or launch before deployment.
Green Test: A small public Git repository builds, pushes, and launches on `hub-test`.

- [ ] Run `docker manifest inspect` for all fixed images.
- [ ] Run Helm render for `community-jhub-test`.
- [ ] Run `scripts/validate_image_sources.py` on the render.
- [ ] Run server-side dry-runs for new registry, BinderHub, and Secret manifests.
- [ ] Deploy registry prerequisites.
- [ ] Run Helm upgrade for `community-jhub-test`.
- [ ] Build from a small public Git repository.
- [ ] Confirm built image exists in the registry.
- [ ] Confirm the spawned user Pod uses the built image.
- [ ] Confirm CPU and OpenCode profile choices still launch.
- [ ] Confirm `jhub-test/community-jhub-user-homes` remains `Bound`.
- [ ] Capture `helm history community-jhub-test -n jhub-test` for rollback.

Validation/Evidence: pending.

## Step Log

- 2026-05-07T23:35:37Z | Drafted implementation plan from operator-approved scope: copy enclave BinderHub/fancy-profiles image-building pattern into `hub-test`. | status=draft | evidence=local plan file
- 2026-05-07T23:38:23Z | Created GitLab issue and verified stored issue text. | status=active | evidence=https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/work_items/5
- 2026-05-07T23:41:32Z | Pushed plan branch and opened MR with reviewer `julianpistorius`. | status=active | evidence=https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/66

## Validation

Required local checks:

```bash
docker manifest inspect ghcr.io/distribution/distribution:3.0.0
docker manifest inspect quay.io/2i2c/binderhub-service:0.1.0-0.dev.git.301.h1f89f00
docker manifest inspect quay.io/yuvipanda/z2jh-hub-with-fancy-profiles:z2jh-v4.0.0-fancy-profiles-sha-6ea91b2
docker manifest inspect public.ecr.aws/docker/library/docker:27.5.1-dind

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
```

Required live checks:

```bash
kubectl --kubeconfig <community-kubeconfig> get ns registry-community-build
kubectl --kubeconfig <community-kubeconfig> -n registry-community-build get pods,svc,secrets
kubectl --kubeconfig <community-kubeconfig> -n jhub-test get pods,svc,secrets
helm --kubeconfig <community-kubeconfig> status community-jhub-test -n jhub-test
helm --kubeconfig <community-kubeconfig> history community-jhub-test -n jhub-test
```

## Risks

- Risk: Docker-in-Docker requires privileged pods.
  Mitigation: Keep the feature on `hub-test` only, copy the existing enclave pattern, and document the privilege boundary.
- Risk: Cluster-local registry TLS trust can fail on containerd nodes.
  Mitigation: Copy the enclave node trust DaemonSet and test image pulls from user nodes.
- Risk: Build pods need broader egress than normal single-user pods.
  Mitigation: Limit explicit policy changes to build pods and document allowed paths.
- Risk: Built image names can accumulate in object storage.
  Mitigation: Use a dedicated S3 bucket or root prefix and define cleanup separately.
- Risk: Fancy Profiles hub image or BinderHub service image can drift from chart compatibility.
  Mitigation: Pin known image tags and test against JupyterHub chart `4.3.4`.

## Publish Targets

- Canonical local plan: `docs/community-hub-test-image-building-implementation-plan.md`.
- GitLab issue: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/work_items/5.
- GitLab MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/66.

## Handoff

Implement in a dedicated branch or worktree. Keep this plan updated after each small step and record exact validation evidence before opening an MR.
