# Community Hub CephFS Home Storage

This directory tracks the static CephFS/Manila home-storage path for
`hub-test`. It uses a single Manila CephFS share and a static Kubernetes
PV/PVC. It does not create dynamic per-user PVCs.

## Current Live State

- OpenStack project: `ancillary`
- Manila share type: `cephfsnativetype`
- Manila quota: `1000` GiB total, `50` shares
- Manila share: `community-jhub-user-homes`
- Manila share UUID: `ce32b9ba-1925-47ea-b51a-64f119d49f2c`
- Manila share size: `400Gi`
- CephX access rule: `e0d44777-cf3b-44cc-b4dd-12483949325b`
- Live cluster CSI state: `cephfs.csi.ceph.com` installed by Helm release
  `community-ceph-csi-cephfs`
- JupyterHub namespace for smoke: `jhub-test`
- Shared-home PVC name expected by Helm values: `community-jhub-user-homes`

The app credential cannot list Manila services (`HTTP 403`), but it can list
share types, quotas, shares, and export locations.

## Storage Contract

- Persistent home path inside user pods: `/home/jovyan`
- Kubernetes PVC: `jhub-test/community-jhub-user-homes`
- Kubernetes PV: `community-jhub-user-homes-test`
- JupyterHub static subPath template: `{safe_username}`
- Object scratch/export prefixes:
  - `scratch/users/{safe_username}/`
  - `scratch/shared/`

User isolation depends on mounting only the user's subPath into the notebook
pod. Do not mount the shared filesystem root into notebook containers.

## Live Build Or Recovery Steps

Run from the config repo root. Do not print decrypted cloud configs or CephX
keys.

```bash
tmpdir="$(mktemp -d)"
trap 'rm -rf "$tmpdir"' EXIT
sops -d secrets/openstack/ancillary-community-hub-clouds.yaml > "$tmpdir/clouds.yaml"
export OS_CLIENT_CONFIG_FILE="$tmpdir/clouds.yaml"
export OS_CLOUD=openstack

openstack share show community-jhub-user-homes
openstack share export location list community-jhub-user-homes
openstack share access list community-jhub-user-homes
```

If recreating the share, populate the tracked templates with the real values:

- `ceph-config.yaml.template`: Ceph monitor list from the export location.
- `ceph-home-rw-pv.yaml.template`: Ceph `rootPath` from the export location.
- `ceph-home-rw-secret.yaml.template`: CephX `userID` and `userKey`; encrypt
  the real file with SOPS before commit.

Install or upgrade the CSI driver before applying the static PV/PVC. The live
monitor list is tracked in `projects/community/values/ceph-csi-cephfs.yaml`, so
do not apply `ceph-config.yaml` separately during the normal Helm path.

```bash
helm upgrade --install community-ceph-csi-cephfs ceph-csi/ceph-csi-cephfs \
  --version 3.16.2 \
  --namespace ceph-csi-cephfs \
  --create-namespace \
  --values projects/community/values/ceph-csi-cephfs.yaml \
  --wait \
  --timeout 10m
```

Apply the populated storage manifests:

```bash
sops -d projects/community/storage/ceph/ceph-home-rw-secret.yaml | kubectl apply -f -
kubectl apply -f projects/community/storage/ceph/ceph-home-rw-pv.yaml
kubectl apply -f projects/community/storage/ceph/ceph-home-rw-pvc.yaml
kubectl -n jhub-test get pvc community-jhub-user-homes
```

Then upgrade the Helm-only smoke release with
`projects/community/values/test-static-homes.yaml`.

Current live evidence:

- `community-ceph-csi-cephfs` Helm revision `1` is `deployed`.
- `cephfs.csi.ceph.com` exists.
- `jhub-test/community-jhub-user-homes` is `Bound`.
- `community-jhub-test` Helm revision `5` is `deployed`.
- `https://hub-test.jetstream-cloud.org/hub/login` returns `200`.
- `alice` and `bob` mounted subPaths `alice` and `bob`.
- `alice` persistence after pod restart returned `persistence_ok`.

## Validation

Required checks:

- `kubectl get csidriver cephfs.csi.ceph.com`
- `kubectl -n ceph-csi-cephfs get pods`
- `kubectl get pv community-jhub-user-homes-test`
- `kubectl -n jhub-test get pvc community-jhub-user-homes`
- rendered JupyterHub manifests contain no dynamic per-user PVC template
- user pod volume mount uses `subPath: {safe_username}`
- user A cannot see user B's home
- notebooks save, rename, delete, checkpoint, and reopen
- files persist after stopping and restarting the user server
