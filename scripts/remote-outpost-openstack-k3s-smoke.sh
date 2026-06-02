#!/usr/bin/env bash
set -euo pipefail

OPENSTACK_SMOKE_CONFIRM="${OPENSTACK_SMOKE_CONFIRM:-}"
PREFLIGHT_ONLY="${PREFLIGHT_ONLY:-0}"
RESOURCE_PREFIX="${RESOURCE_PREFIX:-js2-outpost-smoke}"
SMOKE_ID="${SMOKE_ID:-$(date -u +%Y%m%d%H%M%S)}"
OPENSTACK_IMAGE_ID="${OPENSTACK_IMAGE_ID:-}"
OPENSTACK_FLAVOR="${OPENSTACK_FLAVOR:-m3.medium}"
MIN_FLAVOR_VCPUS="${MIN_FLAVOR_VCPUS:-2}"
MIN_FLAVOR_RAM_MB="${MIN_FLAVOR_RAM_MB:-8192}"
OPENSTACK_BOOT_VOLUME_SIZE_GIB="${OPENSTACK_BOOT_VOLUME_SIZE_GIB:-220}"
MIN_IMAGE_STORAGE_GIB="${MIN_IMAGE_STORAGE_GIB:-200}"
OPENSTACK_NETWORK_ID="${OPENSTACK_NETWORK_ID:-}"
OPENSTACK_PUBLIC_NETWORK="${OPENSTACK_PUBLIC_NETWORK:-public}"
OPENSTACK_SOURCE_CIDR="${OPENSTACK_SOURCE_CIDR:-}"
OPENSTACK_SSH_USER="${OPENSTACK_SSH_USER:-ubuntu}"
USE_EXISTING_REMOTE_K3S="${USE_EXISTING_REMOTE_K3S:-0}"
EXISTING_REMOTE_KUBECONFIG="${EXISTING_REMOTE_KUBECONFIG:-}"
EXISTING_REMOTE_SSH_HOST="${EXISTING_REMOTE_SSH_HOST:-}"
EXISTING_REMOTE_SSH_USER="${EXISTING_REMOTE_SSH_USER:-${OPENSTACK_SSH_USER}}"
EXISTING_REMOTE_SSH_KEY="${EXISTING_REMOTE_SSH_KEY:-}"
USE_EXISTING_OUTPOST="${USE_EXISTING_OUTPOST:-0}"
EXISTING_OUTPOST_URL="${EXISTING_OUTPOST_URL:-}"
EXISTING_OUTPOST_AUTH_SECRET="${EXISTING_OUTPOST_AUTH_SECRET:-tra230023-outpost-users}"
EXISTING_OUTPOST_SSH_KEY="${EXISTING_OUTPOST_SSH_KEY:-}"
EXPECT_SPAWN_FAILURE="${EXPECT_SPAWN_FAILURE:-0}"
SPAWN_FAILURE_TIMEOUT_SECONDS="${SPAWN_FAILURE_TIMEOUT_SECONDS:-90}"
SPAWN_FAILURE_EVIDENCE_REGEX="${SPAWN_FAILURE_EVIDENCE_REGEX:-419|allow_override|override|den(y|ied)|not allowed|disallowed|forbidden|failed|HTTPError}"
FORBIDDEN_CONTROL_PLANE_REF_REGEX="${FORBIDDEN_CONTROL_PLANE_REF_REGEX:-(^|[^A-Z0-9_])(OS_|OPENSTACK|APPLICATION_CREDENTIAL|KUBECONFIG|EDGEVPN|BROKER|AUTH_OUTPOST_REMOTE|OUTPOST|SERVICE_KEY|SSH_PRIVATE_KEY|ID_ED25519)([^A-Z0-9_]|$)}"
K3S_VERSION="${K3S_VERSION:-v1.34.7+k3s1}"
K3S_WAIT_TIMEOUT_SECONDS="${K3S_WAIT_TIMEOUT_SECONDS:-900}"

HUB_CLUSTER_NAME="${HUB_CLUSTER_NAME:-js2-central-hub-kind}"
HUB_NAMESPACE="${HUB_NAMESPACE:-jhub}"
OUTPOST_NAMESPACE="${OUTPOST_NAMESPACE:-outpost}"
HUB_RELEASE="${HUB_RELEASE:-central-hub-openstack-smoke}"
OUTPOST_RELEASE="${OUTPOST_RELEASE:-remote-outpost-openstack-smoke}"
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
REVERSE_TUNNEL_REMOTE_PORT="${REVERSE_TUNNEL_REMOTE_PORT:-18080}"
KUBE_LOCAL_PORT="${KUBE_LOCAL_PORT:-16443}"
LOCAL_PORT="${LOCAL_PORT:-38080}"
HUB_API_TOKEN="${HUB_API_TOKEN:-openstack-smoke-token}"
DUMMY_PASSWORD="${DUMMY_PASSWORD:-local-dev}"
SMOKE_USER="${SMOKE_USER:-remote-openstack-user}"
SMOKE_SERVER_NAME="${SMOKE_SERVER_NAME:-remote}"
SPAWN_READY_TIMEOUT_SECONDS="${SPAWN_READY_TIMEOUT_SECONDS:-900}"
RECREATE_HUB_CLUSTER="${RECREATE_HUB_CLUSTER:-0}"
KEEP_HUB_CLUSTER="${KEEP_HUB_CLUSTER:-0}"
KEEP_OPENSTACK_RESOURCES="${KEEP_OPENSTACK_RESOURCES:-0}"
BUILD_HUB_IMAGE="${BUILD_HUB_IMAGE:-1}"
PRELOAD_HUB_IMAGE="${PRELOAD_HUB_IMAGE:-1}"
REQUIRE_CEPHFS_HOME="${REQUIRE_CEPHFS_HOME:-0}"
HOME_PVC_NAMESPACE="${HOME_PVC_NAMESPACE:-${OUTPOST_NAMESPACE}}"
HOME_PVC_NAME="${HOME_PVC_NAME:-}"
CEPHFS_MONITOR_ENDPOINTS="${CEPHFS_MONITOR_ENDPOINTS:-}"
SMOKE_OTHER_USER="${SMOKE_OTHER_USER:-remote-openstack-user-b}"

usage() {
  cat <<'USAGE'
Usage:
  OPENSTACK_SMOKE_CONFIRM=live-openstack-k3s \
  OPENSTACK_IMAGE_ID=<featured-ubuntu-minimal-image-uuid> \
  OPENSTACK_NETWORK_ID=<private-network-id> \
  scripts/remote-outpost-openstack-k3s-smoke.sh

Purpose:
  Create one disposable OpenStack Ubuntu Minimal VM, install direct K3s, deploy
  JupyterHub Outpost into that K3s cluster, and prove that a local central Hub
  Kind cluster can spawn and stop one notebook through the remote Outpost.

Safety:
  - Requires OPENSTACK_SMOKE_CONFIRM=live-openstack-k3s for live mutation.
  - Requires an exact OPENSTACK_IMAGE_ID UUID.
  - Creates a temporary keypair, security group, floating IP, VM, and Kind Hub.
  - Cleans created OpenStack resources unless KEEP_OPENSTACK_RESOURCES=1.
  - Restricts SSH and Outpost NodePorts to OPENSTACK_SOURCE_CIDR.

Environment:
  PREFLIGHT_ONLY=1                   Read-only OpenStack validation, no mutation
  OPENSTACK_IMAGE_ID                 Required pinned Ubuntu Minimal image UUID
  OPENSTACK_FLAVOR                   Default: m3.medium
  MIN_FLAVOR_VCPUS                   Default: 2
  MIN_FLAVOR_RAM_MB                  Default: 8192
  OPENSTACK_BOOT_VOLUME_SIZE_GIB     Default: 220
  MIN_IMAGE_STORAGE_GIB              Default: 200
  OPENSTACK_NETWORK_ID               Required private network ID
  OPENSTACK_PUBLIC_NETWORK           Default: public
  OPENSTACK_SOURCE_CIDR              Default: detected public IP /32
  K3S_VERSION                        Default: v1.34.7+k3s1
  KEEP_OPENSTACK_RESOURCES=1         Keep VM, keypair, security group, floating IP
  KEEP_HUB_CLUSTER=1                 Keep local Kind Hub cluster
  RECREATE_HUB_CLUSTER=1             Delete same-name Kind Hub before run
  REQUIRE_CEPHFS_HOME=1              Require CephFS CSI, static PVC, and home checks
  HOME_PVC_NAMESPACE                 Default: OUTPOST_NAMESPACE
  HOME_PVC_NAME                      Required when REQUIRE_CEPHFS_HOME=1
  CEPHFS_MONITOR_ENDPOINTS           Optional comma/space list of host:port checks
  USE_EXISTING_REMOTE_K3S=1          Use existing remote K3s instead of disposable VM
  EXISTING_REMOTE_KUBECONFIG         Required with USE_EXISTING_REMOTE_K3S=1
  EXISTING_REMOTE_SSH_HOST           Required with USE_EXISTING_REMOTE_K3S=1
  EXISTING_REMOTE_SSH_KEY            Required with USE_EXISTING_REMOTE_K3S=1
  EXISTING_REMOTE_SSH_USER           Default: OPENSTACK_SSH_USER
  USE_EXISTING_OUTPOST=1             Use a durable Outpost release; skip temp install
  EXISTING_OUTPOST_URL               Default: http://<remote-host>:30081/services/
  EXISTING_OUTPOST_AUTH_SECRET       Default: tra230023-outpost-users
  EXISTING_OUTPOST_SSH_KEY           Required with USE_EXISTING_OUTPOST=1
  EXPECT_SPAWN_FAILURE=1             Expect server spawn to fail and verify no Pod
  SPAWN_FAILURE_TIMEOUT_SECONDS      Default: 90
  SPAWN_FAILURE_EVIDENCE_REGEX       Default: denial/error terms in Hub or Outpost logs
  FORBIDDEN_CONTROL_PLANE_REF_REGEX  Default: OpenStack, kubeconfig, EdgeVPN, broker, and Outpost refs

Example after loading a TRA230023 OpenRC environment:
  env OPENSTACK_SMOKE_CONFIRM=live-openstack-k3s \
    OPENSTACK_IMAGE_ID=9fd63017-112e-4b6c-8b9e-238892895199 \
    OPENSTACK_NETWORK_ID=b1bca63f-e34b-47e5-bf96-565515f38326 \
    scripts/remote-outpost-openstack-k3s-smoke.sh
USAGE
}

die() {
  echo "ERROR: $*" >&2
  exit 1
}

info() {
  echo "INFO: $*"
}

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    die "missing command: $1"
  fi
}

require_uuid() {
  local name="$1"
  local value="$2"
  if [[ ! "$value" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]]; then
    die "${name} must be a pinned UUID, got: ${value:-<empty>}"
  fi
}

json_value_by_name() {
  local name="$1"
  jq -r --arg name "$name" '.[] | select(.Name == $name) | .Value' | tail -n 1
}

check_limit() {
  local label="$1"
  local limit="$2"
  local used="$3"
  local needed="$4"

  if [[ -z "$limit" || "$limit" == "null" || "$limit" == "-1" ]]; then
    return 0
  fi
  if (( used + needed > limit )); then
    die "quota check failed for ${label}: used=${used} needed=${needed} limit=${limit}"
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
  python3 -c 'import base64, sys; print(base64.b64encode(f"{sys.argv[1]}:{sys.argv[2]}".encode()).decode())' "$1" "$2"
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

hub_server_model() {
  local user="$1"
  local server_name="$2"
  curl --max-time 10 -fsS \
    -H "Authorization: token ${HUB_API_TOKEN}" \
    "${HUB_LOCAL_URL}/hub/api/users/${user}" | jq -c --arg server_name "$server_name" '.servers[$server_name] // null'
}

write_spawn_failure_diagnostics() {
  local user="$1"
  local server_name="$2"
  local prefix="$tmpdir/spawn-denied-${user}-${server_name}"
  local outpost_deploy

  curl --max-time 10 -fsS \
    -H "Authorization: token ${HUB_API_TOKEN}" \
    "${HUB_LOCAL_URL}/hub/api/users/${user}" >"${prefix}-user.json" || true
  kubectl --context "$HUB_CONTEXT" -n "$HUB_NAMESPACE" logs deploy/hub --tail=300 >"${prefix}-hub.log" 2>&1 || true
  outpost_deploy=$(outpost_deployment_name)
  if [[ -n "$outpost_deploy" ]]; then
    kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$OUTPOST_NAMESPACE" logs "deploy/${outpost_deploy}" --tail=300 >"${prefix}-outpost.log" 2>&1 || true
  fi

}

print_spawn_failure_diagnostics() {
  local user="$1"
  local server_name="$2"
  local prefix="$tmpdir/spawn-denied-${user}-${server_name}"

  echo "Denied spawn diagnostics for ${user}/${server_name}:" >&2
  cat "${prefix}-user.json" >&2 || true
  cat "${prefix}-hub.log" >&2 || true
  cat "${prefix}-outpost.log" >&2 || true
}

require_spawn_failure_evidence() {
  local user="$1"
  local server_name="$2"
  local prefix="$tmpdir/spawn-denied-${user}-${server_name}"
  if grep -Eiq "$SPAWN_FAILURE_EVIDENCE_REGEX" \
    "${prefix}.out" \
    "${prefix}-user.json" \
    "${prefix}-hub.log" \
    "${prefix}-outpost.log" 2>/dev/null; then
    return 0
  fi
  print_spawn_failure_diagnostics "$user" "$server_name"
  die "denied spawn probe did not capture failure evidence matching SPAWN_FAILURE_EVIDENCE_REGEX"
}

create_hub_user() {
  local user="$1"
  local out_path="$tmpdir/create-${user}.out"
  local code
  code=$(curl -sS -o "$out_path" -w "%{http_code}" \
    -H "Authorization: token ${HUB_API_TOKEN}" \
    -X POST "${HUB_LOCAL_URL}/hub/api/users/${user}")
  case "$code" in
    201|409) ;;
    *)
      cat "$out_path" >&2
      die "failed creating smoke user ${user}, HTTP ${code}"
      ;;
  esac
}

spawn_hub_server() {
  local user="$1"
  local server_name="$2"
  local out_path="$tmpdir/spawn-${user}-${server_name}.out"
  local code
  code=$(curl -sS -o "$out_path" -w "%{http_code}" \
    -H "Authorization: token ${HUB_API_TOKEN}" \
    -X POST "${HUB_LOCAL_URL}/hub/api/users/${user}/servers/${server_name}")
  case "$code" in
    201|202|409) ;;
    400)
      if ! grep -qi "already running" "$out_path"; then
        cat "$out_path" >&2
        die "failed spawning smoke user server ${user}/${server_name}, HTTP ${code}"
      fi
      ;;
    *)
      cat "$out_path" >&2
      die "failed spawning smoke user server ${user}/${server_name}, HTTP ${code}"
      ;;
  esac

  if ! wait_for_server_ready "$HUB_LOCAL_URL" "$HUB_API_TOKEN" "$user" "$server_name"; then
    kubectl --context "$HUB_CONTEXT" -n "$HUB_NAMESPACE" get pods -o wide >&2 || true
    kubectl --context "$HUB_CONTEXT" -n "$HUB_NAMESPACE" logs deploy/hub --tail=200 >&2 || true
    kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$OUTPOST_NAMESPACE" get pods -o wide >&2 || true
    local outpost_deploy
    outpost_deploy=$(outpost_deployment_name)
    if [[ -n "$outpost_deploy" ]]; then
      kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$OUTPOST_NAMESPACE" logs "deploy/${outpost_deploy}" --tail=200 >&2 || true
    fi
    die "smoke user server ${user}/${server_name} did not become ready"
  fi
}

spawn_hub_server_expect_failure() {
  local user="$1"
  local server_name="$2"
  local out_path="$tmpdir/spawn-denied-${user}-${server_name}.out"
  local code
  code=$(curl -sS -o "$out_path" -w "%{http_code}" \
    -H "Authorization: token ${HUB_API_TOKEN}" \
    -X POST "${HUB_LOCAL_URL}/hub/api/users/${user}/servers/${server_name}" || true)
  case "$code" in
    201|202|400|403|409|500) ;;
    *)
      cat "$out_path" >&2 || true
      die "unexpected HTTP ${code} from denied spawn probe"
      ;;
  esac

  local accepted_spawn=0
  case "$code" in
    201|202|409) accepted_spawn=1 ;;
  esac

  local attempts=$(( (SPAWN_FAILURE_TIMEOUT_SECONDS + 4) / 5 ))
  if [[ "$attempts" -lt 1 ]]; then
    attempts=1
  fi
  local terminal_failure=0
  for _ in $(seq 1 "$attempts"); do
    local model ready pending
    model=$(hub_server_model "$user" "$server_name")
    ready=$(printf '%s\n' "$model" | jq -r '.ready // false')
    pending=$(printf '%s\n' "$model" | jq -r '.pending // empty')
    if [[ "$ready" == "true" ]]; then
      die "denied spawn probe became ready"
    fi
    if [[ "$accepted_spawn" == "0" || "$model" == "null" || -z "$pending" ]]; then
      terminal_failure=1
      break
    fi
    sleep 5
  done

  if [[ "$terminal_failure" != "1" ]]; then
    write_spawn_failure_diagnostics "$user" "$server_name"
    print_spawn_failure_diagnostics "$user" "$server_name"
    die "denied spawn probe was still pending after ${SPAWN_FAILURE_TIMEOUT_SECONDS}s"
  fi

  local pod_name
  pod_name=$(remote_user_pod_name "$user" "$server_name")
  if [[ -n "$pod_name" ]]; then
    kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$OUTPOST_NAMESPACE" get pod "$pod_name" -o wide >&2 || true
    die "denied spawn probe created remote Pod ${pod_name}"
  fi
  write_spawn_failure_diagnostics "$user" "$server_name"
  require_spawn_failure_evidence "$user" "$server_name"
  stop_hub_server "$user" "$server_name" || true
}

outpost_deployment_name() {
  kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$OUTPOST_NAMESPACE" get deploy \
    -l "app.kubernetes.io/instance=${OUTPOST_RELEASE},app.kubernetes.io/name=jupyterhub-outpost" \
    -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true
}

remote_user_pod_name() {
  local user="$1"
  local server_name="$2"
  local selector="hub.jupyter.org/username=${user},hub.jupyter.org/servername=${server_name}"
  kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$OUTPOST_NAMESPACE" get pod \
    -l "$selector" \
    -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true
}

stop_hub_server() {
  local user="$1"
  local server_name="$2"
  local selector="hub.jupyter.org/username=${user},hub.jupyter.org/servername=${server_name}"
  curl -fsS -o "$tmpdir/stop-${user}-${server_name}.out" \
    -H "Authorization: token ${HUB_API_TOKEN}" \
    -X DELETE "${HUB_LOCAL_URL}/hub/api/users/${user}/servers/${server_name}" || true

  for _ in $(seq 1 60); do
    local remaining
    remaining=$(kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$OUTPOST_NAMESPACE" get pod \
      -l "$selector" \
      -o json | jq '.items | length')
    if [[ "$remaining" == "0" ]]; then
      return 0
    fi
    sleep 2
  done

  kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$OUTPOST_NAMESPACE" get pod -l "$selector" -o wide >&2 || true
  die "remote single-user Pod still exists after stop for ${user}/${server_name}"
}

require_remote_home_ownership() {
  local pod_name="$1"
  local owner_mode

  owner_mode=$(kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$OUTPOST_NAMESPACE" exec "$pod_name" -c notebook -- \
    sh -lc 'stat -c "%u:%g %a" /home/jovyan')
  if [[ "$owner_mode" != "1000:100 700" ]]; then
    die "remote notebook home has unexpected ownership/mode: expected='1000:100 700' actual='${owner_mode}'"
  fi
}

require_no_forbidden_control_plane_refs() {
  local pod_name="$1"
  local pod_json="$tmpdir/${pod_name}-pod.json"
  local refs="$tmpdir/${pod_name}-control-plane-refs.txt"

  kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$OUTPOST_NAMESPACE" get pod "$pod_name" -o json >"$pod_json"
  {
    jq -r '
      .spec.containers[]? |
      select(.name == "notebook") |
      "container=" + .name,
      (.env[]? | "env " + (.name // "")),
      (.envFrom[]? | "envFrom " + (tostring)),
      (.volumeMounts[]? | "volumeMount " + (.name // "") + " " + (.mountPath // ""))
    ' "$pod_json"
    jq -r '
      .spec.initContainers[]? |
      "initContainer=" + (.name // ""),
      (.env[]? | "initEnv " + (.name // "")),
      (.envFrom[]? | "initEnvFrom " + (tostring)),
      (.volumeMounts[]? | "initVolumeMount " + (.name // "") + " " + (.mountPath // ""))
    ' "$pod_json"
    jq -r '
      .spec.volumes[]? |
      "volume " + (.name // "") + " secret=" + (.secret.secretName // "") + " configMap=" + (.configMap.name // "")
    ' "$pod_json"
    jq -r '"serviceAccountName " + (.spec.serviceAccountName // ""), "automountServiceAccountToken " + ((.spec.automountServiceAccountToken // "null") | tostring)' "$pod_json"
  } >"$refs"

  if grep -Eiq "$FORBIDDEN_CONTROL_PLANE_REF_REGEX" "$refs"; then
    grep -Ein "$FORBIDDEN_CONTROL_PLANE_REF_REGEX" "$refs" >&2
    die "remote notebook Pod references forbidden control-plane env, secret, configmap, or mount names"
  fi

  if kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$OUTPOST_NAMESPACE" exec "$pod_name" -c notebook -- \
    sh -lc 'test -e /var/run/secrets/kubernetes.io/serviceaccount/token'; then
    die "remote notebook container received a Kubernetes service account token mount"
  fi
}

require_remote_image_storage() {
  local storage_gib
  storage_gib=$(ssh_remote "df -BG --output=size /var/lib/rancher/k3s | awk 'NR==2 {gsub(/G/, \"\", \$1); print \$1}'")
  [[ "$storage_gib" =~ ^[0-9]+$ ]] || die "could not determine remote K3s image storage size"
  if (( storage_gib < MIN_IMAGE_STORAGE_GIB )); then
    ssh_remote "df -h /var/lib/rancher/k3s" >&2 || true
    die "remote K3s image storage is ${storage_gib} GiB; need at least ${MIN_IMAGE_STORAGE_GIB} GiB"
  fi
  info "Remote K3s image storage OK: ${storage_gib} GiB"
}

require_cephfs_monitor_reachable() {
  if [[ -z "$CEPHFS_MONITOR_ENDPOINTS" ]]; then
    info "Skipping CephFS monitor reachability gate; set CEPHFS_MONITOR_ENDPOINTS to require it"
    return 0
  fi

  local endpoint host port
  for endpoint in ${CEPHFS_MONITOR_ENDPOINTS//,/ }; do
    host="${endpoint%:*}"
    port="${endpoint##*:}"
    if [[ -z "$host" || -z "$port" || "$host" == "$port" ]]; then
      die "invalid CephFS monitor endpoint: ${endpoint}"
    fi
    if ssh_remote "timeout 5 bash -lc '</dev/tcp/${host}/${port}'" >/dev/null 2>&1; then
      info "CephFS monitor reachable from remote backend: ${host}:${port}"
      return 0
    fi
  done

  die "no CephFS monitor endpoint was reachable from the remote backend"
}

require_cephfs_home_prereqs() {
  if [[ "$REQUIRE_CEPHFS_HOME" != "1" ]]; then
    info "Skipping CephFS home gate; set REQUIRE_CEPHFS_HOME=1 to require it"
    return 0
  fi
  [[ -n "$HOME_PVC_NAME" ]] || die "HOME_PVC_NAME is required when REQUIRE_CEPHFS_HOME=1"
  require_cephfs_monitor_reachable
  kubectl --kubeconfig "$REMOTE_KUBECONFIG" get csidriver cephfs.csi.ceph.com >/dev/null
  local pvc_phase
  pvc_phase=$(kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$HOME_PVC_NAMESPACE" get pvc "$HOME_PVC_NAME" -o jsonpath='{.status.phase}')
  [[ "$pvc_phase" == "Bound" ]] || die "home PVC ${HOME_PVC_NAMESPACE}/${HOME_PVC_NAME} is not Bound: ${pvc_phase}"
  local unexpected_pvc_count
  unexpected_pvc_count=$(kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$HOME_PVC_NAMESPACE" get pvc -o json | jq --arg allowed "$HOME_PVC_NAME" '[.items[].metadata.name | select(. != $allowed)] | length')
  [[ "$unexpected_pvc_count" == "0" ]] || die "found unexpected PVCs in ${HOME_PVC_NAMESPACE}; dynamic user PVCs are not allowed"
}

ssh_remote() {
  local ssh_host="${FLOATING_IP}"
  local ssh_user="${OPENSTACK_SSH_USER}"
  local ssh_key="${OPENSTACK_PRIVATE_KEY}"
  if [[ "$USE_EXISTING_REMOTE_K3S" == "1" ]]; then
    ssh_host="$EXISTING_REMOTE_SSH_HOST"
    ssh_user="$EXISTING_REMOTE_SSH_USER"
    ssh_key="$EXISTING_REMOTE_SSH_KEY"
  fi
  ssh \
    -i "$ssh_key" \
    -o BatchMode=yes \
    -o ConnectTimeout=10 \
    -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null \
    "${ssh_user}@${ssh_host}" \
    "$@"
}

scp_from_remote() {
  scp \
    -i "$OPENSTACK_PRIVATE_KEY" \
    -o BatchMode=yes \
    -o ConnectTimeout=10 \
    -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null \
    "${OPENSTACK_SSH_USER}@${FLOATING_IP}:$1" \
    "$2"
}

wait_for_ssh() {
  for _ in $(seq 1 90); do
    if ssh_remote true >/dev/null 2>&1; then
      return 0
    fi
    sleep 5
  done
  return 1
}

open_k3s_api_tunnel() {
  local ssh_host="${FLOATING_IP}"
  local ssh_user="${OPENSTACK_SSH_USER}"
  local ssh_key="${OPENSTACK_PRIVATE_KEY}"
  if [[ "$USE_EXISTING_REMOTE_K3S" == "1" ]]; then
    ssh_host="$EXISTING_REMOTE_SSH_HOST"
    ssh_user="$EXISTING_REMOTE_SSH_USER"
    ssh_key="$EXISTING_REMOTE_SSH_KEY"
  fi

  info "Opening SSH tunnel to remote K3s API"
  ssh \
    -i "$ssh_key" \
    -o BatchMode=yes \
    -o ExitOnForwardFailure=yes \
    -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null \
    -N \
    -L "127.0.0.1:${KUBE_LOCAL_PORT}:127.0.0.1:6443" \
    "${ssh_user}@${ssh_host}" &
  kube_tunnel_pid=$!
  sleep 2
  kill -0 "$kube_tunnel_pid" >/dev/null 2>&1 || die "remote K3s API SSH tunnel exited early"
}

rewrite_remote_kubeconfig() {
  sed -i -E \
    -e "s#^([[:space:]]*server:)[[:space:]]*https://[^[:space:]]+#\1 https://127.0.0.1:${KUBE_LOCAL_PORT}#g" \
    "$REMOTE_KUBECONFIG"
  grep -q "server: https://127.0.0.1:${KUBE_LOCAL_PORT}" "$REMOTE_KUBECONFIG" || die "could not rewrite remote kubeconfig API endpoint"
}

wait_for_k3s() {
  local attempts=$(( (K3S_WAIT_TIMEOUT_SECONDS + 4) / 5 ))
  if [[ "$attempts" -lt 1 ]]; then
    attempts=1
  fi

  for _ in $(seq 1 "$attempts"); do
    if kubectl --kubeconfig "$REMOTE_KUBECONFIG" get nodes >/dev/null 2>&1; then
      if kubectl --kubeconfig "$REMOTE_KUBECONFIG" wait --for=condition=Ready node --all --timeout=10s >/dev/null 2>&1; then
        return 0
      fi
    fi
    sleep 5
  done
  return 1
}

openstack_delete_if_present() {
  local kind="$1"
  local name="$2"

  case "$kind" in
    server)
      if openstack server show "$name" >/dev/null 2>&1; then
        openstack server delete --wait "$name" >/dev/null 2>&1 || true
      fi
      ;;
    floating-ip)
      if [[ -n "$name" ]] && openstack floating ip show "$name" >/dev/null 2>&1; then
        openstack floating ip delete "$name" >/dev/null 2>&1 || true
      fi
      ;;
    security-group)
      if openstack security group show "$name" >/dev/null 2>&1; then
        openstack security group delete "$name" >/dev/null 2>&1 || true
      fi
      ;;
    keypair)
      if openstack keypair show "$name" >/dev/null 2>&1; then
        openstack keypair delete "$name" >/dev/null 2>&1 || true
      fi
      ;;
    *)
      die "unknown cleanup kind: ${kind}"
      ;;
  esac
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

for cmd in jq curl ssh ssh-keygen python3; do
  require_cmd "$cmd"
done
if [[ "$USE_EXISTING_REMOTE_K3S" != "1" ]]; then
  for cmd in openstack scp; do
    require_cmd "$cmd"
  done
fi

if [[ "$USE_EXISTING_REMOTE_K3S" == "1" ]]; then
  [[ -n "$EXISTING_REMOTE_KUBECONFIG" ]] || die "EXISTING_REMOTE_KUBECONFIG is required when USE_EXISTING_REMOTE_K3S=1"
  [[ -n "$EXISTING_REMOTE_SSH_HOST" ]] || die "EXISTING_REMOTE_SSH_HOST is required when USE_EXISTING_REMOTE_K3S=1"
  [[ -n "$EXISTING_REMOTE_SSH_KEY" ]] || die "EXISTING_REMOTE_SSH_KEY is required when USE_EXISTING_REMOTE_K3S=1"
  [[ -f "$EXISTING_REMOTE_KUBECONFIG" ]] || die "EXISTING_REMOTE_KUBECONFIG does not exist: ${EXISTING_REMOTE_KUBECONFIG}"
  [[ -f "$EXISTING_REMOTE_SSH_KEY" ]] || die "EXISTING_REMOTE_SSH_KEY does not exist: ${EXISTING_REMOTE_SSH_KEY}"
else
  require_uuid OPENSTACK_IMAGE_ID "$OPENSTACK_IMAGE_ID"
  require_uuid OPENSTACK_NETWORK_ID "$OPENSTACK_NETWORK_ID"
fi

if [[ "$USE_EXISTING_REMOTE_K3S" != "1" && -z "$OPENSTACK_SOURCE_CIDR" ]]; then
  detected_ip="$(curl -fsS https://ifconfig.me)"
  [[ -n "$detected_ip" ]] || die "could not detect public source IP"
  OPENSTACK_SOURCE_CIDR="${detected_ip}/32"
fi

if [[ "$USE_EXISTING_REMOTE_K3S" != "1" && "$OPENSTACK_SOURCE_CIDR" == "0.0.0.0/0" ]]; then
  die "OPENSTACK_SOURCE_CIDR must not be 0.0.0.0/0"
fi

for numeric_var in OPENSTACK_BOOT_VOLUME_SIZE_GIB MIN_IMAGE_STORAGE_GIB MIN_FLAVOR_VCPUS MIN_FLAVOR_RAM_MB; do
  numeric_value="${!numeric_var}"
  [[ "$numeric_value" =~ ^[0-9]+$ ]] || die "${numeric_var} must be an integer, got: ${numeric_value}"
done

SERVER_NAME="${RESOURCE_PREFIX}-${SMOKE_ID}"
SECURITY_GROUP_NAME="${SERVER_NAME}-sg"
KEYPAIR_NAME="${SERVER_NAME}-key"
HUB_CONTEXT="kind-${HUB_CLUSTER_NAME}"
HUB_IMAGE_NAME="${HUB_IMAGE%:*}"
HUB_IMAGE_TAG="${HUB_IMAGE##*:}"
if [[ "$HUB_IMAGE_NAME" == "$HUB_IMAGE_TAG" ]]; then
  die "HUB_IMAGE must include a tag: ${HUB_IMAGE}"
fi

tmpdir="$(mktemp -d)"
OPENSTACK_PRIVATE_KEY="$tmpdir/openstack_id_ed25519"
REMOTE_KUBECONFIG="$tmpdir/k3s.yaml"
FLOATING_IP=""
floating_ip_created=0
server_created=0
security_group_created=0
keypair_created=0
hub_cluster_created=0
hub_pf_pid=""
kube_tunnel_pid=""
reverse_tunnel_pid=""

cleanup() {
  if [[ -n "$hub_pf_pid" ]]; then
    kill "$hub_pf_pid" >/dev/null 2>&1 || true
  fi
  if [[ -n "$kube_tunnel_pid" ]]; then
    kill "$kube_tunnel_pid" >/dev/null 2>&1 || true
  fi
  if [[ -n "$reverse_tunnel_pid" ]]; then
    kill "$reverse_tunnel_pid" >/dev/null 2>&1 || true
  fi

  if [[ "$KEEP_HUB_CLUSTER" != "1" ]]; then
    helm --kube-context "$HUB_CONTEXT" -n "$HUB_NAMESPACE" uninstall "$HUB_RELEASE" >/dev/null 2>&1 || true
    kubectl --context "$HUB_CONTEXT" delete namespace "$HUB_NAMESPACE" --ignore-not-found=true >/dev/null 2>&1 || true
    if [[ "$hub_cluster_created" == "1" ]]; then
      kind delete cluster --name "$HUB_CLUSTER_NAME" >/dev/null 2>&1 || true
    fi
  fi

  if [[ "$USE_EXISTING_REMOTE_K3S" != "1" && "$KEEP_OPENSTACK_RESOURCES" != "1" ]]; then
    if [[ "$server_created" == "1" ]]; then
      openstack_delete_if_present server "$SERVER_NAME"
    fi
    if [[ "$floating_ip_created" == "1" && -n "$FLOATING_IP" ]]; then
      openstack_delete_if_present floating-ip "$FLOATING_IP"
    fi
    if [[ "$security_group_created" == "1" ]]; then
      openstack_delete_if_present security-group "$SECURITY_GROUP_NAME"
    fi
    if [[ "$keypair_created" == "1" ]]; then
      openstack_delete_if_present keypair "$KEYPAIR_NAME"
    fi
  fi

  rm -rf "$tmpdir"
}
trap cleanup EXIT

if [[ "$USE_EXISTING_REMOTE_K3S" != "1" ]]; then
  info "Validating OpenStack image, flavor, network, public network, and quota"
  image_id=$(openstack image show "$OPENSTACK_IMAGE_ID" -f json | jq -r '.id // .ID')
  [[ "$image_id" == "$OPENSTACK_IMAGE_ID" ]] || die "image lookup did not return the pinned image"
  network_id=$(openstack network show "$OPENSTACK_NETWORK_ID" -f json | jq -r '.id // .ID')
  [[ "$network_id" == "$OPENSTACK_NETWORK_ID" ]] || die "network lookup did not return the pinned network"
  openstack network show "$OPENSTACK_PUBLIC_NETWORK" >/dev/null
  flavor_json=$(openstack flavor show "$OPENSTACK_FLAVOR" -f json)
  flavor_vcpus=$(jq -r '.vcpus // .VCPUs // ."VCPUs"' <<<"$flavor_json")
  flavor_ram=$(jq -r '.ram // .RAM' <<<"$flavor_json")
  [[ "$flavor_vcpus" =~ ^[0-9]+$ ]] || die "could not read flavor vCPU count"
  [[ "$flavor_ram" =~ ^[0-9]+$ ]] || die "could not read flavor RAM"
  if (( flavor_vcpus < MIN_FLAVOR_VCPUS )); then
    die "flavor ${OPENSTACK_FLAVOR} has ${flavor_vcpus} vCPU; need at least ${MIN_FLAVOR_VCPUS}"
  fi
  if (( flavor_ram < MIN_FLAVOR_RAM_MB )); then
    die "flavor ${OPENSTACK_FLAVOR} has ${flavor_ram} MiB RAM; need at least ${MIN_FLAVOR_RAM_MB} MiB"
  fi

  limits_json=$(openstack limits show --absolute -f json)
  max_instances=$(json_value_by_name max_total_instances <<<"$limits_json")
  instances_used=$(json_value_by_name total_instances_used <<<"$limits_json")
  max_cores=$(json_value_by_name max_total_cores <<<"$limits_json")
  cores_used=$(json_value_by_name total_cores_used <<<"$limits_json")
  max_ram=$(json_value_by_name max_total_ram_size <<<"$limits_json")
  ram_used=$(json_value_by_name total_ram_used <<<"$limits_json")
  max_volumes=$(json_value_by_name max_total_volumes <<<"$limits_json")
  volumes_used=$(json_value_by_name total_volumes_used <<<"$limits_json")
  max_gigabytes=$(json_value_by_name max_total_volume_gigabytes <<<"$limits_json")
  gigabytes_used=$(json_value_by_name total_gigabytes_used <<<"$limits_json")
  check_limit instances "$max_instances" "$instances_used" 1
  check_limit cores "$max_cores" "$cores_used" "$flavor_vcpus"
  check_limit ram "$max_ram" "$ram_used" "$flavor_ram"
  check_limit volumes "$max_volumes" "$volumes_used" 1
  check_limit volume_gigabytes "$max_gigabytes" "$gigabytes_used" "$OPENSTACK_BOOT_VOLUME_SIZE_GIB"

  info "Preflight OK: image=${OPENSTACK_IMAGE_ID} flavor=${OPENSTACK_FLAVOR} boot_volume=${OPENSTACK_BOOT_VOLUME_SIZE_GIB}GiB network=${OPENSTACK_NETWORK_ID} source=${OPENSTACK_SOURCE_CIDR}"
  if [[ "$PREFLIGHT_ONLY" == "1" ]]; then
    echo "OpenStack K3s smoke preflight PASSED"
    exit 0
  fi

  if [[ "$OPENSTACK_SMOKE_CONFIRM" != "live-openstack-k3s" ]]; then
    die "set OPENSTACK_SMOKE_CONFIRM=live-openstack-k3s to allow live OpenStack mutation"
  fi
else
  require_cmd kubectl
  info "Using existing remote K3s backend ${EXISTING_REMOTE_SSH_HOST}"
  FLOATING_IP="$EXISTING_REMOTE_SSH_HOST"
  cp "$EXISTING_REMOTE_KUBECONFIG" "$REMOTE_KUBECONFIG"
  chmod 600 "$REMOTE_KUBECONFIG"
  rewrite_remote_kubeconfig
  open_k3s_api_tunnel
  REMOTE_NODE_INTERNAL_IP=$(kubectl --kubeconfig "$REMOTE_KUBECONFIG" get node -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}')
  [[ -n "$REMOTE_NODE_INTERNAL_IP" ]] || REMOTE_NODE_INTERNAL_IP="$EXISTING_REMOTE_SSH_HOST"
fi

for cmd in kind docker kubectl helm; do
  require_cmd "$cmd"
done
docker version >/dev/null 2>&1 || die "docker daemon is not reachable"

if [[ "$USE_EXISTING_REMOTE_K3S" != "1" ]]; then
info "Creating temporary OpenStack keypair and security group"
ssh-keygen -q -t ed25519 -N "" -f "$OPENSTACK_PRIVATE_KEY"
chmod 600 "$OPENSTACK_PRIVATE_KEY"
openstack keypair create --public-key "${OPENSTACK_PRIVATE_KEY}.pub" "$KEYPAIR_NAME" >/dev/null
keypair_created=1

openstack security group create \
  --description "Disposable remote Outpost K3s smoke ${SMOKE_ID}" \
  --tag js2-central-hub-broker \
  --tag remote-outpost-smoke \
  "$SECURITY_GROUP_NAME" >/dev/null
security_group_created=1

for port in 22 "$OUTPOST_API_NODE_PORT" "$OUTPOST_SSH_NODE_PORT"; do
  openstack security group rule create \
    --ingress \
    --ethertype IPv4 \
    --protocol tcp \
    --dst-port "$port" \
    --remote-ip "$OPENSTACK_SOURCE_CIDR" \
    --description "remote Outpost smoke ${SMOKE_ID}" \
    "$SECURITY_GROUP_NAME" >/dev/null
done

cat >"$tmpdir/cloud-init.yaml" <<YAML
#cloud-config
package_update: true
packages:
  - ca-certificates
  - curl
write_files:
  - path: /etc/ssh/sshd_config.d/99-js2-outpost-smoke.conf
    permissions: "0644"
    content: |
      AllowTcpForwarding yes
      GatewayPorts clientspecified
runcmd:
  - systemctl restart ssh || systemctl restart sshd
  - curl -sfL https://get.k3s.io | INSTALL_K3S_VERSION='${K3S_VERSION}' sh -s - server --disable=traefik --disable=servicelb --write-kubeconfig-mode=0644
YAML

info "Creating disposable OpenStack VM ${SERVER_NAME}"
openstack server create \
  --wait \
  --flavor "$OPENSTACK_FLAVOR" \
  --block-device "uuid=${OPENSTACK_IMAGE_ID},source_type=image,destination_type=volume,volume_size=${OPENSTACK_BOOT_VOLUME_SIZE_GIB},boot_index=0,delete_on_termination=true" \
  --network "$OPENSTACK_NETWORK_ID" \
  --security-group "$SECURITY_GROUP_NAME" \
  --key-name "$KEYPAIR_NAME" \
  --user-data "$tmpdir/cloud-init.yaml" \
  --description "Disposable remote Outpost K3s smoke ${SMOKE_ID}" \
  --tag js2-central-hub-broker \
  --tag remote-outpost-smoke \
  --property managed-by=js2-central-hub-broker \
  --property session-id="$SMOKE_ID" \
  --property ttl-hours=4 \
  "$SERVER_NAME" >/dev/null
server_created=1

server_status=$(openstack server show "$SERVER_NAME" -f json | jq -r '.status // .Status')
[[ "$server_status" == "ACTIVE" ]] || die "server did not become ACTIVE: ${server_status}"

info "Creating and associating floating IP"
fip_json=$(openstack floating ip create \
  --description "Disposable remote Outpost K3s smoke ${SMOKE_ID}" \
  --tag js2-central-hub-broker \
  --tag remote-outpost-smoke \
  -f json \
  "$OPENSTACK_PUBLIC_NETWORK")
FLOATING_IP=$(jq -r '.floating_ip_address // ."Floating IP Address"' <<<"$fip_json")
[[ -n "$FLOATING_IP" && "$FLOATING_IP" != "null" ]] || die "could not allocate floating IP"
floating_ip_created=1
openstack server add floating ip "$SERVER_NAME" "$FLOATING_IP"

info "Waiting for SSH and cloud-init"
wait_for_ssh || die "SSH did not become reachable on ${FLOATING_IP}"
if ! ssh_remote "sudo cloud-init status --wait"; then
  ssh_remote "sudo tail -200 /var/log/cloud-init-output.log" >&2 || true
  die "cloud-init failed or timed out"
fi

REMOTE_NODE_INTERNAL_IP=$(ssh_remote "hostname -I | awk '{print \$1}'")
[[ -n "$REMOTE_NODE_INTERNAL_IP" ]] || die "could not detect remote node internal IP"

open_k3s_api_tunnel

scp_from_remote /etc/rancher/k3s/k3s.yaml "$REMOTE_KUBECONFIG"
rewrite_remote_kubeconfig
chmod 600 "$REMOTE_KUBECONFIG"

wait_for_k3s || {
  ssh_remote "sudo systemctl status k3s --no-pager" >&2 || true
  ssh_remote "sudo journalctl -u k3s --no-pager -n 200" >&2 || true
  die "remote K3s node did not become Ready"
}
require_remote_image_storage
require_cephfs_home_prereqs

else
  wait_for_k3s || die "existing remote K3s node did not become Ready"
  require_remote_image_storage
  require_cephfs_home_prereqs
fi

kubectl --kubeconfig "$REMOTE_KUBECONFIG" create namespace "$OUTPOST_NAMESPACE" --dry-run=client -o yaml | kubectl --kubeconfig "$REMOTE_KUBECONFIG" apply -f -

PROXY_SECRET_TOKEN="$(hex_token)"
OUTPOST_PRIVATE_KEY_PATH=""

if [[ "$USE_EXISTING_OUTPOST" == "1" ]]; then
  info "Using existing JupyterHub Outpost release"
  [[ -n "$EXISTING_OUTPOST_SSH_KEY" ]] || die "EXISTING_OUTPOST_SSH_KEY is required when USE_EXISTING_OUTPOST=1"
  [[ -r "$EXISTING_OUTPOST_SSH_KEY" ]] || die "EXISTING_OUTPOST_SSH_KEY is not readable: ${EXISTING_OUTPOST_SSH_KEY}"
  OUTPOST_USERNAME="$(kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$OUTPOST_NAMESPACE" get secret "$EXISTING_OUTPOST_AUTH_SECRET" -o jsonpath='{.data.usernames}' | base64 -d)"
  OUTPOST_PASSWORD="$(kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$OUTPOST_NAMESPACE" get secret "$EXISTING_OUTPOST_AUTH_SECRET" -o jsonpath='{.data.passwords}' | base64 -d)"
  [[ -n "$OUTPOST_USERNAME" && -n "$OUTPOST_PASSWORD" ]] || die "could not read Outpost credentials from ${OUTPOST_NAMESPACE}/${EXISTING_OUTPOST_AUTH_SECRET}"
  OUTPOST_BASIC_AUTH="$(b64_basic "$OUTPOST_USERNAME" "$OUTPOST_PASSWORD")"
  OUTPOST_PRIVATE_KEY_PATH="$EXISTING_OUTPOST_SSH_KEY"
else
  info "Deploying JupyterHub Outpost to remote K3s"
  OUTPOST_USERNAME="jupyterhub"
  OUTPOST_PASSWORD="$(hex_token)"
  OUTPOST_BASIC_AUTH="$(b64_basic "$OUTPOST_USERNAME" "$OUTPOST_PASSWORD")"
  OUTPOST_CRYPT_KEY="$(fernet_key)"

  ssh-keygen -q -t ed25519 -N "" -f "$tmpdir/outpost_id_ed25519"
  SSH_PUBLIC_KEY="$(tr -d '\n' <"$tmpdir/outpost_id_ed25519.pub")"
  OUTPOST_PRIVATE_KEY_PATH="$tmpdir/outpost_id_ed25519"

  kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$OUTPOST_NAMESPACE" create secret generic outpost-cryptkey \
    --from-literal=secret_key="$OUTPOST_CRYPT_KEY" \
    --dry-run=client -o yaml | kubectl --kubeconfig "$REMOTE_KUBECONFIG" apply -f -

  kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$OUTPOST_NAMESPACE" create secret generic outpost-users \
    --from-literal=usernames="$OUTPOST_USERNAME" \
    --from-literal=passwords="$OUTPOST_PASSWORD" \
    --dry-run=client -o yaml | kubectl --kubeconfig "$REMOTE_KUBECONFIG" apply -f -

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
  if "${REQUIRE_CEPHFS_HOME}" == "1":
      c.KubeSpawner.volumes = [{
          "name": "home",
          "persistentVolumeClaim": {"claimName": "${HOME_PVC_NAME}"},
      }]
      c.KubeSpawner.volume_mounts = [{
          "name": "home",
          "mountPath": "/home/jovyan",
          "subPath": "{safe_username}",
      }]
      c.KubeSpawner.init_containers = [{
          "name": "home-permissions",
          "image": os.environ["NOTEBOOK_IMAGE"],
          "imagePullPolicy": "IfNotPresent",
          "command": [
              "sh",
              "-lc",
              "chown -R 1000:100 /home/jovyan && chmod 700 /home/jovyan",
          ],
          "securityContext": {
              "runAsUser": 0,
              "runAsGroup": 0,
          },
          "volumeMounts": [{
              "name": "home",
              "mountPath": "/home/jovyan",
              "subPath": "{safe_username}",
          }],
      }]
  c.KubeSpawner.extra_labels = {
      "js2.jetstream-cloud.org/remote-outpost-smoke": "true",
      "js2.jetstream-cloud.org/smoke-id": "${SMOKE_ID}",
  }
YAML

  helm repo add jupyter-jsc https://kaas.pages.jsc.fz-juelich.de/helm-charts/ >/dev/null 2>&1 || true
  helm repo update jupyter-jsc >/dev/null
  helm upgrade --install "$OUTPOST_RELEASE" jupyter-jsc/jupyterhub-outpost \
    --kubeconfig "$REMOTE_KUBECONFIG" \
    --namespace "$OUTPOST_NAMESPACE" \
    --version "$OUTPOST_CHART_VERSION" \
    --values "$tmpdir/outpost.values.yaml" \
    --wait --timeout 15m
fi

OUTPOST_DEPLOYMENT_NAME="$(outpost_deployment_name)"
[[ -n "$OUTPOST_DEPLOYMENT_NAME" ]] || die "could not find Outpost deployment for release ${OUTPOST_RELEASE}"
kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$OUTPOST_NAMESPACE" rollout status "deploy/${OUTPOST_DEPLOYMENT_NAME}" --timeout=5m

REMOTE_OUTPOST_URL="${EXISTING_OUTPOST_URL:-http://${FLOATING_IP}:${OUTPOST_API_NODE_PORT}/services/}"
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

info "Creating local central Hub Kind cluster"
if cluster_exists "$HUB_CLUSTER_NAME" && [[ "$RECREATE_HUB_CLUSTER" == "1" ]]; then
  kind delete cluster --name "$HUB_CLUSTER_NAME"
fi

if ! cluster_exists "$HUB_CLUSTER_NAME"; then
  kind_args=(create cluster --name "$HUB_CLUSTER_NAME" --wait 5m)
  if [[ -n "$KIND_NODE_IMAGE" ]]; then
    kind_args+=(--image "$KIND_NODE_IMAGE")
  fi
  kind "${kind_args[@]}"
  hub_cluster_created=1
fi

HUB_NODE_IP="$(node_ip "$HUB_CLUSTER_NAME")"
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

if [[ "$PRELOAD_HUB_IMAGE" == "1" ]]; then
  kind load docker-image "$HUB_IMAGE" --name "$HUB_CLUSTER_NAME"
fi

kubectl --context "$HUB_CONTEXT" create namespace "$HUB_NAMESPACE" --dry-run=client -o yaml | kubectl --context "$HUB_CONTEXT" apply -f -

kubectl --context "$HUB_CONTEXT" -n "$HUB_NAMESPACE" create secret generic remote-outpost-auth \
  --from-literal=basic="$OUTPOST_BASIC_AUTH" \
  --dry-run=client -o yaml | kubectl --context "$HUB_CONTEXT" apply -f -

kubectl --context "$HUB_CONTEXT" -n "$HUB_NAMESPACE" create secret generic remote-outpost-ssh \
  --from-file=id_ed25519="$OUTPOST_PRIVATE_KEY_PATH" \
  --dry-run=client -o yaml | kubectl --context "$HUB_CONTEXT" apply -f -

HUB_PUBLIC_API_URL="http://${REMOTE_NODE_INTERNAL_IP}:${REVERSE_TUNNEL_REMOTE_PORT}/hub/api"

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
    openstack-smoke:
      admin: true
      apiToken: "${HUB_API_TOKEN}"
  extraEnv:
    REMOTE_OUTPOST_URL: "${REMOTE_OUTPOST_URL}"
    REMOTE_OUTPOST_NODE: "${FLOATING_IP}"
    REMOTE_OUTPOST_SSH_PORT: "${OUTPOST_SSH_NODE_PORT}"
    HUB_PUBLIC_API_URL: "${HUB_PUBLIC_API_URL}"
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
    20-remote-outpost-openstack-smoke: |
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

info "Opening reverse SSH tunnel from remote backend to local Hub NodePort"
REMOTE_SSH_USER="$OPENSTACK_SSH_USER"
REMOTE_SSH_KEY="$OPENSTACK_PRIVATE_KEY"
if [[ "$USE_EXISTING_REMOTE_K3S" == "1" ]]; then
  REMOTE_SSH_USER="$EXISTING_REMOTE_SSH_USER"
  REMOTE_SSH_KEY="$EXISTING_REMOTE_SSH_KEY"
fi
ssh \
  -i "$REMOTE_SSH_KEY" \
  -o BatchMode=yes \
  -o ExitOnForwardFailure=yes \
  -o StrictHostKeyChecking=no \
  -o UserKnownHostsFile=/dev/null \
  -N \
  -R "0.0.0.0:${REVERSE_TUNNEL_REMOTE_PORT}:${HUB_NODE_IP}:${HUB_PROXY_NODE_PORT}" \
  "${REMOTE_SSH_USER}@${FLOATING_IP}" &
reverse_tunnel_pid=$!
sleep 2

ssh_remote "curl -fsS http://127.0.0.1:${REVERSE_TUNNEL_REMOTE_PORT}/hub/health" >/dev/null

kubectl --context "$HUB_CONTEXT" -n "$HUB_NAMESPACE" port-forward svc/proxy-public "${LOCAL_PORT}:80" >"$tmpdir/hub-port-forward.log" 2>&1 &
hub_pf_pid=$!
HUB_LOCAL_URL="http://127.0.0.1:${LOCAL_PORT}"

wait_for_hub_health "${HUB_LOCAL_URL}/hub/health" "$tmpdir/hub-port-forward.log" || die "Hub health endpoint did not become ready"

create_hub_user "$SMOKE_USER"
if [[ "$EXPECT_SPAWN_FAILURE" == "1" ]]; then
  spawn_hub_server_expect_failure "$SMOKE_USER" "$SMOKE_SERVER_NAME"
  echo "OpenStack K3s smoke PASSED (expected spawn failure)"
  echo "OpenStack server: ${SERVER_NAME}"
  echo "Floating IP: ${FLOATING_IP}"
  echo "Remote K3s node: ${REMOTE_NODE_INTERNAL_IP}"
  echo "Denied image: ${NOTEBOOK_IMAGE}"
  echo "Cleanup: KEEP_OPENSTACK_RESOURCES=${KEEP_OPENSTACK_RESOURCES} KEEP_HUB_CLUSTER=${KEEP_HUB_CLUSTER}"
  exit 0
fi
spawn_hub_server "$SMOKE_USER" "$SMOKE_SERVER_NAME"

USER_POD_SELECTOR="hub.jupyter.org/username=${SMOKE_USER},hub.jupyter.org/servername=${SMOKE_SERVER_NAME}"

remote_pod_name=$(remote_user_pod_name "$SMOKE_USER" "$SMOKE_SERVER_NAME")
[[ -n "$remote_pod_name" ]] || die "remote single-user Pod not found in remote K3s namespace"

kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$OUTPOST_NAMESPACE" wait --for=condition=Ready "pod/${remote_pod_name}" --timeout=300s

hub_user_pod_count=$(kubectl --context "$HUB_CONTEXT" -n "$HUB_NAMESPACE" get pod \
  -l "$USER_POD_SELECTOR" \
  -o json | jq '.items | length')
if [[ "$hub_user_pod_count" != "0" ]]; then
  kubectl --context "$HUB_CONTEXT" -n "$HUB_NAMESPACE" get pod -l "$USER_POD_SELECTOR" -o wide >&2 || true
  die "single-user Pod exists in Hub cluster; expected only remote K3s"
fi

actual_image=$(kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$OUTPOST_NAMESPACE" get pod "$remote_pod_name" \
  -o jsonpath='{.spec.containers[?(@.name=="notebook")].image}')
if [[ "$actual_image" != "$NOTEBOOK_IMAGE" ]]; then
  die "remote Pod used unexpected image: expected=${NOTEBOOK_IMAGE} actual=${actual_image}"
fi

notebook_env=$(kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$OUTPOST_NAMESPACE" exec "$remote_pod_name" -c notebook -- env)
if printf '%s\n' "$notebook_env" | grep -E "$FORBIDDEN_CONTROL_PLANE_REF_REGEX" >/dev/null; then
  printf '%s\n' "$notebook_env" | grep -E "$FORBIDDEN_CONTROL_PLANE_REF_REGEX" >&2
  die "remote notebook received forbidden control-plane environment variables"
fi
require_no_forbidden_control_plane_refs "$remote_pod_name"

if [[ "$REQUIRE_CEPHFS_HOME" == "1" ]]; then
  marker=".js2-home-persistence-${SMOKE_ID}"
  isolation_marker=".js2-isolation-${SMOKE_ID}"

  require_remote_home_ownership "$remote_pod_name"
  kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$OUTPOST_NAMESPACE" exec "$remote_pod_name" -c notebook -- \
    sh -lc "echo persistence-ok > /home/jovyan/${marker}"

  stop_hub_server "$SMOKE_USER" "$SMOKE_SERVER_NAME"
  spawn_hub_server "$SMOKE_USER" "$SMOKE_SERVER_NAME"
  remote_pod_name=$(remote_user_pod_name "$SMOKE_USER" "$SMOKE_SERVER_NAME")
  [[ -n "$remote_pod_name" ]] || die "remote single-user Pod not found after restart"
  kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$OUTPOST_NAMESPACE" wait --for=condition=Ready "pod/${remote_pod_name}" --timeout=300s
  require_remote_home_ownership "$remote_pod_name"
  kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$OUTPOST_NAMESPACE" exec "$remote_pod_name" -c notebook -- \
    sh -lc "test -f /home/jovyan/${marker}"

  create_hub_user "$SMOKE_OTHER_USER"
  spawn_hub_server "$SMOKE_OTHER_USER" "$SMOKE_SERVER_NAME"
  other_pod_name=$(remote_user_pod_name "$SMOKE_OTHER_USER" "$SMOKE_SERVER_NAME")
  [[ -n "$other_pod_name" ]] || die "second remote single-user Pod not found"
  kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$OUTPOST_NAMESPACE" wait --for=condition=Ready "pod/${other_pod_name}" --timeout=300s
  require_remote_home_ownership "$other_pod_name"
  kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$OUTPOST_NAMESPACE" exec "$other_pod_name" -c notebook -- \
    sh -lc "echo isolation-ok > /home/jovyan/${isolation_marker}"
  if kubectl --kubeconfig "$REMOTE_KUBECONFIG" -n "$OUTPOST_NAMESPACE" exec "$remote_pod_name" -c notebook -- \
    sh -lc "test -e /home/jovyan/${isolation_marker}"; then
    die "two-user isolation failed: first user can see second user's home marker"
  fi
  stop_hub_server "$SMOKE_OTHER_USER" "$SMOKE_SERVER_NAME"
fi

stop_hub_server "$SMOKE_USER" "$SMOKE_SERVER_NAME"

echo "OpenStack K3s smoke PASSED"
echo "OpenStack server: ${SERVER_NAME}"
echo "Floating IP: ${FLOATING_IP}"
echo "Remote K3s node: ${REMOTE_NODE_INTERNAL_IP}"
echo "Remote Pod: ${remote_pod_name}"
echo "Remote Pod image: ${NOTEBOOK_IMAGE}"
echo "Cleanup: KEEP_OPENSTACK_RESOURCES=${KEEP_OPENSTACK_RESOURCES} KEEP_HUB_CLUSTER=${KEEP_HUB_CLUSTER}"
