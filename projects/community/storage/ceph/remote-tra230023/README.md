# TRA230023 Remote Home Storage

This directory tracks the static CephFS/Manila home-storage path for the
`TRA230023` remote JupyterHub backend. It uses one Manila CephFS share and a
static Kubernetes PV/PVC. It does not create dynamic per-user PVCs.

## Live State

- OpenStack project: `TRA230023`
- Manila share type: `cephfsnativetype`
- Manila share: `tra230023-jhub-user-homes`
- Manila share UUID: `42b8c1e9-2da1-48d0-b036-72c191ecea33`
- Manila share size: `1000Gi`
- CephX access rule: `c14a1fbf-9b81-49bc-a2fd-a743cb90a6d9`
- Kubernetes namespace: `outpost`
- Shared-home PVC: `tra230023-jhub-user-homes`
- Persistent home path inside user pods: `/home/jovyan`
- JupyterHub static subPath template: `{safe_username}`

Do not mount the shared filesystem root into notebook containers. User isolation
depends on mounting only the user subPath into `/home/jovyan`.

## Apply

Install or upgrade CephFS CSI on the remote K3s backend:

```bash
helm upgrade --install tra230023-ceph-csi-cephfs ceph-csi/ceph-csi-cephfs \
  --version 3.16.2 \
  --namespace ceph-csi-cephfs \
  --create-namespace \
  --values projects/community/storage/ceph/remote-tra230023/ceph-csi-cephfs.yaml \
  --wait \
  --timeout 10m
```

Apply the static home storage manifests. Do not print decrypted Secret values.

```bash
sops -d projects/community/storage/ceph/remote-tra230023/ceph-home-rw-secret.yaml | kubectl apply -f -
kubectl apply -f projects/community/storage/ceph/remote-tra230023/ceph-home-rw-pv.yaml
kubectl create namespace outpost --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f projects/community/storage/ceph/remote-tra230023/ceph-home-rw-pvc.yaml
kubectl -n outpost get pvc tra230023-jhub-user-homes
```

## Validation

- `kubectl get csidriver cephfs.csi.ceph.com`
- `kubectl -n ceph-csi-cephfs get pods`
- `kubectl get pv tra230023-jhub-user-homes`
- `kubectl -n outpost get pvc tra230023-jhub-user-homes`
- remote smoke with `REQUIRE_CEPHFS_HOME=1` verifies persistence and two-user isolation.
