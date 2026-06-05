#!/usr/bin/env python3
"""Tests for check_community_profile_images.py."""

from __future__ import annotations

import re
import tempfile
import unittest
from pathlib import Path

import check_community_profile_images as updater


PROFILE = updater.Profile(
    key="opencode-devops",
    display_name="DevOps Environment",
    project_path="jetstream-cloud/jetstream2/eot/hubs/images/opencode-devops",
    repository="registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/opencode-devops",
    values_path="projects/community/values/prod.yaml",
    readme_path="projects/community/README.md",
)

MARIMO_PROFILE = updater.Profile(
    key="marimo",
    display_name="Marimo Environment",
    project_path="jetstream-cloud/jetstream2/eot/hubs/images/marimo",
    repository="registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/images/marimo",
    values_path="projects/community/values/prod.yaml",
    readme_path="projects/community/README.md",
)


class UpdateProfileImageTest(unittest.TestCase):
    def test_updates_prod_values_image(self) -> None:
        old = "sha256:" + "a" * 64
        new = "sha256:" + "b" * 64
        text = f"""
singleuser:
  profileList:
    - display_name: CPU Environment
      kubespawner_override:
        image: quay.io/jupyter/scipy-notebook:python-3.13.12
    - display_name: DevOps Environment
      kubespawner_override:
        image: {PROFILE.repository}@{old}
        image_pull_policy: IfNotPresent
    - display_name: AI-Unlocked 26 Environment
      kubespawner_override:
        image: registry.gitlab.com/example/ai@sha256:{'c' * 64}
"""

        updated, current = updater.update_values_text(text, PROFILE, new)

        self.assertEqual(current, old)
        self.assertIn(f"{PROFILE.repository}@{new}", updated)
        self.assertNotIn(f"{PROFILE.repository}@{old}", updated)


    def test_updates_env_var_image(self) -> None:
        old = "sha256:" + "a" * 64
        new = "sha256:" + "b" * 64
        profile = updater.Profile(
            key="test-opencode",
            display_name="OpenCode Environment",
            project_path="jetstream-cloud/jetstream2/eot/hubs/imgs",
            repository="registry.gitlab.com/jetstream-cloud/jetstream2/eot/hubs/imgs/opencode",
            values_path="projects/community/values/test.yaml",
            readme_path="projects/community/README.md",
            env_var="TRA230023_OPENCODE_IMAGE",
        )
        text = f"""
hub:
  extraEnv:
    TRA230023_OPENCODE_IMAGE: {profile.repository}@{old}
"""

        updated, current = updater.update_values_text(text, profile, new)

        self.assertEqual(current, old)
        self.assertIn(f"TRA230023_OPENCODE_IMAGE: {profile.repository}@{new}", updated)
        self.assertNotIn(old, updated)

    def test_load_profiles_rejects_duplicate_keys(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "profiles.toml"
            path.write_text(
                """
[[profiles]]
key = "x"
display_name = "One"
project_path = "p"
repository = "r"
values_path = "v"
readme_path = "m"

[[profiles]]
key = "x"
display_name = "Two"
project_path = "p"
repository = "r"
values_path = "v"
readme_path = "m"
"""
            )
            with self.assertRaisesRegex(RuntimeError, "profile keys must be unique"):
                updater.load_profiles(path)

    def test_build_updated_files_batches_profiles_in_same_files(self) -> None:
        old_devops = "sha256:" + "a" * 64
        new_devops = "sha256:" + "b" * 64
        old_marimo = "sha256:" + "c" * 64
        new_marimo = "sha256:" + "d" * 64
        with tempfile.TemporaryDirectory() as tmp:
            repo_root = Path(tmp)
            values_path = repo_root / PROFILE.values_path
            values_path.parent.mkdir(parents=True)
            values_path.write_text(
                f"""
singleuser:
  profileList:
    - display_name: DevOps Environment
      kubespawner_override:
        image: {PROFILE.repository}@{old_devops}
    - display_name: Marimo Environment
      kubespawner_override:
        image: {MARIMO_PROFILE.repository}@{old_marimo}
"""
            )
            files = updater.build_updated_files(
                repo_root,
                [
                    updater.ProfileChange(PROFILE, old_devops, new_devops),
                    updater.ProfileChange(MARIMO_PROFILE, old_marimo, new_marimo),
                ],
            )

        self.assertIn(f"{PROFILE.repository}@{new_devops}", files[PROFILE.values_path])
        self.assertIn(f"{MARIMO_PROFILE.repository}@{new_marimo}", files[PROFILE.values_path])
        self.assertEqual(set(files), {PROFILE.values_path})
        self.assertNotIn(old_devops, files[PROFILE.values_path])
        self.assertNotIn(old_marimo, files[PROFILE.values_path])

    def test_batch_description_lists_all_changes(self) -> None:
        old_devops = "sha256:" + "a" * 64
        new_devops = "sha256:" + "b" * 64
        old_marimo = "sha256:" + "c" * 64
        new_marimo = "sha256:" + "d" * 64

        text = updater.build_description(
            [
                updater.ProfileChange(PROFILE, old_devops, new_devops),
                updater.ProfileChange(MARIMO_PROFILE, old_marimo, new_marimo),
            ]
        )

        self.assertIn("2 managed curated profiles", text)
        self.assertIn("shared profile values files", text)
        self.assertIn("production and hub-test", text)
        self.assertIn(PROFILE.display_name, text)
        self.assertIn(MARIMO_PROFILE.display_name, text)
        self.assertIn(new_devops, text)
        self.assertIn(new_marimo, text)
        self.assertIn("## Reviewer Notes", text)
        self.assertIn("julianpistorius", text)
        self.assertIn("## LLM Agent Disclosure", text)
        self.assertIn("LLM agent (Codex)", text)
        self.assertIn("This MR was generated", text)
        self.assertNotIn("This PR was generated", text)

    def test_readme_curated_image_rows_do_not_include_digest_hashes(self) -> None:
        repo_root = Path(__file__).resolve().parents[1]
        profiles = updater.load_profiles(repo_root / "automation/community-profile-images.toml")
        managed_names = {profile.display_name for profile in profiles if profile.values_path.endswith("prod.yaml")}
        readme = (repo_root / "projects/community/README.md").read_text()
        row_re = re.compile(
            r"^\| `(?P<name>[^`]+)` \| "
            r"`registry\.gitlab\.com/jetstream-cloud/jetstream2/eot/hubs/(?:imgs|images)/[^`]+:(?:latest|[^`]+)` \| "
            r"`community-profile=[^`]+` \|$",
            re.MULTILINE,
        )
        readme_names = {match.group("name") for match in row_re.finditer(readme)}

        self.assertTrue(managed_names.issubset(readme_names))
        self.assertNotRegex(readme, r"@sha256:[a-f0-9]{64}")


if __name__ == "__main__":
    unittest.main()
