# Jetstream2 DataHub & Workbench Implementation Checklist

Work item: https://gitlab.com/jetstream-cloud/jetstream2/project-management/-/work_items/272

Last updated: 2026-05-14

## Decisions
- [x] Target deployment is a new Community Hub Magnum cluster in the Ancillary OpenStack project.
- [x] Use Git worktrees for implementation instead of editing the primary checkouts directly.
- [x] Use Magnum template `kubernetes-1-33-jammy-fixed-labels`.
- [x] Template UUID is `ce4a54dd-7d3d-486c-ab61-71d7a02b3076`.
- [x] Keep `kube_dashboard_enabled = "false"` explicit in OpenTofu.
- [x] Keep `monitoring_enabled = "false"` explicit in OpenTofu; monitoring is GitOps-managed after bootstrap.
- [x] Start with ACCESS/CILogon OIDC plus a manual allowlist.
- [x] Use public service name `Jetstream2 DataHub & Workbench`; keep JupyterHub as implementation detail.
- [x] Do not use dynamic per-user PVCs.
- [x] Use CephFS/Manila-backed POSIX storage for persistent user home content.
- [x] Use object storage for scratch, export, VM interchange, and later backups.
- [x] Require hard per-user home isolation through a KubeSpawner safe subPath.
- [x] Defer rclone or S3 proxy work to object scratch/export, not authoritative user homes.
- [x] Use a static Hub DB PVC for v1.
- [x] Defer Litestream replication of the Hub SQLite DB to object storage.
- [x] Deploy monitoring through ArgoCD using `kube-prometheus-stack`.
- [x] Use dashboards only for monitoring v1; no external Alertmanager receiver yet.
- [x] Defer durable metrics/object-store metrics retention to a follow-up.
- [x] Use a temporary in-cluster registry cache for this hub until the Jetstream2 container image registry is ready to consume.
- [x] Treat the Jetstream2 container image registry as the future integration target, not as part of this tranche.
- [x] Ban Docker Hub image sources, unqualified image names, and `:latest` tags in new registry-cache manifests.
- [x] Used direct Helm for early `hub-test` rollout until the JupyterHub path was stable enough for GitOps.
- [x] Add a GitOps-managed `community-jhub-test` app after ACCESS, static homes, and image-building paths are accepted.
- [x] Use Dummy auth for the first `hub-test` smoke.
- [x] Use a static Cinder-backed PV for the first `hub-test` Hub DB PVC.

## Worktree Setup
- [x] Confirm primary `config` checkout is clean on `main`.
- [x] Confirm primary `gitops` checkout is clean on `main`.
- [x] Create `config` worktree at `worktrees/config-community-jhub-plan`.
- [x] Create `config` branch `feat/community-jupyterhub-plan`.
- [x] Create implementation `config` worktree at `worktrees/config-community-jhub`.
- [x] Create implementation `gitops` worktree for the registry-cache app.
- [x] Create matching implementation branches from current `main`.
- [x] Confirm no unrelated dirty state exists before editing implementation files.

## Research And Inputs
- [x] Review GitLab work item #272.
- [x] Review related GitLab work item #100.
- [x] Research relevant ChatGPT conversations in the `TRE & Secure Enclaves` project.
- [x] Research relevant ChatGPT conversations in the `JS2 Infra` project.
- [x] Capture DNS targets for `hub-test.jetstream-cloud.org` and `hub.jetstream-cloud.org`.
- [x] Verify live Magnum template list from OpenStack.
- [x] Inspect `kubernetes-1-33-jammy-fixed-labels` template labels.
- [x] Verify latest stable JupyterHub Helm chart candidate.
- [x] Verify latest `kube-prometheus-stack` chart candidate.
- [ ] Capture all final external service details in repo docs before deploy: DNS, OAuth callbacks, object-store bucket/container, and static PV identity.

## OpenTofu Magnum Cluster
- [x] Add new OpenTofu Magnum module for the community hub cluster.
- [x] Model the module after existing `infrastructure/opentofu/magnum/*` stacks.
- [x] Set `cluster_template_id = "ce4a54dd-7d3d-486c-ab61-71d7a02b3076"`.
- [x] Set cluster name for the community JupyterHub cluster.
- [x] Set keypair name to the selected Ancillary OpenStack project keypair.
- [x] Set master and worker flavors.
- [x] Add default/user CPU nodegroup.
- [x] Defer GPU nodegroup until project quota and community launch scope require it.
- [x] Set autoscaling labels and nodegroup bounds.
- [x] Set `kube_dashboard_enabled = "false"`.
- [x] Set `monitoring_enabled = "false"`.
- [x] Run `terraform init` or `tofu init`.
- [x] Run `terraform validate` or `tofu validate`.
- [x] Run `terraform plan` or `tofu plan`.
- [x] Apply with `terraform apply -parallelism=1` or `tofu apply -parallelism=1`.
- [x] Export kubeconfig from Magnum.
- [x] Verify at least one control-plane node and one worker node are `Ready`.
- [x] If CNI stalls, inspect Calico and apply the documented recovery path.
- [ ] If pod DNS fails, verify Calico routing and use the documented VXLAN recovery path if needed.

## JupyterHub Configuration
- [x] Add community hub values under a new project directory.
- [x] Configure ACCESS/CILogon OIDC with `CILogonOAuthenticator`.
- [x] Restrict/preselect ACCESS IdP `https://access-ci.org/idp`.
- [x] Upgrade live `hub-test` from Dummy auth to ACCESS/CILogon with the approved test client.
- [x] Request direct CILogon clients for `Jetstream2 DataHub & Workbench Test` and `Jetstream2 DataHub & Workbench`.
- [x] Confirm direct CILogon clients are approved.
- [ ] Operator sends ACCESS Registry OIDC client-management request in parallel; current logged-in account lacks the `OIDC Clients` menu.
- [x] Replace malformed stored test OAuth client ID and client secret in `projects/community/secrets/test-access.sops.yaml` with approved values.
- [x] Replace malformed stored prod OAuth client ID and client secret in `projects/community/secrets/prod-access.sops.yaml` with approved values.
- [x] Store `hub-test` smoke `hub.cookieSecret` in SOPS.
- [x] Store `hub-test` smoke `proxy.secretToken` in SOPS.
- [x] Store ACCESS-backed `hub.cookieSecret` in `projects/community/secrets/test-access.sops.yaml` and `projects/community/secrets/prod-access.sops.yaml`.
- [x] Store ACCESS-backed `proxy.secretToken` in `projects/community/secrets/test-access.sops.yaml` and `projects/community/secrets/prod-access.sops.yaml`.
- [x] Configure manual allowed users for v1 test rollout.
- [x] Configure admin users for v1 test rollout.
- [x] Store test ACCESS allow/admin users in unencrypted `projects/community/values/test-access.yaml`.
- [x] Configure Dummy auth admin and allowed user for Helm-only `hub-test` smoke.
- [x] Set `singleuser.storage.type: none` for the first Helm-only smoke.
- [x] Add static shared-home overlay with `singleuser.storage.type: static`.
- [x] Configure static shared-home overlay to use PVC `community-jhub-user-homes`.
- [x] Configure static shared-home overlay to mount only `{safe_username}`.
- [x] Add user-facing storage README that explains persistent CephFS/Manila home storage and object scratch/export.
- [x] Add test-only `OpenCode Environment` profile for `hub-test`.
- [x] Set idle culling to one hour unless a different production policy is approved.
- [x] Pin the JupyterHub chart version before first deploy.

## Shared POSIX Homes And Object Scratch
- [x] Select CephFS/Manila-backed POSIX storage as authoritative user home storage.
- [x] Keep object storage scoped to scratch/export, VM interchange, and later backups.
- [x] Discover live Manila share type `cephfsnativetype`.
- [x] Discover live Manila quota and existing share state.
- [x] Discover live cluster CSI state.
- [x] Add CephFS CSI Helm values with no StorageClass creation.
- [x] Add static home overlay for `hub-test`.
- [x] Define user home subPath format: `{safe_username}`.
- [x] Define scratch export prefix format: `scratch/users/{safe_username}/`.
- [x] Define shared scratch prefix format: `scratch/shared/`.
- [x] Create Manila share `community-jhub-user-homes`.
- [x] Create CephX access for the Manila share.
- [x] Populate real Ceph monitor config.
- [x] Populate encrypted CephX Secret.
- [x] Populate real static CephFS PV.
- [x] Install CephFS CSI driver.
- [x] Apply static home PVC in namespace `jhub-test`.
- [x] Upgrade `hub-test` with static homes overlay.
- [x] Verify notebooks and files persist after server stop/start.
- [x] Verify user A cannot list user B's home.
- [x] Verify user A cannot read user B's home.
- [x] Verify user A cannot write or delete user B's home.
- [ ] Add helper commands or docs for explicit import/export between home storage and object scratch/export.

## Container Image Registry And Cache
- [x] Record future target: Jetstream2 container image registry.
- [x] Link source tracking: ADR https://gitlab.com/jetstream-cloud/jetstream2/project-management/-/wikis/ADRs/js2-container-registry.
- [x] Link source tracking: work item https://gitlab.com/jetstream-cloud/jetstream2/project-management/-/work_items/273.
- [x] Defer direct integration with the Jetstream2 container image registry until its endpoint and consumption contract are provided.
- [x] Add temporary in-cluster pull-through registry-cache chart under `projects/community/charts/registry-cache`.
- [x] Configure temporary cache for `quay.io` and `ghcr.io`.
- [x] Use JS2 S3-compatible object storage for cache backing instead of PVCs.
- [x] Use `ghcr.io/distribution/distribution:3.0.0` as the temporary cache implementation image.
- [x] Add image-source validation for Docker Hub, unqualified image names, and `:latest` tags.
- [x] Keep the temporary cache debug port disabled by default.
- [ ] Create SOPS secret for registry-cache S3 credentials.
- [ ] Create SOPS secret for registry-cache HTTP secret.
- [ ] Sync registry-cache app through ArgoCD after cluster bootstrap, bucket creation, and required Secrets.
- [ ] Verify registry-cache services expose `/v2/`.
- [ ] Fetch a Quay manifest through the temporary cache.
- [ ] Fetch a GHCR manifest through the temporary cache.
- [ ] Verify cache writes objects to the configured S3 bucket.
- [ ] Add node-reachable TLS endpoint if the cache will be used as a node runtime mirror.
- [ ] Run one canary node-level pull through the cache before any image rewrite or runtime mirror adoption.

## Static Hub DB PVC
- [x] Create a small static PV for the Hub SQLite database.
- [x] Create a matching PVC in the hub namespace.
- [x] Set PVC `storageClassName: ""` so Kubernetes does not dynamically provision it.
- [x] Configure `hub.db.type: sqlite-pvc`.
- [x] Configure `hub.db.pvc.storageClassName: ""`.
- [x] Verify rendered `hub-test` Hub DB PVC is `hub-db-dir` with `storageClassName: ""`.
- [x] Create Cinder volume `community-hub-test-hub-db` after kube API reachability is restored.
- [x] Bind the Hub DB PVC to the static PV.
- [x] Verify only the Hub DB PVC exists after hub deployment.
- [ ] Add a deferred follow-up item for Litestream replication to object storage.

## GitOps Wiring
- [x] Add cluster-scoped ArgoCD root app for the new community hub cluster.
- [x] Add ArgoCD project for the community hub.
- [x] Add temporary registry-cache application.
- [x] Keep automated sync disabled for registry-cache until object-store prerequisites exist.
- [ ] Add test hub application.
- [ ] Add prod hub application.
- [ ] Ensure test tracks an active development branch or `main` as approved.
- [ ] Ensure prod tracks an immutable tag after test acceptance.
- [ ] Confirm recursive aggregate app behavior is safe before adding new apps.
- [ ] Validate app rendering before sync.
- [ ] Sync test app.
- [ ] Verify ArgoCD reports test app `Synced` and `Healthy`.
- [ ] Promote to prod only after test acceptance.

## Monitoring
- [x] Add `monitoring` namespace through GitOps.
- [x] Add ArgoCD app for `prometheus-community/kube-prometheus-stack`.
- [x] Pin `kube-prometheus-stack` chart version `84.3.0` unless superseded by an explicit update.
- [x] Enable Prometheus.
- [x] Enable Grafana.
- [x] Enable node exporter.
- [x] Enable kube-state-metrics.
- [x] Enable default dashboards.
- [x] Keep Prometheus storage ephemeral for v1.
- [x] Keep Grafana storage ephemeral for v1.
- [x] Disable external Alertmanager routing for v1.
- [x] Verify monitoring creates no PVCs.
- [ ] Verify cluster, node, pod, and JupyterHub metrics are visible.
- [ ] Add follow-up for durable metrics through object storage, Thanos, or remote-write.

## DNS, TLS, And OAuth
- [x] Request or confirm `hub-test.jetstream-cloud.org` DNS.
- [ ] Request or confirm `hub.jetstream-cloud.org` DNS.
- [x] Point `hub-test.jetstream-cloud.org` at the test ingress/load-balancer target.
- [ ] Point `hub.jetstream-cloud.org` at the prod ingress/load-balancer target.
- [x] Request direct CILogon confidential clients for test and prod in one pass.
- [ ] Operator sends ACCESS COmanage OIDC client-management permission request in parallel.
- [x] Register ACCESS/CILogon OIDC callback for test: `https://hub-test.jetstream-cloud.org/hub/oauth_callback`.
- [x] Register ACCESS/CILogon OIDC callback for prod: `https://hub.jetstream-cloud.org/hub/oauth_callback`.
- [x] Repair stored OAuth credentials before live ACCESS rollout.
- [x] Verify `hub-test` external HTTP/HTTPS path after ACCESS rollout.
- [x] Verify TLS certificate issuance for test during Dummy-auth smoke.
- [x] Re-verify public HTTPS after ACCESS rollout.
- [ ] Verify TLS certificate issuance for prod.

## Validation
- [x] Run SOPS decrypt validation for all new encrypted files.
- [x] Run approved OAuth credential sanity validation after replacing malformed values.
- [x] Run Helm template validation for JupyterHub values.
- [x] Run Helm template validation for temporary registry-cache values.
- [x] Run image-source validation for temporary registry-cache manifests.
- [x] Run Helm template validation for monitoring values.
- [x] Verify no dynamic user PVCs are created.
- [x] Verify no monitoring PVCs are created.
- [x] Verify the only allowed JupyterHub PVC in the first smoke is the static Hub DB PVC.
- [x] Verify the only allowed JupyterHub PVCs after static-home adoption are the static Hub DB PVC and static shared-home PVC.
- [x] Render `hub-test` Helm smoke values and verify no dynamic user PVCs.
- [x] Render `hub-test` Helm smoke values and verify the only PVC is `hub-db-dir`.
- [x] Verify login with an allowlisted ACCESS/CILogon user.
- [x] Verify CPU profile spawn with an allowlisted ACCESS/CILogon user.
- [x] Verify ACCESS OAuth redirect to CILogon.
- [x] Verify login with Dummy auth during direct Helm `hub-test` smoke.
- [ ] Verify non-allowlisted user is denied.
- [x] Verify CPU profile spawn.
- [x] Verify OpenCode profile spawn.
- [ ] Verify GPU profile spawn if GPU profile is in launch scope.
- [x] Verify notebook save, rename, delete, checkpoint, and reopen.
- [x] Verify notebook persistence after user server restart.
- [x] Verify local scratch loss is documented and expected.
- [ ] Verify rclone prefix isolation from inside a notebook.
- [x] Verify Prometheus targets are healthy.
- [ ] Verify Grafana dashboards load.
- [x] Verify public HTTPS reaches JupyterHub.

## Deferred Follow-Ups
- [ ] Add Litestream replication for Hub SQLite DB to object storage.
- [ ] Add durable metrics storage through object storage, Thanos, or remote-write.
- [ ] Replace manual allowlist with Keystone allocation or group lookup if approved.
- [ ] Add self-service access request flow backed by Git review if approved.
- [ ] Add per-user object-store credentials if the rclone proxy model is not sufficient long term.
- [ ] Add richer shared dataset mounts using static S3 CSI volumes if needed.
- [ ] Replace temporary in-cluster registry-cache with the Jetstream2 container image registry once the endpoint and consumption contract are ready.

## Update Log
- [x] 2026-04-29: Added temporary registry-cache chart and image-source validation; Jetstream2 container image registry integration remains deferred.
- [x] 2026-04-29: Gated registry-cache sync until object-store prerequisites exist and disabled debug exposure by default.
- [x] 2026-04-29: Added renderable community JupyterHub values skeleton under `projects/community/`.
- [x] 2026-04-29: Added CPU-only Community Hub OpenTofu scaffold in `infrastructure/opentofu/magnum/community/`.
- [x] 2026-05-05: Renamed config-side community hub paths from `ancillary` to `community` and set target Magnum cluster name to `community-hub`.
- [x] 2026-05-05: Added config-side monitoring values and encrypted Grafana admin values for `kube-prometheus-stack` `84.3.0`.
- [x] 2026-05-06: Provisioned live `community-hub` Magnum cluster with `3` Ready control-plane nodes, `1` Ready default worker, and `1` Ready `user-cpu` worker.
- [x] 2026-05-06: Bootstrapped Argo CD; first `community-monitoring` sync found CMP CRD rendering and AppProject destination fixes.
- [x] 2026-05-06: Added direct Helm `hub-test` smoke overlay with Dummy auth and encrypted smoke secrets; live Helm deploy waits on kube API reachability and static Cinder PV creation.
- [x] 2026-05-06: Restored Community Hub API FIP association, deployed `community-jhub-test` with Helm, bound static Hub DB PV, and verified public Dummy-auth login plus CPU profile spawn.
- [x] 2026-05-06: Added `hub-test` DNS/TLS smoke overlay and documented CNAME target `hub-test.ancillary.projects.jetstream-cloud.org` plus desired A target `149.165.172.255`.
- [x] 2026-05-06: Updated `hub-test.ancillary.projects.jetstream-cloud.org` Designate A record to the live LoadBalancer IP `149.165.172.255`.
- [x] 2026-05-06: Enabled Helm autohttps for `hub-test` and verified public HTTPS plus Dummy-auth login at https://hub-test.jetstream-cloud.org/user/admin/lab.
- [x] 2026-05-06: Added community ACCESS/CILogon implementation plan using `projects/community` paths and separate ACCESS overlays from the Dummy smoke secret.
- [x] 2026-05-06: Confirmed ACCESS Registry login; CILogon client registration is blocked because the current account lacks the `OIDC Clients` menu and needs documented client-management access.
- [x] 2026-05-06: Switched user-facing name to `Jetstream2 DataHub & Workbench`, changed auth target to `CILogonOAuthenticator`, and moved CILogon plan to hybrid direct-client plus ACCESS COmanage request path.
- [x] 2026-05-06: Submitted direct CILogon test/prod client requests, encrypted returned credentials in ACCESS SOPS overlays, and saved ACCESS COmanage request draft with `jsadmin@iu.edu` as owner of record.
- [x] 2026-05-06: Confirmed direct CILogon clients are approved and added `9` JS admin ACCESS ePPNs to `test-access.sops.yaml`; live ACCESS rollout waits on repaired OAuth credential values and external LoadBalancer reachability.
- [x] 2026-05-06: Confirmed test client secret was missing, operator emailed CILogon, and `hub-test` remained on Dummy auth.
- [x] 2026-05-12: Upgraded live `community-jhub-test` to ACCESS/CILogon revision `15` and verified `/hub/oauth_login` redirects to CILogon; operator login and CPU profile spawn remain open.
- [x] 2026-05-12: Corrected the test ACCESS allow/admin lists by replacing invalid `jupist@access-ci.org` with `julianp@access-ci.org`; live `community-jhub-test` revision `17` has the corrected list.
- [x] 2026-05-13: Moved test ACCESS allow/admin users out of SOPS into `values/test-access.yaml`, deployed live `community-jhub-test` revision `18`, and verified ACCESS login plus CPU user pod `jupyter-julianp-access-ci-org---ffd6060c`.
- [x] 2026-05-13: Added `13` normal ACCESS users to `values/test-access.yaml`; live `community-jhub-test` revision `19` has `22` allowed users and `9` admin users.
- [x] 2026-05-12: Encrypted approved test/prod OAuth values into ACCESS SOPS overlays; secret-safe checks confirmed decrypted values match local approved input, and test/prod ACCESS Helm renders plus image-source validation passed.
- [x] 2026-05-06: Added Helm-only static shared-home overlay, CephFS CSI values, and CephFS/Manila storage templates; initial live discovery confirmed the Manila share type and missing CephFS CSI driver before creation.
- [x] 2026-05-06: Created Manila share `community-jhub-user-homes`, installed CephFS CSI, bound static PVC `jhub-test/community-jhub-user-homes`, upgraded `hub-test` to Helm revision `5`, and verified two-user persistence/isolation smoke.
- [x] 2026-05-06: Confirmed live `monitoring` namespace has no PVCs; second `community-monitoring` sync is blocked on Prometheus CRD server-side apply and Grafana sidecar TLS/health-port fixes.
- [x] 2026-05-06: Added test-only `OpenCode Environment` profile, upgraded `hub-test` to Helm revision `6`, and verified `/proxy/7681/` loads `ttyd - Terminal` from the digest-pinned OpenCode image.
- [x] 2026-05-07: Verified `community-monitoring` is `Synced` and `Healthy`, Prometheus is ready with `44` targets and no unhealthy `up` targets, Grafana health is `ok`, and the `monitoring` namespace has no PVCs.
- [x] 2026-05-07: Merged GitOps durability fix MR https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/gitops/-/merge_requests/23 to add `DisableClientSideApplyMigration=true` and update CUE validation for future Prometheus Operator CRD syncs.
- [x] 2026-05-07: Merged config live-evidence MR https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/62.
- [x] 2026-05-07: Salvaged the unique manual CRD-bootstrap and Prometheus Operator restart evidence from superseded config MR https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/63.
- [x] 2026-05-07: Opened replacement config MR https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/64 and closed superseded config MR https://gitlab.com/jetstream-cloud/jetstream2/eot/hubs/config/-/merge_requests/63.
- [x] 2026-04-29: Created tracking checklist and recorded current decisions.
