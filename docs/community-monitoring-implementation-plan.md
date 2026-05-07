---
schema_version: 1
plan_id: community-monitoring
title: Community Monitoring GitOps
status: done
created_at_utc: 2026-05-05T16:33:48Z
updated_at_utc: 2026-05-07T03:57:03Z
default_destination: local_markdown
publish_policy: draft_then_ask
update_cadence: every_small_step
targets:
  local_path: docs/community-monitoring-implementation-plan.md
  logseq_page: null
  github_issue: null
  gitlab_issue: null
  github_pr: null
  gitlab_mr: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/merge_requests/19
---
# Community Monitoring GitOps

## Summary
Implement the next community JupyterHub tranche: GitOps-managed monitoring for
the new Community Hub cluster using `kube-prometheus-stack` chart `84.3.0`.
The deployment must avoid Docker Hub images, create no monitoring PVCs, keep
Alertmanager external routing out of v1, and use SOPS for Grafana admin
credentials.

## Problem
The community JupyterHub plan requires cluster monitoring after bootstrap.
The Community Hub root/project currently has only the registry-cache
application. Monitoring is not yet represented in config values, encrypted
secrets, GitOps applications, or validation. A naive chart install is not
acceptable because the Grafana dependency defaults to Docker Hub images and
persistent storage unless explicitly constrained.

## Success Criteria
- [x] `projects/community/values/monitoring.yaml` renders `kube-prometheus-stack` `84.3.0`.
- [x] `projects/community/secrets/monitoring.sops.yaml` decrypts and supplies Grafana admin credentials without plaintext secrets in Git.
- [x] Rendered monitoring manifests contain no Docker Hub images, no unqualified image names, and no `:latest` tags.
- [x] Rendered monitoring manifests create no `PersistentVolumeClaim` resources.
- [x] GitOps has a Community Hub monitoring app and `monitoring` namespace destination wired into the cluster root.
- [x] `docs/community-jupyterhub-plan.md` reflects completed monitoring scaffold steps and remaining live-sync checks.
- [x] Both config and gitops MRs have rendered Markdown descriptions verified before publication or update.
- [x] Post-merge AppProject fix allows chart-owned `kube-system` Services.
- [x] Rendered Grafana sidecars have `SKIP_TLS_VERIFY=true` and unique health ports.
- [x] Follow-up config and GitOps MRs are published with rendered Markdown.
- [x] `community-monitoring` uses server-side apply for large CRDs and syncs `Synced` and `Healthy`.
- [x] GitOps source disables Argo CD client-side apply migration so future CRD syncs do not depend on manual sync options.

## Out Of Scope
- Public Grafana ingress, DNS, TLS, or external authentication.
- Durable Prometheus/Grafana storage, Thanos, object-storage retention, or remote-write.
- Alertmanager receivers, paging, Slack/email/webhook routing, and alert tuning.
- Replacing the temporary registry-cache with the Jetstream2 container image registry.

## Constraints
- Read and follow the applicable workspace and repo `AGENTS.md` files before editing.
- Use git worktrees and keep primary checkouts clean except explicit fast-forward pulls.
- Do not merge any MR without explicit user instruction.
- Never use Docker Hub registry for new container image sources.
- Keep `monitoring_enabled = "false"` in Magnum/OpenTofu; monitoring is GitOps-managed.
- Use SOPS with `sops/.sops.yaml` AGE recipient policy for `projects/*/secrets`.
- Config MR must merge before GitOps MR because GitOps tracks config `main`.
- Live cluster access starts after the GitOps MR merges, when an operator syncs and validates the Argo CD application.
- OpenStack credentials are not needed for this MR; use them only for Magnum state, kubeconfig refresh, or cluster/nodegroup operations.
- Verify Markdown rendering for MR descriptions/comments before creating or updating them.
- Update this plan after every small implementation step with exact evidence.

## Parts

### Part 1: Config Monitoring Values
Goal: Add renderable monitoring values with explicit no-PVC and no-Docker-Hub defaults.

Status: done

Red Test:
- `test -f projects/community/values/monitoring.yaml` fails.
- A minimal chart render without overrides would include Docker Hub Grafana image defaults.

Green Test:
- `helm template community-monitoring prometheus-community/kube-prometheus-stack --version 84.3.0 --namespace monitoring --include-crds --values projects/community/values/monitoring.yaml --values <decrypted-secret>` succeeds.
- Rendered image scan passes `scripts/validate_image_sources.py`.
- Rendered YAML has zero `PersistentVolumeClaim` resources.

Steps:
- [x] Add `projects/community/values/monitoring.yaml`.
- [x] Set `alertmanager.enabled: false`.
- [x] Enable Grafana and default dashboards, but disable Grafana ingress and persistence.
- [x] Override Grafana image to `mirror.gcr.io/grafana/grafana:13.0.1`.
- [x] Disable Grafana test framework and init-chown jobs to avoid Docker Hub helper images.
- [x] Enable Prometheus with `retention: 6h` and no `storageSpec`.
- [x] Keep `crds.enabled: true` and `crds.upgradeJob.enabled: false`.

Validation/Evidence:
- `helm template community-monitoring prometheus-community/kube-prometheus-stack --version 84.3.0 --namespace monitoring --values projects/community/values/monitoring.yaml --values /tmp/community-monitoring-secret.yaml > /tmp/community-monitoring.yaml` passed.
- `python3 scripts/validate_image_sources.py /tmp/community-monitoring.yaml` passed.
- Rendered YAML contained `116` docs and `0` `PersistentVolumeClaim` resources.

### Part 2: SOPS Grafana Admin Secret
Goal: Add encrypted Grafana admin credentials consumed by the monitoring values.

Status: done

Red Test:
- `sops -d projects/community/secrets/monitoring.sops.yaml` fails because the file does not exist.

Green Test:
- `sops -d projects/community/secrets/monitoring.sops.yaml` succeeds.
- Decrypted YAML contains `grafana.admin.existingSecret`, `grafana.admin.userKey`, `grafana.admin.passwordKey`, and an `extraManifests` Secret or equivalent chart-supported secret source.

Steps:
- [x] Create `projects/community/secrets/monitoring.sops.yaml`.
- [x] Generate a random Grafana admin password locally.
- [x] Store only encrypted secret material in Git.
- [x] Confirm the rendered Secret name matches `grafana.admin.existingSecret`.

Validation/Evidence:
- `sops -d projects/community/secrets/monitoring.sops.yaml > /tmp/community-monitoring-secret.yaml` passed.
- Rendered YAML contained one Secret named `community-monitoring-grafana-admin`.

### Part 3: CMP And Documentation Updates
Goal: Make Argo rendering support `prometheus-community/*` charts and keep docs/checklists current.

Status: done

Red Test:
- Existing CMP repo-add logic only handles `jupyterhub/*`, so `HELM_CHART=prometheus-community/kube-prometheus-stack` would not have the repo available.

Green Test:
- CMP dry-run renders monitoring with `VALUES_1` and SOPS-decrypted `VALUES_2`.
- Existing JupyterHub and registry-cache CMP dry-runs still render.

Steps:
- [x] Update `docs/runbook.md` CMP snippet to add/update the Prometheus Community Helm repo when `HELM_CHART` starts with `prometheus-community/`.
- [x] Update `projects/community/README.md` with monitoring render instructions and credential requirements.
- [x] Update `docs/community-jupyterhub-plan.md` monitoring checkboxes and update log.
- [x] Record evidence in this plan after this part.

Validation/Evidence:
- CMP-style local render for `HELM_CHART=prometheus-community/kube-prometheus-stack`, `HELM_VERSION=84.3.0`, `VALUES_1=projects/community/values/monitoring.yaml`, and `VALUES_2=projects/community/secrets/monitoring.sops.yaml` passed with local `SOPS_AGE_KEY_FILE`.
- Existing JupyterHub CMP-style render for `jupyterhub/jupyterhub` chart `4.3.4` passed.
- Existing registry-cache render passed.
- GitLab Markdown rendered `docs/community-monitoring-implementation-plan.md`, `docs/community-jupyterhub-plan.md`, `docs/runbook.md`, and `projects/community/README.md`.

### Part 4: GitOps Monitoring App
Goal: Add the ArgoCD Application and project/root wiring for monitoring after config support exists on `main`.

Status: done

Red Test:
- `argo/apps/community/monitoring.yaml` and `argo/clusters/community/monitoring.yaml` do not exist.
- `scripts/validate_cluster_roots.py` currently expects only `registry-cache.yaml` for Community Hub.

Green Test:
- `python3 scripts/validate_cluster_roots.py` passes.
- `kubectl kustomize argo/clusters/community` renders AppProject plus registry-cache plus monitoring apps.
- The monitoring app uses `helm-secrets` with `HELM_CHART=prometheus-community/kube-prometheus-stack`, `HELM_VERSION=84.3.0`, `VALUES_1=projects/community/values/monitoring.yaml`, and `VALUES_2=projects/community/secrets/monitoring.sops.yaml`.

Steps:
- [x] Add `monitoring` to Community Hub AppProject destinations in both project copies.
- [x] Add Community Hub monitoring application under `argo/apps/community/`.
- [x] Add matching cluster-bundled application under `argo/clusters/community/`.
- [x] Add `monitoring.yaml` to `argo/clusters/community/kustomization.yaml`.
- [x] Update `scripts/validate_cluster_roots.py` expected app/resource sets.
- [x] Keep automated sync policy consistent with monitoring readiness decision in the MR description.

Validation/Evidence:
- `python3 scripts/validate_cluster_roots.py` passed on GitOps branch `feat/community-monitoring-gitops`.
- `kubectl kustomize argo/clusters/community` rendered AppProject plus `community-monitoring` and `community-registry-cache`.
- Rendered `community-monitoring` app uses manual sync with `CreateNamespace=true` and no `automated` sync policy.

### Part 5: MR Publication And Review Readiness
Goal: Publish reviewable config and gitops MRs without merging and with validated Markdown.

Status: done

Red Test:
- No MR exists for the monitoring config/gitops branches.

Green Test:
- Config MR exists against `main`, includes validation evidence, and Markdown rendering has been checked.
- GitOps MR exists against `main`, includes validation evidence, notes config MR dependency, and Markdown rendering has been checked.
- Both pipelines are successful or any pipeline failure is documented in this plan before handoff.

Steps:
- [x] Commit and push config branch first.
- [x] Verify config MR description Markdown rendering before MR create/update.
- [x] Create config MR and record URL.
- [x] After config MR merge by user, rebase or branch gitops from current `main`.
- [x] Commit and push gitops branch.
- [x] Verify gitops MR description Markdown rendering before MR create/update.
- [x] Create gitops MR and record URL.

Validation/Evidence:
- Config MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/51
- Config MR merged by user before GitOps work.
- GitOps MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/merge_requests/19
- GitOps MR is mergeable with pipeline https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/pipelines/2502777038 passed.
- GitLab Markdown rendered the config MR description before MR creation.
- GitLab Markdown rendered the gitops MR description before MR creation.
- Commit `7958df0` pushed to `feat/community-monitoring-config`.
- Commit `e54efa8` pushed to `feat/community-monitoring-gitops`.

### Part 6: Post-Merge Live Sync Fixes
Goal: Fix blockers found during the first live `community-monitoring` sync.

Status: done

Red Test:
- Manual `community-monitoring` sync fails with `one or more synchronization tasks are not valid`.

Green Test:
- `community-monitoring` syncs successfully after CRDs render and `kube-system` resources are permitted.

Steps:
- [x] Record the failed live sync evidence.
- [x] Update live CMP rendering to pass `--include-crds`.
- [x] Update `docs/runbook.md` so future CMP installs include Helm chart CRDs.
- [x] Add `kube-system` to the Community Hub AppProject destinations in GitOps source.
- [x] Update `scripts/validate_cluster_roots.py` expected Community Hub destinations.
- [x] Merge or otherwise apply the GitOps AppProject fix.
- [x] Retry manual `community-monitoring` sync.

Validation/Evidence:
- Failed sync reported missing `monitoring.coreos.com/PrometheusRule` and `monitoring.coreos.com/ServiceMonitor` CRDs.
- Failed sync reported `namespace kube-system is not permitted in project 'community-hubs'`.
- Live `argocd-cmp-cm` now renders with `helm template --include-crds`; `argocd-repo-server` rolled out after the update.
- Local render with `--include-crds` returned `crds=10`, `servicemonitors=12`, `prometheusrules=34`, and `pvc=0`.
- GitOps branch `fix/community-monitoring-sync` adds destination namespace `kube-system` to both Community Hub AppProject copies.
- `python3 scripts/validate_cluster_roots.py` passed after the expected destination set included `kube-system`.
- `kubectl kustomize argo/clusters/community` rendered destination `namespace: kube-system`.
- GitOps MR https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/merge_requests/20 merged.
- Live AppProject `community-hubs` now allows destination namespace `kube-system`.
- Retry progressed past the AppProject denial and exposed CRD annotation-size and Grafana sidecar blockers.

### Part 7: CRD Apply And Grafana Sidecar Fix
Goal: Fix blockers found after the AppProject fix merged.

Status: active

Red Test:
- `community-monitoring` is `OutOfSync` and `Progressing`.
- Argo CD fails several Prometheus Operator CRDs with `metadata.annotations: Too long`.
- Grafana sidecars crash with Kubernetes API TLS verification errors and duplicate default health port binding.

Green Test:
- GitOps `community-monitoring` apps render `ServerSideApply=true`.
- Monitoring values render Grafana sidecars with `SKIP_TLS_VERIFY=true`, dashboard `HEALTH_PORT=8083`, and datasource `HEALTH_PORT=8081`.
- After operator merge and manual sync, `community-monitoring` reports `Synced` and `Healthy`.

Steps:
- [x] Record live CRD and Grafana sidecar failure evidence.
- [x] Add Grafana sidecar TLS and health-port overrides to `projects/community/values/monitoring.yaml`.
- [x] Validate CRD-inclusive monitoring render returns `10` CRDs.
- [x] Validate workload render has zero PVCs and corrected Grafana sidecar environment.
- [x] Validate workload render image sources.
- [x] Add `ServerSideApply=true` to both GitOps `community-monitoring` application copies.
- [x] Validate GitOps cluster root render.
- [x] Publish config MR.
- [x] Publish GitOps MR.
- [x] After operator merge, refresh `community-hub-apps` and manually sync `community-monitoring`.
- [x] Verify monitoring pods, services, Prometheus targets, Grafana health, and zero PVCs.

Validation/Evidence:
- Live `community-monitoring` operation failed CRDs with `metadata.annotations: Too long`.
- Live Grafana dashboard and datasource sidecars failed with `SSLCertVerificationError: Missing Authority Key Identifier`; datasource sidecar also hit `OSError: [Errno 98] Address in use`.
- `helm template ... --include-crds` passed and rendered `crds=10`.
- Non-CRD workload render passed `scripts/validate_image_sources.py`.
- Workload invariant check returned `docs=116 pvc_count=0 grafana_sidecar_env=ok`.
- GitOps validator returned `cluster-root validation passed`.
- `kubectl kustomize argo/clusters/community` rendered `ServerSideApply=true` on `community-monitoring`.
- Config MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/60
- GitOps MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/merge_requests/21
- GitLab Markdown rendered changed plan docs, `projects/community/README.md`, and both MR descriptions.
- Config MR !60 and GitOps MR !21 merged by the operator.
- A source-only `ServerSideApply=true` sync still failed large Prometheus Operator CRDs because Argo CD client-side apply migration tried to write the last-applied annotation.
- Superseded MR https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/63 recorded the emergency CRD bootstrap used before the durable GitOps fix merged: CRDs came from `kube-prometheus-stack` chart `84.3.0`, were applied with server-side apply and force conflicts, `10` CRDs were applied, and the Prometheus Operator pod was restarted so it rediscovered the CRDs.
- Manual sync with `ServerSideApply=true` and `DisableClientSideApplyMigration=true` succeeded.
- `kubectl get application community-monitoring -n argocd -o wide` returned `Synced` and `Healthy` at config revision `b83b6b64c36cfd6d20e3826ebf08811b01eb8670`.
- `kubectl get prometheus -n monitoring -o wide` returned `READY=1`, `RECONCILED=True`, and `AVAILABLE=True`.
- `kubectl get pods -n monitoring` showed Grafana `3/3`, Prometheus `2/2`, operator `1/1`, kube-state-metrics `1/1`, and all node exporters running.
- `kubectl get pvc -n monitoring` returned `No resources found in monitoring namespace.`
- Prometheus readiness endpoint returned `Prometheus Server is Ready.`
- Prometheus query `count(up)` returned `44`.
- Prometheus query `count(up == 0)` returned an empty result.
- Grafana `/api/health` returned database `ok`, version `13.0.1`, and commit `a100054f`.

### Part 8: Persist Client-Side Apply Migration Disable
Goal: Make the successful large-CRD sync option durable in GitOps source.

Status: done

Red Test:
- Both GitOps `community-monitoring` Application copies contain `ServerSideApply=true` but not `DisableClientSideApplyMigration=true`.

Green Test:
- Both GitOps `community-monitoring` Application copies render `DisableClientSideApplyMigration=true`.
- GitOps validation passes.
- MR is merged by the operator.

Steps:
- [x] Add `DisableClientSideApplyMigration=true` to `argo/apps/community/monitoring.yaml`.
- [x] Add `DisableClientSideApplyMigration=true` to `argo/clusters/community/monitoring.yaml`.
- [x] Validate GitOps cluster root render.
- [x] Verify GitLab Markdown rendering for the MR description.
- [x] Publish GitOps MR and record URL.

Validation/Evidence:
- `python3 scripts/validate_cluster_roots.py` passed.
- `scripts/validate_cue.sh` passed after `cue/argo.cue` allowed `DisableClientSideApplyMigration=true` for `#CommunityMonitoringApp`.
- `kubectl kustomize argo/clusters/community` rendered `DisableClientSideApplyMigration=true` on `community-monitoring`.
- GitLab Markdown rendered the GitOps MR description before MR creation.
- GitOps MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/merge_requests/23
- GitOps MR !23 merged by the operator.
- Live `community-hub-apps` is `Synced` and `Healthy` at revision `837ad5292b87af1f71a7d60e6a132f9823e4a807`.
- Live `community-monitoring` sync options are `CreateNamespace=true`, `ServerSideApply=true`, and `DisableClientSideApplyMigration=true`.

## Step Log
- 2026-05-05T16:33:48Z | Plan scaffold created with `plan_doc.py init`. | status=draft | evidence=docs/community-monitoring-implementation-plan.md
- 2026-05-05T16:34:00Z | Replaced scaffold with decision-complete monitoring tranche plan. | status=active | evidence=local Markdown update pending validation
- 2026-05-05T16:38:04Z | validated plan structure | status=active | evidence=plan_doc.py validate docs/community-monitoring-implementation-plan.md -> valid true
- 2026-05-05T17:50:44Z | removed operator-machine hardcoded paths from plan and runbook text | status=active | evidence=portable path scan against edited docs -> no local checkout paths
- 2026-05-05T21:46:44Z | renamed future registry target to Jetstream2 container image registry | status=active | evidence=docs/community-monitoring-implementation-plan.md
- 2026-05-05T22:30:45Z | renamed monitoring plan paths and identifiers to community | status=active | evidence=docs/community-monitoring-implementation-plan.md
- 2026-05-05T22:39:11Z | clarified that GitOps community root/project rename is pending before monitoring work | status=active | evidence=docs/community-monitoring-implementation-plan.md
- 2026-05-05T23:34:16Z | added config-side monitoring values, generated encrypted Grafana admin values, and updated CMP/docs | status=active | evidence=projects/community/values/monitoring.yaml; projects/community/secrets/monitoring.sops.yaml; docs/runbook.md; projects/community/README.md; docs/community-jupyterhub-plan.md
- 2026-05-05T23:37:10Z | validated config-side monitoring render, image policy, no-PVC requirement, Grafana admin Secret, and CMP repo handling | status=active | evidence=helm template passed; image-source validation passed; rendered 116 docs with pvc_count=0 and grafana_admin_secret_count=1; CMP-style monitoring, JupyterHub, and registry-cache renders passed
- 2026-05-05T23:40:43Z | rendered changed config Markdown through GitLab before commit | status=active | evidence=GitLab /markdown API returned non-empty HTML for monitoring plan, community JupyterHub plan, runbook, and community README
- 2026-05-05T23:44:41Z | created config monitoring MR and recorded publication evidence | status=active | evidence=https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/51
- 2026-05-05T23:45:28Z | corrected plan part statuses after GitLab Markdown render review | status=active | evidence=Part 4 remains pending; Part 5 is active for MR publication tracking
- 2026-05-06T00:31:48Z | started GitOps monitoring branch after config MR merge and added Community Hub monitoring app wiring | status=active | evidence=gitops branch feat/community-monitoring-gitops; manual-sync app wiring pending validation
- 2026-05-06T00:32:42Z | validated GitOps Community Hub monitoring app wiring | status=active | evidence=python3 scripts/validate_cluster_roots.py passed; kubectl kustomize argo/clusters/community rendered community-monitoring with manual sync
- 2026-05-06T00:35:01Z | created GitOps monitoring MR and recorded publication evidence | status=active | evidence=https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/merge_requests/19
- 2026-05-06T00:35:47Z | verified GitOps MR mergeability and pipeline | status=active | evidence=mergeable; pipeline https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/pipelines/2502777038 passed
- 2026-05-06T02:47:45Z | first live manual sync failed after GitOps MR merge | status=active | evidence=missing Prometheus Operator CRDs and AppProject denied kube-system Services
- 2026-05-06T02:52:23Z | fixed live CMP CRD rendering and prepared GitOps AppProject source fix | status=active | evidence=argocd-cmp-cm uses --include-crds; render crds=10 and pvc=0; GitOps validator passed with kube-system destination
- 2026-05-06T02:58:29Z | opened GitOps monitoring sync fix MR | status=active | evidence=https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/merge_requests/20
- 2026-05-06T22:59:34Z | found and fixed second monitoring sync blockers in source | status=active | evidence=CRD client-side apply annotations too large; Grafana sidecar TLS and health-port failures; config render and GitOps render validations passed
- 2026-05-07T01:22:52Z | published follow-up config and GitOps MRs | status=active | evidence=config MR https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/60; gitops MR https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/merge_requests/21
- 2026-05-07T03:14:41Z | verified live monitoring healthy after merged follow-up MRs and manual sync with client-side apply migration disabled | status=active | evidence=community-monitoring Synced/Healthy; Prometheus reconciled and available; Grafana health ok; Prometheus targets count=44 and unhealthy count=0; monitoring pvc_count=0
- 2026-05-07T03:14:41Z | started durable GitOps source fix for Argo CD client-side apply migration | status=active | evidence=added DisableClientSideApplyMigration=true to both community-monitoring Application copies
- 2026-05-07T03:21:37Z | published GitOps client-side apply migration follow-up MR | status=active | evidence=https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/merge_requests/23
- 2026-05-07T03:23:26Z | published config docs MR with monitoring live evidence | status=active | evidence=https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/62
- 2026-05-07T03:28:00Z | fixed GitOps MR CUE validation after CI caught schema drift | status=active | evidence=`cue/argo.cue` now permits `DisableClientSideApplyMigration=true`; `scripts/validate_cue.sh` passed; MR !23 description updated after GitLab Markdown render
- 2026-05-07T03:57:03Z | salvaged unique CRD-bootstrap evidence from superseded MR !63 and verified merged GitOps durability live | status=done | evidence=MR !63 conflict reviewed; live `community-hub-apps` Synced/Healthy at revision `837ad5292b87af1f71a7d60e6a132f9823e4a807`; live sync options include `DisableClientSideApplyMigration=true`
- 2026-05-07T04:00:23Z | opened replacement docs MR and closed superseded MR !63 | status=done | evidence=replacement MR https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/64; MR !63 closed after rendered superseded comment

## Validation
Planned commands:
```bash
plan_doc.py validate docs/community-monitoring-implementation-plan.md
sops -d projects/community/secrets/monitoring.sops.yaml
helm template community-monitoring prometheus-community/kube-prometheus-stack --version 84.3.0 --namespace monitoring --include-crds --values projects/community/values/monitoring.yaml --values /tmp/community-monitoring-secret.yaml > /tmp/community-monitoring.yaml
python3 scripts/validate_image_sources.py /tmp/community-monitoring.yaml
python3 - <<'EOF'
from pathlib import Path
import yaml
docs = [d for d in yaml.safe_load_all(Path('/tmp/community-monitoring.yaml').read_text()) if d]
pvcs = [d for d in docs if d.get('kind') == 'PersistentVolumeClaim']
assert not pvcs, [d['metadata']['name'] for d in pvcs]
print(f"rendered {len(docs)} docs; pvc_count=0")
EOF
python3 scripts/validate_cluster_roots.py
kubectl kustomize argo/clusters/community
```

## Risks
- Risk: `mirror.gcr.io/grafana/grafana:13.0.1` may not stay available or may lag upstream Grafana.
  Mitigation: Validate with `docker manifest inspect` during implementation and switch to another non-Docker-Hub registry only with documented evidence.
- Risk: `extraManifests` plus SOPS may create ordering or naming drift for the Grafana admin Secret.
  Mitigation: Render the full chart and assert the Secret name matches `grafana.admin.existingSecret`.
- Risk: Monitoring CRDs may be too large or noisy for the MR review.
  Mitigation: Keep changes to values/GitOps only; do not vendor rendered manifests.
- Risk: GitOps app may sync before config MR is merged.
  Mitigation: Merge config first and note dependency explicitly in the gitops MR.
- Risk: Chart defaults can introduce images not visible from values inspection.
  Mitigation: Validate rendered manifests, not only values files.
- Risk: CRD-inclusive renders contain OpenAPI schema `image` fields that are not container images.
  Mitigation: Use CRD-inclusive render for CRD count and non-CRD workload render for image-source validation.
- Risk: `skipTlsVerify` weakens Grafana sidecar Kubernetes API verification.
  Mitigation: Scope it to Grafana sidecars and remove it when the Magnum API certificate chain has the required Authority Key Identifier.

## Publish Targets
- Local Markdown: canonical at `docs/community-monitoring-implementation-plan.md`.
- GitLab config MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/51
- GitLab gitops MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/merge_requests/19
- GitLab config follow-up MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/60
- GitLab GitOps follow-up MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/merge_requests/21
- GitLab GitOps client-side apply migration follow-up MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/merge_requests/23
- GitLab config live evidence follow-up MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/62
- GitLab CRD-bootstrap evidence follow-up MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/64
- Superseded GitLab config live-sync MR: https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/63
- Logseq/GitHub/GitLab issue projection: none unless explicitly requested.

## Handoff
Monitoring is live and durable in source. `community-monitoring` is `Synced`
and `Healthy`; GitOps `main` includes `DisableClientSideApplyMigration=true`
and matching CUE validation. Config MR !64 carries the salvaged CRD-bootstrap
evidence, and superseded MR !63 is closed. Never merge any MR without explicit
user instruction.
