#!/usr/bin/env bash
set -euo pipefail

OPENSTACK_SMOKE_CONFIRM="${OPENSTACK_SMOKE_CONFIRM:-}"
PREFLIGHT_ONLY="${PREFLIGHT_ONLY:-0}"
RESOURCE_PREFIX="${RESOURCE_PREFIX:-js2-freenet-river}"
SMOKE_ID="${SMOKE_ID:-$(date -u +%Y%m%d%H%M%S)}"
REQUEST_ID="${REQUEST_ID:-river-${SMOKE_ID}}"

CCR_OPENRC="${CCR_OPENRC:-$HOME/.config/openstack/app-cred-codex-ccr190024-openrc.sh}"
TRA_OPENRC="${TRA_OPENRC:-$HOME/.config/openstack/app-cred-codex-tra230023-openrc.sh}"
CCR_PROJECT_NAME="${CCR_PROJECT_NAME:-CCR190024}"
TRA_PROJECT_NAME="${TRA_PROJECT_NAME:-TRA230023}"
OPENSTACK_IMAGE_ID="${OPENSTACK_IMAGE_ID:-a29b47ac-6a01-4506-8751-367f6360f2f0}"
OPENSTACK_FLAVOR="${OPENSTACK_FLAVOR:-m3.medium}"
OPENSTACK_NETWORK_NAME="${OPENSTACK_NETWORK_NAME:-auto_allocated_network}"
CONSOLE_TIMEOUT_SECONDS="${CONSOLE_TIMEOUT_SECONDS:-5400}"
CONSOLE_POLL_SECONDS="${CONSOLE_POLL_SECONDS:-20}"
RIVER_WEBSOCKET_ATTEMPTS="${RIVER_WEBSOCKET_ATTEMPTS:-90}"
RIVER_WEBSOCKET_POLL_SECONDS="${RIVER_WEBSOCKET_POLL_SECONDS:-10}"
RIVER_INVITE_ACCEPT_ATTEMPTS="${RIVER_INVITE_ACCEPT_ATTEMPTS:-60}"
RIVER_INVITE_ACCEPT_POLL_SECONDS="${RIVER_INVITE_ACCEPT_POLL_SECONDS:-10}"
KEEP_CCR_RESOURCES="${KEEP_CCR_RESOURCES:-0}"
KEEP_TRA_RESOURCES="${KEEP_TRA_RESOURCES:-0}"

tmpdir=""

usage() {
  cat <<'USAGE'
Usage:
  OPENSTACK_SMOKE_CONFIRM=live-freenet-river \
    scripts/remote-freenet-river-transport-smoke.sh

Purpose:
  Create private-only Ubuntu Minimal VMs in CCR190024 and TRA230023, install
  Freenet and riverctl, create a River room on CCR, pass the disposable invite
  out of band through OpenStack console logs, then exchange desired-state and
  result JSON messages over River/Freenet.

Safety:
  - Requires OPENSTACK_SMOKE_CONFIRM=live-freenet-river for mutation.
  - Creates no floating IPs.
  - Sends no OpenStack credentials to VMs.
  - Creates one server, one port, and one no-ingress security group per project.
  - Cleans resources by default.

Environment:
  PREFLIGHT_ONLY=1              Read-only validation, no mutation.
  OPENSTACK_FLAVOR=m3.medium    Default 8-vCPU flavor for River build time.
  RIVER_INVITE_ACCEPT_ATTEMPTS=60  Retry invite accept for propagation.
  KEEP_CCR_RESOURCES=1          Keep CCR resources for diagnostics.
  KEEP_TRA_RESOURCES=1          Keep TRA resources for diagnostics.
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

require_uuid() {
  local name="$1"
  local value="$2"
  if [[ ! "$value" =~ ^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$ ]]; then
    die "${name} must be a pinned UUID, got: ${value:-<empty>}"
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

project_id() {
  local openrc="$1"
  run_os "$openrc" token issue -f value -c project_id
}

project_name() {
  local openrc="$1"
  local pid="$2"
  run_os "$openrc" project show "$pid" -f value -c name
}

network_id() {
  local openrc="$1"
  run_os "$openrc" network show "$OPENSTACK_NETWORK_NAME" -f json | jq -r '.id // .ID'
}

image_id() {
  local openrc="$1"
  run_os "$openrc" image show "$OPENSTACK_IMAGE_ID" -f json | jq -r '.id // .ID'
}

flavor_json() {
  local openrc="$1"
  run_os "$openrc" flavor show "$OPENSTACK_FLAVOR" -f json
}

quota_value() {
  local name_a="$1"
  local name_b="$2"
  jq -r --arg name_a "$name_a" --arg name_b "$name_b" 'if type == "object" then (.[$name_a] // .[$name_b] // empty) else empty end'
}

preflight_project() {
  local label="$1"
  local openrc="$2"
  local expected_name="$3"
  local pid pname iid nid fjson vcpus ram disk limits_json max_instances instances_used max_cores cores_used max_ram ram_used quota_json port_limit port_used

  [[ -f "$openrc" ]] || die "${label} OpenRC not found: ${openrc}"

  pid="$(project_id "$openrc")"
  pname="$(project_name "$openrc" "$pid")"
  [[ "$pname" == "$expected_name" ]] || die "${label} OpenRC scoped to unexpected project: expected=${expected_name} actual=${pname} id=${pid}"

  iid="$(image_id "$openrc")"
  require_uuid "${label} image id" "$iid"
  nid="$(network_id "$openrc")"
  require_uuid "${label} network id" "$nid"

  fjson="$(flavor_json "$openrc")"
  vcpus="$(jq -r '.vcpus // .VCPUs // ."VCPUs"' <<<"$fjson")"
  ram="$(jq -r '.ram // .RAM' <<<"$fjson")"
  disk="$(jq -r '.disk // .Disk' <<<"$fjson")"
  [[ "$vcpus" =~ ^[0-9]+$ ]] || die "${label} could not read flavor vCPU count"
  [[ "$ram" =~ ^[0-9]+$ ]] || die "${label} could not read flavor RAM"

  limits_json="$(run_os "$openrc" limits show --absolute -f json)"
  max_instances="$(json_value_by_name max_total_instances <<<"$limits_json")"
  instances_used="$(json_value_by_name total_instances_used <<<"$limits_json")"
  max_cores="$(json_value_by_name max_total_cores <<<"$limits_json")"
  cores_used="$(json_value_by_name total_cores_used <<<"$limits_json")"
  max_ram="$(json_value_by_name max_total_ram_size <<<"$limits_json")"
  ram_used="$(json_value_by_name total_ram_used <<<"$limits_json")"
  check_limit "${label} instances" "$max_instances" "$instances_used" 1
  check_limit "${label} cores" "$max_cores" "$cores_used" "$vcpus"
  check_limit "${label} ram" "$max_ram" "$ram_used" "$ram"

  quota_json="$(run_os "$openrc" quota show -f json)"
  port_limit="$(quota_value ports port <<<"$quota_json")"
  port_used="$(run_os "$openrc" port list -f json | jq 'length')"
  check_limit "${label} ports" "$port_limit" "$port_used" 1

  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$label" "$pname" "$pid" "$iid" "$nid" "$vcpus" "$ram" "$disk"
}

openstack_delete_if_present() {
  local openrc="$1"
  local kind="$2"
  local name_or_id="$3"

  case "$kind" in
    server)
      if run_os "$openrc" server show "$name_or_id" >/dev/null 2>&1; then
        run_os "$openrc" server delete --wait "$name_or_id" >/dev/null 2>&1 || true
      fi
      ;;
    port)
      if run_os "$openrc" port show "$name_or_id" >/dev/null 2>&1; then
        run_os "$openrc" port delete "$name_or_id" >/dev/null 2>&1 || true
      fi
      ;;
    security-group)
      if run_os "$openrc" security group show "$name_or_id" >/dev/null 2>&1; then
        run_os "$openrc" security group delete "$name_or_id" >/dev/null 2>&1 || true
      fi
      ;;
    *)
      die "unknown cleanup kind: ${kind}"
      ;;
  esac
}

create_common_script() {
  local role="$1"

  cat <<'SCRIPT'
#!/usr/bin/env bash
set -euo pipefail

river_path="/home/ubuntu/.cargo/bin:/home/ubuntu/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

fail_smoke() {
  echo "JS2_FREENET_RIVER_TRANSPORT_FAIL role=${ROLE} reason=$1"
  if [[ -f /tmp/river-websocket.out ]]; then
    echo "JS2_RIVER_WEBSOCKET_OUTPUT_BEGIN"
    tail -n 80 /tmp/river-websocket.out || true
    echo "JS2_RIVER_WEBSOCKET_OUTPUT_END"
  fi
  if [[ -f /tmp/js2-river-invite-accept.out ]]; then
    echo "JS2_RIVER_INVITE_ACCEPT_OUTPUT_BEGIN"
    tail -n 80 /tmp/js2-river-invite-accept.out || true
    echo "JS2_RIVER_INVITE_ACCEPT_OUTPUT_END"
  fi
  if [[ -f /tmp/js2-river-messages.out ]]; then
    echo "JS2_RIVER_MESSAGES_OUTPUT_BEGIN"
    tail -n 80 /tmp/js2-river-messages.out || true
    echo "JS2_RIVER_MESSAGES_OUTPUT_END"
  fi
  if [[ -f /var/log/js2-riverctl-install.log ]]; then
    echo "JS2_RIVERCTL_INSTALL_LOG_TAIL_BEGIN"
    tail -n 200 /var/log/js2-riverctl-install.log || true
    echo "JS2_RIVERCTL_INSTALL_LOG_TAIL_END"
  fi
  if [[ -f /home/ubuntu/riverctl.log ]]; then
    echo "JS2_RIVERCTL_LOG_TAIL_BEGIN"
    tail -n 200 /home/ubuntu/riverctl.log || true
    echo "JS2_RIVERCTL_LOG_TAIL_END"
  fi
  if [[ -f /home/ubuntu/freenet-network.log ]]; then
    echo "JS2_FREENET_NETWORK_LOG_TAIL_BEGIN"
    tail -n 200 /home/ubuntu/freenet-network.log || true
    echo "JS2_FREENET_NETWORK_LOG_TAIL_END"
  fi
  echo "JS2_FREENET_LISTEN_DIAGNOSTICS_BEGIN"
  ss -lntup || true
  echo "JS2_FREENET_LISTEN_DIAGNOSTICS_END"
  echo "JS2_FREENET_SYSTEMD_STATUS_BEGIN"
  systemctl status freenet --no-pager -l || true
  echo "JS2_FREENET_SYSTEMD_STATUS_END"
  echo "JS2_FREENET_JOURNAL_BEGIN"
  journalctl -u freenet --no-pager -n 240 || true
  echo "JS2_FREENET_JOURNAL_END"
  echo "JS2_FREENET_STATE_LOGS_BEGIN"
  find /home/ubuntu/.local/state/freenet -maxdepth 3 -type f -print 2>/dev/null || true
  find /home/ubuntu/.local/state/freenet -maxdepth 3 -type f -print 2>/dev/null | while read -r freenet_log; do
    echo "JS2_FREENET_STATE_LOG_FILE=${freenet_log}"
    tail -n 120 "$freenet_log" || true
  done
  echo "JS2_FREENET_STATE_LOGS_END"
  exit 1
}

riverctl_u() {
  runuser -u ubuntu -- env HOME=/home/ubuntu PATH="$river_path" RIVERCTL_LOG_FILE=/home/ubuntu/riverctl.log riverctl "$@"
}

freenet_processes() {
  pgrep -af freenet | grep -v 'js2-freenet' | grep -v grep || true
}

freenet_process_running() {
  [[ -n "$(freenet_processes)" ]]
}

fix_ubuntu_ownership() {
  chown -R ubuntu:ubuntu /home/ubuntu/.local /home/ubuntu/.config /home/ubuntu/.cache /home/ubuntu/.cargo 2>/dev/null || true
}

freenet_service_active() {
  systemctl is-active --quiet freenet 2>/dev/null
}

wait_freenet_running() {
  for _ in $(seq 1 24); do
    freenet_processes
    if freenet_process_running || freenet_service_active; then
      return 0
    fi
    sleep 5
  done
  return 1
}

install_freenet() {
  echo "JS2_FREENET_ALPHA_NOTES_DOCUMENTED auto_updates telemetry do_not_use_sensitive"
  echo "JS2_FREENET_INSTALL_BEGIN role=${ROLE}"
  if ! id ubuntu >/dev/null 2>&1; then
    useradd -m -s /bin/bash ubuntu
  fi
  install -d -o ubuntu -g ubuntu /home/ubuntu/.local/bin
  set +e
  runuser -u ubuntu -- env HOME=/home/ubuntu PATH="$river_path" bash -lc 'curl -fsSL https://freenet.org/install.sh -o /tmp/freenet-install.sh && timeout 900 sh /tmp/freenet-install.sh'
  install_status="$?"
  set -e
  echo "JS2_FREENET_USER_INSTALL_STATUS=${install_status}"

  freenet_bin=""
  for candidate in /home/ubuntu/.local/bin/freenet /usr/local/bin/freenet /usr/bin/freenet; do
    if [[ -x "$candidate" ]]; then
      freenet_bin="$candidate"
      break
    fi
  done
  if [[ -z "$freenet_bin" ]] && command -v freenet >/dev/null 2>&1; then
    freenet_bin="$(command -v freenet)"
  fi
  [[ -n "$freenet_bin" ]] || fail_smoke no_freenet_binary
  fix_ubuntu_ownership
  echo "JS2_FREENET_BIN=${freenet_bin}"

  echo "JS2_FREENET_VERSION_BEGIN"
  "$freenet_bin" --version
  echo "JS2_FREENET_VERSION_OK"
  echo "JS2_FREENET_VERSION_END"

  set +e
  runuser -u ubuntu -- env HOME=/home/ubuntu PATH="$river_path" freenet service restart
  if wait_freenet_running; then
    pgrep_status=0
  else
    pgrep_status=1
  fi
  set -e

  if [[ "$pgrep_status" != "0" ]]; then
    echo "JS2_FREENET_MANUAL_NETWORK_FALLBACK_BEGIN"
    set +e
    fix_ubuntu_ownership
    runuser -u ubuntu -- env HOME=/home/ubuntu PATH="$river_path" bash -lc 'nohup freenet network >"$HOME/freenet-network.log" 2>&1 &'
    if wait_freenet_running; then
      pgrep_status=0
    else
      pgrep_status=1
    fi
    set -e
    echo "JS2_FREENET_MANUAL_NETWORK_FALLBACK_END"
  fi

  if [[ "$pgrep_status" != "0" ]]; then
    echo "JS2_FREENET_SYSTEM_FALLBACK_BEGIN"
    set +e
    fix_ubuntu_ownership
    runuser -u ubuntu -- env HOME=/home/ubuntu PATH="$river_path" sudo env HOME=/home/ubuntu PATH="$river_path" freenet service install --system
    fix_ubuntu_ownership
    systemctl restart freenet
    if wait_freenet_running; then
      pgrep_status=0
    else
      pgrep_status=1
    fi
    set -e
    echo "JS2_FREENET_SYSTEM_FALLBACK_END"
  fi
  [[ "$pgrep_status" == "0" ]] || fail_smoke freenet_process_not_running
  echo "JS2_FREENET_SERVICE_OK"
}

install_riverctl() {
  echo "JS2_RIVERCTL_INSTALL_BEGIN role=${ROLE}"
  if ! runuser -u ubuntu -- env HOME=/home/ubuntu PATH="$river_path" bash -lc 'command -v rustup' >/dev/null 2>&1; then
    if ! timeout 900 runuser -u ubuntu -- env HOME=/home/ubuntu PATH="$river_path" bash -lc 'curl --proto "=https" --tlsv1.2 -fsSL https://sh.rustup.rs | sh -s -- -y --profile minimal --default-toolchain stable' >/var/log/js2-rustup-install.log 2>&1; then
      echo "JS2_RUSTUP_INSTALL_LOG_TAIL_BEGIN"
      tail -n 200 /var/log/js2-rustup-install.log || true
      echo "JS2_RUSTUP_INSTALL_LOG_TAIL_END"
      fail_smoke rustup_install_failed
    fi
  fi
  echo "JS2_RUST_VERSION_BEGIN"
  runuser -u ubuntu -- env HOME=/home/ubuntu PATH="$river_path" bash -lc 'rustc --version && cargo --version'
  echo "JS2_RUST_VERSION_OK"
  echo "JS2_RUST_VERSION_END"

  if ! runuser -u ubuntu -- env HOME=/home/ubuntu PATH="$river_path" bash -lc 'command -v riverctl' >/dev/null 2>&1; then
    install -o ubuntu -g ubuntu -d /home/ubuntu/.cargo /home/ubuntu/.cargo/bin
    if ! timeout 2700 runuser -u ubuntu -- env HOME=/home/ubuntu PATH="$river_path" CARGO_NET_RETRY=5 bash -lc 'cargo install riverctl' >/var/log/js2-riverctl-install.log 2>&1; then
      fail_smoke riverctl_install_failed
    fi
  fi
  echo "JS2_RIVERCTL_VERSION_BEGIN"
  riverctl_u --version
  echo "JS2_RIVERCTL_VERSION_OK"
  echo "JS2_RIVERCTL_VERSION_END"
}

wait_river_websocket() {
  echo "JS2_RIVER_WEBSOCKET_WAIT_BEGIN role=${ROLE}"
  for _ in $(seq 1 "$RIVER_WEBSOCKET_ATTEMPTS"); do
    if riverctl_u debug websocket >/tmp/river-websocket.out 2>&1; then
      cat /tmp/river-websocket.out
      echo "JS2_RIVER_WEBSOCKET_OK"
      return 0
    fi
    sleep "$RIVER_WEBSOCKET_POLL_SECONDS"
  done
  cat /tmp/river-websocket.out || true
  fail_smoke river_websocket_unavailable
}

republish_room() {
  local room_owner_vk="$1"
  echo "JS2_RIVER_ROOM_REPUBLISH_BEGIN role=${ROLE}"
  if riverctl_u room republish "$room_owner_vk" >/tmp/js2-river-room-republish.out 2>&1; then
    cat /tmp/js2-river-room-republish.out
    echo "JS2_RIVER_ROOM_REPUBLISH_OK role=${ROLE}"
    return 0
  fi
  cat /tmp/js2-river-room-republish.out || true
  echo "JS2_RIVER_ROOM_REPUBLISH_FAILED role=${ROLE}"
  return 1
}

extract_room_key() {
  python3 - "$1" <<'PY'
import json
import re
import sys

text = open(sys.argv[1], encoding="utf-8", errors="replace").read()

def walk(value, path=""):
    if isinstance(value, dict):
        for key, item in value.items():
            yield from walk(item, f"{path}.{key}" if path else str(key))
    elif isinstance(value, list):
        for index, item in enumerate(value):
            yield from walk(item, f"{path}[{index}]")
    else:
        yield path, value

try:
    data = json.loads(text)
except Exception:
    data = None

if data is not None:
    matches = []
    for path, value in walk(data):
        if isinstance(value, str) and len(value) >= 32 and re.fullmatch(r"[1-9A-HJ-NP-Za-km-z]+", value):
            score = 0
            lower = path.lower()
            if "owner" in lower:
                score += 5
            if "room" in lower:
                score += 3
            if "vk" in lower or "key" in lower:
                score += 2
            matches.append((score, value))
    if matches:
        print(sorted(matches, reverse=True)[0][1])
        raise SystemExit(0)

for line in text.splitlines():
    if "owner" in line.lower() or "room" in line.lower():
        match = re.search(r"[1-9A-HJ-NP-Za-km-z]{32,}", line)
        if match:
            print(match.group(0))
            raise SystemExit(0)

match = re.search(r"[1-9A-HJ-NP-Za-km-z]{32,}", text)
if match:
    print(match.group(0))
PY
}

extract_invite_code() {
  python3 - "$1" <<'PY'
import json
import re
import sys

text = open(sys.argv[1], encoding="utf-8", errors="replace").read()

def walk(value, path=""):
    if isinstance(value, dict):
        for key, item in value.items():
            yield from walk(item, f"{path}.{key}" if path else str(key))
    elif isinstance(value, list):
        for index, item in enumerate(value):
            yield from walk(item, f"{path}[{index}]")
    else:
        yield path, value

try:
    data = json.loads(text)
except Exception:
    data = None

if data is not None:
    matches = []
    for path, value in walk(data):
        if isinstance(value, str) and len(value) >= 20:
            score = 0
            lower = path.lower()
            if "invite" in lower:
                score += 5
            if "code" in lower or "token" in lower:
                score += 3
            matches.append((score, len(value), value))
    if matches:
        print(sorted(matches, reverse=True)[0][2])
        raise SystemExit(0)

lines = [line.strip() for line in text.splitlines() if line.strip()]
lines = [line for line in lines if not line.lower().startswith(("created", "invite", "warning", "error"))]
if lines:
    print(max(lines, key=len))
    raise SystemExit(0)

match = re.search(r"\\S{20,}", text)
if match:
    print(match.group(0))
PY
}
SCRIPT

  printf '\nROLE=%q\n' "$role"
  printf 'RIVER_WEBSOCKET_ATTEMPTS=%q\n' "$RIVER_WEBSOCKET_ATTEMPTS"
  printf 'RIVER_WEBSOCKET_POLL_SECONDS=%q\n' "$RIVER_WEBSOCKET_POLL_SECONDS"
  printf 'RIVER_INVITE_ACCEPT_ATTEMPTS=%q\n' "$RIVER_INVITE_ACCEPT_ATTEMPTS"
  printf 'RIVER_INVITE_ACCEPT_POLL_SECONDS=%q\n' "$RIVER_INVITE_ACCEPT_POLL_SECONDS"
}

create_ccr_cloud_init() {
  local path="$1"
  local common_script
  common_script="$(create_common_script ccr | sed 's/^/      /')"

  cat >"$path" <<YAML
#cloud-config
package_update: true
packages:
  - build-essential
  - ca-certificates
  - curl
  - iproute2
  - jq
  - libssl-dev
  - lsof
  - pkg-config
  - procps
  - python3
  - sudo
write_files:
  - path: /usr/local/lib/js2-freenet-river-common.sh
    owner: root:root
    permissions: "0755"
    content: |
${common_script}
  - path: /usr/local/sbin/js2-freenet-river-ccr.sh
    owner: root:root
    permissions: "0755"
    content: |
      #!/usr/bin/env bash
      set -euo pipefail
      exec >/dev/console 2>&1
      # shellcheck disable=SC1091
      source /usr/local/lib/js2-freenet-river-common.sh
      echo "JS2_FREENET_RIVER_TRANSPORT_BEGIN role=ccr request_id=${REQUEST_ID}"
      install_freenet
      install_riverctl
      wait_river_websocket

      room_output=/tmp/js2-river-room-create.out
      if ! riverctl_u -f json room create --name "JS2 Freenet River ${SMOKE_ID}" --nickname ccr >"\$room_output" 2>&1; then
        riverctl_u room create --name "JS2 Freenet River ${SMOKE_ID}" --nickname ccr >"\$room_output" 2>&1 || fail_smoke room_create_failed
      fi
      cat "\$room_output"
      room_owner_vk="\$(extract_room_key "\$room_output")"
      [[ -n "\$room_owner_vk" ]] || fail_smoke room_owner_vk_missing
      echo "JS2_RIVER_ROOM_OWNER_VK=\${room_owner_vk}"

      invite_output=/tmp/js2-river-invite-create.out
      if ! riverctl_u -f json invite create "\$room_owner_vk" >"\$invite_output" 2>&1; then
        riverctl_u invite create "\$room_owner_vk" >"\$invite_output" 2>&1 || fail_smoke invite_create_failed
      fi
      invite_code="\$(extract_invite_code "\$invite_output")"
      [[ -n "\$invite_code" ]] || fail_smoke invite_code_missing
      republish_room "\$room_owner_vk" || true
      echo "JS2_RIVER_INVITE_CODE_BEGIN"
      printf '%s\\n' "\$invite_code"
      echo "JS2_RIVER_INVITE_CODE_END"
      echo "JS2_RIVER_INVITE_READY"

      echo "JS2_RIVER_WAIT_DESIRED_STATE_BEGIN request_id=${REQUEST_ID}"
      for attempt in \$(seq 1 180); do
        riverctl_u message list "\$room_owner_vk" >/tmp/js2-river-messages.out 2>&1 || true
        if grep -Fq '"js2_smoke_type":"desired-state"' /tmp/js2-river-messages.out && grep -Fq '"request_id":"${REQUEST_ID}"' /tmp/js2-river-messages.out; then
          echo "JS2_RIVER_DESIRED_STATE_RECEIVED request_id=${REQUEST_ID}"
          break
        fi
        if (( attempt % 6 == 0 )); then
          republish_room "\$room_owner_vk" || true
        fi
        sleep 10
      done
      grep -Fq '"js2_smoke_type":"desired-state"' /tmp/js2-river-messages.out || fail_smoke desired_state_not_received
      grep -Fq '"request_id":"${REQUEST_ID}"' /tmp/js2-river-messages.out || fail_smoke desired_state_request_id_not_received

      result='{"js2_smoke_type":"result","request_id":"${REQUEST_ID}","status":"accepted","spawn_allowed":true,"no_floating_ip":true,"handled_by":"ccr"}'
      riverctl_u message send "\$room_owner_vk" "\$result" || fail_smoke result_send_failed
      echo "JS2_RIVER_RESULT_SENT request_id=${REQUEST_ID}"
      echo "JS2_FREENET_RIVER_TRANSPORT_PASS role=ccr request_id=${REQUEST_ID}"
runcmd:
  - [ /usr/local/sbin/js2-freenet-river-ccr.sh ]
YAML
}

create_tra_cloud_init() {
  local path="$1"
  local invite_code="$2"
  local room_owner_vk="$3"
  local common_script invite_code_b64
  common_script="$(create_common_script tra | sed 's/^/      /')"
  invite_code_b64="$(printf '%s' "$invite_code" | base64 -w0)"

  cat >"$path" <<YAML
#cloud-config
package_update: true
packages:
  - build-essential
  - ca-certificates
  - curl
  - iproute2
  - jq
  - libssl-dev
  - lsof
  - pkg-config
  - procps
  - python3
  - sudo
write_files:
  - path: /usr/local/lib/js2-freenet-river-common.sh
    owner: root:root
    permissions: "0755"
    content: |
${common_script}
  - path: /etc/js2-freenet-river.env
    owner: root:root
    permissions: "0600"
    content: |
      REQUEST_ID=${REQUEST_ID}
      ROOM_OWNER_VK=${room_owner_vk}
      INVITE_CODE_B64=${invite_code_b64}
  - path: /usr/local/sbin/js2-freenet-river-tra.sh
    owner: root:root
    permissions: "0755"
    content: |
      #!/usr/bin/env bash
      set -euo pipefail
      exec >/dev/console 2>&1
      # shellcheck disable=SC1091
      source /usr/local/lib/js2-freenet-river-common.sh
      # shellcheck disable=SC1091
      source /etc/js2-freenet-river.env
      invite_code="\$(printf '%s' "\$INVITE_CODE_B64" | base64 -d)"
      echo "JS2_FREENET_RIVER_TRANSPORT_BEGIN role=tra request_id=\${REQUEST_ID}"
      install_freenet
      install_riverctl
      wait_river_websocket

      echo "JS2_RIVER_INVITE_ACCEPT_BEGIN request_id=\${REQUEST_ID}"
      invite_accept_status=1
      for attempt in \$(seq 1 "\$RIVER_INVITE_ACCEPT_ATTEMPTS"); do
        if riverctl_u invite accept --nickname tra "\$invite_code" >/tmp/js2-river-invite-accept.out 2>&1; then
          invite_accept_status=0
          break
        fi
        if riverctl_u invite accept "\$invite_code" >/tmp/js2-river-invite-accept.out 2>&1; then
          invite_accept_status=0
          break
        fi
        echo "JS2_RIVER_INVITE_ACCEPT_RETRY attempt=\${attempt}"
        tail -n 20 /tmp/js2-river-invite-accept.out || true
        sleep "\$RIVER_INVITE_ACCEPT_POLL_SECONDS"
      done
      [[ "\$invite_accept_status" == "0" ]] || fail_smoke invite_accept_failed
      cat /tmp/js2-river-invite-accept.out
      echo "JS2_RIVER_INVITE_ACCEPT_OK"
      riverctl_u room list || true

      desired='{"js2_smoke_type":"desired-state","request_id":"'"\${REQUEST_ID}"'","action":"noop-spawn","project":"TRA230023","no_floating_ip":true,"requested_by":"tra"}'
      riverctl_u message send "\$ROOM_OWNER_VK" "\$desired" || fail_smoke desired_state_send_failed
      echo "JS2_RIVER_DESIRED_STATE_SENT request_id=\${REQUEST_ID}"

      echo "JS2_RIVER_WAIT_RESULT_BEGIN request_id=\${REQUEST_ID}"
      for _ in \$(seq 1 180); do
        riverctl_u message list "\$ROOM_OWNER_VK" >/tmp/js2-river-messages.out 2>&1 || true
        if grep -Fq '"js2_smoke_type":"result"' /tmp/js2-river-messages.out && grep -Fq '"request_id":"'"${REQUEST_ID}"'"' /tmp/js2-river-messages.out; then
          echo "JS2_RIVER_RESULT_RECEIVED request_id=\${REQUEST_ID}"
          break
        fi
        sleep 10
      done
      grep -Fq '"js2_smoke_type":"result"' /tmp/js2-river-messages.out || fail_smoke result_not_received
      grep -Fq '"request_id":"'"${REQUEST_ID}"'"' /tmp/js2-river-messages.out || fail_smoke result_request_id_not_received
      echo "JS2_FREENET_RIVER_TRANSPORT_PASS role=tra request_id=\${REQUEST_ID}"
runcmd:
  - [ /usr/local/sbin/js2-freenet-river-tra.sh ]
YAML
}

declare -A OPENRCS PROJECT_NAMES IMAGE_IDS NETWORK_IDS SERVER_NAMES PORT_NAMES SG_NAMES SERVER_IDS PORT_IDS KEEP_FLAGS

init_project_maps() {
  OPENRCS[ccr]="$CCR_OPENRC"
  OPENRCS[tra]="$TRA_OPENRC"
  PROJECT_NAMES[ccr]="$CCR_PROJECT_NAME"
  PROJECT_NAMES[tra]="$TRA_PROJECT_NAME"
  KEEP_FLAGS[ccr]="$KEEP_CCR_RESOURCES"
  KEEP_FLAGS[tra]="$KEEP_TRA_RESOURCES"

  for label in ccr tra; do
    SERVER_NAMES[$label]="${RESOURCE_PREFIX}-${SMOKE_ID}-${label}-server"
    PORT_NAMES[$label]="${RESOURCE_PREFIX}-${SMOKE_ID}-${label}-port"
    SG_NAMES[$label]="${RESOURCE_PREFIX}-${SMOKE_ID}-${label}-sg"
  done
}

cleanup_project() {
  local label="$1"
  local openrc="${OPENRCS[$label]}"
  if [[ "${KEEP_FLAGS[$label]}" == "1" ]]; then
    info "Keeping ${label} resources for diagnostics"
    return 0
  fi
  if [[ -n "${SERVER_IDS[$label]:-}" ]]; then
    openstack_delete_if_present "$openrc" server "${SERVER_IDS[$label]}"
  elif [[ -n "${SERVER_NAMES[$label]:-}" ]]; then
    openstack_delete_if_present "$openrc" server "${SERVER_NAMES[$label]}"
  fi
  if [[ -n "${PORT_IDS[$label]:-}" ]]; then
    openstack_delete_if_present "$openrc" port "${PORT_IDS[$label]}"
  elif [[ -n "${PORT_NAMES[$label]:-}" ]]; then
    openstack_delete_if_present "$openrc" port "${PORT_NAMES[$label]}"
  fi
  if [[ -n "${SG_NAMES[$label]:-}" ]]; then
    openstack_delete_if_present "$openrc" security-group "${SG_NAMES[$label]}"
  fi
}

cleanup() {
  cleanup_project tra
  cleanup_project ccr
  if [[ -n "$tmpdir" ]]; then
    rm -rf "$tmpdir"
  fi
}

create_project_resources() {
  local label="$1"
  local user_data="$2"
  local openrc="${OPENRCS[$label]}"
  local port_json server_json

  info "Creating ${label} private-only Freenet River VM"
  run_os "$openrc" security group create \
    --description "Disposable Freenet River transport smoke ${SMOKE_ID}" \
    --tag js2-freenet-river \
    --tag freenet-river-smoke \
    -f json \
    "${SG_NAMES[$label]}" >/dev/null

  port_json="$(run_os "$openrc" port create \
    --network "${NETWORK_IDS[$label]}" \
    --security-group "${SG_NAMES[$label]}" \
    --description "Disposable Freenet River transport smoke ${SMOKE_ID}" \
    --tag js2-freenet-river \
    --tag freenet-river-smoke \
    -f json \
    "${PORT_NAMES[$label]}")"
  PORT_IDS[$label]="$(jq -r '.id // .ID' <<<"$port_json")"

  server_json="$(run_os "$openrc" server create \
    --wait \
    --flavor "$OPENSTACK_FLAVOR" \
    --image "${IMAGE_IDS[$label]}" \
    --nic "port-id=${PORT_IDS[$label]}" \
    --user-data "$user_data" \
    --description "Disposable Freenet River transport smoke ${SMOKE_ID}" \
    --tag js2-freenet-river \
    --tag freenet-river-smoke \
    --property managed-by=js2-freenet-river-transport-smoke \
    --property session-id="$SMOKE_ID" \
    --property project-label="$label" \
    -f json \
    "${SERVER_NAMES[$label]}")"
  SERVER_IDS[$label]="$(jq -r '.id // .ID' <<<"$server_json")"

  require_uuid "${label} port id" "${PORT_IDS[$label]}"
  require_uuid "${label} server id" "${SERVER_IDS[$label]}"
  verify_no_floating_ip "$label"
  info "${label} created server=${SERVER_IDS[$label]} port=${PORT_IDS[$label]} security_group=${SG_NAMES[$label]} floating_ips=none"
}

verify_no_floating_ip() {
  local label="$1"
  local fips
  fips="$(run_os "${OPENRCS[$label]}" floating ip list --port "${PORT_IDS[$label]}" -f json | jq 'length')"
  [[ "$fips" == "0" ]] || die "${label} has unexpected floating IPs attached to ${PORT_IDS[$label]}"
}

console_log() {
  local openrc="$1"
  local server="$2"
  run_os "$openrc" console log show "$server" --lines 50000 2>/dev/null || true
}

wait_for_console_block() {
  local label="$1"
  local start_marker="$2"
  local end_marker="$3"
  local output_var="$4"
  local openrc="${OPENRCS[$label]}"
  local server="${SERVER_IDS[$label]}"
  local attempts=$(( (CONSOLE_TIMEOUT_SECONDS + CONSOLE_POLL_SECONDS - 1) / CONSOLE_POLL_SECONDS ))
  local log_path="${tmpdir}/${label}-console.log"
  local value

  info "Polling ${label} console for ${start_marker}"
  for _ in $(seq 1 "$attempts"); do
    console_log "$openrc" "$server" >"$log_path"
    if rg -q 'JS2_FREENET_RIVER_TRANSPORT_FAIL' "$log_path"; then
      print_failure_context "$log_path"
      tail -n 240 "$log_path" >&2
      die "${label} Freenet River transport failed"
    fi
    value="$(awk -v start="$start_marker" -v end="$end_marker" '
      $0 == start {capture=1; next}
      $0 == end {capture=0}
      capture {print}
    ' "$log_path" | tail -n 1)"
    if [[ -n "$value" ]]; then
      printf -v "$output_var" '%s' "$value"
      return 0
    fi
    sleep "$CONSOLE_POLL_SECONDS"
  done

  tail -n 240 "$log_path" >&2 || true
  die "${label} timed out waiting for ${start_marker}"
}

wait_for_transport_pass() {
  local label="$1"
  local openrc="${OPENRCS[$label]}"
  local server="${SERVER_IDS[$label]}"
  local attempts=$(( (CONSOLE_TIMEOUT_SECONDS + CONSOLE_POLL_SECONDS - 1) / CONSOLE_POLL_SECONDS ))
  local log_path="${tmpdir}/${label}-console.log"

  info "Polling ${label} console for Freenet River pass marker"
  for _ in $(seq 1 "$attempts"); do
    console_log "$openrc" "$server" >"$log_path"
    if rg -q 'JS2_FREENET_RIVER_TRANSPORT_FAIL' "$log_path"; then
      print_failure_context "$log_path"
      tail -n 240 "$log_path" >&2
      die "${label} Freenet River transport failed"
    fi
    if rg -q "JS2_FREENET_RIVER_TRANSPORT_PASS role=${label} request_id=${REQUEST_ID}" "$log_path"; then
      rg 'JS2_(FREENET_VERSION_OK|RIVERCTL_VERSION_OK|RIVER_WEBSOCKET_OK|RIVER_(DESIRED_STATE_RECEIVED|DESIRED_STATE_SENT|RESULT_SENT|RESULT_RECEIVED)|FREENET_RIVER_TRANSPORT_PASS)' "$log_path" || true
      return 0
    fi
    sleep "$CONSOLE_POLL_SECONDS"
  done

  tail -n 240 "$log_path" >&2 || true
  die "${label} timed out waiting for JS2_FREENET_RIVER_TRANSPORT_PASS"
}

print_failure_context() {
  local log_path="$1"
  {
    echo "JS2_FAILURE_CONTEXT_BEGIN"
    rg 'JS2_(FREENET_RIVER_TRANSPORT_FAIL|RIVER_WEBSOCKET_OUTPUT|RIVER_INVITE_ACCEPT|RIVER_MESSAGES|RIVER_ROOM_REPUBLISH|RIVERCTL_VERSION|FREENET_VERSION|RIVER_WEBSOCKET_OK)' "$log_path" || true
    echo "JS2_FAILURE_CONTEXT_END"
  } >&2
}

readback_empty() {
  local label="$1"
  local openrc="${OPENRCS[$label]}"
  local servers ports sgs
  servers="$(run_os "$openrc" server list --name "${RESOURCE_PREFIX}-${SMOKE_ID}-${label}" -f json | jq 'length')"
  ports="$(run_os "$openrc" port list --name "${RESOURCE_PREFIX}-${SMOKE_ID}-${label}" -f json | jq 'length')"
  sgs="$(run_os "$openrc" security group list -f json | jq --arg prefix "${RESOURCE_PREFIX}-${SMOKE_ID}-${label}" '[.[] | select((.Name // .name // "") | startswith($prefix))] | length')"
  [[ "$servers" == "0" ]] || die "${label} cleanup read-back found ${servers} servers"
  [[ "$ports" == "0" ]] || die "${label} cleanup read-back found ${ports} ports"
  [[ "$sgs" == "0" ]] || die "${label} cleanup read-back found ${sgs} security groups"
  info "${label} cleanup read-back empty for prefix ${RESOURCE_PREFIX}-${SMOKE_ID}-${label}"
}

main() {
  local preflight ccr_invite ccr_room

  if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    usage
    exit 0
  fi

  require_cmd openstack
  require_cmd jq
  require_cmd rg
  require_uuid OPENSTACK_IMAGE_ID "$OPENSTACK_IMAGE_ID"
  init_project_maps

  info "Running read-only preflight for CCR and TRA"
  for label in ccr tra; do
    preflight="$(preflight_project "$label" "${OPENRCS[$label]}" "${PROJECT_NAMES[$label]}")"
    printf '%s\n' "$preflight"
    IMAGE_IDS[$label]="$(awk -F '\t' '{print $4}' <<<"$preflight")"
    NETWORK_IDS[$label]="$(awk -F '\t' '{print $5}' <<<"$preflight")"
  done
  info "Preflight OK: image=${OPENSTACK_IMAGE_ID} flavor=${OPENSTACK_FLAVOR} network=${OPENSTACK_NETWORK_NAME} floating_ips=disabled"

  if [[ "$PREFLIGHT_ONLY" == "1" ]]; then
    echo "Freenet River transport OpenStack smoke preflight PASSED"
    exit 0
  fi

  [[ "$OPENSTACK_SMOKE_CONFIRM" == "live-freenet-river" ]] || die "set OPENSTACK_SMOKE_CONFIRM=live-freenet-river to allow live OpenStack mutation"

  tmpdir="$(mktemp -d)"
  trap cleanup EXIT

  create_ccr_cloud_init "$tmpdir/ccr-cloud-init.yaml"
  create_project_resources ccr "$tmpdir/ccr-cloud-init.yaml"
  wait_for_console_block ccr "JS2_RIVER_INVITE_CODE_BEGIN" "JS2_RIVER_INVITE_CODE_END" ccr_invite
  console_log "$CCR_OPENRC" "${SERVER_IDS[ccr]}" >"$tmpdir/ccr-console.log"
  ccr_room="$(awk -F= '/^JS2_RIVER_ROOM_OWNER_VK=/{print $2}' "$tmpdir/ccr-console.log" | tail -n 1)"
  [[ -n "$ccr_room" ]] || die "CCR room owner VK missing from console"
  info "CCR River room and disposable invite are ready"

  create_tra_cloud_init "$tmpdir/tra-cloud-init.yaml" "$ccr_invite" "$ccr_room"
  create_project_resources tra "$tmpdir/tra-cloud-init.yaml"

  wait_for_transport_pass tra
  wait_for_transport_pass ccr
  verify_no_floating_ip ccr
  verify_no_floating_ip tra

  cleanup
  trap - EXIT
  for label in ccr tra; do
    if [[ "${KEEP_FLAGS[$label]}" != "1" ]]; then
      readback_empty "$label"
      echo "SUMMARY ${label} server=${SERVER_IDS[$label]} port=${PORT_IDS[$label]} security_group=${SG_NAMES[$label]} prefix=${RESOURCE_PREFIX}-${SMOKE_ID}-${label}"
    fi
  done
  rm -rf "$tmpdir"
  tmpdir=""
  echo "Freenet River transport OpenStack smoke PASSED"
}

main "$@"
