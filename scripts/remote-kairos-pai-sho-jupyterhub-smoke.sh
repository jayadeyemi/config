#!/usr/bin/env bash
set -euo pipefail

OPENSTACK_SMOKE_CONFIRM="${OPENSTACK_SMOKE_CONFIRM:-}"
PREFLIGHT_ONLY="${PREFLIGHT_ONLY:-0}"
RESOURCE_PREFIX="${RESOURCE_PREFIX:-js2-kairos-pai-sho}"
SMOKE_ID="${SMOKE_ID:-$(date -u +%Y%m%d%H%M%S)}"
TARGET_PROJECTS="${TARGET_PROJECTS:-ccr,tra}"

CCR_OPENRC="${CCR_OPENRC:-$HOME/.config/openstack/app-cred-codex-ccr190024-openrc.sh}"
TRA_OPENRC="${TRA_OPENRC:-$HOME/.config/openstack/app-cred-codex-tra230023-openrc.sh}"
CCR_PROJECT_NAME="${CCR_PROJECT_NAME:-CCR190024}"
TRA_PROJECT_NAME="${TRA_PROJECT_NAME:-TRA230023}"
OPENSTACK_IMAGE_NAME="${OPENSTACK_IMAGE_NAME:-Featured-Minimal-Ubuntu24}"
OPENSTACK_FLAVOR="${OPENSTACK_FLAVOR:-m3.small}"
OPENSTACK_NETWORK_NAME="${OPENSTACK_NETWORK_NAME:-auto_allocated_network}"
KAIROS_VOLUME_SIZE_GB="${KAIROS_VOLUME_SIZE_GB:-30}"

KAIROS_IMAGE="${KAIROS_IMAGE:-quay.io/kairos/hadron:v0.2.0-standard-amd64-generic-v4.1.0-k3s-v1.34.7-k3s1}"
PAI_SHO_VERSION="${PAI_SHO_VERSION:-v0.2.2}"
PAI_SHO_ASSET="${PAI_SHO_ASSET:-pai-sho-${PAI_SHO_VERSION}-linux-amd64.tar.gz}"
PAI_SHO_URL="${PAI_SHO_URL:-https://github.com/cablehead/pai-sho/releases/download/${PAI_SHO_VERSION}/${PAI_SHO_ASSET}}"
PAI_SHO_BIN="${PAI_SHO_BIN:-}"
PAI_SHO_TIMEOUT_SECONDS="${PAI_SHO_TIMEOUT_SECONDS:-900}"
KAIROS_INSTALL_TIMEOUT_SECONDS="${KAIROS_INSTALL_TIMEOUT_SECONDS:-3600}"
K3S_WAIT_TIMEOUT_SECONDS="${K3S_WAIT_TIMEOUT_SECONDS:-900}"

CCR_K3S_PORT="${CCR_K3S_PORT:-16443}"
TRA_K3S_PORT="${TRA_K3S_PORT:-16444}"
HUB_LOCAL_PORT="${HUB_LOCAL_PORT:-18080}"

JUPYTERHUB_NAMESPACE="${JUPYTERHUB_NAMESPACE:-jhub-smoke}"
JUPYTERHUB_RELEASE="${JUPYTERHUB_RELEASE:-kairos-pai-sho-smoke}"
JUPYTERHUB_CHART_VERSION="${JUPYTERHUB_CHART_VERSION:-4.3.5}"
NOTEBOOK_IMAGE="${NOTEBOOK_IMAGE:-quay.io/jupyter/minimal-notebook:python-3.13.12}"
SMOKE_USER="${SMOKE_USER:-remote-pai-sho-user}"
SMOKE_SERVER_NAME="${SMOKE_SERVER_NAME:-remote}"
DUMMY_PASSWORD="${DUMMY_PASSWORD:-local-dev}"
SPAWN_READY_TIMEOUT_SECONDS="${SPAWN_READY_TIMEOUT_SECONDS:-900}"

KEEP_CCR_RESOURCES="${KEEP_CCR_RESOURCES:-0}"
KEEP_TRA_RESOURCES="${KEEP_TRA_RESOURCES:-0}"
RUN_JUPYTERHUB_SMOKE="${RUN_JUPYTERHUB_SMOKE:-1}"

usage() {
  cat <<'USAGE'
Usage:
  OPENSTACK_SMOKE_CONFIRM=live-kairos-pai-sho \
    scripts/remote-kairos-pai-sho-jupyterhub-smoke.sh

Purpose:
  Create private-only OpenStack Ubuntu Minimal VMs, install Kairos on blank
  Cinder boot volumes, start direct K3s plus pai-sho on each Kairos VM, reach
  K3s through Iroh/pai-sho public relays, then run a simple JupyterHub notebook
  smoke on the TRA230023 cluster.

Safety:
  - Requires OPENSTACK_SMOKE_CONFIRM=live-kairos-pai-sho for mutation.
  - Defaults to CCR190024 and TRA230023.
  - Creates no floating IPs.
  - Emits smoke-only pai-sho tickets and kubeconfigs to OpenStack console logs.
  - Cleans both projects by default.

Environment:
  PREFLIGHT_ONLY=1               Read-only validation, no mutation.
  TARGET_PROJECTS=ccr,tra        Use ccr, tra, or ccr,tra. Default: ccr,tra.
  RUN_JUPYTERHUB_SMOKE=0         Stop after K3s over pai-sho validation.
  KEEP_CCR_RESOURCES=1           Keep CCR resources for manual diagnostics.
  KEEP_TRA_RESOURCES=1           Keep TRA resources for manual diagnostics.
  PAI_SHO_VERSION=v0.2.2         pai-sho release tag.
  PAI_SHO_BIN=/path/pai-sho      Optional local pai-sho binary.
  PAI_SHO_TIMEOUT_SECONDS=900     Wait for private artifact helper output.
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
  command -v "$1" >/dev/null 2>&1 || die "missing command: $1"
}

want_project() {
  local label="$1"
  case ",${TARGET_PROJECTS}," in
    *,"$label",*) return 0 ;;
    *) return 1 ;;
  esac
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
  local pid pname iid nid fjson vcpus ram needed_instances needed_vcpus needed_ram limits_json max_instances instances_used max_cores cores_used max_ram ram_used max_volumes volumes_used max_gb gb_used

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
  needed_instances=2
  needed_vcpus=$(( vcpus * needed_instances ))
  needed_ram=$(( ram * needed_instances ))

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

  check_limit "${label} instances" "$max_instances" "$instances_used" "$needed_instances"
  check_limit "${label} cores" "$max_cores" "$cores_used" "$needed_vcpus"
  check_limit "${label} ram" "$max_ram" "$ram_used" "$needed_ram"
  check_limit "${label} volumes" "$max_volumes" "$volumes_used" 1
  check_limit "${label} volume-gb" "$max_gb" "$gb_used" "$KAIROS_VOLUME_SIZE_GB"

  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$label" "$pname" "$pid" "$iid" "$nid" "$needed_vcpus" "$needed_ram"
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

  for _ in $(seq 1 "$attempts"); do
    status="$(run_os "$openrc" volume show "$volume" -f value -c status 2>/dev/null || true)"
    [[ "$status" == "$wanted" ]] && return 0
    sleep 5
  done
  return 1
}

set_kairos_boot_volume_metadata() {
  local openrc="$1"
  local volume="$2"

  run_os "$openrc" volume set \
    --bootable \
    --image-property hw_firmware_type=uefi \
    --image-property hw_machine_type=q35 \
    --image-property hw_disk_bus=scsi \
    --image-property hw_scsi_model=virtio-scsi \
    "$volume"
}

server_fixed_ip() {
  local openrc="$1"
  local server="$2"

  run_os "$openrc" server show "$server" -f json \
    | jq -r '
        .addresses as $addresses
        | if ($addresses | type) == "object" then
            [
              $addresses[]
              | if type == "array" then .[] else . end
              | if type == "object" then (.addr // .address // empty) else tostring end
              | select(test("^[0-9]+\\."))
            ][0]
          else
            ($addresses | tostring | split("=")[-1] | split(",")[0] | split(" ")[0])
          end
      '
}

install_pai_sho_local() {
  if [[ -n "$PAI_SHO_BIN" ]]; then
    [[ -x "$PAI_SHO_BIN" ]] || die "PAI_SHO_BIN is not executable: ${PAI_SHO_BIN}"
    return 0
  fi

  PAI_SHO_BIN="$tmpdir/pai-sho"
  curl -fsSL "$PAI_SHO_URL" -o "$tmpdir/pai-sho.tar.gz"
  tar -xzf "$tmpdir/pai-sho.tar.gz" -C "$tmpdir"
  cp "$tmpdir/pai-sho-${PAI_SHO_VERSION}/pai-sho" "$PAI_SHO_BIN"
  chmod 0755 "$PAI_SHO_BIN"
}

wait_for_console_marker() {
  local label="$1"
  local openrc="$2"
  local server="$3"
  local marker="$4"
  local timeout="$5"
  local attempts=$(( (timeout + 14) / 15 ))

  for _ in $(seq 1 "$attempts"); do
    if run_os "$openrc" console log show --lines 300 "$server" 2>/dev/null | grep -Fq "$marker"; then
      return 0
    fi
    sleep 15
  done

  info "${label} console tail after timeout:"
  run_os "$openrc" console log show --lines 180 "$server" >&2 || true
  return 1
}

extract_console_block() {
  local openrc="$1"
  local server="$2"
  local start_marker="$3"
  local end_marker="$4"

  run_os "$openrc" console log show --lines 2000 "$server" \
    | awk -v start="$start_marker" -v end="$end_marker" '
        index($0, start) { in_block = 1; next }
        index($0, end) { in_block = 0 }
        in_block { print }
      ' \
    | sed '/^[[:space:]]*$/d' \
    | tail -n 1
}

wait_for_pai_sho_artifacts() {
  local label="$1"
  local openrc="$2"
  local server="$3"
  local ticket_var="$4"
  local kubeconfig_var="$5"
  local ticket kubeconfig_b64
  local deadline=$((SECONDS + PAI_SHO_TIMEOUT_SECONDS))

  while (( SECONDS < deadline )); do
    ticket="$(extract_console_block "$openrc" "$server" "JS2_PAI_SHO_TICKET_BEGIN" "JS2_PAI_SHO_TICKET_END" || true)"
    kubeconfig_b64="$(extract_console_block "$openrc" "$server" "JS2_K3S_KUBECONFIG_B64_BEGIN" "JS2_K3S_KUBECONFIG_B64_END" || true)"
    if [[ -n "$ticket" && -n "$kubeconfig_b64" ]]; then
      printf -v "$ticket_var" '%s' "$ticket"
      printf '%s' "$kubeconfig_b64" | base64 -d >"${!kubeconfig_var}"
      chmod 600 "${!kubeconfig_var}"
      return 0
    fi
    sleep 15
  done

  info "${label} console tail after pai-sho artifact timeout:"
  run_os "$openrc" console log show --lines 260 "$server" >&2 || true
  return 1
}

wait_for_tcp() {
  local host="$1"
  local port="$2"
  local timeout="$3"

  python3 - "$host" "$port" "$timeout" <<'PY'
import socket
import sys
import time

host = sys.argv[1]
port = int(sys.argv[2])
deadline = time.time() + int(sys.argv[3])
while time.time() < deadline:
    sock = socket.socket()
    sock.settimeout(2)
    try:
        sock.connect((host, port))
    except OSError:
        time.sleep(1)
    else:
        sock.close()
        raise SystemExit(0)
raise SystemExit(1)
PY
}

start_pai_sho_tunnel() {
  local label="$1"
  local ticket="$2"
  local port="$3"
  local socket_path="$tmpdir/pai-sho-${label}.sock"

  "$PAI_SHO_BIN" --socket "$socket_path" daemon --add "$ticket" >"$tmpdir/pai-sho-${label}.log" 2>&1 &
  PAI_SHO_PIDS+=("$!")
  wait_for_tcp 127.0.0.1 "$port" "$PAI_SHO_TIMEOUT_SECONDS" || {
    info "pai-sho ${label} log tail:"
    tail -n 160 "$tmpdir/pai-sho-${label}.log" >&2 || true
    return 1
  }
}

copy_rewritten_kubeconfig() {
  local input="$1"
  local port="$2"
  local output="$3"

  sed \
    -e "s#https://127.0.0.1:[0-9][0-9]*#https://127.0.0.1:${port}#g" \
    -e "s#https://localhost:[0-9][0-9]*#https://127.0.0.1:${port}#g" \
    -e "s#https://0.0.0.0:[0-9][0-9]*#https://127.0.0.1:${port}#g" \
    "$input" >"$output"
  chmod 600 "$output"
}

wait_for_k3s() {
  local kubeconfig="$1"
  local attempts=$(( (K3S_WAIT_TIMEOUT_SECONDS + 4) / 5 ))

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
    curl --max-time 5 -fsS "$url" >/dev/null 2>&1 && return 0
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

  for _ in $(seq 1 "$attempts"); do
    ready="$(curl --max-time 10 -fsS \
      -H "Authorization: token ${token}" \
      "${url}/hub/api/users/${user}" | jq -r --arg server_name "$server_name" '.servers[$server_name].ready // false')"
    [[ "$ready" == "true" ]] && return 0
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
import json
import os
import re
import socket
import struct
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
    json={"note": "kairos-pai-sho-smoke"},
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
if parsed.scheme != "http":
    raise SystemExit("this smoke only supports ws over http")

sid = uuid.uuid4().hex
ws_path = (
    f"{parsed.path}/api/kernels/{kernel_id}/channels"
    f"?session_id={sid}&token={urllib.parse.quote(user_token)}"
)
key = base64.b64encode(os.urandom(16)).decode()
origin = f"{parsed.scheme}://{host}:{port}"
cookie_header = "; ".join(f"{cookie.name}={cookie.value}" for cookie in session.cookies)
sock = socket.create_connection((host, port), timeout=30)
request = (
    f"GET {ws_path} HTTP/1.1\r\n"
    f"Host: {host}:{port}\r\n"
    "Upgrade: websocket\r\n"
    "Connection: Upgrade\r\n"
    f"Sec-WebSocket-Key: {key}\r\n"
    "Sec-WebSocket-Version: 13\r\n"
    f"Origin: {origin}\r\n"
    f"Authorization: token {user_token}\r\n"
    + (f"Cookie: {cookie_header}\r\n" if cookie_header else "")
    + "\r\n"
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
    if opcode != 1 or not payload:
        continue
    try:
        msg = json.loads(payload.decode())
    except Exception:
        continue
    if (msg.get("parent_header") or {}).get("msg_id") != msg_id:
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
  local k3s_port="$4"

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
        - --https-listen-port=${k3s_port}
      write_files:
      - path: /etc/js2-pai-sho.env
        owner: root:root
        permissions: "0600"
        content: |
          PAI_SHO_URL=${PAI_SHO_URL}
          PAI_SHO_VERSION=${PAI_SHO_VERSION}
          K3S_PORT=${k3s_port}
      - path: /usr/local/sbin/js2-install-pai-sho.sh
        owner: root:root
        permissions: "0755"
        content: |
          #!/usr/bin/env bash
          set -euo pipefail
          source /etc/js2-pai-sho.env
          if [[ -x /var/lib/js2-pai-sho/pai-sho ]]; then
            exit 0
          fi
          mkdir -p /var/lib/js2-pai-sho
          tmp="\$(mktemp -d)"
          cleanup() { rm -rf "\$tmp"; }
          trap cleanup EXIT
          if command -v curl >/dev/null 2>&1; then
            curl -fsSL "\$PAI_SHO_URL" -o "\$tmp/pai-sho.tar.gz"
          elif command -v wget >/dev/null 2>&1; then
            wget -O "\$tmp/pai-sho.tar.gz" "\$PAI_SHO_URL"
          else
            echo JS2_PAI_SHO_INSTALL_MISSING_DOWNLOADER
            exit 1
          fi
          tar -xzf "\$tmp/pai-sho.tar.gz" -C "\$tmp"
          cp "\$tmp/pai-sho-\${PAI_SHO_VERSION}/pai-sho" /var/lib/js2-pai-sho/pai-sho
          chmod 0755 /var/lib/js2-pai-sho/pai-sho
      - path: /etc/systemd/system/js2-pai-sho.service
        owner: root:root
        permissions: "0644"
        content: |
          [Unit]
          Description=JS2 smoke pai-sho K3s API tunnel
          Wants=network-online.target
          After=network-online.target k3s.service

          [Service]
          EnvironmentFile=/etc/js2-pai-sho.env
          ExecStartPre=/usr/local/sbin/js2-install-pai-sho.sh
          ExecStart=/var/lib/js2-pai-sho/pai-sho --socket /run/js2-pai-sho.sock daemon --host 127.0.0.1 --expose \${K3S_PORT}
          Restart=always
          RestartSec=5

          [Install]
          WantedBy=multi-user.target
      - path: /usr/local/sbin/js2-pai-sho-diagnostics.sh
        owner: root:root
        permissions: "0755"
        content: |
          #!/usr/bin/env bash
          set -euo pipefail
          source /etc/js2-pai-sho.env
          exec >/dev/console 2>&1
          echo JS2_PAI_SHO_DIAG_BEGIN
          hostname || true
          systemctl is-active k3s || true
          systemctl is-active js2-pai-sho || true
          for _ in \$(seq 1 90); do
            if [[ -x /var/lib/js2-pai-sho/pai-sho ]] && [[ -f /etc/rancher/k3s/k3s.yaml ]]; then
              ticket="\$(/var/lib/js2-pai-sho/pai-sho --socket /run/js2-pai-sho.sock ticket 2>/dev/null || true)"
              if [[ -n "\$ticket" ]]; then
                echo JS2_PAI_SHO_TICKET_BEGIN
                printf '%s\n' "\$ticket"
                echo JS2_PAI_SHO_TICKET_END
                echo JS2_K3S_KUBECONFIG_B64_BEGIN
                base64 /etc/rancher/k3s/k3s.yaml | tr -d '\n'
                echo
                echo JS2_K3S_KUBECONFIG_B64_END
                break
              fi
            fi
            sleep 10
          done
          systemctl status k3s --no-pager || true
          systemctl status js2-pai-sho --no-pager || true
          journalctl -u js2-pai-sho --no-pager -n 120 || true
          echo JS2_PAI_SHO_DIAG_END
      - path: /etc/systemd/system/js2-pai-sho-diagnostics.service
        owner: root:root
        permissions: "0644"
        content: |
          [Unit]
          Description=JS2 smoke pai-sho boot diagnostics
          After=network-online.target k3s.service js2-pai-sho.service

          [Service]
          Type=oneshot
          ExecStartPre=/bin/sleep 90
          ExecStart=/usr/local/sbin/js2-pai-sho-diagnostics.sh

          [Install]
          WantedBy=multi-user.target
      runcmd:
      - systemctl daemon-reload
      - systemctl enable --now js2-pai-sho.service
      - systemctl enable --now js2-pai-sho-diagnostics.service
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

create_artifact_helper_cloud_init() {
  local output="$1"
  local kairos_ip="$2"
  local key_block

  key_block="$(sed 's/^/      /' "$SSH_PRIVATE_KEY")"

  cat >"$output" <<YAML
#cloud-config
package_update: true
packages:
  - ca-certificates
  - openssh-client
write_files:
  - path: /root/kairos_ssh_key
    owner: root:root
    permissions: "0600"
    content: |
${key_block}
  - path: /root/remote_collect.sh
    owner: root:root
    permissions: "0700"
    content: |
      #!/usr/bin/env bash
      set -uo pipefail
      echo JS2_REMOTE_PAI_SHO_DIAG_BEGIN
      hostname || true
      systemctl is-active k3s || true
      systemctl is-active js2-pai-sho || true
      ip -brief address || true
      for _ in \$(seq 1 90); do
        if [[ -x /var/lib/js2-pai-sho/pai-sho ]] && [[ -f /etc/rancher/k3s/k3s.yaml ]]; then
          ticket="\$(/var/lib/js2-pai-sho/pai-sho --socket /run/js2-pai-sho.sock ticket 2>/dev/null || true)"
          if [[ -n "\$ticket" ]]; then
            echo JS2_PAI_SHO_TICKET_BEGIN
            printf '%s\n' "\$ticket"
            echo JS2_PAI_SHO_TICKET_END
            echo JS2_K3S_KUBECONFIG_B64_BEGIN
            base64 /etc/rancher/k3s/k3s.yaml | tr -d '\n'
            echo
            echo JS2_K3S_KUBECONFIG_B64_END
            echo JS2_REMOTE_PAI_SHO_DIAG_END
            exit 0
          fi
        fi
        sleep 10
      done
      systemctl status k3s --no-pager || true
      systemctl status js2-pai-sho --no-pager || true
      journalctl -u k3s --no-pager -n 120 || true
      journalctl -u js2-pai-sho --no-pager -n 160 || true
      echo JS2_REMOTE_PAI_SHO_DIAG_END
      exit 1
  - path: /usr/local/sbin/js2-collect-pai-sho-artifacts.sh
    owner: root:root
    permissions: "0755"
    content: |
      #!/usr/bin/env bash
      set -euo pipefail
      exec >/dev/console 2>&1
      echo JS2_PAI_SHO_HELPER_BEGIN
      ssh_opts=(
        -i /root/kairos_ssh_key
        -o BatchMode=yes
        -o ConnectTimeout=10
        -o StrictHostKeyChecking=no
        -o UserKnownHostsFile=/dev/null
      )
      ssh_ready=0
      for _ in \$(seq 1 90); do
        if ssh "\${ssh_opts[@]}" "kairos@${kairos_ip}" true; then
          ssh_ready=1
          break
        fi
        sleep 10
      done
      if [[ "\$ssh_ready" != "1" ]]; then
        echo JS2_PAI_SHO_HELPER_SSH_TIMEOUT
        exit 1
      fi
      set +e
      ssh "\${ssh_opts[@]}" "kairos@${kairos_ip}" "sudo bash -s" < /root/remote_collect.sh
      status="\$?"
      set -e
      echo "JS2_PAI_SHO_HELPER_END status=\${status}"
      exit "\$status"
runcmd:
  - [ /usr/local/sbin/js2-collect-pai-sho-artifacts.sh ]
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
    --description "Disposable Kairos pai-sho smoke ${SMOKE_ID}" \
    --tag js2-central-hub-broker \
    --tag kairos-pai-sho-smoke \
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
    --description "Disposable Kairos pai-sho smoke boot volume ${SMOKE_ID}" \
    --property managed-by=js2-central-hub-broker \
    --property smoke-kind=kairos-pai-sho-smoke \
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
    --description "Disposable Kairos pai-sho smoke ${SMOKE_ID}" \
    --tag js2-central-hub-broker \
    --tag kairos-pai-sho-smoke \
    --property managed-by=js2-central-hub-broker \
    --property session-id="$SMOKE_ID" \
    --property ttl-hours=4 \
    "$helper_name" >/dev/null
  run_os "$openrc" server add volume "$helper_name" "$volume_name" >/dev/null
}

create_artifact_helper_vm() {
  local label="$1"
  local openrc="$2"
  local helper_name="$3"
  local sg_name="$4"
  local key_name="$5"
  local image="$6"
  local network="$7"
  local cloud_init="$8"

  info "Creating ${label} private-only artifact helper VM ${helper_name}"
  run_os "$openrc" server create \
    --wait \
    --flavor "$OPENSTACK_FLAVOR" \
    --image "$image" \
    --network "$network" \
    --security-group "$sg_name" \
    --key-name "$key_name" \
    --user-data "$cloud_init" \
    --description "Disposable Kairos pai-sho artifact helper ${SMOKE_ID}" \
    --tag js2-central-hub-broker \
    --tag kairos-pai-sho-smoke \
    --property managed-by=js2-central-hub-broker \
    --property session-id="$SMOKE_ID" \
    --property ttl-hours=4 \
    "$helper_name" >/dev/null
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
    --description "Disposable Kairos pai-sho smoke ${SMOKE_ID}" \
    --tag js2-central-hub-broker \
    --tag kairos-pai-sho-smoke \
    --property managed-by=js2-central-hub-broker \
    --property session-id="$SMOKE_ID" \
    --property ttl-hours=4 \
    "$server_name" >/dev/null
}

deploy_jupyterhub_smoke() {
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
    type: ClusterIP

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

  kubectl --kubeconfig "$TRA_KUBECONFIG" -n "$JUPYTERHUB_NAMESPACE" port-forward \
    --address 127.0.0.1 \
    "svc/proxy-public" \
    "${HUB_LOCAL_PORT}:80" >"$tmpdir/hub-port-forward.log" 2>&1 &
  HUB_PORT_FORWARD_PID="$!"
  HUB_URL="http://127.0.0.1:${HUB_LOCAL_PORT}"
  wait_for_hub_health "${HUB_URL}/hub/health" || {
    tail -n 120 "$tmpdir/hub-port-forward.log" >&2 || true
    die "Hub health endpoint did not become ready through kubectl port-forward"
  }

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
  if printf '%s\n' "$notebook_env" | grep -E '^(OS_|KUBECONFIG=|PAI_SHO_|IROH_|EDGEVPN_|AUTH_OUTPOST_REMOTE=|OUTPOST_PASSWORD=)' >/dev/null; then
    printf '%s\n' "$notebook_env" | grep -E '^(OS_|KUBECONFIG=|PAI_SHO_|IROH_|EDGEVPN_|AUTH_OUTPOST_REMOTE=|OUTPOST_PASSWORD=)' >&2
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
    [[ "$remaining" == "0" ]] && break
    sleep 2
  done

  remaining="$(kubectl --kubeconfig "$TRA_KUBECONFIG" -n "$JUPYTERHUB_NAMESPACE" get pod \
    -l "$USER_POD_SELECTOR" \
    -o json | jq '.items | length')"
  [[ "$remaining" == "0" ]] || die "single-user Pod still exists after stop"

  TRA_USER_POD_NAME="$user_pod_name"
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

for cmd in openstack jq curl ssh-keygen python3 docker kubectl helm tar base64 sed awk; do
  require_cmd "$cmd"
done

case ",${TARGET_PROJECTS}," in
  *,ccr,*|*,tra,*) ;;
  *) die "TARGET_PROJECTS must include ccr, tra, or both" ;;
esac

if [[ "$RUN_JUPYTERHUB_SMOKE" == "1" ]] && ! want_project tra; then
  die "RUN_JUPYTERHUB_SMOKE=1 requires TARGET_PROJECTS to include tra"
fi

docker version >/dev/null 2>&1 || die "docker daemon is not reachable"
docker manifest inspect "$KAIROS_IMAGE" >/dev/null || die "Kairos image tag is not available: ${KAIROS_IMAGE}"

tmpdir="$(mktemp -d)"
SSH_PRIVATE_KEY="$tmpdir/kairos_pai_sho_id_ed25519"
CCR_RAW_KUBECONFIG="$tmpdir/ccr-k3s.raw.yaml"
TRA_RAW_KUBECONFIG="$tmpdir/tra-k3s.raw.yaml"
CCR_KUBECONFIG="$tmpdir/ccr-k3s.yaml"
TRA_KUBECONFIG="$tmpdir/tra-k3s.yaml"
HUB_PORT_FORWARD_PID=""
PAI_SHO_PIDS=()
CCR_PAI_SHO_TICKET=""
TRA_PAI_SHO_TICKET=""
TRA_USER_POD_NAME=""

CCR_HOSTNAME="ccr190024-kairos-pai-sho-${SMOKE_ID}"
TRA_HOSTNAME="tra230023-kairos-pai-sho-${SMOKE_ID}"
CCR_SERVER_NAME="${RESOURCE_PREFIX}-${SMOKE_ID}-ccr"
TRA_SERVER_NAME="${RESOURCE_PREFIX}-${SMOKE_ID}-tra"
CCR_HELPER_SERVER_NAME="${RESOURCE_PREFIX}-${SMOKE_ID}-ccr-installer"
TRA_HELPER_SERVER_NAME="${RESOURCE_PREFIX}-${SMOKE_ID}-tra-installer"
CCR_ARTIFACT_HELPER_SERVER_NAME="${RESOURCE_PREFIX}-${SMOKE_ID}-ccr-artifacts"
TRA_ARTIFACT_HELPER_SERVER_NAME="${RESOURCE_PREFIX}-${SMOKE_ID}-tra-artifacts"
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
ccr_artifact_helper_created=0
tra_artifact_helper_created=0
ccr_security_group_created=0
tra_security_group_created=0
ccr_keypair_created=0
tra_keypair_created=0
ccr_volume_created=0
tra_volume_created=0

cleanup() {
  if [[ -n "$HUB_PORT_FORWARD_PID" ]]; then
    kill "$HUB_PORT_FORWARD_PID" >/dev/null 2>&1 || true
  fi
  for pid in "${PAI_SHO_PIDS[@]:-}"; do
    kill "$pid" >/dev/null 2>&1 || true
  done

  if [[ "$KEEP_TRA_RESOURCES" != "1" ]]; then
    if [[ "$tra_artifact_helper_created" == "1" ]]; then
      openstack_delete_if_present "$TRA_OPENRC" server "$TRA_ARTIFACT_HELPER_SERVER_NAME"
    fi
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
    if [[ "$ccr_artifact_helper_created" == "1" ]]; then
      openstack_delete_if_present "$CCR_OPENRC" server "$CCR_ARTIFACT_HELPER_SERVER_NAME"
    fi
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

info "Running read-only preflight for selected projects: ${TARGET_PROJECTS}"
if want_project ccr; then
  CCR_PREFLIGHT="$(preflight_project ccr "$CCR_OPENRC" "$CCR_PROJECT_NAME")"
  printf '%s\n' "$CCR_PREFLIGHT"
  CCR_IMAGE_ID="$(awk -F '\t' '$1 == "ccr" {print $4}' <<<"$CCR_PREFLIGHT")"
  CCR_NETWORK_ID="$(awk -F '\t' '$1 == "ccr" {print $5}' <<<"$CCR_PREFLIGHT")"
fi
if want_project tra; then
  TRA_PREFLIGHT="$(preflight_project tra "$TRA_OPENRC" "$TRA_PROJECT_NAME")"
  printf '%s\n' "$TRA_PREFLIGHT"
  TRA_IMAGE_ID="$(awk -F '\t' '$1 == "tra" {print $4}' <<<"$TRA_PREFLIGHT")"
  TRA_NETWORK_ID="$(awk -F '\t' '$1 == "tra" {print $5}' <<<"$TRA_PREFLIGHT")"
fi

info "Preflight OK: image=${OPENSTACK_IMAGE_NAME} flavor=${OPENSTACK_FLAVOR} network=${OPENSTACK_NETWORK_NAME} floating_ips=disabled"
if [[ "$PREFLIGHT_ONLY" == "1" ]]; then
  echo "Kairos pai-sho JupyterHub smoke preflight PASSED"
  exit 0
fi

if [[ "$OPENSTACK_SMOKE_CONFIRM" != "live-kairos-pai-sho" ]]; then
  die "set OPENSTACK_SMOKE_CONFIRM=live-kairos-pai-sho to allow live OpenStack mutation"
fi

install_pai_sho_local
"$PAI_SHO_BIN" --version

ssh-keygen -q -t ed25519 -N "" -f "$SSH_PRIVATE_KEY"
chmod 600 "$SSH_PRIVATE_KEY"
SSH_PUBLIC_KEY="$(tr -d '\n' <"${SSH_PRIVATE_KEY}.pub")"

if want_project ccr; then
  create_cloud_init "$tmpdir/ccr-cloud-init.yaml" "$CCR_HOSTNAME" "$SSH_PUBLIC_KEY" "$CCR_K3S_PORT"
  ccr_keypair_created=1
  ccr_security_group_created=1
  ccr_volume_created=1
  create_project_scaffold ccr "$CCR_OPENRC" "$CCR_SECURITY_GROUP_NAME" "$CCR_KEYPAIR_NAME" "$CCR_VOLUME_NAME"
  ccr_helper_created=1
  create_installer_vm ccr "$CCR_OPENRC" "$CCR_HELPER_SERVER_NAME" "$CCR_SECURITY_GROUP_NAME" "$CCR_KEYPAIR_NAME" "$CCR_IMAGE_ID" "$CCR_NETWORK_ID" "$CCR_VOLUME_NAME" "$tmpdir/ccr-cloud-init.yaml"
fi

if want_project tra; then
  create_cloud_init "$tmpdir/tra-cloud-init.yaml" "$TRA_HOSTNAME" "$SSH_PUBLIC_KEY" "$TRA_K3S_PORT"
  tra_keypair_created=1
  tra_security_group_created=1
  tra_volume_created=1
  create_project_scaffold tra "$TRA_OPENRC" "$TRA_SECURITY_GROUP_NAME" "$TRA_KEYPAIR_NAME" "$TRA_VOLUME_NAME"
  tra_helper_created=1
  create_installer_vm tra "$TRA_OPENRC" "$TRA_HELPER_SERVER_NAME" "$TRA_SECURITY_GROUP_NAME" "$TRA_KEYPAIR_NAME" "$TRA_IMAGE_ID" "$TRA_NETWORK_ID" "$TRA_VOLUME_NAME" "$tmpdir/tra-cloud-init.yaml"
fi

info "Waiting for Kairos attached-volume install markers"
if want_project ccr; then
  wait_for_console_marker ccr "$CCR_OPENRC" "$CCR_HELPER_SERVER_NAME" "JS2_KAIROS_VOLUME_INSTALL_DONE" "$KAIROS_INSTALL_TIMEOUT_SECONDS" || die "CCR Kairos volume install marker not found"
fi
if want_project tra; then
  wait_for_console_marker tra "$TRA_OPENRC" "$TRA_HELPER_SERVER_NAME" "JS2_KAIROS_VOLUME_INSTALL_DONE" "$KAIROS_INSTALL_TIMEOUT_SECONDS" || die "TRA Kairos volume install marker not found"
fi

info "Deleting installer VMs and waiting for boot volumes"
if want_project ccr; then
  openstack_delete_if_present "$CCR_OPENRC" server "$CCR_HELPER_SERVER_NAME"
  ccr_helper_created=0
  wait_for_volume_status "$CCR_OPENRC" "$CCR_VOLUME_NAME" available 600 || die "CCR Kairos boot volume did not become available"
  set_kairos_boot_volume_metadata "$CCR_OPENRC" "$CCR_VOLUME_NAME"
  ccr_server_created=1
  create_kairos_vm ccr "$CCR_OPENRC" "$CCR_SERVER_NAME" "$CCR_SECURITY_GROUP_NAME" "$CCR_KEYPAIR_NAME" "$CCR_NETWORK_ID" "$CCR_VOLUME_NAME"
  CCR_PRIVATE_IP="$(server_fixed_ip "$CCR_OPENRC" "$CCR_SERVER_NAME")"
  create_artifact_helper_cloud_init "$tmpdir/ccr-artifacts-cloud-init.yaml" "$CCR_PRIVATE_IP"
  ccr_artifact_helper_created=1
  create_artifact_helper_vm ccr "$CCR_OPENRC" "$CCR_ARTIFACT_HELPER_SERVER_NAME" "$CCR_SECURITY_GROUP_NAME" "$CCR_KEYPAIR_NAME" "$CCR_IMAGE_ID" "$CCR_NETWORK_ID" "$tmpdir/ccr-artifacts-cloud-init.yaml"
fi
if want_project tra; then
  openstack_delete_if_present "$TRA_OPENRC" server "$TRA_HELPER_SERVER_NAME"
  tra_helper_created=0
  wait_for_volume_status "$TRA_OPENRC" "$TRA_VOLUME_NAME" available 600 || die "TRA Kairos boot volume did not become available"
  set_kairos_boot_volume_metadata "$TRA_OPENRC" "$TRA_VOLUME_NAME"
  tra_server_created=1
  create_kairos_vm tra "$TRA_OPENRC" "$TRA_SERVER_NAME" "$TRA_SECURITY_GROUP_NAME" "$TRA_KEYPAIR_NAME" "$TRA_NETWORK_ID" "$TRA_VOLUME_NAME"
  TRA_PRIVATE_IP="$(server_fixed_ip "$TRA_OPENRC" "$TRA_SERVER_NAME")"
  create_artifact_helper_cloud_init "$tmpdir/tra-artifacts-cloud-init.yaml" "$TRA_PRIVATE_IP"
  tra_artifact_helper_created=1
  create_artifact_helper_vm tra "$TRA_OPENRC" "$TRA_ARTIFACT_HELPER_SERVER_NAME" "$TRA_SECURITY_GROUP_NAME" "$TRA_KEYPAIR_NAME" "$TRA_IMAGE_ID" "$TRA_NETWORK_ID" "$tmpdir/tra-artifacts-cloud-init.yaml"
fi

info "Waiting for pai-sho tickets and kubeconfigs from private artifact helper console logs"
if want_project ccr; then
  wait_for_pai_sho_artifacts ccr "$CCR_OPENRC" "$CCR_ARTIFACT_HELPER_SERVER_NAME" CCR_PAI_SHO_TICKET CCR_RAW_KUBECONFIG || die "CCR pai-sho ticket or kubeconfig not found"
  copy_rewritten_kubeconfig "$CCR_RAW_KUBECONFIG" "$CCR_K3S_PORT" "$CCR_KUBECONFIG"
  start_pai_sho_tunnel ccr "$CCR_PAI_SHO_TICKET" "$CCR_K3S_PORT" || die "CCR pai-sho tunnel did not expose local port ${CCR_K3S_PORT}"
  wait_for_k3s "$CCR_KUBECONFIG" || die "CCR K3s did not become Ready through pai-sho"
fi
if want_project tra; then
  wait_for_pai_sho_artifacts tra "$TRA_OPENRC" "$TRA_ARTIFACT_HELPER_SERVER_NAME" TRA_PAI_SHO_TICKET TRA_RAW_KUBECONFIG || die "TRA pai-sho ticket or kubeconfig not found"
  copy_rewritten_kubeconfig "$TRA_RAW_KUBECONFIG" "$TRA_K3S_PORT" "$TRA_KUBECONFIG"
  start_pai_sho_tunnel tra "$TRA_PAI_SHO_TICKET" "$TRA_K3S_PORT" || die "TRA pai-sho tunnel did not expose local port ${TRA_K3S_PORT}"
  wait_for_k3s "$TRA_KUBECONFIG" || die "TRA K3s did not become Ready through pai-sho"
fi

if [[ "$RUN_JUPYTERHUB_SMOKE" != "1" ]]; then
  echo "Kairos pai-sho K3s smoke PASSED"
  echo "Floating IPs: none"
  [[ "${ccr_server_created}" == "1" ]] && echo "CCR server: ${CCR_SERVER_NAME}"
  [[ "${tra_server_created}" == "1" ]] && echo "TRA server: ${TRA_SERVER_NAME}"
  echo "Cleanup: KEEP_CCR_RESOURCES=${KEEP_CCR_RESOURCES} KEEP_TRA_RESOURCES=${KEEP_TRA_RESOURCES}"
  exit 0
fi

deploy_jupyterhub_smoke

echo "Kairos pai-sho JupyterHub smoke PASSED"
echo "Floating IPs: none"
echo "TRA server: ${TRA_SERVER_NAME}"
echo "TRA local K3s API: https://127.0.0.1:${TRA_K3S_PORT}"
echo "TRA user Pod: ${TRA_USER_POD_NAME}"
echo "Notebook image: ${NOTEBOOK_IMAGE}"
echo "Cleanup: KEEP_CCR_RESOURCES=${KEEP_CCR_RESOURCES} KEEP_TRA_RESOURCES=${KEEP_TRA_RESOURCES}"
