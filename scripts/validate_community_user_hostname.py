#!/usr/bin/env python3
"""Validate Community Hub user-pod hostname hook behavior."""

from __future__ import annotations

import asyncio
import re
from pathlib import Path
from types import SimpleNamespace


ROOT = Path(__file__).resolve().parents[1]
BASE_VALUES = ROOT / "projects/community/values/base.yaml"
EXTRA_CONFIG_KEY = "    20-js2-user-hostname: |"
HOSTNAME_RE = re.compile(r"^[a-z0-9]([a-z0-9-]*[a-z0-9])?$")


def extract_extra_config(path: Path) -> str:
    lines = path.read_text().splitlines()
    for index, line in enumerate(lines):
        if line != EXTRA_CONFIG_KEY:
            continue

        body: list[str] = []
        for raw_line in lines[index + 1 :]:
            if not raw_line.strip():
                body.append("")
                continue

            indent = len(raw_line) - len(raw_line.lstrip(" "))
            if indent <= 4:
                break
            if indent < 6:
                raise AssertionError(f"unexpected indentation: {raw_line}")
            body.append(raw_line[6:])

        return "\n".join(body) + "\n"

    raise AssertionError(f"missing {EXTRA_CONFIG_KEY.strip()} in {path}")


class FakeUser:
    def __init__(self, name: str | None, auth_state=None):
        self.name = name
        self._auth_state = auth_state

    async def get_auth_state(self):
        if isinstance(self._auth_state, Exception):
            raise self._auth_state
        return self._auth_state


class FakeSpawner:
    def __init__(self, user: FakeUser):
        self.user = user


def fake_pod():
    return SimpleNamespace(spec=SimpleNamespace(hostname=None))


async def run_hook(hook, user: FakeUser) -> str:
    pod = await hook(FakeSpawner(user), fake_pod())
    return pod.spec.hostname


async def main() -> int:
    config = SimpleNamespace(KubeSpawner=SimpleNamespace())
    namespace = {"c": config}
    source = extract_extra_config(BASE_VALUES)
    exec(compile(source, f"{BASE_VALUES}:20-js2-user-hostname", "exec"), namespace)

    safe_hostname = namespace["_safe_hostname"]
    hook = config.KubeSpawner.modify_pod_hook

    assert safe_hostname("julianp@access-ci.org") == "js2-julianp-access-ci-org"
    assert safe_hostname("LENACOKE") == "js2-lenacoke"
    assert safe_hostname("!@#$") == "js2-user"

    long_hostname = safe_hostname("a" * 90 + "@access-ci.org")
    assert len(long_hostname) <= 63
    assert HOSTNAME_RE.match(long_hostname), long_hostname

    assert (
        await run_hook(hook, FakeUser("julianp@access-ci.org", RuntimeError()))
        == "js2-julianp-access-ci-org"
    )
    assert (
        await run_hook(
            hook,
            FakeUser("", {"oauth_user": {"eppn": "zegraber@access-ci.org"}}),
        )
        == "js2-zegraber-access-ci-org"
    )
    assert (
        await run_hook(
            hook,
            FakeUser(None, {"oauth_user": {"email": "nsmith1@example.org"}}),
        )
        == "js2-nsmith1-example-org"
    )
    assert await run_hook(hook, FakeUser("", None)) == "js2-user"

    print("community user hostname validation passed")
    return 0


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main()))
