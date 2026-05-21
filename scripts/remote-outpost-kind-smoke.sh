#!/usr/bin/env bash
set -euo pipefail

HUB_CLUSTER_NAME="${HUB_CLUSTER_NAME:-js2-central-hub-kind}"
REMOTE_CLUSTER_NAME="${REMOTE_CLUSTER_NAME:-js2-remote-user-kind}"
HUB_NAMESPACE="${HUB_NAMESPACE:-jhub}"
OUTPOST_NAMESPACE="${OUTPOST_NAMESPACE:-outpost}"
HUB_RELEASE="${HUB_RELEASE:-central-hub-smoke}"
OUTPOST_RELEASE="${OUTPOST_RELEASE:-remote-outpost-smoke}"
JUPYTERHUB_CHART_VERSION="${JUPYTERHUB_CHART_VERSION:-4.3.5}"
OUTPOST_CHART_VERSION="${OUTPOST_CHART_VERSION:-2.1.2}"
OUTPOSTSPAWNER_VERSION="${OUTPOSTSPAWNER_VERSION:-2.2.7}"
KUBESPAWNER_VERSION="${KUBESPAWNER_VERSION:-7.0.0}"
KUBERNETES_CLIENT_VERSION="${KUBERNETES_CLIENT_VERSION:-30.1.0}"
HUB_IMAGE="${HUB_IMAGE:-local/js2-outpost-hub:${OUTPOSTSPAWNER_VERSION}}"
OUTPOST_IMAGE_REPOSITORY="${OUTPOST_IMAGE_REPOSITORY:-mirror.gcr.io/jupyterjsc/jupyterhub-outpost}"
OUTPOST_IMAGE_TAG="${OUTPOST_IMAGE_TAG:-2.1.1}"
NOTEBOOK_IMAGE="${NOTEBOOK_IMAGE:-quay.io/jupyter/minimal-notebook:python-3.13.12}"
KIND_NODE_IMAGE="${KIND_NODE_IMAGE:-mirror.gcr.io/kindest/node:v1.35.0}"
HUB_PROXY_NODE_PORT="${HUB_PROXY_NODE_PORT:-30080}"
OUTPOST_API_NODE_PORT="${OUTPOST_API_NODE_PORT:-30081}"
OUTPOST_SSH_NODE_PORT="${OUTPOST_SSH_NODE_PORT:-30022}"
LOCAL_PORT="${LOCAL_PORT:-38080}"
HUB_API_TOKEN="${HUB_API_TOKEN:-kind-smoke-token}"
DUMMY_PASSWORD="${DUMMY_PASSWORD:-local-dev}"
SMOKE_USER="${SMOKE_USER:-remote-kind-user}"
SMOKE_SERVER_NAME="${SMOKE_SERVER_NAME:-remote}"
SPAWN_READY_TIMEOUT_SECONDS="${SPAWN_READY_TIMEOUT_SECONDS:-900}"
RECREATE_CLUSTERS="${RECREATE_CLUSTERS:-0}"
KEEP_CLUSTERS="${KEEP_CLUSTERS:-0}"
BUILD_HUB_IMAGE="${BUILD_HUB_IMAGE:-1}"
PRELOAD_IMAGES="${PRELOAD_IMAGES:-1}"

usage() {
  cat <<'USAGE'
Usage:
  scripts/remote-outpost-kind-smoke.sh

Purpose:
  Create a local central JupyterHub Kind cluster and a separate remote Kind
  cluster. Install JupyterHub Outpost on the remote cluster. Spawn one notebook
  through Outpost from the central Hub.

Environment:
  HUB_CLUSTER_NAME                  Default: js2-central-hub-kind
  REMOTE_CLUSTER_NAME               Default: js2-remote-user-kind
  JUPYTERHUB_CHART_VERSION          Default: 4.3.5
  OUTPOST_CHART_VERSION             Default: 2.1.2
  OUTPOSTSPAWNER_VERSION            Default: 2.2.7
  KUBESPAWNER_VERSION               Default: 7.0.0
  KUBERNETES_CLIENT_VERSION          Default: 30.1.0
  NOTEBOOK_IMAGE                    Default: quay.io/jupyter/minimal-notebook:python-3.13.12
  KIND_NODE_IMAGE                   Default: mirror.gcr.io/kindest/node:v1.35.0
  RECREATE_CLUSTERS=1               Delete same-name clusters before run
  KEEP_CLUSTERS=1                   Keep clusters after run for inspection
  BUILD_HUB_IMAGE=0                 Reuse HUB_IMAGE instead of building it
  PRELOAD_IMAGES=0                  Let Kind pull images instead of loading them
  SMOKE_SERVER_NAME                  Named server used for Outpost path. Default: remote
  SPAWN_READY_TIMEOUT_SECONDS       Default: 900

Cleanup:
  kind delete cluster --name js2-central-hub-kind
  kind delete cluster --name js2-remote-user-kind
USAGE
}

die() {
  echo "ERROR: $*" >&2
  exit 1
}

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    die "missing command: $1"
  fi
}

cluster_exists() {
  kind get clusters | grep -Fxq "$1"
}

docker_image_exists() {
  docker image inspect "$1" >/dev/null 2>&1
}

pull_if_missing() {
  local image_ref="$1"
  if ! docker_image_exists "$image_ref"; then
    docker pull "$image_ref"
  fi
}

node_ip() {
  local cluster_name="$1"
  docker inspect \
    -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' \
    "${cluster_name}-control-plane"
}

b64_basic() {
  python3 -c 'import base64, sys; print(base64.b64encode(f"jupyterhub:{sys.argv[1]}".encode()).decode())' "$1"
}

fernet_key() {
  python3 -c 'import base64, os; print(base64.urlsafe_b64encode(os.urandom(32)).decode())'
}

hex_token() {
  python3 -c 'import secrets; print(secrets.token_hex(32))'
}

wait_for_hub_health() {
  local url="$1"
  local log_path="$2"
  for _ in $(seq 1 60); do
    if curl --max-time 5 -fsS "$url" >/dev/null 2>&1; then
      return 0
    fi
    sleep 2
  done
  cat "$log_path" >&2 || true
  return 1
}

wait_for_server_ready() {
  local url="$1"
  local token="$2"
  local user="$3"
  local server_name="$4"
  local attempts=$(( (SPAWN_READY_TIMEOUT_SECONDS + 4) / 5 ))
  if [[ "$attempts" -lt 1 ]]; then
    attempts=1
  fi

  for _ in $(seq 1 "$attempts"); do
    local ready
    ready=$(curl --max-time 10 -fsS \
      -H "Authorization: token ${token}" \
      "${url}/hub/api/users/${user}" | jq -r --arg server_name "$server_name" '.servers[$server_name].ready // false')
    if [[ "$ready" == "true" ]]; then
      return 0
    fi
    sleep 5
  done
  return 1
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

for cmd in kind docker kubectl helm curl jq ssh-keygen python3; do
  require_cmd "$cmd"
done

docker version >/dev/null 2>&1 || die "docker daemon is not reachable"

HUB_CONTEXT="kind-${HUB_CLUSTER_NAME}"
REMOTE_CONTEXT="kind-${REMOTE_CLUSTER_NAME}"
OUTPOST_IMAGE="${OUTPOST_IMAGE_REPOSITORY}:${OUTPOST_IMAGE_TAG}"
HUB_IMAGE_NAME="${HUB_IMAGE%:*}"
HUB_IMAGE_TAG="${HUB_IMAGE##*:}"
if [[ "$HUB_IMAGE_NAME" == "$HUB_IMAGE_TAG" ]]; then
  die "HUB_IMAGE must include a tag: ${HUB_IMAGE}"
fi

tmpdir="$(mktemp -d)"
pf_pid=""
created_hub_cluster=0
created_remote_cluster=0

cleanup() {
  if [[ -n "$pf_pid" ]]; then
    kill "$pf_pid" >/dev/null 2>&1 || true
  fi

  if [[ "$KEEP_CLUSTERS" != "1" ]]; then
    helm --kube-context "$HUB_CONTEXT" -n "$HUB_NAMESPACE" uninstall "$HUB_RELEASE" >/dev/null 2>&1 || true
    helm --kube-context "$REMOTE_CONTEXT" -n "$OUTPOST_NAMESPACE" uninstall "$OUTPOST_RELEASE" >/dev/null 2>&1 || true
    kubectl --context "$HUB_CONTEXT" delete namespace "$HUB_NAMESPACE" --ignore-not-found=true >/dev/null 2>&1 || true
    kubectl --context "$REMOTE_CONTEXT" delete namespace "$OUTPOST_NAMESPACE" --ignore-not-found=true >/dev/null 2>&1 || true
    if [[ "$created_hub_cluster" == "1" ]]; then
      kind delete cluster --name "$HUB_CLUSTER_NAME" >/dev/null 2>&1 || true
    fi
    if [[ "$created_remote_cluster" == "1" ]]; then
      kind delete cluster --name "$REMOTE_CLUSTER_NAME" >/dev/null 2>&1 || true
    fi
  fi

  rm -rf "$tmpdir"
}
trap cleanup EXIT

create_cluster() {
  local cluster_name="$1"
  local created_var="$2"

  if cluster_exists "$cluster_name" && [[ "$RECREATE_CLUSTERS" == "1" ]]; then
    kind delete cluster --name "$cluster_name"
  fi

  if ! cluster_exists "$cluster_name"; then
    local args=(create cluster --name "$cluster_name" --wait 5m)
    if [[ -n "$KIND_NODE_IMAGE" ]]; then
      args+=(--image "$KIND_NODE_IMAGE")
    fi
    kind "${args[@]}"
    printf -v "$created_var" 1
  fi
}

create_cluster "$HUB_CLUSTER_NAME" created_hub_cluster
create_cluster "$REMOTE_CLUSTER_NAME" created_remote_cluster

REMOTE_NODE_IP="$(node_ip "$REMOTE_CLUSTER_NAME")"
HUB_NODE_IP="$(node_ip "$HUB_CLUSTER_NAME")"
[[ -n "$REMOTE_NODE_IP" ]] || die "could not determine remote Kind node IP"
[[ -n "$HUB_NODE_IP" ]] || die "could not determine Hub Kind node IP"

mkdir -p "$tmpdir/hub-image"
if [[ "$BUILD_HUB_IMAGE" == "1" ]]; then
  cat >"$tmpdir/hub-image/Dockerfile" <<DOCKERFILE
FROM quay.io/jupyterhub/k8s-hub:${JUPYTERHUB_CHART_VERSION}
USER root
RUN if command -v apt-get >/dev/null 2>&1; then \
      apt-get update && \
      apt-get install -y --no-install-recommends openssh-client && \
      rm -rf /var/lib/apt/lists/*; \
    elif command -v apk >/dev/null 2>&1; then \
      apk add --no-cache openssh-client; \
    else \
      echo "no supported package manager for openssh-client" >&2; exit 1; \
    fi
RUN python3 -m pip install --no-cache-dir \
      jupyterhub-outpostspawner==${OUTPOSTSPAWNER_VERSION} \
      kubernetes==${KUBERNETES_CLIENT_VERSION}
USER 1000
DOCKERFILE
  docker build -t "$HUB_IMAGE" "$tmpdir/hub-image"
elif ! docker_image_exists "$HUB_IMAGE"; then
  die "HUB_IMAGE not found locally and BUILD_HUB_IMAGE=0: ${HUB_IMAGE}"
fi

kind load docker-image "$HUB_IMAGE" --name "$HUB_CLUSTER_NAME"

if [[ "$PRELOAD_IMAGES" == "1" ]]; then
  pull_if_missing "$OUTPOST_IMAGE"
  pull_if_missing "$NOTEBOOK_IMAGE"
  kind load docker-image "$OUTPOST_IMAGE" --name "$REMOTE_CLUSTER_NAME"
  kind load docker-image "$NOTEBOOK_IMAGE" --name "$REMOTE_CLUSTER_NAME"
fi

kubectl --context "$REMOTE_CONTEXT" create namespace "$OUTPOST_NAMESPACE" --dry-run=client -o yaml | kubectl --context "$REMOTE_CONTEXT" apply -f -
kubectl --context "$HUB_CONTEXT" create namespace "$HUB_NAMESPACE" --dry-run=client -o yaml | kubectl --context "$HUB_CONTEXT" apply -f -

OUTPOST_PASSWORD="$(hex_token)"
OUTPOST_BASIC_AUTH="$(b64_basic "$OUTPOST_PASSWORD")"
OUTPOST_CRYPT_KEY="$(fernet_key)"
PROXY_SECRET_TOKEN="$(hex_token)"

ssh-keygen -q -t ed25519 -N "" -f "$tmpdir/outpost_id_ed25519"
SSH_PUBLIC_KEY="$(tr -d '\n' <"$tmpdir/outpost_id_ed25519.pub")"

kubectl --context "$REMOTE_CONTEXT" -n "$OUTPOST_NAMESPACE" create secret generic outpost-cryptkey \
  --from-literal=secret_key="$OUTPOST_CRYPT_KEY" \
  --dry-run=client -o yaml | kubectl --context "$REMOTE_CONTEXT" apply -f -

kubectl --context "$REMOTE_CONTEXT" -n "$OUTPOST_NAMESPACE" create secret generic outpost-users \
  --from-literal=usernames=jupyterhub \
  --from-literal=passwords="$OUTPOST_PASSWORD" \
  --dry-run=client -o yaml | kubectl --context "$REMOTE_CONTEXT" apply -f -

kubectl --context "$HUB_CONTEXT" -n "$HUB_NAMESPACE" create secret generic remote-outpost-auth \
  --from-literal=basic="$OUTPOST_BASIC_AUTH" \
  --dry-run=client -o yaml | kubectl --context "$HUB_CONTEXT" apply -f -

kubectl --context "$HUB_CONTEXT" -n "$HUB_NAMESPACE" create secret generic remote-outpost-ssh \
  --from-file=id_ed25519="$tmpdir/outpost_id_ed25519" \
  --from-file=id_ed25519.pub="$tmpdir/outpost_id_ed25519.pub" \
  --dry-run=client -o yaml | kubectl --context "$HUB_CONTEXT" apply -f -

cat >"$tmpdir/outpost.values.yaml" <<YAML
image:
  repository: ${OUTPOST_IMAGE_REPOSITORY}
  tag: "${OUTPOST_IMAGE_TAG}"
  pullPolicy: IfNotPresent

service:
  type: NodePort
  ports:
    nodePort: ${OUTPOST_API_NODE_PORT}

servicessh:
  enabled: true
  type: NodePort
  ports:
    nodePort: ${OUTPOST_SSH_NODE_PORT}

cryptSecret: outpost-cryptkey
outpostUsers: outpost-users
sshPublicKeys:
  - ${SSH_PUBLIC_KEY}

extraPythonPackages:
  - jupyterhub-kubespawner==${KUBESPAWNER_VERSION}

extraEnvVars:
  - name: NOTEBOOK_IMAGE
    value: "${NOTEBOOK_IMAGE}"

outpostConfig: |
  import os
  from kubespawner import KubeSpawner

  c.JupyterHubOutpost.spawner_class = KubeSpawner
  c.KubeSpawner.image = os.environ["NOTEBOOK_IMAGE"]
  c.KubeSpawner.image_pull_policy = "IfNotPresent"
  c.KubeSpawner.cmd = "jupyterhub-singleuser"
  c.KubeSpawner.start_timeout = 600
  c.KubeSpawner.http_timeout = 120
  c.KubeSpawner.storage_pvc_ensure = False
  c.KubeSpawner.delete_stopped_pods = True
  c.KubeSpawner.extra_labels = {
      "js2.jetstream-cloud.org/remote-outpost-smoke": "true"
  }
YAML

helm repo add jupyter-jsc https://kaas.pages.jsc.fz-juelich.de/helm-charts/ >/dev/null 2>&1 || true
helm repo update jupyter-jsc >/dev/null
helm upgrade --install "$OUTPOST_RELEASE" jupyter-jsc/jupyterhub-outpost \
  --kube-context "$REMOTE_CONTEXT" \
  --namespace "$OUTPOST_NAMESPACE" \
  --version "$OUTPOST_CHART_VERSION" \
  --values "$tmpdir/outpost.values.yaml" \
  --wait --timeout 15m

kubectl --context "$REMOTE_CONTEXT" -n "$OUTPOST_NAMESPACE" rollout status "deploy/${OUTPOST_RELEASE}-jupyterhub-outpost" --timeout=5m

REMOTE_OUTPOST_URL="http://${REMOTE_NODE_IP}:${OUTPOST_API_NODE_PORT}/services/"
unauth_status=$(curl -sS -o "$tmpdir/outpost-unauth.out" -w "%{http_code}" \
  "$REMOTE_OUTPOST_URL" || true)
case "$unauth_status" in
  401|403) ;;
  *)
    echo "Outpost unauthenticated response:" >&2
    cat "$tmpdir/outpost-unauth.out" >&2 || true
    die "expected unauthenticated Outpost request to be denied, got HTTP ${unauth_status}"
    ;;
esac

cat >"$tmpdir/hub.values.yaml" <<YAML
proxy:
  secretToken: "${PROXY_SECRET_TOKEN}"
  https:
    enabled: false
  service:
    type: NodePort
    nodePorts:
      http: ${HUB_PROXY_NODE_PORT}

hub:
  db:
    type: sqlite-memory
  image:
    name: "${HUB_IMAGE_NAME}"
    tag: "${HUB_IMAGE_TAG}"
    pullPolicy: IfNotPresent
  networkPolicy:
    enabled: false
  config:
    JupyterHub:
      authenticator_class: dummy
      cleanup_servers: false
      admin_access: true
      allow_named_servers: true
    Authenticator:
      allow_all: true
    DummyAuthenticator:
      password: "${DUMMY_PASSWORD}"
  services:
    kind-smoke:
      admin: true
      apiToken: "${HUB_API_TOKEN}"
  extraEnv:
    REMOTE_OUTPOST_URL: "${REMOTE_OUTPOST_URL}"
    REMOTE_OUTPOST_NODE: "${REMOTE_NODE_IP}"
    REMOTE_OUTPOST_SSH_PORT: "${OUTPOST_SSH_NODE_PORT}"
    HUB_PUBLIC_API_URL: "http://${HUB_NODE_IP}:${HUB_PROXY_NODE_PORT}/hub/api"
    NOTEBOOK_IMAGE: "${NOTEBOOK_IMAGE}"
    AUTH_OUTPOST_REMOTE:
      valueFrom:
        secretKeyRef:
          name: remote-outpost-auth
          key: basic
  extraVolumes:
    - name: remote-outpost-ssh
      secret:
        secretName: remote-outpost-ssh
        defaultMode: 0400
  extraVolumeMounts:
    - name: remote-outpost-ssh
      mountPath: /srv/jupyterhub/remote-outpost-ssh
      readOnly: true
  extraConfig:
    20-remote-outpost-kind-smoke: |
      import os
      from outpostspawner import OutpostSpawner

      c.JupyterHub.spawner_class = OutpostSpawner
      c.OutpostSpawner.request_url = os.environ["REMOTE_OUTPOST_URL"]
      c.OutpostSpawner.request_headers = {
          "Authorization": f"Basic {os.environ['AUTH_OUTPOST_REMOTE']}",
          "Accept": "application/json",
          "Content-Type": "application/json",
      }
      c.OutpostSpawner.request_kwargs = {
          "connect_timeout": 30,
          "request_timeout": 600,
      }
      c.OutpostSpawner.custom_user_options = {"flavor": "minimal"}
      c.OutpostSpawner.public_api_url = os.environ["HUB_PUBLIC_API_URL"]
      c.OutpostSpawner.ssh_during_startup = True
      c.OutpostSpawner.ssh_key = "/srv/jupyterhub/remote-outpost-ssh/id_ed25519"
      c.OutpostSpawner.ssh_node = os.environ["REMOTE_OUTPOST_NODE"]
      c.OutpostSpawner.ssh_port = int(os.environ["REMOTE_OUTPOST_SSH_PORT"])
      c.OutpostSpawner.ssh_username = "jhuboutpost"
      c.OutpostSpawner.start_timeout = 900
      c.OutpostSpawner.http_timeout = 120
      c.OutpostSpawner.custom_misc = {
          "image": os.environ["NOTEBOOK_IMAGE"],
          "image_pull_policy": "IfNotPresent",
          "cmd": "jupyterhub-singleuser",
          "storage_pvc_ensure": False,
          "delete_stopped_pods": True,
      }

singleuser:
  storage:
    type: none
  networkPolicy:
    enabled: false

prePuller:
  hook:
    enabled: false
  continuous:
    enabled: false

scheduling:
  userScheduler:
    enabled: false
  userPlaceholder:
    enabled: false

cull:
  enabled: false
YAML

helm repo add jupyterhub https://hub.jupyter.org/helm-chart/ >/dev/null 2>&1 || true
helm repo update jupyterhub >/dev/null
helm upgrade --install "$HUB_RELEASE" jupyterhub/jupyterhub \
  --kube-context "$HUB_CONTEXT" \
  --namespace "$HUB_NAMESPACE" \
  --version "$JUPYTERHUB_CHART_VERSION" \
  --values "$tmpdir/hub.values.yaml" \
  --wait --timeout 15m

kubectl --context "$HUB_CONTEXT" -n "$HUB_NAMESPACE" rollout status deploy/hub --timeout=5m
kubectl --context "$HUB_CONTEXT" -n "$HUB_NAMESPACE" rollout status deploy/proxy --timeout=5m

kubectl --context "$HUB_CONTEXT" -n "$HUB_NAMESPACE" port-forward svc/proxy-public "${LOCAL_PORT}:80" >"$tmpdir/hub-port-forward.log" 2>&1 &
pf_pid=$!
HUB_LOCAL_URL="http://127.0.0.1:${LOCAL_PORT}"

wait_for_hub_health "${HUB_LOCAL_URL}/hub/health" "$tmpdir/hub-port-forward.log" || die "Hub health endpoint did not become ready"

create_code=$(curl -sS -o "$tmpdir/create-user.out" -w "%{http_code}" \
  -H "Authorization: token ${HUB_API_TOKEN}" \
  -X POST "${HUB_LOCAL_URL}/hub/api/users/${SMOKE_USER}")
case "$create_code" in
  201|409) ;;
  *)
    cat "$tmpdir/create-user.out" >&2
    die "failed creating smoke user, HTTP ${create_code}"
    ;;
esac

spawn_code=$(curl -sS -o "$tmpdir/spawn-user.out" -w "%{http_code}" \
  -H "Authorization: token ${HUB_API_TOKEN}" \
  -X POST "${HUB_LOCAL_URL}/hub/api/users/${SMOKE_USER}/servers/${SMOKE_SERVER_NAME}")
case "$spawn_code" in
  201|202|409) ;;
  400)
    if ! grep -qi "already running" "$tmpdir/spawn-user.out"; then
      cat "$tmpdir/spawn-user.out" >&2
      die "failed spawning smoke user server, HTTP ${spawn_code}"
    fi
    ;;
  *)
    cat "$tmpdir/spawn-user.out" >&2
    die "failed spawning smoke user server, HTTP ${spawn_code}"
    ;;
esac

if ! wait_for_server_ready "$HUB_LOCAL_URL" "$HUB_API_TOKEN" "$SMOKE_USER" "$SMOKE_SERVER_NAME"; then
  kubectl --context "$HUB_CONTEXT" -n "$HUB_NAMESPACE" get pods -o wide >&2 || true
  kubectl --context "$HUB_CONTEXT" -n "$HUB_NAMESPACE" logs deploy/hub --tail=200 >&2 || true
  kubectl --context "$REMOTE_CONTEXT" -n "$OUTPOST_NAMESPACE" get pods -o wide >&2 || true
  kubectl --context "$REMOTE_CONTEXT" -n "$OUTPOST_NAMESPACE" logs "deploy/${OUTPOST_RELEASE}-jupyterhub-outpost" --tail=200 >&2 || true
  die "smoke user server did not become ready"
fi

USER_POD_SELECTOR="hub.jupyter.org/username=${SMOKE_USER},hub.jupyter.org/servername=${SMOKE_SERVER_NAME}"

remote_pod_name=$(kubectl --context "$REMOTE_CONTEXT" -n "$OUTPOST_NAMESPACE" get pod \
  -l "$USER_POD_SELECTOR" \
  -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)
[[ -n "$remote_pod_name" ]] || die "remote single-user Pod not found in ${REMOTE_CONTEXT}/${OUTPOST_NAMESPACE}"

kubectl --context "$REMOTE_CONTEXT" -n "$OUTPOST_NAMESPACE" wait --for=condition=Ready "pod/${remote_pod_name}" --timeout=300s

hub_user_pod_count=$(kubectl --context "$HUB_CONTEXT" -n "$HUB_NAMESPACE" get pod \
  -l "$USER_POD_SELECTOR" \
  -o json | jq '.items | length')
if [[ "$hub_user_pod_count" != "0" ]]; then
  kubectl --context "$HUB_CONTEXT" -n "$HUB_NAMESPACE" get pod -l "$USER_POD_SELECTOR" -o wide >&2 || true
  die "single-user Pod exists in Hub cluster; expected only remote cluster"
fi

actual_image=$(kubectl --context "$REMOTE_CONTEXT" -n "$OUTPOST_NAMESPACE" get pod "$remote_pod_name" \
  -o jsonpath='{.spec.containers[?(@.name=="notebook")].image}')
if [[ "$actual_image" != "$NOTEBOOK_IMAGE" ]]; then
  die "remote Pod used unexpected image: expected=${NOTEBOOK_IMAGE} actual=${actual_image}"
fi

notebook_env=$(kubectl --context "$REMOTE_CONTEXT" -n "$OUTPOST_NAMESPACE" exec "$remote_pod_name" -c notebook -- env)
if printf '%s\n' "$notebook_env" | grep -E '^(OS_|KUBECONFIG=|EDGEVPN_|AUTH_OUTPOST_REMOTE=|OUTPOST_PASSWORD=)' >/dev/null; then
  printf '%s\n' "$notebook_env" | grep -E '^(OS_|KUBECONFIG=|EDGEVPN_|AUTH_OUTPOST_REMOTE=|OUTPOST_PASSWORD=)' >&2
  die "remote notebook received forbidden control-plane environment variables"
fi

curl -fsS -o "$tmpdir/stop-user.out" \
  -H "Authorization: token ${HUB_API_TOKEN}" \
  -X DELETE "${HUB_LOCAL_URL}/hub/api/users/${SMOKE_USER}/servers/${SMOKE_SERVER_NAME}" || true

for _ in $(seq 1 60); do
  remaining=$(kubectl --context "$REMOTE_CONTEXT" -n "$OUTPOST_NAMESPACE" get pod \
    -l "$USER_POD_SELECTOR" \
    -o json | jq '.items | length')
  if [[ "$remaining" == "0" ]]; then
    break
  fi
  sleep 2
done

remaining=$(kubectl --context "$REMOTE_CONTEXT" -n "$OUTPOST_NAMESPACE" get pod \
  -l "$USER_POD_SELECTOR" \
  -o json | jq '.items | length')
if [[ "$remaining" != "0" ]]; then
  kubectl --context "$REMOTE_CONTEXT" -n "$OUTPOST_NAMESPACE" get pod -l "$USER_POD_SELECTOR" -o wide >&2 || true
  die "remote single-user Pod still exists after stop"
fi

echo "Smoke test PASSED"
echo "Hub cluster: ${HUB_CONTEXT}"
echo "Remote cluster: ${REMOTE_CONTEXT}"
echo "Remote Pod image: ${NOTEBOOK_IMAGE}"
