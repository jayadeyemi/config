---
schema_version: 1
plan_id: central-hub-remote-openstack
title: Central Hub Remote OpenStack Project Spawning
status: active
created_at_utc: 2026-05-21T02:04:43Z
updated_at_utc: 2026-05-21T02:11:25Z
default_destination: local_markdown
publish_policy: draft_then_ask
update_cadence: every_small_step
targets:
  local_path: docs/central-hub-remote-openstack-implementation-plan.md
  logseq_page: null
  github_issue: null
  gitlab_issue: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/work_items/21
  github_pr: null
  gitlab_mr: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/95
---

# Central Hub Remote OpenStack Project Spawning

## Summary

Build a gated prototype that lets the Jetstream2 Community Hub spawn a
CPU-only JupyterHub single-user server in a user-owned OpenStack project.

The first backend uses a featured Jetstream2 Ubuntu Minimal image as the VM
base. The project compute broker provisions Ubuntu Minimal VMs, bootstraps
Kairos or direct K3s plus EdgeVPN through cloud-init, deploys JupyterHub
Outpost into the remote cluster, and asks Outpost/KubeSpawner to start the
single-user Pod.

This plan is documentation and threat-model work first. No live OpenStack
mutation is allowed until the threat model is reviewed and the operator
approves the first live spike.

## Problem

The Community Hub can run single-user servers in the Hub cluster. It does not
yet have a controlled path to run single-user servers against a user's own
OpenStack project quota.

Per-project JupyterHub deployments require project teams to learn and operate
JupyterHub, Kubernetes, Magnum, storage, authentication, and GitOps. A central
remote-spawn path could reduce that burden, but it creates high-risk controls:
authorization, credential isolation, tunnel exposure, quota protection, audit
logging, and cleanup of billable resources.

## Success Criteria

- [ ] The Central Hub lists only OpenStack projects the authenticated user is allowed to use.
- [ ] The Central Hub can spawn one CPU-only notebook server into a sacrificial user OpenStack project.
- [ ] The notebook is reachable only through the Central Hub route.
- [ ] The notebook is not reachable through broad public ingress in the user project.
- [ ] The user notebook cannot read OpenStack credentials.
- [ ] The user notebook cannot read EdgeVPN tokens.
- [ ] The user notebook cannot read kubeconfigs.
- [ ] The user notebook cannot read broker tokens.
- [ ] The user notebook cannot read Outpost service keys.
- [ ] The broker can stop a session and delete all tagged resources it created.
- [ ] The reconciler can find and clean orphaned tagged resources after broker restart.
- [ ] Audit logs can reconstruct one session lifecycle without exposing secrets.
- [ ] Ten spawn/stop cycles complete with zero leaked credentials.
- [ ] Ten spawn/stop cycles complete with zero unmanaged billable resources.
- [ ] Operators can disable remote spawning globally.
- [ ] Operators can disable remote spawning for one project.

## Out Of Scope

- Production rollout.
- GPU and MIG profiles.
- Persistent user home storage.
- Shared dataset mounts.
- Automated OpenStack project creation.
- Importing a Kairos image into Glance.
- Broad public ingress into user projects.
- Replacing existing Magnum-based per-project JupyterHub deployments.
- Running live OpenStack mutations before threat-model review.

## Constraints

- Use a dedicated repo-adjacent worktree under `/home/exouser/dev/js2/hubs/worktrees`.
- Preserve the dirty primary checkout at `/home/exouser/dev/js2/hubs/config`.
- Keep this plan updated after each small implementation step.
- Record exact validation evidence in this file and in GitLab issue #21.
- Include LLM Agent Disclosure in any MR created by Codex.
- Use the featured Jetstream2 Ubuntu Minimal image as the VM base for the first spike.
- Pin the Ubuntu Minimal image by OpenStack image UUID before live testing.
- Install or configure Kairos or direct K3s plus EdgeVPN during VM bootstrap.
- Keep the first spike CPU-only.
- Keep project credentials, EdgeVPN tokens, kubeconfigs, broker tokens, and Outpost keys out of user Pods.
- Tag every broker-created OpenStack resource for ownership and cleanup.
- Treat any failed remote mutation as failed until read-back proves desired state.

## Parts

### Part 1: Durable Plan And Threat Model

Goal: Create the canonical local implementation plan and define the first
security controls before any live mutation.

Status: active

Red Test:
- A reviewer can identify at least one critical risk with no owner,
  mitigation, validation, or kill criterion.

Green Test:
- Every critical risk has an owner, mitigation, validation, and kill criterion.
- GitLab issue #21 links to this plan and records validation evidence.

Steps:
- [x] Create a dedicated worktree and branch from `origin/main`.
- [x] Add this durable implementation plan.
- [x] Document identity confusion risk.
- [x] Document cross-project spawn risk.
- [x] Document OpenStack credential leakage risk.
- [x] Document EdgeVPN token leakage risk.
- [x] Document kubeconfig and Outpost service-key leakage risk.
- [x] Document tunnel exposure risk.
- [x] Document quota exhaustion risk.
- [x] Document orphaned VM, port, floating IP, volume, and security group risk.
- [x] Document cleanup failure risk.
- [x] Define owner, mitigation, validation, and kill criterion for each critical risk.
- [ ] Review threat model before any live OpenStack mutation.
- [x] Update GitLab issue #21 with Part 1 evidence.

Validation/Evidence:
- `python3 /home/exouser/.codex/skills/implementation-plan/scripts/plan_doc.py validate docs/central-hub-remote-openstack-implementation-plan.md` passed with `valid: true`.
- `git diff --check` passed.
- Required-section `rg` found all required plan sections.
- Secret-marker `rg` returned no matches after removing the self-matching example command.

### Part 2: Authorization Design And Tests

Goal: Ensure the Hub user can select only OpenStack projects that the user is
authorized to use.

Status: pending

Red Test:
- An authenticated Hub user who is not authorized for a project cannot trigger
  any OpenStack mutation.

Green Test:
- An authorized test user sees only allowed project IDs.

Steps:
- [ ] Implement `Hub user -> Keystone project membership` check.
- [ ] Prefer direct OIDC plus Keystone validation from hubs/config#4.
- [ ] Use a signed explicit allowlist only as a temporary spike fallback.
- [ ] Keep authorization cache TTL at or below `15m`.
- [ ] Deny spawn before any OpenStack call when authorization fails.
- [ ] Record authorization decisions without raw tokens or unnecessary claims.

Validation/Evidence:
- Pending.

### Part 3: Broker Skeleton

Goal: Add the project compute broker service with strict ownership boundaries.

Status: pending

Red Test:
- Repeated create requests can create duplicate VMs.

Green Test:
- Repeated request with the same idempotency key returns the same session.

Steps:
- [ ] Add project compute broker service.
- [ ] Add auth adapter.
- [ ] Add OpenStack adapter.
- [ ] Add Ubuntu Minimal bootstrap adapter.
- [ ] Add Outpost adapter.
- [ ] Add state-store adapter.
- [ ] Add idempotency keys for `POST /v1/sessions`.
- [ ] Store desired and observed session state.
- [ ] Store desired and observed cluster state.
- [ ] Store desired and observed VM state.
- [ ] Store cleanup leases.
- [ ] Define session state enum: `requested`, `authorizing`, `preflight`, `vm_create`, `bootstrap`, `cluster_ready`, `outpost_ready`, `spawning`, `running`, `stopping`, `deleted`, `failed`, `orphaned`.

Validation/Evidence:
- Pending.

### Part 4: OpenStack Preflight

Goal: Validate all project inputs before the broker creates resources.

Status: pending

Red Test:
- An image name without a pinned UUID is rejected.

Green Test:
- A valid project returns a capacity summary with exact image, flavor, network,
  and quota facts.

Steps:
- [ ] Check OpenStack token for project credential.
- [ ] Verify selected project ID and name.
- [ ] Verify pinned featured Ubuntu Minimal image UUID.
- [ ] Verify allowed flavor IDs.
- [ ] Verify network and subnet.
- [ ] Verify required security group.
- [ ] Verify floating IP policy.
- [ ] Verify compute quota.
- [ ] Verify volume quota.
- [ ] Verify port quota.
- [ ] Verify floating IP quota.
- [ ] Return capacity summary before spawn.
- [ ] Deny spawn if projected quota exceeds configured limits.

Validation/Evidence:
- Pending.

### Part 5: Ubuntu Minimal Bootstrap

Goal: Provision remote Ubuntu Minimal VMs and bootstrap the remote cluster.

Status: pending

Red Test:
- Missing EdgeVPN token fails bootstrap and creates no public notebook path.

Green Test:
- Controller and worker become Ready in one remote cluster.

Steps:
- [ ] Create controller VM from pinned Ubuntu Minimal image.
- [ ] Create worker VM from pinned Ubuntu Minimal image.
- [ ] Install only pinned packages and bootstrap artifacts through cloud-init.
- [ ] Install and configure Kairos, if the install path works from Ubuntu Minimal.
- [ ] Use direct K3s plus EdgeVPN if Kairos requires image-build semantics.
- [ ] Configure cluster ID.
- [ ] Configure VM role.
- [ ] Configure EdgeVPN token.
- [ ] Configure bootstrap endpoint.
- [ ] Store no secrets in user-readable paths.
- [ ] Fail closed when required token or bootstrap config is missing.
- [ ] Publish bootstrap phase status to broker.

Validation/Evidence:
- Pending.

### Part 6: Kairos, K3s, And EdgeVPN Validation

Goal: Decide whether the backend stays Kairos-based or uses direct K3s plus
EdgeVPN.

Status: pending

Red Test:
- Cluster bootstrap timeout marks the session failed and starts cleanup.

Green Test:
- `kubectl get nodes` shows Ready controller and worker nodes.

Steps:
- [ ] Validate Kairos-on-Ubuntu installation path on Jetstream2 Ubuntu Minimal.
- [ ] Validate direct K3s plus EdgeVPN fallback with the same broker API.
- [ ] Decide backend implementation after live spike evidence.
- [ ] Measure bootstrap duration.
- [ ] Measure EdgeVPN reconnect behavior.
- [ ] Measure tunnel latency.
- [ ] Measure tunnel CPU overhead.
- [ ] Fail production gate if tunnel performance makes notebook use materially worse.

Validation/Evidence:
- Pending.

### Part 7: Outpost Deployment

Goal: Start the remote JupyterHub single-user Pod through Outpost and KubeSpawner.

Status: pending

Red Test:
- Direct unauthenticated Outpost request is denied.

Green Test:
- One CPU notebook Pod starts through Outpost.

Steps:
- [ ] Deploy JupyterHub Outpost into the remote cluster.
- [ ] Configure Outpost to accept requests only from Central Hub or broker identity.
- [ ] Configure KubeSpawner in the remote cluster.
- [ ] Create a per-session namespace.
- [ ] Start one CPU notebook Pod in that namespace.
- [ ] Verify the notebook Pod does not receive OpenStack credentials.
- [ ] Verify the notebook Pod does not receive EdgeVPN token.
- [ ] Verify the notebook Pod does not receive kubeconfig.
- [ ] Verify the notebook Pod does not receive broker token.
- [ ] Verify the notebook Pod does not receive Outpost service key.

Validation/Evidence:
- Pending.

### Part 8: Central Hub Integration

Goal: Let a test Hub user select a project-backed remote CPU profile.

Status: pending

Red Test:
- Stale or invalid project selection fails before spawn.

Green Test:
- The user reaches the remote notebook through the Central Hub URL.

Steps:
- [ ] Add a test-only OutpostSpawner profile to the Community Hub.
- [ ] Add spawn-form field for `project_id`.
- [ ] Add spawn-form field for `backend`.
- [ ] Add spawn-form field for `profile`.
- [ ] Add spawn-form field for `lifetime_hours`.
- [ ] Query the broker for project options.
- [ ] Query the broker for capacity options.
- [ ] Pass selected project, backend, and profile to broker.
- [ ] Create the Hub proxy route only after Outpost reports a ready notebook service.
- [ ] Show actionable spawn failure messages without secret data.

Validation/Evidence:
- Pending.

### Part 9: Cleanup And Reconciliation

Goal: Delete every broker-owned resource and recover from interrupted operations.

Status: pending

Red Test:
- Broker crash during spawn leaves resources untagged.

Green Test:
- Reconciler deletes all expired tagged resources.

Steps:
- [ ] Tag every managed OpenStack resource with `managed-by=js2-central-hub-broker`.
- [ ] Tag every managed OpenStack resource with `session-id`.
- [ ] Tag every managed OpenStack resource with `project-id`.
- [ ] Tag every managed OpenStack resource with `hub-user-hash`.
- [ ] Tag every managed OpenStack resource with `ttl-expiry`.
- [ ] Delete notebook Pods on stop.
- [ ] Delete per-session namespaces on stop.
- [ ] Delete Outpost resources on stop when the cluster is session-scoped.
- [ ] Delete controller and worker VMs on stop for the spike.
- [ ] Delete owned ports on stop.
- [ ] Delete owned floating IPs on stop.
- [ ] Delete owned volumes on stop.
- [ ] Delete owned secrets on stop.
- [ ] Run reconciler every `5m`.
- [ ] Scan tagged resources in OpenStack.
- [ ] Mark resources `orphaned` when broker state and OpenStack reality diverge.
- [ ] Clean expired resources automatically when policy allows.
- [ ] Clean orphaned resources automatically when policy allows.

Validation/Evidence:
- Pending.

### Part 10: Observability And Audit

Goal: Make every session explainable without exposing secrets.

Status: pending

Red Test:
- Synthetic token string in logs fails validation.

Green Test:
- One session lifecycle can be reconstructed from audit logs without secrets.

Steps:
- [ ] Emit audit event for authorization decision.
- [ ] Emit audit event for project selection.
- [ ] Emit audit event for preflight result.
- [ ] Emit audit event for VM create.
- [ ] Emit audit event for bootstrap phase changes.
- [ ] Emit audit event for Outpost readiness.
- [ ] Emit audit event for notebook spawn.
- [ ] Emit audit event for user stop.
- [ ] Emit audit event for TTL cleanup.
- [ ] Emit audit event for failure and orphan cleanup.
- [ ] Add metric for phase latency.
- [ ] Add metric for failure count by phase.
- [ ] Add metric for active sessions per project.
- [ ] Add metric for quota denies.
- [ ] Add metric for orphan count.
- [ ] Add metric for cleanup duration.
- [ ] Add log scan that fails if synthetic secret values appear in logs.

Validation/Evidence:
- Pending.

### Part 11: Documentation And Runbook

Goal: Give operators repeatable procedures before pilot use.

Status: pending

Red Test:
- Runbook lacks forced cleanup command.

Green Test:
- Operator can follow runbook in staging without extra decisions.

Steps:
- [ ] Add architecture diagram.
- [ ] Add operator runbook for enabling one project.
- [ ] Add operator runbook for rotating project credentials.
- [ ] Add operator runbook for inspecting a failed session.
- [ ] Add operator runbook for forced cleanup of one session.
- [ ] Add operator runbook for revoking one user.
- [ ] Add operator runbook for disabling one project.
- [ ] Add operator runbook for disabling all remote spawning.
- [ ] Add user-facing limitations for prototype status.
- [ ] Add user-facing limitations for TTL behavior.
- [ ] Add user-facing limitations for data persistence.
- [ ] Add user-facing limitations for CPU-only scope.

Validation/Evidence:
- Pending.

## Step Log

- 2026-05-21T02:04:43Z | Created initial local implementation plan and threat model from GitLab issue #21 scope. | status=active | evidence=local plan file
- 2026-05-21T02:07:27Z | Validated the plan frontmatter, required sections, whitespace, and secret-marker hygiene. | status=active | evidence=`plan_doc.py validate`; `git diff --check`; required-section `rg`; secret-marker `rg`
- 2026-05-21T02:11:25Z | Opened MR !95, requested reviewer `julianpistorius`, and updated GitLab issue #21 with Part 1 evidence. | status=active | evidence=https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/95; issue note `3370534200`

## Validation

Required local checks for this plan:

```bash
python3 /home/exouser/.codex/skills/implementation-plan/scripts/plan_doc.py validate docs/central-hub-remote-openstack-implementation-plan.md
git diff --check
rg -n "gitlab_issue|## Summary|## Problem|## Success Criteria|## Out Of Scope|## Constraints|## Parts|## Step Log|## Validation|## Risks|## Publish Targets|## Handoff" docs/central-hub-remote-openstack-implementation-plan.md
```

Expected results:

- `plan_doc.py validate` passes.
- `git diff --check` returns no whitespace errors.
- Required-section `rg` finds all required sections.
- Secret-pattern scan returns no matches for credential secret env vars, token
  assignments, password assignments, private key markers, or raw kubeconfig
  payload markers.

Required GitLab checks after issue update:

```bash
glab issue view 21 -R jetstream-cloud/jetstream2/eot/hubs/config --output json
glab api 'projects/jetstream-cloud%2Fjetstream2%2Feot%2Fhubs%2Fconfig/issues/21/notes?per_page=20&sort=asc'
```

## Risks

| Risk | Owner | Mitigation | Validation | Kill Criterion |
|---|---|---|---|---|
| Identity confusion | Hub auth owner | Use stable identity claim and record mapping from Hub user to Keystone user/project | Auth tests cover changed display name, email, and username cases | Hub identity cannot be mapped to a stable Keystone identity |
| Cross-project spawn | Broker owner | Verify authorization before any OpenStack mutation and bind session to one project ID | Unauthorized project selection test creates no OpenStack resources | Any unauthorized project mutation |
| OpenStack credential leakage | Broker owner | Store credentials only in broker-managed secret storage and never mount them into notebooks | Notebook secret scan and log scan pass | Any OpenStack credential appears in notebook, logs, metrics, issue text, or browser output |
| EdgeVPN token leakage | Broker owner | Generate per-cluster token and keep it out of notebook namespace | Notebook env, files, Secret mounts, and logs do not contain token | Any EdgeVPN token appears outside broker/bootstrap scope |
| Kubeconfig or Outpost key leakage | Outpost owner | Use service-specific credentials and namespace isolation | Notebook cannot access kubeconfig, Outpost key, or broker admin token | User notebook can read remote cluster admin material |
| Tunnel exposure | Network owner | Route notebook only through Central Hub path and fail closed on tunnel errors | Public ingress scan finds no broad notebook endpoint | Tunnel requires broad inbound access to user project |
| Quota exhaustion | Broker owner | Run preflight quota checks and enforce per-project/session limits | Insufficient quota test creates no resources | Broker creates resources beyond configured quota budget |
| Orphaned billable resources | Cleanup owner | Tag all resources and run reconciler every `5m` | Broker crash test leaves tagged resources and reconciler removes them | Reconciler cannot remove leaked billable resources |
| Cleanup failure | Cleanup owner | Make delete operations idempotent and read back remote state after mutation | Partial failure test resumes cleanup after restart | Manual cleanup is required for normal failed spawn |
| Bootstrap reliability | Backend owner | Keep CPU-only spike and compare Kairos-on-Ubuntu with direct K3s/EdgeVPN fallback | Ten spawn/stop cycles complete with at least `95%` success | Repeatability test success is below `95%` |
| Operator complexity | Operator owner | Add runbook and end-to-end walkthrough before pilot | Operator follows staging runbook without extra decisions | Operator cannot explain resource ownership and cleanup path |

## Publish Targets

- Canonical local plan: `docs/central-hub-remote-openstack-implementation-plan.md`.
- GitLab issue: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/work_items/21.
- GitLab MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/95.

## Handoff

Continue in the dedicated worktree:

```bash
cd /home/exouser/dev/js2/hubs/worktrees/config-central-hub-remote-openstack-plan
```

Before live OpenStack mutation:

- review this threat model;
- update GitLab issue #21 with review evidence;
- confirm sacrificial OpenStack project;
- pin the featured Ubuntu Minimal image UUID;
- get explicit operator approval for the first live mutation.
