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
