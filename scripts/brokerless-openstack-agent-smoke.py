#!/usr/bin/env python3
"""Brokerless user-agent OpenStack node-launch smoke.

This harness proves the first brokerless control boundary:

- a Central Hub side signer creates signed desired state;
- a user-side agent validates policy before mutation;
- only the user-side agent calls OpenStack;
- the live path creates and deletes one private VM with no floating IP.
"""

from __future__ import annotations

import argparse
import base64
import dataclasses
import hashlib
import json
import os
import re
import subprocess
import sys
import time
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path
from typing import Any

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import (
    Ed25519PrivateKey,
    Ed25519PublicKey,
)


UUID_RE = re.compile(
    r"^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-"
    r"[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"
)

DEFAULT_OPENRC = Path.home() / ".config/openstack/app-cred-codex-tra230023-openrc.sh"
DEFAULT_PROJECT_NAME = "TRA230023"
DEFAULT_IMAGE_NAME = "Featured-Minimal-Ubuntu24"
DEFAULT_FLAVOR = "m3.small"
DEFAULT_NETWORK_NAME = "auto_allocated_network"
DEFAULT_RESOURCE_PREFIX = "js2-brokerless-agent"
DEFAULT_HUB_USER = "codex-smoke-user"
DEFAULT_SIGNER = "central-hub-smoke"
DEFAULT_KEY_ID = "central-hub-smoke-ed25519"


class SmokeError(RuntimeError):
    """Raised when the smoke cannot safely continue."""


class Denied(RuntimeError):
    """Raised when the agent denies desired state."""


def utc_now() -> datetime:
    return datetime.now(timezone.utc)


def utc_stamp() -> str:
    return utc_now().strftime("%Y%m%d%H%M%S")


def iso_utc(value: datetime) -> str:
    return value.astimezone(timezone.utc).replace(microsecond=0).isoformat().replace(
        "+00:00", "Z"
    )


def parse_iso_utc(value: str) -> datetime:
    return datetime.fromisoformat(value.replace("Z", "+00:00")).astimezone(
        timezone.utc
    )


def canonical_json(value: Any) -> bytes:
    return json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=True).encode(
        "utf-8"
    )


def b64encode(value: bytes) -> str:
    return base64.b64encode(value).decode("ascii")


def b64decode(value: str) -> bytes:
    return base64.b64decode(value.encode("ascii"), validate=True)


def require_uuid(name: str, value: str) -> None:
    if not UUID_RE.match(value):
        raise SmokeError(f"{name} must be a pinned UUID, got: {value or '<empty>'}")


def require_cmd(name: str) -> None:
    result = subprocess.run(
        ["bash", "-lc", f"command -v {name}"],
        check=False,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    if result.returncode != 0:
        raise SmokeError(f"missing command: {name}")


def audit(event: str, **fields: Any) -> None:
    record = {"event": event, **fields}
    print("AUDIT " + json.dumps(record, sort_keys=True))


@dataclasses.dataclass(frozen=True)
class DesiredDefaults:
    project_id: str
    flavor: str
    image: str
    network: str
    ttl_hours: int
    hub_user: str = DEFAULT_HUB_USER
    backend: str = "openstack"
    action: str = "create_node"
    no_floating_ip: bool = True

    def payload(self, request_id: str | None = None) -> dict[str, Any]:
        return {
            "schema_version": "v1alpha1",
            "request_id": request_id or str(uuid.uuid4()),
            "hub_user": self.hub_user,
            "project_id": self.project_id,
            "action": self.action,
            "backend": self.backend,
            "flavor": self.flavor,
            "image": self.image,
            "network": self.network,
            "ttl_hours": self.ttl_hours,
            "no_floating_ip": self.no_floating_ip,
        }


class HubSigner:
    def __init__(self, signer: str = DEFAULT_SIGNER, key_id: str = DEFAULT_KEY_ID):
        self.signer = signer
        self.key_id = key_id
        self.private_key = Ed25519PrivateKey.generate()
        self.public_key = self.private_key.public_key()

    def public_key_bytes(self) -> bytes:
        return self.public_key.public_bytes(
            encoding=serialization.Encoding.Raw,
            format=serialization.PublicFormat.Raw,
        )

    def sign(
        self,
        payload: dict[str, Any],
        issued_at: datetime | None = None,
        expires_at: datetime | None = None,
        nonce: str | None = None,
    ) -> dict[str, Any]:
        issued = issued_at or utc_now()
        expires = expires_at or (issued + timedelta(hours=int(payload["ttl_hours"])))
        body = {
            "payload": payload,
            "signer": self.signer,
            "issued_at": iso_utc(issued),
            "expires_at": iso_utc(expires),
            "nonce": nonce or payload["request_id"],
            "key_id": self.key_id,
        }
        signature = self.private_key.sign(canonical_json(body))
        return {**body, "signature": b64encode(signature)}


@dataclasses.dataclass
class AgentPolicy:
    project_id: str
    hub_user: str
    signer: str
    key_id: str
    public_key: bytes
    max_ttl_hours: int = 4
    backend: str = "openstack"
    action: str = "create_node"
    consumed_request_ids: set[str] = dataclasses.field(default_factory=set)


class BrokerlessAgent:
    def __init__(self, policy: AgentPolicy):
        self.policy = policy
        self.public_key = Ed25519PublicKey.from_public_bytes(policy.public_key)

    def validate(self, envelope: dict[str, Any]) -> dict[str, Any]:
        audit(
            "request_received",
            request_id=envelope.get("payload", {}).get("request_id"),
            project_id=envelope.get("payload", {}).get("project_id"),
        )
        signature = envelope.get("signature")
        if not signature:
            raise Denied("missing_signature")

        body = {key: envelope.get(key) for key in (
            "payload",
            "signer",
            "issued_at",
            "expires_at",
            "nonce",
            "key_id",
        )}
        try:
            self.public_key.verify(b64decode(signature), canonical_json(body))
        except (InvalidSignature, ValueError):
            raise Denied("invalid_signature") from None

        payload = envelope.get("payload")
        if not isinstance(payload, dict):
            raise Denied("invalid_payload")

        request_id = str(payload.get("request_id", ""))
        issued_at = parse_iso_utc(str(envelope["issued_at"]))
        expires_at = parse_iso_utc(str(envelope["expires_at"]))
        now = utc_now()

        if envelope.get("signer") != self.policy.signer:
            raise Denied("unexpected_signer")
        if envelope.get("key_id") != self.policy.key_id:
            raise Denied("unexpected_key_id")
        if issued_at > now + timedelta(minutes=5):
            raise Denied("issued_in_future")
        if expires_at <= now:
            raise Denied("expired")
        if expires_at - issued_at > timedelta(hours=self.policy.max_ttl_hours):
            raise Denied("ttl_too_long")
        if request_id in self.policy.consumed_request_ids:
            raise Denied("replay")
        if payload.get("schema_version") != "v1alpha1":
            raise Denied("unsupported_schema")
        if payload.get("hub_user") != self.policy.hub_user:
            raise Denied("hub_user_mismatch")
        if payload.get("project_id") != self.policy.project_id:
            raise Denied("project_mismatch")
        if payload.get("backend") != self.policy.backend:
            raise Denied("backend_disabled")
        if payload.get("action") != self.policy.action:
            raise Denied("action_disabled")
        if payload.get("no_floating_ip") is not True:
            raise Denied("no_floating_ip_required")

        self.policy.consumed_request_ids.add(request_id)
        audit(
            "signature_verified",
            request_id=request_id,
            project_id=payload.get("project_id"),
            hub_user_hash=hashlib.sha256(
                str(payload.get("hub_user")).encode("utf-8")
            ).hexdigest()[:16],
        )
        return payload


def expect_denied(
    label: str,
    envelope: dict[str, Any],
    policy: AgentPolicy,
    expected_reason: str,
) -> None:
    agent = BrokerlessAgent(policy)
    try:
        agent.validate(envelope)
    except Denied as exc:
        reason = str(exc)
        if reason != expected_reason:
            raise SmokeError(
                f"{label} denied with wrong reason: expected={expected_reason} actual={reason}"
            )
        print(f"PASS denial {label}: {reason}")
        return
    raise SmokeError(f"{label} was accepted unexpectedly")


def run_local_denial_tests() -> None:
    signer = HubSigner()
    defaults = DesiredDefaults(
        project_id="project-a",
        flavor=DEFAULT_FLAVOR,
        image=str(uuid.uuid4()),
        network=str(uuid.uuid4()),
        ttl_hours=2,
    )
    base_policy = AgentPolicy(
        project_id="project-a",
        hub_user=DEFAULT_HUB_USER,
        signer=DEFAULT_SIGNER,
        key_id=DEFAULT_KEY_ID,
        public_key=signer.public_key_bytes(),
    )

    valid_payload = defaults.payload()
    unsigned = signer.sign(valid_payload)
    unsigned.pop("signature")
    expect_denied("unsigned", unsigned, dataclasses.replace(base_policy), "missing_signature")

    tampered = signer.sign(defaults.payload())
    tampered["payload"] = {**tampered["payload"], "flavor": "m3.medium"}
    expect_denied("tampered", tampered, dataclasses.replace(base_policy), "invalid_signature")

    no_fip_payload = {**defaults.payload(), "no_floating_ip": False}
    expect_denied(
        "no-floating-ip-false",
        signer.sign(no_fip_payload),
        dataclasses.replace(base_policy),
        "no_floating_ip_required",
    )

    issued = utc_now() - timedelta(hours=3)
    expired_payload = defaults.payload()
    expired = signer.sign(
        expired_payload,
        issued_at=issued,
        expires_at=issued + timedelta(hours=1),
    )
    expect_denied("expired", expired, dataclasses.replace(base_policy), "expired")

    mismatched = signer.sign({**defaults.payload(), "project_id": "project-b"})
    expect_denied(
        "project-mismatch",
        mismatched,
        dataclasses.replace(base_policy),
        "project_mismatch",
    )

    replay_policy = dataclasses.replace(base_policy)
    replay_agent = BrokerlessAgent(replay_policy)
    replay_envelope = signer.sign(defaults.payload())
    replay_agent.validate(replay_envelope)
    try:
        replay_agent.validate(replay_envelope)
    except Denied as exc:
        if str(exc) != "replay":
            raise SmokeError(f"replay denied with wrong reason: {exc}") from exc
        print("PASS denial replay: replay")
    else:
        raise SmokeError("replay was accepted unexpectedly")

    print("Brokerless local denial tests PASSED")


@dataclasses.dataclass(frozen=True)
class Config:
    openrc: Path
    project_name: str
    image_name: str
    image_id: str
    flavor: str
    network_name: str
    resource_prefix: str
    smoke_id: str
    ttl_hours: int
    keep_resources: bool

    @property
    def run_prefix(self) -> str:
        return f"{self.resource_prefix}-{self.smoke_id}"


@dataclasses.dataclass(frozen=True)
class Preflight:
    project_id: str
    project_name: str
    image_id: str
    network_id: str
    flavor: str
    vcpus: int
    ram_mb: int
    port_quota: int | None
    port_used: int


class OpenStackCli:
    def __init__(self, openrc: Path):
        self.openrc = openrc

    def run(self, *args: str, check: bool = True) -> subprocess.CompletedProcess[str]:
        cmd = [
            "bash",
            "-lc",
            'set +x; source "$1"; shift; exec openstack "$@"',
            "openstack-openrc",
            str(self.openrc),
            *[str(arg) for arg in args],
        ]
        result = subprocess.run(cmd, check=False, capture_output=True, text=True)
        if check and result.returncode != 0:
            detail = (result.stderr or result.stdout).strip()
            raise SmokeError(
                f"openstack {' '.join(args[:3])} failed with code {result.returncode}: {detail}"
            )
        return result

    def json(self, *args: str) -> Any:
        result = self.run(*args)
        text = result.stdout.strip()
        if not text:
            return None
        return json.loads(text)

    def value(self, *args: str) -> str:
        return self.run(*args).stdout.strip()


def json_field(data: dict[str, Any], *names: str) -> Any:
    for name in names:
        if name in data and data[name] is not None:
            return data[name]
    return None


def limit_value(data: Any, name: str) -> int | None:
    if isinstance(data, list):
        for item in data:
            if item.get("Name") == name:
                value = item.get("Value")
                return None if value in (None, "", "None", "null") else int(value)
    if isinstance(data, dict) and name in data:
        value = data[name]
        return None if value in (None, "", "None", "null") else int(value)
    return None


def quota_value(data: Any, *names: str) -> int | None:
    if not isinstance(data, dict):
        return None
    for name in names:
        if name in data and data[name] is not None:
            return int(data[name])
    return None


def check_limit(label: str, limit: int | None, used: int, needed: int) -> None:
    if limit is None or limit == -1:
        return
    if used + needed > limit:
        raise SmokeError(
            f"quota check failed for {label}: used={used} needed={needed} limit={limit}"
        )


def run_preflight(config: Config) -> Preflight:
    if not config.openrc.exists():
        raise SmokeError(f"OpenRC not found: {config.openrc}")

    require_cmd("openstack")
    oscli = OpenStackCli(config.openrc)
    audit("preflight_started", project_name=config.project_name)

    project_id = oscli.value("token", "issue", "-f", "value", "-c", "project_id")
    project_name = oscli.value("project", "show", project_id, "-f", "value", "-c", "name")
    if project_name != config.project_name:
        raise SmokeError(
            "OpenRC scoped to unexpected project: "
            f"expected={config.project_name} actual={project_name} id={project_id}"
        )

    if config.image_id:
        require_uuid("OPENSTACK_IMAGE_ID", config.image_id)
        image = oscli.json("image", "show", config.image_id, "-f", "json")
    else:
        image = oscli.json("image", "show", config.image_name, "-f", "json")
    image_id = str(json_field(image, "id", "ID"))
    require_uuid("image id", image_id)

    network = oscli.json("network", "show", config.network_name, "-f", "json")
    network_id = str(json_field(network, "id", "ID"))
    require_uuid("network id", network_id)

    flavor = oscli.json("flavor", "show", config.flavor, "-f", "json")
    vcpus = int(json_field(flavor, "vcpus", "VCPUs"))
    ram_mb = int(json_field(flavor, "ram", "RAM"))

    limits = oscli.json("limits", "show", "--absolute", "-f", "json")
    check_limit(
        "instances",
        limit_value(limits, "max_total_instances"),
        limit_value(limits, "total_instances_used") or 0,
        1,
    )
    check_limit(
        "cores",
        limit_value(limits, "max_total_cores"),
        limit_value(limits, "total_cores_used") or 0,
        vcpus,
    )
    check_limit(
        "ram",
        limit_value(limits, "max_total_ram_size"),
        limit_value(limits, "total_ram_used") or 0,
        ram_mb,
    )

    quota = oscli.json("quota", "show", "-f", "json")
    port_quota = quota_value(quota, "ports", "port")
    port_used = len(oscli.json("port", "list", "-f", "json"))
    check_limit("ports", port_quota, port_used, 1)

    audit(
        "preflight_passed",
        project_id=project_id,
        project_name=project_name,
        image_id=image_id,
        network_id=network_id,
        flavor=config.flavor,
        needed_instances=1,
        needed_vcpus=vcpus,
        needed_ram_mb=ram_mb,
        needed_ports=1,
    )
    print(
        "PREFLIGHT "
        f"project={project_name} project_id={project_id} image={image_id} "
        f"flavor={config.flavor} network={network_id} "
        f"needed_vcpus={vcpus} needed_ram_mb={ram_mb} needed_ports=1"
    )
    print("Brokerless OpenStack agent preflight PASSED")
    return Preflight(
        project_id=project_id,
        project_name=project_name,
        image_id=image_id,
        network_id=network_id,
        flavor=config.flavor,
        vcpus=vcpus,
        ram_mb=ram_mb,
        port_quota=port_quota,
        port_used=port_used,
    )


def tag_args(request_id: str) -> list[str]:
    return [
        "--tag",
        "js2-brokerless-agent",
        "--tag",
        "brokerless-agent-smoke",
        "--tag",
        f"request-{request_id[:12]}",
    ]


def tag_set(data: dict[str, Any]) -> set[str]:
    raw = json_field(data, "tags", "Tags")
    if isinstance(raw, list):
        return {str(item) for item in raw}
    if isinstance(raw, str):
        cleaned = raw.strip("[]")
        return {item.strip(" '\"") for item in cleaned.split(",") if item.strip()}
    return set()


def verify_required_tags(label: str, data: dict[str, Any], request_id: str) -> None:
    required = {
        "js2-brokerless-agent",
        "brokerless-agent-smoke",
        f"request-{request_id[:12]}",
    }
    actual = tag_set(data)
    missing = sorted(required - actual)
    if missing:
        raise SmokeError(f"{label} missing expected tags: {missing}")


def wait_for_port_delete(oscli: OpenStackCli, port_id: str) -> None:
    for _ in range(30):
        result = oscli.run("port", "show", port_id, "-f", "json", check=False)
        if result.returncode != 0:
            return
        delete = oscli.run("port", "delete", port_id, check=False)
        if delete.returncode == 0:
            return
        time.sleep(2)
    raise SmokeError(f"port cleanup failed for {port_id}")


def cleanup_live_resources(
    oscli: OpenStackCli,
    server_id: str | None,
    port_id: str | None,
) -> None:
    if server_id:
        audit("resource_delete_started", resource_ids=[f"server:{server_id}"])
        oscli.run("server", "delete", "--wait", server_id, check=False)
        audit("resource_delete_observed", resource_ids=[f"server:{server_id}"])
    if port_id:
        audit("resource_delete_started", resource_ids=[f"port:{port_id}"])
        wait_for_port_delete(oscli, port_id)
        audit("resource_delete_observed", resource_ids=[f"port:{port_id}"])


def readback_owned(config: Config, oscli: OpenStackCli) -> tuple[list[Any], list[Any]]:
    servers = oscli.json("server", "list", "--tags", "js2-brokerless-agent", "-f", "json")
    ports = oscli.json("port", "list", "--tags", "js2-brokerless-agent", "-f", "json")
    server_leftovers = [
        item for item in servers if str(item.get("Name", "")).startswith(config.run_prefix)
    ]
    port_leftovers = [
        item for item in ports if str(item.get("Name", "")).startswith(config.run_prefix)
    ]
    return server_leftovers, port_leftovers


def run_live(config: Config) -> None:
    if os.environ.get("OPENSTACK_SMOKE_CONFIRM") != "live-brokerless-agent-node":
        raise SmokeError(
            "set OPENSTACK_SMOKE_CONFIRM=live-brokerless-agent-node "
            "to allow live OpenStack mutation"
        )
    require_uuid("OPENSTACK_IMAGE_ID", config.image_id)

    preflight = run_preflight(config)
    signer = HubSigner()
    policy = AgentPolicy(
        project_id=preflight.project_id,
        hub_user=DEFAULT_HUB_USER,
        signer=DEFAULT_SIGNER,
        key_id=DEFAULT_KEY_ID,
        public_key=signer.public_key_bytes(),
    )
    agent = BrokerlessAgent(policy)
    desired = DesiredDefaults(
        project_id=preflight.project_id,
        flavor=config.flavor,
        image=preflight.image_id,
        network=preflight.network_id,
        ttl_hours=config.ttl_hours,
    ).payload()
    envelope = signer.sign(desired)
    payload = agent.validate(envelope)

    oscli = OpenStackCli(config.openrc)
    request_id = str(payload["request_id"])
    hub_user_hash = hashlib.sha256(str(payload["hub_user"]).encode("utf-8")).hexdigest()[:16]
    ttl_expiry = iso_utc(utc_now() + timedelta(hours=int(payload["ttl_hours"])))
    server_name = f"{config.run_prefix}-server"
    port_name = f"{config.run_prefix}-port"
    server_id: str | None = None
    port_id: str | None = None

    try:
        audit("resource_create_started", request_id=request_id, resources=["port"])
        port = oscli.json(
            "port",
            "create",
            "-f",
            "json",
            "--network",
            str(payload["network"]),
            "--no-security-group",
            "--description",
            f"Disposable brokerless agent smoke {config.smoke_id}",
            *tag_args(request_id),
            port_name,
        )
        port_id = str(json_field(port, "id", "ID"))
        require_uuid("port id", port_id)
        port_show = oscli.json("port", "show", port_id, "-f", "json")
        verify_required_tags("port", port_show, request_id)

        fips = oscli.json("floating", "ip", "list", "--port", port_id, "-f", "json")
        if fips:
            raise SmokeError(f"unexpected floating IP attached to port {port_id}")

        audit(
            "resource_create_observed",
            request_id=request_id,
            project_id=payload["project_id"],
            resource_ids=[f"port:{port_id}"],
        )
        audit("resource_create_started", request_id=request_id, resources=["server"])
        server = oscli.json(
            "server",
            "create",
            "-f",
            "json",
            "--wait",
            "--flavor",
            str(payload["flavor"]),
            "--image",
            str(payload["image"]),
            "--nic",
            f"port-id={port_id}",
            "--description",
            f"Disposable brokerless agent smoke {config.smoke_id}",
            *tag_args(request_id),
            "--property",
            "managed-by=js2-brokerless-agent",
            "--property",
            f"request-id={request_id}",
            "--property",
            f"project-id={payload['project_id']}",
            "--property",
            f"hub-user-hash={hub_user_hash}",
            "--property",
            f"ttl-expiry={ttl_expiry}",
            server_name,
        )
        server_id = str(json_field(server, "id", "ID"))
        require_uuid("server id", server_id)
        server_show = oscli.json("server", "show", server_id, "-f", "json")
        verify_required_tags("server", server_show, request_id)
        status = str(json_field(server_show, "status", "Status"))
        if status.upper() != "ACTIVE":
            raise SmokeError(f"server did not reach ACTIVE: {server_id} status={status}")

        fips = oscli.json("floating", "ip", "list", "--port", port_id, "-f", "json")
        if fips:
            raise SmokeError(f"unexpected floating IP attached to port {port_id}")

        audit(
            "resource_create_observed",
            request_id=request_id,
            project_id=payload["project_id"],
            resource_ids=[f"server:{server_id}", f"port:{port_id}"],
            state="ACTIVE",
        )
        result = {
            "schema_version": "v1alpha1",
            "request_id": request_id,
            "state": "created",
            "project_id": payload["project_id"],
            "resources": [
                {"type": "server", "id": server_id, "name": server_name},
                {"type": "port", "id": port_id, "name": port_name},
            ],
            "error": None,
        }
        print("RESULT " + json.dumps(result, sort_keys=True))
    finally:
        if config.keep_resources:
            print("KEEP_OPENSTACK_RESOURCES=1 set; skipping cleanup")
        else:
            cleanup_live_resources(oscli, server_id, port_id)

    if not config.keep_resources:
        server_leftovers, port_leftovers = readback_owned(config, oscli)
        if server_leftovers or port_leftovers:
            raise SmokeError(
                "cleanup read-back found leftovers: "
                f"servers={server_leftovers} ports={port_leftovers}"
            )
        audit("cleanup_readback_passed", resource_prefix=config.run_prefix)
        print("Cleanup read-back found no brokerless smoke servers or ports")

    print("Brokerless OpenStack agent live smoke PASSED")


def load_config() -> Config:
    return Config(
        openrc=Path(os.environ.get("TRA_OPENRC", str(DEFAULT_OPENRC))).expanduser(),
        project_name=os.environ.get("OPENSTACK_PROJECT_NAME", DEFAULT_PROJECT_NAME),
        image_name=os.environ.get("OPENSTACK_IMAGE_NAME", DEFAULT_IMAGE_NAME),
        image_id=os.environ.get("OPENSTACK_IMAGE_ID", ""),
        flavor=os.environ.get("OPENSTACK_FLAVOR", DEFAULT_FLAVOR),
        network_name=os.environ.get("OPENSTACK_NETWORK_NAME", DEFAULT_NETWORK_NAME),
        resource_prefix=os.environ.get("RESOURCE_PREFIX", DEFAULT_RESOURCE_PREFIX),
        smoke_id=os.environ.get("SMOKE_ID", utc_stamp()),
        ttl_hours=int(os.environ.get("BROKERLESS_TTL_HOURS", "2")),
        keep_resources=os.environ.get("KEEP_OPENSTACK_RESOURCES") == "1",
    )


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Brokerless user-agent OpenStack node-launch smoke"
    )
    parser.add_argument("--local-denial-tests", action="store_true")
    parser.add_argument("--preflight", action="store_true")
    parser.add_argument("--live", action="store_true")
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    if not (args.local_denial_tests or args.preflight or args.live):
        print("Choose one mode: --local-denial-tests, --preflight, or --live", file=sys.stderr)
        return 2

    try:
        if args.local_denial_tests:
            run_local_denial_tests()
        if args.preflight:
            run_preflight(load_config())
        if args.live:
            run_local_denial_tests()
            run_live(load_config())
        return 0
    except Denied as exc:
        print(f"DENIED {exc}", file=sys.stderr)
        return 1
    except SmokeError as exc:
        audit("request_failed", error=str(exc))
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
