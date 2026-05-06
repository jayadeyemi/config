---
schema_version: 1
plan_id: community-cilogon
title: Jetstream2 DataHub & Workbench CILogon
status: blocked
created_at_utc: 2026-05-06T12:46:56Z
updated_at_utc: 2026-05-06T22:02:12Z
default_destination: local_markdown
publish_policy: draft_then_ask
update_cadence: every_small_step
targets:
  local_path: docs/community-cilogon-implementation-plan.md
  logseq_page: null
  github_issue: null
  gitlab_issue: null
  github_pr: null
  gitlab_mr: null
---
# Jetstream2 DataHub & Workbench CILogon

## Summary
Use approved test and prod CILogon OIDC clients for the public service
`Jetstream2 DataHub & Workbench`. Start with `hub-test` only, then promote prod
after ACCESS login and spawn are verified. Current blocker: encrypted OAuth
fields in the saved overlays are malformed placeholders and must be replaced
with the approved client ID/secret values before live Helm upgrade. The test
client ID is known, but its one-time secret was not recovered. `hub-test`
therefore stays on Dummy auth until CILogon reissues, regenerates, or replaces
the test client.

## Problem
The community hub has a live `jhub-test` Helm release with static Hub DB storage
and DNS pointed at the current LoadBalancer IP. The approved CILogon clients can
replace Dummy auth after the encrypted client ID/secret values are repaired.
The existing `projects/community/secrets/test.sops.yaml` remains Dummy-auth
smoke and must not be overwritten.

## Success Criteria
- [x] Direct CILogon test client is approved for `Jetstream2 DataHub & Workbench Test`.
- [x] Direct CILogon prod client is approved for `Jetstream2 DataHub & Workbench`.
- [x] ACCESS COmanage OIDC client-management access request is drafted.
- [x] Hub values target `CILogonOAuthenticator` with ACCESS IdP `https://access-ci.org/idp`.
- [ ] `projects/community/secrets/test-access.sops.yaml` decrypts and supplies approved test OAuth/runtime/access-control values.
- [ ] `projects/community/secrets/prod-access.sops.yaml` decrypts and supplies approved prod OAuth/runtime values.
- [x] Existing Dummy smoke `projects/community/secrets/test.sops.yaml` remains intact.
- [x] Test ACCESS allowlist/admin users are configured.
- [ ] Test ACCESS-backed Helm render passes with approved OAuth values.
- [ ] Live `hub-test` upgrade to ACCESS/CILogon succeeds.
- [ ] `hub-test` public HTTP/HTTPS path works.
- [ ] Allowlisted ACCESS user logs in and spawns CPU profile.
- [ ] Non-allowlisted ACCESS user is denied.
- [x] `docs/community-jupyterhub-plan.md` reflects completed CILogon plan progress.
- [ ] MR description/comment Markdown is rendered through GitLab before create/update.

## Out Of Scope
- Prod JupyterHub deployment or Argo CD JupyterHub Application sync.
- DNS, TLS issuance, static Hub DB PV creation, and object-storage user homes.
- Replacing Dummy auth smoke overlay.
- Keystone allocation/group lookup or self-service access workflow.

## Constraints
- Use the visible research browser at `http://127.0.0.1:9444`; do not use the old `browser-start.js` path that targets `:9222`.
- Operator completes ACCESS login and MFA in the visible browser.
- Do not print, paste, log, or commit client secrets in plaintext.
- Never send email directly from automation; write drafts for operator send.
- Do not deploy live ACCESS auth until encrypted client ID and client secret sanity checks pass.
- Keep `hub-test` on Dummy auth while the test CILogon secret is missing.
- Use separate OIDC clients for test and prod.
- Use user-facing service name `Jetstream2 DataHub & Workbench`; if a form rejects `&`, use `Jetstream2 DataHub and Workbench`.
- Keep `JupyterHub` as implementation detail, not the public service name.
- Restrict/preselect ACCESS IdP `https://access-ci.org/idp`.
- Use `CILogonOAuthenticator.idps`; pinned hub image `quay.io/jupyterhub/k8s-hub:4.3.4` has `oauthenticator 17.4.0`.
- Preserve `Ancillary OpenStack project` only where it names the OpenStack project location.
- Do not merge any MR without explicit operator instruction.
- Verify GitLab Markdown rendering before MR descriptions/comments are created or updated.
- Update this plan after every small step.

## Parts

### Part 1: Browser And Docs Prep
Goal: Confirm browser path, direct CILogon path, and provider-specific Hub auth shape.

Status: active

Red Test:
- Direct CILogon registration path and `CILogonOAuthenticator.idps` support are not verified.

Green Test:
- Direct CILogon registration path and `CILogonOAuthenticator.idps` support are verified with official docs and pinned image.

Steps:
- [x] Confirm `http://127.0.0.1:9444` is the active research browser endpoint.
- [x] Open ACCESS Registry and confirm the logged-in account lacks `OIDC Clients`.
- [x] Verify direct CILogon registration is a viable request path.
- [x] Verify pinned hub image supports `CILogonOAuthenticator.idps`.
- [x] Record only non-secret registration metadata in this plan.

Validation/Evidence:
- `browser_state.py doctor --visible-only --preferred-port 9444` returned `status=ready`.
- ACCESS Registry dashboard, Services page, and dashboard search expose account, groups, and services links only; no `OIDC Clients` or configuration menu is present.
- OAuthenticator CILogon docs require registered OAuth app and `authenticator_class = "cilogon"`.
- CILogon OIDC docs provide direct app registration at `https://cilogon.org/oauth2/register`.
- `docker run --rm --entrypoint python quay.io/jupyterhub/k8s-hub:4.3.4 ...` reported `oauthenticator 17.4.0`, `jupyterhub 5.4.5`, and `has_idps True`.

### Part 2: Request Test And Prod Clients Together
Goal: Submit or prepare one coordinated request for both direct CILogon confidential clients.

Status: done

Red Test:
- No test/prod direct CILogon client requests exist for the two callback URLs.

Green Test:
- CILogon has received both client requests, or the browser is stopped on a final operator-submit page with all non-secret fields filled.

Steps:
- [x] Open `https://cilogon.org/oauth2/register` in the visible browser.
- [x] Request test client `Jetstream2 DataHub & Workbench Test`.
- [x] Set test callback URL to `https://hub-test.jetstream-cloud.org/hub/oauth_callback`.
- [x] Set test service URL to `https://hub-test.jetstream-cloud.org/`.
- [x] Request prod client `Jetstream2 DataHub & Workbench`.
- [x] Set prod callback URL to `https://hub.jetstream-cloud.org/hub/oauth_callback`.
- [x] Set prod service URL to `https://hub.jetstream-cloud.org/`.
- [x] Use scopes `openid`, `email`, and `org.cilogon.userinfo`.
- [x] Set refresh/offline access to no for v1.
- [x] Capture any returned client IDs/secrets only into direct SOPS input or local non-logged temp files.

Validation/Evidence:
- CILogon returned `Registration Successful` for test and prod on 2026-05-06.
- Returned credentials were captured from browser directly into SOPS-encrypted overlays without printing secret values.
- Later validation showed the test captured secret was malformed and the real test secret was not recoverable from local browser state, temp files, repo files, or Codex session logs.

### Part 3: Request ACCESS COmanage Permission
Goal: Request the preferred ACCESS OIDC client-management path in parallel.

Status: active

Red Test:
- The logged-in ACCESS Registry account still lacks `OIDC Clients`.

Green Test:
- Draft request to `help@cilogon.org` asks for ACCESS COmanage OIDC client-management access for this service and names `jsadmin@iu.edu` as owner of record.

Steps:
- [x] Draft request to `help@cilogon.org` with subject `ACCESS OIDC client management`.
- [x] Use affiliation `Service Provider` unless the operator supplies a more exact ACCESS track.
- [x] Include both service names and callback URLs.
- [x] Include `rcsadm@iu.edu` and `jsadmin@iu.edu` on CC.
- [x] State `jsadmin@iu.edu` is owner of record.
- [ ] Operator sends manually.

Validation/Evidence:
- Draft saved at `docs/community-cilogon-access-request-email.txt`.
- Automation did not send email.

### Part 4: ACCESS SOPS Overlays
Goal: Store OAuth/runtime/access-control values in encrypted overlays without changing the Dummy smoke secret.

Status: active

Red Test:
- `test -f projects/community/secrets/test-access.sops.yaml` and `test -f projects/community/secrets/prod-access.sops.yaml` fail.

Green Test:
- Both ACCESS SOPS overlays decrypt and contain the expected key shape.

Steps:
- [x] Generate 64-hex `hub.cookieSecret` and `proxy.secretToken` for test ACCESS overlay.
- [x] Generate 64-hex `hub.cookieSecret` and `proxy.secretToken` for prod ACCESS overlay.
- [ ] Replace malformed `hub.config.CILogonOAuthenticator.client_id` and `client_secret` for test with approved values.
- [ ] Replace malformed `hub.config.CILogonOAuthenticator.client_id` and `client_secret` for prod with approved values.
- [x] Add manual `Authenticator.allowed_users` and `Authenticator.admin_users` for v1 test access control.
- [x] Encrypt `projects/community/secrets/test-access.sops.yaml`.
- [x] Encrypt `projects/community/secrets/prod-access.sops.yaml`.
- [x] Confirm `projects/community/secrets/test.sops.yaml` remains Dummy smoke only.

Validation/Evidence:
- `projects/community/secrets/test-access.sops.yaml` decrypts and contains 64-hex runtime secrets plus `9` allowed/admin users.
- Test client ID is `cilogon:/client_id/2a1f2c0d8e36f00890e80853a01cc6c0`; test client secret is missing and cannot be reconstructed.
- `projects/community/secrets/prod-access.sops.yaml` decrypts and contains 64-hex runtime secrets.
- Sanity check found test and prod `client_id` / `client_secret` values do not look like real OAuth values; do not deploy until repaired.
- `git diff -- projects/community/secrets/test.sops.yaml` is empty; Dummy smoke secret is unchanged.

### Part 5: Hub-Test ACCESS Rollout
Goal: Upgrade live `community-jhub-test` from Dummy auth to approved ACCESS/CILogon auth.

Status: blocked

Red Test:
- Current Helm release uses `authenticator_class: dummy`.
- `curl -I http://hub-test.jetstream-cloud.org/hub/` and `curl -kI https://hub-test.jetstream-cloud.org/hub/` fail to connect.

Green Test:
- `community-jhub-test` uses `authenticator_class: cilogon`.
- Public HTTP/HTTPS reaches `/hub/`.
- Allowlisted ACCESS admin user logs in and spawns CPU profile.
- No dynamic user PVCs are created.

Steps:
- [x] Verify kube API is reachable.
- [x] Verify `jhub-test` pods are Running.
- [x] Verify static Hub DB PVC is Bound to `community-hub-test-hub-db`.
- [x] Verify DNS for `hub-test.jetstream-cloud.org` points to `149.165.172.255`.
- [ ] Repair encrypted OAuth client ID/secret values.
- [ ] Render `hub-test` with base, test, and decrypted `test-access.sops.yaml`.
- [ ] Run image-source validation and PVC inspection.
- [ ] Debug external LoadBalancer/Octavia path if HTTP/HTTPS still fail.
- [ ] Upgrade `community-jhub-test` without `values/test-helm-smoke.yaml`.
- [ ] Verify login, spawn, and access-control behavior.

Validation/Evidence:
- `kubectl get --raw=/readyz` returned `ok`.
- `kubectl get nodes -o wide` showed `3` Ready control-plane nodes, `1` Ready default worker, and `1` Ready `user-cpu` worker.
- `jhub-test` has Running hub, proxy, autohttps, user-scheduler, and placeholder pods.
- `jhub-test/hub-db-dir` is Bound to PV `community-hub-test-hub-db`.
- `proxy-public` LoadBalancer IP is `149.165.172.255`.
- DNS `hub-test.jetstream-cloud.org` resolves through `hub-test.ancillary.projects.jetstream-cloud.org` to `149.165.172.255`.
- HTTP and HTTPS external checks currently fail to connect.

### Part 6: Render, Docs, And MR
Goal: Validate ACCESS-backed manifests, update durable docs, and publish an MR without merging.

Status: blocked

Red Test:
- Helm renders do not include ACCESS secret overlays.
- `docs/community-jupyterhub-plan.md` still shows OAuth/SOPS registration as incomplete.

Green Test:
- Test/prod ACCESS-backed Helm renders pass and no tracked plaintext secret exists.
- GitLab Markdown rendering is verified before MR create/update.

Steps:
- [x] Render test ACCESS values with base, test, and decrypted `test-access.sops.yaml`.
- [x] Render prod ACCESS values with base, prod, and decrypted `prod-access.sops.yaml`.
- [x] Run image-source validation on rendered manifests.
- [x] Scan for leaked client secrets and stale legacy hub paths, excluding historical rename plan docs.
- [x] Update `docs/community-jupyterhub-plan.md` CILogon/SOPS checkboxes.
- [x] Validate this plan with `plan_doc.py`.
- [x] Commit and push branch.
- [ ] Render MR description Markdown through GitLab.
- [ ] Create or hand off MR.

Validation/Evidence:
- `plan_doc.py validate docs/community-cilogon-implementation-plan.md` passed.
- `git diff --check` passed.
- Test/prod Helm render with decrypted ACCESS overlays passed.
- Test/prod rendered image-source validation passed.
- Plaintext secret scan found no matches outside SOPS files.
- Current OAuth credential sanity check failed; rerun renders after approved values replace malformed placeholders.
- Rebased branch pushed to `origin/feat/community-cilogon-access` with `--force-with-lease`; no MR was created or merged.

## Step Log
- 2026-05-06T12:46:56Z | created community ACCESS/CILogon implementation plan from latest community-named config main | status=active | evidence=config main c3d42c6; gitops main 23c3694; worktree feat/community-cilogon-access
- 2026-05-06T12:51:56Z | opened ACCESS registry login flow in visible research browser | status=active | evidence=research browser 127.0.0.1:9444 ready; CILogon login page visible
- 2026-05-06T13:31:23Z | confirmed operator ACCESS login and recorded OIDC registration blocker | status=blocked | evidence=ACCESS Registry dashboard/services/search expose no OIDC client-management links; ACCESS docs direct absent-menu cases to help@cilogon.org with subject `ACCESS OIDC client management`
- 2026-05-06T14:26:33Z | revised plan to hybrid direct CILogon plus ACCESS COmanage request and adopted service name `Jetstream2 DataHub & Workbench` | status=active | evidence=OAuthenticator CILogon docs; CILogon direct registration docs; pinned hub image reports oauthenticator 17.4.0 with idps support
- 2026-05-06T15:05:18Z | saved ACCESS COmanage email draft for operator send and recorded `jsadmin@iu.edu` as owner of record | status=active | evidence=docs/community-cilogon-access-request-email.txt
- 2026-05-06T15:07:43Z | validated SOPS overlays, ACCESS Helm renders, image sources, plan Markdown, and plaintext secret scan | status=active | evidence=plan_doc.py valid; git diff --check clean; SOPS shape checks true; Helm/image-source validation passed; plaintext scan clean
- 2026-05-06T21:25:39Z | recorded CILogon client approval, added `9` test allowed/admin users, and blocked live upgrade on malformed stored OAuth values | status=blocked | evidence=SOPS runtime secrets valid; allowed/admin counts are 9; client_id/client_secret sanity checks failed; kube API ready; jhub-test running; DNS points to 149.165.172.255; external HTTP/HTTPS fail
- 2026-05-06T21:34:08Z | rebased CILogon branch onto latest `origin/main` and preserved live `hub-test` smoke/TLS evidence while keeping ACCESS rollout blocked | status=blocked | evidence=`git rebase origin/main`; conflict markers scan clean; branch awaits push with rewritten history
- 2026-05-06T21:35:34Z | pushed rebased CILogon branch and kept live rollout/MR creation blocked pending credential repair and Markdown render review | status=blocked | evidence=`git push --force-with-lease origin feat/community-cilogon-access`
- 2026-05-06T22:02:12Z | recorded operator email to CILogon for missing test client secret and confirmed `hub-test` remains on Dummy auth | status=blocked | evidence=test client ID known; secret unavailable locally; CILogon response required

## Validation
Planned commands:
```bash
plan_doc.py validate docs/community-cilogon-implementation-plan.md
sops -d projects/community/secrets/test-access.sops.yaml
sops -d projects/community/secrets/prod-access.sops.yaml
helm template community-jhub-test jupyterhub/jupyterhub --version 4.3.4 --namespace jhub-test --values projects/community/values/base.yaml --values projects/community/values/test.yaml --values /tmp/community-test-access-secret.yaml
helm template community-jhub-prod jupyterhub/jupyterhub --version 4.3.4 --namespace jhub-prod --values projects/community/values/base.yaml --values projects/community/values/prod.yaml --values /tmp/community-prod-access-secret.yaml
python3 scripts/validate_image_sources.py /tmp/community-jhub-test-access.yaml
python3 scripts/validate_image_sources.py /tmp/community-jhub-prod-access.yaml
rg -n 'projects/ancillary|ancillary-monitoring|Ancillary community' docs projects infrastructure scripts AGENTS.md --glob '!docs/community-hub-rename-implementation-plan.md' --glob '!docs/community-cilogon-implementation-plan.md'
```

Evidence so far:
```bash
docker run --rm --entrypoint python quay.io/jupyterhub/k8s-hub:4.3.4 -c 'import oauthenticator, jupyterhub; from oauthenticator.cilogon import CILogonOAuthenticator; print("oauthenticator", oauthenticator.__version__); print("jupyterhub", jupyterhub.__version__); print("has_idps", hasattr(CILogonOAuthenticator, "idps"))'
```

Result:
```text
oauthenticator 17.4.0
jupyterhub 5.4.5
has_idps True
```

## Risks
- Risk: CILogon direct registration form requires a field not yet planned.
  Mitigation: Stop before submit, record the field, and ask only for non-discoverable values.
- Risk: Client secret is shown only once.
  Mitigation: Encrypt immediately into SOPS before navigating away.
- Risk: Automation sends email from wrong identity or without operator review.
  Mitigation: Never send email directly; save draft text and require operator send.
- Risk: Existing Dummy smoke secret is accidentally repurposed.
  Mitigation: Use new `test-access.sops.yaml` and keep `test.sops.yaml` unchanged.
- Risk: User allowlist/admin identifiers are not known.
  Mitigation: Pause before SOPS overlay completion if no operator-approved v1 users are available.
- Risk: Direct CILogon and ACCESS COmanage named config return different claim shapes.
  Mitigation: Use `eppn` through ACCESS IdP for direct path, and revisit username mapping when ACCESS named config is granted.
- Risk: Saved encrypted OAuth values are malformed because the one-time CILogon success page was parsed incorrectly.
  Mitigation: Do not deploy; replace from approved client records or re-register if the approved secret cannot be recovered.
- Risk: Test CILogon client secret is unrecoverable.
  Mitigation: Operator emailed CILogon to ask for reissue/regeneration or replacement; keep `hub-test` on Dummy auth until a valid secret is escrowed.
- Risk: DNS points at the correct LoadBalancer IP but external traffic still cannot connect.
  Mitigation: debug Octavia/load balancer security path before login validation.

## Publish Targets
- Local Markdown: canonical at `docs/community-cilogon-implementation-plan.md`.
- GitLab config MR: draft from this plan after validation passes and Markdown rendering is verified.

## Handoff
Next step is waiting for CILogon response on the missing test client secret. If CILogon reissues/regenerates the secret, store it through local secure input and update `test-access.sops.yaml`. If CILogon requires replacement, register a new test client and escrow the new secret immediately. Keep `hub-test` on Dummy auth until then. Never expose client secrets in logs, chat, plan evidence, or MR text.
