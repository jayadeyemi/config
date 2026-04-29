# Ancillary Community JupyterHub Values

This directory contains the initial JupyterHub values scaffold for the
Jetstream2 community hub in the Ancillary project.

The scaffold is renderable for review, but it is not deployable until the
missing external inputs below are supplied through encrypted overlays and
cluster resources.

## Helm Chart

- chart: `jupyterhub/jupyterhub`
- version: `4.3.4`
- app version: `5.4.5`

## Values Files

- `values/base.yaml`: shared CPU-only hub baseline
- `values/test.yaml`: `hub-test.jetstream-cloud.org`
- `values/prod.yaml`: `hub.jetstream-cloud.org`
- `values/registry-cache.yaml`: temporary in-cluster registry-cache values

Render examples:

```bash
helm template community-jhub-test jupyterhub/jupyterhub \
  --version 4.3.4 \
  --namespace jhub-test \
  --values projects/ancillary/values/base.yaml \
  --values projects/ancillary/values/test.yaml

helm template community-jhub-prod jupyterhub/jupyterhub \
  --version 4.3.4 \
  --namespace jhub-prod \
  --values projects/ancillary/values/base.yaml \
  --values projects/ancillary/values/prod.yaml

helm template ancillary-registry-cache \
  projects/ancillary/charts/registry-cache \
  --namespace registry-cache \
  --values projects/ancillary/values/registry-cache.yaml
```

## Required Before Deployment

- ACCESS/CILogon OAuth client ID and client secret in a SOPS-encrypted values
  file.
- Real `hub.cookieSecret` and `proxy.secretToken` in a SOPS-encrypted values
  file.
- Manual allowlist and admin user list for v1 access control.
- Static PersistentVolume for the Hub SQLite database, matching the Hub DB PVC.
- Object-storage container/bucket names for test and prod.
- Rclone sidecar and secret design that prevents notebook containers from
  receiving upstream object-store credentials.
- JS2 S3-compatible object-storage credentials for the temporary registry-cache
  Secret `community-jhub-registry-cache-s3`.
- Random HTTP secret for the temporary registry-cache Secret
  `community-jhub-registry-cache-http`.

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
`charts/registry-cache`. This is only a bridge until Zach Graber's
Jetstream2-wide community registry in the Ancillary OpenStack project is ready
for this hub to consume.

Current cache scope:

- `quay.io` through service `ancillary-registry-cache-quay`
- `ghcr.io` through service `ancillary-registry-cache-ghcr`
- backing storage through the JS2 S3-compatible object-store endpoint
  `https://js2.jetstream-cloud.org:8001`
- no PVCs and no Docker Hub image sources
- no debug service port unless `debug.enabled` is explicitly set to `true`

Do not rewrite hub image references to the cache until the cache has a
node-reachable TLS endpoint and a canary node-level pull has passed. Keep this
as a runtime/cache concern, not a hub image naming concern, unless the
Jetstream2-wide registry contract requires a different path.
