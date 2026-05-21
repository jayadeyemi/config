# Remote Outpost OpenStack K3s Smoke

## Purpose

Run the first live remote-spawn slice with one disposable OpenStack VM.

The smoke:

- creates one Ubuntu Minimal VM in a selected OpenStack project;
- installs direct K3s through cloud-init;
- deploys JupyterHub Outpost into that K3s cluster;
- starts a local central Hub in Kind;
- spawns one named single-user server through Outpost;
- verifies the user Pod runs only in the remote K3s cluster;
- stops the server and removes the user Pod;
- deletes all OpenStack resources it created by default.

This is still a spike. It is not the production broker.

## Safety

The script fails closed unless these inputs are set:

- `OPENSTACK_SMOKE_CONFIRM=live-openstack-k3s`
- `OPENSTACK_IMAGE_ID=<uuid>`
- `OPENSTACK_NETWORK_ID=<uuid>`

The image must be a pinned UUID. Do not pass an image name.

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

Use read-only preflight before live mutation:

```bash
sops exec-env secrets/openstack/app-cred-nairr250532-openrc.env \
  'env PREFLIGHT_ONLY=1 \
    OPENSTACK_IMAGE_ID=a29b47ac-6a01-4506-8751-367f6360f2f0 \
    OPENSTACK_NETWORK_ID=85dfa932-0e9f-44e7-a45d-10799dceb3ad \
    scripts/remote-outpost-openstack-k3s-smoke.sh'
```

Known inventory from the first preflight:

| Item | Value |
| --- | --- |
| Ubuntu Minimal image | `a29b47ac-6a01-4506-8751-367f6360f2f0` |
| Image name | `Featured-Minimal-Ubuntu24` |
| Flavor | `m3.small` |
| Network | `85dfa932-0e9f-44e7-a45d-10799dceb3ad` |
| Network name | `auto_allocated_network` |
| Public network | `public` |
| K3s version | `v1.34.7+k3s1` |

## Run

```bash
sops exec-env secrets/openstack/app-cred-nairr250532-openrc.env \
  'env OPENSTACK_SMOKE_CONFIRM=live-openstack-k3s \
    OPENSTACK_IMAGE_ID=a29b47ac-6a01-4506-8751-367f6360f2f0 \
    OPENSTACK_NETWORK_ID=85dfa932-0e9f-44e7-a45d-10799dceb3ad \
    scripts/remote-outpost-openstack-k3s-smoke.sh'
```

Set `KEEP_OPENSTACK_RESOURCES=1` only when you need interactive debugging.
Delete kept resources immediately after inspection.

## Success Criteria

- The OpenStack preflight passes quota, image, flavor, and network checks.
- The VM becomes `ACTIVE`.
- `cloud-init status --wait` passes.
- The remote K3s node becomes `Ready`.
- The Outpost unauthenticated request returns `401` or `403`.
- The Hub starts one named server through the remote Outpost.
- The remote K3s namespace contains the user Pod.
- The Hub Kind cluster contains zero user Pods.
- The remote user Pod has no `OS_*`, `KUBECONFIG`, `EDGEVPN_*`,
  `AUTH_OUTPOST_REMOTE`, or `OUTPOST_PASSWORD` environment variables.
- Stop deletes the remote user Pod.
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
