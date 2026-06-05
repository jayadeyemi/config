---
schema_version: 1
plan_id: community-hub-provisioning
title: Community Hub Provisioning And Monitoring Sync
status: done
created_at_utc: 2026-05-06T01:19:51Z
updated_at_utc: 2026-05-07T03:57:03Z
default_destination: local_markdown
publish_policy: draft_then_ask
update_cadence: every_small_step
targets:
  local_path: docs/community-hub-provisioning-implementation-plan.md
  logseq_page: null
  github_issue: null
  gitlab_issue: null
  github_pr: null
  gitlab_mr: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/54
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
- [x] Plaintext source directory `~/.config/openstack/ancillary-community-hub` is deleted.
- [x] Existing test Magnum cluster `community-hub` is deleted and absent.
- [x] OpenStack preflight passes for token, keypair `user-at-projects`, Magnum template, and network.
- [x] `terraform.tfvars` exists locally and is untracked.
- [x] Terraform initializes, validates, plans, and applies with `-parallelism=1`.
- [x] Temporary kubeconfig is exported and `kubectl get nodes -o wide` succeeds.
- [x] Argo CD is installed or verified and `community-hub-apps` exists.
- [x] `community-monitoring` is manually synced and reports `Synced` and `Healthy`.
- [x] Monitoring namespace has expected pods/services and zero PVCs.
- [x] `docs/community-jupyterhub-plan.md` and related plan docs reflect live evidence.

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
- `find ~/.config/openstack/ancillary-community-hub -maxdepth 1 -printf '%M %p\n'` shows directory mode `755` and file modes `644`.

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
- `test ! -e ~/.config/openstack/ancillary-community-hub` passed.

### Part 2: Delete Existing Test Cluster
Goal: Remove the operator-approved test Magnum cluster named `community-hub`.

Status: done

Red Test:
- `openstack coe cluster show community-hub` succeeds.

Green Test:
- `openstack coe cluster show community-hub` fails because the cluster is absent.

Steps:
- [x] Decrypt and source the encrypted Ancillary OpenRC in a secure temp dir.
- [x] Verify OpenStack token works.
- [x] Record current `community-hub` status without printing secrets.
- [x] Delete the existing `community-hub` Magnum cluster.
- [x] Wait until `openstack coe cluster show community-hub` reports absent.

Validation/Evidence:
- `openstack token issue -f value -c id >/dev/null` passed.
- `openstack coe cluster show community-hub -f value -c status -c health_status -c uuid` showed `CREATE_IN_PROGRESS`, `None`, and UUID `79203c72-f4f0-4ae3-985c-474a76b5bb28`.
- `openstack coe cluster delete community-hub` was accepted.
- Polling reported `DELETE_IN_PROGRESS`, then `cluster_absent`.

### Part 3: Provision Clean Magnum Cluster
Goal: Provision `community-hub` from the repo OpenTofu module.

Status: done

Red Test:
- No local `terraform.tfvars`, Terraform state, or `kubeconfig-community-hub` exists in the community module.

Green Test:
- Terraform apply succeeds and kubeconfig works.

Steps:
- [x] Create local untracked `terraform.tfvars` from `terraform.tfvars.example`.
- [x] Set `keypair_name = "user-at-projects"`.
- [x] Run OpenStack preflight for token, keypair, template, and network.
- [x] Run `terraform init`.
- [x] Run `terraform validate`.
- [x] Run `terraform plan`.
- [x] Run `terraform apply -parallelism=1`.
- [x] Export temporary kubeconfig with `openstack coe cluster config`.
- [x] Verify `kubectl get nodes -o wide`.
- [x] Apply documented Calico recovery for `NetworkPluginNotReady`.
- [x] Delete stale retry cluster and confirm absence.
- [x] Remove deleted cluster from local Terraform state.
- [x] Retry intended `3` control-plane, `1` worker topology.
- [x] Run early Calico watcher during retry.
- [x] Decide fallback only if retry stalls again.

Validation/Evidence:
- `openstack token issue -f value -c id >/dev/null` passed.
- `openstack keypair show user-at-projects -f value -c name` returned `user-at-projects`.
- `openstack coe cluster template show ce4a54dd-7d3d-486c-ab61-71d7a02b3076 -f value -c name -c uuid` returned `kubernetes-1-33-jammy-fixed-labels`.
- `openstack network show auto_allocated_network -f value -c name -c id` returned the network ID and name.
- `openstack flavor show m3.quad -f value -c name -c id` returned ID/name with a non-blocking flavor-access policy warning.
- Local ignored `infrastructure/opentofu/magnum/community/terraform.tfvars` created with `keypair_name = "user-at-projects"`.
- `terraform init` passed.
- `terraform validate` passed.
- `terraform plan -out=tfplan` passed with `3` to add, `0` to change, and `0` to destroy.
- `terraform apply -parallelism=1 tfplan` was interrupted after about `24m40s` because Magnum/CAPI stopped progressing.
- Temporary kubeconfig worked and `kubectl get nodes -o wide` showed one `Ready` control-plane node.
- Node diagnostics showed `NetworkPluginNotReady` before Calico recovery.
- `kubectl apply -f https://raw.githubusercontent.com/projectcalico/calico/v3.29.2/manifests/calico.yaml` passed and changed the first control-plane node from `NotReady` to `Ready`.
- Final status still showed only one OpenStack server, only one Kubernetes node, Magnum `CREATE_IN_PROGRESS`, nodegroups `CREATE_IN_PROGRESS`, and unchanged `updated_at=2026-05-06T01:27:27+00:00`.
- Recovery retry started after `openstack coe cluster delete community-hub` was accepted, `openstack coe cluster show community-hub` reported absent, no `community-hub` servers remained, `terraform state rm openstack_containerinfra_cluster_v1.main` removed the tainted cluster, and stale `tfplan` was deleted.
- Retry `terraform plan -out=tfplan` passed with `3` to add, `0` to change, and `0` to destroy.
- Retry `terraform apply -parallelism=1 tfplan` passed with `3` added, `0` changed, and `0` destroyed.
- Magnum cluster UUID is `87e07c1d-3f4c-4ce6-bc59-e22060a8905c`.
- Magnum status is `UPDATE_COMPLETE`; nodegroups `default-master`, `default-worker`, and `user-cpu` are `CREATE_COMPLETE`.
- Generated kubeconfig `infrastructure/opentofu/magnum/community/kubeconfig-community-hub` works.
- `kubectl --kubeconfig ./kubeconfig-community-hub get nodes -o wide` showed `3` Ready control-plane nodes, `1` Ready default worker, and `1` Ready `user-cpu` worker.
- `kubectl --kubeconfig ./kubeconfig-community-hub get pods -A -o wide` showed core system, Calico, OpenStack CSI, metrics-server, node-problem-detector, and node-feature-discovery pods running.
- Fallback to a smaller topology was not needed.

### Part 4: Bootstrap Argo CD And Sync Monitoring
Goal: Make GitOps root and monitoring app live on `community-hub`.

Status: active

Red Test:
- `kubectl -n argocd get application community-monitoring` fails.

Green Test:
- `community-monitoring` is `Synced` and `Healthy`.
- Monitoring namespace has expected pods/services and zero PVCs.

Steps:
- [x] Install or verify Argo CD in namespace `argocd`.
- [x] Install or verify SOPS AGE secret and `helm-secrets` CMP support.
- [x] Apply `gitops/argo/root/community-hub-apps.yaml`.
- [x] Verify child apps `community-registry-cache` and `community-monitoring` exist.
- [x] Verify `community-monitoring` has no automated sync policy.
- [x] Manually sync `community-monitoring`.
- [x] Fix CMP rendering so `kube-prometheus-stack` CRDs are included.
- [x] Fix Community Hub AppProject destinations so chart-owned `kube-system` Services are allowed.
- [x] Retry manual sync after the AppProject source fix merged.
- [x] Record second sync blockers.
- [x] Prepare follow-up config and GitOps source fixes.
- [x] Publish follow-up config and GitOps MRs.
- [x] Retry manual sync after the follow-up source fixes merge.
- [x] Verify monitoring pods/services.
- [x] Verify zero monitoring PVCs.

Validation/Evidence:
- `kubectl --kubeconfig ./kubeconfig-community-hub -n argocd get pods -o wide` showed all Argo CD pods Running; `argocd-repo-server` is `2/2` with the CMP sidecar.
- `argocd-repo-server` uses `quay.io/argoproj/argocd:v3.3.9` for the repo-server, CMP sidecar, `copyutil`, and `install-sops` init containers.
- `kubectl apply -n argocd -f argo/root/community-hub-apps.yaml` created `community-hub-apps`.
- `community-hub-apps` is `Synced` and `Healthy`.
- `community-monitoring` and `community-registry-cache` exist and have only `syncOptions`; no automated sync policy is present.
- Manual `community-monitoring` sync failed with `one or more synchronization tasks are not valid`.
- Failure causes: `PrometheusRule` and `ServiceMonitor` CRDs were missing because the CMP `helm template` command did not include chart CRDs; `kube-system` Service resources were denied because `community-hubs` AppProject did not allow destination namespace `kube-system`.
- Live `argocd-cmp-cm` was updated so CMP renders use `helm template --include-crds`; `argocd-repo-server` was restarted and rolled out.
- Local monitoring render with `--include-crds` returned `crds=10`, `servicemonitors=12`, `prometheusrules=34`, and `pvc=0`.
- GitOps source fix in branch `fix/community-monitoring-sync` adds `kube-system` to both Community Hub AppProject copies.
- `python3 scripts/validate_cluster_roots.py` passed after updating the expected Community Hub destinations.
- `kubectl kustomize argo/clusters/community` rendered `community-hubs`, `community-monitoring`, and destination `namespace: kube-system`.
- GitOps MR https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/merge_requests/20 merged.
- Live AppProject `community-hubs` allows `kube-system`.
- Retry exposed Prometheus Operator CRD failures with `metadata.annotations: Too long`; follow-up GitOps fix is `ServerSideApply=true`.
- Live Grafana dashboard and datasource sidecars crash on Kubernetes API TLS verification; follow-up config fix sets sidecar `skipTlsVerify` and unique health ports.
- `kubectl get pods,svc,pvc -n monitoring -o wide` showed monitoring pods and services, with zero PVCs.
- Config MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/60
- GitOps MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/merge_requests/21
- Config MR !60 and GitOps MR !21 merged by the operator.
- A source-only `ServerSideApply=true` sync still failed large Prometheus Operator CRDs because Argo CD client-side apply migration tried to write the last-applied annotation.
- Superseded MR https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/63 recorded the emergency CRD bootstrap used before the durable GitOps fix merged: CRDs came from `kube-prometheus-stack` chart `84.3.0`, were applied with server-side apply and force conflicts, `10` CRDs were applied, and the Prometheus Operator pod was restarted so it rediscovered the CRDs.
- Manual sync with `ServerSideApply=true` and `DisableClientSideApplyMigration=true` succeeded.
- `kubectl get application community-hub-apps community-monitoring -n argocd -o wide` returned both apps `Synced` and `Healthy`.
- `kubectl get prometheus -n monitoring -o wide` returned `READY=1`, `RECONCILED=True`, and `AVAILABLE=True`.
- `kubectl get pods -n monitoring` showed Grafana `3/3`, Prometheus `2/2`, operator `1/1`, kube-state-metrics `1/1`, and all node exporters running.
- `kubectl get pvc -n monitoring` returned `No resources found in monitoring namespace.`
- Prometheus readiness endpoint returned `Prometheus Server is Ready.`
- Prometheus query `count(up)` returned `44`.
- Prometheus query `count(up == 0)` returned an empty result.
- Grafana `/api/health` returned database `ok`, version `13.0.1`, and commit `a100054f`.

- 2026-06-05 ArgoCD reliability audit found stale failed ArgoCD pods from
  previous node `ephemeral-storage` pressure. Healthy replacement pods were
  already running, and all Community Hub `Application` objects were `Synced`
  and `Healthy`.
- Deleted stale failed pods `argocd-dex-server-57d8cfd767-rdtdz` and
  `argocd-repo-server-6fd574584-9whxz` after verifying replacement pods.
- Added live ArgoCD workload resource requests for application-controller,
  applicationset-controller, dex, notifications, redis, repo-server,
  cmp-server, and server containers so the scheduler accounts for
  `ephemeral-storage`, memory, and CPU.
- `kubectl --kubeconfig /tmp/community-hub.kubeconfig -n argocd get pods -o wide`
  returned only Running ArgoCD pods after the rollout.
- `kubectl --kubeconfig /tmp/community-hub.kubeconfig -n argocd get applications -o wide`
  returned `community-hub-apps`, `community-jhub-prod`,
  `community-jhub-test`, `community-monitoring`, and
  `community-registry-cache` as `Synced` and `Healthy`.
- Follow-up completed on 2026-06-05: GitOps MR !27 added declarative ArgoCD
  bootstrap source at `argo/bootstrap/community` for the install, repo-server
  CMP patch, and workload resource requests.
- Live `community-hub-apps` later reconciled to GitOps commit
  `21b145f1aa47010e28d283ce41371f3f2ad74a2e`; all ArgoCD pods were Running
  and all Community Hub `Application` objects were `Synced` and `Healthy`.

### Part 5: Documentation And MR Publication
Goal: Commit encrypted credentials and live evidence without leaking secrets.

Status: done

Red Test:
- No MR records encrypted Ancillary credential files or live provisioning evidence.

Green Test:
- MR exists with rendered Markdown, validation evidence, and no plaintext secret material.

Steps:
- [x] Commit encrypted credentials and this plan.
- [x] Update `docs/community-jupyterhub-plan.md` checkboxes after live validation.
- [x] Update monitoring plan with live sync evidence after monitoring is healthy.
- [x] Scan for plaintext secret values and local checkout paths before commit.
- [x] Render changed Markdown through GitLab before MR creation.
- [x] Create MR and record URL.

Validation/Evidence:
- Config MR https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/54 recorded encrypted credential and provisioning evidence.
- Config MR https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/62 records final monitoring live evidence.
- `python3 $CODEX_HOME/skills/implementation-plan/scripts/plan_doc.py validate docs/community-hub-provisioning-implementation-plan.md` passed.
- GitLab Markdown rendered changed docs and the MR description before MR creation.

## Step Log
- 2026-05-06T01:19:51Z | created provisioning implementation plan after encrypting Ancillary credentials and deleting plaintext source | status=active | evidence=secrets/openstack/ancillary-community-hub-clouds.yaml; secrets/openstack/app-cred-ancillary-community-hub-openrc.sh; plaintext source deleted
- 2026-05-06T01:23:05Z | deleted operator-approved test Magnum cluster named community-hub | status=active | evidence=openstack coe cluster delete community-hub accepted; subsequent poll reported cluster_absent
- 2026-05-06T01:24:05Z | completed OpenStack preflight and created local ignored terraform.tfvars | status=active | evidence=token, keypair, template, network, and flavor checks passed; terraform.tfvars sets user-at-projects
- 2026-05-06T01:51:29Z | blocked clean provisioning on stale Magnum/CAPI create after Calico recovery | status=blocked | evidence=terraform apply interrupted after about 24m40s; only one Ready control-plane node exists; nodegroups remain CREATE_IN_PROGRESS; Magnum updated_at unchanged since 2026-05-06T01:27:27+00:00
- 2026-05-06T02:20:55Z | deleted stale retry cluster and cleaned local Terraform state for intended topology retry | status=active | evidence=cluster_absent; no community-hub servers; terraform state contains only network data source
- 2026-05-06T02:39:43Z | completed clean Community Hub provisioning retry with intended topology | status=active | evidence=terraform apply passed; Magnum UPDATE_COMPLETE; all 5 Kubernetes nodes Ready; fallback not needed
- 2026-05-06T02:47:45Z | bootstrapped Argo CD and found monitoring sync blockers | status=active | evidence=Argo CD pods Running; community-hub-apps Synced/Healthy; community-monitoring manual sync failed because CRDs were omitted and kube-system destination was denied
- 2026-05-06T02:52:23Z | fixed monitoring sync blockers in live CMP and GitOps source | status=active | evidence=live CMP now uses --include-crds; render count crds=10 and pvc=0; GitOps validator passed with kube-system destination
- 2026-05-06T02:58:29Z | recovered missed live-bootstrap docs into follow-up config MR and opened GitOps sync fix MR | status=active | evidence=config MR https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/54; gitops MR https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/merge_requests/20
- 2026-05-06T22:59:34Z | recorded post-AppProject monitoring blockers and source fixes | status=active | evidence=CRD annotation-size failure; Grafana sidecar TLS and health-port failures; zero monitoring PVCs
- 2026-05-07T01:22:52Z | published follow-up monitoring MRs | status=active | evidence=config MR https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/60; gitops MR https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/merge_requests/21
- 2026-05-07T03:14:41Z | verified Community Hub monitoring live health after merged follow-up MRs | status=active | evidence=community-hub-apps and community-monitoring Synced/Healthy; Prometheus reconciled and available; Grafana health ok; Prometheus targets count=44 and unhealthy count=0; monitoring pvc_count=0
- 2026-05-07T03:14:41Z | identified one durability follow-up for future CRD syncs | status=active | evidence=GitOps source needs DisableClientSideApplyMigration=true because source-only ServerSideApply sync still triggered Argo CD client-side apply migration
- 2026-05-07T03:21:37Z | published GitOps durability follow-up MR | status=active | evidence=https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/merge_requests/23
- 2026-05-07T03:23:26Z | published docs MR with monitoring live evidence | status=active | evidence=https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/62
- 2026-05-07T03:28:00Z | fixed GitOps MR CUE validation after CI caught schema drift | status=active | evidence=`cue/argo.cue` now permits `DisableClientSideApplyMigration=true`; `scripts/validate_cue.sh` passed
- 2026-05-07T03:57:03Z | salvaged CRD-bootstrap evidence from superseded MR !63 and verified merged GitOps durability live | status=done | evidence=MR !63 conflict reviewed; live `community-hub-apps` Synced/Healthy at revision `837ad5292b87af1f71a7d60e6a132f9823e4a807`; live sync options include `DisableClientSideApplyMigration=true`
- 2026-05-07T04:00:23Z | opened replacement docs MR and closed superseded MR !63 | status=done | evidence=replacement MR https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/64; MR !63 closed after rendered superseded comment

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
- GitLab provisioning evidence MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/54
- GitLab monitoring live evidence MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/62
- GitLab CRD-bootstrap evidence MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/64

## Handoff
Community Hub provisioning is complete with the intended topology. Argo CD is
bootstrapped. `community-monitoring` is `Synced` and `Healthy` with no
monitoring PVCs. Config MR !62 records the live evidence. GitOps MR !23 persists
`DisableClientSideApplyMigration=true` and updates CUE validation so future
large-CRD syncs do not depend on a manual sync option. Superseded MR !63 has
been reviewed for unique evidence and closed; config MR !64 carries the salvage
patch. Do not merge any MR without explicit operator instruction.
