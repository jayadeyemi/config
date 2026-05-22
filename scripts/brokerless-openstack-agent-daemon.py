#!/usr/bin/env python3
"""Local brokerless user-agent daemon skeleton.

This is the next brokerless slice after the live one-node smoke. It keeps all
tests local and uses a fake OpenStack adapter. It does not call OpenStack.
"""

from __future__ import annotations

import argparse
import dataclasses
import hashlib
import importlib.util
import json
import sys
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any


sys.dont_write_bytecode = True

SMOKE_PATH = Path(__file__).with_name("brokerless-openstack-agent-smoke.py")
spec = importlib.util.spec_from_file_location("brokerless_openstack_agent_smoke", SMOKE_PATH)
if spec is None or spec.loader is None:
    raise RuntimeError(f"cannot load smoke helpers from {SMOKE_PATH}")
smoke = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = smoke
spec.loader.exec_module(smoke)


DEFAULT_STATE_PATH = Path("brokerless-agent-state.json")
DEFAULT_HOST = "127.0.0.1"
DEFAULT_PORT = 8765
DEFAULT_PROJECT_ID = "local-project"
DEFAULT_HUB_USER = smoke.DEFAULT_HUB_USER
DEFAULT_RESOURCE_PREFIX = "js2-brokerless-agent-local"


def json_bytes(value: Any) -> bytes:
    return json.dumps(value, sort_keys=True, separators=(",", ":")).encode("utf-8")


def utc_now() -> datetime:
    return datetime.now(timezone.utc)


def iso_utc(value: datetime) -> str:
    return value.astimezone(timezone.utc).replace(microsecond=0).isoformat().replace(
        "+00:00", "Z"
    )


def parse_iso_utc(value: str) -> datetime:
    return datetime.fromisoformat(value.replace("Z", "+00:00")).astimezone(
        timezone.utc
    )


def hub_user_hash(hub_user: str) -> str:
    return hashlib.sha256(hub_user.encode("utf-8")).hexdigest()[:16]


def redacted_desired(payload: dict[str, Any]) -> dict[str, Any]:
    return {
        "schema_version": payload.get("schema_version"),
        "request_id": payload.get("request_id"),
        "hub_user_hash": hub_user_hash(str(payload.get("hub_user"))),
        "project_id": payload.get("project_id"),
        "action": payload.get("action"),
        "backend": payload.get("backend"),
        "flavor": payload.get("flavor"),
        "image": payload.get("image"),
        "network": payload.get("network"),
        "ttl_hours": payload.get("ttl_hours"),
        "no_floating_ip": payload.get("no_floating_ip"),
    }


def result_payload(
    request_id: str | None,
    state: str,
    project_id: str | None,
    resources: list[dict[str, str]] | None = None,
    error: str | None = None,
) -> dict[str, Any]:
    return {
        "schema_version": "v1alpha1",
        "request_id": request_id,
        "state": state,
        "project_id": project_id,
        "resources": resources or [],
        "error": error,
    }


class StateStore:
    def __init__(self, path: Path):
        self.path = path
        self.lock = threading.Lock()

    def _empty(self) -> dict[str, Any]:
        return {"schema_version": "v1alpha1", "requests": {}, "audit": []}

    def load(self) -> dict[str, Any]:
        if not self.path.exists():
            return self._empty()
        return json.loads(self.path.read_text(encoding="utf-8"))

    def save(self, state: dict[str, Any]) -> None:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        tmp = self.path.with_suffix(self.path.suffix + ".tmp")
        tmp.write_text(json.dumps(state, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        tmp.replace(self.path)

    def upsert_request(self, record: dict[str, Any]) -> None:
        with self.lock:
            state = self.load()
            state["requests"][record["request_id"]] = record
            self.save(state)

    def get_request(self, request_id: str) -> dict[str, Any] | None:
        with self.lock:
            return self.load()["requests"].get(request_id)

    def add_audit(self, event: str, **fields: Any) -> None:
        with self.lock:
            state = self.load()
            state["audit"].append({"event": event, "at": iso_utc(utc_now()), **fields})
            self.save(state)

    def requests(self) -> dict[str, dict[str, Any]]:
        with self.lock:
            return self.load()["requests"]


class FakeOpenStackAdapter:
    def __init__(self, prefix: str = DEFAULT_RESOURCE_PREFIX):
        self.prefix = prefix
        self.resources: dict[str, dict[str, str]] = {}
        self.counter = 0

    def create_node(self, payload: dict[str, Any]) -> list[dict[str, str]]:
        self.counter += 1
        short_request = str(payload["request_id"])[:12]
        server = {
            "type": "server",
            "id": f"fake-server-{self.counter}",
            "name": f"{self.prefix}-{short_request}-server",
        }
        port = {
            "type": "port",
            "id": f"fake-port-{self.counter}",
            "name": f"{self.prefix}-{short_request}-port",
        }
        self.resources[server["id"]] = server
        self.resources[port["id"]] = port
        return [server, port]

    def delete_resources(self, resources: list[dict[str, str]]) -> list[dict[str, str]]:
        deleted = []
        for resource in resources:
            stored = self.resources.pop(resource["id"], None)
            if stored:
                deleted.append(stored)
        return deleted

    def resource_count(self) -> int:
        return len(self.resources)


class BrokerlessAgentService:
    def __init__(
        self,
        policy: Any,
        store: StateStore,
        adapter: FakeOpenStackAdapter,
    ):
        self.agent = smoke.BrokerlessAgent(policy)
        self.store = store
        self.adapter = adapter

    def submit_desired_state(self, envelope: dict[str, Any]) -> tuple[int, dict[str, Any]]:
        payload = envelope.get("payload") if isinstance(envelope, dict) else None
        request_id = payload.get("request_id") if isinstance(payload, dict) else None
        project_id = payload.get("project_id") if isinstance(payload, dict) else None
        try:
            validated = self.agent.validate(envelope)
            resources = self.adapter.create_node(validated)
            ttl_expiry = iso_utc(utc_now() + timedelta(hours=int(validated["ttl_hours"])))
            record = {
                "request_id": validated["request_id"],
                "state": "created",
                "project_id": validated["project_id"],
                "hub_user_hash": hub_user_hash(validated["hub_user"]),
                "desired": redacted_desired(validated),
                "resources": resources,
                "ttl_expiry": ttl_expiry,
                "error": None,
            }
            self.store.upsert_request(record)
            self.store.add_audit(
                "resource_create_observed",
                request_id=validated["request_id"],
                project_id=validated["project_id"],
                resource_ids=[f"{item['type']}:{item['id']}" for item in resources],
            )
            return 200, result_payload(
                validated["request_id"], "created", validated["project_id"], resources
            )
        except smoke.Denied as exc:
            reason = str(exc)
            self.store.add_audit(
                "request_denied",
                request_id=request_id,
                project_id=project_id,
                reason=reason,
            )
            return 403, result_payload(request_id, "denied", project_id, error=reason)

    def get_request(self, request_id: str) -> tuple[int, dict[str, Any]]:
        record = self.store.get_request(request_id)
        if not record:
            return 404, result_payload(request_id, "failed", None, error="not_found")
        return 200, result_payload(
            record["request_id"],
            record["state"],
            record["project_id"],
            record.get("resources", []),
            record.get("error"),
        )

    def reconcile(self) -> tuple[int, dict[str, Any]]:
        now = utc_now()
        deleted: list[dict[str, str]] = []
        for record in self.store.requests().values():
            if record.get("state") != "created":
                continue
            if parse_iso_utc(record["ttl_expiry"]) > now:
                continue
            deleted.extend(self.adapter.delete_resources(record.get("resources", [])))
            record = {**record, "state": "deleted"}
            self.store.upsert_request(record)
        self.store.add_audit(
            "cleanup_reconcile_observed",
            resource_ids=[f"{item['type']}:{item['id']}" for item in deleted],
        )
        return 200, {
            "schema_version": "v1alpha1",
            "state": "reconciled",
            "deleted": deleted,
            "remaining_resources": self.adapter.resource_count(),
        }


class AgentHttpServer(ThreadingHTTPServer):
    def __init__(self, server_address: tuple[str, int], service: BrokerlessAgentService):
        super().__init__(server_address, AgentHandler)
        self.service = service


class AgentHandler(BaseHTTPRequestHandler):
    server: AgentHttpServer

    def do_POST(self) -> None:
        if self.path == "/v1/desired-state":
            body = self._read_json()
            status, response = self.server.service.submit_desired_state(body)
            self._write_json(status, response)
            return
        if self.path == "/v1/reconcile":
            status, response = self.server.service.reconcile()
            self._write_json(status, response)
            return
        self._write_json(404, {"error": "not_found"})

    def do_GET(self) -> None:
        prefix = "/v1/requests/"
        if self.path.startswith(prefix):
            request_id = self.path[len(prefix) :]
            status, response = self.server.service.get_request(request_id)
            self._write_json(status, response)
            return
        self._write_json(404, {"error": "not_found"})

    def log_message(self, format: str, *args: Any) -> None:
        return

    def _read_json(self) -> dict[str, Any]:
        length = int(self.headers.get("content-length", "0"))
        raw = self.rfile.read(length)
        return json.loads(raw.decode("utf-8"))

    def _write_json(self, status: int, value: dict[str, Any]) -> None:
        raw = json_bytes(value)
        self.send_response(status)
        self.send_header("content-type", "application/json")
        self.send_header("content-length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)


def make_service(state_path: Path, signer: Any | None = None) -> tuple[BrokerlessAgentService, Any]:
    signer = signer or smoke.HubSigner()
    policy = smoke.AgentPolicy(
        project_id=DEFAULT_PROJECT_ID,
        hub_user=DEFAULT_HUB_USER,
        signer=smoke.DEFAULT_SIGNER,
        key_id=smoke.DEFAULT_KEY_ID,
        public_key=signer.public_key_bytes(),
    )
    service = BrokerlessAgentService(policy, StateStore(state_path), FakeOpenStackAdapter())
    return service, signer


def run_server(host: str, port: int, state_path: Path) -> None:
    if host != "127.0.0.1":
        raise SystemExit("daemon skeleton must bind only to 127.0.0.1")
    service, _ = make_service(state_path)
    server = AgentHttpServer((host, port), service)
    print(f"brokerless agent daemon listening on http://{host}:{server.server_port}")
    server.serve_forever()


def post_json(url: str, value: dict[str, Any]) -> tuple[int, dict[str, Any]]:
    request = urllib.request.Request(
        url,
        data=json_bytes(value),
        headers={"content-type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(request, timeout=10) as response:
            return response.status, json.loads(response.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        return exc.code, json.loads(exc.read().decode("utf-8"))


def get_json(url: str) -> tuple[int, dict[str, Any]]:
    try:
        with urllib.request.urlopen(url, timeout=10) as response:
            return response.status, json.loads(response.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        return exc.code, json.loads(exc.read().decode("utf-8"))


def desired_payload(**overrides: Any) -> dict[str, Any]:
    defaults = smoke.DesiredDefaults(
        project_id=DEFAULT_PROJECT_ID,
        flavor="m3.small",
        image="fake-image",
        network="fake-network",
        ttl_hours=2,
    ).payload()
    return {**defaults, **overrides}


class AgentDaemonContractTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.state_path = Path(self.tmp.name) / "state.json"
        self.service, self.signer = make_service(self.state_path)
        self.server = AgentHttpServer(("127.0.0.1", 0), self.service)
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        self.base_url = f"http://127.0.0.1:{self.server.server_port}"

    def tearDown(self) -> None:
        self.server.shutdown()
        self.server.server_close()
        self.thread.join(timeout=5)
        self.tmp.cleanup()

    def sign(self, payload: dict[str, Any]) -> dict[str, Any]:
        return self.signer.sign(payload)

    def post_desired(self, envelope: dict[str, Any]) -> tuple[int, dict[str, Any]]:
        return post_json(f"{self.base_url}/v1/desired-state", envelope)

    def test_accepts_valid_desired_state_and_redacts_status(self) -> None:
        envelope = self.sign(desired_payload())
        status, response = self.post_desired(envelope)
        self.assertEqual(status, 200)
        self.assertEqual(response["state"], "created")
        self.assertEqual(len(response["resources"]), 2)
        self.assertNotIn("signature", json.dumps(response))

        status, observed = get_json(f"{self.base_url}/v1/requests/{response['request_id']}")
        self.assertEqual(status, 200)
        self.assertEqual(observed["state"], "created")
        self.assertNotIn("signature", json.dumps(observed))
        self.assertNotIn("fake-private-key", self.state_path.read_text(encoding="utf-8"))

    def test_denies_unsigned_tampered_expired_replayed_project_and_fip_requests(self) -> None:
        unsigned = self.sign(desired_payload())
        unsigned.pop("signature")
        self.assert_denied(unsigned, "missing_signature")

        tampered = self.sign(desired_payload())
        tampered["payload"] = {**tampered["payload"], "flavor": "m3.medium"}
        self.assert_denied(tampered, "invalid_signature")

        issued = utc_now() - timedelta(hours=3)
        expired = self.signer.sign(
            desired_payload(),
            issued_at=issued,
            expires_at=issued + timedelta(hours=1),
        )
        self.assert_denied(expired, "expired")

        replay = self.sign(desired_payload())
        status, _ = self.post_desired(replay)
        self.assertEqual(status, 200)
        self.assert_denied(replay, "replay")

        self.assert_denied(
            self.sign(desired_payload(project_id="other-project")),
            "project_mismatch",
        )
        self.assert_denied(
            self.sign(desired_payload(no_floating_ip=False)),
            "no_floating_ip_required",
        )

    def test_reconcile_deletes_expired_fake_resources(self) -> None:
        status, response = self.post_desired(self.sign(desired_payload()))
        self.assertEqual(status, 200)
        request_id = response["request_id"]

        state = json.loads(self.state_path.read_text(encoding="utf-8"))
        state["requests"][request_id]["ttl_expiry"] = iso_utc(
            utc_now() - timedelta(minutes=1)
        )
        self.state_path.write_text(
            json.dumps(state, indent=2, sort_keys=True) + "\n",
            encoding="utf-8",
        )

        status, reconciled = post_json(f"{self.base_url}/v1/reconcile", {})
        self.assertEqual(status, 200)
        self.assertEqual(reconciled["state"], "reconciled")
        self.assertEqual(reconciled["remaining_resources"], 0)

        status, observed = get_json(f"{self.base_url}/v1/requests/{request_id}")
        self.assertEqual(status, 200)
        self.assertEqual(observed["state"], "deleted")

    def assert_denied(self, envelope: dict[str, Any], reason: str) -> None:
        before = self.service.adapter.resource_count()
        status, response = self.post_desired(envelope)
        self.assertEqual(status, 403)
        self.assertEqual(response["state"], "denied")
        self.assertEqual(response["error"], reason)
        self.assertEqual(self.service.adapter.resource_count(), before)


def run_contract_tests() -> int:
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(AgentDaemonContractTests)
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    return 0 if result.wasSuccessful() else 1


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Local brokerless agent daemon skeleton")
    parser.add_argument("--serve", action="store_true")
    parser.add_argument("--run-contract-tests", action="store_true")
    parser.add_argument("--host", default=DEFAULT_HOST)
    parser.add_argument("--port", type=int, default=DEFAULT_PORT)
    parser.add_argument("--state-file", type=Path, default=DEFAULT_STATE_PATH)
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    if args.run_contract_tests:
        return run_contract_tests()
    if args.serve:
        run_server(args.host, args.port, args.state_file)
        return 0
    print("Choose --serve or --run-contract-tests", file=sys.stderr)
    return 2


if __name__ == "__main__":
    raise SystemExit(main())
