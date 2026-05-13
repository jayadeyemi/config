---
schema_version: 1
plan_id: community-prod-hub
title: Jetstream2 DataHub & Workbench Production Hub
status: active
created_at_utc: 2026-05-13T01:12:03Z
updated_at_utc: 2026-05-13T02:57:38Z
default_destination: local_markdown
publish_policy: draft_then_ask
update_cadence: every_small_step
targets:
  local_path: docs/community-prod-hub-implementation-plan.md
  logseq_page: null
  github_issue: null
  gitlab_issue: null
  github_pr: null
  gitlab_mr: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/69
---
# Jetstream2 DataHub & Workbench Production Hub

## Summary
Deploy `hub.jetstream-cloud.org` as `community-jhub-prod` in namespace
`jhub-prod`. Use direct Helm first, validate production, then add GitOps after
production acceptance. Mirror the current test workbench surface: ACCESS/CILogon,
CPU, OpenCode, custom image/BinderHub, static Hub DB, and static CephFS/Manila
homes.

## Problem
The test hub works with ACCESS/CILogon and static homes. Production DNS resolves
to `149.165.154.156`, but nothing answers on ports `80` or `443`. There is no
live `jhub-prod` namespace, production static PV/PVC, or community production
ArgoCD application yet.

## Success Criteria
- [x] Production Helm values mirror accepted test workbench features.
- [x] Production ACCESS allow/admin users match current test policy.
- [x] Production OAuth/runtime secrets remain only in SOPS.
- [x] Production static Hub DB PV/PVC are created and Bound.
- [x] Production static CephFS/Manila homes PV/PVC are created and Bound.
- [x] Production BinderHub/build service path is namespace-correct for `jhub-prod`.
- [x] Production render passes image-source validation and creates only expected PVCs.
- [x] Live `community-jhub-prod` deploy succeeds.
- [x] `hub.jetstream-cloud.org` points to the production LoadBalancer IP.
- [x] HTTPS and CILogon redirect work for production.
- [x] Allowlisted ACCESS user logs in and spawns CPU profile in production.
- [x] OpenCode and custom image/BinderHub paths are validated in production.
- [ ] GitOps production app is added only after direct-Helm production acceptance.
- [x] MR description/comment Markdown is rendered through GitLab before create/update.

## Out Of Scope
- Replacing manual allowlists with Keystone, ACCESS groups, or self-service access.
- Dynamic per-user PVCs.
- GPU launch unless separately approved.
- Production GitOps sync before direct-Helm acceptance.

## Constraints
- Do not use Docker Hub registry image sources.
- Keep OAuth client IDs/secrets, service tokens, and registry credentials secret.
- Do not merge any MR without explicit operator instruction.
- Verify GitLab Markdown rendering before MR descriptions or comments.
- Use direct Helm for first production rollout.
- Use a new production Manila/CephFS share, not the test share.
- Use static PV/PVCs with `Retain` reclaim policy.

## Parts

### Part 1: Production Config
Goal: Add production values and manifests that mirror the accepted test feature set.

Status: active

Red Test:
- Production render lacks static homes, ACCESS allowlist, BinderHub service token,
  or namespace-correct BinderHub/build manifests.

Green Test:
- Production render uses prod host/callback, ACCESS allowlist, static homes,
  BinderHub service token, and only expected PVCs.

Steps:
- [x] Add `prod-access.yaml` with copied test allow/admin policy.
- [x] Add `prod-static-homes.yaml` for `jhub-prod/community-jhub-user-homes`.
- [x] Update `prod.yaml` to mirror test workbench features with prod hostname.
- [x] Add production BinderHub/build manifests or templates for `jhub-prod`.
- [x] Add production BinderHub service token values in SOPS.
- [x] Render and validate production values.

Validation/Evidence:
- `prod-access.yaml` has `22` allowed users and `9` admin users.
- `prod.yaml` mirrors test workbench features with prod callback and host.
- `projects/community/build/prod/binderhub-service.yaml` uses namespace
  `jhub-prod`, host `https://hub.jetstream-cloud.org/`, and prod Docker host
  paths.
- Production BinderHub service-token values and API-token Secret decrypt to the
  same token without printing it.
- Production render passed `scripts/validate_image_sources.py`.
- Production render creates only PVC `hub-db-dir` and LoadBalancer
  `proxy-public`.
- `./scripts/validate_cue.sh` passed.
- Exact-value scan found no approved OAuth values in plaintext repo files.

### Part 2: Production Storage
Goal: Create and bind static production Hub DB and home storage.

Status: active

Red Test:
- `jhub-prod` has no Bound `hub-db-dir` PVC and no Bound
  `community-jhub-user-homes` PVC.

Green Test:
- `jhub-prod/hub-db-dir` and `jhub-prod/community-jhub-user-homes` are Bound to
  production static PVs.

Steps:
- [x] Create Cinder volume `community-hub-prod-hub-db`.
- [x] Add and apply static Hub DB PV for `jhub-prod/hub-db-dir`.
- [x] Create Manila share `community-jhub-user-homes-prod`.
- [x] Create production CephX access.
- [x] Add/apply production CephFS Secret, PV, and PVC.
- [x] Verify both PVCs are Bound.

Validation/Evidence:
- Cinder volume `community-hub-prod-hub-db` already existed and is
  `available`; ID `c784acb8-5d09-443f-a350-349d576d9938`.
- Static PV `community-hub-prod-hub-db` is applied and `Available` for future
  claim `jhub-prod/hub-db-dir`.
- Manila share `community-jhub-user-homes-prod` created as `available`; ID
  `5362bbe8-34d6-4d6f-a991-dcbb7d2c6c44`; size `400` GiB.
- Production CephX access is `active`; ID
  `409dd19b-12e1-49e0-8acf-9d5a973963f9`.
- Prod CephFS secret `home-rw-secret-prod` decrypts to the expected Kubernetes
  Secret shape without printing secret values.
- PVC `jhub-prod/community-jhub-user-homes` is `Bound` to PV
  `community-jhub-user-homes-prod`.
- PVC `jhub-prod/hub-db-dir` is `Bound` to PV
  `community-hub-prod-hub-db`.

### Part 3: Direct Helm Production Rollout
Goal: Deploy `community-jhub-prod` by direct Helm and validate public access.

Status: active

Red Test:
- `helm status community-jhub-prod -n jhub-prod` fails.
- `hub.jetstream-cloud.org` does not answer on `80/443`.

Green Test:
- Helm release is deployed, public HTTPS works, and ACCESS login/spawn works.

Steps:
- [x] Add direct-Helm HTTP bootstrap overlay for first production LoadBalancer.
- [x] Install/upgrade `community-jhub-prod` with prod values.
- [x] Capture production LoadBalancer IP.
- [x] Update DNS target for `hub.jetstream-cloud.org`.
- [x] Verify HTTP redirect, HTTPS, and CILogon redirect.
- [x] Verify allowlisted ACCESS login and CPU spawn.
- [x] Verify OpenCode and custom image/BinderHub paths.

Validation/Evidence:
- `prod-helm-bootstrap.yaml` disables chart HTTPS only for initial
  LoadBalancer allocation before DNS points at production.
- Bootstrap render passed `scripts/validate_image_sources.py`.
- Bootstrap render creates only PVC `hub-db-dir`, LoadBalancer
  `proxy-public`, port `80`, and no `autohttps` objects.
- Helm release `community-jhub-prod` is deployed in namespace `jhub-prod` at
  revision `2`.
- Production LoadBalancer IP is `149.165.152.67`.
- DNS `hub.jetstream-cloud.org` resolves through
  `hub.ancillary.projects.jetstream-cloud.org` to `149.165.152.67`.
- `http://hub.jetstream-cloud.org/hub/login` returns `308` to HTTPS.
- `https://hub.jetstream-cloud.org/hub/login` returns HTTP/2 with HSTS.
- `https://hub.jetstream-cloud.org/hub/oauth_login` redirects to CILogon with
  callback `https://hub.jetstream-cloud.org/hub/oauth_callback` and ACCESS IdP
  selected.
- Production pods are running: `autohttps`, `binderhub`, `docker-api`, `hub`,
  `proxy`, `user-placeholder`, and both `user-scheduler` pods.
- Browser automation is blocked in this shell because `node` is unavailable for
  `browser-tools`, and the only DevTools endpoint is Logseq, which does not
  support creating new browser targets.
- Operator confirmed ACCESS login works.
- Production user pods `jupyter-julianp-access-ci-org---ffd6060c` and
  `jupyter-zegraber-access-ci-org---f53a2539` are `Running` and `Ready`.
- User pods run CPU image `quay.io/jupyter/scipy-notebook:python-3.13.12` on
  the `user-cpu` node group.
- User pods mount PVC `community-jhub-user-homes` at `/home/jovyan` with
  per-user `subPath` values.
- Recent events show the CephFS home volume attached and notebook containers
  started without current spawn errors.
- OpenCode API spawn for `lenacoke@access-ci.org` created pod
  `jupyter-lenacoke-access-ci-org---26f326a3`; pod was `Running` and `Ready`.
- OpenCode pod used image
  `registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/imgs/opencode@sha256:3c53048098cb3a2acd02f75b2fa65ed8a53cd610c40694b819f0d57f5e492f9f`,
  label `community-profile=opencode`, `user-cpu` node group, and static home
  PVC `community-jhub-user-homes`.
- OpenCode pod endpoint `http://127.0.0.1:7681/` returned `200` and contained
  terminal/ttyd content.
- Custom-image API spawn for `nsmith1@access-ci.org` created pod
  `jupyter-nsmith1-access-ci-org---3a987bb0`; pod was `Running` and `Ready`.
- Custom-image pod used `quay.io/jupyter/minimal-notebook:python-3.13.12`,
  `user-cpu` node group, and static home PVC `community-jhub-user-homes`.
- BinderHub smoke fixture branch `feat/community-binderhub-smoke` was pushed to
  `hubs/imgs`; GitLab MR
  https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/imgs/-/merge_requests/6
  is open for the fixture.
- GitLab Markdown rendering was verified before creating the smoke fixture MR.
- BinderHub direct build used provider `gl`, repo
  `jetstream-cloud/jetstream2/eot/hubs/imgs`, ref
  `feat/community-binderhub-smoke`, and commit `cfdf14e`.
- BinderHub built from `quay.io/jupyter/minimal-notebook:python-3.13.12`,
  pushed to
  `registry-community-build.registry-community-build.svc.cluster.local/community/build-jetstream-5f-2dcloud-2djetstream2-2deot-2dhubs-2dimgs-aff26b:cfdf14e62762515fab7e495b3787421b56f15f1833db363d51db6276718786ae`,
  and launched pod `jupyter-jetstream-cloud-2-eot-hubs-imgs-tv9wje64`.
- BinderHub-launched pod was `Running` and `Ready`, used the built registry
  image, mounted static home PVC `community-jhub-user-homes`, and contained
  marker file `/usr/local/share/community-binderhub-smoke.txt`.
- Cleanup stopped only validation servers for `lenacoke@access-ci.org`,
  `nsmith1@access-ci.org`, and `jetstream-cloud-2-eot-hubs-imgs-tv9wje64`.
  Active production user pods for `julianp` and `zegraber` remained running.
- Product gap: BinderHub supports GitLab provider `gl`, but the current
  `jupyterhub-fancy-profiles` image-build UI hardcodes GitHub provider `gh`.
  The GitLab smoke validates BinderHub service/build/push/launch, not a
  GitLab-selectable UI flow.

### Part 4: GitOps Handoff
Goal: Add production GitOps only after direct-Helm production acceptance.

Status: active

Red Test:
- Community GitOps project lacks `jhub-prod` destination and prod app.

Green Test:
- GitOps app renders and is ready for operator-approved sync.

Steps:
- [ ] Add `jhub-prod` destination to community project.
- [ ] Add `community-jhub-prod` ArgoCD application.
- [ ] Update GitOps validation expectations.
- [ ] Validate GitOps CUE and cluster-root checks.
- [ ] Create MR text only after GitLab Markdown rendering is verified.

Validation/Evidence:
- Pending.

## Step Log
- 2026-05-13T01:12:03Z | created production hub implementation plan | status=active | evidence=current repo and live checks show prod DNS resolves but no service answers; no `jhub-prod` namespace exists
- 2026-05-13T01:19:04Z | added and validated production config overlays and production BinderHub/build secrets | status=active | evidence=prod render passed image-source validation; CUE validation passed; BinderHub prod token pair matches; prod manifests target `jhub-prod`; exact-value secret scan clean
- 2026-05-13T01:31:22Z | created production Manila share, CephX access, and static storage manifests; applied prod namespace, PVs, Ceph secret, and homes PVC | status=active | evidence=homes PVC Bound; DB PV Available and waiting for Helm-created `hub-db-dir` PVC
- 2026-05-13T01:31:29Z | added direct-Helm HTTP bootstrap overlay for prod LoadBalancer allocation | status=active | evidence=bootstrap render passed image-source validation and has no `autohttps` objects
- 2026-05-13T01:36:58Z | deployed production hub, updated DNS, enabled HTTPS, and verified CILogon redirect | status=active | evidence=Helm revision `2` deployed; both PVCs Bound; DNS resolves to `149.165.152.67`; HTTPS and OAuth redirect work
- 2026-05-13T01:43:18Z | requested operator ACCESS login/spawn validation and monitored for singleuser pods | status=blocked | evidence=no `component=singleuser-server` pods appeared during 24 checks over roughly 2 minutes
- 2026-05-13T02:09:51Z | verified operator ACCESS login and CPU profile spawn | status=active | evidence=two production singleuser pods Running/Ready on `user-cpu`; CPU image and static home PVC mount verified
- 2026-05-13T02:55:12Z | verified production OpenCode, custom image, and BinderHub build paths; opened smoke fixture MR | status=active | evidence=OpenCode ttyd returned `200`; custom image pod Ready; BinderHub built, pushed, and launched registry image; validation servers cleaned up
- 2026-05-13T02:57:38Z | created config MR after GitLab Markdown rendering verification | status=active | evidence=https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/69

## Validation
Planned commands:
```bash
./scripts/validate_cue.sh
helm template community-jhub-prod jupyterhub/jupyterhub --version 4.3.4 --namespace jhub-prod ...
python3 scripts/validate_image_sources.py /tmp/community-jhub-prod.yaml
kubectl -n jhub-prod get pods,pvc,svc
curl -skI https://hub.jetstream-cloud.org/hub/
```

## Risks
- Risk: Production DNS currently points at an IP that does not answer.
  Mitigation: deploy first, capture the real LoadBalancer IP, then update DNS.
- Risk: BinderHub/build manifests have hardcoded `jhub-test`.
  Mitigation: create production-specific manifests or templates before prod use.
- Risk: Manila or Cinder quota blocks storage creation.
  Mitigation: stop before deployment and record exact quota/resource blocker.
- Risk: GitOps takes over before prod acceptance.
  Mitigation: defer ArgoCD app sync until direct Helm path is verified.

## Publish Targets
- Local Markdown: canonical at `docs/community-prod-hub-implementation-plan.md`.
- GitLab config/GitOps MRs: draft from this plan only after validation passes and
  Markdown rendering is verified.

## Handoff
Next step is operator review and explicit merge of the config MR. After that MR
merges, add the Helm-only GitOps handoff MR.
