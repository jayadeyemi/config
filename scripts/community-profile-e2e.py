#!/usr/bin/env python3
"""Run live JupyterHub profile smoke tests.

The script uses a JupyterHub service token stored in the live Hub Secret. It
does not need a browser session or user password. Most profiles are spawned for
a synthetic user through the Hub API. The Git repository build profile is
checked through BinderHub's event stream, then checked from Kubernetes and
cleaned up.
"""

from __future__ import annotations

import argparse
import base64
import concurrent.futures
import json
import math
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass, replace
from typing import Any

try:
    import yaml
except ImportError as exc:  # pragma: no cover - operator environment check
    raise SystemExit("ERROR: missing Python package: pyyaml") from exc

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(line_buffering=True)


DEFAULT_CUSTOM_IMAGE = "quay.io/jupyter/scipy-notebook:python-3.13.12"
DEFAULT_BINDER_PROVIDER = "gl"
DEFAULT_BINDER_SPEC = "jetstream-cloud/jetstream2/eot/hubs/imgs/main"
DEFAULT_BINDER_IMAGE_PREFIX = "registry-community-build.registry-community-build.svc.cluster.local/community/build-"
DEFAULT_REMOTE_OUTPOST_NAMESPACE = "outpost"
DEFAULT_TRA230023_OPENCODE_IMAGE = "registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/imgs/opencode@sha256:75d50d40947027039eacfc3de036d6a297aa8ac26b47b3dac54e58f5034b1c09"
DEFAULT_TRA230023_OPENCODE_DEVOPS_IMAGE = "registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/opencode-devops@sha256:d1dd206e10dc3495db43a6cf2ca80a36969855ba8437753b69fcf15824d5a9b0"
DEFAULT_TRA230023_AI_UNLOCKED_IMAGE = "registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/ai-unlocked-26@sha256:fd78368893b1920e53554c0dde3b4bc64da76989ea0c3ef29c30b78f2dae04f2"
DEFAULT_TRA230023_MARIMO_IMAGE = "registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/marimo@sha256:e83e46dce01fd723c618091d2bfc3e55b482fd17daebea061e89d8753b4094cd"
REMOTE_PROFILE_IMAGES = {
    "opencode": DEFAULT_TRA230023_OPENCODE_IMAGE,
    "opencode-devops": DEFAULT_TRA230023_OPENCODE_DEVOPS_IMAGE,
    "ai-unlocked-tutorial-jupyterlab": DEFAULT_TRA230023_AI_UNLOCKED_IMAGE,
    "ai-unlocked-tutorial-marimo": DEFAULT_TRA230023_MARIMO_IMAGE,
}


@dataclass(frozen=True)
class ProfileCheck:
    display_name: str
    user_suffix: str
    expected_label: str | None = None
    unlisted_image: str | None = None
    binder_build: bool = False
    remote_outpost: bool = False
    expected_image: str | None = None
    command: str = "python -c 'import sys; print(sys.version)'"


PROFILE_CHECKS = [
    ProfileCheck("CPU Environment", "cpu"),
    ProfileCheck(
        "OpenCode Environment",
        "opencode",
        expected_label="opencode",
        command=r"""
set -euo pipefail
command -v opencode
python - <<'PY'
import json
from pathlib import Path

paths = sorted(Path("/home/jovyan/.jupyter/lab/workspaces").glob("*.jupyterlab-workspace"))
if not paths:
    raise SystemExit("expected imported JupyterLab workspace files")

urls = []
for path in paths:
    data = json.loads(path.read_text())
    proxy = data["data"]["server-proxy:server-proxy:opencode"]["data"]
    urls.append(proxy["url"])

if "../../proxy/7681/" not in urls:
    raise SystemExit(f"expected ../../proxy/7681/ workspace URL, got {urls!r}")
if "/proxy/7681/" in urls:
    raise SystemExit(f"workspace URL must not be root-relative under JupyterHub: {urls!r}")
print("workspace proxy URLs:", urls)
PY
""",
    ),
    ProfileCheck(
        "DevOps Environment",
        "devops",
        expected_label="opencode-devops",
        command=r"""
set -euo pipefail
command -v opencode
for cmd in openstack kubectl kittylitter; do
  command -v "${cmd}"
done
""",
    ),
    ProfileCheck(
        "AI-Unlocked 26 Environment",
        "ai-unlocked-26",
        expected_label="ai-unlocked-26",
        command=r"""
set -euo pipefail
command -v opencode
for cmd in openstack kittylitter; do
  command -v "${cmd}"
done
""",
    ),
    ProfileCheck(
        "Marimo Environment",
        "marimo",
        expected_label="marimo",
        command=r"""
set -euo pipefail
command -v marimo
test -f "${HOME}/.agents/skills/marimo-pair/SKILL.md"
""",
    ),
    ProfileCheck(
        "Use existing image",
        "custom-image",
        unlisted_image=DEFAULT_CUSTOM_IMAGE,
    ),
    ProfileCheck(
        "Build from Git repository",
        "built-image",
        binder_build=True,
        command="test -f /usr/local/share/community-binderhub-smoke.txt",
    ),
]


def live_check_for_profile(check: ProfileCheck, profile: dict[str, Any]) -> ProfileCheck:
    image = REMOTE_PROFILE_IMAGES.get(profile.get("slug", ""))
    if not image:
        return check
    return replace(check, remote_outpost=True, expected_image=image)


class CommandError(RuntimeError):
    pass


def run(argv: list[str], *, input_text: str | None = None, quiet: bool = False) -> str:
    proc = subprocess.run(
        argv,
        input=input_text,
        text=True,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        check=False,
    )
    if proc.returncode != 0:
        cmd = " ".join(argv)
        details = "\n".join(part for part in (proc.stdout.strip(), proc.stderr.strip()) if part)
        raise CommandError(f"{cmd}\n{details}")
    if not quiet and proc.stderr:
        print(proc.stderr, file=sys.stderr, end="")
    return proc.stdout


def kubectl(args: list[str], *, namespace: str | None = None, kubeconfig: str | None = None) -> str:
    cmd = ["kubectl"]
    if kubeconfig:
        cmd.extend(["--kubeconfig", kubeconfig])
    if namespace:
        cmd.extend(["-n", namespace])
    cmd.extend(args)
    return run(cmd)


def hub_api(token: str, method: str, hub_url: str, path: str, data: Any = None) -> tuple[int, Any]:
    body = None
    headers = {"Authorization": f"token {token}"}
    if data is not None:
        body = json.dumps(data).encode()
        headers["Content-Type"] = "application/json"
    request = urllib.request.Request(
        hub_url.rstrip("/") + path,
        data=body,
        headers=headers,
        method=method,
    )
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            payload = response.read()
            return response.status, json.loads(payload.decode() or "null")
    except urllib.error.HTTPError as error:
        payload = error.read().decode()
        try:
            parsed = json.loads(payload)
        except json.JSONDecodeError:
            parsed = payload
        return error.code, parsed


def slugify(value: str) -> str:
    return re.sub(r"[^a-z0-9]+", "-", value.lower()).strip("-")


def load_hub_values(namespace: str, hub_secret: str) -> dict[str, Any]:
    encoded = kubectl(
        ["get", "secret", hub_secret, "-o", "jsonpath={.data.values\\.yaml}"],
        namespace=namespace,
    )
    return yaml.safe_load(base64.b64decode(encoded)) or {}


def get_token(namespace: str, hub_secret: str, token_key: str) -> str:
    jsonpath = "{.data." + token_key.replace(".", "\\.") + "}"
    encoded = kubectl(["get", "secret", hub_secret, "-o", f"jsonpath={jsonpath}"], namespace=namespace)
    return base64.b64decode(encoded).decode()


def get_profiles(values: dict[str, Any]) -> dict[str, dict[str, Any]]:
    profiles = values.get("singleuser", {}).get("profileList", [])
    result = {}
    for profile in profiles:
        name = profile["display_name"]
        profile = dict(profile)
        profile.setdefault("slug", slugify(name))
        result[name] = profile
    return result


def pod_for_user(namespace: str, user: str, *, kubeconfig: str | None = None) -> dict[str, Any] | None:
    raw = kubectl(
        [
            "get",
            "pod",
            "-l",
            f"hub.jupyter.org/username={user}",
            "-o",
            "json",
        ],
        namespace=namespace,
        kubeconfig=kubeconfig,
    )
    items = json.loads(raw).get("items", [])
    return items[0] if items else None


def pod_ready(pod: dict[str, Any]) -> bool:
    if pod.get("status", {}).get("phase") != "Running":
        return False
    conditions = pod.get("status", {}).get("conditions", [])
    return any(c.get("type") == "Ready" and c.get("status") == "True" for c in conditions)


def print_pod_diagnostics(namespace: str, user: str, *, kubeconfig: str | None = None) -> None:
    try:
        print(kubectl(["get", "pod", "-l", f"hub.jupyter.org/username={user}", "-o", "wide"], namespace=namespace, kubeconfig=kubeconfig))
        pod = pod_for_user(namespace, user, kubeconfig=kubeconfig)
        if pod:
            name = pod["metadata"]["name"]
            print(kubectl(["describe", "pod", name], namespace=namespace, kubeconfig=kubeconfig))
    except CommandError as error:
        print(f"diagnostics failed: {error}", file=sys.stderr)


def wait_for_server(token: str, hub_url: str, namespace: str, user: str, timeout: int) -> dict[str, Any]:
    deadline = time.monotonic() + timeout
    last = ""
    while time.monotonic() < deadline:
        status, user_info = hub_api(token, "GET", hub_url, f"/hub/api/users/{user}")
        api_ready = False
        if status == 200:
            api_ready = bool(user_info.get("servers", {}).get("", {}).get("ready"))
        pod = pod_for_user(namespace, user)
        phase = pod.get("status", {}).get("phase") if pod else "missing"
        ready = pod_ready(pod) if pod else False
        current = f"api_ready={api_ready} pod_phase={phase} pod_ready={ready}"
        if current != last:
            print(f"  {current}")
            last = current
        if api_ready and ready and pod:
            return pod
        time.sleep(5)
    print_pod_diagnostics(namespace, user)
    raise RuntimeError(f"timed out waiting for {user} server")




def wait_for_remote_server(
    token: str,
    hub_url: str,
    hub_namespace: str,
    remote_namespace: str,
    remote_kubeconfig: str,
    user: str,
    timeout: int,
) -> dict[str, Any]:
    deadline = time.monotonic() + timeout
    last = ""
    while time.monotonic() < deadline:
        status, user_info = hub_api(token, "GET", hub_url, f"/hub/api/users/{user}")
        api_ready = False
        if status == 200:
            api_ready = bool(user_info.get("servers", {}).get("", {}).get("ready"))
        hub_pod = pod_for_user(hub_namespace, user)
        remote_pod = pod_for_user(remote_namespace, user, kubeconfig=remote_kubeconfig)
        remote_phase = remote_pod.get("status", {}).get("phase") if remote_pod else "missing"
        remote_ready = pod_ready(remote_pod) if remote_pod else False
        current = (
            f"api_ready={api_ready} hub_pod={'present' if hub_pod else 'missing'} "
            f"remote_pod_phase={remote_phase} remote_pod_ready={remote_ready}"
        )
        if current != last:
            print(f"  {current}")
            last = current
        if hub_pod:
            raise RuntimeError(f"remote profile created a Hub namespace user pod for {user}")
        if api_ready and remote_ready and remote_pod:
            return remote_pod
        time.sleep(5)
    print_pod_diagnostics(hub_namespace, user)
    print_pod_diagnostics(remote_namespace, user, kubeconfig=remote_kubeconfig)
    raise RuntimeError(f"timed out waiting for remote {user} server")


def wait_for_remote_pod_deleted(remote_namespace: str, remote_kubeconfig: str, user: str) -> None:
    for _ in range(60):
        pod = pod_for_user(remote_namespace, user, kubeconfig=remote_kubeconfig)
        if not pod:
            return
        time.sleep(2)
    raise RuntimeError(f"remote Pod still exists after stop for {user}")

def stop_and_delete_user(token: str, hub_url: str, namespace: str, user: str, keep: bool) -> None:
    status, _ = hub_api(token, "DELETE", hub_url, f"/hub/api/users/{user}/server")
    if status not in {202, 204, 404}:
        print(f"  WARN stop server returned HTTP {status}")
    if keep:
        return
    for _ in range(60):
        pod = pod_for_user(namespace, user)
        if not pod:
            break
        time.sleep(2)
    hub_api(token, "DELETE", hub_url, f"/hub/api/users/{user}")


def exec_check(namespace: str, pod_name: str, command: str, *, kubeconfig: str | None = None) -> None:
    kubectl(["exec", pod_name, "--", "bash", "-lc", command], namespace=namespace, kubeconfig=kubeconfig)


def encode_binder_spec(provider: str, spec: str) -> str:
    if provider == "gl" and "%2F" not in spec:
        namespace, sep, ref = spec.rpartition("/")
        if not sep or not namespace or not ref:
            raise RuntimeError("GitLab Binder spec must be <namespace>/<repo>/<ref>")
        return f"{urllib.parse.quote(namespace, safe='')}/{urllib.parse.quote(ref, safe='')}"
    return urllib.parse.quote(spec, safe="/%")


def read_binder_events(token: str, hub_url: str, provider: str, spec: str, timeout: int) -> tuple[str, dict[str, Any]]:
    encoded_provider = urllib.parse.quote(provider, safe="")
    encoded_spec = encode_binder_spec(provider, spec)
    url = f"{hub_url.rstrip('/')}/services/binder/build/{encoded_provider}/{encoded_spec}?build_only=true"
    request = urllib.request.Request(url, headers={"Authorization": f"token {token}"})
    image = ""
    ready: dict[str, Any] | None = None
    last_phase = ""
    deadline = time.monotonic() + timeout

    with urllib.request.urlopen(request, timeout=60) as response:
        for raw_line in response:
            if time.monotonic() > deadline:
                raise RuntimeError(f"timed out waiting for BinderHub build {provider}/{spec}")
            line = raw_line.decode(errors="replace").strip()
            if not line or line.startswith(":") or not line.startswith("data:"):
                continue
            payload = line.removeprefix("data:").strip()
            try:
                event = json.loads(payload)
            except json.JSONDecodeError as exc:
                raise RuntimeError(f"invalid BinderHub event: {payload}") from exc
            phase = event.get("phase", "")
            message = str(event.get("message", "")).replace("\n", " ")[:180]
            if phase != last_phase or phase in {"built", "failed", "ready"}:
                print(f"  binder phase={phase}: {message}")
                last_phase = phase
            if phase == "failed":
                raise RuntimeError(f"BinderHub build failed: {message}")
            if phase in {"built", "ready"}:
                image = event.get("imageName") or event.get("image") or image
            if phase == "ready":
                ready = event
                break

    if ready is None:
        raise RuntimeError(f"BinderHub build ended before ready event for {provider}/{spec}")
    if not image:
        raise RuntimeError(f"BinderHub ready event did not include prior built image for {provider}/{spec}")
    return image, ready


def run_binder_build_profile(
    token: str,
    hub_url: str,
    namespace: str,
    profile: dict[str, Any],
    check: ProfileCheck,
    prefix: str,
    timeout: int,
    keep: bool,
    provider: str,
    spec: str,
    image_prefix: str,
) -> None:
    image_option = profile.get("profile_options", {}).get("image", {})
    if not image_option.get("dynamic_image_building", {}).get("enabled"):
        raise RuntimeError(f"{check.display_name}: dynamic_image_building is not enabled")

    print(f"[profile] {check.display_name} provider={provider} spec={spec}")
    image, ready = read_binder_events(token, hub_url, provider, spec, timeout)
    if not image.startswith(image_prefix):
        raise RuntimeError(f"{check.display_name}: expected built image prefix {image_prefix}, got {image}")

    user = f"{prefix}-{check.user_suffix}"
    user_options = {
        "profile": profile["slug"],
        "image--unlisted-choice": image,
    }
    stop_and_delete_user(token, hub_url, namespace, user, keep=False)
    status, payload = hub_api(token, "POST", hub_url, f"/hub/api/users/{user}")
    if status not in {201, 409}:
        raise RuntimeError(f"create user failed HTTP {status}: {payload}")

    try:
        status, payload = hub_api(token, "POST", hub_url, f"/hub/api/users/{user}/server", user_options)
        if status not in {201, 202}:
            raise RuntimeError(f"spawn failed HTTP {status}: {payload}")
        pod = wait_for_server(token, hub_url, namespace, user, timeout)
        pod_name = pod["metadata"]["name"]
        pod_image = pod["spec"]["containers"][0]["image"]
        if pod_image != image:
            raise RuntimeError(f"{check.display_name}: expected image {image}, got {pod_image}")
        exec_check(namespace, pod_name, check.command)
        print(f"  ok pod={pod_name} image={pod_image}")
    finally:
        if keep:
            print(f"  kept user={user}")
        else:
            stop_and_delete_user(token, hub_url, namespace, user, keep=False)


def run_profile(
    token: str,
    hub_url: str,
    namespace: str,
    profiles: dict[str, dict[str, Any]],
    check: ProfileCheck,
    prefix: str,
    timeout: int,
    keep: bool,
    custom_image: str,
    binder_provider: str,
    binder_spec: str,
    binder_image_prefix: str,
    remote_kubeconfig: str | None = None,
    remote_namespace: str = DEFAULT_REMOTE_OUTPOST_NAMESPACE,
) -> None:
    profile = profiles[check.display_name]
    slug = profile["slug"]
    if check.binder_build:
        run_binder_build_profile(
            token,
            hub_url,
            namespace,
            profile,
            check,
            prefix,
            timeout,
            keep,
            binder_provider,
            binder_spec,
            binder_image_prefix,
        )
        return


    if check.remote_outpost:
        if not remote_kubeconfig:
            raise RuntimeError(f"{check.display_name}: --remote-kubeconfig is required")
        user = f"{prefix}-{check.user_suffix}"
        user_options = {"profile": slug}
        print(f"[profile] {check.display_name} user={user} slug={slug} remote_namespace={remote_namespace}")
        stop_and_delete_user(token, hub_url, namespace, user, keep=False)
        wait_for_remote_pod_deleted(remote_namespace, remote_kubeconfig, user)
        status, payload = hub_api(token, "POST", hub_url, f"/hub/api/users/{user}")
        if status not in {201, 409}:
            raise RuntimeError(f"create user failed HTTP {status}: {payload}")
        try:
            status, payload = hub_api(token, "POST", hub_url, f"/hub/api/users/{user}/server", user_options)
            if status not in {201, 202}:
                raise RuntimeError(f"spawn failed HTTP {status}: {payload}")
            pod = wait_for_remote_server(
                token,
                hub_url,
                namespace,
                remote_namespace,
                remote_kubeconfig,
                user,
                timeout,
            )
            pod_name = pod["metadata"]["name"]
            image = pod["spec"]["containers"][0]["image"]
            if check.expected_image and image != check.expected_image:
                raise RuntimeError(f"{check.display_name}: expected image {check.expected_image}, got {image}")
            if check.expected_label:
                labels = pod.get("metadata", {}).get("labels", {})
                actual_label = labels.get("community-profile")
                if actual_label != check.expected_label:
                    raise RuntimeError(
                        f"{check.display_name}: expected community-profile={check.expected_label}, got {actual_label}"
                    )
            exec_check(remote_namespace, pod_name, check.command, kubeconfig=remote_kubeconfig)
            print(f"  ok remote_pod={pod_name} image={image}")
        finally:
            if keep:
                print(f"  kept user={user}")
            else:
                stop_and_delete_user(token, hub_url, namespace, user, keep=False)
                wait_for_remote_pod_deleted(remote_namespace, remote_kubeconfig, user)
        return

    user = f"{prefix}-{check.user_suffix}"
    user_options: dict[str, Any] = {"profile": slug}
    expected_image = profile.get("kubespawner_override", {}).get("image")
    if check.unlisted_image is not None:
        expected_image = custom_image
        user_options["image--unlisted-choice"] = custom_image

    print(f"[profile] {check.display_name} user={user} slug={slug}")
    stop_and_delete_user(token, hub_url, namespace, user, keep=False)
    status, payload = hub_api(token, "POST", hub_url, f"/hub/api/users/{user}")
    if status not in {201, 409}:
        raise RuntimeError(f"create user failed HTTP {status}: {payload}")

    try:
        status, payload = hub_api(token, "POST", hub_url, f"/hub/api/users/{user}/server", user_options)
        if status not in {201, 202}:
            raise RuntimeError(f"spawn failed HTTP {status}: {payload}")
        pod = wait_for_server(token, hub_url, namespace, user, timeout)
        pod_name = pod["metadata"]["name"]
        image = pod["spec"]["containers"][0]["image"]
        if expected_image and image != expected_image:
            raise RuntimeError(f"{check.display_name}: expected image {expected_image}, got {image}")
        if check.expected_label:
            labels = pod.get("metadata", {}).get("labels", {})
            actual_label = labels.get("community-profile")
            if actual_label != check.expected_label:
                raise RuntimeError(
                    f"{check.display_name}: expected community-profile={check.expected_label}, got {actual_label}"
                )
        exec_check(namespace, pod_name, check.command)
        print(f"  ok pod={pod_name} image={image}")
    finally:
        if keep:
            print(f"  kept user={user}")
        else:
            stop_and_delete_user(token, hub_url, namespace, user, keep=False)


def percentile(values: list[float], percent: int) -> float:
    if not values:
        raise RuntimeError("cannot calculate percentile for empty values")
    index = max(0, math.ceil(len(values) * percent / 100) - 1)
    return sorted(values)[index]


def run_load_profile(
    token: str,
    hub_url: str,
    namespace: str,
    profiles: dict[str, dict[str, Any]],
    profile_name: str,
    prefix: str,
    timeout: int,
    keep: bool,
    count: int,
    concurrency: int,
    remote_kubeconfig: str | None,
    remote_namespace: str,
) -> None:
    if count < 1:
        raise RuntimeError("--load-count must be at least 1")
    if concurrency < 1:
        raise RuntimeError("--load-concurrency must be at least 1")

    check = next((item for item in PROFILE_CHECKS if item.display_name == profile_name), None)
    if check is None:
        raise RuntimeError(f"unknown load profile: {profile_name}")
    check = live_check_for_profile(check, profiles[profile_name])
    if not check.remote_outpost:
        raise RuntimeError("load testing currently supports only remote Outpost profiles")
    if not remote_kubeconfig:
        raise RuntimeError(f"{profile_name}: --remote-kubeconfig is required")

    profile = profiles[profile_name]
    slug = profile["slug"]
    max_workers = min(concurrency, count)

    def cleanup_user(user: str) -> None:
        stop_and_delete_user(token, hub_url, namespace, user, keep=False)
        wait_for_remote_pod_deleted(remote_namespace, remote_kubeconfig, user)

    users = [f"{prefix}-load-{index:03d}" for index in range(1, count + 1)]

    def run_one(user: str) -> dict[str, Any]:
        user_options = {"profile": slug}
        started = time.monotonic()
        print(f"[load] start user={user} profile={profile_name}")
        cleanup_user(user)
        status, payload = hub_api(token, "POST", hub_url, f"/hub/api/users/{user}")
        if status not in {201, 409}:
            raise RuntimeError(f"{user}: create user failed HTTP {status}: {payload}")
        status, payload = hub_api(token, "POST", hub_url, f"/hub/api/users/{user}/server", user_options)
        if status not in {201, 202}:
            raise RuntimeError(f"{user}: spawn failed HTTP {status}: {payload}")
        pod = wait_for_remote_server(
            token,
            hub_url,
            namespace,
            remote_namespace,
            remote_kubeconfig,
            user,
            timeout,
        )
        pod_name = pod["metadata"]["name"]
        image = pod["spec"]["containers"][0]["image"]
        if check.expected_image and image != check.expected_image:
            raise RuntimeError(f"{user}: expected image {check.expected_image}, got {image}")
        exec_check(remote_namespace, pod_name, check.command, kubeconfig=remote_kubeconfig)
        duration = time.monotonic() - started
        print(f"[load] ok user={user} pod={pod_name} seconds={duration:.1f}")
        return {"user": user, "pod": pod_name, "seconds": duration}

    print(
        f"[load] profile={profile_name} count={count} concurrency={max_workers} "
        f"remote_namespace={remote_namespace} timeout={timeout}s"
    )
    results: list[dict[str, Any]] = []
    try:
        with concurrent.futures.ThreadPoolExecutor(max_workers=max_workers) as executor:
            future_map = {executor.submit(run_one, user): user for user in users}
            for future in concurrent.futures.as_completed(future_map):
                user = future_map[future]
                try:
                    results.append(future.result())
                except Exception as exc:
                    raise RuntimeError(f"load user {user} failed") from exc
    finally:
        if keep:
            for user in users:
                print(f"[load] kept user={user}")
        else:
            for user in users:
                cleanup_user(user)

    durations = [result["seconds"] for result in results]
    print(
        "load profile passed "
        f"count={len(results)} p50={percentile(durations, 50):.1f}s "
        f"p95={percentile(durations, 95):.1f}s max={max(durations):.1f}s"
    )


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--hub-url", default=os.environ.get("HUB_URL", "https://hub.jetstream-cloud.org"))
    parser.add_argument("--namespace", default=os.environ.get("HUB_NAMESPACE", "jhub-prod"))
    parser.add_argument("--hub-secret", default=os.environ.get("HUB_SECRET", "hub"))
    parser.add_argument(
        "--token-key",
        default=os.environ.get("HUB_API_TOKEN_KEY", "hub.services.binder.apiToken"),
        help="Hub Secret data key containing service API token.",
    )
    parser.add_argument("--user-prefix", default=os.environ.get("E2E_USER_PREFIX", "community-e2e"))
    parser.add_argument("--timeout", type=int, default=int(os.environ.get("E2E_TIMEOUT", "900")))
    parser.add_argument("--custom-image", default=os.environ.get("E2E_CUSTOM_IMAGE", DEFAULT_CUSTOM_IMAGE))
    parser.add_argument("--binder-provider", default=os.environ.get("E2E_BINDER_PROVIDER", DEFAULT_BINDER_PROVIDER))
    parser.add_argument("--binder-spec", default=os.environ.get("E2E_BINDER_SPEC", DEFAULT_BINDER_SPEC))
    parser.add_argument(
        "--binder-image-prefix",
        default=os.environ.get("E2E_BINDER_IMAGE_PREFIX", DEFAULT_BINDER_IMAGE_PREFIX),
        help="Expected registry prefix for images built by BinderHub.",
    )
    parser.add_argument(
        "--remote-kubeconfig",
        default=os.environ.get("E2E_REMOTE_KUBECONFIG"),
        help="Kubeconfig for remote Outpost-backed profile validation.",
    )
    parser.add_argument(
        "--remote-namespace",
        default=os.environ.get("E2E_REMOTE_NAMESPACE", DEFAULT_REMOTE_OUTPOST_NAMESPACE),
        help="Remote namespace used by OutpostSpawner-backed profiles.",
    )
    parser.add_argument("--keep-users", action="store_true", help="Do not stop or delete synthetic users after tests.")
    parser.add_argument("--load-count", type=int, default=0, help="Run a concurrent load test with this many users.")
    parser.add_argument("--load-concurrency", type=int, default=10, help="Maximum concurrent users for --load-count.")
    parser.add_argument(
        "--load-profile",
        choices=[check.display_name for check in PROFILE_CHECKS],
        default="AI-Unlocked 26 Environment",
        help="Profile display name to load test. Defaults to the remote AI-Unlocked profile when used on hub-test.",
    )
    parser.add_argument(
        "--profiles",
        nargs="*",
        choices=[check.display_name for check in PROFILE_CHECKS],
        help="Profile display names to test. Defaults to all profiles.",
    )
    args = parser.parse_args()

    token = get_token(args.namespace, args.hub_secret, args.token_key)
    values = load_hub_values(args.namespace, args.hub_secret)
    profiles = get_profiles(values)
    if args.load_count:
        requested = [args.load_profile]
    elif args.profiles:
        requested = args.profiles
    else:
        requested = [check.display_name for check in PROFILE_CHECKS if check.display_name in profiles]
        if not requested:
            raise RuntimeError("no known live profiles found")

    missing = [name for name in requested if name not in profiles]
    if missing:
        raise RuntimeError(f"missing live profiles: {missing}")

    if args.load_count:
        run_load_profile(
            token,
            args.hub_url,
            args.namespace,
            profiles,
            args.load_profile,
            args.user_prefix,
            args.timeout,
            args.keep_users,
            args.load_count,
            args.load_concurrency,
            args.remote_kubeconfig,
            args.remote_namespace,
        )
        return 0

    checks = [
        live_check_for_profile(check, profiles[check.display_name])
        for check in PROFILE_CHECKS
        if check.display_name in requested
    ]
    print(f"hub={args.hub_url} namespace={args.namespace} profiles={len(checks)} timeout={args.timeout}s")
    for check in checks:
        run_profile(
            token,
            args.hub_url,
            args.namespace,
            profiles,
            check,
            args.user_prefix,
            args.timeout,
            args.keep_users,
            args.custom_image,
            args.binder_provider,
            args.binder_spec,
            args.binder_image_prefix,
            remote_kubeconfig=args.remote_kubeconfig,
            remote_namespace=args.remote_namespace,
        )
    print("profile e2e passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
