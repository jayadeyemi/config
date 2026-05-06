---
schema_version: 1
plan_id: community-cilogon
title: Community ACCESS CILogon
status: blocked
created_at_utc: 2026-05-06T12:46:56Z
updated_at_utc: 2026-05-06T13:31:23Z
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
# Community ACCESS CILogon

## Summary
Register ACCESS/CILogon OIDC clients for the Jetstream2 community hub and
store the resulting test and prod OAuth credentials in SOPS overlays under
`projects/community/secrets`. Use the existing visible research browser on
`127.0.0.1:9444` for operator-assisted ACCESS login and app registration.
Current state: ACCESS Registry login succeeds, but the logged-in account does
not expose the `OIDC Clients` menu. CILogon must grant OIDC client-management
access, or registration must use a different authorized ACCESS account.

## Problem
The community hub values already configure `GenericOAuthenticator` for
ACCESS/CILogon and define test/prod callback URLs. The deployment still lacks
registered ACCESS/CILogon clients, ACCESS-backed JupyterHub runtime secrets,
manual allowlist/admin values, and render validation for ACCESS-backed test and
prod overlays. The existing `projects/community/secrets/test.sops.yaml` is for
Dummy-auth Helm smoke and must not be overwritten.

## Success Criteria
- [ ] ACCESS/CILogon test client exists for `https://hub-test.jetstream-cloud.org/hub/oauth_callback`.
- [ ] ACCESS/CILogon prod client exists for `https://hub.jetstream-cloud.org/hub/oauth_callback`.
- [ ] Operator account has ACCESS Registry OIDC client-management access.
- [ ] `projects/community/secrets/test-access.sops.yaml` decrypts and supplies test OAuth/runtime/access-control values.
- [ ] `projects/community/secrets/prod-access.sops.yaml` decrypts and supplies prod OAuth/runtime/access-control values.
- [ ] Existing Dummy smoke `projects/community/secrets/test.sops.yaml` remains intact.
- [ ] Test and prod ACCESS-backed Helm renders pass.
- [ ] `docs/community-jupyterhub-plan.md` reflects completed CILogon plan progress.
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
- Keep `GenericOAuthenticator`; do not switch to `CILogonOAuthenticator` in this tranche.
- Use separate OIDC clients for test and prod.
- Preserve `Ancillary OpenStack project` only where it names the OpenStack project location.
- Do not merge any MR without explicit operator instruction.
- Verify GitLab Markdown rendering before MR descriptions/comments are created or updated.
- ACCESS Registry OIDC client registration requires the `OIDC Clients` menu or a CILogon invitation/permission grant.
- Update this plan after every small step.

## Parts

### Part 1: Browser Registration Prep
Goal: Attach to the existing research browser and open the ACCESS app registration flow.

Status: blocked

Red Test:
- `browser_state.py doctor --visible-only --preferred-port 9444` cannot confirm a usable CDP endpoint.

Green Test:
- The visible browser opens the ACCESS application registration page and is ready for operator login/MFA.

Steps:
- [x] Confirm `http://127.0.0.1:9444` is the active research browser endpoint.
- [x] Open `https://operations.access-ci.org/identity/register-app` in the visible browser.
- [x] Wait for operator login/MFA if required.
- [x] Record only non-secret registration metadata in this plan.

Validation/Evidence:
- `browser_state.py doctor --visible-only --preferred-port 9444` returned `status=ready`.
- Opened `https://operations.access-ci.org/identity/register-app`; page directed client management to `https://registry.access-ci.org/`.
- Opened `https://registry.access-ci.org/registry/` and clicked login.
- Operator completed ACCESS/CILogon login in the visible browser.
- Logged-in dashboard URL: `https://registry.access-ci.org/registry/co_dashboards/dashboard/co:2`.
- Dashboard, Services page, and dashboard search expose account, groups, and services links only; no `OIDC Clients` or configuration menu is present.
- ACCESS app-registration docs say to contact `help@cilogon.org` with subject `ACCESS OIDC client management` when the `OIDC Clients` menu item is absent.

### Part 2: Register Test Client
Goal: Create the ACCESS/CILogon client for `hub-test`.

Status: blocked

Red Test:
- No test client ID/secret exists for `https://hub-test.jetstream-cloud.org/hub/oauth_callback`.

Green Test:
- ACCESS registration returns a client ID and secret for the test callback.

Steps:
- [ ] Obtain CILogon OIDC client-management invitation/permission for the logged-in ACCESS account, or use an account that already has the `OIDC Clients` menu.
- [ ] Create a confidential OIDC client for `hub-test.jetstream-cloud.org`.
- [ ] Set callback URL to `https://hub-test.jetstream-cloud.org/hub/oauth_callback`.
- [ ] Use scopes `openid`, `email`, `profile`, and `org.cilogon.userinfo`.
- [ ] Capture client ID/secret into a local temp file or direct SOPS input only.

Validation/Evidence:
- Blocked: ACCESS Registry does not expose OIDC client management for the logged-in account.

### Part 3: Register Prod Client
Goal: Create the ACCESS/CILogon client for `hub.jetstream-cloud.org`.

Status: blocked

Red Test:
- No prod client ID/secret exists for `https://hub.jetstream-cloud.org/hub/oauth_callback`.

Green Test:
- ACCESS registration returns a client ID and secret for the prod callback.

Steps:
- [ ] Obtain CILogon OIDC client-management invitation/permission for the logged-in ACCESS account, or use an account that already has the `OIDC Clients` menu.
- [ ] Create a confidential OIDC client for `hub.jetstream-cloud.org`.
- [ ] Set callback URL to `https://hub.jetstream-cloud.org/hub/oauth_callback`.
- [ ] Use scopes `openid`, `email`, `profile`, and `org.cilogon.userinfo`.
- [ ] Capture client ID/secret into a local temp file or direct SOPS input only.

Validation/Evidence:
- Blocked: ACCESS Registry does not expose OIDC client management for the logged-in account.

### Part 4: ACCESS SOPS Overlays
Goal: Store OAuth/runtime/access-control values in encrypted overlays without changing the Dummy smoke secret.

Status: pending

Red Test:
- `test -f projects/community/secrets/test-access.sops.yaml` and `test -f projects/community/secrets/prod-access.sops.yaml` fail.

Green Test:
- Both ACCESS SOPS overlays decrypt and contain the expected key shape.

Steps:
- [ ] Generate 64-hex `hub.cookieSecret` and `proxy.secretToken` for test ACCESS overlay.
- [ ] Generate 64-hex `hub.cookieSecret` and `proxy.secretToken` for prod ACCESS overlay.
- [ ] Add `hub.config.GenericOAuthenticator.client_id` and `client_secret` for test.
- [ ] Add `hub.config.GenericOAuthenticator.client_id` and `client_secret` for prod.
- [ ] Add manual `Authenticator.allowed_users` and `Authenticator.admin_users` for v1 access control.
- [ ] Encrypt `projects/community/secrets/test-access.sops.yaml`.
- [ ] Encrypt `projects/community/secrets/prod-access.sops.yaml`.
- [ ] Confirm `projects/community/secrets/test.sops.yaml` remains Dummy smoke only.

Validation/Evidence:
- Pending.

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
- [ ] Render test ACCESS values with base, test, and decrypted `test-access.sops.yaml`.
- [ ] Render prod ACCESS values with base, prod, and decrypted `prod-access.sops.yaml`.
- [ ] Run image-source validation on rendered manifests.
- [ ] Scan for leaked client secrets and stale legacy hub paths, excluding historical rename plan docs.
- [ ] Update `docs/community-jupyterhub-plan.md` CILogon/SOPS checkboxes.
- [ ] Validate this plan with `plan_doc.py`.
- [ ] Commit and push branch.
- [ ] Render MR description Markdown through GitLab.
- [ ] Create or hand off MR.

Validation/Evidence:
- Pending.

## Step Log
- 2026-05-06T12:46:56Z | created community ACCESS/CILogon implementation plan from latest community-named config main | status=active | evidence=config main c3d42c6; gitops main 23c3694; worktree feat/community-cilogon-access
- 2026-05-06T12:51:56Z | opened ACCESS registry login flow in visible research browser | status=active | evidence=research browser 127.0.0.1:9444 ready; CILogon login page visible
- 2026-05-06T13:31:23Z | confirmed operator ACCESS login and recorded OIDC registration blocker | status=blocked | evidence=ACCESS Registry dashboard/services/search expose no OIDC client-management links; ACCESS docs direct absent-menu cases to help@cilogon.org with subject `ACCESS OIDC client management`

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

## Risks
- Risk: ACCESS app registration UI fields differ from expected OIDC form names.
  Mitigation: Use the visible browser and record field names before submitting.
- Risk: Client secret is shown only once.
  Mitigation: Encrypt immediately into SOPS before navigating away.
- Risk: Existing Dummy smoke secret is accidentally repurposed.
  Mitigation: Use new `test-access.sops.yaml` and keep `test.sops.yaml` unchanged.
- Risk: User allowlist/admin identifiers are not known.
  Mitigation: Pause before SOPS overlay completion if no operator-approved v1 users are available.
- Risk: The logged-in ACCESS account lacks OIDC client-management permission.
  Mitigation: Request the documented CILogon invitation/permission grant, or repeat registration with an account that already has the `OIDC Clients` menu.

## Publish Targets
- Local Markdown: canonical at `docs/community-cilogon-implementation-plan.md`.
- GitLab config MR: draft from this plan after validation passes and Markdown rendering is verified.

## Handoff
Current blocker: the logged-in ACCESS account does not have OIDC client-management access. Request access from `help@cilogon.org` with subject `ACCESS OIDC client management`, or use an authorized ACCESS account that has the `OIDC Clients` menu. When access exists, resume Part 2 in `worktrees/config-community-cilogon-access`. Never expose client secrets in logs, chat, plan evidence, or MR text.
