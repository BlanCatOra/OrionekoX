"""Exercise the actual scanner against temporary Git repositories."""
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path


class ScanTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="ox-sanitize-")
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        (self.root / "tools").mkdir()
        shutil.copy(Path(__file__).with_name("sanitize_scan.py"), self.root / "tools/sanitize_scan.py")
        self.git("init", "-b", "main")
        self.git("config", "user.name", "Scanner Test")
        self.git("config", "user.email", "scanner@example.invalid")

    def git(self, *args):
        return subprocess.run(["git", *args], cwd=self.root, capture_output=True, check=True)

    def scan(self, *args):
        return subprocess.run(["python3", "tools/sanitize_scan.py", *args], cwd=self.root,
                              text=True, capture_output=True)

    def test_untracked_credential_is_detected_without_echoing_value(self):
        secret = "ghp_" + "A" * 30
        (self.root / "config.txt").write_text(secret)
        result = self.scan()
        self.assertEqual(result.returncode, 1)
        self.assertIn("config.txt", result.stdout)
        self.assertNotIn(secret, result.stdout + result.stderr)

    def test_deleted_secret_in_history_is_still_detected(self):
        (self.root / "lost.txt").write_text("github_pat_" + "B" * 30)
        self.git("add", ".")
        self.git("commit", "-m", "test fixture")
        self.git("rm", "lost.txt")
        self.git("commit", "-m", "remove fixture")
        result = self.scan("--all")
        self.assertEqual(result.returncode, 1)
        self.assertIn("lost.txt", result.stdout)

    def test_staged_scan_uses_index_instead_of_repaired_worktree(self):
        file = self.root / "config.txt"
        file.write_text("sk-" + "C" * 30)
        self.git("add", ".")
        file.write_text("no credential")
        self.assertEqual(self.scan("--staged").returncode, 1)
        self.assertEqual(self.scan().returncode, 0)

    def test_ignored_local_signing_file_is_not_exported(self):
        (self.root / ".gitignore").write_text("signing.local.properties\n")
        (self.root / "signing.local.properties").write_text("local-only")
        (self.root / "signing.local.properties.example").write_text(
            "RELEASE_KEY_PASSWORD=\nRELEASE_STORE_PASSWORD=\n")
        self.assertEqual(self.scan().returncode, 0)
        self.git("add", "-f", "signing.local.properties")
        self.assertEqual(self.scan("--staged").returncode, 1)

    def test_example_address_exception_is_limited_to_the_example_path(self):
        address = "192." + "168.1.10"
        (self.root / "device.txt").write_text(address)
        self.assertEqual(self.scan().returncode, 1)

    def test_git_failure_does_not_report_clean(self):
        shutil.rmtree(self.root / ".git")
        result = self.scan()
        self.assertEqual(result.returncode, 2)
        self.assertIn("Scan failed", result.stderr)


if __name__ == "__main__":
    unittest.main()
