#!/usr/bin/env bash
set -euo pipefail

OPENSTACK_SMOKE_CONFIRM="${OPENSTACK_SMOKE_CONFIRM:-}"
PREFLIGHT_ONLY="${PREFLIGHT_ONLY:-0}"
RESOURCE_PREFIX="${RESOURCE_PREFIX:-js2-freenet-fdev-web}"
SMOKE_ID="${SMOKE_ID:-$(date -u +%Y%m%d%H%M%S)}"
REQUEST_ID="${REQUEST_ID:-fdev-web-${SMOKE_ID}}"

CCR_OPENRC="${CCR_OPENRC:-$HOME/.config/openstack/app-cred-codex-ccr190024-openrc.sh}"
TRA_OPENRC="${TRA_OPENRC:-$HOME/.config/openstack/app-cred-codex-tra230023-openrc.sh}"
CCR_PROJECT_NAME="${CCR_PROJECT_NAME:-CCR190024}"
TRA_PROJECT_NAME="${TRA_PROJECT_NAME:-TRA230023}"
OPENSTACK_IMAGE_ID="${OPENSTACK_IMAGE_ID:-a29b47ac-6a01-4506-8751-367f6360f2f0}"
OPENSTACK_FLAVOR="${OPENSTACK_FLAVOR:-m3.quad}"
OPENSTACK_NETWORK_NAME="${OPENSTACK_NETWORK_NAME:-auto_allocated_network}"
CONSOLE_TIMEOUT_SECONDS="${CONSOLE_TIMEOUT_SECONDS:-5400}"
CONSOLE_POLL_SECONDS="${CONSOLE_POLL_SECONDS:-20}"
FREENET_RELEASE_TAG="${FREENET_RELEASE_TAG:-v0.2.61}"
FDEV_ASSET_URL="${FDEV_ASSET_URL:-https://github.com/freenet/freenet-core/releases/download/${FREENET_RELEASE_TAG}/fdev-x86_64-unknown-linux-musl.tar.gz}"
FDEV_QUERY_ATTEMPTS="${FDEV_QUERY_ATTEMPTS:-60}"
FDEV_QUERY_POLL_SECONDS="${FDEV_QUERY_POLL_SECONDS:-10}"
FDEV_PUBLISH_TIMEOUT_SECONDS="${FDEV_PUBLISH_TIMEOUT_SECONDS:-420}"
FDEV_GET_ATTEMPTS="${FDEV_GET_ATTEMPTS:-24}"
FDEV_GET_TIMEOUT_SECONDS="${FDEV_GET_TIMEOUT_SECONDS:-120}"
FDEV_GET_POLL_SECONDS="${FDEV_GET_POLL_SECONDS:-20}"
FDEV_HTTP_ATTEMPTS="${FDEV_HTTP_ATTEMPTS:-20}"
FDEV_HTTP_TIMEOUT_SECONDS="${FDEV_HTTP_TIMEOUT_SECONDS:-60}"
FDEV_HTTP_POLL_SECONDS="${FDEV_HTTP_POLL_SECONDS:-15}"
KEEP_CCR_RESOURCES="${KEEP_CCR_RESOURCES:-0}"
KEEP_TRA_RESOURCES="${KEEP_TRA_RESOURCES:-0}"

tmpdir=""

usage() {
  cat <<'USAGE'
Usage:
  OPENSTACK_SMOKE_CONFIRM=live-freenet-fdev-website \
    scripts/remote-freenet-fdev-website-smoke.sh

Purpose:
  Create private-only Ubuntu Minimal VMs in CCR190024 and TRA230023, install
  Freenet and the prebuilt fdev release binary, publish a static website
  contract from CCR, then retrieve and HTTP-fetch that contract from TRA.

Safety:
  - Requires OPENSTACK_SMOKE_CONFIRM=live-freenet-fdev-website for mutation.
  - Creates no floating IPs.
  - Sends no OpenStack credentials to VMs.
  - Creates one server, one port, and one no-ingress security group per project.
  - Cleans resources by default.
  - Uses a disposable website signing key generated inside the CCR VM.

Environment:
  PREFLIGHT_ONLY=1              Read-only validation, no mutation.
  OPENSTACK_FLAVOR=m3.quad      Default 4-vCPU flavor.
  FREENET_RELEASE_TAG=v0.2.61   Freenet release tag for the fdev asset.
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

smoke_path="/home/ubuntu/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

fail_smoke() {
  echo "JS2_FREENET_FDEV_WEBSITE_FAIL role=${ROLE} reason=$1"
  for fdev_file in /tmp/js2-fdev-query.out /tmp/js2-fdev-website-init.out /tmp/js2-fdev-website-publish.out /tmp/js2-fdev-get.out /tmp/js2-freenet-web.html; do
    if [[ -f "$fdev_file" ]]; then
      echo "JS2_FDEV_FILE_TAIL_BEGIN path=${fdev_file}"
      tail -n 120 "$fdev_file" || true
      echo "JS2_FDEV_FILE_TAIL_END path=${fdev_file}"
    fi
  done
  echo "JS2_FREENET_LISTEN_DIAGNOSTICS_BEGIN"
  ss -lntup || true
  echo "JS2_FREENET_LISTEN_DIAGNOSTICS_END"
  echo "JS2_FREENET_PROCESS_DIAGNOSTICS_BEGIN"
  pgrep -af freenet || true
  echo "JS2_FREENET_PROCESS_DIAGNOSTICS_END"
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

fdev_u() {
  runuser -u ubuntu -- env HOME=/home/ubuntu PATH="$smoke_path" fdev "$@"
}

fix_ubuntu_ownership() {
  chown -R ubuntu:ubuntu /home/ubuntu/.local /home/ubuntu/.config /home/ubuntu/.cache 2>/dev/null || true
}

freenet_processes() {
  pgrep -af freenet | grep -v 'js2-freenet' | grep -v grep || true
}

freenet_process_running() {
  [[ -n "$(freenet_processes)" ]]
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
  runuser -u ubuntu -- env HOME=/home/ubuntu PATH="$smoke_path" bash -lc 'curl -fsSL https://freenet.org/install.sh -o /tmp/freenet-install.sh && timeout 900 sh /tmp/freenet-install.sh'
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
  runuser -u ubuntu -- env HOME=/home/ubuntu PATH="$smoke_path" freenet service restart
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
    runuser -u ubuntu -- env HOME=/home/ubuntu PATH="$smoke_path" bash -lc 'nohup freenet network >"$HOME/freenet-network.log" 2>&1 &'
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
    runuser -u ubuntu -- env HOME=/home/ubuntu PATH="$smoke_path" sudo env HOME=/home/ubuntu PATH="$smoke_path" freenet service install --system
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

install_fdev() {
  echo "JS2_FDEV_INSTALL_BEGIN role=${ROLE} url=${FDEV_ASSET_URL}"
  install -d -o ubuntu -g ubuntu /home/ubuntu/.local/bin
  rm -rf /tmp/js2-fdev
  mkdir -p /tmp/js2-fdev
  curl -fsSL "$FDEV_ASSET_URL" -o /tmp/js2-fdev.tar.gz || fail_smoke fdev_download_failed
  tar -xzf /tmp/js2-fdev.tar.gz -C /tmp/js2-fdev || fail_smoke fdev_extract_failed
  install -o ubuntu -g ubuntu -m 0755 /tmp/js2-fdev/fdev /home/ubuntu/.local/bin/fdev || fail_smoke fdev_install_failed
  echo "JS2_FDEV_VERSION_BEGIN"
  fdev_u --version
  echo "JS2_FDEV_VERSION_OK"
  echo "JS2_FDEV_VERSION_END"
}

wait_fdev_query() {
  echo "JS2_FDEV_QUERY_WAIT_BEGIN role=${ROLE}"
  for attempt in $(seq 1 "$FDEV_QUERY_ATTEMPTS"); do
    if fdev_u query >/tmp/js2-fdev-query.out 2>&1; then
      cat /tmp/js2-fdev-query.out
      echo "JS2_FDEV_QUERY_OK role=${ROLE}"
      return 0
    fi
    echo "JS2_FDEV_QUERY_RETRY role=${ROLE} attempt=${attempt}"
    tail -n 40 /tmp/js2-fdev-query.out || true
    sleep "$FDEV_QUERY_POLL_SECONDS"
  done
  fail_smoke fdev_query_unavailable
}

extract_contract_key() {
  local path="$1"
  local key
  key="$(awk -F': ' '/Your website contract key:/{print $2}' "$path" | tr -d '\r' | tail -n 1)"
  if [[ -z "$key" ]]; then
    key="$(sed -n 's#.*contract/web/\([^/]*\)/.*#\1#p' "$path" | tr -d '\r' | tail -n 1)"
  fi
  printf '%s\n' "$key"
}
SCRIPT

  printf '\nROLE=%q\n' "$role"
  printf 'FDEV_ASSET_URL=%q\n' "$FDEV_ASSET_URL"
  printf 'FDEV_QUERY_ATTEMPTS=%q\n' "$FDEV_QUERY_ATTEMPTS"
  printf 'FDEV_QUERY_POLL_SECONDS=%q\n' "$FDEV_QUERY_POLL_SECONDS"
  printf 'FDEV_PUBLISH_TIMEOUT_SECONDS=%q\n' "$FDEV_PUBLISH_TIMEOUT_SECONDS"
  printf 'FDEV_GET_ATTEMPTS=%q\n' "$FDEV_GET_ATTEMPTS"
  printf 'FDEV_GET_TIMEOUT_SECONDS=%q\n' "$FDEV_GET_TIMEOUT_SECONDS"
  printf 'FDEV_GET_POLL_SECONDS=%q\n' "$FDEV_GET_POLL_SECONDS"
  printf 'FDEV_HTTP_ATTEMPTS=%q\n' "$FDEV_HTTP_ATTEMPTS"
  printf 'FDEV_HTTP_TIMEOUT_SECONDS=%q\n' "$FDEV_HTTP_TIMEOUT_SECONDS"
  printf 'FDEV_HTTP_POLL_SECONDS=%q\n' "$FDEV_HTTP_POLL_SECONDS"
}

create_ccr_cloud_init() {
  local path="$1"
  local common_script
  common_script="$(create_common_script ccr | sed 's/^/      /')"

  cat >"$path" <<YAML
#cloud-config
package_update: true
packages:
  - ca-certificates
  - curl
  - iproute2
  - procps
  - sudo
  - tar
write_files:
  - path: /usr/local/lib/js2-freenet-fdev-website-common.sh
    owner: root:root
    permissions: "0755"
    content: |
${common_script}
  - path: /usr/local/sbin/js2-freenet-fdev-website-ccr.sh
    owner: root:root
    permissions: "0755"
    content: |
      #!/usr/bin/env bash
      set -euo pipefail
      exec >/dev/console 2>&1
      # shellcheck disable=SC1091
      source /usr/local/lib/js2-freenet-fdev-website-common.sh
      echo "JS2_FREENET_FDEV_WEBSITE_BEGIN role=ccr request_id=${REQUEST_ID}"
      install_freenet
      install_fdev
      wait_fdev_query

      site_dir=/home/ubuntu/js2-freenet-site
      install -d -o ubuntu -g ubuntu "\$site_dir"
      cat >"\$site_dir/index.html" <<HTML
      <!doctype html>
      <html>
      <head><meta charset="utf-8"><title>JS2 Freenet fdev smoke</title></head>
      <body>
        <main id="js2-freenet-smoke" data-request-id="${REQUEST_ID}">
          JS2_FREENET_FDEV_WEBSITE_CONTENT request_id=${REQUEST_ID}
        </main>
      </body>
      </html>
      HTML
      chown -R ubuntu:ubuntu "\$site_dir"

      key_name="js2-smoke-${SMOKE_ID}"
      fdev_u website init "\$key_name" >/tmp/js2-fdev-website-init.out 2>&1 || fail_smoke website_init_failed
      cat /tmp/js2-fdev-website-init.out
      contract_key="\$(extract_contract_key /tmp/js2-fdev-website-init.out)"
      [[ -n "\$contract_key" ]] || fail_smoke contract_key_missing
      echo "JS2_FREENET_WEBSITE_CONTRACT_KEY_BEGIN"
      printf '%s\\n' "\$contract_key"
      echo "JS2_FREENET_WEBSITE_CONTRACT_KEY_END"

      set +e
      timeout "\$FDEV_PUBLISH_TIMEOUT_SECONDS" runuser -u ubuntu -- env HOME=/home/ubuntu PATH="\$smoke_path" fdev website publish "\$site_dir" --key "\$key_name" >/tmp/js2-fdev-website-publish.out 2>&1
      publish_status="\$?"
      set -e
      cat /tmp/js2-fdev-website-publish.out || true
      echo "JS2_FREENET_WEBSITE_PUBLISH_STATUS=\${publish_status}"
      if [[ "\$publish_status" != "0" ]] && ! grep -qi 'Timeout waiting for response' /tmp/js2-fdev-website-publish.out; then
        fail_smoke website_publish_failed
      fi
      echo "JS2_FREENET_WEBSITE_PUBLISH_SUBMITTED role=ccr request_id=${REQUEST_ID}"
      echo "JS2_FREENET_FDEV_WEBSITE_PASS role=ccr request_id=${REQUEST_ID}"
runcmd:
  - [ /usr/local/sbin/js2-freenet-fdev-website-ccr.sh ]
YAML
}

create_tra_cloud_init() {
  local path="$1"
  local contract_key="$2"
  local common_script contract_key_b64
  common_script="$(create_common_script tra | sed 's/^/      /')"
  contract_key_b64="$(printf '%s' "$contract_key" | base64 -w0)"

  cat >"$path" <<YAML
#cloud-config
package_update: true
packages:
  - ca-certificates
  - curl
  - iproute2
  - procps
  - sudo
  - tar
write_files:
  - path: /usr/local/lib/js2-freenet-fdev-website-common.sh
    owner: root:root
    permissions: "0755"
    content: |
${common_script}
  - path: /etc/js2-freenet-fdev-website.env
    owner: root:root
    permissions: "0600"
    content: |
      REQUEST_ID=${REQUEST_ID}
      CONTRACT_KEY_B64=${contract_key_b64}
  - path: /usr/local/sbin/js2-freenet-fdev-website-tra.sh
    owner: root:root
    permissions: "0755"
    content: |
      #!/usr/bin/env bash
      set -euo pipefail
      exec >/dev/console 2>&1
      # shellcheck disable=SC1091
      source /usr/local/lib/js2-freenet-fdev-website-common.sh
      # shellcheck disable=SC1091
      source /etc/js2-freenet-fdev-website.env
      contract_key="\$(printf '%s' "\$CONTRACT_KEY_B64" | base64 -d)"
      echo "JS2_FREENET_FDEV_WEBSITE_BEGIN role=tra request_id=\${REQUEST_ID}"
      echo "JS2_FREENET_WEBSITE_CONTRACT_KEY=\${contract_key}"
      install_freenet
      install_fdev
      wait_fdev_query

      get_ok=0
      echo "JS2_FDEV_GET_WAIT_BEGIN role=tra request_id=\${REQUEST_ID}"
      for attempt in \$(seq 1 "\$FDEV_GET_ATTEMPTS"); do
        set +e
        timeout "\$FDEV_GET_TIMEOUT_SECONDS" runuser -u ubuntu -- env HOME=/home/ubuntu PATH="\$smoke_path" fdev execute get "\$contract_key" --output /tmp/js2-fdev-contract-state.bin >/tmp/js2-fdev-get.out 2>&1
        get_status="\$?"
        set -e
        if [[ "\$get_status" == "0" ]]; then
          cat /tmp/js2-fdev-get.out || true
          echo "JS2_FDEV_GET_OK role=tra request_id=\${REQUEST_ID}"
          stat -c 'JS2_FDEV_STATE_SIZE=%s' /tmp/js2-fdev-contract-state.bin || true
          sha256sum /tmp/js2-fdev-contract-state.bin | awk '{print "JS2_FDEV_STATE_SHA256="\$1}'
          get_ok=1
          break
        fi
        echo "JS2_FDEV_GET_RETRY role=tra attempt=\${attempt} status=\${get_status}"
        tail -n 60 /tmp/js2-fdev-get.out || true
        sleep "\$FDEV_GET_POLL_SECONDS"
      done
      [[ "\$get_ok" == "1" ]] || fail_smoke fdev_get_failed

      http_ok=0
      echo "JS2_FDEV_HTTP_WAIT_BEGIN role=tra request_id=\${REQUEST_ID}"
      for attempt in \$(seq 1 "\$FDEV_HTTP_ATTEMPTS"); do
        set +e
        curl -fsS --max-time "\$FDEV_HTTP_TIMEOUT_SECONDS" "http://127.0.0.1:7509/v1/contract/web/\${contract_key}/" -o /tmp/js2-freenet-web.html
        http_status="\$?"
        set -e
        if [[ "\$http_status" == "0" ]] && grep -Fq "JS2_FREENET_FDEV_WEBSITE_CONTENT request_id=\${REQUEST_ID}" /tmp/js2-freenet-web.html; then
          echo "JS2_FDEV_HTTP_OK role=tra request_id=\${REQUEST_ID}"
          sed -n '1,40p' /tmp/js2-freenet-web.html
          http_ok=1
          break
        fi
        echo "JS2_FDEV_HTTP_RETRY role=tra attempt=\${attempt} status=\${http_status}"
        tail -n 40 /tmp/js2-freenet-web.html 2>/dev/null || true
        sleep "\$FDEV_HTTP_POLL_SECONDS"
      done
      [[ "\$http_ok" == "1" ]] || fail_smoke fdev_http_get_failed
      echo "JS2_FREENET_FDEV_WEBSITE_PASS role=tra request_id=\${REQUEST_ID}"
runcmd:
  - [ /usr/local/sbin/js2-freenet-fdev-website-tra.sh ]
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

  info "Creating ${label} private-only Freenet fdev website VM"
  run_os "$openrc" security group create \
    --description "Disposable Freenet fdev website smoke ${SMOKE_ID}" \
    --tag js2-freenet-fdev-web \
    --tag freenet-fdev-website-smoke \
    -f json \
    "${SG_NAMES[$label]}" >/dev/null

  port_json="$(run_os "$openrc" port create \
    --network "${NETWORK_IDS[$label]}" \
    --security-group "${SG_NAMES[$label]}" \
    --description "Disposable Freenet fdev website smoke ${SMOKE_ID}" \
    --tag js2-freenet-fdev-web \
    --tag freenet-fdev-website-smoke \
    -f json \
    "${PORT_NAMES[$label]}")"
  PORT_IDS[$label]="$(jq -r '.id // .ID' <<<"$port_json")"

  server_json="$(run_os "$openrc" server create \
    --wait \
    --flavor "$OPENSTACK_FLAVOR" \
    --image "${IMAGE_IDS[$label]}" \
    --nic "port-id=${PORT_IDS[$label]}" \
    --user-data "$user_data" \
    --description "Disposable Freenet fdev website smoke ${SMOKE_ID}" \
    --tag js2-freenet-fdev-web \
    --tag freenet-fdev-website-smoke \
    --property managed-by=js2-freenet-fdev-website-smoke \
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

print_failure_context() {
  local log_path="$1"
  {
    echo "JS2_FAILURE_CONTEXT_BEGIN"
    rg 'JS2_(FREENET_FDEV_WEBSITE_FAIL|FDEV_(QUERY|GET|HTTP|VERSION)|FREENET_(VERSION|SERVICE|WEBSITE))' "$log_path" || true
    echo "JS2_FAILURE_CONTEXT_END"
  } >&2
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
    if rg -q 'JS2_FREENET_FDEV_WEBSITE_FAIL' "$log_path"; then
      print_failure_context "$log_path"
      tail -n 240 "$log_path" >&2
      die "${label} Freenet fdev website smoke failed"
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

wait_for_smoke_pass() {
  local label="$1"
  local openrc="${OPENRCS[$label]}"
  local server="${SERVER_IDS[$label]}"
  local attempts=$(( (CONSOLE_TIMEOUT_SECONDS + CONSOLE_POLL_SECONDS - 1) / CONSOLE_POLL_SECONDS ))
  local log_path="${tmpdir}/${label}-console.log"

  info "Polling ${label} console for Freenet fdev website pass marker"
  for _ in $(seq 1 "$attempts"); do
    console_log "$openrc" "$server" >"$log_path"
    if rg -q 'JS2_FREENET_FDEV_WEBSITE_FAIL' "$log_path"; then
      print_failure_context "$log_path"
      tail -n 240 "$log_path" >&2
      die "${label} Freenet fdev website smoke failed"
    fi
    if rg -q "JS2_FREENET_FDEV_WEBSITE_PASS role=${label} request_id=${REQUEST_ID}" "$log_path"; then
      rg 'JS2_(FREENET_VERSION_OK|FREENET_SERVICE_OK|FDEV_VERSION_OK|FDEV_QUERY_OK|FREENET_WEBSITE_PUBLISH_SUBMITTED|FDEV_GET_OK|FDEV_HTTP_OK|FREENET_FDEV_WEBSITE_PASS)' "$log_path" || true
      return 0
    fi
    sleep "$CONSOLE_POLL_SECONDS"
  done

  tail -n 240 "$log_path" >&2 || true
  die "${label} timed out waiting for JS2_FREENET_FDEV_WEBSITE_PASS"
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
  local preflight contract_key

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
    echo "Freenet fdev website OpenStack smoke preflight PASSED"
    exit 0
  fi

  [[ "$OPENSTACK_SMOKE_CONFIRM" == "live-freenet-fdev-website" ]] || die "set OPENSTACK_SMOKE_CONFIRM=live-freenet-fdev-website to allow live OpenStack mutation"

  tmpdir="$(mktemp -d)"
  trap cleanup EXIT

  create_ccr_cloud_init "$tmpdir/ccr-cloud-init.yaml"
  create_project_resources ccr "$tmpdir/ccr-cloud-init.yaml"
  wait_for_console_block ccr "JS2_FREENET_WEBSITE_CONTRACT_KEY_BEGIN" "JS2_FREENET_WEBSITE_CONTRACT_KEY_END" contract_key
  info "CCR website contract key is ready"

  create_tra_cloud_init "$tmpdir/tra-cloud-init.yaml" "$contract_key"
  create_project_resources tra "$tmpdir/tra-cloud-init.yaml"

  wait_for_smoke_pass tra
  wait_for_smoke_pass ccr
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
  echo "Freenet fdev website OpenStack smoke PASSED"
}

main "$@"
