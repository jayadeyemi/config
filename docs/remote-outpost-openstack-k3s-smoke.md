# Remote Outpost OpenStack K3s Smoke

## Purpose

Run the first live remote-spawn slice with either one disposable OpenStack VM in
`TRA230023` or a pre-existing remote K3s backend.

The smoke:

- creates one Ubuntu Minimal VM in a selected OpenStack project, unless
  `USE_EXISTING_REMOTE_K3S=1` is set;
- installs direct K3s through cloud-init for disposable VM mode;
- deploys JupyterHub Outpost into that K3s cluster;
- starts a local central Hub in Kind;
- spawns one named single-user server through Outpost;
- verifies the user Pod runs only in the remote K3s cluster;
- verifies remote K3s image storage is at least `200 GiB`;
- optionally verifies CephFS CSI, a Bound static home PVC, home ownership,
  home persistence, two-user isolation, and no dynamic user PVCs;
- stops the server and removes the user Pod;
- deletes all OpenStack resources it created by default.

This is still a spike. It is not the production broker.

## Safety

In disposable VM mode, the script fails closed unless these inputs are set:

- `OPENSTACK_SMOKE_CONFIRM=live-openstack-k3s`
- `OPENSTACK_IMAGE_ID=<uuid>`
- `OPENSTACK_NETWORK_ID=<uuid>`

The image must be a pinned UUID. Do not pass an image name.

In existing remote K3s mode, set `USE_EXISTING_REMOTE_K3S=1` plus:

- `EXISTING_REMOTE_KUBECONFIG`
- `EXISTING_REMOTE_SSH_HOST`
- `EXISTING_REMOTE_SSH_KEY`
- optional `EXISTING_REMOTE_SSH_USER`

The flavor defaults to `m3.medium`. The smoke rejects any flavor below
`2` vCPU or `8192` MiB RAM. Use `m3.quad` only as the minimum fallback.

The boot disk defaults to a `220 GiB` Cinder volume created from the pinned
Ubuntu Minimal image. The script checks volume-count and volume-gigabyte quota
before live mutation.

The script requires at least `200 GiB` available for K3s image storage on
`/var/lib/rancher/k3s`. This keeps repo2docker-built images from exhausting a
small root disk during the first live pilot.

The security group allows only:

- SSH port `22`;
- Outpost API NodePort `30081`;
- Outpost SSH NodePort `30022`.

The source CIDR defaults to this runner public IP with `/32`.

The script does not open the K3s API to the internet. It uses an SSH local
tunnel for local `kubectl` and `helm`.

The script opens a temporary SSH reverse tunnel from the remote VM back to the
local Kind Hub. This lets the remote Outpost call the Hub API during the smoke.
Production must replace this with the broker or EdgeVPN design.

## Preflight

Load a `TRA230023` OpenRC environment, then run read-only preflight before live
mutation:

```bash
env PREFLIGHT_ONLY=1 \
  OPENSTACK_IMAGE_ID=9fd63017-112e-4b6c-8b9e-238892895199 \
  OPENSTACK_NETWORK_ID=b1bca63f-e34b-47e5-bf96-565515f38326 \
  scripts/remote-outpost-openstack-k3s-smoke.sh
```

Known `TRA230023` inventory from prior read-only OpenStack checks:

| Item | Value |
| --- | --- |
| Ubuntu Minimal image | `9fd63017-112e-4b6c-8b9e-238892895199` |
| Image name | `Featured-Minimal-Ubuntu24` |
| Flavor | `m3.medium` |
| Minimum fallback flavor | `m3.quad` |
| Network | `b1bca63f-e34b-47e5-bf96-565515f38326` |
| Network name | `auto_allocated_network` |
| Public network | `public` |
| K3s version | `v1.34.7+k3s1` |
| Boot volume | `220 GiB` |
| Minimum K3s image storage | `200 GiB` |

The older image `a29b47ac-6a01-4506-8751-367f6360f2f0` is not currently
visible in `TRA230023`. Use the current visible `Featured-Minimal-Ubuntu24`
image UUID above.

Read-only checks on 2026-06-02 showed enough quota for one `m3.medium` VM and
one `220 GiB` boot volume: `1905` of `50000` volume GiB used, `29` of `500`
volumes used, `6` of `1901` cores used, and `21504` of `5855040` MiB RAM used.

## Run

```bash
env OPENSTACK_SMOKE_CONFIRM=live-openstack-k3s \
  OPENSTACK_IMAGE_ID=9fd63017-112e-4b6c-8b9e-238892895199 \
  OPENSTACK_NETWORK_ID=b1bca63f-e34b-47e5-bf96-565515f38326 \
  scripts/remote-outpost-openstack-k3s-smoke.sh
```

Set `KEEP_OPENSTACK_RESOURCES=1` only when you need interactive debugging.
Delete kept resources immediately after inspection.

## Existing Remote K3s Mode

Use this mode after operators create the fixed `TRA230023` backend and apply
the remote CephFS home PVC. It creates no OpenStack resources and deletes no
OpenStack resources.

The script reaches the remote K3s API through an SSH local tunnel to
`EXISTING_REMOTE_SSH_HOST`. `EXISTING_REMOTE_KUBECONFIG` can be the normal K3s
kubeconfig; the script rewrites only its temporary copy to use
`https://127.0.0.1:${KUBE_LOCAL_PORT}`.

```bash
env USE_EXISTING_REMOTE_K3S=1 \
  EXISTING_REMOTE_KUBECONFIG=/path/to/remote-k3s.yaml \
  EXISTING_REMOTE_SSH_HOST=<remote-node-address> \
  EXISTING_REMOTE_SSH_KEY=/path/to/ssh-key \
  REQUIRE_CEPHFS_HOME=1 \
  HOME_PVC_NAMESPACE=outpost \
  HOME_PVC_NAME=tra230023-jhub-user-homes \
  CEPHFS_MONITOR_ENDPOINTS=149.165.158.38:6789,149.165.158.22:6789,149.165.158.54:6789,149.165.158.70:6789,149.165.158.86:6789 \
  scripts/remote-outpost-openstack-k3s-smoke.sh
```

The monitor list comes from the `tra230023-jhub-user-homes` Manila export
location. Do not pass CephX keys or kubeconfig contents on the command line.
Use file paths for kubeconfigs and SSH keys.

## Existing Durable Outpost Mode

Set `USE_EXISTING_OUTPOST=1` after applying the durable `TRA230023` Outpost
release from `projects/community/outpost/remote-tra230023`. In this mode the
smoke skips the temporary Outpost install, reads the durable Outpost Basic Auth
secret from the remote cluster, and uses a decrypted temporary SSH private key
from `projects/community/secrets/tra230023-outpost-ssh.sops.yaml` for the local
Kind Hub.

Use `OUTPOST_RELEASE=tra230023-jupyterhub-outpost` and set
`EXISTING_OUTPOST_SSH_KEY` to the temporary decrypted key file. Remove the key
file after the smoke.

Set `EXPECT_SPAWN_FAILURE=1` with a disallowed `NOTEBOOK_IMAGE` to prove the
durable Outpost `allow_override` policy rejects unapproved image overrides and
creates no remote notebook Pod.

## CephFS Home Gate

Set `REQUIRE_CEPHFS_HOME=1` only after the remote K3s cluster has CephFS CSI
and a static home PVC. Then set `HOME_PVC_NAME` and optionally
`HOME_PVC_NAMESPACE`.

When enabled, the smoke fails unless:

- `cephfs.csi.ceph.com` exists;
- `HOME_PVC_NAMESPACE/HOME_PVC_NAME` is `Bound`;
- no other PVC exists in `HOME_PVC_NAMESPACE`;
- `/home/jovyan` reports ownership `1000:100` and mode `700`;
- `/home/jovyan` content survives a stop and restart;
- a second user cannot read the first user's home marker.

Set `CEPHFS_MONITOR_ENDPOINTS` to make the smoke require at least one listed
Ceph monitor reachable from the remote backend over SSH.

## Success Criteria

- The OpenStack preflight passes quota, image, flavor, network, volume-count,
  and volume-gigabyte checks.
- The selected flavor has at least `2` vCPU and `8192` MiB RAM.
- The boot volume is at least `220 GiB`.
- The VM becomes `ACTIVE`.
- `cloud-init status --wait` passes.
- The remote K3s node becomes `Ready`.
- The remote K3s image storage check reports at least `200 GiB`.
- If `CEPHFS_MONITOR_ENDPOINTS` is set, at least one Ceph monitor is reachable
  from the remote backend.
- The Outpost unauthenticated request returns `401` or `403`.
- The Hub starts one named server through the remote Outpost.
- The remote K3s namespace contains the user Pod.
- The Hub Kind cluster contains zero user Pods.
- The remote user Pod has no `OS_*`, `KUBECONFIG`, `EDGEVPN_*`,
  `AUTH_OUTPOST_REMOTE`, or `OUTPOST_PASSWORD` environment variables.
- Stop deletes the remote user Pod.
- In durable-Outpost denial mode, a disallowed image fails before remote Pod creation.
- When `REQUIRE_CEPHFS_HOME=1`, the smoke verifies CephFS CSI, a Bound static
  home PVC, no dynamic user PVCs, `/home/jovyan` ownership, persistence after
  restart, and two-user isolation.
- Default cleanup removes the VM, floating IP, keypair, security group, and
  local Kind Hub cluster.

## Cleanup

Default cleanup is automatic.

Run these manual cleanup commands if you set `KEEP_OPENSTACK_RESOURCES=1`:

```bash
openstack server delete --wait <server-name>
openstack floating ip delete <floating-ip>
openstack security group delete <security-group-name>
openstack keypair delete <keypair-name>
kind delete cluster --name js2-central-hub-kind
```

## Next

After this smoke passes, add the broker-owned version of the same lifecycle:

- project authorization;
- idempotency key;
- state store;
- broker-owned secret storage;
- durable cleanup lease;
- EdgeVPN or approved Hub-to-Outpost network path.
