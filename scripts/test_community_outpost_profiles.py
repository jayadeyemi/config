"""Tests for Community Hub Outpost-backed tutorial profiles."""

from __future__ import annotations

from pathlib import Path
from types import SimpleNamespace
import contextlib
import contextvars
import unittest


REPO_ROOT = Path(__file__).resolve().parents[1]
TEST_VALUES = REPO_ROOT / "projects/community/values/test.yaml"


class CommunityOutpostProfileTests(unittest.TestCase):
    def setUp(self) -> None:
        self.values = TEST_VALUES.read_text()

    def _extra_config_block(self, key: str) -> str:
        marker = f"    {key}: |\n"
        start = self.values.index(marker) + len(marker)
        lines: list[str] = []
        for line in self.values[start:].splitlines():
            if line and not line.startswith("      "):
                break
            if line.startswith("      "):
                lines.append(line[6:])
            else:
                lines.append(line)
        return "\n".join(lines) + "\n"

    def test_embedded_outpost_python_compiles(self) -> None:
        compile(
            self._extra_config_block("30-tra230023-hybrid-spawner"),
            "projects/community/values/test.yaml:30-tra230023-hybrid-spawner",
            "exec",
        )

    def test_only_curated_image_profiles_are_visible(self) -> None:
        profile_names = [
            line.split(": ", 1)[1].strip().strip('"')
            for line in self.values.splitlines()
            if line.startswith("    - display_name: ")
        ]
        self.assertEqual(
            profile_names,
            [
                "AI-Unlocked 26 Environment",
                "OpenCode Environment",
                "DevOps Environment",
                "Marimo Environment",
            ],
        )
        self.assertNotIn("Build from Git repository", self.values)
        self.assertNotIn("dynamic_image_building", self.values)

    def test_outpost_server_name_is_task_local(self) -> None:
        block = self._extra_config_block("30-tra230023-hybrid-spawner")
        self.assertIn("JS2_OUTPOST_SERVER_NAME = contextvars.ContextVar", block)
        self.assertIn("outpost_name = JS2_OUTPOST_SERVER_NAME.get()", block)
        self.assertIn("return Spawner.name.fget(self)", block)
        self.assertIn("/users/progress/events/{self.user.escaped_name}", block)
        self.assertIn("env[\"JUPYTERHUB_SERVER_NAME\"] = \"\"", block)
        self.assertIn("JUPYTERHUB_OAUTH_CALLBACK_URL", block)
        self.assertIn("remote_callback_path", block)
        self.assertIn("+ \"/oauth_callback\"", block)
        self.assertIn("_use_default_server_oauth_access_scopes", block)
        self.assertIn("access:servers!server={user_name}/{remote_service_name}", block)
        self.assertIn("access:servers!server={user_name}/", block)
        self.assertIn("JUPYTERHUB_OAUTH_SCOPES", block)
        self.assertIn("JUPYTERHUB_OAUTH_ACCESS_SCOPES", block)
        self.assertIn("select-profile", block)
        self.assertIn("def _options_from_form(self, formdata):", block)
        self.assertIn("_normalize_profile_formdata(formdata)", block)
        self.assertIn("_normalize_profile_user_options(self)", block)
        self.assertIn("JS2_HUB_PROFILE_SLUG", block)
        self.assertIn("JS2_HUB_PROFILE_DISPLAY_NAME", block)
        self.assertIn("JS2_HUB_IMAGE", block)
        self.assertIn("JS2_HUB_IMAGE_DIGEST", block)
        self.assertIn('if key not in {"profile", "select-profile"}', block)
        self.assertNotIn("_js2_name_override", block)
        self.assertNotIn("_js2_suppress_name_override", block)

    def _remote_profile_namespace(self) -> dict[str, object]:
        block = self._extra_config_block("30-tra230023-hybrid-spawner")
        start = block.index("REMOTE_PROFILES =")
        end = block.index("\ndef _is_remote_profile", start)
        namespace: dict[str, object] = {
            "contextlib": contextlib,
            "contextvars": contextvars,
            "os": SimpleNamespace(
                environ={
                    "TRA230023_AI_UNLOCKED_IMAGE": "ai-image@sha256:ai",
                    "TRA230023_OPENCODE_IMAGE": "opencode-image@sha256:opencode",
                    "TRA230023_OPENCODE_DEVOPS_IMAGE": "devops-image@sha256:devops",
                    "TRA230023_MARIMO_IMAGE": "marimo-image@sha256:marimo",
                }
            )
        }
        exec(block[start:end], namespace)
        return namespace

    def test_fancy_profiles_select_profile_maps_to_profile(self) -> None:
        namespace = self._remote_profile_namespace()

        class DummySpawner:
            user_options = {"select-profile": ["ai-unlocked-tutorial-marimo"]}

        spawner = DummySpawner()
        remote_profile_slug = namespace["_remote_profile_slug"]

        self.assertEqual(remote_profile_slug(spawner), "ai-unlocked-tutorial-marimo")
        self.assertEqual(spawner.user_options["profile"], "ai-unlocked-tutorial-marimo")

    def test_current_profile_selection_overrides_saved_state(self) -> None:
        namespace = self._remote_profile_namespace()

        class DummySpawner:
            _js2_remote_profile_slug = "ai-unlocked-tutorial-jupyterlab"
            user_options = {"profile": "ai-unlocked-tutorial-marimo"}

        remote_profile_slug = namespace["_remote_profile_slug"]

        self.assertEqual(
            remote_profile_slug(DummySpawner()),
            "ai-unlocked-tutorial-marimo",
        )

    def test_browser_select_profile_overrides_stale_hidden_profile(self) -> None:
        namespace = self._remote_profile_namespace()
        normalize_formdata = namespace["_normalize_profile_formdata"]

        normalized = normalize_formdata({
            "profile": ["ai-unlocked-tutorial-jupyterlab"],
            "select-profile": ["ai-unlocked-tutorial-marimo"],
        })

        self.assertEqual(normalized["profile"], ["ai-unlocked-tutorial-marimo"])
        self.assertNotIn("select-profile", normalized)

    def test_image_digest_extracts_digest_only(self) -> None:
        namespace = self._remote_profile_namespace()
        image_digest = namespace["_image_digest"]

        self.assertEqual(image_digest("image@sha256:abc"), "sha256:abc")
        self.assertEqual(image_digest("image:tag"), "")

    def test_remote_oauth_scope_env_uses_default_server_scope(self) -> None:
        block = self._extra_config_block("30-tra230023-hybrid-spawner")
        start = block.index("def _use_default_server_oauth_access_scopes")
        end = block.index("\nclass JS2HybridSpawner", start)
        namespace: dict[str, object] = {}
        exec("import json\n" + block[start:end], namespace)
        rewrite_scopes = namespace["_use_default_server_oauth_access_scopes"]
        env = {
            "JUPYTERHUB_OAUTH_SCOPES": (
                '["access:servers!server=julianp@access-ci.org/remote", '
                '"access:servers!user=julianp@access-ci.org"]'
            ),
            "JUPYTERHUB_OAUTH_ACCESS_SCOPES": (
                '["access:servers!server=julianp@access-ci.org/remote", '
                '"access:servers!user=julianp@access-ci.org"]'
            ),
        }

        rewrite_scopes(env, "julianp@access-ci.org", "remote")

        self.assertEqual(
            env["JUPYTERHUB_OAUTH_SCOPES"],
            '["access:servers!server=julianp@access-ci.org/", '
            '"access:servers!user=julianp@access-ci.org"]',
        )
        self.assertEqual(
            env["JUPYTERHUB_OAUTH_ACCESS_SCOPES"],
            env["JUPYTERHUB_OAUTH_SCOPES"],
        )

    def test_outpost_resource_names_are_short(self) -> None:
        self.assertIn('c.OutpostSpawner.svc_name_template = "j-{username}--{servername}"', self.values)
        self.assertIn('c.OutpostSpawner.pod_name_template = "j-{username}--{servername}"', self.values)
        self.assertIn('c.OutpostSpawner.secret_name_template = "s-{username}--{servername}"', self.values)
        self.assertIn('c.OutpostSpawner.pvc_name_template = "c-{username}--{servername}"', self.values)
        self.assertIn('c.OutpostSpawner.dns_name_template = "{name}"', self.values)


if __name__ == "__main__":
    unittest.main()
