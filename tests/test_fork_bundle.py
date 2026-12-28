"""Fork bundle regressions (dsh-bundle 1.2.0, 2026-12-28 checklist).

Pins the local divergences registered in dsh-bundle/UPSTREAM-SYNC.md so an
upstream merge cannot silently revert them: update source defaults to this
fork, /healthz identity, account-file 0600, setup never prints the API key,
bundle whitelist, bootstrap dry-run, MCP backend auto-start guards.
Offline only; no network, no real backend is started.
"""
import asyncio
import glob
import json
import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile
import unittest
import unittest.mock

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
HOME = tempfile.TemporaryDirectory(prefix="muse2grid-fork-test-")
os.environ.update(MUSE2API_HOME=HOME.name, MUSE2API_PROFILE_ROOT=HOME.name,
                  MUSE2API_KEY="fork-test", MUSE2API_AUTO_UPDATE="0")
os.environ.pop("MUSE2API_REPOSITORY", None)  # exercise the built-in default

import app  # noqa: E402
import mcp_server  # noqa: E402
import store  # noqa: E402

FORK = "546148471/muse2grid"


class UpdateSourceTests(unittest.TestCase):
    def test_repo_slug_defaults_to_fork(self):
        self.assertEqual(app.REPO_SLUG, FORK)
        self.assertEqual(app.REPO_URL, f"https://github.com/{FORK}")

    def test_version_json_repo_is_fork(self):
        data = json.loads((ROOT / "version.json").read_text(encoding="utf-8"))
        self.assertEqual(data["repo"], f"https://github.com/{FORK}")

    def test_launcher_and_mcp_autostart_default_to_fork(self):
        launcher = (ROOT / "dsh-bundle/run-mcp.sh").read_text(encoding="utf-8")
        self.assertIn(f'MUSE2API_REPOSITORY:-{FORK}', launcher)
        mcp_src = (ROOT / "mcp_server.py").read_text(encoding="utf-8")
        self.assertIn(f'setdefault("MUSE2API_REPOSITORY", "{FORK}")', mcp_src)


class HealthzIdentityTests(unittest.TestCase):
    def test_healthz_carries_identity(self):
        body = app.healthz()
        self.assertEqual(body["status"], "ok")
        self.assertEqual(body["service"], "muse2grid")
        pkg = json.loads((ROOT / "dsh-bundle/package.json").read_text(encoding="utf-8"))
        self.assertEqual(body["bundle_version"], pkg["version"])
        version = json.loads((ROOT / "version.json").read_text(encoding="utf-8"))["version"]
        self.assertEqual(body["version"], version)
        self.assertIsInstance(body["commit"], str)


class AccountFileModeTests(unittest.TestCase):
    @unittest.skipIf(os.name == "nt", "POSIX mode bits only")
    def test_store_write_is_0600(self):
        target = Path(HOME.name) / "accounts.json"
        store._write(str(target), {"accounts": []})
        self.assertEqual(stat.S_IMODE(target.stat().st_mode), 0o600)
        # Rewriting over a wider-mode file must tighten it again.
        os.chmod(target, 0o644)
        store._write(str(target), {"accounts": [{"id": 1}]})
        self.assertEqual(stat.S_IMODE(target.stat().st_mode), 0o600)


class SetupScriptTests(unittest.TestCase):
    def test_setup_never_prints_api_key_and_uses_lock(self):
        sh = (ROOT / "setup.sh").read_text(encoding="utf-8")
        ps1 = (ROOT / "setup.ps1").read_text(encoding="utf-8")
        self.assertNotIn("API Key: ${KEY}", sh)
        self.assertNotIn("API Key: $key", ps1)
        self.assertIn("requirements-lock.txt", sh)
        self.assertIn("requirements-lock.txt", ps1)
        self.assertIn("python3.12", sh)

    def test_lock_and_python_pin_exist(self):
        lock = (ROOT / "requirements-lock.txt").read_text(encoding="utf-8")
        self.assertIn("fastapi==", lock)
        self.assertIn("mcp==", lock)
        self.assertEqual((ROOT / ".python-version").read_text().strip(), "3.12")


class BundleWhitelistTests(unittest.TestCase):
    def test_files_whitelist_matches_real_files(self):
        pkg = json.loads((ROOT / "dsh-bundle/package.json").read_text(encoding="utf-8"))
        for entry in pkg["files"]:
            self.assertTrue(glob.glob(str(ROOT / "dsh-bundle" / entry)),
                            f"whitelist entry matches nothing: {entry}")
        self.assertIn("README.md", pkg["files"])
        self.assertIn("bootstrap.sh", pkg["files"])
        self.assertNotIn("docs", pkg["files"])


class ShellScriptTests(unittest.TestCase):
    def test_bash_syntax(self):
        for rel in ("dsh-bundle/run-mcp.sh", "dsh-bundle/bootstrap.sh", "setup.sh"):
            subprocess.run(["bash", "-n", str(ROOT / rel)], check=True)

    def test_bootstrap_dry_run_changes_nothing(self):
        with tempfile.TemporaryDirectory() as td:
            dest = Path(td) / "checkout"
            out = subprocess.run(
                ["bash", str(ROOT / "dsh-bundle/bootstrap.sh"), "--dry-run", str(dest)],
                capture_output=True, text=True, check=True).stdout
            self.assertIn(f"git clone https://github.com/{FORK}.git", out)
            self.assertIn("dry-run only", out)
            self.assertFalse(dest.exists())

    def test_launcher_ipv6_and_no_curl(self):
        launcher = (ROOT / "dsh-bundle/run-mcp.sh").read_text(encoding="utf-8")
        self.assertNotIn("curl", launcher.replace("no curl", "").replace("not curl", ""))
        self.assertIn("::1", launcher)          # bracketed IPv6 host parsing
        self.assertIn("5242880", launcher)      # 5MB log rotation
        self.assertIn("muse2grid-backend.pid", launcher)
        self.assertIn("tail -n 30", launcher)   # log tail on failed start


class McpAutostartGuardTests(unittest.TestCase):
    def setUp(self):
        mcp_server._AUTOSTART_TRIED = False

    def test_no_autostart_env_blocks(self):
        with unittest.mock.patch.dict(os.environ, {"MUSE2GRID_NO_AUTOSTART": "1"}):
            self.assertFalse(asyncio.run(mcp_server._try_autostart_backend()))

    def test_remote_backend_never_autostarts(self):
        with unittest.mock.patch.object(mcp_server, "MUSE2API_URL", "http://192.0.2.10:18610"):
            self.assertFalse(asyncio.run(mcp_server._try_autostart_backend()))

    def test_autostart_only_once(self):
        mcp_server._AUTOSTART_TRIED = True
        self.assertFalse(asyncio.run(mcp_server._try_autostart_backend()))

    def test_offline_error_shape(self):
        err = mcp_server._offline_error()
        self.assertEqual(err["code"], "server_offline")
        self.assertFalse(err["retryable"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
