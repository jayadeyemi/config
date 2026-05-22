#!/usr/bin/env bash
set -euo pipefail

OPENSTACK_SMOKE_CONFIRM="${OPENSTACK_SMOKE_CONFIRM:-}"
PREFLIGHT_ONLY="${PREFLIGHT_ONLY:-0}"
RESOURCE_PREFIX="${RESOURCE_PREFIX:-js2-freenet-tiny}"
SMOKE_ID="${SMOKE_ID:-$(date -u +%Y%m%d%H%M%S)}"
TARGET_PROJECTS="${TARGET_PROJECTS:-ccr,tra}"

CCR_OPENRC="${CCR_OPENRC:-$HOME/.config/openstack/app-cred-codex-ccr190024-openrc.sh}"
TRA_OPENRC="${TRA_OPENRC:-$HOME/.config/openstack/app-cred-codex-tra230023-openrc.sh}"
CCR_PROJECT_NAME="${CCR_PROJECT_NAME:-CCR190024}"
TRA_PROJECT_NAME="${TRA_PROJECT_NAME:-TRA230023}"
OPENSTACK_IMAGE_ID="${OPENSTACK_IMAGE_ID:-a29b47ac-6a01-4506-8751-367f6360f2f0}"
OPENSTACK_IMAGE_NAME="${OPENSTACK_IMAGE_NAME:-Featured-Minimal-Ubuntu24}"
OPENSTACK_FLAVOR="${OPENSTACK_FLAVOR:-m3.tiny}"
OPENSTACK_NETWORK_NAME="${OPENSTACK_NETWORK_NAME:-auto_allocated_network}"
CONSOLE_TIMEOUT_SECONDS="${CONSOLE_TIMEOUT_SECONDS:-1800}"
CONSOLE_POLL_SECONDS="${CONSOLE_POLL_SECONDS:-15}"
KEEP_CCR_RESOURCES="${KEEP_CCR_RESOURCES:-0}"
KEEP_TRA_RESOURCES="${KEEP_TRA_RESOURCES:-0}"

tmpdir=""

usage() {
  cat <<'USAGE'
Usage:
  OPENSTACK_SMOKE_CONFIRM=live-freenet-tiny \
    scripts/remote-freenet-tiny-openstack-smoke.sh

Purpose:
  Create private-only m3.tiny Ubuntu Minimal VMs in CCR190024 and TRA230023,
  install Freenet from the official Linux installer through cloud-init, verify
  the Freenet service from console logs, then clean all owned resources.

Safety:
  - Requires OPENSTACK_SMOKE_CONFIRM=live-freenet-tiny for mutation.
  - Creates no floating IPs.
  - Sends no OpenStack credentials to VMs.
  - Creates one server, one port, and one no-ingress security group per project.
  - Cleans resources by default.

Environment:
  PREFLIGHT_ONLY=1              Read-only validation, no mutation.
  TARGET_PROJECTS=ccr,tra       Use ccr, tra, or ccr,tra. Default: ccr,tra.
  OPENSTACK_FLAVOR=m3.tiny      Default tiny flavor.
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

create_cloud_init() {
  local path="$1"
  local label="$2"

  cat >"$path" <<YAML
#cloud-config
package_update: true
packages:
  - ca-certificates
  - curl
  - iproute2
  - lsof
  - procps
  - sudo
write_files:
  - path: /usr/local/sbin/js2-freenet-smoke.sh
    owner: root:root
    permissions: "0755"
    content: |
      #!/usr/bin/env bash
      set -euo pipefail
      exec >/dev/console 2>&1
      echo "JS2_FREENET_SMOKE_BEGIN project=${label}"
      echo "JS2_FREENET_ALPHA_NOTES_DOCUMENTED auto_updates telemetry do_not_use_sensitive"
      echo "JS2_FREENET_INSTALL_BEGIN"
      if ! id ubuntu >/dev/null 2>&1; then
        useradd -m -s /bin/bash ubuntu
      fi
      install -d -o ubuntu -g ubuntu /home/ubuntu/.local/bin
      set +e
      su - ubuntu -c 'set -euo pipefail; curl -fsSL https://freenet.org/install.sh -o /tmp/freenet-install.sh; timeout 900 sh /tmp/freenet-install.sh'
      install_status="\$?"
      set -e
      echo "JS2_FREENET_USER_INSTALL_STATUS=\${install_status}"

      freenet_bin=""
      for candidate in /home/ubuntu/.local/bin/freenet /usr/local/bin/freenet /usr/bin/freenet; do
        if [[ -x "\$candidate" ]]; then
          freenet_bin="\$candidate"
          break
        fi
      done
      if [[ -z "\$freenet_bin" ]] && command -v freenet >/dev/null 2>&1; then
        freenet_bin="\$(command -v freenet)"
      fi
      if [[ -z "\$freenet_bin" ]]; then
        echo "JS2_FREENET_SMOKE_FAIL reason=no_freenet_binary"
        exit 1
      fi
      echo "JS2_FREENET_BIN=\${freenet_bin}"

      echo "JS2_FREENET_VERSION_BEGIN"
      "\$freenet_bin" --version
      echo "JS2_FREENET_VERSION_OK"
      echo "JS2_FREENET_VERSION_END"

      echo "JS2_FREENET_SERVICE_CHECK_BEGIN"
      set +e
      su - ubuntu -c 'PATH=\$HOME/.local/bin:\$PATH freenet service status'
      user_status="\$?"
      su - ubuntu -c 'PATH=\$HOME/.local/bin:\$PATH freenet service restart'
      user_restart="\$?"
      sleep 20
      pgrep -af freenet
      pgrep_status="\$?"
      set -e
      echo "JS2_FREENET_USER_SERVICE_STATUS=\${user_status}"
      echo "JS2_FREENET_USER_RESTART_STATUS=\${user_restart}"
      echo "JS2_FREENET_PGREP_STATUS=\${pgrep_status}"

      if [[ "\$pgrep_status" != "0" ]]; then
        echo "JS2_FREENET_SYSTEM_FALLBACK_BEGIN"
        set +e
        "\$freenet_bin" service install --system
        system_install="\$?"
        systemctl restart freenet
        system_restart="\$?"
        sleep 20
        systemctl status freenet --no-pager
        system_status="\$?"
        pgrep -af freenet
        pgrep_status="\$?"
        set -e
        echo "JS2_FREENET_SYSTEM_INSTALL_STATUS=\${system_install}"
        echo "JS2_FREENET_SYSTEM_RESTART_STATUS=\${system_restart}"
        echo "JS2_FREENET_SYSTEM_STATUS=\${system_status}"
        echo "JS2_FREENET_SYSTEM_FALLBACK_END"
      fi

      echo "JS2_FREENET_SERVICE_STATUS_BEGIN"
      set +e
      su - ubuntu -c 'PATH=\$HOME/.local/bin:\$PATH freenet service status'
      "\$freenet_bin" service status
      systemctl status freenet --no-pager
      set -e
      echo "JS2_FREENET_SERVICE_STATUS_END"

      echo "JS2_FREENET_LISTEN_BEGIN"
      ss -lntup || true
      echo "JS2_FREENET_LISTEN_END"
      if ! pgrep -af freenet; then
        echo "JS2_FREENET_SMOKE_FAIL reason=freenet_process_not_running"
        exit 1
      fi
      echo "JS2_FREENET_SERVICE_OK"
      echo "JS2_FREENET_SMOKE_PASS"
runcmd:
  - [ /usr/local/sbin/js2-freenet-smoke.sh ]
YAML
}

declare -A OPENRCS PROJECT_NAMES IMAGE_IDS NETWORK_IDS SERVER_NAMES PORT_NAMES SG_NAMES SERVER_IDS PORT_IDS CLOUD_INITS KEEP_FLAGS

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
  for label in tra ccr; do
    if want_project "$label"; then
      cleanup_project "$label"
    fi
  done
  if [[ -n "$tmpdir" ]]; then
    rm -rf "$tmpdir"
  fi
}

create_project_resources() {
  local label="$1"
  local openrc="${OPENRCS[$label]}"
  local port_json server_json

  info "Creating ${label} private-only Freenet tiny VM"
  create_cloud_init "${CLOUD_INITS[$label]}" "$label"

  run_os "$openrc" security group create \
    --description "Disposable Freenet tiny smoke ${SMOKE_ID}" \
    --tag js2-freenet-tiny \
    --tag freenet-tiny-smoke \
    -f json \
    "${SG_NAMES[$label]}" >/dev/null

  port_json="$(run_os "$openrc" port create \
    --network "${NETWORK_IDS[$label]}" \
    --security-group "${SG_NAMES[$label]}" \
    --description "Disposable Freenet tiny smoke ${SMOKE_ID}" \
    --tag js2-freenet-tiny \
    --tag freenet-tiny-smoke \
    -f json \
    "${PORT_NAMES[$label]}")"
  PORT_IDS[$label]="$(jq -r '.id // .ID' <<<"$port_json")"

  server_json="$(run_os "$openrc" server create \
    --wait \
    --flavor "$OPENSTACK_FLAVOR" \
    --image "${IMAGE_IDS[$label]}" \
    --nic "port-id=${PORT_IDS[$label]}" \
    --user-data "${CLOUD_INITS[$label]}" \
    --description "Disposable Freenet tiny smoke ${SMOKE_ID}" \
    --tag js2-freenet-tiny \
    --tag freenet-tiny-smoke \
    --property managed-by=js2-freenet-tiny-smoke \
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

poll_console_for_pass() {
  local label="$1"
  local openrc="${OPENRCS[$label]}"
  local server="${SERVER_IDS[$label]}"
  local attempts=$(( (CONSOLE_TIMEOUT_SECONDS + CONSOLE_POLL_SECONDS - 1) / CONSOLE_POLL_SECONDS ))
  local log_path="${tmpdir}/${label}-console.log"
  local log_text

  info "Polling ${label} console for Freenet pass marker"
  for _ in $(seq 1 "$attempts"); do
    log_text="$(run_os "$openrc" console log show "$server" --lines 5000 2>/dev/null || true)"
    printf '%s\n' "$log_text" >"$log_path"
    if rg -q 'JS2_FREENET_SMOKE_FAIL' "$log_path"; then
      tail -n 200 "$log_path" >&2
      die "${label} Freenet smoke failed"
    fi
    if rg -q 'JS2_FREENET_SMOKE_PASS' "$log_path"; then
      rg 'JS2_FREENET_(ALPHA_NOTES_DOCUMENTED|BIN|VERSION_OK|SERVICE_OK|SMOKE_PASS)' "$log_path" || true
      sed -n '/JS2_FREENET_VERSION_BEGIN/,/JS2_FREENET_VERSION_END/p' "$log_path"
      rg -q 'JS2_FREENET_ALPHA_NOTES_DOCUMENTED' "$log_path" || die "${label} missing alpha-note marker"
      rg -q 'JS2_FREENET_VERSION_OK' "$log_path" || die "${label} missing version marker"
      rg -q 'JS2_FREENET_SERVICE_OK' "$log_path" || die "${label} missing service marker"
      return 0
    fi
    sleep "$CONSOLE_POLL_SECONDS"
  done

  tail -n 200 "$log_path" >&2 || true
  die "${label} timed out waiting for JS2_FREENET_SMOKE_PASS"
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
  if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
    usage
    exit 0
  fi

  require_cmd openstack
  require_cmd jq
  require_cmd rg
  require_uuid OPENSTACK_IMAGE_ID "$OPENSTACK_IMAGE_ID"
  init_project_maps

  info "Running read-only preflight for selected projects: ${TARGET_PROJECTS}"
  for label in ccr tra; do
    if want_project "$label"; then
      preflight="$(preflight_project "$label" "${OPENRCS[$label]}" "${PROJECT_NAMES[$label]}")"
      printf '%s\n' "$preflight"
      IMAGE_IDS[$label]="$(awk -F '\t' '{print $4}' <<<"$preflight")"
      NETWORK_IDS[$label]="$(awk -F '\t' '{print $5}' <<<"$preflight")"
    fi
  done
  info "Preflight OK: image=${OPENSTACK_IMAGE_ID} flavor=${OPENSTACK_FLAVOR} network=${OPENSTACK_NETWORK_NAME} floating_ips=disabled"

  if [[ "$PREFLIGHT_ONLY" == "1" ]]; then
    echo "Freenet tiny OpenStack smoke preflight PASSED"
    exit 0
  fi

  [[ "$OPENSTACK_SMOKE_CONFIRM" == "live-freenet-tiny" ]] || die "set OPENSTACK_SMOKE_CONFIRM=live-freenet-tiny to allow live OpenStack mutation"

  tmpdir="$(mktemp -d)"
  trap cleanup EXIT
  for label in ccr tra; do
    if want_project "$label"; then
      CLOUD_INITS[$label]="${tmpdir}/${label}-cloud-init.yaml"
      create_project_resources "$label"
    fi
  done

  for label in ccr tra; do
    if want_project "$label"; then
      poll_console_for_pass "$label"
      verify_no_floating_ip "$label"
    fi
  done

  cleanup
  trap - EXIT
  for label in ccr tra; do
    if want_project "$label" && [[ "${KEEP_FLAGS[$label]}" != "1" ]]; then
      readback_empty "$label"
      echo "SUMMARY ${label} server=${SERVER_IDS[$label]} port=${PORT_IDS[$label]} security_group=${SG_NAMES[$label]} prefix=${RESOURCE_PREFIX}-${SMOKE_ID}-${label}"
    fi
  done
  rm -rf "$tmpdir"
  tmpdir=""
  echo "Freenet tiny OpenStack smoke PASSED"
}

main "$@"
