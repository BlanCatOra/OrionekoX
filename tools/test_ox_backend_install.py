"""在临时目录中验证桌面 CLI 托管安装。"""

from contextlib import contextmanager
import errno
import hashlib
import io
import json
import os
from pathlib import Path
import stat
import subprocess
import sys
import tarfile
import tempfile
import unittest
from unittest.mock import patch
import urllib.request
import zipfile

import ox_backend_install as install


def tar_payload(*entries):
    data = io.BytesIO()
    with tarfile.open(fileobj=data, mode="w:gz") as archive:
        for name, content in entries:
            member = tarfile.TarInfo(name)
            member.size = len(content)
            member.mode = 0o755
            archive.addfile(member, io.BytesIO(content))
    return data.getvalue()


class ManagedBackendTests(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        self.root = Path(temporary.name).resolve() / "managed fixtures"
        self.responses = {}
        self.latest = "2.4.1"
        self.calls = []
        self.addCleanup(patch.stopall)
        patch.object(install.platform, "system", return_value="Linux").start()
        patch.object(install.platform, "machine", return_value="x86_64").start()
        patch.object(install, "_open_release", side_effect=self.response).start()
        self.probe = patch.object(install, "_probe_version", side_effect=self.verify_payload).start()
        self.add_release("2.4.1")
        self.add_release("2.4.2")

    @contextmanager
    def response(self, url):
        self.calls.append(url)
        if url == "https://opencode.ai/update/api/latest/cli/npm":
            payload = json.dumps({"version": self.latest}).encode()
        else:
            payload = self.responses[url]
        if isinstance(payload, Exception):
            raise payload
        yield io.BytesIO(payload)

    @staticmethod
    def verify_payload(backend, binary, version, scratch):
        if binary.read_text() != f"{backend} {version}":
            raise install.BackendInstallError("版本检查失败")

    def add_release(self, version, *, payload=None):
        asset = "opencode-linux-x64-baseline.tar.gz"
        release = f"https://github.com/anomalyco/opencode/releases/download/v{version}"
        data = tar_payload(("./opencode", f"opencode {version}".encode())) if payload is None else payload
        self.responses[f"{release}/{asset}"] = data
        digest = hashlib.sha256(data).hexdigest()
        self.responses[f"{release}/SHA256SUMS"] = f"{digest}  {asset}\n".encode()
        return f"{release}/{asset}"

    def run_action(self, action, *, version=None):
        return install.manage_backend(action, "opencode", root=self.root, version=version)

    def test_install_upgrade_repair_and_offline_rollback(self):
        installed = self.run_action("install", version="2.4.1")
        self.assertEqual((installed["status"], installed["version"]), ("installed", "2.4.1"))
        self.assertNotIn("https://opencode.ai/update/api/latest/cli/npm", self.calls)
        self.calls.clear()
        self.assertEqual(self.run_action("install")["status"], "up_to_date")
        self.assertEqual(self.calls, [])

        self.latest = "2.4.2"
        upgraded = self.run_action("upgrade")
        self.assertEqual((upgraded["status"], upgraded["version"]), ("upgraded", "2.4.2"))
        self.assertEqual(Path(installed["path"]).read_text(), "opencode 2.4.1")

        Path(upgraded["path"]).unlink()
        self.assertEqual(install.read_managed_backend("opencode", root=self.root)["path"], installed["path"])
        repaired = self.run_action("repair")
        self.assertEqual((repaired["status"], repaired["version"]), ("repaired", "2.4.2"))
        self.assertTrue(Path(repaired["path"]).is_file())
        self.assertNotEqual(repaired["path"], upgraded["path"])

        self.calls.clear()
        rolled_back = self.run_action("rollback")
        self.assertEqual((rolled_back["status"], rolled_back["path"]), ("rolled_back", installed["path"]))
        self.assertEqual(self.calls, [])
        self.assertEqual(install.read_managed_backend("opencode", root=self.root)["source"], "managed")

    def test_failed_download_checksum_archive_and_version_leave_active_pointer(self):
        asset = self.add_release("2.4.2")
        original = self.run_action("install")
        pointer = self.root / "opencode" / "active.json"
        content = pointer.read_bytes()
        self.latest = "2.4.2"
        self.probe.reset_mock()

        for error in ("HTTP Error 404: Not Found", "The read operation timed out"):
            with self.subTest(error=error):
                self.responses[asset] = install._DownloadError(error)
                with self.assertRaisesRegex(install.BackendInstallError, error):
                    self.run_action("upgrade")
        self.responses[asset] = b"damaged download"
        with self.assertRaisesRegex(install.BackendInstallError, "SHA-256"):
            self.run_action("upgrade")
        self.add_release("2.4.2", payload=tar_payload(("../outside", b"unsafe")))
        with self.assertRaisesRegex(install.BackendInstallError, "无效路径"):
            self.run_action("upgrade")
        self.probe.assert_not_called()
        self.add_release("2.4.2", payload=tar_payload(("opencode", b"opencode 2.4.0")))
        with self.assertRaisesRegex(install.BackendInstallError, "版本检查失败"):
            self.run_action("upgrade")
        self.assertEqual(pointer.read_bytes(), content)
        self.assertEqual(install.read_managed_backend("opencode", root=self.root)["path"], original["path"])
        self.assertFalse(list(pointer.parent.glob(".stage-*")))
        self.assertFalse((pointer.parent / "outside").exists())

    def test_repair_pointer_write_failure_preserves_prior_binary(self):
        installed = self.run_action("install")
        pointer = self.root / "opencode" / "active.json"
        original = pointer.read_bytes()
        with patch.object(install.os, "replace", side_effect=PermissionError("fixture")):
            with self.assertRaises(PermissionError):
                self.run_action("repair")
        self.assertEqual(pointer.read_bytes(), original)
        self.assertEqual(install.read_managed_backend("opencode", root=self.root)["path"], installed["path"])

    def test_cancelled_or_out_of_space_installation_preserves_prior_binary(self):
        installed = self.run_action("install")
        self.latest = "2.4.2"
        directory = self.root / "opencode"
        original = (directory / "active.json").read_bytes()
        for error in (KeyboardInterrupt(), OSError(errno.ENOSPC, "No space left on device")):
            with (self.subTest(error=type(error).__name__),
                    patch.object(install, "_unpack", side_effect=error), self.assertRaises(type(error))):
                self.run_action("upgrade")
        self.assertEqual((directory / "active.json").read_bytes(), original)
        self.assertEqual(install.read_managed_backend("opencode", root=self.root)["path"], installed["path"])
        self.assertFalse(list(directory.glob(".stage-*")))

    def test_an_older_channel_version_keeps_the_managed_version(self):
        original = self.run_action("install", version="2.4.2")
        result = self.run_action("upgrade")
        self.assertEqual((result["status"], result["path"]), ("up_to_date", original["path"]))
        self.assertEqual(self.probe.call_count, 1)

    def test_a_second_process_cannot_install_while_the_backend_is_locked(self):
        directory = self.root / "opencode"
        installed = self.run_action("install")
        self.latest = "2.4.2"
        self.calls.clear()
        command = [sys.executable, "-c", (
            "from pathlib import Path\n"
            "import sys\n"
            "from ox_backend_install import _lock\n"
            "with _lock(Path(sys.argv[1])):\n"
            "    print('locked', flush=True)\n"
            "    sys.stdin.read()\n"
        ), str(directory)]
        env = {**os.environ, "PYTHONDONTWRITEBYTECODE": "1"}
        with subprocess.Popen(command, env=env, cwd=Path(install.__file__).parent,
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as holder:
            try:
                self.assertEqual(holder.stdout.readline().strip(), "locked")
                self.assertEqual(install.read_managed_backend("opencode", root=self.root)["path"], installed["path"])
                with self.assertRaisesRegex(install.BackendInstallError, "另一项托管操作"):
                    self.run_action("upgrade")
                self.assertEqual(self.calls, [])
            finally:
                holder.kill()
                holder.wait(timeout=5)
        self.assertEqual(self.run_action("upgrade")["status"], "upgraded")

    def test_a_modified_pointer_cannot_escape_the_managed_directory(self):
        self.assertIsNone(install.read_managed_backend("opencode", root=self.root))
        self.assertFalse(self.root.exists())
        self.run_action("install")
        pointer = self.root / "opencode" / "active.json"
        state = json.loads(pointer.read_text())
        state["current"]["directory"] = "../outside"
        pointer.write_text(json.dumps(state))
        self.assertIsNone(install.read_managed_backend("opencode", root=self.root))
        with self.assertRaisesRegex(install.BackendInstallError, "目标目录"):
            self.run_action("repair")


class ReleaseAndArchiveTests(unittest.TestCase):
    def test_published_target_selection_for_all_desktop_architectures(self):
        matrix = [
            ("Linux", "x86_64", "x86_64-unknown-linux-musl", "linux-x64", "linux-x64-baseline.tar.gz"),
            ("Linux", "aarch64", "aarch64-unknown-linux-musl", "linux-arm64", "linux-arm64.tar.gz"),
            ("Windows", "AMD64", "x86_64-pc-windows-msvc", "win32-x64", "windows-x64-baseline.zip"),
            ("Windows", "ARM64", "aarch64-pc-windows-msvc", "win32-arm64", "windows-arm64.zip"),
        ]
        digest = "a" * 64
        for system, machine, codex, claude, opencode in matrix:
            with (self.subTest(system=system, machine=machine),
                    patch.object(install.platform, "system", return_value=system),
                    patch.object(install.platform, "machine", return_value=machine)):
                codex_asset = f"codex-package-{codex}.tar.gz"
                claude_asset = "claude.exe" if system == "Windows" else "claude"
                opencode_asset = f"opencode-{opencode}"
                replies = {
                    "https://releases.openai.com/codex/channels/latest": json.dumps({
                        "tag_name": "rust-v0.173.0", "assets": [{"name": codex_asset, "digest": f"sha256:{digest}"}]}),
                    "https://downloads.claude.ai/claude-code-releases/latest": "2.1.334\n",
                    "https://downloads.claude.ai/claude-code-releases/2.1.334/manifest.json": json.dumps({
                        "version": "2.1.334", "platforms": {claude: {"binary": claude_asset, "checksum": digest, "size": 500}}}),
                    "https://opencode.ai/update/api/latest/cli/npm": json.dumps({"version": "2.4.3"}),
                    "https://github.com/anomalyco/opencode/releases/download/v2.4.3/SHA256SUMS": f"{digest}  {opencode_asset}\n",
                }
                with patch.object(install, "_fetch_text", side_effect=replies.__getitem__):
                    releases = [install._resolve_release(name, install._target(name), None)
                                for name in ("codex", "claude", "opencode")]
                expected = [f"/{codex_asset}", f"/{claude}/{claude_asset}", f"/{opencode_asset}"]
                for release, suffix in zip(releases, expected):
                    self.assertTrue(release.url.endswith(suffix), release.url)
                    self.assertEqual(release.sha256, digest)

    def test_a_missing_or_wrong_digest_cannot_use_another_release_asset(self):
        catalog = {"assets": [{"name": "other.tar.gz", "digest": "sha256:" + "a" * 64},
                              {"name": "expected.tar.gz", "digest": "sha512:" + "a" * 128}]}
        with self.assertRaisesRegex(install.BackendInstallError, "SHA-256"):
            install._asset_digest(catalog, "expected.tar.gz")

    def test_download_redirects_reject_other_hosts_and_unencrypted_transport(self):
        origin = urllib.request.Request("https://github.com/anomalyco/opencode/releases/latest")
        for target in ("https://github.com.example.org/asset", "http://github.com/asset"):
            with self.subTest(target=target), self.assertRaises(install.BackendInstallError):
                install._OfficialRedirect().redirect_request(origin, None, 302, "", {}, target)

    def test_windows_zip_preserves_layout_and_rejects_paths_and_special_files(self):
        target = install._Target("windows-arm64", "opencode.zip", "opencode.exe", "zip")
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            asset = folder / "asset.zip"
            with zipfile.ZipFile(asset, "w") as archive:
                archive.writestr("opencode.exe", b"executable fixture")
            install._unpack(asset, folder / "valid", target)
            self.assertEqual((folder / "valid" / "opencode.exe").read_bytes(), b"executable fixture")

            invalid = [("../outside", 0), ("/absolute", 0), ("C:/outside", 0), ("dir\\outside", 0),
                       ("NUL.txt", 0), ("file:stream", 0), ("name\x00tail", 0), ("link", stat.S_IFLNK)]
            for index, (name, mode) in enumerate(invalid):
                with self.subTest(name=name):
                    with zipfile.ZipFile(asset, "w") as archive:
                        member = zipfile.ZipInfo(name)
                        # 保留原始归档路径，因为 ZipInfo 会规范化分隔符和空字节。
                        member.filename = name
                        member.external_attr = mode << 16
                        archive.writestr(member, b"invalid fixture")
                    with self.assertRaises(install.BackendInstallError):
                        install._unpack(asset, folder / f"invalid-{index}", target)
            self.assertFalse((folder / "outside").exists())

    def test_tar_rejects_links_and_case_collisions(self):
        with tempfile.TemporaryDirectory() as temporary:
            folder = Path(temporary)
            asset = folder / "package.tar.gz"
            target = install._Target("linux-x64", asset.name, "opencode", "tar.gz")
            for link_type in (tarfile.SYMTYPE, tarfile.LNKTYPE):
                with tarfile.open(asset, "w:gz") as archive:
                    link = tarfile.TarInfo("tool")
                    link.type = link_type
                    link.linkname = "../outside"
                    archive.addfile(link)
                with self.assertRaisesRegex(install.BackendInstallError, "文件类型"):
                    install._unpack(asset, folder / f"package-{link_type.hex()}", target)
            asset.write_bytes(tar_payload(("CLI", b"first"), ("cli", b"second")))
            with self.assertRaisesRegex(install.BackendInstallError, "重复路径"):
                install._unpack(asset, folder / "package-case-collision", target)


if __name__ == "__main__":
    unittest.main()
