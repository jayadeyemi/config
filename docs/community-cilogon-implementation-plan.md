---
schema_version: 1
plan_id: community-cilogon
title: Jetstream2 DataHub & Workbench CILogon
status: active
created_at_utc: 2026-05-06T12:46:56Z
updated_at_utc: 2026-05-13T00:38:09Z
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
after ACCESS login and spawn are verified. The approved test and prod OAuth
values are now encrypted in the ACCESS overlays. Local ACCESS Helm renders pass.
The live `hub-test` Helm release now uses ACCESS/CILogon. Operator ACCESS login
and CPU profile spawn work. Test allow/admin users are normal values, not SOPS
secrets.

## Problem
The community hub has a live `jhub-test` Helm release with static Hub DB storage
and DNS pointed at the current LoadBalancer IP. The approved CILogon clients now
replace Dummy auth in the live test release. The existing
`projects/community/secrets/test.sops.yaml` remains Dummy-auth smoke and must
not be overwritten.

## Success Criteria
- [x] Direct CILogon test client is approved for `Jetstream2 DataHub & Workbench Test`.
- [x] Direct CILogon prod client is approved for `Jetstream2 DataHub & Workbench`.
- [x] ACCESS COmanage OIDC client-management access request is drafted.
- [x] Hub values target `CILogonOAuthenticator` with ACCESS IdP `https://access-ci.org/idp`.
- [x] `projects/community/secrets/test-access.sops.yaml` decrypts and supplies approved test OAuth/runtime values.
- [x] `projects/community/secrets/prod-access.sops.yaml` decrypts and supplies approved prod OAuth/runtime values.
- [x] Existing Dummy smoke `projects/community/secrets/test.sops.yaml` remains intact.
- [x] Test ACCESS allowlist/admin users are stored in unencrypted `projects/community/values/test-access.yaml`.
- [x] Test ACCESS-backed Helm render passes with approved OAuth values.
- [x] Live `hub-test` upgrade to ACCESS/CILogon succeeds.
- [x] `hub-test` public HTTP/HTTPS path works.
- [x] Allowlisted ACCESS user logs in and spawns CPU profile.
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
- Do not deploy live ACCESS auth until encrypted client ID and client secret sanity checks pass and the public `hub-test` path is re-verified.
- Use separate OIDC clients for test and prod.
- Use user-facing service name `Jetstream2 DataHub & Workbench`; if a form rejects `&`, use `Jetstream2 DataHub and Workbench`.
- Keep `JupyterHub` as implementation detail, not the public service name.
- Restrict/preselect ACCESS IdP `https://access-ci.org/idp`.
- Use `CILogonOAuthenticator.allowed_idps`; the live custom Hub image has `oauthenticator 17.1.0`, where `idps` is not recognized.
- Preserve `Ancillary OpenStack project` only where it names the OpenStack project location.
- Do not merge any MR without explicit operator instruction.
- Verify GitLab Markdown rendering before MR descriptions/comments are created or updated.
- Update this plan after every small step.

## Parts

### Part 1: Browser And Docs Prep
Goal: Confirm browser path, direct CILogon path, and provider-specific Hub auth shape.

Status: active

Red Test:
- Direct CILogon registration path and `CILogonOAuthenticator.allowed_idps` support are not verified.

Green Test:
- Direct CILogon registration path and `CILogonOAuthenticator.allowed_idps` support are verified with official docs and the live Hub image.

Steps:
- [x] Confirm `http://127.0.0.1:9444` is the active research browser endpoint.
- [x] Open ACCESS Registry and confirm the logged-in account lacks `OIDC Clients`.
- [x] Verify direct CILogon registration is a viable request path.
- [x] Verify live Hub image supports `CILogonOAuthenticator.allowed_idps`.
- [x] Record only non-secret registration metadata in this plan.

Validation/Evidence:
- `browser_state.py doctor --visible-only --preferred-port 9444` returned `status=ready`.
- ACCESS Registry dashboard, Services page, and dashboard search expose account, groups, and services links only; no `OIDC Clients` or configuration menu is present.
- OAuthenticator CILogon docs require registered OAuth app and `authenticator_class = "cilogon"`.
- CILogon OIDC docs provide direct app registration at `https://cilogon.org/oauth2/register`.
- Live Hub image reports `oauthenticator 17.1.0`, `idps=False`, and `allowed_idps=True`; values now use `allowed_idps`.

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
Goal: Store OAuth/runtime values in encrypted overlays and non-secret allowlists in normal values without changing the Dummy smoke secret.

Status: active

Red Test:
- `test -f projects/community/secrets/test-access.sops.yaml` and `test -f projects/community/secrets/prod-access.sops.yaml` fail.

Green Test:
- Both ACCESS SOPS overlays decrypt and contain the expected OAuth/runtime key shape.
- Test allow/admin users live in unencrypted `projects/community/values/test-access.yaml`.

Steps:
- [x] Generate 64-hex `hub.cookieSecret` and `proxy.secretToken` for test ACCESS overlay.
- [x] Generate 64-hex `hub.cookieSecret` and `proxy.secretToken` for prod ACCESS overlay.
- [x] Replace malformed `hub.config.CILogonOAuthenticator.client_id` and `client_secret` for test with approved values.
- [x] Replace malformed `hub.config.CILogonOAuthenticator.client_id` and `client_secret` for prod with approved values.
- [x] Add manual `Authenticator.allowed_users` and `Authenticator.admin_users` for v1 test access control in `projects/community/values/test-access.yaml`.
- [x] Replace invalid `jupist@access-ci.org` with confirmed operator username `julianp@access-ci.org` in test `allowed_users` and `admin_users`.
- [x] Remove non-secret `Authenticator.allowed_users` and `Authenticator.admin_users` from `projects/community/secrets/test-access.sops.yaml`.
- [x] Encrypt `projects/community/secrets/test-access.sops.yaml`.
- [x] Encrypt `projects/community/secrets/prod-access.sops.yaml`.
- [x] Confirm `projects/community/secrets/test.sops.yaml` remains Dummy smoke only.

Validation/Evidence:
- `projects/community/secrets/test-access.sops.yaml` decrypts and contains approved OAuth values plus 64-hex runtime secrets; it has no `Authenticator` branch.
- `projects/community/values/test-access.yaml` contains `22` allowed users and `9` admin users; the `13` added normal users are not admins.
- `projects/community/secrets/prod-access.sops.yaml` decrypts and contains approved OAuth values plus 64-hex runtime secrets.
- 2026-05-12 secret-safe SOPS check confirmed test/prod decrypted OAuth values match the local approved env file; no values were printed.
- `git diff -- projects/community/secrets/test.sops.yaml` is empty; Dummy smoke secret is unchanged.

### Part 5: Hub-Test ACCESS Rollout
Goal: Upgrade live `community-jhub-test` from Dummy auth to approved ACCESS/CILogon auth.

Status: active

Red Test:
- Before rollout, the Helm release used `authenticator_class: dummy`.
- Before external-path repair, `curl -I http://hub-test.jetstream-cloud.org/hub/` and `curl -kI https://hub-test.jetstream-cloud.org/hub/` failed to connect.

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
- [x] Repair encrypted OAuth client ID/secret values.
- [x] Render `hub-test` with base, test, static homes, `test-access.yaml`, and decrypted `test-access.sops.yaml`.
- [x] Run image-source validation and PVC inspection.
- [x] Debug external LoadBalancer/Octavia path if HTTP/HTTPS still fail.
- [x] Upgrade `community-jhub-test` without `values/test-helm-smoke.yaml`.
- [x] Verify login and CPU profile spawn behavior.
- [ ] Verify non-allowlisted access-control behavior.

Validation/Evidence:
- `kubectl get --raw=/readyz` returned `ok`.
- `kubectl get nodes -o wide` showed `3` Ready control-plane nodes, `1` Ready default worker, and `1` Ready `user-cpu` worker.
- `jhub-test` has Running hub, proxy, autohttps, user-scheduler, and placeholder pods.
- `jhub-test/hub-db-dir` is Bound to PV `community-hub-test-hub-db`.
- `proxy-public` LoadBalancer IP is `149.165.172.255`.
- DNS `hub-test.jetstream-cloud.org` resolves through `hub-test.ancillary.projects.jetstream-cloud.org` to `149.165.172.255`.
- 2026-05-12 public checks passed: HTTP redirects to HTTPS, and HTTPS reaches JupyterHub `/hub/` and `/hub/login`.
- Latest ACCESS render uses `base.yaml`, `test.yaml`, `test-static-homes.yaml`, `test-access.yaml`, BinderHub service token values, and `test-access.sops.yaml`.
- Latest ACCESS render passed image-source validation.
- Latest ACCESS render creates only PVC `hub-db-dir`; static homes use existing PVC `community-jhub-user-homes`.
- `helm upgrade community-jhub-test ... --wait --timeout 10m` deployed revision `15` at `2026-05-12T23:38:17Z`.
- Sanitized live values show `authenticator_class: cilogon`, `enable_auth_state: true`, `allowed_idps` present, `idps` absent, `9` allowed users, `9` admin users, static storage, static PVC `community-jhub-user-homes`, and no smoke XSRF extraConfig.
- Revision `17` live values include `julianp@access-ci.org` and do not include `jupist@access-ci.org`.
- Revision `18` live values preserve `9` allowed users and `9` admin users from `test-access.yaml`.
- Revision `19` live values have `22` allowed users and `9` admin users; all `13` requested normal users are allowed and none are admins.
- Operator reported ACCESS login works; live pod `jupyter-julianp-access-ci-org---ffd6060c` is Running on the `user-cpu` node group.
- Hub logs after revision `18` show `julianp@access-ci.org still running`.
- Public login page contains ACCESS OAuth login content and no Dummy password form.
- `GET /hub/oauth_login?next=%2Fhub%2F` returns `302` to `https://cilogon.org/authorize`.
- Recent Hub logs show `CILogonOAuthenticator-17.1.0` and no `Config option`, `StopIteration`, or `500 GET` errors after revision `15`.

### Part 6: Render, Docs, And MR
Goal: Validate ACCESS-backed manifests, update durable docs, and publish an MR without merging.

Status: active

Red Test:
- Helm renders do not include ACCESS secret overlays.
- `docs/community-jupyterhub-plan.md` still shows OAuth/SOPS registration as incomplete.

Green Test:
- Test/prod ACCESS-backed Helm renders pass and no tracked plaintext secret exists.
- GitLab Markdown rendering is verified before MR create/update.

Steps:
- [x] Render test ACCESS values with base, test, static homes, `test-access.yaml`, and decrypted `test-access.sops.yaml`.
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
- Plaintext secret scan found no client secret matches outside SOPS files.
- Approved OAuth credential sanity checks passed without printing values.
- Rebased branch pushed to `origin/feat/community-cilogon-access` with `--force-with-lease`; no MR was created or merged.

## Step Log
- 2026-05-06T12:46:56Z | created community ACCESS/CILogon implementation plan from latest community-named config main | status=active | evidence=config main c3d42c6; gitops main 23c3694; worktree feat/community-cilogon-access
- 2026-05-06T12:51:56Z | opened ACCESS registry login flow in visible research browser | status=active | evidence=research browser 127.0.0.1:9444 ready; CILogon login page visible
- 2026-05-06T13:31:23Z | confirmed operator ACCESS login and recorded OIDC registration blocker | status=blocked | evidence=ACCESS Registry dashboard/services/search expose no OIDC client-management links; ACCESS docs direct absent-menu cases to help@cilogon.org with subject `ACCESS OIDC client management`
- 2026-05-06T14:26:33Z | revised plan to hybrid direct CILogon plus ACCESS COmanage request and adopted service name `Jetstream2 DataHub & Workbench` | status=active | evidence=OAuthenticator CILogon docs; CILogon direct registration docs
- 2026-05-06T15:05:18Z | saved ACCESS COmanage email draft for operator send and recorded `jsadmin@iu.edu` as owner of record | status=active | evidence=docs/community-cilogon-access-request-email.txt
- 2026-05-06T15:07:43Z | validated SOPS overlays, ACCESS Helm renders, image sources, plan Markdown, and plaintext secret scan | status=active | evidence=plan_doc.py valid; git diff --check clean; SOPS shape checks true; Helm/image-source validation passed; plaintext scan clean
- 2026-05-06T21:25:39Z | recorded CILogon client approval, added `9` test allowed/admin users, and blocked live upgrade on malformed stored OAuth values | status=blocked | evidence=SOPS runtime secrets valid; allowed/admin counts are 9; client_id/client_secret sanity checks failed; kube API ready; jhub-test running; DNS points to 149.165.172.255; external HTTP/HTTPS fail
- 2026-05-06T21:34:08Z | rebased CILogon branch onto latest `origin/main` and preserved live `hub-test` smoke/TLS evidence while keeping ACCESS rollout blocked | status=blocked | evidence=`git rebase origin/main`; conflict markers scan clean; branch awaits push with rewritten history
- 2026-05-06T21:35:34Z | pushed rebased CILogon branch and kept live rollout/MR creation blocked pending credential repair and Markdown render review | status=blocked | evidence=`git push --force-with-lease origin feat/community-cilogon-access`
- 2026-05-06T22:02:12Z | recorded operator email to CILogon for missing test client secret and confirmed `hub-test` remains on Dummy auth | status=blocked | evidence=test client ID known; secret unavailable locally; CILogon response required
- 2026-05-12T23:16:19Z | encrypted approved test/prod OAuth values into ACCESS SOPS overlays and reran secret-safe local validation | status=active | evidence=SOPS values match local approved env file; test/prod Helm renders and image-source validation passed; no client secret plaintext matches in repo
- 2026-05-12T23:32:46Z | rebased CILogon branch onto latest `origin/main` and completed live pre-upgrade checks | status=active | evidence=public HTTP redirects to HTTPS; HTTPS reaches JupyterHub; latest ACCESS render passed image-source validation and rendered only PVC `hub-db-dir`
- 2026-05-12T23:36:02Z | fixed live OAuth redirect failure by changing CILogon config from unsupported `idps` to supported `allowed_idps` | status=active | evidence=live Hub image has `oauthenticator 17.1.0`; trait check reports `idps=False`, `allowed_idps=True`
- 2026-05-12T23:39:28Z | upgraded live `community-jhub-test` to ACCESS/CILogon revision `15` and verified CILogon redirect | status=active | evidence=login page shows ACCESS OAuth flow; `/hub/oauth_login` returns `302` to CILogon; static PVCs unchanged; manual login/spawn remains open
- 2026-05-12T23:44:29Z | reran local and live validation after docs/config updates | status=active | evidence=plan valid; diff check clean; conflict-marker scan clean; ACCESS renders pass image-source validation; exact-value scan found no plaintext approved OAuth values; live revision `15` remains deployed
- 2026-05-12T23:45:46Z | committed and force-pushed the rebased CILogon branch | status=active | evidence=`a868ab2 community: use allowed CILogon IdPs`; `git push --force-with-lease origin feat/community-cilogon-access`
- 2026-05-12T23:53:15Z | confirmed operator CILogon username and added it to the encrypted test allow/admin lists | status=active | evidence=Hub log reported `User 'julianp@access-ci.org' not allowed`
- 2026-05-12T23:55:00Z | corrected test allow/admin lists by removing invalid `jupist@access-ci.org` | status=active | evidence=decrypted test overlay has `9` allowed users and `9` admin users; `julianp@access-ci.org` present; `jupist@access-ci.org` absent
- 2026-05-12T23:56:36Z | upgraded live `community-jhub-test` to revision `17` with corrected test allow/admin lists | status=active | evidence=live values have `julianp@access-ci.org`, no `jupist@access-ci.org`, `9` allowed users, and `9` admin users
- 2026-05-12T23:58:26Z | committed and pushed the allowlist correction | status=active | evidence=`c5159fe community: correct test CILogon allowlist`; `git push origin feat/community-cilogon-access`
- 2026-05-13T00:21:33Z | moved non-secret test allow/admin users out of SOPS and verified successful ACCESS login/spawn | status=active | evidence=`projects/community/values/test-access.yaml`; `test-access.sops.yaml` has no `Authenticator` branch; live revision `18`; user pod `jupyter-julianp-access-ci-org---ffd6060c` Running
- 2026-05-13T00:38:09Z | added `13` normal ACCESS users to the unencrypted test allowlist and deployed revision `19` | status=active | evidence=live values have `22` allowed users, `9` admin users, no new admin matches, and no missing requested users

## Validation
Planned commands:
```bash
plan_doc.py validate docs/community-cilogon-implementation-plan.md
sops -d projects/community/secrets/test-access.sops.yaml
sops -d projects/community/secrets/prod-access.sops.yaml
helm template community-jhub-test jupyterhub/jupyterhub --version 4.3.4 --namespace jhub-test --values projects/community/values/base.yaml --values projects/community/values/test.yaml --values projects/community/values/test-static-homes.yaml --values projects/community/values/test-access.yaml --values /tmp/community-binder-service-token.yaml --values /tmp/community-test-access-secret.yaml
helm template community-jhub-prod jupyterhub/jupyterhub --version 4.3.4 --namespace jhub-prod --values projects/community/values/base.yaml --values projects/community/values/prod.yaml --values /tmp/community-prod-access-secret.yaml
python3 scripts/validate_image_sources.py /tmp/community-jhub-test-access.yaml
python3 scripts/validate_image_sources.py /tmp/community-jhub-prod-access.yaml
rg -n 'projects/ancillary|ancillary-monitoring|Ancillary community' docs projects infrastructure scripts AGENTS.md --glob '!docs/community-hub-rename-implementation-plan.md' --glob '!docs/community-cilogon-implementation-plan.md'
```

Evidence so far:
```bash
kubectl -n jhub-test exec -i deploy/hub -- python - <<'PY'
import oauthenticator
from oauthenticator.cilogon import CILogonOAuthenticator
traits = CILogonOAuthenticator.class_traits()
print("oauthenticator", oauthenticator.__version__)
print("has_idps", "idps" in traits)
print("has_allowed_idps", "allowed_idps" in traits)
PY
```

Result:
```text
oauthenticator 17.1.0
has_idps False
has_allowed_idps True
```

Final validation:
- `plan_doc.py validate docs/community-cilogon-implementation-plan.md` passed.
- `git diff --check` passed.
- Conflict-marker scan found no matches.
- Test and prod ACCESS Helm renders passed image-source validation.
- Test ACCESS render with `test-access.yaml` creates only PVC `hub-db-dir`; static homes use existing PVC `community-jhub-user-homes`.
- Prod ACCESS render creates only static PVC `hub-db-dir`.
- Exact-value scan found no plaintext approved OAuth values in tracked repo files.
- Decrypted test/prod ACCESS OAuth values match the approved local env input without printing values.
- Live `community-jhub-test` revision `19` is `deployed`; all `jhub-test` pods are Running/Ready; static PVCs remain Bound.
- ACCESS login and CPU spawn are verified by operator report, Running user pod, and Hub log evidence.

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
- Risk: Approved OAuth values are paired with the wrong environment.
  Mitigation: Secret-safe validation compares decrypted test/prod SOPS values to the local approved env file before render or deploy.
- Risk: ACCESS login succeeds but spawn fails because user claim mapping or allowlist values do not match returned claims.
  Mitigation: verify one allowlisted operator login and CPU profile spawn before prod promotion.

## Publish Targets
- Local Markdown: canonical at `docs/community-cilogon-implementation-plan.md`.
- GitLab config MR: draft from this plan after validation passes and Markdown rendering is verified.

## Handoff
Next step is non-allowlisted denial verification or MR handoff. Never expose
client secrets in logs, chat, plan evidence, MR text, or rendered artifacts.
