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

    def test_updates_readme_row_prod_column_only(self) -> None:
        old = "sha256:" + "a" * 64
        new = "sha256:" + "b" * 64
        test_image = f"`{PROFILE.repository}:latest`"
        old_prod = f"`{PROFILE.repository}@{old}`"
        label = "`community-profile=opencode-devops`"
        text = "\n".join(
            [
                "| Profile | Test image | Prod image | Pod label |",
                "| --- | --- | --- | --- |",
                f"| `{PROFILE.display_name}` | {test_image} | {old_prod} | {label} |",
            ]
        )

        updated = updater.update_readme_text(text, PROFILE, new)

        self.assertIn(test_image, updated)
        self.assertIn(label, updated)
        self.assertIn(f"`{PROFILE.repository}@{new}`", updated)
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
            readme_path = repo_root / PROFILE.readme_path
            values_path.parent.mkdir(parents=True)
            readme_path.parent.mkdir(parents=True, exist_ok=True)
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
            readme_path.write_text(
                "\n".join(
                    [
                        "| Profile | Test image | Prod image | Pod label |",
                        "| --- | --- | --- | --- |",
                        f"| `{PROFILE.display_name}` | `{PROFILE.repository}:latest` | `{PROFILE.repository}@{old_devops}` | `community-profile=opencode-devops` |",
                        f"| `{MARIMO_PROFILE.display_name}` | `{MARIMO_PROFILE.repository}:latest` | `{MARIMO_PROFILE.repository}@{old_marimo}` | `community-profile=marimo` |",
                    ]
                )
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
        self.assertIn(f"{PROFILE.repository}@{new_devops}", files[PROFILE.readme_path])
        self.assertIn(f"{MARIMO_PROFILE.repository}@{new_marimo}", files[PROFILE.readme_path])
        self.assertNotIn(old_devops, files[PROFILE.values_path])
        self.assertNotIn(old_marimo, files[PROFILE.readme_path])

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

        self.assertIn("2 production curated profiles", text)
        self.assertIn("Per-image digest MRs conflict", text)
        self.assertIn(PROFILE.display_name, text)
        self.assertIn(MARIMO_PROFILE.display_name, text)
        self.assertIn(new_devops, text)
        self.assertIn(new_marimo, text)

    def test_manifest_covers_readme_curated_image_rows(self) -> None:
        repo_root = Path(__file__).resolve().parents[1]
        profiles = updater.load_profiles(repo_root / "automation/community-profile-images.toml")
        managed_names = {profile.display_name for profile in profiles}
        readme = (repo_root / "projects/community/README.md").read_text()
        row_re = re.compile(
            r"^\| `(?P<name>[^`]+)` \| "
            r"`registry\.gitlab\.com/jetstream-cloud/jetstream2/eot/hubs/(?:imgs|images)/[^`]+:latest` \| "
            r"`registry\.gitlab\.com/jetstream-cloud/jetstream2/eot/hubs/(?:imgs|images)/[^`]+@sha256:[a-f0-9]{64}` \| "
            r"`community-profile=[^`]+` \|$",
            re.MULTILINE,
        )
        readme_names = {match.group("name") for match in row_re.finditer(readme)}

        self.assertEqual(readme_names, managed_names)


if __name__ == "__main__":
    unittest.main()
