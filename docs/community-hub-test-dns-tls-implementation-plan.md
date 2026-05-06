---
schema_version: 1
plan_id: community-hub-test-dns-tls
title: Community Hub Test DNS TLS Smoke
status: done
created_at_utc: 2026-05-06T13:32:53Z
updated_at_utc: 2026-05-06T13:51:52Z
default_destination: local_markdown
publish_policy: draft_then_ask
update_cadence: every_small_step
targets:
  local_path: docs/community-hub-test-dns-tls-implementation-plan.md
  logseq_page: null
  github_issue: null
  gitlab_issue: null
  github_pr: null
  gitlab_mr: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/57
---
# Community Hub Test DNS TLS Smoke

## Summary
Move live `hub-test` from LoadBalancer-IP HTTP smoke to public DNS and HTTPS.
Keep the deployment Helm-only until it is stable enough for GitOps.

## Problem
`hub-test` is live through direct Helm at LoadBalancer IP `149.165.172.255`.
The user-facing hostname `hub-test.jetstream-cloud.org` resolves through
`hub-test.ancillary.projects.jetstream-cloud.org`, but the Designate A record
still points at old IP `149.165.154.156`. The Helm smoke overlay also disables
HTTPS, so public TLS cannot be issued or tested yet.

## Success Criteria
- [x] `hub-test.jetstream-cloud.org` CNAME is confirmed.
- [x] `hub-test.ancillary.projects.jetstream-cloud.org` A record points to `149.165.172.255`.
- [x] Helm render with TLS overlay passes image-source validation.
- [x] Helm render keeps only the static Hub DB PVC and creates no user PVCs.
- [x] Live `community-jhub-test` Helm release deploys with HTTPS enabled.
- [x] https://hub-test.jetstream-cloud.org/hub/login works without `curl -k`.
- [x] Dummy-auth smoke login works through HTTPS.

## Out Of Scope
- ACCESS/CILogon OAuth deployment.
- Production hostname `hub.jetstream-cloud.org`.
- GitOps JupyterHub application sync.
- Object-storage-backed user homes.
- Registry-cache sync or runtime mirror adoption.
- Replacing the existing static Hub DB PV.

## Constraints
- Read and follow repo `AGENTS.md` before implementation.
- Do not merge any MR without explicit operator instruction.
- Never use Docker Hub images.
- Keep `singleuser.storage.type: none`.
- Keep `hub.db.type: sqlite-pvc` with `hub.db.pvc.storageClassName: ""`.
- Use direct Helm for `hub-test` until the JupyterHub path is stable.
- Do not print decrypted SOPS secret values.
- Verify GitLab Markdown rendering before MR descriptions or comments are created or updated.

## Parts

### Part 1: Repo Overlay And Documentation
Goal: Add the TLS smoke overlay and document the exact DNS/Helm path.

Status: done

Red Test:
- `test -f projects/community/values/test-helm-tls-smoke.yaml` fails.
- README examples only describe HTTP smoke.

Green Test:
- Helm render with `test-helm-tls-smoke.yaml` creates `autohttps` and service port `443`.
- Community Hub docs name the CNAME target, A record target, and overlay order.

Steps:
- [x] Confirm current branch and repo state are clean.
- [x] Add `projects/community/values/test-helm-tls-smoke.yaml`.
- [x] Update `projects/community/README.md`.
- [x] Update `docs/community-jupyterhub-plan.md`.

Validation/Evidence:
- `hub-test.jetstream-cloud.org` is confirmed as a CNAME to `hub-test.ancillary.projects.jetstream-cloud.org`.
- TLS overlay exists at `projects/community/values/test-helm-tls-smoke.yaml`.
- README documents the overlay order, CNAME target, and desired A record target.

### Part 2: Render Validation
Goal: Prove the TLS overlay is safe before live DNS or Helm mutation.

Status: done

Red Test:
- Helm render without TLS overlay has only HTTP port `80`.

Green Test:
- Rendered manifests pass image-source validation.
- Rendered manifests keep one PVC, `hub-db-dir`.
- Rendered manifests include no user PVC claims.
- Rendered `proxy-public` exposes HTTP `80` and HTTPS `443`.

Steps:
- [x] Decrypt `test.sops.yaml` to a temporary file.
- [x] Render Helm with base, test, smoke, TLS smoke, and secret overlays.
- [x] Run image-source validation.
- [x] Inspect sanitized render for PVC and service behavior.

Validation/Evidence:
- `scripts/validate_image_sources.py "$tmpdir/render.yaml"` passed.
- Rendered resources: `31`.
- Rendered PVCs: `hub-db-dir` with `storageClassName: ""`.
- Rendered user PVC claim refs: none.
- Rendered `proxy-public` ports: `https:443` and `http:80`.
- Rendered `autohttps` images: `public.ecr.aws/docker/library/traefik:v3.6.12` and `quay.io/jupyterhub/k8s-secret-sync:4.3.4`.

### Part 3: Designate DNS Update
Goal: Point the CNAME target at the live `proxy-public` LoadBalancer IP.

Status: done

Red Test:
- `dig +short hub-test.ancillary.projects.jetstream-cloud.org A` returns `149.165.154.156`.

Green Test:
- `dig +short hub-test.ancillary.projects.jetstream-cloud.org A` returns `149.165.172.255`.
- `dig +short hub-test.jetstream-cloud.org A` returns `149.165.172.255`.

Steps:
- [x] Confirm current recordset value.
- [x] Update Designate recordset `b6b13b5f-362e-40ab-97df-aabfeb06c1b0`.
- [x] Wait for DNS resolution to return `149.165.172.255`.

Validation/Evidence:
- Before update, recordset `hub-test.ancillary.projects.jetstream-cloud.org.` had record `149.165.154.156`.
- `openstack recordset set --record 149.165.172.255 ...` accepted the change.
- After update, Designate recordset status is `ACTIVE` with record `149.165.172.255`.
- `dig +short hub-test.ancillary.projects.jetstream-cloud.org A` returns `149.165.172.255`.
- `dig +short hub-test.jetstream-cloud.org A` returns `149.165.172.255`.

### Part 4: Live Helm TLS Upgrade
Goal: Enable JupyterHub chart autohttps on the live `hub-test` release.

Status: done

Red Test:
- `helm status community-jhub-test -n jhub-test` shows HTTP-only revision `2`.

Green Test:
- Helm upgrade succeeds.
- `autohttps` rollout completes.
- `proxy-public` keeps LoadBalancer IP `149.165.172.255`.

Steps:
- [x] Fetch a fresh Magnum kubeconfig.
- [x] Run `helm upgrade` with the TLS overlay.
- [x] Verify pods, services, PVCs, and Helm status.
- [x] Capture autohttps logs if TLS issuance needs troubleshooting.

Validation/Evidence:
- Helm upgrade completed at revision `3`.
- `kubectl -n jhub-test rollout status deploy/autohttps --timeout=5m` passed.
- `proxy-public` retained LoadBalancer IP `149.165.172.255`.
- Service `proxy-public` exposes `443:31025/TCP` and `80:32665/TCP`.
- PVC `jhub-test/hub-db-dir` is still Bound to PV `community-hub-test-hub-db`.

### Part 5: HTTPS Smoke
Goal: Prove the public HTTPS endpoint and Dummy auth path work.

Status: done

Red Test:
- `curl -I https://hub-test.jetstream-cloud.org/hub/login` fails before TLS is enabled or propagated.

Green Test:
- `curl -I https://hub-test.jetstream-cloud.org/hub/login` succeeds without `-k`.
- Dummy-auth login through HTTPS reaches the Hub UI.

Steps:
- [x] Check HTTP redirect behavior.
- [x] Check HTTPS with real certificate validation.
- [x] Run Dummy-auth HTTPS login smoke without printing secrets.
- [x] Update evidence in this plan and the main Community Hub tracker.

Validation/Evidence:
- `curl -I http://hub-test.jetstream-cloud.org/hub/login` returns `308 Permanent Redirect` to HTTPS.
- `curl -I https://hub-test.jetstream-cloud.org/hub/login` succeeds without `-k` and returns `x-jupyterhub-version: 5.4.5`.
- Dummy-auth HTTPS login as `admin` returned status chain `302,302,302,302,302,200`.
- Dummy-auth HTTPS login final URL was https://hub-test.jetstream-cloud.org/user/admin/lab.

## Step Log
- 2026-05-06T13:32:53Z | created DNS/TLS smoke plan after config MR `!56` merged | status=active | evidence=`hub-test` LoadBalancer IP is `149.165.172.255`; CNAME target A record still resolves to `149.165.154.156`
- 2026-05-06T13:33:47Z | added Helm-only TLS smoke overlay | status=active | evidence=`projects/community/values/test-helm-tls-smoke.yaml`
- 2026-05-06T13:34:55Z | documented DNS/TLS smoke overlay order and DNS targets | status=active | evidence=`projects/community/README.md`
- 2026-05-06T13:35:22Z | updated main Community Hub tracker for confirmed `hub-test` DNS | status=active | evidence=`docs/community-jupyterhub-plan.md`
- 2026-05-06T13:36:27Z | rendered Helm with TLS overlay and validated image/storage behavior | status=active | evidence=image-source check passed; render has one static Hub DB PVC, no user PVCs, `autohttps`, and `proxy-public` ports `443`/`80`
- 2026-05-06T13:39:55Z | updated Designate A record for `hub-test` CNAME target and verified public DNS | status=active | evidence=recordset `b6b13b5f-362e-40ab-97df-aabfeb06c1b0` is `ACTIVE`; A record resolves to `149.165.172.255`
- 2026-05-06T13:41:28Z | upgraded live `community-jhub-test` Helm release with TLS overlay | status=active | evidence=Helm revision `3`; `autohttps` rolled out; `proxy-public` retained `149.165.172.255`; only PVC is `hub-db-dir`
- 2026-05-06T13:42:51Z | verified public HTTPS and Dummy-auth login smoke | status=done | evidence=`curl` HTTPS check passed without `-k`; login status chain `302,302,302,302,302,200`; final URL `/user/admin/lab`
- 2026-05-06T13:43:19Z | updated README with live DNS/TLS smoke evidence | status=done | evidence=`projects/community/README.md`
- 2026-05-06T13:43:44Z | updated main tracker to mark dynamic user PVC validation complete | status=done | evidence=render has no user PVC claim refs; live namespace only has PVC `hub-db-dir`
- 2026-05-06T13:45:08Z | ran final repo render and live smoke validation | status=done | evidence=plan validation passed; `git diff --check` passed; render validation passed; live DNS, Helm, PVC, and HTTPS checks passed
- 2026-05-06T13:46:12Z | fixed URL formatting from writing-style linter warnings | status=done | evidence=URLs use bare GitLab Markdown style instead of code font
- 2026-05-06T13:46:52Z | fixed remaining backticked URL style warnings in touched docs | status=done | evidence=`docs/community-jupyterhub-plan.md`; `projects/community/README.md`
- 2026-05-06T13:48:37Z | rendered changed Markdown files and MR description through GitLab Markdown API | status=done | evidence=implementation plan, main tracker, README, and MR description rendered non-empty HTML with expected headings
- 2026-05-06T13:51:52Z | opened GitLab MR for the DNS/TLS smoke artifacts | status=done | evidence=https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/57

## Validation
Completed repo-side commands:

```bash
python3 /home/exouser/.codex/skills/implementation-plan/scripts/plan_doc.py validate docs/community-hub-test-dns-tls-implementation-plan.md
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
  --values projects/community/values/test-helm-tls-smoke.yaml \
  --values "$tmpdir/test-secret.yaml" \
  > "$tmpdir/render.yaml"
scripts/validate_image_sources.py "$tmpdir/render.yaml"
```

Repo-side outcomes:

- Plan validation returned `{"valid": true, "errors": []}`.
- `git diff --check` returned no issues.
- Rendered resources: `31`.
- Rendered PVCs: `hub-db-dir` with `storageClassName: ""`.
- Rendered user PVC claim refs: none.
- Rendered `proxy-public` ports: `https:443` and `http:80`.
- Rendered `autohttps` images: `public.ecr.aws/docker/library/traefik:v3.6.12` and `quay.io/jupyterhub/k8s-secret-sync:4.3.4`.

Completed live commands:

```bash
openstack recordset set \
  --record 149.165.172.255 \
  9573a923-4c06-4408-b24f-b0958fb2e474 \
  b6b13b5f-362e-40ab-97df-aabfeb06c1b0

helm upgrade community-jhub-test jupyterhub/jupyterhub \
  --version 4.3.4 \
  --namespace jhub-test \
  --values projects/community/values/base.yaml \
  --values projects/community/values/test.yaml \
  --values projects/community/values/test-helm-smoke.yaml \
  --values projects/community/values/test-helm-tls-smoke.yaml \
  --values "$tmpdir/test-secret.yaml" \
  --wait \
  --timeout 10m

dig +short hub-test.jetstream-cloud.org A
dig +short hub-test.ancillary.projects.jetstream-cloud.org A
helm status community-jhub-test -n jhub-test
kubectl -n jhub-test get svc proxy-public
kubectl -n jhub-test get pvc
curl -sS -o /dev/null -w '%{http_code} %{url_effective}\n' https://hub-test.jetstream-cloud.org/hub/login
```

Live outcomes:

- `hub-test.jetstream-cloud.org` A record resolves to `149.165.172.255`.
- `hub-test.ancillary.projects.jetstream-cloud.org` A record resolves to `149.165.172.255`.
- Helm release `community-jhub-test` is `deployed` at revision `3`.
- `proxy-public` exposes `https:443` and `http:80` on `149.165.172.255`.
- Live PVC count in namespace `jhub-test` is `1`.
- HTTPS login endpoint returned `200 https://hub-test.jetstream-cloud.org/hub/login`.
- GitLab Markdown API rendered the implementation plan, main tracker, README, and MR description with non-empty HTML.
- Writing-style linter returned warn-only passive-voice warnings and no remaining backticked URL warnings.

## Risks
- Risk: DNS update points public traffic at the wrong LoadBalancer IP.
  Mitigation: Check `proxy-public` immediately before updating Designate.
- Risk: autohttps image or helper image violates registry policy.
  Mitigation: Render and run `scripts/validate_image_sources.py` before live upgrade.
- Risk: ACME issuance fails or rate-limits.
  Mitigation: Keep the HTTP smoke path rollback available by removing the TLS overlay from Helm upgrade.
- Risk: Dummy auth could be mistaken for production-ready auth.
  Mitigation: Keep Dummy auth only in the Helm smoke overlay and document it as smoke-only.

## Publish Targets
- Local Markdown: canonical.
- GitLab MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/57

## Handoff
Current target is a repo MR plus live smoke evidence for
https://hub-test.jetstream-cloud.org/hub/login. Do not merge the MR without
explicit operator instruction.
