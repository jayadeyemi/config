#!/usr/bin/env python3
"""Open config MRs when Community Hub profile image digests are stale."""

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
DEFAULT_REVIEWER_USERNAME = "julianpistorius"


@dataclass(frozen=True)
class Profile:
    key: str
    display_name: str
    project_path: str
    repository: str
    values_path: str
    readme_path: str
    env_var: str = ""


@dataclass(frozen=True)
class ProfileChange:
    profile: Profile
    old_digest: str
    new_digest: str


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
    if profile.env_var:
        pattern = re.compile(
            rf"(?P<prefix>^[ \t]*{re.escape(profile.env_var)}:[ \t]*)"
            rf"(?P<image>{re.escape(profile.repository)}@(?P<digest>sha256:[a-f0-9]{{64}}))",
            re.MULTILINE,
        )
    else:
        pattern = re.compile(
            rf"(?P<prefix>- display_name: {re.escape(profile.display_name)}\n"
            rf"(?:(?!\n    - display_name:).)*?\n        image: )"
            rf"(?P<image>{re.escape(profile.repository)}@(?P<digest>sha256:[a-f0-9]{{64}}))",
            re.DOTALL,
        )
    matches = list(pattern.finditer(text))
    if len(matches) != 1:
        raise RuntimeError(f"expected one managed image for {profile.display_name} in {profile.values_path}, found {len(matches)}")
    current = matches[0].group("digest")
    updated = pattern.sub(rf"\g<prefix>{profile.repository}@{new_digest}", text)
    return updated, current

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
    actions: list[dict[str, str]] = []
    for path, content in sorted(files.items()):
        current = get_file_raw(api_url, target_project, path, branch if exists else default_branch, token)
        if current == content:
            continue
        actions.append(
            {
                "action": "update" if current is not None else "create",
                "file_path": path,
                "content": content,
            }
        )
    if not actions:
        print(f"branch {branch} already has desired files")
        return
    data: dict[str, Any] = {
        "branch": branch,
        "commit_message": message,
        "actions": actions,
    }
    if not exists:
        data["start_branch"] = default_branch
    url = f"{api_url}/projects/{project_ref(target_project)}/repository/commits"
    api_request("POST", url, token=token, data=data)


def user_id_for_username(api_url: str, username: str, token: str) -> int:
    query = urllib.parse.urlencode({"username": username})
    payload, _ = api_request("GET", f"{api_url}/users?{query}", token=token)
    matches = [user for user in payload or [] if user.get("username") == username]
    if len(matches) != 1:
        raise RuntimeError(f"expected one GitLab user {username!r}, found {len(matches)}")
    user_id = matches[0].get("id")
    if not isinstance(user_id, int):
        raise RuntimeError(f"GitLab user {username!r} returned invalid id {user_id!r}")
    return user_id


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
    reviewer_username: str = DEFAULT_REVIEWER_USERNAME,
) -> str:
    render_markdown(api_url, target_project, description, token)
    reviewer_id = user_id_for_username(api_url, reviewer_username, token)
    query = urllib.parse.urlencode({"state": "opened", "source_branch": branch})
    payload, _ = api_request("GET", f"{api_url}/projects/{project_ref(target_project)}/merge_requests?{query}", token=token)
    matches = payload or []
    if matches:
        iid = matches[0]["iid"]
        result, _ = api_request(
            "PUT",
            f"{api_url}/projects/{project_ref(target_project)}/merge_requests/{iid}",
            token=token,
            data={"title": title, "description": description, "reviewer_ids": [reviewer_id]},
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
            "reviewer_ids": [reviewer_id],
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


def build_description(changes: list[ProfileChange]) -> str:
    rows = "\n".join(
        "| `{key}` | `{name}` | `{old}` | `{new}` |".format(
            key=change.profile.key,
            name=change.profile.display_name,
            old=f"{change.profile.repository}@{change.old_digest}",
            new=f"{change.profile.repository}@{change.new_digest}",
        )
        for change in changes
    )
    profile_count = len(changes)
    problem_line = (
        "- 1 managed curated profile pins a stale image digest."
        if profile_count == 1
        else f"- {profile_count} managed curated profiles pin stale image digests."
    )
    return f"""## Problem
{problem_line}
- Per-image digest MRs conflict because they edit shared profile values files.

## Solution
- Update all stale managed profile image digests in one batch MR.
- Manage both production and hub-test profile digests.

| Profile key | Profile | Old image | New image |
| --- | --- | --- | --- |
{rows}

## Risk
- Low to medium. This changes curated profile image digests and hub-test profile visibility.
- Argo CD will reconcile production after merge.

## Validation
- Automation detected profile image digest drift for each profile listed above.
- Config MR pipeline will run CUE and image-source validation.

## Rollback
- Revert this MR to restore the previous digests.

## Reviewer Notes
- Automation assigned reviewer `julianpistorius`.

## LLM Agent Disclosure
This MR was generated and validated by an LLM agent (Codex), with user-directed oversight.
"""


def collect_changes(
    profiles: list[Profile],
    *,
    repo_root: Path,
    api_url: str,
    token: str | None,
) -> list[ProfileChange]:
    read_token = token or os.environ.get("GITLAB_TOKEN")
    changes: list[ProfileChange] = []
    for profile in profiles:
        desired_digest = registry_tag_digest(api_url, profile.project_path, profile.repository, "latest", read_token)
        values_path = repo_root / profile.values_path
        _, current_digest = update_values_text(values_path.read_text(), profile, desired_digest)

        print(f"profile={profile.key}")
        print(f"current={current_digest}")
        print(f"desired={desired_digest}")
        if current_digest == desired_digest:
            print(f"{profile.key}: managed digest is current")
            continue
        changes.append(ProfileChange(profile=profile, old_digest=current_digest, new_digest=desired_digest))
    return changes


def build_updated_files(repo_root: Path, changes: list[ProfileChange]) -> dict[str, str]:
    files: dict[str, str] = {}
    for change in changes:
        profile = change.profile
        values_path = profile.values_path
        values_text = files.get(values_path)
        if values_text is None:
            values_text = (repo_root / values_path).read_text()

        values_updated, current_digest = update_values_text(values_text, profile, change.new_digest)
        if current_digest != change.old_digest:
            raise RuntimeError(
                f"{profile.key} current digest changed while building files: "
                f"expected {change.old_digest}, found {current_digest}"
            )
        files[values_path] = values_updated
    return files


def process_profiles(
    profiles: list[Profile],
    *,
    repo_root: Path,
    api_url: str,
    target_project: str,
    default_branch: str,
    branch: str,
    dry_run: bool,
    token: str | None,
) -> bool:
    changes = collect_changes(profiles, repo_root=repo_root, api_url=api_url, token=token)
    if not changes:
        return False

    files = build_updated_files(repo_root, changes)
    title = "community: update profile image digests"
    description = build_description(changes)
    print(f"branch={branch}")
    print(f"title={title}")
    print(f"changed_profiles={','.join(change.profile.key for change in changes)}")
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
        files,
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
    parser.add_argument("--branch", default="bot/update-community-profile-digests")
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

    changed = process_profiles(
        profiles,
        repo_root=repo_root,
        api_url=args.api_url,
        target_project=args.target_project,
        default_branch=args.default_branch,
        branch=args.branch,
        dry_run=args.dry_run,
        token=token,
    )
    if not changed:
        print("all managed profile digests are current")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        raise SystemExit(1)
