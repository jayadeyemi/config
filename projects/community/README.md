# Community Hub Values

This directory contains the initial JupyterHub values scaffold for the
Jetstream2 community hub.

The ACCESS-backed scaffold is renderable for review, but it is not deployable
until the missing external inputs below are supplied through encrypted overlays
and cluster resources. Use the Helm-only `hub-test` smoke overlay first while
the JupyterHub path stabilizes.

## Helm Chart

- chart: `jupyterhub/jupyterhub`
- version: `4.3.4`
- app version: `5.4.5`

## Values Files

- `values/base.yaml`: shared CPU-only hub baseline
- `values/test.yaml`: `hub-test.jetstream-cloud.org`
- `values/test-helm-smoke.yaml`: temporary Dummy-auth HTTP smoke overlay
- `values/test-helm-tls-smoke.yaml`: Helm-only DNS/TLS smoke overlay for `hub-test`
- `values/prod.yaml`: `hub.jetstream-cloud.org`
- `values/registry-cache.yaml`: temporary in-cluster registry-cache values
- `values/monitoring.yaml`: `kube-prometheus-stack` values for cluster monitoring
- `storage/hub-test-hub-db-pv.yaml`: static Cinder PV for `hub-test` Hub DB

Render examples:

```bash
tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT
sops -d projects/community/secrets/test.sops.yaml > "$tmpdir/test-secret.yaml"
helm template community-jhub-test jupyterhub/jupyterhub \
  --version 4.3.4 \
  --namespace jhub-test \
  --values projects/community/values/base.yaml \
  --values projects/community/values/test.yaml \
  --values projects/community/values/test-helm-smoke.yaml \
  --values "$tmpdir/test-secret.yaml"

kubectl apply -f projects/community/storage/hub-test-hub-db-pv.yaml

helm upgrade --install community-jhub-test jupyterhub/jupyterhub \
  --version 4.3.4 \
  --namespace jhub-test \
  --create-namespace \
  --values projects/community/values/base.yaml \
  --values projects/community/values/test.yaml \
  --values projects/community/values/test-helm-smoke.yaml \
  --values "$tmpdir/test-secret.yaml" \
  --wait \
  --timeout 10m

helm upgrade community-jhub-test jupyterhub/jupyterhub \
  --version 4.3.4 \
  --namespace jhub-test \
  --values projects/community/values/base.yaml \
  --values projects/community/values/test.yaml \
  --values projects/community/values/test-helm-smoke.yaml \
  --values projects/community/values/test-helm-tls-smoke.yaml \
  --values "$tmpdir/test-secret.yaml" \
  --wait \
  --timeout 10m

helm template community-jhub-prod jupyterhub/jupyterhub \
  --version 4.3.4 \
  --namespace jhub-prod \
  --values projects/community/values/base.yaml \
  --values projects/community/values/prod.yaml

helm template community-registry-cache \
  projects/community/charts/registry-cache \
  --namespace registry-cache \
  --values projects/community/values/registry-cache.yaml

sops -d projects/community/secrets/monitoring.sops.yaml > /tmp/community-monitoring-secret.yaml
helm template community-monitoring prometheus-community/kube-prometheus-stack \
  --version 84.3.0 \
  --namespace monitoring \
  --values projects/community/values/monitoring.yaml \
  --values /tmp/community-monitoring-secret.yaml
```

## Temporary Helm Smoke

Deploy `hub-test` with direct Helm until the JupyterHub path is stable enough
for GitOps. The smoke overlay uses:

- Dummy auth with one admin and allowed test user.
- `proxy.https.enabled=false` for LoadBalancer-IP HTTP smoke.
- `singleuser.storage.type: none`, so user pods do not create PVCs.
- `hub.db.type: sqlite-pvc` with `storageClassName: ""`, so the Hub DB PVC
  must bind to a static PV.
- encrypted smoke secrets in `projects/community/secrets/test.sops.yaml`.
- smoke-only anonymous XSRF source-IP CIDR handling, because Octavia and
  kube-proxy can present different private source IPs between anonymous
  `GET /hub/login` and `POST /hub/login`.

Do not run or repeat the live Helm install until these checks pass:

- the refreshed Magnum kubeconfig can reach `/readyz`;
- Cinder volume `community-hub-test-hub-db` exists;
- a static PV with the real Cinder volume UUID is applied;
- rendered manifests pass `scripts/validate_image_sources.py`;
- rendered manifests contain only the Hub DB PVC.

Current live smoke evidence:

- Helm release `community-jhub-test` is deployed in namespace `jhub-test`.
- Service `proxy-public` has LoadBalancer IP `149.165.172.255`.
- PVC `jhub-test/hub-db-dir` is Bound to PV `community-hub-test-hub-db`.
- The Cinder volume UUID is `0745700d-0f04-4d08-9a44-e27705f6d816`.
- Dummy-auth login as `admin` works through the public LoadBalancer.
- The CPU profile spawned pod `jupyter-admin` on node group `user-cpu`.
- `hub-test.jetstream-cloud.org` resolves to `149.165.172.255`.
- HTTPS login works through https://hub-test.jetstream-cloud.org/user/admin/lab.

## DNS And TLS Smoke

Use `values/test-helm-tls-smoke.yaml` only after the HTTP LoadBalancer smoke
is healthy. Apply it after `values/test-helm-smoke.yaml` so the final overlay
re-enables JupyterHub chart autohttps.

Current DNS targets:

- user-facing host: `hub-test.jetstream-cloud.org`
- CNAME target: `hub-test.ancillary.projects.jetstream-cloud.org`
- desired A record target: `149.165.172.255`
- Designate zone: `ancillary.projects.jetstream-cloud.org.`
- Designate recordset: `hub-test.ancillary.projects.jetstream-cloud.org.`

Current live TLS evidence:

- Helm release `community-jhub-test` is deployed at revision `3`.
- `autohttps` is Running in namespace `jhub-test`.
- `proxy-public` exposes `443` and `80` on LoadBalancer IP `149.165.172.255`.
- Public HTTPS works without `curl -k`.
- Dummy-auth login as `admin` reaches `/user/admin/lab` through HTTPS.

Validation:

- `dig +short hub-test.jetstream-cloud.org CNAME` returns the CNAME target.
- `dig +short hub-test.jetstream-cloud.org A` returns `149.165.172.255`.
- `curl -I https://hub-test.jetstream-cloud.org/hub/login` succeeds without
  `-k`.

## Required Before Deployment

- ACCESS/CILogon OAuth client ID and client secret in a SOPS-encrypted values
  file before ACCESS-backed test or prod deploy.
- ACCESS-backed `hub.cookieSecret` and `proxy.secretToken` in a SOPS-encrypted
  values file before ACCESS-backed test or prod deploy.
- Manual allowlist and admin user list before ACCESS-backed v1 access control.
- Static PersistentVolume for the Hub SQLite database, matching the Hub DB PVC.
- Object-storage container/bucket names for test and prod.
- Rclone sidecar and secret design that prevents notebook containers from
  receiving upstream object-store credentials.
- JS2 S3-compatible object-storage credentials for the temporary registry-cache
  Secret `community-jhub-registry-cache-s3`.
- Random HTTP secret for the temporary registry-cache Secret
  `community-jhub-registry-cache-http`.
- Grafana admin credentials in SOPS-encrypted values file
  `projects/community/secrets/monitoring.sops.yaml`.

The ArgoCD Application for the registry cache may be created before these
Secrets exist, but keep it manually gated and do not sync it until the backing
bucket and required Secrets are present.

## Storage Model

User pods do not use dynamic PVC-backed home directories:

```yaml
singleuser:
  storage:
    type: none
```

The Hub control-plane database remains SQLite-on-PVC for v1, but the PVC is
configured with `storageClassName: ""` so it must bind to a pre-created static
PV rather than dynamically provisioning storage.

Object storage is the planned authoritative store for notebook and file-browser
content. That integration is intentionally left to the next MR because per-user
prefix isolation needs separate review.

## Temporary Registry Cache

The project includes a temporary in-cluster pull-through cache chart at
`charts/registry-cache`. This is only a bridge until the Jetstream2 container
image registry is ready for this hub to consume.

Current cache scope:

- `quay.io` through service `community-registry-cache-quay`
- `ghcr.io` through service `community-registry-cache-ghcr`
- backing storage through the JS2 S3-compatible object-store endpoint
  https://js2.jetstream-cloud.org:8001
- no PVCs and no Docker Hub image sources
- no debug service port unless `debug.enabled` is explicitly set to `true`

Do not rewrite hub image references to the cache until the cache has a
node-reachable TLS endpoint and a canary node-level pull has passed. Keep this
as a runtime/cache concern, not a hub image naming concern, unless the
Jetstream2 container image registry contract requires a different path.

## Monitoring

Monitoring uses `prometheus-community/kube-prometheus-stack` chart `84.3.0`.
The first deployment is dashboard-only and cluster-local:

- Prometheus, Grafana, node exporter, and kube-state-metrics are enabled.
- Alertmanager is disabled.
- Prometheus and Grafana use ephemeral storage for v1.
- Grafana ingress is disabled.
- Grafana admin credentials come from
  `projects/community/secrets/monitoring.sops.yaml`.
- Rendered manifests must pass image-source validation and create no PVCs.
