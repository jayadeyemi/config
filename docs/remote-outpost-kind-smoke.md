# Remote Outpost Kind Smoke

## Purpose

Run the smallest useful proof for remote JupyterHub spawning before any live
OpenStack mutation.

This smoke test creates two local Kind clusters:

- `js2-central-hub-kind`: central JupyterHub with `OutpostSpawner`.
- `js2-remote-user-kind`: remote cluster with JupyterHub Outpost and
  `KubeSpawner`.

The test starts one notebook through the central Hub. The single-user Pod must
run only in the remote cluster.

## What This Proves

- The central Hub can call a remote Outpost API.
- The remote Outpost denies unauthenticated spawn requests.
- `OutpostSpawner` can create an SSH tunnel to the remote Outpost.
- The central Hub can spawn one CPU notebook on the remote cluster.
- The Hub smoke uses the Outpost `minimal` flavor.
- The Hub smoke uses a named server so the Outpost API path is non-empty.
- The notebook Pod uses the configured notebook image.
- The notebook Pod does not receive OpenStack, EdgeVPN, kubeconfig, or Outpost
  auth environment variables.
- Stopping the Hub server deletes the remote notebook Pod.

## What This Does Not Prove

- Keystone authorization.
- OpenStack project membership checks.
- OpenStack VM provisioning.
- Kairos installation on Ubuntu Minimal.
- K3s bootstrap on an OpenStack instance.
- EdgeVPN connectivity.
- Quota checks.
- Billable resource cleanup.
- Production authentication.
- Persistent storage.

## Run

```bash
cd /home/exouser/dev/js2/hubs/worktrees/config-central-hub-remote-openstack-plan
RECREATE_CLUSTERS=1 KEEP_CLUSTERS=1 scripts/remote-outpost-kind-smoke.sh
```

The script cleans up clusters by default. Use `KEEP_CLUSTERS=1` when you need
to inspect resources after a failure.

## Cleanup

```bash
kind delete cluster --name js2-central-hub-kind
kind delete cluster --name js2-remote-user-kind
```

## Defaults

| Setting | Default |
|---|---|
| JupyterHub chart | `4.3.5` |
| JupyterHub Outpost chart | `2.1.2` |
| `jupyterhub-outpostspawner` | `2.2.7` |
| `jupyterhub-kubespawner` | `7.0.0` |
| Hub sync Kubernetes Python client | `30.1.0` |
| Hub image | `local/js2-outpost-hub:2.2.7` |
| Kind node image | `mirror.gcr.io/kindest/node:v1.35.0` |
| Outpost image | `mirror.gcr.io/jupyterjsc/jupyterhub-outpost:2.1.1` |
| Notebook image | `quay.io/jupyter/minimal-notebook:python-3.13.12` |

The defaults avoid Docker Hub pulls. Override `KIND_NODE_IMAGE` or
`OUTPOST_IMAGE_REPOSITORY` only when your Docker daemon can authenticate to the
alternate registry.

The Hub image pins `kubernetes==30.1.0` because `kubernetes==36.0.0` produced
empty auth settings in this smoke path and sent in-cluster API calls as
`system:anonymous`.

## Success Criteria

- The Outpost unauthenticated spawn request returns `401` or `403`.
- The Hub API reports the user server as ready.
- The remote cluster contains one Ready single-user Pod during the spawn.
- The Hub cluster contains zero single-user Pods for the smoke user.
- The remote Pod image equals `NOTEBOOK_IMAGE`.
- The remote Pod environment has no `OS_*`, `KUBECONFIG`, `EDGEVPN_*`,
  `AUTH_OUTPOST_REMOTE`, or `OUTPOST_PASSWORD` variables.
- Stop deletes the remote Pod.

## Next Slice

After this smoke passes, replace `js2-remote-user-kind` with one disposable
Ubuntu Minimal OpenStack instance:

1. Install K3s through cloud-init.
2. Install Helm.
3. Install the same JupyterHub Outpost chart and values.
4. Point the local Hub Kind cluster at the instance IP and Outpost NodePorts.
5. Re-run the same spawn, reachability, secret-leak, and stop checks.

Kairos stays optional for this next slice. Use direct K3s first. Add Kairos
only after the Outpost path works.
