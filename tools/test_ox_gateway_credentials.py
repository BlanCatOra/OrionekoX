from concurrent.futures import ThreadPoolExecutor
from contextlib import redirect_stderr, redirect_stdout
from io import StringIO
import os
from pathlib import Path
import stat
import tempfile
import threading
from types import SimpleNamespace
import unittest
from unittest import mock

import ox_gateway_credentials as credentials


class GatewayCredentialsTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name).resolve()
        self.config = self.root / "config"
        environment = mock.patch.dict(os.environ, {"XDG_CONFIG_HOME": str(self.config), "APPDATA": str(self.config)})
        environment.start()
        self.addCleanup(environment.stop)
        self.path = self.config / "orionekox" / "gateway.token"

    def test_lifecycle_and_silent_initialization(self):
        self.assertEqual(credentials.credential_path(), self.path)
        self.assertEqual(credentials.ENV_NAME, "OX_MANAGED_GATEWAY_TOKEN")
        with self.assertRaisesRegex(ValueError, "ox gateway init-token"):
            credentials.read_token()
        self.assertFalse(self.config.exists())

        output = StringIO()
        with redirect_stdout(output), redirect_stderr(output):
            self.assertTrue(credentials.init_token())
            token = credentials.read_token()
            self.assertFalse(credentials.init_token())
            self.assertEqual(credentials.read_token(), token)
        self.assertEqual(output.getvalue(), "")
        self.assertRegex(token, r"^[A-Za-z0-9_-]{43}$")
        if os.name == "posix":
            self.assertEqual(stat.S_IMODE(self.path.stat().st_mode), 0o600)
            self.assertEqual(self.path.stat().st_uid, os.geteuid())
        elif os.name == "nt":
            self.assertNotIn(token.encode("ascii"), self.path.read_bytes())

    def test_default_path_uses_home(self):
        with mock.patch.dict(os.environ, {"XDG_CONFIG_HOME": "relative", "APPDATA": "relative"}):
            with mock.patch.object(Path, "home", return_value=self.root):
                base = self.root / "AppData" / "Roaming" if os.name == "nt" else self.root / ".config"
                self.assertEqual(credentials.credential_path(), base / "orionekox" / self.path.name)

    def test_concurrent_initializers_publish_one_complete_token(self):
        workers = 6
        barrier = threading.Barrier(workers)
        publish = credentials._publish_token

        def publish_together(*args):
            barrier.wait(timeout=10)
            return publish(*args)

        def initialize(_):
            return credentials.init_token(), credentials.read_token()

        with mock.patch.object(credentials, "_publish_token", side_effect=publish_together):
            with ThreadPoolExecutor(max_workers=workers) as executor:
                results = list(executor.map(initialize, range(workers)))
        self.assertEqual(sum(created for created, _ in results), 1)
        self.assertEqual({token for _, token in results}, {credentials.read_token()})
        self.assertCountEqual(self.path.parent.iterdir(), [self.path])

    def test_write_failure_leaves_no_partial_credential(self):
        with mock.patch.object(os, "fsync", side_effect=OSError):
            with self.assertRaisesRegex(ValueError, "无法安全初始化"):
                credentials.init_token()
        self.assertFalse(self.path.exists())
        self.assertEqual(list(self.path.parent.iterdir()), [])
        self.assertTrue(credentials.init_token())

    @unittest.skipUnless(os.name == "posix", "需要 POSIX 文件权限")
    def test_keeps_existing_token_and_rejects_unsafe_permissions(self):
        self.path.parent.mkdir(parents=True)
        self.path.write_bytes(b"fixture-existing-token\n")
        self.path.chmod(0o600)
        self.assertFalse(credentials.init_token())
        self.assertEqual(credentials.read_token(), "fixture-existing-token")
        self.assertEqual(self.path.read_bytes(), b"fixture-existing-token\n")

        self.path.chmod(0o644)
        with self.assertRaisesRegex(ValueError, "0600"):
            credentials.read_token()
        with self.assertRaisesRegex(ValueError, "0600"):
            credentials.init_token()
        self.assertEqual(stat.S_IMODE(self.path.stat().st_mode), 0o644)
        self.assertEqual(self.path.read_bytes(), b"fixture-existing-token\n")

    def test_invalid_existing_token_is_preserved(self):
        self.assertTrue(credentials.init_token())
        corrupt = b"invalid token"
        self.path.write_bytes(corrupt)
        for action in (credentials.read_token, credentials.init_token):
            with self.assertRaisesRegex(ValueError, "令牌"):
                action()
        self.assertEqual(self.path.read_bytes(), corrupt)

    @unittest.skipUnless(os.name == "posix", "需要 POSIX 文件所有者")
    def test_rejects_token_owned_by_another_uid(self):
        self.assertTrue(credentials.init_token())
        token_info = self.path.stat()
        fstat = os.fstat

        def other_owner(fd):
            info = fstat(fd)
            if os.path.samestat(info, token_info):
                return SimpleNamespace(st_mode=info.st_mode, st_uid=os.geteuid() + 1)
            return info

        with mock.patch.object(os, "fstat", side_effect=other_owner):
            with self.assertRaisesRegex(ValueError, "当前用户所有"):
                credentials.read_token()

    def test_rejects_links_to_token_and_config_ancestor(self):
        self.assertTrue(credentials.init_token())
        original = self.path.read_bytes()
        target = self.root / "fixture-token"
        self.path.rename(target)
        try:
            self.path.symlink_to(target)
        except OSError as exc:
            if os.name == "nt" and exc.winerror == 1314:
                self.skipTest("当前 Windows 测试账户无法创建符号链接")
            raise
        for action in (credentials.read_token, credentials.init_token):
            with self.assertRaisesRegex(ValueError, "符号链接"):
                action()
        self.assertTrue(self.path.is_symlink())
        self.assertEqual(target.read_bytes(), original)

        linked_config = self.root / "linked-config"
        linked_config.symlink_to(self.config, target_is_directory=True)
        self.path.unlink()
        variable = "APPDATA" if os.name == "nt" else "XDG_CONFIG_HOME"
        with mock.patch.dict(os.environ, {variable: str(linked_config)}):
            for action in (credentials.read_token, credentials.init_token):
                with self.assertRaisesRegex(ValueError, "符号链接"):
                    action()
        self.assertFalse(self.path.exists())

    @unittest.skipUnless(os.name == "posix", "需要 POSIX 目录权限")
    def test_rejects_unsafe_parent_and_non_regular_file(self):
        self.config.mkdir()
        self.config.chmod(0o777)
        with self.assertRaisesRegex(ValueError, "上级目录"):
            credentials.init_token()
        self.assertFalse(self.path.parent.exists())
        self.config.chmod(0o700)
        self.path.mkdir(parents=True)
        with self.assertRaisesRegex(ValueError, "普通文件"):
            credentials.read_token()


if __name__ == "__main__":
    unittest.main()
