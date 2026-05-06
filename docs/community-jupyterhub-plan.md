# Jetstream2 Community JupyterHub Implementation Checklist

Work item: https://gitlab.com/jetstream-cloud/jetstream2/project-management/-/work_items/272

Last updated: 2026-05-06

## Decisions
- [x] Target deployment is a new Community Hub Magnum cluster in the Ancillary OpenStack project.
- [x] Use Git worktrees for implementation instead of editing the primary checkouts directly.
- [x] Use Magnum template `kubernetes-1-33-jammy-fixed-labels`.
- [x] Template UUID is `ce4a54dd-7d3d-486c-ab61-71d7a02b3076`.
- [x] Keep `kube_dashboard_enabled = "false"` explicit in OpenTofu.
- [x] Keep `monitoring_enabled = "false"` explicit in OpenTofu; monitoring is GitOps-managed after bootstrap.
- [x] Start with ACCESS/CILogon OIDC plus a manual allowlist.
- [x] Do not use dynamic per-user PVCs.
- [x] Use object storage for persistent user notebook/file content.
- [x] Require hard per-user object-prefix isolation in v1.
- [x] Use an rclone sidecar or equivalent prefix-enforcing proxy so notebook containers do not receive upstream object-store credentials.
- [x] Use a static Hub DB PVC for v1.
- [x] Defer Litestream replication of the Hub SQLite DB to object storage.
- [x] Deploy monitoring through ArgoCD using `kube-prometheus-stack`.
- [x] Use dashboards only for monitoring v1; no external Alertmanager receiver yet.
- [x] Defer durable metrics/object-store metrics retention to a follow-up.
- [x] Use a temporary in-cluster registry cache for this hub until the Jetstream2 container image registry is ready to consume.
- [x] Treat the Jetstream2 container image registry as the future integration target, not as part of this tranche.
- [x] Ban Docker Hub image sources, unqualified image names, and `:latest` tags in new registry-cache manifests.
- [x] Deploy `hub-test` with direct Helm until the JupyterHub path is stable enough for GitOps.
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
- [x] Configure ACCESS/CILogon OIDC with `GenericOAuthenticator`.
- [ ] Store OAuth client ID and client secret in SOPS.
- [x] Store `hub-test` smoke `hub.cookieSecret` in SOPS.
- [x] Store `hub-test` smoke `proxy.secretToken` in SOPS.
- [ ] Store ACCESS-backed `hub.cookieSecret` in SOPS for test and prod.
- [ ] Store ACCESS-backed `proxy.secretToken` in SOPS for test and prod.
- [ ] Configure manual allowed users for v1.
- [ ] Configure admin users for v1.
- [x] Configure Dummy auth admin and allowed user for Helm-only `hub-test` smoke.
- [x] Set `singleuser.storage.type: none`.
- [ ] Make the user home area clearly object-storage-backed, not PVC-backed.
- [ ] Add user-facing banner or starter notebook that explains persistent object storage versus ephemeral local scratch.
- [x] Set idle culling to one hour unless a different production policy is approved.
- [x] Pin the JupyterHub chart version before first deploy.

## Object Storage User Homes
- [ ] Create or select object-storage container/bucket for test.
- [ ] Create or select object-storage container/bucket for prod.
- [ ] Define user prefix format: `users/<escaped-access-username>/`.
- [ ] Define shared prefix format: `shared/`.
- [ ] Define scratch export prefix format: `scratch-export/<escaped-access-username>/`.
- [ ] Build or select a singleuser image with `s3contents`, `boto3`, `s3fs` or `fsspec`, `openstackclient`, and rclone support.
- [ ] Add rclone sidecar to each singleuser pod.
- [ ] Mount upstream object-store credentials only into the rclone sidecar.
- [ ] Bind rclone only to localhost inside the pod.
- [ ] Configure rclone to serve only the authenticated user's prefix.
- [ ] Configure notebook-side `s3contents` to talk to the local rclone endpoint.
- [ ] Ensure notebook containers do not receive upstream object-store credentials.
- [ ] Add helper commands or docs for explicit import/export between local scratch and object storage.
- [ ] Verify notebooks and files persist after server stop/start.
- [ ] Verify user A cannot list user B's prefix.
- [ ] Verify user A cannot read user B's objects.
- [ ] Verify user A cannot write or delete user B's objects.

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
- [ ] Add `monitoring` namespace through GitOps.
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
- [ ] Register ACCESS/CILogon OIDC callback for test: https://hub-test.jetstream-cloud.org/hub/oauth_callback.
- [ ] Register ACCESS/CILogon OIDC callback for prod: https://hub.jetstream-cloud.org/hub/oauth_callback.
- [x] Verify TLS certificate issuance for test.
- [ ] Verify TLS certificate issuance for prod.

## Validation
- [ ] Run SOPS decrypt validation for all new encrypted files.
- [x] Run Helm template validation for JupyterHub values.
- [x] Run Helm template validation for temporary registry-cache values.
- [x] Run image-source validation for temporary registry-cache manifests.
- [x] Run Helm template validation for monitoring values.
- [x] Verify no dynamic user PVCs are created.
- [ ] Verify no monitoring PVCs are created.
- [x] Verify the only allowed JupyterHub PVC is the static Hub DB PVC.
- [x] Render `hub-test` Helm smoke values and verify no dynamic user PVCs.
- [x] Render `hub-test` Helm smoke values and verify the only PVC is `hub-db-dir`.
- [ ] Verify login with an allowlisted ACCESS/CILogon user.
- [x] Verify login with Dummy auth during direct Helm `hub-test` smoke.
- [ ] Verify non-allowlisted user is denied.
- [x] Verify CPU profile spawn.
- [ ] Verify GPU profile spawn if GPU profile is in launch scope.
- [ ] Verify notebook save, rename, delete, checkpoint, and reopen.
- [ ] Verify notebook persistence after user server restart.
- [ ] Verify local scratch loss is documented and expected.
- [ ] Verify rclone prefix isolation from inside a notebook.
- [ ] Verify Prometheus targets are healthy.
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
- [x] 2026-04-29: Created tracking checklist and recorded current decisions.
