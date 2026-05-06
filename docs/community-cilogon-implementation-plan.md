---
schema_version: 1
plan_id: community-cilogon
title: Jetstream2 DataHub & Workbench CILogon
status: active
created_at_utc: 2026-05-06T12:46:56Z
updated_at_utc: 2026-05-06T15:07:43Z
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
Request test and prod CILogon OIDC clients together for the public service
`Jetstream2 DataHub & Workbench`. Use direct CILogon registration now so auth
can proceed without ACCESS Registry `OIDC Clients` permission. Request ACCESS
COmanage OIDC client-management access in parallel as the preferred future path.

## Problem
The community hub values define test/prod callback URLs and need ACCESS-backed
OIDC credentials before live test or prod auth. ACCESS Registry login works, but
the logged-in account does not expose the `OIDC Clients` menu. Direct CILogon
registration can still request confidential clients for both callbacks. The
existing `projects/community/secrets/test.sops.yaml` is for Dummy-auth Helm
smoke and must not be overwritten.

## Success Criteria
- [x] Direct CILogon test client request exists for `Jetstream2 DataHub & Workbench Test`.
- [x] Direct CILogon prod client request exists for `Jetstream2 DataHub & Workbench`.
- [x] ACCESS COmanage OIDC client-management access request is drafted.
- [x] Hub values target `CILogonOAuthenticator` with ACCESS IdP `https://access-ci.org/idp`.
- [x] `projects/community/secrets/test-access.sops.yaml` decrypts and supplies test OAuth/runtime/access-control values.
- [x] `projects/community/secrets/prod-access.sops.yaml` decrypts and supplies prod OAuth/runtime/access-control values.
- [x] Existing Dummy smoke `projects/community/secrets/test.sops.yaml` remains intact.
- [x] Test and prod ACCESS-backed Helm renders pass.
- [x] `docs/community-jupyterhub-plan.md` reflects completed CILogon plan progress.
- [ ] MR description/comment Markdown is rendered through GitLab before create/update.

## Out Of Scope
- Live JupyterHub deployment or Argo CD JupyterHub Application sync.
- DNS, TLS issuance, static Hub DB PV creation, and object-storage user homes.
- Replacing Dummy auth smoke overlay.
- Keystone allocation/group lookup or self-service access workflow.

## Constraints
- Use the visible research browser at `http://127.0.0.1:9444`; do not use the old `browser-start.js` path that targets `:9222`.
- Operator completes ACCESS login and MFA in the visible browser.
- Do not print, paste, log, or commit client secrets in plaintext.
- Never send email directly from automation; write drafts for operator send.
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

Status: done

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
- [x] Add `hub.config.CILogonOAuthenticator.client_id` and `client_secret` for test.
- [x] Add `hub.config.CILogonOAuthenticator.client_id` and `client_secret` for prod.
- [ ] Add manual `Authenticator.allowed_users` and `Authenticator.admin_users` for v1 access control.
- [x] Encrypt `projects/community/secrets/test-access.sops.yaml`.
- [x] Encrypt `projects/community/secrets/prod-access.sops.yaml`.
- [x] Confirm `projects/community/secrets/test.sops.yaml` remains Dummy smoke only.

Validation/Evidence:
- `projects/community/secrets/test-access.sops.yaml` and `projects/community/secrets/prod-access.sops.yaml` decrypt and contain 64-hex runtime secrets plus CILogon client credentials.
- `git diff -- projects/community/secrets/test.sops.yaml` is empty; Dummy smoke secret is unchanged.

### Part 5: Render, Docs, And MR
Goal: Validate ACCESS-backed manifests, update durable docs, and publish an MR without merging.

Status: pending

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
- [ ] Commit and push branch.
- [ ] Render MR description Markdown through GitLab.
- [ ] Create or hand off MR.

Validation/Evidence:
- `plan_doc.py validate docs/community-cilogon-implementation-plan.md` passed.
- `git diff --check` passed.
- Test/prod Helm render with decrypted ACCESS overlays passed.
- Test/prod rendered image-source validation passed.
- Plaintext secret scan found no matches outside SOPS files.

## Step Log
- 2026-05-06T12:46:56Z | created community ACCESS/CILogon implementation plan from latest community-named config main | status=active | evidence=config main c3d42c6; gitops main 23c3694; worktree feat/community-cilogon-access
- 2026-05-06T12:51:56Z | opened ACCESS registry login flow in visible research browser | status=active | evidence=research browser 127.0.0.1:9444 ready; CILogon login page visible
- 2026-05-06T13:31:23Z | confirmed operator ACCESS login and recorded OIDC registration blocker | status=blocked | evidence=ACCESS Registry dashboard/services/search expose no OIDC client-management links; ACCESS docs direct absent-menu cases to help@cilogon.org with subject `ACCESS OIDC client management`
- 2026-05-06T14:26:33Z | revised plan to hybrid direct CILogon plus ACCESS COmanage request and adopted service name `Jetstream2 DataHub & Workbench` | status=active | evidence=OAuthenticator CILogon docs; CILogon direct registration docs; pinned hub image reports oauthenticator 17.4.0 with idps support
- 2026-05-06T15:05:18Z | saved ACCESS COmanage email draft for operator send and recorded `jsadmin@iu.edu` as owner of record | status=active | evidence=docs/community-cilogon-access-request-email.txt
- 2026-05-06T15:07:43Z | validated SOPS overlays, ACCESS Helm renders, image sources, plan Markdown, and plaintext secret scan | status=active | evidence=plan_doc.py valid; git diff --check clean; SOPS shape checks true; Helm/image-source validation passed; plaintext scan clean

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

## Publish Targets
- Local Markdown: canonical at `docs/community-cilogon-implementation-plan.md`.
- GitLab config MR: draft from this plan after validation passes and Markdown rendering is verified.

## Handoff
Operator sends the ACCESS COmanage request manually from `docs/community-cilogon-access-request-email.txt`. Continue with allowlist/admin user selection and render validation in `worktrees/config-community-cilogon-access`. Never expose client secrets in logs, chat, plan evidence, or MR text.
