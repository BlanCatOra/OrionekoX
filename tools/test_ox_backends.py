from contextlib import redirect_stderr, redirect_stdout
import importlib.util
import io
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

    def test_windows_npm_packages_resolve_to_their_published_entries(self):
        with tempfile.TemporaryDirectory(prefix="ox npm location ") as directory:
            root = Path(directory).resolve()
            custom = root / "package prefix"
            appdata = root / "roaming"
            default = appdata / "npm"
            program_files = root / "Program Files"
            node = program_files / "nodejs/node.exe"
            node.parent.mkdir(parents=True)
            node.touch(mode=0o700)

            def package(folder, backend, name, bin_path):
                path = folder / "node_modules" / name
                entry = path / bin_path
                entry.parent.mkdir(parents=True)
                entry.write_bytes(b"MZ" if entry.suffix == ".exe" else b"// fixture\n")
                entry.chmod(0o700)
                (path / "package.json").write_text(json.dumps({"name": name, "bin": {backend: bin_path}}))
                (folder / (backend + ".ps1")).touch()
                return entry

            codex = package(custom, "codex", "@openai/codex", "bin/codex.js")
            claude = package(default, "claude", "@anthropic-ai/claude-code", "bin/claude.exe")
            opencode = package(default, "opencode", "opencode-ai", "bin/opencode.exe")
            env = {"PATH": str(custom), "HOME": str(root), "USERPROFILE": str(root),
                   "APPDATA": str(appdata), "ProgramFiles": str(program_files)}

            def executable(command, *, mode=None):
                path = Path(command)
                if path.is_absolute() and path.is_file() and os.access(path, os.X_OK if mode is None else mode):
                    return str(path)
                return None

            with (mock.patch.object(sys, "platform", "win32"),
                  mock.patch.dict(os.environ, env, clear=True),
                  mock.patch.object(bridge, "find_cli_on_path", side_effect=executable),
                  mock.patch.object(bridge, "find_managed_cli", return_value=None)):
                self.assertEqual(bridge.find_cli_command("codex"), [str(node), str(codex)])
                self.assertEqual(bridge.find_cli_command("claude"), [str(claude)])
                self.assertEqual(bridge.find_cli_command("opencode"), [str(opencode)])
                self.assertEqual(bridge.find_cli("opencode"), str(opencode))
                claude.write_bytes(b"incomplete package")
                info = bridge.harness_status(False, "claude")["claude"]
                self.assertFalse(info["found"])
                self.assertEqual(info["startup"], {"state": "failed", "reason": "shell_launcher"})
                manifest = codex.parents[1] / "package.json"
                manifest.write_text(json.dumps({"name": "@openai/codex", "bin": {"codex": "../../custom.js"}}))
                self.assertIsNone(bridge.find_cli_command("codex"))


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

    def backend_command(self, *arguments, manage_result=None):
        spec = importlib.util.spec_from_file_location("ox_cli", Path(__file__).with_name("ox-cli.py"))
        cli = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(cli)
        installer = bridge.desktop_module("ox_backend_install")
        output, errors = io.StringIO(), io.StringIO()
        with (mock.patch.object(cli, "load_bridge", return_value=bridge),
              mock.patch.object(installer, "manage_backend", return_value=manage_result) as manage,
              redirect_stdout(output), redirect_stderr(errors)):
            code = cli.main(["backend", *arguments])
        return code, output.getvalue(), errors.getvalue(), manage

    def test_list_leaves_missing_backends_uninstalled(self):
        for option in ("--json", "--ids"):
            with self.subTest(option=option):
                code, output, errors, manage = self.backend_command("list", option)
                self.assertEqual(code, 0, errors)
                if option == "--json":
                    self.assertEqual({row["source"] for row in json.loads(output)}, {"missing"})
                else:
                    self.assertEqual(output, "")
                manage.assert_not_called()

    def test_install_reuses_existing_cli_without_accessing_installer(self):
        for backend in ("codex", "claude", "opencode"):
            with self.subTest(backend=backend):
                binary = self.executable(self.bin / backend, '''
import sys
assert sys.argv[1:] == ["--version"]
print("fixture 1.2.3")
''')
                code, output, errors, manage = self.backend_command("install", backend)
                self.assertEqual(code, 0, errors)
                self.assertIn(f"{backend} 1.2.3", output)
                self.assertIn(str(binary), output)
                manage.assert_not_called()

    def test_install_reuses_npm_argv_and_does_not_download_for_incomplete_shim(self):
        command = [str(self.bin / "node.exe"), str(self.root / "bin/codex.js")]
        with (mock.patch.object(bridge, "find_external_cli_command", return_value=command) as locate,
              mock.patch.object(bridge, "windows_shell_launcher", return_value=str(self.bin / "codex.cmd")),
              mock.patch.object(bridge, "find_managed_cli", return_value=None) as managed_binary,
              mock.patch.object(bridge, "probe_cli_startup", return_value=("0.170.0", {"state": "ready"})) as probe):
            code, output, errors, manage = self.backend_command("install", "codex")
            self.assertEqual(code, 0, errors)
            self.assertIn(command[-1], output)
            probe.assert_called_once_with("codex", command)
            manage.assert_not_called()

            locate.return_value = None
            code, _, errors, manage = self.backend_command("install", "codex")
            self.assertEqual(code, 2)
            self.assertIn("--managed", errors)
            manage.assert_not_called()

            managed_binary.return_value = str(self.root / "managed/codex.exe")
            code, output, errors, manage = self.backend_command("install", "codex")
            self.assertEqual(code, 0, errors)
            self.assertIn(managed_binary.return_value, output)
            probe.assert_called_with("codex", [managed_binary.return_value])
            manage.assert_not_called()

    def test_kiro_inventory_and_explicit_login_use_existing_executable(self):
        binary = self.executable(self.bin / "kiro-cli", '''
import sys
if sys.argv[1:] == ["--version"]:
    print("kiro-cli 3.8.0")
elif sys.argv[1:] == ["whoami", "--format", "json"]:
    print('{"account":null}')
    raise SystemExit(1)
elif sys.argv[1:] == ["login"]:
    print("fixture native login")
else:
    raise AssertionError(sys.argv)
''')
        managed_lookup = mock.Mock(return_value=None)
        row = self.inventory(managed_lookup)["kiro"]
        self.assertEqual(row["command"], [str(binary)])
        self.assertEqual((row["source"], row["version"], row["authentication"]), ("path", "3.8.0", "signed_out"))
        self.assertEqual(row["diagnostic"], "运行 ox backend login kiro 登录。")
        self.assertNotIn(mock.call("kiro"), managed_lookup.call_args_list)
        code, _, errors, manage = self.backend_command("login", "kiro")
        self.assertEqual(code, 0, errors)
        manage.assert_not_called()

    def test_existing_hermes_and_dsh_are_detected_with_their_version_commands(self):
        for backend, flags in (("hermes", ["acp", "--version"]), ("dsh", ["--version"])):
            self.executable(self.bin / backend, f"""
import sys
assert sys.argv[1:] == {flags!r}
print('1.2.3')
""")
        managed_lookup = mock.Mock(return_value=None)
        rows = self.inventory(managed_lookup)
        for backend in ("hermes", "dsh"):
            with self.subTest(backend=backend):
                row = rows[backend]
                self.assertEqual(row["command"], [str(self.bin / backend)])
                self.assertEqual((row["version"], row["source"], row["startup"], row["authentication"]),
                                 ("1.2.3", "path", {"state": "ready"}, "unknown"))
        self.assertEqual({args[0] for args, _ in managed_lookup.call_args_list}, set(ox_backends.NATIVE_BACKENDS))

    def test_install_reports_failed_version_probe_for_existing_cli(self):
        binary = self.executable(self.bin / "codex", "raise SystemExit(127)")
        code, output, errors, manage = self.backend_command("install", "codex")
        self.assertEqual(code, 2)
        self.assertEqual(output, "")
        self.assertIn(str(binary), errors)
        self.assertIn("127", errors)
        manage.assert_not_called()

    def test_install_calls_manager_for_missing_cli_or_explicit_managed_install(self):
        existing = self.executable(self.bin / "codex", 'print("fixture 1.2.3")')
        for backend, flags, version in (("opencode", (), None),
                                        ("codex", ("--managed",), None),
                                        ("codex", ("--version", "2.0.0"), "2.0.0")):
            with self.subTest(backend=backend, flags=flags):
                managed_path = self.root / "data" / backend
                result = {"backend": backend, "version": "2.0.0",
                          "path": str(managed_path), "status": "installed"}
                with mock.patch.object(bridge, "probe_cli_startup") as probe:
                    code, output, errors, manage = self.backend_command("install", backend, *flags, manage_result=result)
                self.assertEqual(code, 0, errors)
                self.assertIn(str(managed_path), output)
                if backend == "codex":
                    self.assertIn(f"当前仍使用 {existing}", output)
                probe.assert_not_called()
                manage.assert_called_once_with("install", backend, version=version)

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

    def test_non_executable_hermes_is_reported_as_not_executable(self):
        hermes = self.bin / "hermes"
        hermes.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        hermes.chmod(0o600)
        rows = {row["id"]: row for row in ox_backends.list_backends(bridge)}
        self.assertIn("hermes", rows)
        self.assertFalse(rows["hermes"]["found"])
        self.assertEqual(rows["hermes"]["startup"], {"state": "failed", "reason": "not_executable"})


if __name__ == "__main__":
    unittest.main()
