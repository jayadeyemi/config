#!/usr/bin/env bash
set -euo pipefail

APP_NAMESPACE="${APP_NAMESPACE:-argocd}"
ROOT_APP="${ROOT_APP:-hub-apps}"
STAGING_APP="${STAGING_APP:-soc260005-staging}"
HUB_NAMESPACE="${HUB_NAMESPACE:-jhub-staging}"
HUB_HOST="${HUB_HOST:-staging.soc260005.projects.jetstream-cloud.org}"

require_cmd() {
  if ! command -v "$1" >/dev/null 2>&1; then
    echo "ERROR: missing command: $1" >&2
    exit 1
  fi
}

require_cmd kubectl
require_cmd curl

if ! kubectl version --request-timeout=10s >/dev/null 2>&1; then
  echo "ERROR: kubectl cannot reach the cluster. Set KUBECONFIG first." >&2
  exit 1
fi

app_status() {
  kubectl get app -n "$APP_NAMESPACE" "$1" -o jsonpath='{.status.sync.status}:{.status.health.status}'
}

echo "[1/5] Argo applications"
root_status=$(app_status "$ROOT_APP")
staging_status=$(app_status "$STAGING_APP")
echo "  $ROOT_APP: $root_status"
echo "  $STAGING_APP: $staging_status"
if [[ "$root_status" != "Synced:Healthy" ]]; then
  echo "ERROR: $ROOT_APP is not Synced/Healthy" >&2
  exit 1
fi
if [[ "$staging_status" != "Synced:Healthy" ]]; then
  echo "ERROR: $STAGING_APP is not Synced/Healthy" >&2
  exit 1
fi

echo "[2/5] Core deployments"
for dep in autohttps hub proxy user-scheduler; do
  desired=$(kubectl -n "$HUB_NAMESPACE" get deploy "$dep" -o jsonpath='{.status.replicas}')
  ready=$(kubectl -n "$HUB_NAMESPACE" get deploy "$dep" -o jsonpath='{.status.readyReplicas}')
  desired=${desired:-0}
  ready=${ready:-0}
  echo "  deploy/$dep ready=$ready desired=$desired"
  if [[ "$desired" -lt 1 || "$ready" -lt 1 ]]; then
    echo "ERROR: deploy/$dep is not ready" >&2
    exit 1
  fi
done

stateful_ready=$(kubectl -n "$HUB_NAMESPACE" get statefulset user-placeholder -o jsonpath='{.status.readyReplicas}')
stateful_ready=${stateful_ready:-0}
echo "  statefulset/user-placeholder ready=$stateful_ready"
if [[ "$stateful_ready" -lt 1 ]]; then
  echo "ERROR: statefulset/user-placeholder is not ready" >&2
  exit 1
fi

echo "[3/5] Hub namespace pods"
kubectl get pods -n "$HUB_NAMESPACE" -o wide

echo "[4/5] LoadBalancer + DNS"
lb_ip=$(kubectl get svc -n "$HUB_NAMESPACE" proxy-public -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
if [[ -z "$lb_ip" ]]; then
  echo "ERROR: proxy-public has no external IP" >&2
  exit 1
fi
echo "  proxy-public external IP: $lb_ip"
if command -v dig >/dev/null 2>&1; then
  dns_ip=$(dig +short "$HUB_HOST" | tail -n1 || true)
  echo "  DNS ($HUB_HOST): ${dns_ip:-<empty>}"
fi

echo "[5/5] HTTPS /hub/"
http_code=$(curl -k -sS -o /dev/null -w '%{http_code}' \
  --connect-timeout 20 --max-time 30 \
  --resolve "$HUB_HOST:443:$lb_ip" \
  "https://$HUB_HOST/hub/")
echo "  HTTP status: $http_code"
case "$http_code" in
  200|302|303|405) ;;
  *)
    echo "ERROR: unexpected HTTPS status code: $http_code" >&2
    exit 1
    ;;
esac

echo "Smoke test PASSED"
