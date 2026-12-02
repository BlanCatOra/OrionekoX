import json
import os
from pathlib import Path
import shlex
import sys
import tempfile
import unittest
from unittest import mock

import ox_backends
from test_ox_harness_bridge import bridge


class BinaryArchitectureTest(unittest.TestCase):
    def test_reads_elf_and_pe_headers(self):
        with tempfile.TemporaryDirectory() as directory:
            executable = Path(directory) / "example"
            for machine, expected in ((62, "x86_64"), (183, "arm64")):
                with self.subTest(format="ELF", architecture=expected):
                    header = bytearray(64)
                    header[:7] = b"\x7fELF\x02\x01\x01"
                    header[18:20] = machine.to_bytes(2, "little")
                    executable.write_bytes(header)
                    self.assertEqual(ox_backends.binary_architecture(executable), expected)
            for machine, expected in ((0x8664, "x86_64"), (0xAA64, "arm64")):
                with self.subTest(format="PE", architecture=expected):
                    header = bytearray(128)
                    header[:2] = b"MZ"
                    header[60:64] = (128).to_bytes(4, "little")
                    header.extend(b"PE\0\0" + machine.to_bytes(2, "little"))
                    executable.write_bytes(header)
                    self.assertEqual(ox_backends.binary_architecture(executable), expected)
            for data in (b"#!/bin/sh\n", b"\x7fELF", b"MZ" + bytes(80)):
                executable.write_bytes(data)
                self.assertIsNone(ox_backends.binary_architecture(executable))


class WindowsBackendLoginTest(unittest.TestCase):
    def test_login_inherits_terminal_and_runs_native_executable(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "example folder" / "claude.exe"
            path.parent.mkdir()
            path.touch()
            with (mock.patch.object(ox_backends.sys, "platform", "win32"),
                  mock.patch.object(bridge, "find_cli_command", return_value=[str(path)]),
                  mock.patch.object(ox_backends.subprocess, "run", return_value=mock.Mock(returncode=7)) as run):
                self.assertEqual(ox_backends.login_backend(bridge, "claude", cwd=directory), 7)
                run.assert_called_once_with([str(path), "auth", "login"], cwd=directory, shell=False)

    def test_reports_a_script_launcher_without_running_it(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "codex.cmd"
            path.touch()
            with (mock.patch.object(ox_backends.sys, "platform", "win32"),
                  mock.patch.object(ox_backends.os, "get_exec_path", return_value=[directory]),
                  mock.patch.object(bridge, "find_cli_command", return_value=None),
                  mock.patch.object(ox_backends.subprocess, "run") as run):
                codex = ox_backends.list_backends(bridge)[0]
                self.assertEqual(codex["path"], str(path))
                self.assertEqual(codex["startup"]["reason"], "shell_launcher")
                self.assertFalse(codex["found"])
                with self.assertRaisesRegex(ValueError, "codex"):
                    ox_backends.login_backend(bridge, "codex")
                run.assert_not_called()


@unittest.skipUnless(os.name == "posix", "uses temporary POSIX executables")
class BackendInventoryTest(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory(prefix="ox-backends-"))).resolve()
        self.bin = self.root / "path with spaces"
        self.bin.mkdir()
        self.enterContext(mock.patch.dict(os.environ, {
            "HOME": str(self.root), "PATH": str(self.bin), "XDG_DATA_HOME": str(self.root / "data"),
        }, clear=True))

    def executable(self, path, source):
        path.write_text("#!/bin/sh\nexec " + shlex.quote(sys.executable) +
                        " -I -c " + shlex.quote(source) + ' "$@"\n', encoding="utf-8")
        path.chmod(0o700)
        return path

    def inventory(self, managed_lookup=None):
        return {row["id"]: row for row in ox_backends.list_backends(bridge, managed_lookup=managed_lookup)}

    def test_path_installation_and_managed_installation_are_both_reported(self):
        real = self.executable(self.root / "codex program", '''
import sys
if sys.argv[1:] == ["--version"]:
    print("codex-cli 1.2.3")
elif sys.argv[1:] == ["login", "status"]:
    print("Logged in using ChatGPT", file=sys.stderr)
else:
    raise AssertionError(sys.argv)
''')
        path = self.bin / "codex"
        path.symlink_to(real)
        managed_path = self.executable(self.root / "managed codex", 'raise AssertionError("inactive")')

        def managed_lookup(name):
            if name == "codex":
                return {"path": str(managed_path), "version": "2.0.0"}
            return None

        row = self.inventory(managed_lookup)["codex"]
        self.assertEqual((row["path"], row["resolvedPath"]), (str(path), str(real)))
        self.assertEqual((row["source"], row["version"], row["authentication"]),
                         ("path", "1.2.3", "signed_in"))
        self.assertEqual([(item["path"], item["source"], item["version"], item["selected"])
                          for item in row["installations"]],
                         [(str(path), "path", "1.2.3", True), (str(managed_path), "managed", "2.0.0", False)])

    def test_managed_selection_uses_the_host_resolver(self):
        path = self.executable(self.root / "managed claude", '''
import sys
if sys.argv[1:] == ["--version"]:
    print("2.1.318 (Claude Code)")
elif sys.argv[1:] == ["auth", "status", "--json"]:
    print('{"loggedIn":false,"authMethod":"none","credential":"sample-sensitive-value"}')
    sys.exit(1)
else:
    raise AssertionError(sys.argv)
''')
        find = bridge.find_cli_command

        def find_cli_command(name, *, mode=None):
            return [str(path)] if name == "claude" else find(name, mode=mode)

        def managed_lookup(name):
            return {"path": str(path), "version": "2.1.318"} if name == "claude" else None

        with mock.patch.object(bridge, "find_cli_command", side_effect=find_cli_command):
            row = self.inventory(managed_lookup)["claude"]
        self.assertEqual(row["source"], "managed")
        self.assertEqual(row["authentication"], "signed_out")
        self.assertEqual(len(row["installations"]), 1)
        self.assertNotIn("sample-sensitive-value", json.dumps(row))

    def test_opencode_status_is_unknown_and_probes_do_not_leak_output(self):
        opencode_calls = self.root / "opencode-argv"
        with mock.patch.dict(os.environ, {"OPENCODE_FIXTURE_LOG": str(opencode_calls)}):
            self.executable(self.bin / "opencode", r'''
import os, sys
from pathlib import Path
with Path(os.environ["OPENCODE_FIXTURE_LOG"]).open("a") as log:
    log.write(repr(sys.argv[1:]) + "\n")
print("1.2.3", file=sys.stderr)
''')
            self.executable(self.bin / "codex", '''
import sys
if sys.argv[1:] == ["--version"]:
    print("codex-cli 1.2.3")
elif sys.argv[1:] == ["login", "status"]:
    print("Logged in using an API key - sample-secret", file=sys.stderr)
else:
    raise AssertionError(sys.argv)
''')
            rows = self.inventory()
        self.assertEqual(opencode_calls.read_text(encoding="utf-8").splitlines(), ["['--version']"])
        self.assertEqual(rows["opencode"]["authentication"], "unknown")
        self.assertIn("opencode auth list", rows["opencode"]["diagnostic"])
        self.assertEqual(rows["codex"]["authentication"], "api_key")
        self.assertNotIn("sample-secret", json.dumps(rows))

    def test_inventory_differentiates_missing_permissions_and_failed_version_probe(self):
        claude_path = self.bin / "claude"
        claude_path.write_text("", encoding="utf-8")
        self.executable(self.bin / "opencode", 'raise SystemExit(127)')
        rows = self.inventory()
        self.assertEqual(rows["codex"]["startup"], {"state": "missing"})
        self.assertIsNone(rows["codex"]["path"])
        self.assertFalse(rows["claude"]["found"])
        self.assertEqual(rows["claude"]["path"], str(claude_path))
        self.assertEqual(rows["claude"]["startup"]["reason"], "not_executable")
        self.assertTrue(rows["opencode"]["found"])
        self.assertEqual(rows["opencode"]["startup"], {"state": "failed", "reason": "exit", "exitCode": 127})
        self.assertIn("127", rows["opencode"]["diagnostic"])

    def test_login_delegates_native_commands_and_preserves_exit_status(self):
        expected = {"codex": ["login"], "claude": ["auth", "login"], "opencode": ["auth", "login"]}
        for name, args in expected.items():
            with self.subTest(backend=name):
                self.executable(self.bin / name, '''
import json, sys
from pathlib import Path
Path("fixture-argv.json").write_text(json.dumps(sys.argv[1:]), encoding="utf-8")
raise SystemExit(7)
''')
                status = ox_backends.login_backend(bridge, name, cwd=self.root)
                self.assertEqual(status, 7)
                self.assertEqual(json.loads((self.root / "fixture-argv.json").read_text(encoding="utf-8")), args)


if __name__ == "__main__":
    unittest.main()
