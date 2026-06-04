import asyncio
import contextlib
import json
import os
import sys
import tempfile
import types
import unittest
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parents[1]
VALUES_FILE = ROOT / "projects/community/values/openstack-authz.yaml"


class HTTPError(Exception):
    def __init__(self, status_code, log_message=""):
        super().__init__(log_message)
        self.status_code = status_code
        self.log_message = log_message


class FakeLog:
    def info(self, *args, **kwargs):
        pass

    def warning(self, *args, **kwargs):
        pass


class FakeCILogonOAuthenticator:
    def __init__(self):
        self.log = FakeLog()
        self.auth_model = {"name": "julianp@access-ci.org"}

    async def authenticate(self, handler, data=None):
        return self.auth_model


@contextlib.contextmanager
def fake_imports():
    oauthenticator = types.ModuleType("oauthenticator")
    cilogon = types.ModuleType("oauthenticator.cilogon")
    cilogon.CILogonOAuthenticator = FakeCILogonOAuthenticator
    tornado = types.ModuleType("tornado")
    web = types.ModuleType("tornado.web")
    web.HTTPError = HTTPError
    old = dict(sys.modules)
    sys.modules["oauthenticator"] = oauthenticator
    sys.modules["oauthenticator.cilogon"] = cilogon
    sys.modules["tornado"] = tornado
    sys.modules["tornado.web"] = web
    try:
        yield
    finally:
        sys.modules.clear()
        sys.modules.update(old)


@contextlib.contextmanager
def authz_env(cache_file):
    keys = [
        "JS2_AUTHZ_OPENSTACK_PROJECTS",
        "JS2_AUTHZ_CACHE_TTL_SECONDS",
        "JS2_AUTHZ_CACHE_FILE",
        "OS_AUTH_TYPE",
        "OS_AUTH_URL",
        "OS_USERNAME",
        "OS_USER_DOMAIN_NAME",
        "OS_PASSWORD",
        "OS_SYSTEM_SCOPE",
    ]
    old = {key: os.environ.get(key) for key in keys}
    os.environ.update({
        "JS2_AUTHZ_OPENSTACK_PROJECTS": "TRA230023",
        "JS2_AUTHZ_CACHE_TTL_SECONDS": "300",
        "JS2_AUTHZ_CACHE_FILE": str(cache_file),
        "OS_AUTH_TYPE": "v3password",
        "OS_AUTH_URL": "https://js2.jetstream-cloud.org:5000/v3/",
        "OS_USERNAME": "community-hub-membership-reader",
        "OS_USER_DOMAIN_NAME": "Default",
        "OS_PASSWORD": "reader-password",
        "OS_SYSTEM_SCOPE": "all",
    })
    try:
        yield
    finally:
        for key, value in old.items():
            if value is None:
                os.environ.pop(key, None)
            else:
                os.environ[key] = value


def load_authz_namespace():
    with VALUES_FILE.open(encoding="utf-8") as handle:
        values = yaml.safe_load(handle)
    code = values["hub"]["extraConfig"]["25-openstack-project-authz"]
    namespace = {
        "c": types.SimpleNamespace(JupyterHub=types.SimpleNamespace()),
    }
    with fake_imports():
        exec(code, namespace)
    return namespace


class FakeCacheBase:
    def __init__(self, base_cls, cache_file, *, project_enabled=True, assignments=None, group_users=None, fail=False):
        self.inner = base_cls(now=lambda: self.now)
        self.inner.cache_file = str(cache_file)
        self.inner._http_json = self._http_json
        self.now = 1000
        self.project_enabled = project_enabled
        self.assignments = assignments if assignments is not None else [
            {"user": {"name": "julianp@access-ci.org"}}
        ]
        self.group_users = group_users if group_users is not None else []
        self.fail = fail
        self.urls = []

    def __getattr__(self, name):
        return getattr(self.inner, name)

    def _http_json(self, method, url, payload=None, token=None):
        self.urls.append(url)
        if self.fail:
            raise RuntimeError("keystone unavailable")
        if method == "POST" and url.endswith("/auth/tokens"):
            self.last_auth_payload = payload
            identity = payload["auth"]["identity"]
            self.last_auth_methods = identity["methods"]
            self.last_auth_scope = payload["auth"].get("scope")
            return {}, {"X-Subject-Token": "token"}
        if "/projects?" in url:
            return {"projects": [{"id": "project-id", "name": "TRA230023", "enabled": self.project_enabled}]}, {}
        if "/role_assignments?" in url:
            return {"role_assignments": self.assignments}, {}
        if url.endswith("/groups/group-id/users"):
            return {"users": self.group_users}, {}
        raise AssertionError(f"unexpected Keystone URL: {url}")


class OpenStackAuthzTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.ns = load_authz_namespace()
        cls.cache_cls = cls.ns["JS2OpenStackMembershipCache"]
        cls.authenticator_cls = cls.ns["JS2OpenStackProjectAuthenticator"]

    def test_uses_password_auth_with_system_scope(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            cache_file = Path(tmpdir) / "cache.json"
            with authz_env(cache_file):
                cache = FakeCacheBase(self.cache_cls, cache_file)
                self.assertTrue(cache.allows("julianp@access-ci.org"))
                self.assertEqual(cache.last_auth_methods, ["password"])
                self.assertEqual(cache.last_auth_scope, {"system": {"all": True}})
                user = cache.last_auth_payload["auth"]["identity"]["password"]["user"]
                self.assertEqual(user["name"], "community-hub-membership-reader")
                self.assertEqual(user["domain"], {"name": "Default"})

    def test_direct_user_role_allows_member_only(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            cache_file = Path(tmpdir) / "cache.json"
            with authz_env(cache_file):
                cache = FakeCacheBase(self.cache_cls, cache_file)
                self.assertTrue(cache.allows("julianp@access-ci.org"))
                self.assertFalse(cache.allows("nonmember@access-ci.org"))
                self.assertTrue(cache_file.exists())

    def test_group_derived_assignment_allows_group_members(self):
        assignments = [{"group": {"id": "group-id", "name": "TRA230023"}}]
        group_users = [{"name": "groupmember@access-ci.org"}]
        with tempfile.TemporaryDirectory() as tmpdir:
            cache_file = Path(tmpdir) / "cache.json"
            with authz_env(cache_file):
                cache = FakeCacheBase(
                    self.cache_cls,
                    cache_file,
                    assignments=assignments,
                    group_users=group_users,
                )
                self.assertTrue(cache.allows("groupmember@access-ci.org"))

    def test_disabled_project_denies_and_skips_assignments(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            cache_file = Path(tmpdir) / "cache.json"
            with authz_env(cache_file):
                cache = FakeCacheBase(self.cache_cls, cache_file, project_enabled=False)
                self.assertFalse(cache.allows("julianp@access-ci.org"))
                self.assertFalse(any("role_assignments" in url for url in cache.urls))

    def test_cache_write_failure_keeps_in_memory_allowlist(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            cache_file = Path(tmpdir) / "missing" / "cache.json"
            with authz_env(cache_file):
                cache = FakeCacheBase(self.cache_cls, cache_file)
                self.assertTrue(cache.allows("julianp@access-ci.org"))
                self.assertIn("cache file write failed", cache.last_error)

    def test_refresh_failure_uses_unexpired_last_good_cache(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            cache_file = Path(tmpdir) / "cache.json"
            cache_file.write_text(json.dumps({
                "generated_at": 900,
                "expires_at": 1200,
                "projects": ["TRA230023"],
                "allowed_users": ["julianp@access-ci.org"],
            }), encoding="utf-8")
            with authz_env(cache_file):
                cache = FakeCacheBase(self.cache_cls, cache_file, fail=True)
                self.assertTrue(cache.allows("julianp@access-ci.org"))

    def test_refresh_failure_without_cache_fails_closed(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            cache_file = Path(tmpdir) / "cache.json"
            with authz_env(cache_file):
                cache = FakeCacheBase(self.cache_cls, cache_file, fail=True)
                self.assertFalse(cache.allows("julianp@access-ci.org"))

    def test_authenticator_allows_cached_member(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            cache_file = Path(tmpdir) / "cache.json"
            with authz_env(cache_file):
                cache = FakeCacheBase(self.cache_cls, cache_file)
                self.authenticator_cls.authenticate.__globals__["_js2_openstack_membership_cache"] = cache
                authenticator = self.authenticator_cls()
                result = asyncio.run(authenticator.authenticate(None, None))
                self.assertEqual(result["name"], "julianp@access-ci.org")

    def test_authenticator_denies_nonmember(self):
        with tempfile.TemporaryDirectory() as tmpdir:
            cache_file = Path(tmpdir) / "cache.json"
            with authz_env(cache_file):
                cache = FakeCacheBase(self.cache_cls, cache_file)
                self.authenticator_cls.authenticate.__globals__["_js2_openstack_membership_cache"] = cache
                authenticator = self.authenticator_cls()
                authenticator.auth_model = {"name": "nonmember@access-ci.org"}
                with self.assertRaises(HTTPError) as caught:
                    asyncio.run(authenticator.authenticate(None, None))
                self.assertEqual(caught.exception.status_code, 403)


if __name__ == "__main__":
    unittest.main()
