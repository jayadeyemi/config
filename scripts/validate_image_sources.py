#!/usr/bin/env python3
"""Reject Docker Hub, unqualified, and unsanctioned latest-tag image references."""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path


IMAGE_RE = re.compile(r"^[ \t]*image:[ \t]*[\"']?([^\"'\s#]+)", re.MULTILINE)
DOCKER_HUB_PREFIXES = (
    "docker.io/",
    "index.docker.io/",
    "registry-1.docker.io/",
)
PLACEHOLDER_IMAGES = {
    "{value}",
}
ALLOWED_LATEST_IMAGES = {
    "registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/imgs/opencode:latest",
    "registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/opencode-devops:latest",
    "registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/ai-unlocked-26:latest",
    "registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/marimo:latest",
}


def is_unqualified(image: str) -> bool:
    base = image.split("@", 1)[0]
    first = base.split("/", 1)[0]
    return "/" not in base or ("." not in first and ":" not in first and first != "localhost")


def uses_latest(image: str) -> bool:
    base = image.split("@", 1)[0]
    last = base.rsplit("/", 1)[-1]
    return last.endswith(":latest") or ":latest-" in last


def validate_image(image: str) -> list[str]:
    errors: list[str] = []
    if image in PLACEHOLDER_IMAGES:
        return errors
    lowered = image.lower()
    if lowered.startswith(DOCKER_HUB_PREFIXES):
        errors.append("Docker Hub image reference")
    if is_unqualified(image):
        errors.append("unqualified image reference")
    if uses_latest(image) and image not in ALLOWED_LATEST_IMAGES:
        errors.append("latest tag")
    return errors


def scan_text(label: str, text: str) -> list[str]:
    findings: list[str] = []
    for match in IMAGE_RE.finditer(text):
        image = match.group(1)
        line = text.count("\n", 0, match.start(1)) + 1
        for error in validate_image(image):
            findings.append(f"{label}:{line}: {error}: {image}")
    return findings


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("paths", nargs="*", help="Rendered YAML files to inspect. Reads stdin if omitted.")
    args = parser.parse_args()

    findings: list[str] = []
    if args.paths:
        for raw_path in args.paths:
            path = Path(raw_path)
            findings.extend(scan_text(str(path), path.read_text()))
    else:
        findings.extend(scan_text("<stdin>", sys.stdin.read()))

    if findings:
        print("\n".join(findings), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
