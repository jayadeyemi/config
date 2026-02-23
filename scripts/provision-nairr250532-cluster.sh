#!/usr/bin/env bash
set -euo pipefail

CLUSTER_NAME="${CLUSTER_NAME:-nairr250532-jhub}"
CLUSTER_TEMPLATE="${CLUSTER_TEMPLATE:-kubernetes-1-33-jammy}"
KEYPAIR_NAME="${KEYPAIR_NAME:-user-at-projects}"
NETWORK_NAME="${NETWORK_NAME:-auto_allocated_network}"
MASTER_FLAVOR="${MASTER_FLAVOR:-m3.quad}"
WORKER_FLAVOR="${WORKER_FLAVOR:-m3.quad}"
MASTER_COUNT="${MASTER_COUNT:-3}"
WORKER_COUNT="${WORKER_COUNT:-1}"
WAIT_TIMEOUT_SEC="${WAIT_TIMEOUT_SEC:-5400}"
POLL_SEC="${POLL_SEC:-20}"

USER_CPU_FLAVOR="${USER_CPU_FLAVOR:-m3.quad}"
USER_GPU_FLAVOR="${USER_GPU_FLAVOR:-g3.xl}"
CREATE_USER_GPU_2="${CREATE_USER_GPU_2:-false}"

OPENRC_FILE="${OPENRC_FILE:-$HOME/.config/openstack/app-cred-nairr250532-openrc.sh}"

log() {
  printf '[%s] %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$*"
}

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "ERROR: missing command: $1" >&2
    exit 1
  fi
}

require_cmd openstack
require_cmd kubectl
require_cmd rg
require_cmd timeout

if [[ -f "$OPENRC_FILE" ]]; then
  # shellcheck disable=SC1090
  source "$OPENRC_FILE"
fi

if [[ -z "${OS_AUTH_URL:-}" ]]; then
  echo "ERROR: OpenStack credentials not loaded. Set OPENRC_FILE or source creds first." >&2
  exit 1
fi

status_of_cluster() {
  openstack coe cluster show "$CLUSTER_NAME" -f value -c status 2>/dev/null || true
}

show_nodegroups() {
  openstack coe nodegroup list "$CLUSTER_NAME" -f value -c name -c status 2>/dev/null || true
}

wait_cluster_not_updating() {
  local start now status
  start=$(date +%s)
  while true; do
    status=$(status_of_cluster)
    if [[ -z "$status" ]]; then
      echo "ERROR: cluster '$CLUSTER_NAME' not found while waiting." >&2
      exit 1
    fi

    case "$status" in
      CREATE_IN_PROGRESS|UPDATE_IN_PROGRESS|DELETE_IN_PROGRESS)
        ;;
      CREATE_FAILED|UPDATE_FAILED|DELETE_FAILED)
        echo "ERROR: cluster is in failed status: $status" >&2
        openstack coe cluster show "$CLUSTER_NAME" -f value -c status -c status_reason || true
        exit 1
        ;;
      *)
        return 0
        ;;
    esac

    now=$(date +%s)
    if (( now - start > WAIT_TIMEOUT_SEC )); then
      echo "ERROR: timed out waiting for cluster to leave in-progress state." >&2
      exit 1
    fi
    sleep "$POLL_SEC"
  done
}

wait_kubeconfig_ready() {
  local start now tmp
  start=$(date +%s)
  while true; do
    tmp=$(mktemp -d)
    # cluster config may block while Magnum/CAPI is still converging
    if timeout 20s openstack coe cluster config --dir "$tmp" "$CLUSTER_NAME" >/dev/null 2>&1; then
      if timeout 20s env KUBECONFIG="$tmp/config" kubectl get nodes >/dev/null 2>&1; then
        echo "$tmp"
        return 0
      fi
    fi
    rm -rf "$tmp"

    now=$(date +%s)
    if (( now - start > WAIT_TIMEOUT_SEC )); then
      echo "ERROR: timed out waiting for kubeconfig/API readiness." >&2
      exit 1
    fi
    sleep "$POLL_SEC"
  done
}

ensure_calico() {
  local kubeconfig="$1"
  if ! KUBECONFIG="$kubeconfig" kubectl get ds -n calico-system calico-node >/dev/null 2>&1 \
    && ! KUBECONFIG="$kubeconfig" kubectl get ds -n kube-system calico-node >/dev/null 2>&1; then
    log "Calico not found; applying Calico manifest."
    KUBECONFIG="$kubeconfig" kubectl apply -f \
      https://raw.githubusercontent.com/projectcalico/calico/v3.29.2/manifests/calico.yaml
  fi

  # Wait briefly for CNI daemonset rollout on available nodes.
  if KUBECONFIG="$kubeconfig" kubectl get ds -n calico-system calico-node >/dev/null 2>&1; then
    KUBECONFIG="$kubeconfig" kubectl rollout status ds/calico-node -n calico-system --timeout=300s || true
  else
    KUBECONFIG="$kubeconfig" kubectl rollout status ds/calico-node -n kube-system --timeout=300s || true
  fi
}

nodegroup_status() {
  local ng="$1"
  openstack coe nodegroup show "$CLUSTER_NAME" "$ng" -f value -c status 2>/dev/null || true
}

wait_nodegroup_terminal() {
  local ng="$1"
  local start now status
  start=$(date +%s)
  while true; do
    status=$(nodegroup_status "$ng")
    if [[ -z "$status" ]]; then
      return 0
    fi

    case "$status" in
      CREATE_IN_PROGRESS|UPDATE_IN_PROGRESS|DELETE_IN_PROGRESS)
        ;;
      CREATE_FAILED|UPDATE_FAILED|DELETE_FAILED)
        echo "ERROR: nodegroup '$ng' failed: $status" >&2
        openstack coe nodegroup show "$CLUSTER_NAME" "$ng" -f value -c status -c status_reason || true
        exit 1
        ;;
      *)
        return 0
        ;;
    esac

    now=$(date +%s)
    if (( now - start > WAIT_TIMEOUT_SEC )); then
      echo "ERROR: timed out waiting for nodegroup '$ng'." >&2
      exit 1
    fi
    sleep "$POLL_SEC"
  done
}

reconcile_nodegroup() {
  local ng="$1"
  local flavor="$2"
  local count="$3"
  local min="$4"
  local max="$5"
  local status

  status=$(nodegroup_status "$ng")
  if [[ -n "$status" ]]; then
    case "$status" in
      CREATE_IN_PROGRESS|UPDATE_IN_PROGRESS|DELETE_IN_PROGRESS)
        log "nodegroup '$ng' is $status; waiting."
        wait_nodegroup_terminal "$ng"
        status=$(nodegroup_status "$ng")
        ;;
    esac
  fi

  if [[ -n "$status" ]]; then
    case "$status" in
      CREATE_FAILED|UPDATE_FAILED|DELETE_FAILED)
        log "nodegroup '$ng' failed previously; deleting."
        openstack coe nodegroup delete "$CLUSTER_NAME" "$ng"
        wait_nodegroup_terminal "$ng"
        ;;
      CREATE_COMPLETE|UPDATE_COMPLETE)
        log "nodegroup '$ng' already ready; skipping."
        return 0
        ;;
      *)
        # Unknown terminal status: recreate to converge.
        log "nodegroup '$ng' in status '$status'; recreating."
        openstack coe nodegroup delete "$CLUSTER_NAME" "$ng"
        wait_nodegroup_terminal "$ng"
        ;;
    esac
  fi

  log "creating nodegroup '$ng' (flavor=$flavor, count=$count)."
  openstack coe nodegroup create "$CLUSTER_NAME" "$ng" \
    --node-count "$count" \
    --min-nodes "$min" \
    --max-nodes "$max" \
    --flavor "$flavor" \
    --role worker \
    --labels auto_scaling_enabled=true,boot_volume_size=200 \
    --merge-labels >/dev/null

  wait_nodegroup_terminal "$ng"
}

log "checking prerequisites"
openstack keypair show "$KEYPAIR_NAME" >/dev/null
openstack network show "$NETWORK_NAME" >/dev/null
openstack coe cluster template show "$CLUSTER_TEMPLATE" >/dev/null

if ! openstack coe cluster show "$CLUSTER_NAME" >/dev/null 2>&1; then
  log "creating cluster '$CLUSTER_NAME'"
  openstack coe cluster create \
    --cluster-template "$CLUSTER_TEMPLATE" \
    --keypair "$KEYPAIR_NAME" \
    --master-flavor "$MASTER_FLAVOR" \
    --flavor "$WORKER_FLAVOR" \
    --master-count "$MASTER_COUNT" \
    --node-count "$WORKER_COUNT" \
    --labels "auto_scaling_enabled=true,min_node_count=1,max_node_count=3,kube_dashboard_enabled=false,monitoring_enabled=false" \
    "$CLUSTER_NAME"
else
  log "cluster '$CLUSTER_NAME' already exists"
fi

log "waiting for cluster API/kubeconfig"
tmpdir="$(wait_kubeconfig_ready)"
trap 'rm -rf "$tmpdir"' EXIT
KUBECONFIG="$tmpdir/config" kubectl get nodes -o wide || true

ensure_calico "$tmpdir/config"

log "waiting for Magnum to settle before nodegroup updates"
wait_cluster_not_updating

log "reconciling nodegroups sequentially"
reconcile_nodegroup "user-cpu" "$USER_CPU_FLAVOR" 1 1 5
reconcile_nodegroup "user-gpu-1" "$USER_GPU_FLAVOR" 1 1 5
if [[ "$CREATE_USER_GPU_2" == "true" ]]; then
  reconcile_nodegroup "user-gpu-2" "$USER_GPU_FLAVOR" 1 1 5
fi

log "final status"
openstack coe cluster show "$CLUSTER_NAME" -f value -c status -c health_status || true
openstack coe nodegroup list "$CLUSTER_NAME" -f table || true
KUBECONFIG="$tmpdir/config" kubectl get nodes -o wide || true

log "done"
