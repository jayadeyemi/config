---
schema_version: 1
plan_id: community-hub-test-helm-smoke
title: Community Hub Test Helm Smoke
status: done
created_at_utc: 2026-05-06T11:50:33Z
updated_at_utc: 2026-05-06T12:57:31Z
default_destination: local_markdown
publish_policy: draft_then_ask
update_cadence: every_small_step
targets:
  local_path: docs/community-hub-test-helm-smoke-implementation-plan.md
  logseq_page: null
  github_issue: null
  gitlab_issue: null
  github_pr: null
  gitlab_mr: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/55
---
# Community Hub Test Helm Smoke

## Summary
Prepare `hub-test` for direct Helm smoke deployment on the live Community Hub
cluster while the JupyterHub app stabilizes outside GitOps. Use Dummy auth,
static Cinder-backed Hub DB storage, HTTP-only LoadBalancer smoke, and no
dynamic user PVCs.

## Problem
The Community Hub GitOps path is not stable enough for `hub-test` yet. The
direct Helm smoke path is now live with Dummy auth, static Hub DB storage, and
no dynamic user PVCs. The smoke overlay includes an anonymous XSRF source-IP
workaround because Octavia and kube-proxy presented different private source
IPs between anonymous login GET and POST requests.

## Success Criteria
- [x] `projects/community/secrets/test.sops.yaml` exists and decrypts.
- [x] `projects/community/values/test-helm-smoke.yaml` disables HTTPS for first HTTP smoke.
- [x] Rendered `hub-test` Helm manifests pass image-source validation.
- [x] Rendered `hub-test` Helm manifests create no dynamic user PVCs.
- [x] Rendered Hub DB PVC is `jhub-test/hub-db-dir` with `storageClassName: ""`.
- [x] Live kube API is reachable through refreshed Magnum kubeconfig.
- [x] Static Cinder volume and PV are created for `jhub-test/hub-db-dir`.
- [x] Helm deploy succeeds for release `community-jhub-test` in namespace `jhub-test`.
- [x] `proxy-public` gets a LoadBalancer IP and Dummy-auth smoke login works.

## Out Of Scope
- ACCESS/CILogon OAuth deployment.
- DNS and TLS for `hub-test.jetstream-cloud.org`.
- GitOps JupyterHub application sync.
- Object-storage-backed user homes.
- Registry-cache sync.
- Monitoring CRD remediation unless it blocks the hub smoke deploy.

## Constraints
- Read and follow repo `AGENTS.md` before implementation.
- Do not merge any MR without explicit operator instruction.
- Never use Docker Hub images.
- Keep `singleuser.storage.type: none`.
- Keep `hub.db.type: sqlite-pvc` with `hub.db.pvc.storageClassName: ""`.
- Do not create the Cinder volume or run Helm while kube API returns `no route to host`.
- Verify GitLab Markdown rendering before MR descriptions or comments are created or updated.

## Parts

### Part 1: Smoke Values And Secrets
Goal: Add Dummy-auth and HTTP-only smoke overlays without plaintext secrets.

Status: done

Red Test:
- `test -f projects/community/secrets/test.sops.yaml` fails.
- Helm render with only `base.yaml` and `test.yaml` still uses Generic OAuth and HTTPS.

Green Test:
- `sops -d projects/community/secrets/test.sops.yaml >/dev/null` passes.
- Helm render uses Dummy auth and `proxy.https.enabled=false` for smoke.

Steps:
- [x] Add `projects/community/values/test-helm-smoke.yaml`.
- [x] Generate `hub.cookieSecret`, `proxy.secretToken`, and Dummy auth password.
- [x] Encrypt `projects/community/secrets/test.sops.yaml` with repo SOPS policy.
- [x] Validate SOPS decrypt without printing secrets.
- [x] Render chart with base, test, smoke, and decrypted secret overlays.

Validation/Evidence:
- `sops -d projects/community/secrets/test.sops.yaml >/dev/null` passed.
- `helm template community-jhub-test jupyterhub/jupyterhub --version 4.3.4 ...` rendered 24 resources.
- `scripts/validate_image_sources.py "$tmpdir/render.yaml"` passed.
- Sanitized render inspection found Dummy auth, one PVC, no dynamic user claims, and `proxy-public` port `80`.

### Part 2: Static Hub DB Storage
Goal: Bind the chart Hub DB PVC to a retained static Cinder volume.

Status: done

Red Test:
- `kubectl get --raw=/readyz` with refreshed Magnum kubeconfig fails.

Green Test:
- Cinder volume `community-hub-test-hub-db` exists.
- PV `community-hub-test-hub-db` is Bound to `jhub-test/hub-db-dir`.

Steps:
- [x] Confirm rendered Hub DB PVC name is `hub-db-dir`.
- [x] Restore kube API reachability.
- [x] Create Cinder volume `community-hub-test-hub-db` size `1Gi`.
- [x] Add static PV manifest using the created Cinder volume UUID.
- [x] Apply the static PV and verify it is Available/Bound.

Validation/Evidence:
- `helm template ...` showed PVC `hub-db-dir` with `storageClassName: ""`.
- `curl -k https://149.165.155.173:6443/readyz` failed to connect.
- Refreshed Magnum kubeconfig still failed with `dial tcp 149.165.155.173:6443: connect: no route to host`.
- `openstack coe cluster show community-hub` returned `UPDATE_COMPLETE`, `HEALTHY`, and `https://149.165.155.173:6443`, but refreshed kubeconfig `/readyz` still failed with `no route to host`.
- Refreshing the existing floating IP association for `149.165.155.173` restored `/readyz`; `curl -k https://149.165.155.173:6443/readyz` returned `ok`.
- Cinder volume `community-hub-test-hub-db` exists with UUID `0745700d-0f04-4d08-9a44-e27705f6d816`, size `1Gi`, status `in-use`.
- Static PV manifest exists at `projects/community/storage/hub-test-hub-db-pv.yaml` and uses the real Cinder volume UUID.
- `kubectl apply --dry-run=server -f projects/community/storage/hub-test-hub-db-pv.yaml` passed.
- `kubectl apply -f projects/community/storage/hub-test-hub-db-pv.yaml` created PV `community-hub-test-hub-db`; initial phase was `Available`.

### Part 3: Helm Deploy And Smoke
Goal: Deploy `community-jhub-test` by Helm and run an infrastructure smoke test.

Status: done

Red Test:
- `kubectl -n jhub-test get all,pvc` reports no resources.

Green Test:
- Hub, proxy, and user scheduler pods are Ready.
- `proxy-public` has a LoadBalancer IP.
- Dummy login as `admin` can spawn the CPU profile.
- No user PVCs are created.

Steps:
- [x] Run `helm upgrade --install community-jhub-test`.
- [x] Verify pods, services, and PVCs.
- [x] Smoke login with Dummy auth.
- [x] Verify CPU profile user pod schedules on `user-cpu`.
- [x] Record LoadBalancer IP for later DNS/TLS.

Validation/Evidence:
- Helm release `community-jhub-test` is `deployed` at revision `2` in namespace `jhub-test`.
- `proxy-public` has LoadBalancer IP `149.165.172.255`.
- Hub, proxy, user scheduler, placeholder, and `jupyter-admin` pods are Running.
- PVC `jhub-test/hub-db-dir` is Bound to PV `community-hub-test-hub-db`.
- Public LoadBalancer Dummy-auth login returned HTTP statuses `302,302,302,302,302,200`.
- `jupyter-admin` is Ready on node `community-hub-y7s56dmcbd2n-user-cpu-2pc2m-swg6g`, node group `user-cpu`.

## Step Log
- 2026-05-06T11:50:33Z | Plan created. | status=draft | evidence=local draft
- 2026-05-06T11:51:59Z | replaced scaffold with Dummy-auth static-PV Helm smoke plan and recorded API blocker | status=blocked | evidence=API endpoint 149.165.155.173:6443 returns no route to host
- 2026-05-06T11:54:53Z | added smoke values and encrypted SOPS smoke secret | status=blocked | evidence=sops decrypt passed without printing secret values
- 2026-05-06T11:56:48Z | rendered smoke Helm stack and validated image/storage behavior | status=blocked | evidence=image-source check passed; render has one `jhub-test/hub-db-dir` PVC with empty storage class and no user PVCs
- 2026-05-06T11:58:31Z | updated community hub docs for direct Helm smoke path and static PV gate | status=blocked | evidence=docs/community-jupyterhub-plan.md; projects/community/README.md
- 2026-05-06T11:59:50Z | rechecked live API reachability and kept live mutation blocked | status=blocked | evidence=Magnum `UPDATE_COMPLETE`/`HEALTHY`; `/readyz` failed with `no route to host`
- 2026-05-06T12:00:56Z | replaced validation placeholders with executable temp-file commands and fixed handoff wording | status=blocked | evidence=docs/community-hub-test-helm-smoke-implementation-plan.md
- 2026-05-06T12:01:59Z | removed remaining placeholder marker from validation evidence | status=blocked | evidence=no rendered-yaml placeholder remains in new plan
- 2026-05-06T12:04:41Z | rendered changed Markdown and MR description through GitLab Markdown API | status=blocked | evidence=expected headings rendered for implementation plan, main checklist, README, and MR description
- 2026-05-06T12:07:59Z | opened config MR for repo-side Helm smoke work | status=blocked | evidence=https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/55; pipeline `success`; mergeability still `checking`
- 2026-05-06T12:36:52Z | restored live kube API reachability by refreshing the existing API floating IP association | status=active | evidence=`curl -k https://149.165.155.173:6443/readyz` returned `ok`; replacement FIP allocation failed because public network had no free addresses
- 2026-05-06T12:39:29Z | created the static Cinder volume and added the PV manifest with the real volume UUID | status=active | evidence=volume `0745700d-0f04-4d08-9a44-e27705f6d816`; `projects/community/storage/hub-test-hub-db-pv.yaml`
- 2026-05-06T12:40:39Z | applied the static PV to the live cluster | status=active | evidence=PV `community-hub-test-hub-db` exists and is reserved for `jhub-test/hub-db-dir`
- 2026-05-06T12:56:29Z | upgraded the live Helm release with the smoke-only anonymous XSRF source-IP fix | status=active | evidence=Helm revision `2`; Hub rollout successful
- 2026-05-06T12:57:31Z | completed public Dummy-auth login and CPU profile spawn smoke | status=done | evidence=public login statuses `302,302,302,302,302,200`; `jupyter-admin` Ready on node group `user-cpu`; only PVC is `hub-db-dir`

## Validation
Completed repo-side commands:
```bash
python3 "$CODEX_HOME/skills/implementation-plan/scripts/plan_doc.py" validate docs/community-hub-test-helm-smoke-implementation-plan.md
git diff --check

tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT
sops -d projects/community/secrets/test.sops.yaml > "$tmpdir/test-secret.yaml"
helm template community-jhub-test jupyterhub/jupyterhub \
  --version 4.3.4 \
  --namespace jhub-test \
  --values projects/community/values/base.yaml \
  --values projects/community/values/test.yaml \
  --values projects/community/values/test-helm-smoke.yaml \
  --values "$tmpdir/test-secret.yaml" \
  > "$tmpdir/render.yaml"
scripts/validate_image_sources.py "$tmpdir/render.yaml"
```

Completed live commands:
```bash
kubectl get --raw=/readyz
kubectl get pv community-hub-test-hub-db
kubectl -n jhub-test get pods,svc,pvc -o wide
helm status community-jhub-test -n jhub-test
```

## Risks
- Risk: Magnum reports the cluster healthy while the public API endpoint is unreachable.
  Mitigation: Refreshing the existing API floating IP association restored `/readyz`.
- Risk: Dummy auth could be mistaken for production-ready auth.
  Mitigation: Keep it in `test.sops.yaml` and docs as smoke-only.
- Risk: Static PV manifest needs the created Cinder volume UUID.
  Mitigation: PV manifest uses real Cinder volume UUID `0745700d-0f04-4d08-9a44-e27705f6d816`.
- Risk: HTTP-only smoke is not user-ready.
  Mitigation: Use only LoadBalancer-IP smoke; add DNS/TLS in a follow-up.
- Risk: The smoke XSRF workaround lowers anonymous-login source-IP specificity.
  Mitigation: Keep the workaround only in `test-helm-smoke.yaml` with Dummy auth.

## Publish Targets
- Local Markdown: canonical.
- GitLab MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/55

## Handoff
`hub-test` is live through direct Helm at LoadBalancer IP `149.165.172.255`.
Next work is ACCESS/OIDC, static CephFS/Manila-backed user homes with object
scratch/export, and a GitOps promotion path after the Helm smoke remains stable.
