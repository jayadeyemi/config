# TRA230023 Durable JupyterHub Outpost

This directory tracks the durable JupyterHub Outpost release for the fixed
`TRA230023` remote backend. It is the next step after the temporary smoke
release: keep Outpost running, then let the central Hub or smoke harness start
remote notebooks through it.

## Live Contract

- Remote K3s backend: `tra230023-jhub-backend-01`
- Remote namespace: `outpost`
- Helm release: `tra230023-jupyterhub-outpost`
- Outpost API NodePort: `30081`
- Outpost SSH NodePort: `30022`
- Shared home PVC: `tra230023-jhub-user-homes`
- Home mount: `/home/jovyan` with `subPath: {safe_username}`
- Active remote notebook cap: `70`
- Live validation: Outpost release revision `3`; Hub test release revision `48`; remote profile e2e is required after each allow-list update. Current hub-test config exposes OpenCode, DevOps, AI-Unlocked 26, and Marimo profiles through this Outpost.

Allowed image overrides are limited to immutable images approved for
Outpost smoke and tutorial validation:

- `quay.io/jupyter/minimal-notebook:python-3.13.12`
- `registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/imgs/opencode@sha256:75d50d40947027039eacfc3de036d6a297aa8ac26b47b3dac54e58f5034b1c09`
- `registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/opencode-devops@sha256:5ae9e3c2479ed1fe177880d6499380a93df56e1f24cbd1f3c8625b2e8534566d`
- `registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/ai-unlocked-26@sha256:4393900a987b8d4d539070fbd79fcc5551d90c3c79eef29731c5b3641fbdd720`
- `registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/marimo@sha256:e83e46dce01fd723c618091d2bfc3e55b482fd17daebea061e89d8753b4094cd`

## Apply

Do not print decrypted secret values.

```bash
KUBECONFIG=/home/exouser/.config/kube/tra230023-jhub-backend-01.kubeconfig
kubectl --kubeconfig "$KUBECONFIG" create namespace outpost --dry-run=client -o yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -
SOPS_CONFIG=sops/.sops.yaml sops -d projects/community/secrets/tra230023-outpost-cryptkey.sops.yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -
SOPS_CONFIG=sops/.sops.yaml sops -d projects/community/secrets/tra230023-outpost-users.sops.yaml | kubectl --kubeconfig "$KUBECONFIG" apply -f -
helm repo add jupyter-jsc https://kaas.pages.jsc.fz-juelich.de/helm-charts/
helm repo update jupyter-jsc
helm upgrade --install tra230023-jupyterhub-outpost jupyter-jsc/jupyterhub-outpost \
  --kubeconfig "$KUBECONFIG" \
  --namespace outpost \
  --version 2.1.2 \
  --values projects/community/outpost/remote-tra230023/values.yaml \
  --wait \
  --timeout 15m
kubectl --kubeconfig "$KUBECONFIG" -n outpost rollout status deploy/tra230023-jupyterhub-outpost --timeout=5m
```

## Smoke

Decrypt the SSH key to a temporary file for the local Kind Hub. The trap removes
the file on success or failure.

```bash
KEY=$(mktemp /tmp/tra230023-outpost-smoke-id_ed25519.XXXXXX)
trap 'rm -f "$KEY"' EXIT
SOPS_CONFIG=sops/.sops.yaml sops -d --extract '["stringData"]["id_ed25519"]' projects/community/secrets/tra230023-outpost-ssh.sops.yaml > "$KEY"
chmod 600 "$KEY"
USE_EXISTING_REMOTE_K3S=1 \
EXISTING_REMOTE_KUBECONFIG=/home/exouser/.config/kube/tra230023-jhub-backend-01.kubeconfig \
EXISTING_REMOTE_SSH_HOST=149.165.174.55 \
EXISTING_REMOTE_SSH_KEY=/home/exouser/.ssh/tra230023-jhub-backend-01_ed25519 \
USE_EXISTING_OUTPOST=1 \
OUTPOST_RELEASE=tra230023-jupyterhub-outpost \
EXISTING_OUTPOST_SSH_KEY="$KEY" \
REQUIRE_CEPHFS_HOME=1 \
HOME_PVC_NAMESPACE=outpost \
HOME_PVC_NAME=tra230023-jhub-user-homes \
CEPHFS_MONITOR_ENDPOINTS=149.165.158.38:6789,149.165.158.22:6789,149.165.158.54:6789,149.165.158.70:6789,149.165.158.86:6789 \
SMOKE_USER=remote-durable-$(date -u +%Y%m%d%H%M)-a \
SMOKE_OTHER_USER=remote-durable-$(date -u +%Y%m%d%H%M)-b \
scripts/remote-outpost-openstack-k3s-smoke.sh
```

Run a denial probe with a disallowed image:

```bash
KEY=$(mktemp /tmp/tra230023-outpost-smoke-id_ed25519.XXXXXX)
trap 'rm -f "$KEY"' EXIT
SOPS_CONFIG=sops/.sops.yaml sops -d --extract '["stringData"]["id_ed25519"]' projects/community/secrets/tra230023-outpost-ssh.sops.yaml > "$KEY"
chmod 600 "$KEY"
USE_EXISTING_REMOTE_K3S=1 \
EXISTING_REMOTE_KUBECONFIG=/home/exouser/.config/kube/tra230023-jhub-backend-01.kubeconfig \
EXISTING_REMOTE_SSH_HOST=149.165.174.55 \
EXISTING_REMOTE_SSH_KEY=/home/exouser/.ssh/tra230023-jhub-backend-01_ed25519 \
USE_EXISTING_OUTPOST=1 \
OUTPOST_RELEASE=tra230023-jupyterhub-outpost \
EXISTING_OUTPOST_SSH_KEY="$KEY" \
EXPECT_SPAWN_FAILURE=1 \
NOTEBOOK_IMAGE=quay.io/jupyter/base-notebook:latest \
SMOKE_USER=remote-deny-$(date -u +%Y%m%d%H%M) \
scripts/remote-outpost-openstack-k3s-smoke.sh
```


## Network Boundary

Before central Hub integration, verify that OpenStack security groups restrict
NodePorts `30081` and `30022` to the central Hub source address or another
approved private path. The durable Kubernetes values expose both services as
NodePorts; Kubernetes does not restrict their source CIDR.

Record the security-group evidence in the implementation plan before Part 8.
