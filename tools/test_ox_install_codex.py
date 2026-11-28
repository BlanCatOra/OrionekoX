"""Exercise the bundled Ubuntu installer with isolated PATH and HOME fixtures."""

import fcntl
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path


SCRIPT = (Path(__file__).resolve().parents[1]
          / "flutter/android/app/src/main/assets/ox-install-codex.sh")


class InstallerTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory(prefix="ox-codex-install-")
        self.addCleanup(directory.cleanup)
        root = Path(directory.name)
        self.home = root / "home"
        self.home.mkdir()
        self.bin = root / "bin"
        self.bin.mkdir()
        self.launcher = self.home / ".local/bin/codex"
        self.store = self.home / ".local/share/orionekox/codex"
        self.log = root / "commands"
        self.env = {
            "HOME": str(self.home),
            "PATH": f"{self.launcher.parent}:{self.bin}",
            "FIXTURE_LOG": str(self.log),
            "FIXTURE_BIN": str(self.bin),
            "FIXTURE_PYTHON": sys.executable,
            "FIXTURE_ARCH": "amd64",
            "LC_ALL": "C.UTF-8",
        }
        for program in ("flock", "mkdir", "readlink", "rm", "mktemp", "touch", "sha256sum", "tar", "ln", "sleep"):
            (self.bin / program).symlink_to(shutil.which(program))
        (self.bin / "python3").symlink_to(sys.executable)
        self.command("dpkg", 'printf "%s\\n" "$FIXTURE_ARCH"')
        self.command("apt-get", 'printf "apt %s\\n" "$*" >> "$FIXTURE_LOG"')
        self.command("curl", """
            while [ "$1" != --output ]; do shift; done
            printf '%s\\n' "$3" >> "$FIXTURE_LOG"
            printf 'invalid archive' > "$2"
        """)

    def command(self, name, body):
        path = self.bin / name
        path.write_text(f"#!/bin/sh\nset -eu\n{body}\n")
        path.chmod(0o755)
        return path

    def run_installer(self):
        return subprocess.run(["/bin/sh", str(SCRIPT)], env=self.env, cwd=self.home,
                              text=True, capture_output=True, timeout=10)

    def assert_no_staging(self):
        self.assertFalse(self.launcher.exists())
        self.assertFalse(list(self.store.glob("*/.orionekox-installing")))

    def test_unknown_architecture_is_rejected_before_preparing_installation(self):
        self.env["FIXTURE_ARCH"] = "riscv64"
        result = self.run_installer()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("riscv64", result.stderr)
        self.assertFalse(self.store.exists())
        self.assertFalse(self.log.exists())

    def test_existing_codex_is_kept_when_installing_python(self):
        codex = self.command("codex", 'printf "codex-cli fixture\\n"')
        config = self.home / ".codex"
        config.mkdir()
        preferences = config / "config.toml"
        preferences.write_text('model = "fixture"\n')
        before = codex.read_bytes(), preferences.read_bytes()
        (self.bin / "python3").unlink()
        self.command("apt-get", """
            printf 'apt %s\\n' "$*" >> "$FIXTURE_LOG"
            if [ "$1" = install ]; then
                ln -s "$FIXTURE_PYTHON" "$FIXTURE_BIN/python3"
            fi
        """)

        result = self.run_installer()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("codex-cli fixture", result.stdout)
        self.assertIn("已就绪", result.stdout)
        self.assertEqual((codex.read_bytes(), preferences.read_bytes()), before)
        apt_update, apt_install = self.log.read_text().splitlines()
        self.assertTrue(apt_update.endswith(" update"))
        self.assertTrue(apt_install.startswith("apt install "))
        self.assertTrue(apt_install.endswith(" python3"))
        self.assert_no_staging()

    def test_dangling_destination_symlink_is_not_replaced(self):
        self.launcher.parent.mkdir(parents=True)
        self.launcher.symlink_to("missing-codex")
        result = self.run_installer()
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(os.readlink(self.launcher), "missing-codex")
        self.assertFalse(self.log.exists())

    def test_both_architectures_use_official_assets_and_reject_invalid_bytes(self):
        for architecture, cpu in (("amd64", "x86_64"), ("arm64", "aarch64")):
            with self.subTest(architecture=architecture):
                self.env["FIXTURE_ARCH"] = architecture
                result = self.run_installer()
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("SHA-256 校验失败", result.stderr)
                self.assertIn(f"codex-package-{cpu}-unknown-linux-musl.tar.gz", self.log.read_text())
                self.assert_no_staging()

    def test_lock_rejects_duplicate_install(self):
        self.store.mkdir(parents=True)
        with (self.store / "install.lock").open("w") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            result = self.run_installer()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("正在安装", result.stderr)
        self.assertFalse(self.log.exists())

    def test_force_stop_during_download_can_be_retried(self):
        self.command("curl", """
            while [ "$1" != --output ]; do shift; done
            printf 'partial archive' > "$2"
            printf 'downloading\\n' >> "$FIXTURE_LOG"
            exec sleep 30
        """)
        with subprocess.Popen(["/bin/sh", str(SCRIPT)], env=self.env, cwd=self.home,
                              start_new_session=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE) as process:
            try:
                deadline = time.monotonic() + 5
                while not self.log.exists() and process.poll() is None and time.monotonic() < deadline:
                    time.sleep(0.01)
                self.assertIn("downloading", self.log.read_text())
            finally:
                if process.poll() is None:
                    os.killpg(process.pid, signal.SIGKILL)
                process.communicate(timeout=5)

        self.assertEqual(process.returncode, -signal.SIGKILL)
        self.assertTrue(list(self.store.glob("*/.orionekox-installing")))
        unrelated = self.store / "fixture-directory"
        unrelated.mkdir()
        marker = unrelated / ".orionekox-installing"
        marker.touch()
        self.command("curl", "exit 7")
        retry = self.run_installer()
        self.assertIn("无法下载 Codex", retry.stderr)
        self.assertTrue(marker.exists())
        marker.unlink()
        self.assert_no_staging()


if __name__ == "__main__":
    unittest.main()
