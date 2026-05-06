---
schema_version: 1
plan_id: community-hub-provisioning
title: Community Hub Provisioning And Monitoring Sync
status: active
created_at_utc: 2026-05-06T01:19:51Z
updated_at_utc: 2026-05-06T01:19:51Z
default_destination: local_markdown
publish_policy: draft_then_ask
update_cadence: every_small_step
targets:
  local_path: docs/community-hub-provisioning-implementation-plan.md
  logseq_page: null
  github_issue: null
  gitlab_issue: null
  github_pr: null
  gitlab_mr: null
---
# Community Hub Provisioning And Monitoring Sync

## Summary
Provision the Jetstream2 Community Hub Magnum cluster `community-hub`, bootstrap
Argo CD, and manually sync the GitOps-managed `community-monitoring`
application. Store Ancillary OpenStack credentials only as SOPS-encrypted files.

## Problem
Config and GitOps monitoring MRs are merged, but no local `terraform.tfvars`,
Terraform state, or kubeconfig exists for `community-hub`. The operator also
created a test Magnum cluster named `community-hub` and approved deleting it
before clean provisioning.

## Success Criteria
- [x] Plaintext Ancillary OpenStack credential files are permission-restricted before encryption.
- [x] Ancillary OpenStack `clouds.yaml` and OpenRC are SOPS-encrypted in `secrets/openstack`.
- [x] Encrypted credentials decrypt successfully without printing secrets.
- [x] Plaintext source directory `/home/exouser/.config/openstack/ancillary-community-hub` is deleted.
- [ ] Existing test Magnum cluster `community-hub` is deleted and absent.
- [ ] OpenStack preflight passes for token, keypair `user-at-projects`, Magnum template, and network.
- [ ] `terraform.tfvars` exists locally and is untracked.
- [ ] Terraform initializes, validates, plans, and applies with `-parallelism=1`.
- [ ] Kubeconfig is exported and `kubectl get nodes -o wide` succeeds.
- [ ] Argo CD is installed or verified and `community-hub-apps` exists.
- [ ] `community-monitoring` is manually synced and reports `Synced` and `Healthy`.
- [ ] Monitoring namespace has expected pods/services and zero PVCs.
- [ ] `docs/community-jupyterhub-plan.md` and related plan docs reflect live evidence.

## Out Of Scope
- Creating test or prod JupyterHub Argo CD apps.
- DNS, TLS, OAuth, and public ingress.
- Durable monitoring storage, Thanos, remote-write, or Alertmanager routing.
- Selecting a different keypair or Magnum template.
- Merging any MR.

## Constraints
- Use git worktrees and keep primary checkouts clean except fast-forward pulls.
- Do not commit plaintext credentials, kubeconfigs, Terraform state, plans, or `terraform.tfvars`.
- Use `user-at-projects` as the keypair and stop if it is missing.
- Use Magnum template UUID `ce4a54dd-7d3d-486c-ab61-71d7a02b3076`.
- Keep `monitoring_enabled = "false"` and `kube_dashboard_enabled = "false"`.
- Delete the operator-provided plaintext credential directory only after SOPS decrypt validation.
- Do not merge any MR without explicit operator instruction.
- Verify GitLab Markdown rendering before MR descriptions or comments are created or updated.

## Parts

### Part 1: Secure Ancillary Credentials
Goal: Preserve the Ancillary credential only as SOPS-encrypted repo material.

Status: done

Red Test:
- `find /home/exouser/.config/openstack/ancillary-community-hub -maxdepth 1 -printf '%M %p\n'` shows directory mode `755` and file modes `644`.

Green Test:
- SOPS decrypt succeeds for both encrypted credential files.
- Plaintext source directory no longer exists.

Steps:
- [x] Set source directory mode to `700`.
- [x] Set source file modes to `600`.
- [x] Encrypt `clouds.yaml` to `secrets/openstack/ancillary-community-hub-clouds.yaml`.
- [x] Encrypt OpenRC to `secrets/openstack/app-cred-ancillary-community-hub-openrc.sh`.
- [x] Verify OpenRC decrypt matches source byte-for-byte.
- [x] Verify `clouds.yaml` decrypt matches source semantically.
- [x] Delete plaintext source files and directory.

Validation/Evidence:
- `sops -d secrets/openstack/ancillary-community-hub-clouds.yaml >/dev/null` passed.
- `sops -d secrets/openstack/app-cred-ancillary-community-hub-openrc.sh >/dev/null` passed.
- OpenRC decrypt comparison returned `openrc_cmp=0`.
- `clouds.yaml` semantic comparison returned `clouds_semantic_equal=true`.
- `test ! -e /home/exouser/.config/openstack/ancillary-community-hub` passed.

### Part 2: Delete Existing Test Cluster
Goal: Remove the operator-approved test Magnum cluster named `community-hub`.

Status: pending

Red Test:
- `openstack coe cluster show community-hub` succeeds.

Green Test:
- `openstack coe cluster show community-hub` fails because the cluster is absent.

Steps:
- [ ] Decrypt and source the encrypted Ancillary OpenRC in a secure temp dir.
- [ ] Verify OpenStack token works.
- [ ] Record current `community-hub` status without printing secrets.
- [ ] Delete the existing `community-hub` Magnum cluster.
- [ ] Wait until `openstack coe cluster show community-hub` reports absent.

Validation/Evidence:
- Pending.

### Part 3: Provision Clean Magnum Cluster
Goal: Provision `community-hub` from the repo OpenTofu module.

Status: pending

Red Test:
- No local `terraform.tfvars`, Terraform state, or `kubeconfig-community-hub` exists in the community module.

Green Test:
- Terraform apply succeeds and kubeconfig works.

Steps:
- [ ] Create local untracked `terraform.tfvars` from `terraform.tfvars.example`.
- [ ] Set `keypair_name = "user-at-projects"`.
- [ ] Run OpenStack preflight for token, keypair, template, and network.
- [ ] Run `terraform init`.
- [ ] Run `terraform validate`.
- [ ] Run `terraform plan`.
- [ ] Run `terraform apply -parallelism=1`.
- [ ] Export kubeconfig from `terraform output -raw kubeconfig_path`.
- [ ] Verify `kubectl get nodes -o wide`.

Validation/Evidence:
- Pending.

### Part 4: Bootstrap Argo CD And Sync Monitoring
Goal: Make GitOps root and monitoring app live on `community-hub`.

Status: pending

Red Test:
- `kubectl -n argocd get application community-monitoring` fails.

Green Test:
- `community-monitoring` is `Synced` and `Healthy`.
- Monitoring namespace has expected pods/services and zero PVCs.

Steps:
- [ ] Install or verify Argo CD in namespace `argocd`.
- [ ] Install or verify SOPS AGE secret and `helm-secrets` CMP support.
- [ ] Apply `gitops/argo/root/community-hub-apps.yaml`.
- [ ] Verify child apps `community-registry-cache` and `community-monitoring` exist.
- [ ] Verify `community-monitoring` has no automated sync policy.
- [ ] Manually sync `community-monitoring`.
- [ ] Verify monitoring pods/services.
- [ ] Verify zero monitoring PVCs.

Validation/Evidence:
- Pending.

### Part 5: Documentation And MR Publication
Goal: Commit encrypted credentials and live evidence without leaking secrets.

Status: pending

Red Test:
- No MR records encrypted Ancillary credential files or live provisioning evidence.

Green Test:
- MR exists with rendered Markdown, validation evidence, and no plaintext secret material.

Steps:
- [ ] Commit encrypted credentials and this plan.
- [ ] Update `docs/community-jupyterhub-plan.md` checkboxes after live validation.
- [ ] Update monitoring plan with live sync evidence after monitoring is healthy.
- [ ] Scan for plaintext secret values and local hardcoded paths before commit.
- [ ] Render changed Markdown through GitLab before MR creation.
- [ ] Create MR and record URL.

Validation/Evidence:
- Pending.

## Step Log
- 2026-05-06T01:19:51Z | created provisioning implementation plan after encrypting Ancillary credentials and deleting plaintext source | status=active | evidence=secrets/openstack/ancillary-community-hub-clouds.yaml; secrets/openstack/app-cred-ancillary-community-hub-openrc.sh; plaintext source deleted

## Validation
Planned commands:
```bash
sops -d secrets/openstack/ancillary-community-hub-clouds.yaml >/dev/null
sops -d secrets/openstack/app-cred-ancillary-community-hub-openrc.sh >/dev/null
openstack token issue
openstack keypair show user-at-projects
openstack coe cluster template show ce4a54dd-7d3d-486c-ab61-71d7a02b3076
openstack network show auto_allocated_network
terraform init
terraform validate
terraform plan
terraform apply -parallelism=1
kubectl get nodes -o wide
kubectl -n argocd get application community-hub-apps community-monitoring
kubectl -n monitoring get pods,svc,pvc
```

## Risks
- Risk: Deleting the test cluster may leave OpenStack resources in cleanup.
  Mitigation: Wait for Magnum cluster absence before Terraform apply.
- Risk: The keypair `user-at-projects` may not exist in Ancillary.
  Mitigation: Stop rather than selecting another keypair.
- Risk: Magnum/CAPI can report stale or slow status.
  Mitigation: Use reduced Terraform parallelism and kubeconfig readiness checks.
- Risk: Argo CD root automated sync can create child apps after merge.
  Mitigation: Keep the monitoring child manual-sync and verify before manual sync.
- Risk: Plaintext credentials can leak through shell output or files.
  Mitigation: Do not print decrypted content; use secure temp files and clean them.

## Publish Targets
- Local Markdown: canonical at `docs/community-hub-provisioning-implementation-plan.md`.
- GitLab MR: create after encrypted credentials and validation evidence are ready.

## Handoff
Continue with Part 2 by sourcing the encrypted Ancillary OpenRC from a secure temp directory. Delete the operator-approved test cluster `community-hub`, wait for absence, then provision the clean cluster. Do not merge any MR without explicit operator instruction.
