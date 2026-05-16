#!/usr/bin/env python3
"""Open config MRs when Community Hub prod profile image digests are stale."""

from __future__ import annotations

import argparse
import json
import os
import re
import sys
import tomllib
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass
from pathlib import Path
from typing import Any


IMAGE_DIGEST_RE = re.compile(r"sha256:[a-f0-9]{64}")


@dataclass(frozen=True)
class Profile:
    key: str
    display_name: str
    project_path: str
    repository: str
    values_path: str
    readme_path: str


class ApiError(RuntimeError):
    def __init__(self, message: str, status: int | None = None) -> None:
        super().__init__(message)
        self.status = status


def env_truthy(name: str) -> bool:
    return os.environ.get(name, "").lower() in {"1", "true", "yes", "on"}


def project_ref(value: str) -> str:
    return urllib.parse.quote(value, safe="")


def api_request(
    method: str,
    url: str,
    *,
    token: str | None = None,
    data: dict[str, Any] | None = None,
) -> tuple[Any, dict[str, str]]:
    body = None
    headers = {"Accept": "application/json"}
    if token:
        headers["PRIVATE-TOKEN"] = token
    if data is not None:
        body = json.dumps(data).encode()
        headers["Content-Type"] = "application/json"
    request = urllib.request.Request(url, data=body, headers=headers, method=method)
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            payload = response.read().decode()
            parsed = json.loads(payload) if payload else None
            return parsed, {key.lower(): value for key, value in response.headers.items()}
    except urllib.error.HTTPError as error:
        payload = error.read().decode()
        raise ApiError(f"{method} {url} failed with HTTP {error.code}: {payload}", error.code) from error


def load_profiles(path: Path) -> list[Profile]:
    data = tomllib.loads(path.read_text())
    profiles = [Profile(**item) for item in data.get("profiles", [])]
    keys = [profile.key for profile in profiles]
    if len(keys) != len(set(keys)):
        raise RuntimeError(f"profile keys must be unique: {keys}")
    if not profiles:
        raise RuntimeError(f"no profiles found in {path}")
    return profiles


def list_registry_repositories(api_url: str, project: str, token: str | None) -> list[dict[str, Any]]:
    repos: list[dict[str, Any]] = []
    page = "1"
    while page:
        url = (
            f"{api_url}/projects/{project_ref(project)}/registry/repositories"
            f"?per_page=100&page={urllib.parse.quote(page)}"
        )
        payload, headers = api_request("GET", url, token=token)
        repos.extend(payload or [])
        page = headers.get("x-next-page", "")
    return repos


def registry_tag_digest(
    api_url: str,
    project: str,
    repository_location: str,
    tag: str,
    token: str | None,
) -> str:
    repos = list_registry_repositories(api_url, project, token)
    matches = [repo for repo in repos if repo.get("location") == repository_location]
    if len(matches) != 1:
        locations = ", ".join(sorted(str(repo.get("location")) for repo in repos))
        raise RuntimeError(f"expected one registry repo {repository_location!r}, found {len(matches)} in {locations}")
    repo_id = matches[0]["id"]
    url = (
        f"{api_url}/projects/{project_ref(project)}/registry/repositories/{repo_id}"
        f"/tags/{urllib.parse.quote(tag, safe='')}"
    )
    payload, _ = api_request("GET", url, token=token)
    digest = payload.get("digest") if isinstance(payload, dict) else None
    if not isinstance(digest, str) or not IMAGE_DIGEST_RE.fullmatch(digest):
        raise RuntimeError(f"registry tag {repository_location}:{tag} returned invalid digest {digest!r}")
    return digest


def update_values_text(text: str, profile: Profile, new_digest: str) -> tuple[str, str]:
    pattern = re.compile(
        rf"(?P<prefix>- display_name: {re.escape(profile.display_name)}\n"
        rf"(?:(?!\n    - display_name:).)*?\n        image: )"
        rf"(?P<image>{re.escape(profile.repository)}@(?P<digest>sha256:[a-f0-9]{{64}}))",
        re.DOTALL,
    )
    matches = list(pattern.finditer(text))
    if len(matches) != 1:
        raise RuntimeError(f"expected one prod image for {profile.display_name}, found {len(matches)}")
    current = matches[0].group("digest")
    updated = pattern.sub(rf"\g<prefix>{profile.repository}@{new_digest}", text)
    return updated, current


def update_readme_text(text: str, profile: Profile, new_digest: str) -> str:
    new_image = f"{profile.repository}@{new_digest}"
    row_re = re.compile(rf"^\| `{re.escape(profile.display_name)}` \| (?P<test>[^|]+) \| (?P<prod>[^|]+) \| (?P<label>[^|]+) \|$", re.MULTILINE)
    matches = list(row_re.finditer(text))
    if len(matches) != 1:
        raise RuntimeError(f"expected one README table row for {profile.display_name}, found {len(matches)}")
    match = matches[0]
    test = match.group("test").strip()
    label = match.group("label").strip()
    row = f"| `{profile.display_name}` | {test} | `{new_image}` | {label} |"
    return text[: match.start()] + row + text[match.end() :]


def get_file_raw(api_url: str, target_project: str, file_path: str, ref: str, token: str) -> str | None:
    encoded_path = urllib.parse.quote(file_path, safe="")
    encoded_ref = urllib.parse.quote(ref, safe="")
    url = f"{api_url}/projects/{project_ref(target_project)}/repository/files/{encoded_path}/raw?ref={encoded_ref}"
    try:
        request = urllib.request.Request(url, headers={"PRIVATE-TOKEN": token}, method="GET")
        with urllib.request.urlopen(request, timeout=60) as response:
            return response.read().decode()
    except urllib.error.HTTPError as error:
        if error.code == 404:
            return None
        raise


def branch_exists(api_url: str, target_project: str, branch: str, token: str) -> bool:
    url = f"{api_url}/projects/{project_ref(target_project)}/repository/branches/{urllib.parse.quote(branch, safe='')}"
    try:
        api_request("GET", url, token=token)
        return True
    except ApiError as error:
        if error.status == 404:
            return False
        raise


def commit_files(
    api_url: str,
    target_project: str,
    branch: str,
    default_branch: str,
    files: dict[str, str],
    message: str,
    token: str,
) -> None:
    exists = branch_exists(api_url, target_project, branch, token)
    if exists:
        unchanged = True
        for path, content in files.items():
            if get_file_raw(api_url, target_project, path, branch, token) != content:
                unchanged = False
                break
        if unchanged:
            print(f"branch {branch} already has desired files")
            return
    data: dict[str, Any] = {
        "branch": branch,
        "commit_message": message,
        "actions": [
            {"action": "update", "file_path": path, "content": content}
            for path, content in sorted(files.items())
        ],
    }
    if not exists:
        data["start_branch"] = default_branch
    url = f"{api_url}/projects/{project_ref(target_project)}/repository/commits"
    api_request("POST", url, token=token, data=data)


def render_markdown(api_url: str, target_project: str, text: str, token: str) -> None:
    payload, _ = api_request(
        "POST",
        f"{api_url}/markdown",
        token=token,
        data={"text": text, "gfm": True, "project": target_project},
    )
    html = payload.get("html") if isinstance(payload, dict) else None
    if not isinstance(html, str) or not html:
        raise RuntimeError("GitLab Markdown render returned empty HTML")


def upsert_merge_request(
    api_url: str,
    target_project: str,
    branch: str,
    default_branch: str,
    title: str,
    description: str,
    token: str,
) -> str:
    render_markdown(api_url, target_project, description, token)
    query = urllib.parse.urlencode({"state": "opened", "source_branch": branch})
    payload, _ = api_request("GET", f"{api_url}/projects/{project_ref(target_project)}/merge_requests?{query}", token=token)
    matches = payload or []
    if matches:
        iid = matches[0]["iid"]
        result, _ = api_request(
            "PUT",
            f"{api_url}/projects/{project_ref(target_project)}/merge_requests/{iid}",
            token=token,
            data={"title": title, "description": description},
        )
        return result["web_url"]
    result, _ = api_request(
        "POST",
        f"{api_url}/projects/{project_ref(target_project)}/merge_requests",
        token=token,
        data={
            "source_branch": branch,
            "target_branch": default_branch,
            "title": title,
            "description": description,
            "remove_source_branch": True,
        },
    )
    return result["web_url"]


def assert_write_allowed(dry_run: bool) -> str | None:
    token = os.environ.get("HUBS_AUTOMATION_TOKEN")
    if dry_run:
        return token
    source = os.environ.get("CI_PIPELINE_SOURCE")
    branch = os.environ.get("CI_COMMIT_BRANCH")
    default_branch = os.environ.get("CI_DEFAULT_BRANCH", "main")
    if source not in {"schedule", "web"}:
        raise RuntimeError(f"write mode allowed only from schedule/web pipelines, got {source!r}")
    if branch and branch != default_branch:
        raise RuntimeError(f"write mode allowed only on default branch {default_branch!r}, got {branch!r}")
    if not token:
        raise RuntimeError("HUBS_AUTOMATION_TOKEN is required for write mode")
    return token


def build_description(profile: Profile, old_digest: str, new_digest: str) -> str:
    return f"""## Problem
- Production `{profile.display_name}` pins `{profile.repository}@{old_digest}`.
- The profile image `latest` tag now resolves to `{new_digest}`.

## Solution
- Update the production profile image digest to `{profile.repository}@{new_digest}`.
- Update the Community profile README table.
- Keep test on `:latest`.

## Risk
- Low. This changes only the production digest for one curated profile.
- Argo CD will reconcile production after merge.

## Validation
- Automation detected profile image digest drift.
- Config MR pipeline will run CUE and image-source validation.

## Rollback
- Revert this MR to restore the previous production digest.
"""


def process_profile(
    profile: Profile,
    *,
    repo_root: Path,
    api_url: str,
    target_project: str,
    default_branch: str,
    dry_run: bool,
    token: str | None,
) -> bool:
    read_token = token or os.environ.get("GITLAB_TOKEN")
    desired_digest = registry_tag_digest(api_url, profile.project_path, profile.repository, "latest", read_token)
    values_path = repo_root / profile.values_path
    readme_path = repo_root / profile.readme_path
    values_updated, current_digest = update_values_text(values_path.read_text(), profile, desired_digest)

    print(f"profile={profile.key}")
    print(f"current={current_digest}")
    print(f"desired={desired_digest}")
    if current_digest == desired_digest:
        print(f"{profile.key}: prod digest is current")
        return False

    readme_updated = update_readme_text(readme_path.read_text(), profile, desired_digest)
    digest_short = desired_digest.split(":", 1)[1][:12]
    branch = f"bot/update-community-profile-{profile.key}-{digest_short}"
    title = f"community: update {profile.key} image digest"
    description = build_description(profile, current_digest, desired_digest)
    print(f"branch={branch}")
    print(f"title={title}")
    if dry_run:
        print("dry-run: no branch or MR created")
        return True
    if not target_project:
        raise RuntimeError("CI_PROJECT_PATH or --target-project is required for write mode")
    assert token is not None
    commit_files(
        api_url,
        target_project,
        branch,
        default_branch,
        {
            profile.values_path: values_updated,
            profile.readme_path: readme_updated,
        },
        title,
        token,
    )
    url = upsert_merge_request(api_url, target_project, branch, default_branch, title, description, token)
    print(url)
    return True


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", default="automation/community-profile-images.toml")
    parser.add_argument("--repo-root", default=".")
    parser.add_argument("--profile", action="append", help="Profile key to check. Defaults to all profiles.")
    parser.add_argument("--api-url", default=os.environ.get("CI_API_V4_URL", "https://gitlab.com/api/v4"))
    parser.add_argument("--target-project", default=os.environ.get("CI_PROJECT_PATH", ""))
    parser.add_argument("--default-branch", default=os.environ.get("CI_DEFAULT_BRANCH", "main"))
    parser.add_argument("--dry-run", action="store_true", default=env_truthy("DRY_RUN"))
    args = parser.parse_args()

    token = assert_write_allowed(args.dry_run)
    repo_root = Path(args.repo_root)
    profiles = load_profiles(repo_root / args.manifest)
    if args.profile:
        requested = set(args.profile)
        profiles = [profile for profile in profiles if profile.key in requested]
        missing = requested - {profile.key for profile in profiles}
        if missing:
            raise RuntimeError(f"unknown profile key(s): {sorted(missing)}")

    changed = False
    for profile in profiles:
        changed = process_profile(
            profile,
            repo_root=repo_root,
            api_url=args.api_url,
            target_project=args.target_project,
            default_branch=args.default_branch,
            dry_run=args.dry_run,
            token=token,
        ) or changed
    if not changed:
        print("all managed profile digests are current")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        raise SystemExit(1)
