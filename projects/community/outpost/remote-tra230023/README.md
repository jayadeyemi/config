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
- Active remote notebook cap: `2`

Allowed image overrides are limited to immutable images already proven by the
Outpost smoke:

- `quay.io/jupyter/minimal-notebook:python-3.13.12`
- `registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/opencode-devops@sha256:d2a60b435211650529b562659ac609d1b1a2e9e1499df38fd9dcc694b8a99431`
- `registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/marimo@sha256:cb1f69f12bff654b392b416fea3340efa46f50e2f11c6b4f172ad401c34047ba`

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

Decrypt the SSH key to a temporary file for the local Kind Hub. Remove the file
after the smoke finishes.

```bash
KEY=/tmp/tra230023-outpost-smoke-id_ed25519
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
rm -f "$KEY"
```

Run a denial probe with a disallowed image:

```bash
KEY=/tmp/tra230023-outpost-smoke-id_ed25519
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
rm -f "$KEY"
```
