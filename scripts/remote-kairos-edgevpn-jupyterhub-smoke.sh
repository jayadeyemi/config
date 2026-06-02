#!/usr/bin/env bash
set -euo pipefail

OPENSTACK_SMOKE_CONFIRM="${OPENSTACK_SMOKE_CONFIRM:-}"
PREFLIGHT_ONLY="${PREFLIGHT_ONLY:-0}"
RESOURCE_PREFIX="${RESOURCE_PREFIX:-js2-kairos-edgevpn}"
SMOKE_ID="${SMOKE_ID:-$(date -u +%Y%m%d%H%M%S)}"

CCR_OPENRC="${CCR_OPENRC:-$HOME/.config/openstack/app-cred-codex-ccr190024-openrc.sh}"
TRA_OPENRC="${TRA_OPENRC:-$HOME/.config/openstack/app-cred-codex-tra230023-openrc.sh}"
CCR_PROJECT_NAME="${CCR_PROJECT_NAME:-CCR190024}"
TRA_PROJECT_NAME="${TRA_PROJECT_NAME:-TRA230023}"
OPENSTACK_IMAGE_NAME="${OPENSTACK_IMAGE_NAME:-Featured-Minimal-Ubuntu24}"
OPENSTACK_FLAVOR="${OPENSTACK_FLAVOR:-m3.small}"
OPENSTACK_NETWORK_NAME="${OPENSTACK_NETWORK_NAME:-auto_allocated_network}"
KAIROS_VOLUME_SIZE_GB="${KAIROS_VOLUME_SIZE_GB:-30}"

KAIROS_IMAGE="${KAIROS_IMAGE:-quay.io/kairos/hadron:v0.2.0-standard-amd64-generic-v4.1.0-k3s-v1.34.7-k3s1}"
EDGEVPN_IMAGE="${EDGEVPN_IMAGE:-$KAIROS_IMAGE}"
EDGEVPN_COMMAND="${EDGEVPN_COMMAND:-edgevpn}"
EDGEVPN_OPERATOR_ADDRESS="${EDGEVPN_OPERATOR_ADDRESS:-10.245.0.10/24}"
CCR_EDGEVPN_ADDRESS="${CCR_EDGEVPN_ADDRESS:-10.245.0.11/24}"
TRA_EDGEVPN_ADDRESS="${TRA_EDGEVPN_ADDRESS:-10.245.0.12/24}"
EDGEVPN_INTERFACE="${EDGEVPN_INTERFACE:-js2ev${SMOKE_ID:8:6}}"
EDGEVPN_API_PORT="${EDGEVPN_API_PORT:-18080}"
EDGEVPN_CONTAINER_NAME="${EDGEVPN_CONTAINER_NAME:-${RESOURCE_PREFIX}-${SMOKE_ID}-edgevpn}"
KAIROS_INSTALL_TIMEOUT_SECONDS="${KAIROS_INSTALL_TIMEOUT_SECONDS:-3600}"
EDGEVPN_SSH_TIMEOUT_SECONDS="${EDGEVPN_SSH_TIMEOUT_SECONDS:-1800}"
K3S_WAIT_TIMEOUT_SECONDS="${K3S_WAIT_TIMEOUT_SECONDS:-900}"

JUPYTERHUB_NAMESPACE="${JUPYTERHUB_NAMESPACE:-jhub-smoke}"
JUPYTERHUB_RELEASE="${JUPYTERHUB_RELEASE:-kairos-edgevpn-smoke}"
JUPYTERHUB_CHART_VERSION="${JUPYTERHUB_CHART_VERSION:-4.3.5}"
JUPYTERHUB_NODE_PORT="${JUPYTERHUB_NODE_PORT:-30080}"
NOTEBOOK_IMAGE="${NOTEBOOK_IMAGE:-quay.io/jupyter/minimal-notebook:python-3.13.12}"
SMOKE_USER="${SMOKE_USER:-remote-kairos-user}"
SMOKE_SERVER_NAME="${SMOKE_SERVER_NAME:-remote}"
DUMMY_PASSWORD="${DUMMY_PASSWORD:-local-dev}"
SPAWN_READY_TIMEOUT_SECONDS="${SPAWN_READY_TIMEOUT_SECONDS:-900}"

KEEP_CCR_RESOURCES="${KEEP_CCR_RESOURCES:-0}"
KEEP_TRA_RESOURCES="${KEEP_TRA_RESOURCES:-0}"
RUN_JUPYTERHUB_SMOKE="${RUN_JUPYTERHUB_SMOKE:-1}"

usage() {
  cat <<'USAGE'
Usage:
  OPENSTACK_SMOKE_CONFIRM=live-kairos-edgevpn \
    scripts/remote-kairos-edgevpn-jupyterhub-smoke.sh

Purpose:
  Create two private-only OpenStack Ubuntu Minimal VMs, convert both to Kairos
  with direct single-node K3s and a manual static-address EdgeVPN service,
  verify EdgeVPN-only access, then run a simple JupyterHub browser-path and
  kernel-WebSocket smoke on the TRA230023 node.

Safety:
  - Requires OPENSTACK_SMOKE_CONFIRM=live-kairos-edgevpn for live mutation.
  - Uses CCR190024 for the fixture-side VM and TRA230023 for the ephemeral VM.
  - Creates no floating IPs.
  - Creates temporary keypairs, security groups, installer VMs, boot volumes,
    and final Kairos VMs.
  - Cleans both projects by default.
  - Stores the EdgeVPN token only in runtime temp files and OpenStack user-data.

Environment:
  PREFLIGHT_ONLY=1               Read-only validation, no mutation.
  KEEP_CCR_RESOURCES=1           Keep CCR190024 VM/keypair/security group.
  KEEP_TRA_RESOURCES=1           Keep TRA230023 VM/keypair/security group.
  RUN_JUPYTERHUB_SMOKE=0         Stop after Kairos/K3s/EdgeVPN validation.
  KAIROS_VOLUME_SIZE_GB=30       Cinder boot volume size for each Kairos node.
  KAIROS_IMAGE                   Kairos standard K3s OCI image.
  EDGEVPN_IMAGE                  EdgeVPN OCI image for token and operator node.
                                 Defaults to KAIROS_IMAGE for version match.
  EDGEVPN_COMMAND                EdgeVPN command in EDGEVPN_IMAGE. Default: edgevpn.
  CCR_EDGEVPN_ADDRESS            Static CCR VPN address. Default: 10.245.0.11/24.
  TRA_EDGEVPN_ADDRESS            Static TRA VPN address. Default: 10.245.0.12/24.
  EDGEVPN_INTERFACE              Local and remote VPN interface name.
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

run_os() {
  local openrc="$1"
  shift
  (
    set +x
    # shellcheck disable=SC1090
    source "$openrc"
    openstack "$@"
  )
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

hex_token() {
  python3 -c 'import secrets; print(secrets.token_hex(32))'
}

project_id() {
  local openrc="$1"
  run_os "$openrc" token issue -f value -c project_id
}

project_name() {
  local openrc="$1"
  local pid="$2"
  run_os "$openrc" project show "$pid" -f value -c name
}

image_id() {
  local openrc="$1"
  run_os "$openrc" image show "$OPENSTACK_IMAGE_NAME" -f json | jq -r '.id // .ID'
}

network_id() {
  local openrc="$1"
  run_os "$openrc" network show "$OPENSTACK_NETWORK_NAME" -f json | jq -r '.id // .ID'
}

flavor_json() {
  local openrc="$1"
  run_os "$openrc" flavor show "$OPENSTACK_FLAVOR" -f json
}

preflight_project() {
  local label="$1"
  local openrc="$2"
  local expected_name="$3"
  local pid pname iid nid fjson vcpus ram limits_json max_instances instances_used max_cores cores_used max_ram ram_used max_volumes volumes_used max_gb gb_used

  [[ -f "$openrc" ]] || die "${label} OpenRC not found: ${openrc}"

  pid="$(project_id "$openrc")"
  pname="$(project_name "$openrc" "$pid")"
  if [[ "$pname" != "$expected_name" ]]; then
    die "${label} OpenRC scoped to unexpected project: expected=${expected_name} actual=${pname} id=${pid}"
  fi

  iid="$(image_id "$openrc")"
  [[ -n "$iid" && "$iid" != "null" ]] || die "${label} image not found: ${OPENSTACK_IMAGE_NAME}"
  nid="$(network_id "$openrc")"
  [[ -n "$nid" && "$nid" != "null" ]] || die "${label} network not found: ${OPENSTACK_NETWORK_NAME}"

  fjson="$(flavor_json "$openrc")"
  vcpus="$(jq -r '.vcpus // .VCPUs // ."VCPUs"' <<<"$fjson")"
  ram="$(jq -r '.ram // .RAM' <<<"$fjson")"
  [[ "$vcpus" =~ ^[0-9]+$ ]] || die "${label} could not read flavor vCPU count"
  [[ "$ram" =~ ^[0-9]+$ ]] || die "${label} could not read flavor RAM"

  limits_json="$(run_os "$openrc" limits show --absolute -f json)"
  max_instances="$(json_value_by_name max_total_instances <<<"$limits_json")"
  instances_used="$(json_value_by_name total_instances_used <<<"$limits_json")"
  max_cores="$(json_value_by_name max_total_cores <<<"$limits_json")"
  cores_used="$(json_value_by_name total_cores_used <<<"$limits_json")"
  max_ram="$(json_value_by_name max_total_ram_size <<<"$limits_json")"
  ram_used="$(json_value_by_name total_ram_used <<<"$limits_json")"
  max_volumes="$(json_value_by_name max_total_volumes <<<"$limits_json")"
  volumes_used="$(json_value_by_name total_volumes_used <<<"$limits_json")"
  max_gb="$(json_value_by_name max_total_volume_gigabytes <<<"$limits_json")"
  gb_used="$(json_value_by_name total_gigabytes_used <<<"$limits_json")"
  check_limit "${label} instances" "$max_instances" "$instances_used" 1
  check_limit "${label} cores" "$max_cores" "$cores_used" "$vcpus"
  check_limit "${label} ram" "$max_ram" "$ram_used" "$ram"
  check_limit "${label} volumes" "$max_volumes" "$volumes_used" 1
  check_limit "${label} volume-gb" "$max_gb" "$gb_used" "$KAIROS_VOLUME_SIZE_GB"

  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$label" "$pname" "$pid" "$iid" "$nid" "$vcpus" "$ram"
}

openstack_delete_if_present() {
  local openrc="$1"
  local kind="$2"
  local name="$3"

  case "$kind" in
    server)
      if run_os "$openrc" server show "$name" >/dev/null 2>&1; then
        run_os "$openrc" server delete --wait "$name" >/dev/null 2>&1 || true
      fi
      ;;
    security-group)
      if run_os "$openrc" security group show "$name" >/dev/null 2>&1; then
        run_os "$openrc" security group delete "$name" >/dev/null 2>&1 || true
      fi
      ;;
    keypair)
      if run_os "$openrc" keypair show "$name" >/dev/null 2>&1; then
        run_os "$openrc" keypair delete "$name" >/dev/null 2>&1 || true
      fi
      ;;
    volume)
      if run_os "$openrc" volume show "$name" >/dev/null 2>&1; then
        run_os "$openrc" volume delete "$name" >/dev/null 2>&1 || true
      fi
      ;;
    *)
      die "unknown cleanup kind: ${kind}"
      ;;
  esac
}

wait_for_volume_status() {
  local openrc="$1"
  local volume="$2"
  local wanted="$3"
  local timeout="$4"
  local attempts=$(( (timeout + 4) / 5 ))
  local status

  if [[ "$attempts" -lt 1 ]]; then
    attempts=1
  fi

  for _ in $(seq 1 "$attempts"); do
    status="$(run_os "$openrc" volume show "$volume" -f value -c status 2>/dev/null || true)"
    if [[ "$status" == "$wanted" ]]; then
      return 0
    fi
    sleep 5
  done
  return 1
}

set_kairos_boot_volume_metadata() {
  local openrc="$1"
  local volume="$2"

  # Blank Cinder volumes do not inherit Glance boot metadata. Kairos installs
  # an EFI boot layout, so preserve the JS2 Ubuntu Minimal UEFI/Q35 shape.
  run_os "$openrc" volume set \
    --bootable \
    --image-property hw_firmware_type=uefi \
    --image-property hw_machine_type=q35 \
    --image-property hw_disk_bus=scsi \
    --image-property hw_scsi_model=virtio-scsi \
    "$volume"
}

ssh_kairos() {
  local address="$1"
  shift
  ssh \
    -i "$SSH_PRIVATE_KEY" \
    -o BatchMode=yes \
    -o ConnectTimeout=10 \
    -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null \
    "kairos@${address}" \
    "$@"
}

copy_kubeconfig() {
  local address="$1"
  local local_port="$2"
  local output="$3"

  ssh_kairos "$address" "sudo cat /etc/rancher/k3s/k3s.yaml" >"$output"
  sed -i \
    -e "s#https://127.0.0.1:6443#https://127.0.0.1:${local_port}#g" \
    -e "s#https://localhost:6443#https://127.0.0.1:${local_port}#g" \
    "$output"
  chmod 600 "$output"
}

start_kube_tunnel() {
  local address="$1"
  local local_port="$2"
  ssh \
    -i "$SSH_PRIVATE_KEY" \
    -o BatchMode=yes \
    -o ExitOnForwardFailure=yes \
    -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null \
    -N \
    -L "127.0.0.1:${local_port}:127.0.0.1:6443" \
    "kairos@${address}" &
}

wait_for_console_marker() {
  local label="$1"
  local openrc="$2"
  local server="$3"
  local marker="$4"
  local timeout="$5"
  local attempts=$(( (timeout + 14) / 15 ))

  for _ in $(seq 1 "$attempts"); do
    if run_os "$openrc" console log show --lines 200 "$server" 2>/dev/null | grep -Fq "$marker"; then
      return 0
    fi
    sleep 15
  done

  info "${label} console tail after timeout:"
  run_os "$openrc" console log show --lines 120 "$server" >&2 || true
  return 1
}

dump_console_log() {
  local label="$1"
  local openrc="$2"
  local server="$3"

  info "${label} console diagnostic tail:"
  run_os "$openrc" console log show --lines 260 "$server" >&2 || true
}

edgevpn_machines() {
  curl -fsS "http://127.0.0.1:${EDGEVPN_API_PORT}/api/machines"
}

wait_for_edgevpn_ssh() {
  local timeout="$1"
  local deadline=$((SECONDS + timeout))
  local ccr_hostname tra_hostname

  CCR_EDGEVPN_IP="${CCR_EDGEVPN_ADDRESS%/*}"
  TRA_EDGEVPN_IP="${TRA_EDGEVPN_ADDRESS%/*}"

  while (( SECONDS < deadline )); do
    ccr_hostname="$(ssh_kairos "$CCR_EDGEVPN_IP" "hostname" 2>/dev/null || true)"
    tra_hostname="$(ssh_kairos "$TRA_EDGEVPN_IP" "hostname" 2>/dev/null || true)"
    if [[ "$ccr_hostname" == "$CCR_HOSTNAME" && "$tra_hostname" == "$TRA_HOSTNAME" ]]; then
      return 0
    fi
    sleep 10
  done

  info "EdgeVPN machines at timeout:"
  edgevpn_machines >&2 || true
  info "Local EdgeVPN log tail:"
  tail -n 120 "$tmpdir/edgevpn.log" >&2 || true
  dump_console_log ccr "$CCR_OPENRC" "$CCR_SERVER_NAME"
  dump_console_log tra "$TRA_OPENRC" "$TRA_SERVER_NAME"
  return 1
}

wait_for_k3s() {
  local kubeconfig="$1"
  local attempts=$(( (K3S_WAIT_TIMEOUT_SECONDS + 4) / 5 ))

  if [[ "$attempts" -lt 1 ]]; then
    attempts=1
  fi

  for _ in $(seq 1 "$attempts"); do
    if kubectl --kubeconfig "$kubeconfig" get nodes >/dev/null 2>&1; then
      if kubectl --kubeconfig "$kubeconfig" wait --for=condition=Ready node --all --timeout=10s >/dev/null 2>&1; then
        return 0
      fi
    fi
    sleep 5
  done
  return 1
}

wait_for_hub_health() {
  local url="$1"
  for _ in $(seq 1 120); do
    if curl --max-time 5 -fsS "$url" >/dev/null 2>&1; then
      return 0
    fi
    sleep 2
  done
  return 1
}

wait_for_server_ready() {
  local url="$1"
  local token="$2"
  local user="$3"
  local server_name="$4"
  local attempts=$(( (SPAWN_READY_TIMEOUT_SECONDS + 4) / 5 ))
  local ready

  if [[ "$attempts" -lt 1 ]]; then
    attempts=1
  fi

  for _ in $(seq 1 "$attempts"); do
    ready="$(curl --max-time 10 -fsS \
      -H "Authorization: token ${token}" \
      "${url}/hub/api/users/${user}" | jq -r --arg server_name "$server_name" '.servers[$server_name].ready // false')"
    if [[ "$ready" == "true" ]]; then
      return 0
    fi
    sleep 5
  done
  return 1
}

browser_and_kernel_smoke() {
  local hub_url="$1"
  local hub_api_token="$2"
  local user="$3"
  local server_name="$4"
  local password="$5"

  HUB_URL="$hub_url" \
  HUB_API_TOKEN="$hub_api_token" \
  SMOKE_USER="$user" \
  SMOKE_SERVER_NAME="$server_name" \
  DUMMY_PASSWORD="$password" \
  python3 <<'PY'
import base64
import datetime as dt
import hashlib
import json
import os
import re
import socket
import struct
import sys
import time
import urllib.parse
import uuid

import requests

hub = os.environ["HUB_URL"].rstrip("/")
admin_token = os.environ["HUB_API_TOKEN"]
user = os.environ["SMOKE_USER"]
server = os.environ["SMOKE_SERVER_NAME"]
password = os.environ["DUMMY_PASSWORD"]

session = requests.Session()
login = session.get(f"{hub}/hub/login", timeout=30)
login.raise_for_status()
xsrf = session.cookies.get("_xsrf")
if not xsrf:
    match = re.search(r'name=["\']_xsrf["\']\s+value=["\']([^"\']+)["\']', login.text)
    if match:
        xsrf = match.group(1)
data = {"username": user, "password": password}
if xsrf:
    data["_xsrf"] = xsrf
auth = session.post(f"{hub}/hub/login", data=data, timeout=30, allow_redirects=True)
auth.raise_for_status()

lab_path = f"/user/{urllib.parse.quote(user)}/{urllib.parse.quote(server)}/lab"
lab = session.get(f"{hub}{lab_path}", timeout=60, allow_redirects=True)
lab.raise_for_status()
if "JupyterLab" not in lab.text and "jupyter-config-data" not in lab.text:
    raise SystemExit("browser-path check failed: JupyterLab markers missing")

token_resp = requests.post(
    f"{hub}/hub/api/users/{urllib.parse.quote(user)}/tokens",
    headers={"Authorization": f"token {admin_token}"},
    json={"note": "kairos-edgevpn-smoke"},
    timeout=30,
)
token_resp.raise_for_status()
user_token = token_resp.json()["token"]

base = f"{hub}/user/{urllib.parse.quote(user)}/{urllib.parse.quote(server)}"
headers = {"Authorization": f"token {user_token}"}
status = requests.get(f"{base}/api/status", headers=headers, timeout=30)
status.raise_for_status()
kernel_resp = requests.post(f"{base}/api/kernels", headers=headers, json={}, timeout=30)
kernel_resp.raise_for_status()
kernel_id = kernel_resp.json()["id"]

def recv_exact(sock, n):
    buf = b""
    while len(buf) < n:
        chunk = sock.recv(n - len(buf))
        if not chunk:
            raise RuntimeError("websocket closed")
        buf += chunk
    return buf

def recv_frame(sock):
    first, second = recv_exact(sock, 2)
    opcode = first & 0x0F
    length = second & 0x7F
    if length == 126:
        length = struct.unpack("!H", recv_exact(sock, 2))[0]
    elif length == 127:
        length = struct.unpack("!Q", recv_exact(sock, 8))[0]
    masked = bool(second & 0x80)
    mask = recv_exact(sock, 4) if masked else b""
    payload = recv_exact(sock, length) if length else b""
    if masked:
        payload = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
    return opcode, payload

def send_text(sock, text):
    payload = text.encode()
    mask = os.urandom(4)
    header = bytearray([0x81])
    length = len(payload)
    if length < 126:
        header.append(0x80 | length)
    elif length < 65536:
        header.append(0x80 | 126)
        header.extend(struct.pack("!H", length))
    else:
        header.append(0x80 | 127)
        header.extend(struct.pack("!Q", length))
    masked = bytes(b ^ mask[i % 4] for i, b in enumerate(payload))
    sock.sendall(bytes(header) + mask + masked)

parsed = urllib.parse.urlparse(base)
host = parsed.hostname
port = parsed.port or 80
scheme = "wss" if parsed.scheme == "https" else "ws"
if scheme != "ws":
    raise SystemExit("this smoke only supports ws over http")

sid = uuid.uuid4().hex
ws_path = (
    f"{parsed.path}/api/kernels/{kernel_id}/channels"
    f"?session_id={sid}&token={urllib.parse.quote(user_token)}"
)
key = base64.b64encode(os.urandom(16)).decode()
sock = socket.create_connection((host, port), timeout=30)
request = (
    f"GET {ws_path} HTTP/1.1\r\n"
    f"Host: {host}:{port}\r\n"
    "Upgrade: websocket\r\n"
    "Connection: Upgrade\r\n"
    f"Sec-WebSocket-Key: {key}\r\n"
    "Sec-WebSocket-Version: 13\r\n"
    "Origin: http://127.0.0.1\r\n"
    "\r\n"
)
sock.sendall(request.encode())
response = b""
while b"\r\n\r\n" not in response:
    response += sock.recv(4096)
if b" 101 " not in response.split(b"\r\n", 1)[0]:
    raise SystemExit(f"websocket upgrade failed: {response[:200]!r}")

msg_id = uuid.uuid4().hex
execute = {
    "header": {
        "msg_id": msg_id,
        "username": user,
        "session": sid,
        "date": dt.datetime.now(dt.timezone.utc).isoformat(),
        "msg_type": "execute_request",
        "version": "5.3",
    },
    "parent_header": {},
    "metadata": {},
    "content": {
        "code": "print(6 * 7)",
        "silent": False,
        "store_history": True,
        "user_expressions": {},
        "allow_stdin": False,
        "stop_on_error": True,
    },
    "channel": "shell",
    "buffers": [],
}
send_text(sock, json.dumps(execute))

deadline = time.time() + 60
stream_ok = False
reply_ok = False
while time.time() < deadline:
    opcode, payload = recv_frame(sock)
    if opcode == 8:
        break
    if opcode == 9:
        continue
    if opcode != 1 or not payload:
        continue
    try:
        msg = json.loads(payload.decode())
    except Exception:
        continue
    parent = msg.get("parent_header") or {}
    if parent.get("msg_id") != msg_id:
        continue
    msg_type = (msg.get("header") or {}).get("msg_type")
    content = msg.get("content") or {}
    if msg_type == "stream" and content.get("text", "").strip() == "42":
        stream_ok = True
    if msg_type == "execute_reply" and content.get("status") == "ok":
        reply_ok = True
    if stream_ok and reply_ok:
        break

sock.close()
requests.delete(f"{base}/api/kernels/{kernel_id}", headers=headers, timeout=30)
if not (stream_ok and reply_ok):
    raise SystemExit("kernel websocket execution did not return expected output")

print("browser-path and kernel websocket checks passed")
PY
}

create_cloud_init() {
  local output="$1"
  local hostname="$2"
  local ssh_public_key="$3"
  local edgevpn_address="$4"

  cat >"$output" <<YAML
#cloud-config
package_update: true
packages:
  - ca-certificates
  - curl
  - docker.io
write_files:
  - path: /run/js2-kairos-config.yaml
    owner: root:root
    permissions: "0600"
    content: |
      #cloud-config
      config_url: ""
      strict: false
      hostname: "${hostname}"
      users:
      - name: "kairos"
        groups:
        - admin
        ssh_authorized_keys:
        - "${ssh_public_key}"
      k3s:
        enabled: true
        args:
        - --disable=traefik
        - --disable=servicelb
      write_files:
      - path: /etc/js2-edgevpn.env
        owner: root:root
        permissions: "0600"
        content: |
          EDGEVPNTOKEN=${EDGEVPN_TOKEN}
          EDGEVPNADDRESS=${edgevpn_address}
          EDGEVPNIFACE=${EDGEVPN_INTERFACE}
      - path: /etc/systemd/system/js2-edgevpn.service
        owner: root:root
        permissions: "0644"
        content: |
          [Unit]
          Description=JS2 smoke EdgeVPN node
          Wants=network-online.target
          After=network-online.target

          [Service]
          EnvironmentFile=/etc/js2-edgevpn.env
          ExecStart=/bin/edgevpn --address \${EDGEVPNADDRESS} --interface \${EDGEVPNIFACE} --api --api-listen 127.0.0.1:18080 --discovery-interval 30 --ledger-announce-interval 5 --ledger-synchronization-interval 5 --autorelay-discovery-interval 30s --log-level info
          Restart=always
          RestartSec=5

          [Install]
          WantedBy=multi-user.target
      - path: /usr/local/sbin/js2-smoke-diagnostics.sh
        owner: root:root
        permissions: "0755"
        content: |
          #!/usr/bin/env bash
          set -euo pipefail
          exec >/dev/console 2>&1
          echo JS2_KAIROS_BOOT_DIAG_BEGIN
          hostname || true
          systemctl is-active k3s || true
          systemctl is-active js2-edgevpn || true
          ip -brief address || true
          systemctl status k3s --no-pager || true
          systemctl status js2-edgevpn --no-pager || true
          journalctl -u k3s --no-pager -n 80 || true
          journalctl -u js2-edgevpn --no-pager -n 120 || true
          echo JS2_KAIROS_BOOT_DIAG_END
      - path: /etc/systemd/system/js2-smoke-diagnostics.service
        owner: root:root
        permissions: "0644"
        content: |
          [Unit]
          Description=JS2 smoke boot diagnostics
          After=network-online.target k3s.service js2-edgevpn.service

          [Service]
          Type=oneshot
          ExecStartPre=/bin/sleep 90
          ExecStart=/usr/local/sbin/js2-smoke-diagnostics.sh

          [Install]
          WantedBy=multi-user.target
      runcmd:
      - systemctl daemon-reload
      - systemctl enable --now js2-edgevpn.service
      - systemctl enable --now js2-smoke-diagnostics.service
  - path: /usr/local/sbin/js2-kairos-install-volume.sh
    owner: root:root
    permissions: "0755"
    content: |
      #!/usr/bin/env bash
      set -euo pipefail

      systemctl enable --now docker

      root_source="\$(findmnt -n -o SOURCE /)"
      root_parent="\$(lsblk -no PKNAME "\$root_source" | head -n1 || true)"
      if [[ -n "\$root_parent" ]]; then
        root_parent="/dev/\${root_parent}"
      fi

      target=""
      for _ in \$(seq 1 120); do
        target="\$(lsblk -dnpo NAME,TYPE | awk -v root="\$root_parent" '\$2 == "disk" && \$1 != root { print \$1; exit }')"
        if [[ -n "\$target" ]]; then
          break
        fi
        sleep 5
      done

      if [[ -z "\$target" ]]; then
        echo JS2_KAIROS_TARGET_DISK_MISSING
        exit 1
      fi

      if command -v udevadm >/dev/null 2>&1; then
        udevadm settle || true
      fi

      mkdir -p /run/udev
      lsblk -f "\$target" || true

      docker pull '${KAIROS_IMAGE}'
      docker run --rm --privileged \
        -v /dev:/dev \
        -v /run/udev:/run/udev:ro \
        -v /run:/data \
        '${KAIROS_IMAGE}' \
        kairos-agent manual-install --device "\$target" --source dir:/ /data/js2-kairos-config.yaml

      echo JS2_KAIROS_VOLUME_INSTALL_DONE
      sync
      sleep 5
      systemctl poweroff
runcmd:
  - [ /usr/local/sbin/js2-kairos-install-volume.sh ]
YAML
}

create_project_scaffold() {
  local label="$1"
  local openrc="$2"
  local sg_name="$3"
  local key_name="$4"
  local volume_name="$5"

  info "Creating ${label} keypair, private-only security group, and Kairos boot volume"
  run_os "$openrc" keypair create --public-key "${SSH_PRIVATE_KEY}.pub" "$key_name" >/dev/null
  run_os "$openrc" security group create \
    --description "Disposable Kairos EdgeVPN smoke ${SMOKE_ID}" \
    --tag js2-central-hub-broker \
    --tag kairos-edgevpn-smoke \
    "$sg_name" >/dev/null
  run_os "$openrc" security group rule create \
    --remote-group "$sg_name" \
    --protocol icmp \
    "$sg_name" >/dev/null
  run_os "$openrc" security group rule create \
    --remote-group "$sg_name" \
    --protocol tcp \
    --dst-port 22 \
    "$sg_name" >/dev/null
  run_os "$openrc" volume create \
    --size "$KAIROS_VOLUME_SIZE_GB" \
    --description "Disposable Kairos EdgeVPN smoke boot volume ${SMOKE_ID}" \
    --property managed-by=js2-central-hub-broker \
    --property smoke-kind=kairos-edgevpn-smoke \
    --property session-id="$SMOKE_ID" \
    "$volume_name" >/dev/null
}

create_installer_vm() {
  local label="$1"
  local openrc="$2"
  local helper_name="$3"
  local sg_name="$4"
  local key_name="$5"
  local image="$6"
  local network="$7"
  local volume_name="$8"
  local cloud_init="$9"

  info "Creating ${label} private-only installer VM ${helper_name}"
  run_os "$openrc" server create \
    --wait \
    --flavor "$OPENSTACK_FLAVOR" \
    --image "$image" \
    --network "$network" \
    --security-group "$sg_name" \
    --key-name "$key_name" \
    --user-data "$cloud_init" \
    --description "Disposable Kairos EdgeVPN smoke ${SMOKE_ID}" \
    --tag js2-central-hub-broker \
    --tag kairos-edgevpn-smoke \
    --property managed-by=js2-central-hub-broker \
    --property session-id="$SMOKE_ID" \
    --property ttl-hours=4 \
    "$helper_name" >/dev/null
  run_os "$openrc" server add volume "$helper_name" "$volume_name" >/dev/null
}

create_kairos_vm() {
  local label="$1"
  local openrc="$2"
  local server_name="$3"
  local sg_name="$4"
  local key_name="$5"
  local network="$6"
  local volume_name="$7"

  info "Creating ${label} private-only Kairos VM ${server_name} from boot volume"
  run_os "$openrc" server create \
    --wait \
    --flavor "$OPENSTACK_FLAVOR" \
    --volume "$volume_name" \
    --network "$network" \
    --security-group "$sg_name" \
    --key-name "$key_name" \
    --description "Disposable Kairos EdgeVPN smoke ${SMOKE_ID}" \
    --tag js2-central-hub-broker \
    --tag kairos-edgevpn-smoke \
    --property managed-by=js2-central-hub-broker \
    --property session-id="$SMOKE_ID" \
    --property ttl-hours=4 \
    "$server_name" >/dev/null
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

for cmd in openstack jq curl ssh ssh-keygen python3 docker kubectl helm; do
  require_cmd "$cmd"
done

docker version >/dev/null 2>&1 || die "docker daemon is not reachable"
docker manifest inspect "$KAIROS_IMAGE" >/dev/null || die "Kairos image tag is not available: ${KAIROS_IMAGE}"
docker manifest inspect "$EDGEVPN_IMAGE" >/dev/null || die "EdgeVPN image tag is not available: ${EDGEVPN_IMAGE}"
EDGEVPN_COMMAND_ARGS=()
if [[ -n "$EDGEVPN_COMMAND" ]]; then
  read -r -a EDGEVPN_COMMAND_ARGS <<<"$EDGEVPN_COMMAND"
fi

tmpdir="$(mktemp -d)"
SSH_PRIVATE_KEY="$tmpdir/kairos_edgevpn_id_ed25519"
CCR_KUBECONFIG="$tmpdir/ccr-k3s.yaml"
TRA_KUBECONFIG="$tmpdir/tra-k3s.yaml"
CCR_KUBE_PORT="16443"
TRA_KUBE_PORT="16444"
CCR_KUBE_TUNNEL_PID=""
TRA_KUBE_TUNNEL_PID=""
EDGEVPN_PID=""
CCR_EDGEVPN_IP=""
TRA_EDGEVPN_IP=""

CCR_HOSTNAME="ccr190024-kairos-${SMOKE_ID}"
TRA_HOSTNAME="tra230023-kairos-${SMOKE_ID}"
CCR_SERVER_NAME="${RESOURCE_PREFIX}-${SMOKE_ID}-ccr"
TRA_SERVER_NAME="${RESOURCE_PREFIX}-${SMOKE_ID}-tra"
CCR_HELPER_SERVER_NAME="${RESOURCE_PREFIX}-${SMOKE_ID}-ccr-installer"
TRA_HELPER_SERVER_NAME="${RESOURCE_PREFIX}-${SMOKE_ID}-tra-installer"
CCR_SECURITY_GROUP_NAME="${CCR_SERVER_NAME}-sg"
TRA_SECURITY_GROUP_NAME="${TRA_SERVER_NAME}-sg"
CCR_KEYPAIR_NAME="${CCR_SERVER_NAME}-key"
TRA_KEYPAIR_NAME="${TRA_SERVER_NAME}-key"
CCR_VOLUME_NAME="${CCR_SERVER_NAME}-root"
TRA_VOLUME_NAME="${TRA_SERVER_NAME}-root"

ccr_server_created=0
tra_server_created=0
ccr_helper_created=0
tra_helper_created=0
ccr_security_group_created=0
tra_security_group_created=0
ccr_keypair_created=0
tra_keypair_created=0
ccr_volume_created=0
tra_volume_created=0

cleanup() {
  if [[ -n "$CCR_KUBE_TUNNEL_PID" ]]; then
    kill "$CCR_KUBE_TUNNEL_PID" >/dev/null 2>&1 || true
  fi
  if [[ -n "$TRA_KUBE_TUNNEL_PID" ]]; then
    kill "$TRA_KUBE_TUNNEL_PID" >/dev/null 2>&1 || true
  fi
  if [[ -n "$EDGEVPN_PID" ]]; then
    docker rm -f "$EDGEVPN_CONTAINER_NAME" >/dev/null 2>&1 || true
    wait "$EDGEVPN_PID" >/dev/null 2>&1 || true
  fi

  if [[ "$KEEP_TRA_RESOURCES" != "1" ]]; then
    if [[ "$tra_server_created" == "1" ]]; then
      openstack_delete_if_present "$TRA_OPENRC" server "$TRA_SERVER_NAME"
    fi
    if [[ "$tra_helper_created" == "1" ]]; then
      openstack_delete_if_present "$TRA_OPENRC" server "$TRA_HELPER_SERVER_NAME"
    fi
    if [[ "$tra_security_group_created" == "1" ]]; then
      openstack_delete_if_present "$TRA_OPENRC" security-group "$TRA_SECURITY_GROUP_NAME"
    fi
    if [[ "$tra_keypair_created" == "1" ]]; then
      openstack_delete_if_present "$TRA_OPENRC" keypair "$TRA_KEYPAIR_NAME"
    fi
    if [[ "$tra_volume_created" == "1" ]]; then
      openstack_delete_if_present "$TRA_OPENRC" volume "$TRA_VOLUME_NAME"
    fi
  fi

  if [[ "$KEEP_CCR_RESOURCES" != "1" ]]; then
    if [[ "$ccr_server_created" == "1" ]]; then
      openstack_delete_if_present "$CCR_OPENRC" server "$CCR_SERVER_NAME"
    fi
    if [[ "$ccr_helper_created" == "1" ]]; then
      openstack_delete_if_present "$CCR_OPENRC" server "$CCR_HELPER_SERVER_NAME"
    fi
    if [[ "$ccr_security_group_created" == "1" ]]; then
      openstack_delete_if_present "$CCR_OPENRC" security-group "$CCR_SECURITY_GROUP_NAME"
    fi
    if [[ "$ccr_keypair_created" == "1" ]]; then
      openstack_delete_if_present "$CCR_OPENRC" keypair "$CCR_KEYPAIR_NAME"
    fi
    if [[ "$ccr_volume_created" == "1" ]]; then
      openstack_delete_if_present "$CCR_OPENRC" volume "$CCR_VOLUME_NAME"
    fi
  fi

  rm -rf "$tmpdir"
}
trap cleanup EXIT

info "Running read-only preflight for ${CCR_PROJECT_NAME} and ${TRA_PROJECT_NAME}"
CCR_PREFLIGHT="$(preflight_project ccr "$CCR_OPENRC" "$CCR_PROJECT_NAME")"
TRA_PREFLIGHT="$(preflight_project tra "$TRA_OPENRC" "$TRA_PROJECT_NAME")"
printf '%s\n%s\n' "$CCR_PREFLIGHT" "$TRA_PREFLIGHT"

CCR_IMAGE_ID="$(awk -F '\t' '$1 == "ccr" {print $4}' <<<"$CCR_PREFLIGHT")"
CCR_NETWORK_ID="$(awk -F '\t' '$1 == "ccr" {print $5}' <<<"$CCR_PREFLIGHT")"
TRA_IMAGE_ID="$(awk -F '\t' '$1 == "tra" {print $4}' <<<"$TRA_PREFLIGHT")"
TRA_NETWORK_ID="$(awk -F '\t' '$1 == "tra" {print $5}' <<<"$TRA_PREFLIGHT")"

info "Preflight OK: image=${OPENSTACK_IMAGE_NAME} flavor=${OPENSTACK_FLAVOR} network=${OPENSTACK_NETWORK_NAME} floating_ips=disabled"
if [[ "$PREFLIGHT_ONLY" == "1" ]]; then
  echo "Kairos EdgeVPN JupyterHub smoke preflight PASSED"
  exit 0
fi

if [[ "$OPENSTACK_SMOKE_CONFIRM" != "live-kairos-edgevpn" ]]; then
  die "set OPENSTACK_SMOKE_CONFIRM=live-kairos-edgevpn to allow live OpenStack mutation"
fi

ssh-keygen -q -t ed25519 -N "" -f "$SSH_PRIVATE_KEY"
chmod 600 "$SSH_PRIVATE_KEY"
SSH_PUBLIC_KEY="$(tr -d '\n' <"${SSH_PRIVATE_KEY}.pub")"

EDGEVPN_TOKEN="$(docker run --rm "$EDGEVPN_IMAGE" "${EDGEVPN_COMMAND_ARGS[@]}" -b -g)"
[[ -n "$EDGEVPN_TOKEN" ]] || die "could not generate EdgeVPN token"
printf 'EDGEVPNTOKEN=%s\n' "$EDGEVPN_TOKEN" >"$tmpdir/edgevpn.env"
chmod 600 "$tmpdir/edgevpn.env"

info "Starting local EdgeVPN operator node"
docker rm -f "$EDGEVPN_CONTAINER_NAME" >/dev/null 2>&1 || true
docker run --rm \
  --name "$EDGEVPN_CONTAINER_NAME" \
  --privileged \
  --network host \
  --env-file "$tmpdir/edgevpn.env" \
  "$EDGEVPN_IMAGE" \
  "${EDGEVPN_COMMAND_ARGS[@]}" \
  --address "$EDGEVPN_OPERATOR_ADDRESS" \
  --interface "$EDGEVPN_INTERFACE" \
  --api \
  --api-listen "127.0.0.1:${EDGEVPN_API_PORT}" \
  --discovery-interval 30 \
  --ledger-announce-interval 5 \
  --ledger-synchronization-interval 5 \
  --autorelay-discovery-interval 30s \
  >"$tmpdir/edgevpn.log" 2>&1 &
EDGEVPN_PID=$!

for _ in $(seq 1 60); do
  if edgevpn_machines >/dev/null 2>&1; then
    break
  fi
  sleep 1
done
edgevpn_machines >/dev/null 2>&1 || {
  cat "$tmpdir/edgevpn.log" >&2 || true
  die "local EdgeVPN API did not become ready"
}

create_cloud_init "$tmpdir/ccr-cloud-init.yaml" "$CCR_HOSTNAME" "$SSH_PUBLIC_KEY" "$CCR_EDGEVPN_ADDRESS"
create_cloud_init "$tmpdir/tra-cloud-init.yaml" "$TRA_HOSTNAME" "$SSH_PUBLIC_KEY" "$TRA_EDGEVPN_ADDRESS"

ccr_keypair_created=1
ccr_security_group_created=1
ccr_volume_created=1
create_project_scaffold ccr "$CCR_OPENRC" "$CCR_SECURITY_GROUP_NAME" "$CCR_KEYPAIR_NAME" "$CCR_VOLUME_NAME"

ccr_helper_created=1
create_installer_vm ccr "$CCR_OPENRC" "$CCR_HELPER_SERVER_NAME" "$CCR_SECURITY_GROUP_NAME" "$CCR_KEYPAIR_NAME" "$CCR_IMAGE_ID" "$CCR_NETWORK_ID" "$CCR_VOLUME_NAME" "$tmpdir/ccr-cloud-init.yaml"

tra_keypair_created=1
tra_security_group_created=1
tra_volume_created=1
create_project_scaffold tra "$TRA_OPENRC" "$TRA_SECURITY_GROUP_NAME" "$TRA_KEYPAIR_NAME" "$TRA_VOLUME_NAME"

tra_helper_created=1
create_installer_vm tra "$TRA_OPENRC" "$TRA_HELPER_SERVER_NAME" "$TRA_SECURITY_GROUP_NAME" "$TRA_KEYPAIR_NAME" "$TRA_IMAGE_ID" "$TRA_NETWORK_ID" "$TRA_VOLUME_NAME" "$tmpdir/tra-cloud-init.yaml"

info "Waiting for Kairos attached-volume install marker in console logs"
wait_for_console_marker ccr "$CCR_OPENRC" "$CCR_HELPER_SERVER_NAME" "JS2_KAIROS_VOLUME_INSTALL_DONE" "$KAIROS_INSTALL_TIMEOUT_SECONDS" || die "CCR Kairos volume install marker not found"
wait_for_console_marker tra "$TRA_OPENRC" "$TRA_HELPER_SERVER_NAME" "JS2_KAIROS_VOLUME_INSTALL_DONE" "$KAIROS_INSTALL_TIMEOUT_SECONDS" || die "TRA Kairos volume install marker not found"

info "Deleting installer VMs and waiting for boot volumes to detach"
openstack_delete_if_present "$CCR_OPENRC" server "$CCR_HELPER_SERVER_NAME"
ccr_helper_created=0
openstack_delete_if_present "$TRA_OPENRC" server "$TRA_HELPER_SERVER_NAME"
tra_helper_created=0

wait_for_volume_status "$CCR_OPENRC" "$CCR_VOLUME_NAME" available 600 || die "CCR Kairos boot volume did not become available"
wait_for_volume_status "$TRA_OPENRC" "$TRA_VOLUME_NAME" available 600 || die "TRA Kairos boot volume did not become available"
set_kairos_boot_volume_metadata "$CCR_OPENRC" "$CCR_VOLUME_NAME"
set_kairos_boot_volume_metadata "$TRA_OPENRC" "$TRA_VOLUME_NAME"

ccr_server_created=1
create_kairos_vm ccr "$CCR_OPENRC" "$CCR_SERVER_NAME" "$CCR_SECURITY_GROUP_NAME" "$CCR_KEYPAIR_NAME" "$CCR_NETWORK_ID" "$CCR_VOLUME_NAME"

tra_server_created=1
create_kairos_vm tra "$TRA_OPENRC" "$TRA_SERVER_NAME" "$TRA_SECURITY_GROUP_NAME" "$TRA_KEYPAIR_NAME" "$TRA_NETWORK_ID" "$TRA_VOLUME_NAME"

info "Waiting for EdgeVPN-only SSH to both Kairos nodes"
wait_for_edgevpn_ssh "$EDGEVPN_SSH_TIMEOUT_SECONDS" || die "EdgeVPN SSH did not become ready for both nodes"
info "EdgeVPN addresses: ccr=${CCR_EDGEVPN_IP} tra=${TRA_EDGEVPN_IP}"

info "Opening K3s API tunnels over EdgeVPN SSH"
start_kube_tunnel "$CCR_EDGEVPN_IP" "$CCR_KUBE_PORT"
CCR_KUBE_TUNNEL_PID=$!
start_kube_tunnel "$TRA_EDGEVPN_IP" "$TRA_KUBE_PORT"
TRA_KUBE_TUNNEL_PID=$!
sleep 2

copy_kubeconfig "$CCR_EDGEVPN_IP" "$CCR_KUBE_PORT" "$CCR_KUBECONFIG"
copy_kubeconfig "$TRA_EDGEVPN_IP" "$TRA_KUBE_PORT" "$TRA_KUBECONFIG"

wait_for_k3s "$CCR_KUBECONFIG" || {
  ssh_kairos "$CCR_EDGEVPN_IP" "sudo systemctl status k3s --no-pager" >&2 || true
  ssh_kairos "$CCR_EDGEVPN_IP" "sudo journalctl -u k3s --no-pager -n 200" >&2 || true
  die "CCR K3s did not become Ready"
}
wait_for_k3s "$TRA_KUBECONFIG" || {
  ssh_kairos "$TRA_EDGEVPN_IP" "sudo systemctl status k3s --no-pager" >&2 || true
  ssh_kairos "$TRA_EDGEVPN_IP" "sudo journalctl -u k3s --no-pager -n 200" >&2 || true
  die "TRA K3s did not become Ready"
}

CCR_NODE_COUNT="$(kubectl --kubeconfig "$CCR_KUBECONFIG" get nodes -o json | jq '.items | length')"
TRA_NODE_COUNT="$(kubectl --kubeconfig "$TRA_KUBECONFIG" get nodes -o json | jq '.items | length')"
if [[ "$CCR_NODE_COUNT" != "1" || "$TRA_NODE_COUNT" != "1" ]]; then
  kubectl --kubeconfig "$CCR_KUBECONFIG" get nodes -o wide >&2 || true
  kubectl --kubeconfig "$TRA_KUBECONFIG" get nodes -o wide >&2 || true
  die "expected independent single-node K3s clusters; got ccr=${CCR_NODE_COUNT} tra=${TRA_NODE_COUNT}"
fi

if [[ "$RUN_JUPYTERHUB_SMOKE" != "1" ]]; then
  echo "Kairos EdgeVPN K3s smoke PASSED"
  echo "Floating IPs: none"
  echo "CCR server: ${CCR_SERVER_NAME}"
  echo "TRA server: ${TRA_SERVER_NAME}"
  echo "CCR EdgeVPN IP: ${CCR_EDGEVPN_IP}"
  echo "TRA EdgeVPN IP: ${TRA_EDGEVPN_IP}"
  echo "Cleanup: KEEP_CCR_RESOURCES=${KEEP_CCR_RESOURCES} KEEP_TRA_RESOURCES=${KEEP_TRA_RESOURCES}"
  exit 0
fi

NOTEBOOK_IMAGE_NAME="${NOTEBOOK_IMAGE%:*}"
NOTEBOOK_IMAGE_TAG="${NOTEBOOK_IMAGE##*:}"
if [[ "$NOTEBOOK_IMAGE_NAME" == "$NOTEBOOK_IMAGE_TAG" ]]; then
  die "NOTEBOOK_IMAGE must include a tag: ${NOTEBOOK_IMAGE}"
fi

HUB_API_TOKEN="$(hex_token)"
PROXY_SECRET_TOKEN="$(hex_token)"

info "Deploying simple JupyterHub on TRA Kairos K3s"
kubectl --kubeconfig "$TRA_KUBECONFIG" create namespace "$JUPYTERHUB_NAMESPACE" --dry-run=client -o yaml | kubectl --kubeconfig "$TRA_KUBECONFIG" apply -f -

cat >"$tmpdir/jupyterhub.values.yaml" <<YAML
proxy:
  secretToken: "${PROXY_SECRET_TOKEN}"
  https:
    enabled: false
  service:
    type: NodePort
    nodePorts:
      http: ${JUPYTERHUB_NODE_PORT}

hub:
  db:
    type: sqlite-memory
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
    kairos-smoke:
      admin: true
      apiToken: "${HUB_API_TOKEN}"

singleuser:
  image:
    name: "${NOTEBOOK_IMAGE_NAME}"
    tag: "${NOTEBOOK_IMAGE_TAG}"
    pullPolicy: IfNotPresent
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
helm upgrade --install "$JUPYTERHUB_RELEASE" jupyterhub/jupyterhub \
  --kubeconfig "$TRA_KUBECONFIG" \
  --namespace "$JUPYTERHUB_NAMESPACE" \
  --version "$JUPYTERHUB_CHART_VERSION" \
  --values "$tmpdir/jupyterhub.values.yaml" \
  --wait --timeout 15m

kubectl --kubeconfig "$TRA_KUBECONFIG" -n "$JUPYTERHUB_NAMESPACE" rollout status deploy/hub --timeout=5m
kubectl --kubeconfig "$TRA_KUBECONFIG" -n "$JUPYTERHUB_NAMESPACE" rollout status deploy/proxy --timeout=5m

HUB_URL="http://${TRA_EDGEVPN_IP}:${JUPYTERHUB_NODE_PORT}"
wait_for_hub_health "${HUB_URL}/hub/health" || die "Hub health endpoint did not become ready over EdgeVPN"

create_code="$(curl -sS -o "$tmpdir/create-user.out" -w "%{http_code}" \
  -H "Authorization: token ${HUB_API_TOKEN}" \
  -X POST "${HUB_URL}/hub/api/users/${SMOKE_USER}")"
case "$create_code" in
  201|409) ;;
  *)
    cat "$tmpdir/create-user.out" >&2
    die "failed creating smoke user, HTTP ${create_code}"
    ;;
esac

spawn_code="$(curl -sS -o "$tmpdir/spawn-user.out" -w "%{http_code}" \
  -H "Authorization: token ${HUB_API_TOKEN}" \
  -X POST "${HUB_URL}/hub/api/users/${SMOKE_USER}/servers/${SMOKE_SERVER_NAME}")"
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

if ! wait_for_server_ready "$HUB_URL" "$HUB_API_TOKEN" "$SMOKE_USER" "$SMOKE_SERVER_NAME"; then
  kubectl --kubeconfig "$TRA_KUBECONFIG" -n "$JUPYTERHUB_NAMESPACE" get pods -o wide >&2 || true
  kubectl --kubeconfig "$TRA_KUBECONFIG" -n "$JUPYTERHUB_NAMESPACE" logs deploy/hub --tail=200 >&2 || true
  die "smoke user server did not become ready"
fi

USER_POD_SELECTOR="hub.jupyter.org/username=${SMOKE_USER},hub.jupyter.org/servername=${SMOKE_SERVER_NAME}"
user_pod_name="$(kubectl --kubeconfig "$TRA_KUBECONFIG" -n "$JUPYTERHUB_NAMESPACE" get pod \
  -l "$USER_POD_SELECTOR" \
  -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || true)"
[[ -n "$user_pod_name" ]] || die "single-user Pod not found in TRA K3s namespace"
kubectl --kubeconfig "$TRA_KUBECONFIG" -n "$JUPYTERHUB_NAMESPACE" wait --for=condition=Ready "pod/${user_pod_name}" --timeout=300s

notebook_env="$(kubectl --kubeconfig "$TRA_KUBECONFIG" -n "$JUPYTERHUB_NAMESPACE" exec "$user_pod_name" -c notebook -- env)"
if printf '%s\n' "$notebook_env" | grep -E '^(OS_|KUBECONFIG=|EDGEVPN_|AUTH_OUTPOST_REMOTE=|OUTPOST_PASSWORD=)' >/dev/null; then
  printf '%s\n' "$notebook_env" | grep -E '^(OS_|KUBECONFIG=|EDGEVPN_|AUTH_OUTPOST_REMOTE=|OUTPOST_PASSWORD=)' >&2
  die "remote notebook received forbidden control-plane environment variables"
fi

browser_and_kernel_smoke "$HUB_URL" "$HUB_API_TOKEN" "$SMOKE_USER" "$SMOKE_SERVER_NAME" "$DUMMY_PASSWORD"

curl -fsS -o "$tmpdir/stop-user.out" \
  -H "Authorization: token ${HUB_API_TOKEN}" \
  -X DELETE "${HUB_URL}/hub/api/users/${SMOKE_USER}/servers/${SMOKE_SERVER_NAME}" || true

for _ in $(seq 1 60); do
  remaining="$(kubectl --kubeconfig "$TRA_KUBECONFIG" -n "$JUPYTERHUB_NAMESPACE" get pod \
    -l "$USER_POD_SELECTOR" \
    -o json | jq '.items | length')"
  if [[ "$remaining" == "0" ]]; then
    break
  fi
  sleep 2
done

remaining="$(kubectl --kubeconfig "$TRA_KUBECONFIG" -n "$JUPYTERHUB_NAMESPACE" get pod \
  -l "$USER_POD_SELECTOR" \
  -o json | jq '.items | length')"
if [[ "$remaining" != "0" ]]; then
  kubectl --kubeconfig "$TRA_KUBECONFIG" -n "$JUPYTERHUB_NAMESPACE" get pod -l "$USER_POD_SELECTOR" -o wide >&2 || true
  die "single-user Pod still exists after stop"
fi

echo "Kairos EdgeVPN JupyterHub smoke PASSED"
echo "Floating IPs: none"
echo "CCR server: ${CCR_SERVER_NAME}"
echo "TRA server: ${TRA_SERVER_NAME}"
echo "CCR EdgeVPN IP: ${CCR_EDGEVPN_IP}"
echo "TRA EdgeVPN IP: ${TRA_EDGEVPN_IP}"
echo "TRA user Pod: ${user_pod_name}"
echo "Notebook image: ${NOTEBOOK_IMAGE}"
echo "Cleanup: KEEP_CCR_RESOURCES=${KEEP_CCR_RESOURCES} KEEP_TRA_RESOURCES=${KEEP_TRA_RESOURCES}"
