import concurrent.futures
from contextlib import closing
import errno
import http.client
import json
import os
from pathlib import Path
import re
import select
import shlex
import shutil
import sqlite3
import struct
import subprocess
import sys
import tarfile
import tempfile
import time
import unittest
import urllib.parse

from test_ox_harness_bridge import ACP_FIXTURE, bridge


ROOT = Path(__file__).resolve().parent
CLI = (sys.executable, "-I", str(ROOT / "ox-cli.py"))


DISPLAY_FIXTURE = r"""
import json
from pathlib import Path
import sys
import time

args = sys.argv[1:]
if args == ["--version"]:
    print("fixture 1.0.0")
    sys.exit(0)
mode = "--resume" if "--resume" in args else "--session-id"
sid = args[args.index(mode) + 1]

def event(value):
    print(json.dumps(value), flush=True)

def delta(text, kind="text_delta"):
    event({"type": "stream_event", "event": {"type": "content_block_delta", "delta": {"type": kind, "text": text}}})

event({"type": "system", "subtype": "init", "session_id": sid})
delta("分析工程配置", "thinking_delta")
event({"type": "assistant", "message": {"content": [{"type": "tool_use", "id": "read", "name": "Read"}]}})
while Path("pause-tool").exists():
    time.sleep(.05)
event({"type": "user", "message": {"content": [{"type": "tool_result", "tool_use_id": "read"}]}})
first = "## 核对结果\n已读取工程配置。\x1b["
rest = "31m\n\n- 会话保留原模型配置。\n- 中文路径可以在窄屏查看。\n\n```text\npython -m unittest\n```\n"
delta(first)
while Path("pause-turn").exists():
    time.sleep(.05)
delta(rest + "\x1b]52;")
delta("c;fixture-payload\x1b\\")
event({"type": "result", "session_id": sid, "result": first + rest + "\x1b]52;c;fixture-payload\x1b\\", "is_error": False})
"""


class Pty:
    def __init__(self, argv, cwd, env, cols, rows=45):
        import fcntl
        import pty
        import termios

        def use_terminal():
            os.setsid()
            fcntl.ioctl(0, termios.TIOCSCTTY, 0)

        self.master, slave = pty.openpty()
        self.transcript = b""
        self.cursor = 0
        try:
            fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))
            self.process = subprocess.Popen(argv, cwd=cwd, env=env, stdin=slave, stdout=slave,
                                            stderr=slave, preexec_fn=use_terminal)
        finally:
            os.close(slave)

    def send(self, value):
        os.write(self.master, value.encode())

    def expect(self, pattern):
        while True:
            match = re.search(pattern.encode(), self.transcript[self.cursor:])
            if match:
                self.cursor += match.end()
                return match.group(0).decode()
            if not select.select([self.master], [], [], 8)[0]:
                raise AssertionError(f"PTY missing {pattern!r}\n{self.transcript.decode(errors='replace')}")
            try:
                self.transcript += os.read(self.master, 65536)
            except OSError as exc:
                if exc.errno != errno.EIO:
                    raise
                raise AssertionError(f"PTY closed before {pattern!r}\n{self.transcript.decode(errors='replace')}") from None

    def wait(self):
        return self.process.wait(timeout=8)

    def close(self):
        if self.process.poll() is None:
            self.process.kill()
            self.wait()
        os.close(self.master)


@unittest.skipUnless(sys.platform.startswith("linux"), "uses Linux loopback and temporary CLI executables")
class ProjectCliTest(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory(prefix="ox-cli-project-")))
        self.work = self.root / "工程 文件"
        self.work.mkdir()
        self.bin = self.root / "bin"
        self.bin.mkdir()
        data = self.root / "xdg"
        self.env = {**os.environ, "PATH": str(self.bin) + os.pathsep + os.defpath,
                    "XDG_DATA_HOME": str(data), "XDG_CONFIG_HOME": str(self.root / "config"),
                    "HOME": str(self.root), "OX_BRIDGE_TOKEN": ""}
        self.state = data / "orionekox" / "desktop-harness" / "hosts" / bridge.hashlib.sha256(
            str(self.work).encode("utf-8")).hexdigest()
        exe = self.bin / "claude"
        exe.write_text(
            "#!/bin/sh\nexec " + shlex.quote(sys.executable) + ' -u -c ' + shlex.quote("""
import json, os, pathlib, sys, time
args = sys.argv[1:]
if args == ["--version"]:
    print("fixture 1.0.0")
    sys.exit(0)
if args == ["auth", "status", "--json"]:
    print('{"loggedIn":true,"authMethod":"claude.ai"}')
    sys.exit(0)
if "--no-session-persistence" in args:
    request = json.loads(sys.stdin.readline())
    models = [{"value": model} for model in ("fixture/fast", "fixture/review")]
    print(json.dumps({"type": "control_response", "response": {
        "subtype": "success", "request_id": request["request_id"], "response": {"models": models},
    }}))
    sys.exit(0)
mode = "--resume" if "--resume" in args else "--session-id"
sid = args[args.index(mode) + 1]
def event(value):
    print(json.dumps(value))
event({"type":"system","subtype":"init","session_id":sid})
text = pathlib.Path.cwd().name + " " + mode
if "--settings" in args:
    settings = json.loads(pathlib.Path(args[args.index("--settings") + 1]).read_text())
    text += " " + settings["fixture"]
event({"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":text}}})
while pathlib.Path("pause-turn").exists():
    time.sleep(.05)
event({"type":"result","session_id":sid,"result":text,"is_error":False})
""") + ' "$@"\n', encoding="utf-8")
        exe.chmod(0o700)

    def stop(self, process):
        if process.stdin and not process.stdin.closed:
            process.stdin.close()
        if process.poll() is None:
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait(timeout=5)
        for stream in (process.stdout, process.stderr):
            if stream:
                stream.close()

    def controller(self, env=None, *, script=ROOT / "ox-harness-bridge.py"):
        proc = subprocess.Popen([
            sys.executable, "-I", str(script),
            "--project-client", "--workdir", str(self.work), "--state-dir", str(self.state),
            "--token-file", str(self.state / "token"),
        ], env=self.env if env is None else env, stdin=subprocess.PIPE,
            stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self.addCleanup(self.stop, proc)
        self.assertTrue(select.select([proc.stdout], [], [], 9)[0])
        line = proc.stdout.readline()
        self.assertTrue(line, proc.stderr.read().decode("utf-8") if not line else "")
        return proc, json.loads(line)["port"]

    def share(self, controller, operation, **body):
        controller.stdin.write(json.dumps({"id": 1, "action": operation, **body}).encode() + b"\n")
        controller.stdin.flush()
        self.assertTrue(select.select([controller.stdout], [], [], 8)[0])
        result = json.loads(controller.stdout.readline())
        self.assertTrue(result["ok"], result)
        return result

    def terminal(self, text, *argv):
        proc = subprocess.Popen([*CLI, "chat", *argv], cwd=self.work, env=self.env,
                                stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self.addCleanup(self.stop, proc)
        proc.stdin.write(text.encode())
        proc.stdin.close()
        proc.stdin = None
        return proc

    def terminal_pty(self, *argv, cols=82, rows=45, env=None, command=(*CLI, "chat")):
        test_env = {**self.env, "TERM": "xterm-256color", "COLORTERM": "truecolor",
                    "LC_ALL": "C.UTF-8", "INPUTRC": os.devnull}
        test_env.pop("NO_COLOR", None)
        session = Pty([*command, *argv], self.work, {**test_env, **(env or {})}, cols, rows)
        self.addCleanup(session.close)
        return session

    def executable(self, name, code):
        path = self.bin / name
        path.write_text(f"#!{sys.executable}\n{code}", encoding="utf-8")
        path.chmod(0o700)
        return path

    def project_request(self, uri, token, method, path, body=None):
        with bridge.terminal_request(uri, token, method, path, body, timeout=4) as response:
            return response.status, response.read()

    def pair(self, gui, uri, name):
        invitation = self.share(gui, "pair_issue")
        with closing(http.client.HTTPConnection(uri.hostname, uri.port, timeout=4)) as conn:
            conn.request("POST", "/v1/pairing/redeem",
                         json.dumps({"code": invitation["code"], "name": name}),
                         {"Content-Type": "application/json"})
            with conn.getresponse() as reply:
                paired = json.loads(reply.read())
                self.assertEqual(reply.status, 201, paired.get("code"))
                return paired

    def test_gui_attaches_while_cli_works_and_leaves_turn_running_on_close(self):
        gate = self.work / "pause-turn"
        gate.touch()
        cli = self.terminal("first turn", "--backend", "claude")
        self.addCleanup(gate.unlink, missing_ok=True)
        self.assertTrue(select.select([cli.stdout], [], [], 12)[0])
        self.assertEqual(cli.stdout.read(len("工程 文件 --session-id".encode())), "工程 文件 --session-id".encode())
        original = (self.state / "local-port").read_text()
        gui, port = self.controller()
        self.assertEqual(int(original), port)
        self.stop(gui)
        self.assertIsNone(cli.poll())
        self.assertEqual((self.state / "local-port").read_text(), original)
        gate.unlink()
        output, status = cli.communicate(timeout=8)
        self.assertEqual(cli.returncode, 0, status.decode())
        self.assertEqual(output, b"\n")
        self.assertRegex(status.decode(), r"oxs_[0-9a-f]{16}")

    @unittest.skipUnless(os.environ.get("OX_TEST_LINUX_PACKAGE"), "requires a Linux desktop archive")
    def test_packaged_linux_command_and_project_lifetime(self):
        with tarfile.open(os.environ["OX_TEST_LINUX_PACKAGE"], "r:gz") as archive:
            unpacked = self.root / "extracted"
            archive.extractall(unpacked, filter="data")
        bundle, = unpacked.iterdir()
        installer = bundle / "install-desktop.sh"
        user_bin = self.root / ".local/bin"
        user_bin.mkdir(parents=True)
        unrelated = user_bin / "another-command"
        unrelated.write_text("existing file\n")
        self.env["ZDOTDIR"] = str(self.root)
        install_env = {**self.env, "PATH": str(user_bin) + os.pathsep + self.env["PATH"]}
        profiles = {self.root / name: b"# Existing shell settings\n"
                    for name in (".bashrc", ".profile", ".zshrc")}
        for path, original in profiles.items():
            path.write_bytes(original)

        def run(command, *, env=None, text=None):
            result = subprocess.run(command, cwd=self.work, env=env or self.env,
                                    input=text, capture_output=True, text=True, timeout=12)
            self.assertEqual(result.returncode, 0, result.stderr + result.stdout)
            return result.stdout.strip()

        shells = [shell for name in ("bash", "zsh") if (shell := shutil.which(name))]
        self.assertTrue(shells)
        for shell in shells:
            with self.subTest(shell=Path(shell).name):
                env = {**install_env, "SHELL": shell}
                run([installer], env=env)
                command = [shell, "-ic"]
                self.assertEqual(run([*command, "command -v ox"]), str(user_bin / "ox"))
                self.assertRegex(run([*command, "ox --version"]), r"^Ox Host \d+\.\d+\.\d+$")
                after_install = {path: path.read_bytes() for path in profiles}
                rc = self.root / f".{Path(shell).name}rc"
                self.assertEqual(after_install[rc].count(b"# OrionekoX command path"), 1)
                run([installer], env=env)
                self.assertEqual({path: path.read_bytes() for path in profiles}, after_install)

        installed = (user_bin / "ox").resolve(strict=True).parent
        command = [shells[0], "-ic", 'exec ox "$@"', "ox"]
        self.assertFalse(self.state.exists())
        gate = self.work / "pause-turn"
        gate.touch()
        self.addCleanup(gate.unlink, missing_ok=True)
        cli = self.terminal_pty(command=command)
        cli.expect("后端 ❯ ")
        cli.send("claude\r")
        cli.expect("模型 ❯ ")
        cli.send("\r")
        cli.expect("你 ❯ ")
        cli.send("from installed ox\r")
        session = cli.expect(r"oxs_[0-9a-f]{16}")
        cli.expect("工程 文件 --session-id")
        original = (self.state / "local-port").read_text()
        controller, port = self.controller(script=installed / "libexec/ox-harness-bridge.py")
        self.assertEqual(int(original), port)
        self.stop(controller)
        self.assertIsNone(cli.process.poll())
        self.assertEqual((self.state / "local-port").read_text(), original)
        gate.unlink()
        cli.expect("你 ❯ ")
        cli.send("\x04")
        self.assertEqual(cli.wait(), 0)
        before, = json.loads((self.state / "sessions.json").read_text())["sessions"]
        self.assertEqual(before["id"], session)
        self.assertEqual(before["cwd"], str(self.work))
        self.assertTrue(before["native"])
        self.assertEqual(before["turn_count"], 1)
        self.assertIn("工程 文件 --resume", run([*command, "chat", "--resume", session],
                                                   text="resume installed ox"))
        after, = json.loads((self.state / "sessions.json").read_text())["sessions"]
        self.assertEqual(after["id"], session)
        self.assertEqual(after["cwd"], str(self.work))
        self.assertEqual(after["native"], before["native"])
        self.assertEqual(after["turn_count"], 2)

        run([installer, "--uninstall"])
        self.assertFalse((user_bin / "ox").is_symlink())
        self.assertEqual(unrelated.read_text(), "existing file\n")
        self.assertEqual({path: path.read_bytes() for path in profiles}, profiles)

    def test_existing_gui_host_supports_terminal_watch_and_paired_resume(self):
        gui, port = self.controller()
        share = self.share(gui, "share_start", address="127.0.0.2", port=0)
        desktop_uri = urllib.parse.urlsplit(f"http://127.0.0.1:{port}")
        remote_uri = urllib.parse.urlsplit(share["endpoint"])
        primary = self.pair(gui, remote_uri, "Fixture phone")
        alternate = self.pair(gui, remote_uri, "Fixture alternate")
        token = primary["token"]
        status, invitation = self.project_request(
            remote_uri, token, "POST", "/v1/gui-link", {"alternate_id": alternate["device"]["id"]})
        self.assertEqual(status, 200)
        status, _ = self.project_request(
            remote_uri, alternate["token"], "POST", "/v1/gui-link/accept",
            {"link_ticket": json.loads(invitation)["link_ticket"]})
        self.assertEqual(status, 200)
        cli = self.terminal("project question", "--backend", "claude", "--model", "fixture-model")
        output, status = cli.communicate(timeout=12)
        self.assertEqual(cli.returncode, 0, status.decode())
        self.assertIn("--session-id", output.decode())
        text = status.decode()
        sid = re.search(r"oxs_[0-9a-f]{16}", text)[0]
        code = re.search(r"观看码 ([A-Z2-7]{12})", text)[1]
        route = f"/v1/sessions/{sid}"
        owner = (self.state / "token").read_text().strip()
        seen, stream = self.project_request(desktop_uri, owner, "POST", "/v1/watch", {"code": code, "after": 0})
        self.assertEqual(seen, 200, stream)
        self.assertEqual(json.loads(stream.splitlines()[-1])["type"], "done")
        status, before = self.project_request(remote_uri, token, "GET", route)
        self.assertEqual(status, 200)
        session = json.loads(before)["session"]
        self.assertEqual(session["cwd"], str(self.work))
        self.assertEqual(session["model"], "fixture-model")
        event = {"text": "phone follow-up", "resume_event_stream": True,
                 "terminal_receipt": session["terminal_settings"]["receipt"]}
        status, page = self.project_request(remote_uri, alternate["token"], "POST", route + "/turns", event)
        self.assertEqual(status, 200, page)
        finish = json.loads(page.splitlines()[-1])
        self.assertEqual(finish["type"], "done")
        self.assertIn("--resume", finish["text"])
        self.assertEqual(finish["native_session"], session["native_session"])
        status, captured = self.project_request(desktop_uri, owner, "GET", route + "/continuations?after=1")
        self.assertEqual(status, 200, captured)
        self.assertEqual(json.loads(captured)["continuations"][0]["user_text"], "phone follow-up")
        status, echoed = self.project_request(remote_uri, token, "GET", route + "/continuations?after=1")
        self.assertEqual(status, 200, echoed)
        self.assertEqual(json.loads(echoed)["next_after"], 2)
        self.assertEqual(json.loads(echoed)["continuations"][0]["user_text"], "")
        next_cli = self.terminal("terminal follow-up", "--resume", sid)
        output, log = next_cli.communicate(timeout=12)
        self.assertEqual(next_cli.returncode, 0, log.decode())
        self.assertIn("--resume", output.decode())
        _, final = self.project_request(desktop_uri, owner, "GET", route)
        result = json.loads(final)["session"]
        self.assertEqual(result["native_session"], session["native_session"])
        self.assertEqual(result["turn_count"], 3)

    def test_project_routes_round_trip_between_terminal_and_desktop(self):
        gui, port = self.controller()
        uri = urllib.parse.urlsplit(f"http://127.0.0.1:{port}")
        token = (self.state / "token").read_text().strip()

        def run(*arguments, cwd=None, success=True):
            result = subprocess.run([*CLI, *arguments], cwd=cwd or self.work, env=self.env,
                                    timeout=12, capture_output=True, text=True)
            self.assertEqual(result.returncode, 0 if success else 2, result.stderr)
            return result

        run("route", "set", "审阅", "--backend", "claude", "--model", "review-model", "--default")
        self.assertEqual(self.share(gui, "route.list")["default"], "审阅")
        self.share(gui, "route.set", name="编写", backend="claude", model="write-model",
                   profile="official", make_default=False)
        self.assertEqual(json.loads(run("route", "list", "--json").stdout)["routes"][1]["name"], "编写")
        self.assertEqual(self.share(gui, "route.resolve", name="编写")["route"]["model"], "write-model")
        overridden = self.share(gui, "route.resolve", backend="codex")["route"]
        self.assertEqual((overridden["backend"], overridden["model"]), ("codex", None))
        other = self.root / "另一项目"
        other.mkdir()
        self.assertEqual(json.loads(run("route", "list", "--json", cwd=other).stdout)["routes"], [])

        def turn(*arguments):
            cli = self.terminal("project turn", *arguments)
            output, status = cli.communicate(timeout=12)
            self.assertEqual(cli.returncode, 0, status.decode())
            return output.decode(), status.decode()

        _, status = turn()
        original_id = re.search(r"oxs_[0-9a-f]{16}", status)[0]
        path = f"/v1/sessions/{original_id}"
        session = json.loads(self.project_request(uri, token, "GET", path)[1])["session"]
        self.assertEqual(session["model"], "review-model")
        self.share(gui, "route.set", name="审阅", backend="claude", model="updated-model",
                   profile="official", make_default=True)
        _, overrides = turn("--route", "编写", "--model", "one-time-model")
        override_id = re.search(r"oxs_[0-9a-f]{16}", overrides)[0]
        override = json.loads(self.project_request(uri, token, "GET", f"/v1/sessions/{override_id}")[1])["session"]
        self.assertEqual(override["model"], "one-time-model")
        output, _ = turn("--resume", original_id)
        self.assertIn("--resume", output)
        resumed = json.loads(self.project_request(uri, token, "GET", path)[1])["session"]
        self.assertEqual(resumed["native_session"], session["native_session"])
        self.assertEqual(resumed["model"], "review-model")

        self.stop(gui)
        self.assertEqual(json.loads(run("route", "list", "--json").stdout)["default"], "审阅")
        run("route", "remove", "审阅")
        self.assertEqual(json.loads(run("route", "list", "--json").stdout)["default"], "")
        self.assertIn("未找到", run("route", "remove", "审阅", success=False).stderr)

    def run_route_cli(self, *arguments, input=""):
        return subprocess.run([*CLI, *arguments], cwd=self.work, env=self.env, input=input,
                              timeout=12, capture_output=True, text=True)

    def assert_route_json_error(self, result, status, code):
        self.assertEqual((result.returncode, result.stdout), (2, ""), result)
        error = json.loads(result.stderr)
        self.assertEqual((error["ok"], error["status"], error["code"]), (False, status, code))
        return error["error"]

    @unittest.skipUnless(os.name == "posix", "POSIX symbolic links")
    def test_project_route_link_is_readable_and_never_replaced_by_failed_save(self):
        self.controller()
        path = self.state / "project-routes.json"
        fresh = self.run_route_cli("route", "list", "--json")
        self.assertEqual(fresh.returncode, 0, fresh.stderr)
        self.assertEqual(json.loads(fresh.stdout), {"routes": [], "default": ""})
        self.assertFalse(path.exists())

        seed = self.run_route_cli("route", "set", "review", "-b", "claude", "--default")
        self.assertEqual(seed.returncode, 0, seed.stderr)
        original = path.read_bytes()
        exterior = self.root / "external-config"
        exterior.mkdir()
        target = exterior / path.name
        path.rename(target)
        link = os.path.relpath(target, path.parent)
        path.symlink_to(link)
        good = self.run_route_cli("route", "list", "--json")
        self.assertEqual(good.returncode, 0, good.stderr)
        self.assertEqual(json.loads(good.stdout)["default"], "review")
        add = ("route", "set", "fallback", "-b", "claude", "--json")

        missing = exterior.with_name("external-unavailable")
        exterior.rename(missing)
        for args in (("route", "list", "--json"), add):
            self.assert_route_json_error(self.run_route_cli(*args), 503, "route_storage_target_missing")
        self.assertEqual(os.readlink(path), link)
        self.assertEqual((missing / path.name).read_bytes(), original)
        missing.rename(exterior)

        if os.geteuid() != 0:
            exterior.chmod(0o000)
            try:
                for args in (("route", "list", "--json"), add):
                    self.assert_route_json_error(self.run_route_cli(*args), 503, "route_storage_permission_denied")
            finally:
                exterior.chmod(0o700)
        self.assertEqual(self.run_route_cli("route", "list", "--json").stdout, good.stdout)
        for args in (add, ("route", "remove", "review", "--json")):
            self.assert_route_json_error(self.run_route_cli(*args), 409, "route_storage_linked")
        self.assertEqual(os.readlink(path), link)
        self.assertEqual(target.read_bytes(), original)
        self.assertEqual(list(self.state.glob(".routes-*")), [])

    def test_project_route_duplicate_default_is_diagnosed_without_rewriting_the_file(self):
        self.controller()
        for name in ("first", "second"):
            args = ("--default",) if name == "first" else ()
            result = self.run_route_cli("route", "set", name, "-b", "claude", "--model", name + "-model", *args)
            self.assertEqual(result.returncode, 0, result.stderr)
        path = self.state / "project-routes.json"
        original = path.read_bytes()
        self.assertIn(b'"default": "first"', original)
        for keys in (b'"default": "first", "default": "second"', b'"default": "second", "default": "first"'):
            with self.subTest(keys=keys):
                malformed = original.replace(b'"default": "first"', keys, 1)
                path.write_bytes(malformed)
                for args in (("route", "list", "--json"), ("route", "set", "third", "-b", "claude", "--json")):
                    message = self.assert_route_json_error(self.run_route_cli(*args), 409, "route_config_duplicate_key")
                    self.assertIn('重复字段 "default"', message)
                doctor = self.run_route_cli("doctor")
                self.assertEqual(doctor.returncode, 2, doctor.stderr)
                self.assertIn(str(path), doctor.stderr)
                self.assertIn("route_config_duplicate_key", doctor.stderr)
                blocked = self.run_route_cli("chat", input="check defaults")
                self.assertEqual((blocked.returncode, blocked.stdout), (2, ""), blocked.stderr)
                self.assertIn('重复字段 "default"', blocked.stderr)
                self.assertEqual(path.read_bytes(), malformed)

        path.write_bytes(original)
        saved = self.run_route_cli("route", "set", "third", "-b", "claude", "--json")
        self.assertEqual(saved.returncode, 0, saved.stderr)
        self.assertEqual(json.loads(saved.stdout)["default"], "first")
        self.assertEqual([row["name"] for row in json.loads(saved.stdout)["routes"]], ["first", "second", "third"])
        self.assertEqual(path.read_bytes().count(b'"default"'), 1)
        resumed = self.run_route_cli("chat", input="check repaired route")
        self.assertEqual(resumed.returncode, 0, resumed.stderr)
        self.assertIn("项目路由 first · claude · first-model", resumed.stderr)

    def test_named_provider_route_reuses_configuration_after_default_changes(self):
        directory = Path(self.env["XDG_CONFIG_HOME"]) / "orionekox" / "harness-profiles" / "claude"
        directory.mkdir(parents=True)
        origin = directory / "review.json"
        origin.write_text('{"fixture":"review-provider"}', encoding="utf-8")
        (directory / "writing.json").write_text('{"fixture":"writing-provider"}', encoding="utf-8")
        gui, port = self.controller()
        profiles = self.share(gui, "route.profiles", backend="claude")["profiles"]
        self.assertEqual([(p["id"], p["source"]) for p in profiles],
                         [("official", "native-default"), ("review", "claude-settings"), ("writing", "claude-settings")])
        self.share(gui, "route.set", name="审阅", backend="claude", model="sample-model",
                   profile="review", make_default=True)

        def send(*args, expected=0):
            process = self.terminal("Provider turn", *args)
            output, status = process.communicate(timeout=12)
            self.assertEqual(process.returncode, expected, status.decode())
            return output.decode(), status.decode()

        text, status = send()
        self.assertIn("--session-id review-provider", text)
        session = re.search(r"oxs_[0-9a-f]{16}", status)[0]
        context = urllib.parse.urlsplit(f"http://127.0.0.1:{port}")
        token = (self.state / "token").read_text().strip()
        api = f"/v1/sessions/{session}"
        _, reply = self.project_request(context, token, "GET", api)
        initial = json.loads(reply)["session"]
        self.assertEqual(initial["provider_profile"], "review")
        normal = self.state / "sessions.json"
        separate = self.state / "provider-sessions.json"
        self.assertNotIn(session, normal.read_text())
        self.assertIn(session, separate.read_text())
        self.share(gui, "route.set", name="审阅", backend="claude", model="new-model",
                   profile="writing", make_default=True)
        self.assertIn("--session-id writing-provider", send()[0])

        self.stop(gui)
        gui, new_port = self.controller()
        context = urllib.parse.urlsplit(f"http://127.0.0.1:{new_port}")
        self.assertIn("--resume review-provider", send("--resume", session)[0])
        _, reply = self.project_request(context, token, "GET", api)
        continued = json.loads(reply)["session"]
        self.assertEqual(continued["model"], "sample-model")
        self.assertEqual(continued["native_session"], initial["native_session"])

        origin.write_text('{"fixture":"changed-provider"}', encoding="utf-8")
        text, status = send("--resume", session, expected=2)
        self.assertIn("Provider 配置已更改", status)
        self.assertNotIn("changed-provider", text)
        _, reply = self.project_request(context, token, "GET", api)
        self.assertEqual(json.loads(reply)["session"]["turn_count"], continued["turn_count"])

    def test_opencode_conflicting_provider_does_not_create_a_session(self):
        place = Path(self.env["XDG_CONFIG_HOME"]) / "orionekox" / "harness-profiles" / "opencode"
        place.mkdir(parents=True)
        (place / "review.json").write_text(json.dumps({
            "providers": {"workspace": {"settings": {"baseURL": "http://127.0.0.1:9"}}},
        }))
        (self.work / "opencode.json").write_text(json.dumps({
            "providers": {"workspace": {"headers": {"X-Example": "fixture-header"}}},
        }))
        _, port = self.controller()
        endpoint = urllib.parse.urlsplit(f"http://127.0.0.1:{port}")
        token = (self.state / "token").read_text().strip()
        status, response = self.project_request(endpoint, token, "POST", "/v1/sessions", {
            "harness": "opencode", "provider_profile": "review",
        })
        self.assertEqual(status, 409)
        decoded = json.loads(response)
        self.assertEqual(decoded["code"], "profile_unavailable")
        self.assertNotIn("fixture-header", decoded["error"])
        self.assertFalse((self.state / "provider-sessions.json").exists())

    def test_simultaneous_controllers_share_one_project_port(self):
        with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
            left, right = [future.result() for future in [pool.submit(self.controller) for _ in range(2)]]
        self.assertEqual(left[1], right[1])
        self.stop(left[0])
        self.assertIsNone(right[0].poll())
        self.assertIsNone(self.share(right[0], "share_status")["endpoint"])

    def test_terminal_adds_paths_to_the_existing_gui_host(self):
        gui, port = self.controller({**self.env, "PATH": os.defpath})
        cli = self.terminal("resolve project backend", "--backend", "claude")
        answer, logs = cli.communicate(timeout=12)
        self.assertEqual(cli.returncode, 0, logs.decode())
        self.assertIn("--session-id", answer.decode())
        self.assertEqual(int((self.state / "local-port").read_text()), port)
        self.assertIsNone(gui.poll())

    def test_doctor_distinguishes_the_project_host_from_terminal_when_versions_differ(self):
        gui_bin = self.root / "gui-bin"
        gui_bin.mkdir()
        old = gui_bin / "claude"
        old.write_text((self.bin / "claude").read_text().replace("fixture 1.0.0", "fixture 0.8.0"))
        old.chmod(0o700)
        self.controller({**self.env, "PATH": str(gui_bin) + os.pathsep + os.defpath})
        result = subprocess.run([*CLI, "doctor"], cwd=self.work, env=self.env, text=True,
                                capture_output=True, timeout=15, check=True)
        self.assertRegex(result.stdout, r"项目 Host\s+.*0\.8\.0")
        self.assertRegex(result.stdout, r"当前终端\s+.*1\.0\.0")

    def test_managed_cli_runs_a_turn_when_path_does_not_have_it(self):
        installer = bridge.desktop_module("ox_backend_install")
        self.assertIsNotNone(installer)
        target = installer._target("claude")
        directory = Path(self.env["XDG_DATA_HOME"]) / "orionekox" / "desktop-harness" / "backends" / "claude"
        identifier = "1.0.0-0123456789ab"
        binary = directory / identifier / target.executable
        binary.parent.mkdir(parents=True)
        (self.bin / "claude").rename(binary)
        (directory / "active.json").write_text(json.dumps({
            "current": {"version": "1.0.0", "directory": identifier, "target": target.vendor, "sha256": "a" * 64},
            "previous": None,
        }))
        cli = self.terminal("use managed installation", "--backend", "claude")
        output, status = cli.communicate(timeout=12)
        self.assertEqual(cli.returncode, 0, status.decode())
        self.assertIn("--session-id", output.decode())

    def test_first_prompt_keeps_the_project_and_model_visible_in_a_short_pane(self):
        self.controller()
        tui = bridge.desktop_module("ox_tui")
        for cols, rows in [(32, 8), (32, 9), (32, 10), (32, 13), (32, 14),
                           (80, 8), (80, 9), (80, 10), (80, 24)]:
            with self.subTest(cols=cols, rows=rows):
                model = "fixture/team/harbor-review" if (cols, rows) == (32, 9) else "fixture/review"
                terminal = self.terminal_pty("-b", "claude", "--model", model,
                                             cols=cols, rows=rows, env={"NO_COLOR": "1"})
                terminal.expect("你 ❯ ")
                startup = tui.display_text(terminal.transcript[:terminal.cursor].decode())
                screen = startup.splitlines()
                self.assertLessEqual(len(screen), rows, startup)
                self.assertTrue(all(tui.columns(line) < cols for line in screen), startup)
                self.assertIn("项目对话", startup)
                self.assertIn(self.work.name, startup)
                self.assertIn("Claude Code", startup)
                self.assertIn(model, startup)
                self.assertIn("Provider official", startup)
                self.assertIn(":help", startup)
                self.assertNotRegex(terminal.transcript, rb"\x1b\[[0-9;]*m")
                terminal.send(":exit\r")
                self.assertEqual(terminal.wait(), 0)

    def test_pipeline_points_to_the_public_backend_flag(self):
        self.controller()
        fail = self.terminal("Choose a backend first")
        out, status = fail.communicate(timeout=8)
        self.assertEqual(fail.returncode, 2, status.decode())
        self.assertEqual(out, b"")
        self.assertIn("ox chat --backend", status.decode())
        self.assertNotIn(b"--harness", status)
        success = self.terminal("Use the public flag", "--backend", "claude")
        out, status = success.communicate(timeout=8)
        self.assertEqual(success.returncode, 0, status.decode())
        self.assertEqual(out.decode(), "工程 文件 --session-id\n")

    def test_redirected_stdout_contains_only_the_reply_from_a_terminal(self):
        self.controller()
        editor = self.executable("fixture-editor", """
from pathlib import Path
import sys
print("editor is attached to the terminal", flush=True)
Path(sys.argv[1]).write_text("edited input")
""")
        output = self.root / "reply.txt"
        launcher = ("/bin/sh", "-c", 'exec "$@" > "$OX_FIXTURE_REPLY"', "ox", *CLI, "chat")
        terminal = self.terminal_pty("--backend", "claude", command=launcher,
                                     env={"NO_COLOR": "1", "VISUAL": str(editor), "OX_FIXTURE_REPLY": str(output)})
        terminal.expect("模型 › ")
        terminal.send("2\r")
        terminal.expect("发送 › ")
        terminal.send(":edit\r")
        terminal.expect("editor is attached to the terminal")
        terminal.expect("输入 send 发送")
        terminal.send("send\r")
        terminal.expect("发送 › ")
        terminal.send(":exit\r")
        self.assertEqual(terminal.wait(), 0)
        self.assertEqual(output.read_text(), "工程 文件 --session-id\n")
        with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db:
            self.assertEqual(db.execute("SELECT text FROM history").fetchall(), [("edited input",)])

    def test_direct_command_whitespace_does_not_change_literal_message_text(self):
        self.controller()
        terminal = self.terminal_pty("--backend", "claude", "--model", "fixture/review")
        terminal.expect("你 ❯ ")
        terminal.send(":help  \r")
        terminal.expect("输入帮助")
        terminal.expect("你 ❯ ")
        terminal.send(":context  \r")
        terminal.expect("当前会话")
        terminal.expect("你 ❯ ")
        with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db:
            self.assertEqual(db.execute("SELECT text FROM history").fetchall(), [])
        if b"\x1b[?2004h" in terminal.transcript:
            terminal.send("\x1b[200~:help  \x1b[201~\r")
        else:
            terminal.send(":multi\r")
            terminal.expect("… ")
            terminal.send(":help  \r:send\r")
        terminal.expect("工程 文件 --session-id")
        terminal.expect("你 ❯ ")
        terminal.send(":exit\r")
        self.assertEqual(terminal.wait(), 0)
        with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db:
            self.assertEqual(db.execute("SELECT text FROM history").fetchall(), [(":help  ",)])

    def test_mascot_fits_a_new_utf8_terminal_and_can_be_hidden(self):
        self.controller()
        tui = bridge.desktop_module("ox_tui")
        cases = [
            (80, 24, {}, True),
            (80, 24, {"NO_COLOR": "1"}, True),
            (64, 18, {}, True),
            (32, 8, {}, False),
            (80, 17, {}, False),
            (80, 24, {"TERM": "dumb"}, False),
            (80, 24, {"OX_NO_MASCOT": "1"}, False),
        ]
        expected = [row for row in tui._MASCOT_FRAME if row.strip()]
        for cols, rows, env, visible in cases:
            with self.subTest(cols=cols, rows=rows, env=env):
                plain = env.get("TERM") == "dumb"
                terminal = self.terminal_pty("-b", "claude", "--model", "fixture/review", cols=cols, rows=rows,
                                             env={"OX_NO_MASCOT": "0", **env})
                terminal.expect("发送 › " if plain else "你 ❯ ")
                startup = tui.display_text(terminal.transcript[:terminal.cursor].decode())
                screen = startup.splitlines()
                art = [line[-16:] for line in screen if re.search(r"[\u2801-\u28ff]", line)]
                self.assertEqual(art, expected if visible else [], startup)
                self.assertLessEqual(len(screen), rows, startup)
                self.assertTrue(all(tui.columns(line) < cols for line in screen), startup)
                if not plain:
                    self.assertIn(self.work.name, startup)
                    self.assertIn("fixture/review", startup)
                if "NO_COLOR" in env:
                    self.assertNotRegex(terminal.transcript, rb"\x1b\[[0-9;]*m")
                terminal.send(":exit\r")
                self.assertEqual(terminal.wait(), 0)

    def test_mascot_is_only_on_the_interactive_new_session_screen(self):
        self.controller()
        braille = r"[\u2801-\u28ff]"
        piped = self.terminal("Create a session", "-b", "claude", "--model", "fixture/review")
        answer, status = piped.communicate(timeout=12)
        self.assertEqual(piped.returncode, 0, status.decode())
        self.assertEqual(answer.decode(), "工程 文件 --session-id\n")
        self.assertNotRegex(status.decode(), braille)
        sid = re.search(r"oxs_[0-9a-f]{16}", status.decode())[0]

        resumed = self.terminal_pty("--resume", sid, cols=80, rows=24, env={"OX_NO_MASCOT": "0"})
        resumed.expect(sid)
        resumed.expect("你 ❯ ")
        self.assertNotRegex(resumed.transcript.decode(), braille)
        resumed.send(":exit\r")
        self.assertEqual(resumed.wait(), 0)

        legacy = self.terminal_pty("-b", "claude", "--model", "fixture/review", cols=80, rows=24,
                                  env={"PYTHONIOENCODING": "gb18030", "OX_NO_MASCOT": "0"},
                                  command=(sys.executable, "-s", str(ROOT / "ox-cli.py"), "chat"))
        legacy.expect("fixture/review")
        legacy.expect(":help")
        startup = legacy.transcript[:legacy.cursor].decode("gb18030")
        self.assertIn("项目对话", startup)
        self.assertNotRegex(startup, braille)
        legacy.send(":exit\r")
        self.assertEqual(legacy.wait(), 0)

    def test_cat_plays_once_and_keeps_the_same_session_and_history(self):
        _, port = self.controller()
        tui = bridge.desktop_module("ox_tui")
        terminal = self.terminal_pty("-b", "claude", "--model", "fixture/review",
                                     cols=80, rows=24, env={"NO_COLOR": "1", "OX_NO_MASCOT": "0",
                                                           "OX_REDUCE_MOTION": "0"})
        terminal.expect("你 ❯ ")
        terminal.send("first message\r")
        sid = terminal.expect(r"oxs_[0-9a-f]{16}")
        terminal.expect("工程 文件 --session-id")
        terminal.expect("你 ❯ ")
        terminal.send(":help\r")
        terminal.expect(r":cat +查看扣尾")
        terminal.expect("你 ❯ ")
        start = terminal.cursor
        terminal.send(":cat\r")
        terminal.expect("扣尾 · Ctrl\\+C 停止")
        for index, _ in tui._MASCOT_PLAYBACK:
            frame = "".join("  " + line + "\r\n" for line in tui._MASCOT_FRAMES[index])
            terminal.expect(re.escape(frame))
        terminal.expect("你 ❯ ")
        played = terminal.transcript[start:terminal.cursor]
        self.assertEqual(played.count(b"\x1b[6A"), len(tui._MASCOT_PLAYBACK) - 1)
        self.assertNotRegex(played, rb"\x1b\[[0-9;]*m|\x1b\[\?1049[hl]")

        terminal.send(":context\r")
        terminal.expect(sid)
        terminal.expect("你 ❯ ")
        if b"\x1b[?2004h" in terminal.transcript:
            terminal.send("\x1b[200~:cat\x1b[201~\r")
        else:
            terminal.send(":multi\r")
            terminal.expect("… ")
            terminal.send(":cat\r:send\r")
        terminal.expect("工程 文件 --resume")
        terminal.expect("你 ❯ ")
        terminal.send(":exit\r")
        self.assertEqual(terminal.wait(), 0)
        token = (self.state / "token").read_text().strip()
        endpoint = urllib.parse.urlsplit(f"http://127.0.0.1:{port}")
        status, response = self.project_request(endpoint, token, "GET", f"/v1/sessions/{sid}/continuations?after=0")
        self.assertEqual(status, 200, response)
        prompts = [turn["user_text"] for turn in json.loads(response)["continuations"]]
        self.assertEqual(prompts, ["first message", ":cat"])
        with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db:
            self.assertEqual(db.execute("SELECT text FROM history ORDER BY id").fetchall(),
                             [("first message",), (":cat",)])

    def test_cat_restores_the_terminal_after_interrupt_type_ahead_and_resize(self):
        import fcntl
        import termios

        self.controller()
        tui = bridge.desktop_module("ox_tui")
        terminal = self.terminal_pty("-b", "claude", "--model", "fixture/review", cols=80, rows=24,
                                     env={"OX_NO_MASCOT": "0", "OX_REDUCE_MOTION": "0"})
        terminal.expect("你 ❯ ")
        original = termios.tcgetattr(terminal.master)
        interrupters = ("\x03", "延", None)
        for cancel in interrupters:
            with self.subTest(cancel=cancel):
                terminal.send(":cat\r")
                terminal.expect(re.escape(tui._MASCOT_FRAME[-1] + "\r\n"))
                start = terminal.cursor
                if cancel is None:
                    fcntl.ioctl(terminal.master, termios.TIOCSWINSZ, struct.pack("HHHH", 8, 32, 0, 0))
                else:
                    terminal.send(cancel)
                terminal.expect("你 ❯ ")
                self.assertNotIn(b"\x1b[6A", terminal.transcript[start:terminal.cursor])
                self.assertEqual(termios.tcgetattr(terminal.master), original)
                if cancel == "延":
                    terminal.send("续\r")
                    terminal.expect("工程 文件 --session-id")
                    terminal.expect("你 ❯ ")
        terminal.send(":exit\r")
        self.assertEqual(terminal.wait(), 0)
        with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db:
            self.assertEqual(db.execute("SELECT text FROM history").fetchall(), [("延续",)])

    def test_cat_has_a_single_frame_or_text_when_motion_cannot_play(self):
        self.controller()
        tui = bridge.desktop_module("ox_tui")
        cases = [
            (80, 24, {"OX_REDUCE_MOTION": "1", "NO_COLOR": "1"}, True),
            (32, 8, {}, True),
            (32, 24, {}, True),
            (80, 7, {}, False),
            (80, 24, {"TERM": "dumb"}, False),
            (80, 24, {"OX_NO_MASCOT": "1"}, False),
        ]
        for cols, rows, env, still in cases:
            with self.subTest(cols=cols, rows=rows, env=env):
                prompt = "发送 › " if env.get("TERM") == "dumb" else "你 ❯ "
                terminal = self.terminal_pty("-b", "claude", "--model", "fixture/review",
                                             cols=cols, rows=rows,
                                             env={"OX_NO_MASCOT": "0", "OX_REDUCE_MOTION": "0", **env})
                terminal.expect(prompt)
                start = terminal.cursor
                terminal.send(":cat\r")
                terminal.expect("扣尾" if still else "扣尾，Ox 的奶牛猫。")
                terminal.expect(prompt)
                preview = terminal.transcript[start:terminal.cursor]
                shape = [line[-16:] for line in tui.display_text(preview.decode()).splitlines()
                         if re.search(r"[\u2801-\u28ff]", line)]
                self.assertEqual(shape, [row for row in tui._MASCOT_FRAME if row.strip()] if still else [])
                self.assertNotIn(b"\x1b[6A", preview)
                if "NO_COLOR" in env:
                    self.assertNotRegex(preview, rb"\x1b\[[0-9;]*m")
                terminal.send(":exit\r")
                self.assertEqual(terminal.wait(), 0)

    def test_terminal_presentation_streams_safely_and_retains_command_history(self):
        self.executable("claude", DISPLAY_FIXTURE)
        editor = self.executable("draft-editor", """
from pathlib import Path
import sys
file = Path(sys.argv[1])
assert file.read_text() == "首行草稿\\n次行草稿"
file.write_text("编辑后的草稿")
""")
        pause = self.work / "pause-turn"
        pause.touch()
        self.addCleanup(pause.unlink, missing_ok=True)
        tool = self.work / "pause-tool"
        tool.touch()
        self.addCleanup(tool.unlink, missing_ok=True)
        terminal = self.terminal_pty("--backend", "claude", "--model", "fixture-model", env={"VISUAL": str(editor)})
        terminal.expect("项目对话")
        terminal.expect("工程 文件")
        terminal.expect("fixture-model")
        terminal.expect("official")
        terminal.expect("新会话")
        terminal.expect("你 ❯ ")
        terminal.send(":he\t\r")
        terminal.expect("输入帮助")
        terminal.expect("补全命令和历史编号")
        terminal.expect("你 ❯ ")
        terminal.send(":multi\r")
        terminal.expect("多行草稿")
        terminal.expect("… ")
        terminal.send("首行草稿\r次行草稿\r:send\r")
        sid = terminal.expect(r"oxs_[0-9a-f]{16}")
        terminal.expect(r"观看码 [A-Z2-7]{12}")
        terminal.expect("执行工具  Read")
        self.assertNotIn("工具完成", terminal.transcript.decode())
        tool.unlink()
        terminal.expect("工具完成  Read")
        terminal.expect("已读取工程配置。")
        self.assertNotIn("中文路径", terminal.transcript.decode())
        pause.unlink()
        terminal.expect("中文路径可以在窄屏查看。")
        terminal.expect("你 ❯ ")
        terminal.send(":history\r")
        terminal.expect("输入历史")
        terminal.expect(r"首行草稿  ·  2 行")
        terminal.expect("你 ❯ ")
        terminal.send("\x1b[A\r")
        terminal.expect("工具完成  Read")
        terminal.expect("你 ❯ ")
        terminal.send(":edit 1\r")
        terminal.expect("输入 send 发送")
        terminal.send("send\r")
        terminal.expect("工具完成  Read")
        terminal.expect("你 ❯ ")
        terminal.send(":exit\r")
        self.assertEqual(terminal.wait(), 0)
        with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db:
            prompts = db.execute("SELECT text FROM history ORDER BY id").fetchall()
        self.assertEqual(prompts, [("首行草稿\n次行草稿",), ("首行草稿\n次行草稿",), ("编辑后的草稿",)])
        self.assertIn(b"\x1b[38;2;", terminal.transcript)
        self.assertNotIn(b"\x1b[31m", terminal.transcript)
        self.assertNotIn(b"fixture-payload", terminal.transcript)
        self.assertEqual(terminal.transcript.count(sid.encode()), 1)

    def test_terminal_keeps_the_tool_row_while_streaming_the_same_line(self):
        import fcntl
        import termios

        self.executable("claude", r"""
import json
from pathlib import Path
import sys
import time

sid = sys.argv[sys.argv.index('--session-id') + 1]

def send(**event):
    print(json.dumps({**event, 'session_id': sid}), flush=True)

def delta(text):
    send(type='stream_event', event={'type': 'content_block_delta',
         'delta': {'type': 'text_delta', 'text': text}})

def until(name):
    deadline = time.monotonic() + 5
    while not Path(name).exists() and time.monotonic() < deadline:
        time.sleep(.01)
    assert Path(name).is_file()

send(type='system', subtype='init')
delta('开头：')
send(type='assistant', message={'content': [{'type': 'tool_use', 'id': 'read', 'name': 'Read'}]})
until('append')
delta('甲')
delta('乙')
until('newline')
delta('\n下一行')
until('resized')
delta('尾段')
send(type='user', message={'content': [{'type': 'tool_result', 'tool_use_id': 'read'}]})
send(type='result', result='开头：甲乙\n下一行尾段', is_error=False)
""")
        terminal = self.terminal_pty("--backend", "claude", "--model", "fixture",
                                     cols=32, rows=8, env={"NO_COLOR": "1"})
        terminal.expect("你 ❯ ")
        terminal.send("Stream one reply\r")
        terminal.expect("开头：")
        terminal.expect("执行工具  Read")
        start = terminal.cursor
        (self.work / "append").touch()
        terminal.expect("乙")
        appended = terminal.transcript[start:terminal.cursor]
        self.assertIn("甲乙".encode(), appended)
        self.assertNotIn(b"\x1b[2K", appended)
        self.assertNotIn(b"\x1bD", appended)

        start = terminal.cursor
        (self.work / "newline").touch()
        terminal.expect("下一行")
        terminal.expect("执行工具  Read")
        self.assertIn(b"\x1b[2K", terminal.transcript[start:terminal.cursor])

        start = terminal.cursor
        fcntl.ioctl(terminal.master, termios.TIOCSWINSZ, struct.pack("HHHH", 7, 28, 0, 0))
        (self.work / "resized").touch()
        terminal.expect("尾段")
        self.assertIn(b"\x1b[2K", terminal.transcript[start:terminal.cursor])
        terminal.expect("工具完成  Read")
        terminal.expect("你 ❯ ")
        terminal.send(":exit\r")
        self.assertEqual(terminal.wait(), 0)

    def test_terminal_history_pages_and_search_reach_older_lines_without_sending(self):
        for width, prompt in [(82, "你 ❯ "), (22, "发送 › ")]:
            with self.subTest(columns=width):
                term = self.terminal_pty("--backend", "claude", "--model", "fixture-model",
                                         cols=width, env={"NO_COLOR": "1"})
                term.expect(prompt)
                saved = [(i, f"hour-{i}\nmeeting-{i:02d}") for i in range(1, 22)]
                with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db, db:
                    db.executemany("INSERT OR REPLACE INTO history (id, text) VALUES (?, ?)", saved)
                term.send(":history\r")
                term.expect("输入历史 · 1/3")
                term.expect(r"21 +hour-21")
                term.expect(":history 2")
                term.expect(prompt)
                term.send(":history 3\r")
                term.expect("输入历史 · 3/3")
                term.expect(r"1 +hour-1")
                term.expect(prompt)
                term.send(":history 2 MEETING\r")
                term.expect("输入历史 · 2/3")
                term.expect(r"2 +meeting-02")
                term.expect(":history 3 MEETING")
                term.expect(prompt)
                term.send(":history 4\r")
                term.expect("页码范围 1–3")
                term.expect(prompt)
                term.send(":history 未收录\r")
                term.expect("没有匹配的输入")
                term.expect(prompt)
                term.send(":exit\r")
                self.assertEqual(term.wait(), 0)
                with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db:
                    self.assertEqual(db.execute("SELECT id, text FROM history ORDER BY id").fetchall(), saved)
                sessions = self.state / "sessions.json"
                self.assertEqual(json.loads(sessions.read_text())["sessions"] if sessions.exists() else [], [])

    def test_long_editor_input_is_saved_and_reopened_after_exit(self):
        original = "长" * 2731 + "\n\n核对 Édit  \t"
        seed = self.work / "editor-seed"
        seed.write_bytes(original.encode())
        editor = self.executable("recall-history", """
from pathlib import Path
import sys

draft = Path(sys.argv[1])
seed = Path("editor-seed")
if seed.exists():
    draft.write_bytes(seed.read_bytes())
    seed.unlink()
else:
    Path("editor-capture").write_bytes(draft.read_bytes())
""")
        env = {"NO_COLOR": "1", "VISUAL": str(editor), "OX_NO_MASCOT": "1"}
        terminal = self.terminal_pty("--backend", "claude", "--model", "fixture-model", env=env)
        terminal.expect("你 ❯ ")
        terminal.send(":edit\r")
        terminal.expect("输入 send 发送")
        terminal.send("send\r")
        terminal.expect("长输入已写入历史")
        sid = terminal.expect(r"oxs_[0-9a-f]{16}")
        terminal.expect("工程 文件 --session-id")
        terminal.expect("你 ❯ ")
        terminal.send(":exit\r")
        self.assertEqual(terminal.wait(), 0)
        with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db:
            self.assertEqual(db.execute("SELECT id, text FROM history").fetchall(), [(1, original)])

        reopened = self.terminal_pty("--resume", sid, cols=50, env=env)
        reopened.expect("你 ❯ ")
        reopened.send(":history édit\r")
        reopened.expect("核对 Édit")
        reopened.expect("你 ❯ ")
        reopened.send(":edit 1\r")
        reopened.expect("输入 send 发送")
        self.assertEqual((self.work / "editor-capture").read_bytes(), original.encode())
        reopened.send("\r")
        reopened.expect("你 ❯ ")
        reopened.send(":exit\r")
        self.assertEqual(reopened.wait(), 0)
        session, = json.loads((self.state / "sessions.json").read_text())["sessions"]
        self.assertEqual((session["id"], session["turn_count"]), (sid, 1))

    def test_oversized_editor_draft_reports_limit_and_reopens_without_sending(self):
        exact = '"' * ((bridge.Continuations.text_limit - 2) // 2)
        self.assertEqual(bridge.Continuations.wire_size(exact), bridge.Continuations.text_limit)
        bridge.validate_terminal_prompt_size(exact, sync=True)
        bridge.validate_terminal_prompt_size("x" * bridge.MAX_TEXT)
        with self.assertRaisesRegex(ValueError, "1,000,000"):
            bridge.validate_terminal_prompt_size("x" * (bridge.MAX_TEXT + 1), sync=True)
        original = exact + '"'
        self.assertLess(len(original.encode()), bridge.Continuations.text_limit)
        (self.work / "editor-seed").write_bytes(original.encode())
        editor = self.executable("limit-editor", """
from pathlib import Path
import sys

draft = Path(sys.argv[1])
seed = Path("editor-seed")
if seed.exists():
    draft.write_bytes(seed.read_bytes())
    seed.unlink()
else:
    Path("editor-capture").write_bytes(draft.read_bytes())
Path("editor-path").write_text(str(draft))
""")
        terminal = self.terminal_pty("--backend", "claude", "--model", "fixture-model",
                                     env={"NO_COLOR": "1", "VISUAL": str(editor), "OX_NO_MASCOT": "1"})
        terminal.expect("你 ❯ ")
        terminal.send(":edit\r")
        terminal.expect("输入 send 发送")
        terminal.send("send\r")
        terminal.expect("消息超过 512 KiB")
        terminal.expect("已保留草稿")
        terminal.expect("你 ❯ ")
        path = Path((self.work / "editor-path").read_text())
        self.assertEqual(path.read_bytes(), original.encode())
        self.assertFalse((self.state / "sessions.json").exists())
        with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db:
            self.assertEqual(db.execute("SELECT COUNT(*) FROM history").fetchone()[0], 0)
        terminal.send(":edit\r")
        terminal.expect("输入 send 发送")
        self.assertEqual((self.work / "editor-capture").read_bytes(), original.encode())
        terminal.send("\r")
        terminal.expect("你 ❯ ")
        self.assertFalse(path.exists())
        terminal.send(":exit\r")
        self.assertEqual(terminal.wait(), 0)

    def test_cancelled_multiline_command_is_absent_from_plain_and_styled_recall(self):
        for width, term_type, prompt in [(82, "xterm-256color", "你 ❯ "), (22, "xterm-256color", "发送 › "),
                                         (82, "dumb", "发送 › ")]:
            with self.subTest(columns=width, terminal=term_type):
                term = self.terminal_pty("--backend", "claude", "--model", "fixture-model",
                                         cols=width, env={"TERM": term_type, "NO_COLOR": "1"})
                term.expect(prompt)
                term.send("retained-input\r")
                term.expect("工程 文件 --session-id")
                term.expect(prompt)
                term.send(":multi\r")
                term.expect(":cancel 放弃")
                term.send("unused-text\r:cancel\r")
                term.expect(prompt)
                term.send("\x10\r")
                term.expect("工程 文件 --resume")
                term.expect(prompt)
                term.send(":exit\r")
                self.assertEqual(term.wait(), 0)
                with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db:
                    saved = db.execute("SELECT text FROM history ORDER BY id DESC LIMIT 2").fetchall()
                    self.assertEqual(saved, [("retained-input",), ("retained-input",)])
                sessions = json.loads((self.state / "sessions.json").read_text())["sessions"]
                self.assertEqual(sessions[-1]["turn_count"], 2)

    @unittest.skipUnless(shutil.which("tmux"), "uses tmux to inspect the visible viewport")
    def test_five_line_terminal_keeps_multiline_controls_in_view(self):
        sock = self.root / "tmux.sock"
        target = "draft:0.0"
        env = {**self.env, "TERM": "xterm-256color", "NO_COLOR": "1", "LC_ALL": "C.UTF-8"}
        def tmux(*args, check=True):
            return subprocess.run(["tmux", "-u", "-S", str(sock), "-f", os.devnull, *args],
                                  input="", capture_output=True, text=True, env=env, check=check,
                                  cwd=self.work, timeout=4).stdout

        def visible(*words):
            deadline = time.monotonic() + 6
            while time.monotonic() < deadline:
                pane = tmux("capture-pane", "-p", "-t", target)
                if all(word in pane for word in words):
                    return pane
                time.sleep(.05)
            self.fail(f"missing {words!r} in visible pane {pane!r}")

        def resize(width):
            tmux("resize-window", "-t", "draft", "-x", str(width), "-y", "5")
            tty = tmux("display-message", "-p", "-t", target, "#{pane_tty}").strip()
            fd = os.open(tty, os.O_RDONLY | os.O_NOCTTY)
            try:
                deadline = time.monotonic() + 3
                while os.get_terminal_size(fd) != (width, 5) and time.monotonic() < deadline:
                    time.sleep(.02)
                self.assertEqual(os.get_terminal_size(fd), (width, 5))
            finally:
                os.close(fd)

        def type_line(text):
            tmux("send-keys", "-t", target, "-l", text)
            tmux("send-keys", "-t", target, "Enter")

        command = shlex.join([*CLI, "chat", "--backend", "claude", "--model", "fixture-model"])
        self.addCleanup(lambda: tmux("kill-server", check=False))
        tmux("new-session", "-d", "-s", "draft", "-x", "82", "-y", "5", command)
        tmux("set-option", "status", "off")
        visible("你 ❯")
        type_line(":multi")
        visible("草稿 1", ":send", ":cancel")
        lines = [f"第{i}行" for i in range(1, 7)]
        for n, text in enumerate(lines, 2):
            type_line(text)
            visible(f"草稿 {n}", ":send", ":cancel")
        resize(32)
        tmux("send-keys", "-t", target, "-l", "tail")
        tmux("send-keys", "-t", target, "Home")
        tmux("send-keys", "-t", target, "-l", "中文")
        tmux("send-keys", "-t", target, "Enter")
        visible("草稿 8", ":send/:cancel")
        type_line(":send")
        visible("你 ❯")
        with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db:
            self.assertEqual(db.execute("SELECT text FROM history").fetchall(), [("\n".join([*lines, "中文tail"]),)])
        resize(22)
        type_line(":multi")
        visible(":send/:cancel", "1 ›")
        type_line("未发送")
        visible(":send/:cancel", "2 ›")
        type_line(":cancel")
        visible("你 ❯")
        type_line(":exit")
        with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db:
            self.assertEqual(db.execute("SELECT COUNT(*) FROM history").fetchone()[0], 1)

    def test_complete_history_number_and_retry_editor_confirmation(self):
        editor = self.executable("record-edit", """
from pathlib import Path
import sys
p = Path(sys.argv[1])
Path("edited-number").write_text(p.read_text(encoding="utf-8"), encoding="utf-8")
Path("open-draft").write_text(str(p), encoding="utf-8")
p.write_text("改过的第二条", encoding="utf-8")
""")
        term = self.terminal_pty("--backend", "claude", "--model", "fixture-model",
                                 env={"NO_COLOR": "1", "VISUAL": str(editor)})
        term.expect("你 ❯ ")
        with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db, db:
            db.executemany("INSERT INTO history (id, text) VALUES (?, ?)",
                           [(i, f"sample-{i}") for i in range(1, 21)])
        for confirm in ("", "send"):
            term.send(":edit 2\t\r")
            term.expect("输入 send 发送")
            self.assertEqual((self.work / "edited-number").read_text(), "sample-2")
            draft = Path((self.work / "open-draft").read_text())
            term.send("sned\r")
            term.expect("草稿已保留")
            self.assertEqual(draft.read_text(), "改过的第二条")
            with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db:
                self.assertEqual(db.execute("SELECT COUNT(*) FROM history").fetchone()[0], 20)
            term.send(confirm + "\r")
            if confirm:
                term.expect("工程 文件 --session-id")
            term.expect("你 ❯ ")
            self.assertFalse(draft.exists())
        term.send(":exit\r")
        self.assertEqual(term.wait(), 0)
        with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db:
            self.assertEqual(db.execute("SELECT id,text FROM history WHERE id=2 OR id>20 ORDER BY id").fetchall(),
                             [(2, "sample-2"), (21, "改过的第二条")])
        session, = json.loads((self.state / "sessions.json").read_text())["sessions"]
        self.assertEqual(session["turn_count"], 1)

    def test_failed_editor_can_reopen_and_discard_its_draft(self):
        editor = self.executable("recover-draft", """
from pathlib import Path
import sys

draft = Path(sys.argv[1])
path_log = Path("editor-draft-path")
if path_log.exists():
    assert draft == Path(path_log.read_text())
    assert draft.read_text() == "上次编辑未结束的草稿"
    draft.write_text("重新编辑后的草稿")
    path_log.unlink()
else:
    path_log.write_text(str(draft))
    draft.write_text("上次编辑未结束的草稿")
    raise SystemExit(23)
""")
        terminal = self.terminal_pty("--backend", "claude", "--model", "fixture-model", env={"VISUAL": str(editor)})
        terminal.expect("你 ❯ ")
        terminal.send("原有历史\r")
        terminal.expect("工程 文件 --session-id")
        terminal.expect("你 ❯ ")
        terminal.send(":edit 1\r")
        terminal.expect("编辑器退出码 23")
        terminal.expect("已保留草稿")
        terminal.expect("你 ❯ ")
        path = Path((self.work / "editor-draft-path").read_text())
        self.assertEqual(path.read_text(), "上次编辑未结束的草稿")
        with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db:
            self.assertEqual(db.execute("SELECT text FROM history ORDER BY id").fetchall(), [("原有历史",)])
        terminal.send(":history\r")
        terminal.expect("输入历史")
        terminal.expect("原有历史")
        terminal.expect("你 ❯ ")

        terminal.send(":edit\r")
        terminal.expect("输入 send 发送")
        terminal.send("send\r")
        terminal.expect("工程 文件 --resume")
        terminal.expect("你 ❯ ")
        self.assertFalse(path.exists())
        terminal.send(":edit 1\r")
        terminal.expect("已保留草稿")
        terminal.expect("你 ❯ ")
        path = Path((self.work / "editor-draft-path").read_text())
        terminal.send(":edit discard\r")
        terminal.expect("已放弃保留的草稿")
        terminal.expect("你 ❯ ")
        self.assertFalse(path.exists())
        terminal.send(":exit\r")
        self.assertEqual(terminal.wait(), 0)
        with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db:
            self.assertEqual(db.execute("SELECT text FROM history ORDER BY id").fetchall(),
                             [("原有历史",), ("重新编辑后的草稿",)])

    def test_editor_restores_verified_screen_and_preserves_queued_input(self):
        import termios

        editor = self.executable("screen-editor", """
from pathlib import Path
import tty

tty.setraw(0)
Path("editor-returned").touch()
print("fixture editor", flush=True)
raise SystemExit(23)
""")
        self.executable("tmux", """
import os
from pathlib import Path
import sys
import time

socket, _, _ = os.environ["TMUX"].rsplit(",", 2)
pane = os.environ["TMUX_PANE"]
assert sys.argv[1:-1] == ["-S", socket, "display-message", "-p", "-t", pane]
assert sys.stdin.read() == ""
initial = os.environ["FIXTURE_MODE"]
if Path("editor-returned").exists():
    Path("control-query-after-editor").touch()
    deadline = time.monotonic() + .2
    while not Path("finish-control-query").exists():
        assert time.monotonic() < deadline
        time.sleep(.003)
    mode = "1" if initial == "0" else "0"
else:
    mode = initial
terminal = os.readlink(f"/proc/{os.getppid()}/fd/0") if initial != "mismatch" else "/dev/pts/another"
print(pane, terminal, mode if initial != "mismatch" else "0", sep="\\t")
""")
        _, port = self.controller()
        uri = urllib.parse.urlsplit(f"http://127.0.0.1:{port}")
        token = (self.state / "token").read_text().strip()
        for initial, restore in (("0", "l"), ("1", "h"), ("mismatch", None)):
            with self.subTest(initial=initial):
                for name in ("editor-returned", "control-query-after-editor", "finish-control-query"):
                    (self.work / name).unlink(missing_ok=True)
                terminal = self.terminal_pty(
                    "--backend", "claude", "--model", "fixture-model",
                    env={"NO_COLOR": "1", "VISUAL": str(editor), "FIXTURE_MODE": initial,
                         "TMUX": f"{self.root / 'pane.sock'},314,0", "TMUX_PANE": "%7"},
                )
                terminal.expect("你 ❯ ")
                terminal.send(":edit\r")
                terminal.expect("fixture editor")
                if restore is not None:
                    deadline = time.monotonic() + 1
                    while not (self.work / "control-query-after-editor").exists():
                        self.assertLess(time.monotonic(), deadline)
                        time.sleep(.003)
                    terminal.send("A")
                    (self.work / "finish-control-query").touch()
                    terminal.expect(re.escape(f"\x1b[?1049{restore}"))
                else:
                    terminal.send("A")
                terminal.expect("编辑器退出码 23")
                terminal.expect("你 ❯ ")
                self.assertTrue(termios.tcgetattr(terminal.master)[3] & termios.ISIG)
                terminal.send("lpha\r")
                sid = terminal.expect(r"oxs_[0-9a-f]{16}")
                terminal.expect("工程 文件 --session-id")
                terminal.expect("你 ❯ ")
                terminal.send(":exit\r")
                self.assertEqual(terminal.wait(), 0)
                status, result = self.project_request(uri, token, "GET", f"/v1/sessions/{sid}/continuations?after=0")
                self.assertEqual(status, 200, result)
                self.assertEqual([row["user_text"] for row in json.loads(result)["continuations"]], ["Alpha"])
                self.assertNotIn(b"\x1b[?1049$p", terminal.transcript)
                if restore is None:
                    self.assertNotIn(b"\x1b[?1049h", terminal.transcript)
                    self.assertNotIn(b"\x1b[?1049l", terminal.transcript)

    def test_model_menu_back_eof_and_default_have_distinct_actions(self):
        term = self.terminal_pty(env={"NO_COLOR": "1"})
        term.expect("后端 ❯ ")
        term.send("claude\r")
        term.expect(":back 返回后端")
        term.expect("Ctrl\\+D 退出")
        term.expect("模型 ❯ ")
        term.send(":back\r")
        term.expect("后端 ❯ ")
        term.send("claude\r")
        term.expect("模型 ❯ ")
        term.send("\x04")
        self.assertEqual(term.wait(), 0)
        self.assertNotIn("你 ❯ ".encode(), term.transcript)
        plain = self.terminal_pty("--backend", "claude", cols=22, env={"TERM": "dumb"})
        plain.expect("Ctrl\\+D 退出")
        plain.expect("模型 › ")
        plain.send(":back\r")
        plain.expect("后端已由当前命令指定")
        plain.expect("模型 › ")
        plain.send("\r")
        plain.expect("发送 › ")
        plain.send(":exit\r")
        self.assertEqual(plain.wait(), 0)
        sessions = self.state / "sessions.json"
        self.assertEqual(json.loads(sessions.read_text())["sessions"] if sessions.exists() else [], [])

    def test_multiline_eof_can_continue_keep_and_discard_without_sending(self):
        self.controller()
        args = ("--backend", "claude", "--model", "fixture/review")
        terminal = self.terminal_pty(*args, env={"NO_COLOR": "1"})
        terminal.expect("你 ❯ ")

        def draft(text):
            terminal.send(":multi\r")
            terminal.expect("… ")
            terminal.send(text + "\r")
            terminal.expect("… ")

        def offer():
            terminal.send("\x04")
            terminal.expect("草稿未发送")
            terminal.expect("继续编辑")
            terminal.expect(":keep 保留草稿")
            terminal.expect(":cancel 放弃草稿")
            terminal.expect("草稿 ❯ ")

        draft(":help  ")
        offer()
        terminal.send("\r")
        terminal.expect("… ")
        terminal.send("\r")
        terminal.expect("… ")
        terminal.send("尾部空格  \r")
        terminal.expect("… ")
        offer()
        terminal.send(":keep\r")
        terminal.expect("退出会清除")
        terminal.expect("你 ❯ ")
        self.assertFalse((self.state / "sessions.json").exists())
        terminal.send(":multi\r")
        terminal.expect("已恢复 3 行草稿")
        terminal.expect("… ")
        terminal.send(":send \r")
        terminal.expect("… ")
        terminal.send(":send\r")
        terminal.expect("工程 文件 --session-id")
        terminal.expect("你 ❯ ")

        draft("discard this buffer")
        offer()
        terminal.send(":cancel\r")
        terminal.expect("已放弃草稿")
        terminal.expect("你 ❯ ")
        draft("keep until the current CLI exits")
        offer()
        terminal.send("\x04")
        terminal.expect("退出会清除")
        terminal.expect("你 ❯ ")
        terminal.send("\x04")
        self.assertEqual(terminal.wait(), 0)

        cold = self.terminal_pty(*args, env={"NO_COLOR": "1"})
        cold.expect("你 ❯ ")
        cold.send(":multi\r")
        cold.expect("… ")
        self.assertNotIn("已恢复".encode(), cold.transcript)
        cold.send(":cancel\r")
        cold.expect("你 ❯ ")
        cold.send("\x04")
        self.assertEqual(cold.wait(), 0)
        with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db:
            self.assertEqual(db.execute("SELECT text FROM history").fetchall(),
                             [(":help  \n\n尾部空格  \n:send ",)])

    def test_terminal_model_selection_retries_unknown_numbers(self):
        terminal = self.terminal_pty("--backend", "claude", cols=48)
        terminal.expect("fixture/review")
        terminal.expect("模型 ❯ ")
        for invalid in ("0", "99", "123"):
            terminal.send(invalid + "\r")
            terminal.expect("请输入列表中的编号")
            terminal.expect("模型 ❯ ")
        terminal.send("2\r")
        terminal.expect("Claude Code / fixture/review")
        terminal.expect("你 ❯ ")
        terminal.send(":exit\r")
        self.assertEqual(terminal.wait(), 0)

    def test_backend_picker_explains_disabled_backends_and_keeps_selection(self):
        self.executable("kiro-cli", 'print("kiro-cli 2.35.0")\n')
        self.executable("opencode", "raise SystemExit(127)\n").chmod(0o600)
        terminal = self.terminal_pty("--model", "fixture/review", cols=32, rows=10,
                                     env={"NO_COLOR": "1"})
        terminal.expect("1. +Claude Code")
        terminal.expect("暂不可用")
        terminal.expect("Kiro .*2.35.0")
        terminal.expect("更新至 2.36.0")
        # Diagnostics are ordered by backend, with OpenCode ahead of Kiro.
        self.assertIn("请检查执行权限".encode(), terminal.transcript)
        terminal.expect("后端 ❯ ")
        terminal.send("kiro\r")
        terminal.expect("更新至 2.36.0")
        terminal.expect("后端 ❯ ")
        terminal.send("?\r")
        terminal.expect("ox doctor")
        terminal.expect("ox backend list")
        terminal.expect("后端 ❯ ")
        terminal.send("1\r")
        terminal.expect("你 ❯ ")
        terminal.send(":exit\r")
        self.assertEqual(terminal.wait(), 0)
        self.assertNotIn(b"\x1b[1m", terminal.transcript)

    def test_empty_backend_picker_prints_diagnostic_commands(self):
        (self.bin / "claude").unlink()
        self.executable("kiro-cli", 'print("kiro-cli 2.35.0")\n')
        terminal = self.terminal_pty(cols=32, rows=10, env={"NO_COLOR": "1"})
        terminal.expect("Kiro .*2.35.0")
        terminal.expect("更新至 2.36.0")
        terminal.expect("ox doctor")
        terminal.expect("ox backend list")
        terminal.expect("当前主机没有可选后端")
        self.assertEqual(terminal.wait(), 2)

    def test_missing_terminal_attachment_can_be_removed_before_composing(self):
        terminal = self.terminal_pty("--backend", "claude", "--model", "fixture/review",
                                     "--attach", "missing.txt", cols=36, rows=10, env={"NO_COLOR": "1"})
        terminal.expect("missing.txt")
        terminal.expect("文件不存在")
        terminal.expect(":attach 重选")
        terminal.expect("你 ❯ ")
        terminal.send(":attach\r")
        terminal.expect("d 移除")
        terminal.expect("附件 ❯ ")
        terminal.send("d\r")
        terminal.expect("已移除附件")
        terminal.expect("你 ❯ ")
        terminal.send("Send without the file\r")
        terminal.expect("工程 文件 --session-id")
        terminal.expect("你 ❯ ")
        terminal.send(":exit\r")
        self.assertEqual(terminal.wait(), 0)
        session, = json.loads((self.state / "sessions.json").read_text())["sessions"]
        self.assertFalse(session.get("uploads"))

    def test_terminal_attachment_replacement_preserves_unsent_multiline_draft(self):
        original = self.work / "first.txt"
        original.write_text("Original contents.")
        replacement = self.work / "second file.txt"
        replacement.write_text("Replacement contents.")
        _, port = self.controller()
        terminal = self.terminal_pty("--backend", "claude", "--model", "fixture/review", "--attach", original.name,
                                     cols=42, rows=10, env={"NO_COLOR": "1"})
        terminal.expect("你 ❯ ")
        terminal.send(":multi\r")
        terminal.expect("… ")
        terminal.send("First line  \r\rLast line\r")
        original.unlink()
        terminal.send(":send\r")
        terminal.expect("已保留草稿")
        terminal.expect("文件不存在")
        terminal.expect("附件 ❯ ")
        self.assertFalse((self.state / "sessions.json").exists())
        with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db:
            self.assertEqual(db.execute("SELECT text FROM history").fetchall(), [])
        terminal.send("r\r")
        terminal.expect("路径 › ")
        terminal.send(replacement.name + "\r")
        terminal.expect("待发附件 1 个")
        terminal.expect("附件 ❯ ")
        terminal.send("\x04")
        terminal.expect("草稿已保留")
        terminal.expect("你 ❯ ")
        self.assertFalse((self.state / "sessions.json").exists())
        terminal.send(":attach\r")
        terminal.expect("附件 ❯ ")
        terminal.send(":send\r")
        sid = terminal.expect(r"oxs_[0-9a-f]{16}")
        terminal.expect("主机已确认 1 个附件")
        terminal.expect("工程 文件 --session-id")
        terminal.expect("你 ❯ ")
        terminal.send("Next message\r")
        terminal.expect("工程 文件 --resume")
        terminal.expect("你 ❯ ")
        terminal.send(":exit\r")
        self.assertEqual(terminal.wait(), 0)
        expected = ["First line  \n\nLast line", "Next message"]
        with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db:
            self.assertEqual(db.execute("SELECT text FROM history ORDER BY id").fetchall(),
                             [(text,) for text in expected])
        uri = urllib.parse.urlsplit(f"http://127.0.0.1:{port}")
        token = (self.state / "token").read_text().strip()
        status, raw = self.project_request(uri, token, "GET", f"/v1/sessions/{sid}/continuations?after=0")
        self.assertEqual(status, 200, raw)
        self.assertEqual([row["user_text"] for row in json.loads(raw)["continuations"]], expected)
        session, = json.loads((self.state / "sessions.json").read_text())["sessions"]
        uploaded, = session["uploads"].values()
        self.assertEqual(uploaded["name"], replacement.name)
        self.assertEqual(uploaded["sha256"], bridge.hashlib.sha256(replacement.read_bytes()).hexdigest())

    def test_model_catalog_failure_can_retry_in_the_same_prompt(self):
        backend = self.bin / "claude"
        source = backend.read_text().replace(
            'if "--no-session-persistence" in args:\n',
            'if "--no-session-persistence" in args:\n'
            '    if pathlib.Path("fail-model-query").is_file():\n'
            '        sys.exit(17)\n',
        )
        backend.write_text(source)
        failure = self.work / "fail-model-query"
        failure.touch()
        self.controller()
        terminal = self.terminal_pty("--backend", "claude", cols=28, env={"NO_COLOR": "1"})
        terminal.expect("读取模型目录失败")
        terminal.expect("回车使用 CLI 默认模型")
        terminal.expect(":retry 重试")
        terminal.expect("模型 ❯ ")
        self.assertFalse((self.state / "sessions.json").exists())
        failure.unlink()
        terminal.send(":retry\r")
        terminal.expect("fixture/review")
        terminal.expect("模型 ❯ ")
        terminal.send("02\r")
        terminal.expect("fixture/review")
        terminal.expect("你 ❯ ")
        terminal.send("Use the recovered catalog\r")
        terminal.expect("工程 文件 --session-id")
        terminal.expect("你 ❯ ")
        terminal.send(":exit\r")
        self.assertEqual(terminal.wait(), 0)
        session, = json.loads((self.state / "sessions.json").read_text())["sessions"]
        self.assertEqual(session["model"], "fixture/review")

    def test_model_catalog_browses_past_twenty_with_stable_numbers(self):
        backend = self.bin / "claude"
        source = backend.read_text().replace(
            'models = [{"value": model} for model in ("fixture/fast", "fixture/review")]',
            'models = [{"value": f"fixture/model-{i:02d}"} for i in range(1, 25)]',
        )
        backend.write_text(source)
        self.controller()
        terminal = self.terminal_pty("--backend", "claude", cols=28, env={"NO_COLOR": "1"})
        terminal.expect("共 24 个模型")
        terminal.expect("第 1/6 页")
        terminal.expect("4. +fixture/model-04")
        terminal.expect(":next 下一页")
        terminal.expect("模型 ❯ ")
        for page, index in enumerate(range(5, 22, 4), 2):
            terminal.send(":next\r")
            terminal.expect(f"第 {page}/6 页")
            terminal.expect(rf"{index}\. +fixture/model-{index:02d}")
            terminal.expect("模型 ❯ ")
        terminal.send("21\r")
        terminal.expect("fixture/model-21")
        terminal.expect("你 ❯ ")
        terminal.send("Use the twenty-first model\r")
        terminal.expect("工程 文件 --session-id")
        terminal.expect("你 ❯ ")
        terminal.send(":exit\r")
        self.assertEqual(terminal.wait(), 0)
        session, = json.loads((self.state / "sessions.json").read_text())["sessions"]
        self.assertEqual(session["model"], "fixture/model-21")

    def test_terminal_selectors_complete_catalog_ids_and_restore_chat_completion(self):
        try:
            import readline
        except ImportError:
            self.skipTest("requires GNU Readline")
        if "libedit" in (readline.__doc__ or "").lower():
            self.skipTest("requires GNU Readline")

        for name in ("claude-local.txt", "tab-fixture-only.txt", "fixture/review-local.txt"):
            path = self.work / name
            path.parent.mkdir(exist_ok=True)
            path.touch()
        terminal = self.terminal_pty(env={"NO_COLOR": "1"})
        terminal.expect("后端 ❯ ")
        terminal.send("tab-fi\t\r")
        terminal.expect("请输入列表中的编号或名称")
        terminal.expect("后端 ❯ ")
        terminal.send("CLAU\t\r")
        terminal.expect("模型 ❯ ")
        terminal.send("fixture/re\t\r")
        terminal.expect("Claude Code  /  fixture/review")
        terminal.expect("你 ❯ ")
        terminal.send(":he\t\r")
        terminal.expect("输入帮助")
        terminal.expect("你 ❯ ")
        terminal.send("catalog choice\r")
        terminal.expect("工程 文件 --session-id")
        terminal.expect("你 ❯ ")
        terminal.send(":edit \t")
        terminal.expect(":edit 1")
        terminal.send("\x15:exit\r")
        self.assertEqual(terminal.wait(), 0)
        self.assertNotIn(b"local.txt", terminal.transcript)
        self.assertNotIn(b"xture-only.txt", terminal.transcript)

    def test_terminal_can_browse_saved_routes_or_choose_a_backend(self):
        gui, port = self.controller()
        for index in range(1, 12):
            self.share(gui, "route.set", name=f"检查路由-{index:02}", backend="claude", model="fixture/review")
        self.share(gui, "route.set", name="共同路由", backend="claude", model="fixture/picked")

        terminal = self.terminal_pty(cols=32, command=CLI)
        terminal.expect("选择项目路由 · 1/3")
        terminal.expect("检查路由-04")
        terminal.expect("路由 ❯ ")
        terminal.send("12\r")
        terminal.expect("请输入本页编号")
        terminal.expect("路由 ❯ ")
        for key, page in (("n", 2), ("p", 1), ("n", 2), ("n", 3)):
            terminal.send(key + "\r")
            terminal.expect(f"选择项目路由 · {page}/3")
            terminal.expect("路由 ❯ ")
        terminal.send("12\r")
        terminal.expect(r"fixture/pi\r\n     cked")
        terminal.expect("路由 共同路由")
        terminal.expect("你 ❯ ")
        terminal.send("Review this project\r")
        sid = terminal.expect(r"oxs_[0-9a-f]{16}")
        terminal.expect("你 ❯ ")
        terminal.send(":exit\r")
        self.assertEqual(terminal.wait(), 0)
        uri = urllib.parse.urlsplit(f"http://127.0.0.1:{port}")
        token = (self.state / "token").read_text().strip()
        status, body = self.project_request(uri, token, "GET", f"/v1/sessions/{sid}")
        self.assertEqual(status, 200)
        session = json.loads(body)["session"]
        self.assertEqual((session["cwd"], session["model"]), (str(self.work), "fixture/picked"))

        fallback = self.terminal_pty(command=CLI)
        fallback.expect("路由 ❯ ")
        fallback.send("0\r")
        fallback.expect("选择后端")
        fallback.expect("后端 ❯ ")
        fallback.send("\r")
        self.assertEqual(fallback.wait(), 0)

    def test_terminal_menus_keep_multiline_paste_out_of_the_chat(self):
        try:
            import readline
        except ImportError:
            self.skipTest("requires GNU Readline")
        if "libedit" in (readline.__doc__ or "").lower() or getattr(readline, "_READLINE_RUNTIME_VERSION", 0) < 0x0700:
            self.skipTest("requires GNU Readline 7 or newer")

        terminal = self.terminal_pty(cols=48)
        terminal.expect("后端 ❯ ")
        terminal.send("\x1b[200~claude\rnever-send-this\x1b[201~\r")
        terminal.expect("请输入列表中的编号或名称")
        terminal.expect("后端 ❯ ")
        terminal.send("claude\r")
        terminal.expect("模型 ❯ ")
        terminal.send("\x1b[200~2\rnever-send-this\x1b[201~\r")
        terminal.expect("请输入一行模型 ID")
        terminal.expect("模型 ❯ ")
        terminal.send("2\r")
        terminal.expect("Claude Code / fixture/review")
        terminal.expect("你 ❯ ")
        terminal.send(":exit\r")
        self.assertEqual(terminal.wait(), 0)
        self.assertNotIn(b"oxs_", terminal.transcript)

    def test_terminal_monochrome_completion_and_bracketed_paste(self):
        try:
            import readline
        except ImportError:
            self.skipTest("requires GNU Readline")
        if "libedit" in (readline.__doc__ or "").lower() or getattr(readline, "_READLINE_RUNTIME_VERSION", 0) < 0x0700:
            self.skipTest("requires GNU Readline 7 or newer")

        _, port = self.controller()
        uri = urllib.parse.urlsplit(f"http://127.0.0.1:{port}")
        token = (self.state / "token").read_text().strip()
        terminal = self.terminal_pty("--backend", "claude", "--model", "fixture-model", env={"NO_COLOR": "1"})
        terminal.expect("项目对话")
        terminal.expect("Tab 补全")
        terminal.expect(re.escape("\x1b[?2004h"))
        terminal.expect("你 ❯ ")
        terminal.send(":he\t\r")
        terminal.expect("输入帮助")
        terminal.expect("你 ❯ ")

        terminal.send(":multi\r")
        terminal.expect("多行草稿")
        terminal.expect("… ")
        terminal.send("待放弃的草稿\r")
        terminal.expect("… ")
        terminal.send("尚未提交")
        terminal.expect("尚未提交")
        terminal.send("\x03")
        terminal.expect("你 ❯ ")

        pasted = "首行贴入\n:exit\n末行贴入\n"
        terminal.send("\x1b[200~" + pasted.replace("\n", "\r") + "\x1b[201~")
        terminal.expect("末行贴入")
        with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db:
            self.assertEqual(db.execute("SELECT COUNT(*) FROM history").fetchone(), (0,))
        terminal.send("\r")
        sid = terminal.expect(r"oxs_[0-9a-f]{16}")
        terminal.expect("工程 文件 --session-id")
        terminal.expect("你 ❯ ")
        terminal.send("\x04")
        self.assertEqual(terminal.wait(), 0)
        status, result = self.project_request(uri, token, "GET", f"/v1/sessions/{sid}/continuations?after=0")
        self.assertEqual(status, 200, result)
        self.assertEqual([row["user_text"] for row in json.loads(result)["continuations"]], [pasted])
        self.assertNotIn(b"\x1b[38;", terminal.transcript)
        self.assertNotIn(b"\x1b[1m", terminal.transcript)

    def test_narrow_terminal_keeps_bracketed_multiline_paste_until_enter(self):
        try:
            import readline
        except ImportError:
            self.skipTest("requires GNU Readline")
        if "libedit" in (readline.__doc__ or "").lower() or getattr(readline, "_READLINE_RUNTIME_VERSION", 0) < 0x0700:
            self.skipTest("requires GNU Readline 7 or newer")

        _, port = self.controller()
        uri = urllib.parse.urlsplit(f"http://127.0.0.1:{port}")
        token = (self.state / "token").read_text().strip()
        terminal = self.terminal_pty("--backend", "claude", "--model", "fixture-model", cols=22,
                                     env={"NO_COLOR": "1"})
        terminal.expect(re.escape("\x1b[?2004h"))
        terminal.expect("发送 › ")
        pasted = "首行贴入\n\n:exit\n末行贴入"
        terminal.send("\x1b[200~" + pasted.replace("\n", "\r\n") + "\x1b[201~")
        terminal.expect("末行贴入")
        with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db:
            self.assertEqual(db.execute("SELECT COUNT(*) FROM history").fetchone(), (0,))

        terminal.send("\r")
        sid = terminal.expect(r"oxs_[0-9a-f]{16}")
        terminal.expect("工程 文件 --session-id")
        terminal.expect("发送 › ")
        terminal.send(":exit\r")
        self.assertEqual(terminal.wait(), 0)
        status, result = self.project_request(uri, token, "GET", f"/v1/sessions/{sid}/continuations?after=0")
        self.assertEqual(status, 200, result)
        self.assertEqual([row["user_text"] for row in json.loads(result)["continuations"]], [pasted])

    def test_pasted_and_recalled_commands_are_chat_text(self):
        try:
            import readline
        except ImportError:
            self.skipTest("requires GNU Readline")
        if "libedit" in (readline.__doc__ or "").lower() or getattr(readline, "_READLINE_RUNTIME_VERSION", 0) < 0x0700:
            self.skipTest("requires GNU Readline 7 or newer")

        _, port = self.controller()
        uri = urllib.parse.urlsplit(f"http://127.0.0.1:{port}")
        token = (self.state / "token").read_text().strip()
        args = ("--backend", "claude", "--model", "fixture-model")
        terminal = self.terminal_pty(*args, env={"NO_COLOR": "1"})
        terminal.expect("你 ❯ ")
        terminal.send(":help\r")
        terminal.expect("括号粘贴的命令按正文发送")
        terminal.expect("你 ❯ ")

        terminal.send("\x1b[200~待中断")
        terminal.send("\x03")
        terminal.expect("你 ❯ ")
        terminal.send("\x1b[200~:exit\x1b[201~")
        terminal.expect(":exit")
        with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db:
            self.assertEqual(db.execute("SELECT COUNT(*) FROM history").fetchone(), (0,))
        terminal.send("\r")
        sid = terminal.expect(r"oxs_[0-9a-f]{16}")
        terminal.expect("工程 文件 --session-id")
        terminal.expect("你 ❯ ")
        terminal.send(":exit\r")
        self.assertEqual(terminal.wait(), 0)

        resumed = self.terminal_pty("--resume", sid, cols=22, env={"NO_COLOR": "1"})
        resumed.expect("发送 › ")
        resumed.send("\x10")
        resumed.expect(":exit")
        resumed.send("\r")
        resumed.expect("工程 文件 --resume")
        resumed.expect("发送 › ")
        resumed.send(":exit\r")
        self.assertEqual(resumed.wait(), 0)
        status, result = self.project_request(uri, token, "GET", f"/v1/sessions/{sid}/continuations?after=0")
        self.assertEqual(status, 200, result)
        self.assertEqual([row["user_text"] for row in json.loads(result)["continuations"]], [":exit", ":exit"])
        with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db:
            self.assertEqual(db.execute("SELECT text FROM history ORDER BY id").fetchall(), [(":exit",), (":exit",)])

    def test_terminal_presentation_resumes_at_narrow_width_using_stored_model(self):
        session = self.terminal("Create a session", "--backend", "claude", "--model", "team/审阅模型")
        _, log = session.communicate(timeout=12)
        sid = re.search(r"oxs_[0-9a-f]{16}", log.decode())[0]
        terminal = self.terminal_pty("--resume", sid, cols=48)
        terminal.expect("项目对话")
        terminal.expect("team/审阅模型")
        terminal.expect(sid)
        terminal.expect("1 轮对话")
        terminal.expect("你 ❯ ")
        terminal.send("复核当前项目\r")
        terminal.expect("工程 文件 --resume")
        terminal.expect("你 ❯ ")
        terminal.send(":exit\r")
        self.assertEqual(terminal.wait(), 0)
        self.assertEqual(terminal.transcript.count(sid.encode()), 1)
        tui = bridge.desktop_module("ox_tui")
        context = terminal.transcript.decode().split("你 ❯ ", 1)[0]
        for line in tui.display_text(context).splitlines():
            self.assertLessEqual(tui.columns(line), 48, line)

    def test_help_adapts_to_both_resize_directions_in_a_resumed_session(self):
        import fcntl
        import termios

        _, port = self.controller()
        seeded = self.terminal("First survey", "--backend", "claude", "--model", "fixture/review")
        _, logs = seeded.communicate(timeout=12)
        self.assertEqual(seeded.returncode, 0, logs.decode())
        sid = re.search(r"oxs_[0-9a-f]{16}", logs.decode())[0]
        tui = bridge.desktop_module("ox_tui")
        messages = ["First survey"]
        for initial, current in ((82, 18), (18, 82)):
            with self.subTest(initial=initial, current=current):
                env = {"NO_COLOR": "1"} if initial == 18 else {}
                terminal = self.terminal_pty("--resume", sid, cols=initial, rows=30, env=env)
                prompt = "发送 › " if initial == 18 else "你 ❯ "
                terminal.expect(prompt)
                terminal.send(":he")
                terminal.expect(":he")
                fcntl.ioctl(terminal.master, termios.TIOCSWINSZ, struct.pack("HHHH", 30, current, 0, 0))
                terminal.send("lp\r")
                terminal.expect(r"输入帮助(?:\x1b\[0m)?\r?\n")
                start = terminal.cursor
                terminal.expect(prompt)
                raw = terminal.transcript[start:terminal.cursor]
                lines = tui.display_text(raw.decode()).splitlines()[:-1]
                self.assertTrue(all(tui.columns(line) < current for line in lines), lines)
                self.assertFalse(any(re.fullmatch(r"[\u3000-\u9fff]", line.strip()) for line in lines), lines)
                self.assertTrue(any(re.fullmatch(r"\s*:cat +查看扣尾", line) for line in lines), lines)
                if current == 18:
                    self.assertLess(len(lines), 24, lines)
                    self.assertIn(":edit discard", lines)
                    self.assertIn(":context 会话信息", lines)
                else:
                    self.assertNotRegex(raw, rb"\x1b\[[0-9;]*m")
                    self.assertTrue(any("输入历史，可接页码或关键词" in line for line in lines), lines)
                    self.assertFalse(any("Tab" in line for line in lines), lines)
                message = f"Continue at {current} columns"
                terminal.send(message + "\r")
                terminal.expect("工程 文件 --resume")
                terminal.expect(prompt)
                terminal.send(":exit\r")
                self.assertEqual(terminal.wait(), 0)
                messages.append(message)

        token = (self.state / "token").read_text().strip()
        uri = urllib.parse.urlsplit(f"http://127.0.0.1:{port}")
        status, result = self.project_request(uri, token, "GET", f"/v1/sessions/{sid}/continuations?after=0")
        self.assertEqual(status, 200, result)
        self.assertEqual([row["user_text"] for row in json.loads(result)["continuations"]], messages)
        with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as db:
            self.assertEqual(db.execute("SELECT text FROM history ORDER BY id").fetchall(),
                             [(message,) for message in messages[1:]])

    def test_terminal_presentation_distinguishes_tool_approval_and_default_rejection(self):
        fixture = ACP_FIXTURE.replace('status="completed",',
                                      'status="failed" if tool_id == "call-a" else "completed",', 1)
        self.executable("opencode", fixture)
        terminal = self.terminal_pty("--backend", "opencode", "--model", "fixture-model", "--approve-tools", cols=48)
        terminal.expect("启用工具审批")
        terminal.expect("你 ❯ ")
        replies = [("approve fixture", "y", "已允许"), ("reject fixture", "", "已拒绝")]
        try:
            import readline
        except ImportError:
            pass
        else:
            if ("libedit" not in (readline.__doc__ or "").lower()
                    and getattr(readline, "_READLINE_RUNTIME_VERSION", 0) >= 0x0700):
                replies.append(("paste fixture", "\x1b[200~y\rnot-a-confirmation\x1b[201~", "已拒绝"))
        for prompt, response, outcome in replies:
            terminal.send(prompt + "\r")
            terminal.expect("工具审批")
            terminal.expect("demo.txt")
            terminal.expect(r"\[Enter\].*拒绝")
            terminal.expect("❯ ")
            terminal.send(response + "\r")
            terminal.expect(outcome + "本次调用")
            terminal.expect("你好")
            output_start = terminal.cursor
            terminal.expect("2 个工具执行中")
            terminal.expect("，世界")
            self.assertNotIn(b"\n", terminal.transcript[output_start:terminal.cursor])
            terminal.expect("工具完成  read")
            terminal.expect("工具失败  read")
            terminal.expect("你 ❯ ")
            output = terminal.transcript[output_start:terminal.cursor].decode()
            self.assertEqual(output.count("工具完成  read"), 1)
            self.assertEqual(output.count("工具失败  read"), 1)
        self.assertNotIn("工具结果待确认", terminal.transcript.decode())
        terminal.send("Stop preview\r")
        terminal.expect("工具审批")
        terminal.expect("停止本轮")
        terminal.expect("❯ ")
        terminal.send("\x03")
        terminal.expect("已停止本轮。")
        terminal.expect("你 ❯ ")
        terminal.send(":exit\r")
        self.assertEqual(terminal.wait(), 0)

    def test_pipe_ends_thinking_before_a_terminal_error(self):
        self.executable("claude", """
import json
import sys

args = sys.argv[1:]
if args == ['--version']:
    print('fixture 1.0.0')
    sys.exit(0)
native = args[args.index('--session-id') + 1]

def send(**event):
    print(json.dumps({**event, 'session_id': native}), flush=True)

def delta(kind, text):
    send(type='stream_event', event={'type': 'content_block_delta',
         'index': 0 if kind == 'thinking' else 1,
         'delta': {'type': kind + '_delta', kind: text}})

send(type='system', subtype='init')
prompt = args[-1]
if prompt == 'continued error':
    delta('text', '部分输出')
if prompt != 'plain error':
    for piece in ('分析', '配置'):
        delta('thinking', piece)
if prompt == 'success':
    delta('text', '完成')
    send(type='result', result='完成', is_error=False)
else:
    send(type='result', result='FIXTURE_HOST_ERROR', is_error=True)
""")
        for prompt, exit_code, stdout, diagnostics in (
            ("plain error", 2, "", ["FIXTURE_HOST_ERROR"]),
            ("thinking error", 2, "", ["[思考] 分析配置", "FIXTURE_HOST_ERROR"]),
            ("continued error", 2, "部分输出", ["[思考] 分析配置", "FIXTURE_HOST_ERROR"]),
            ("success", 0, "完成\n", ["[思考] 分析配置"]),
        ):
            with self.subTest(prompt=prompt):
                cli = self.terminal(prompt, "--backend", "claude", "--model", "fixture-model")
                output, status = cli.communicate(timeout=12)
                self.assertEqual((cli.returncode, output.decode()), (exit_code, stdout))
                self.assertEqual(status.decode().splitlines()[3:], diagnostics)

    def test_terminal_presentation_has_plain_fallback_and_cleans_up_after_interrupt(self):
        cli = self.terminal("Fallback pipe", "--backend", "claude", "--model", "fixture-model")
        output, status = cli.communicate(timeout=12)
        self.assertEqual(output.decode(), "工程 文件 --session-id\n")
        self.assertRegex(status.decode(), r"^会话 oxs_[0-9a-f]{16}\n观看码 [A-Z2-7]{12}\n可在 Ox 原对话中观看本轮\n$")
        plain = self.terminal_pty("--backend", "claude", "--model", "fixture-model", env={"TERM": "dumb"})
        plain.expect("输入消息或 :help")
        plain.expect("未启用括号粘贴。请用 :edit 编辑多行草稿，或用 :multi 逐行输入")
        plain.expect("发送 › ")
        plain.send(":exit\r")
        self.assertEqual(plain.wait(), 0)
        self.assertNotIn(b"\x1b", plain.transcript)

        _, port = self.controller()
        uri = urllib.parse.urlsplit(f"http://127.0.0.1:{port}")
        token = (self.state / "token").read_text().strip()
        terminal = self.terminal_pty("--backend", "claude", "--model", "fixture-model")
        terminal.expect("你 ❯ ")
        terminal.send("First turn\r")
        sid = terminal.expect(r"oxs_[0-9a-f]{16}")
        terminal.expect("工程 文件 --session-id")
        terminal.expect("你 ❯ ")
        pause = self.work / "pause-turn"
        pause.touch()
        self.addCleanup(pause.unlink, missing_ok=True)
        terminal.send("Abort this turn\r")
        terminal.expect("工程 文件 --resume")
        terminal.send("\x03")
        terminal.expect("已停止本轮。")
        terminal.expect("你 ❯ ")
        _, line = self.project_request(uri, token, "GET", f"/v1/sessions/{sid}")
        self.assertFalse(json.loads(line)["session"]["terminal_settings"]["busy"])
        pause.unlink()
        terminal.send("Continue after abort\r")
        terminal.expect("工程 文件 --resume")
        terminal.expect("你 ❯ ")
        self.assertNotIn("会话正在使用", terminal.transcript.decode())
        terminal.send("\x04")
        self.assertEqual(terminal.wait(), 0)

    def test_resumed_history_scope_and_session_priority(self):
        import importlib.util
        import io
        from contextlib import redirect_stderr
        spec = importlib.util.spec_from_file_location("ox_cli_mod", ROOT / "ox-cli.py")
        ox_cli = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(ox_cli)
        with tempfile.TemporaryDirectory() as tmp:
            state = Path(tmp)
            history = ox_cli.History(state)
            history.save("alpha from A", sid="oxs_aaaaaaaaaaaaaaaa")
            history.save("beta from B", sid="oxs_bbbbbbbbbbbbbbbb")

            own = list(history.recent_entries(sid="oxs_aaaaaaaaaaaaaaaa"))
            self.assertEqual(len(own), 1)
            self.assertEqual(own[0][1], "alpha from A")

            buf = io.StringIO()
            with redirect_stderr(buf):
                ox_cli.show_input_history(
                    history, "", None, bridge,
                    active_sid="oxs_aaaaaaaaaaaaaaaa",
                )
            text = buf.getvalue()
            self.assertIn("范围：当前会话 · 项目范围", text)
            self.assertIn("[会话 oxs_bbbbbbbbbbbbbbbb]", text)

    def test_interrupt_sigterm_broken_pipe_and_reconnect(self):
        import importlib.util
        import io
        from contextlib import redirect_stderr
        from types import SimpleNamespace
        spec = importlib.util.spec_from_file_location("ox_cli_mod", ROOT / "ox-cli.py")
        ox_cli = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(ox_cli)

        # Verify reconnect_host updates (uri, token) and preserves draft via on_attachment_error
        held = []
        prompts = iter(["draft prompt", "draft prompt", ""])
        new_uri = urllib.parse.urlsplit("http://127.0.0.1:9999")
        calls = []

        def fake_turn(uri, *_args, **_kwargs):
            calls.append(uri.geturl())
            if len(calls) == 1:
                raise ConnectionRefusedError("old host gone")
            return

        args = SimpleNamespace(
            chat="http://127.0.0.1:1111", resume="oxs_0123456789abcdef",
            harness="claude", workdir=None, model=None, profile=None,
            attach=[], share=True, sync=True, live_sync=True, approve_tools=False,
        )
        with (unittest.mock.patch.object(bridge, "terminal_chat_turn", side_effect=fake_turn),
              unittest.mock.patch.object(bridge, "terminal_sync_head", return_value=0)):
            err = io.StringIO()
            tty_in = SimpleNamespace(isatty=lambda: True)
            bridge.chat_from_terminal(
                args, "tok-old", tty_in, io.StringIO(), err,
                read_prompt=lambda: next(prompts),
                on_attachment_error=lambda issue, d: held.append((issue, d)),
                reconnect_host=lambda sid: (new_uri, "tok-new"),
            )
        self.assertEqual(held, [(None, "draft prompt")])
        self.assertIn("已重新连接并恢复原会话", err.getvalue())
        self.assertEqual(calls, ["http://127.0.0.1:1111", "http://127.0.0.1:9999"])

        # Verify SIGTERM returns 143 and BrokenPipeError returns 120 without traceback
        with tempfile.TemporaryDirectory() as tmp:
            cwd = Path(tmp) / "proj"
            cwd.mkdir()
            ox_cli.project_state(Path(tmp) / "home", cwd).mkdir(parents=True, exist_ok=True)

            class _Ctx:
                def __init__(self, val):
                    self.val = val
                def __enter__(self):
                    return self.val
                def __exit__(self, *a):
                    return False

            def raise_sigterm(*_a, **_kw):
                raise ox_cli._ClientTerminated()

            def raise_pipe(*_a, **_kw):
                raise BrokenPipeError()

            for fn, code, marker in (
                (raise_sigterm, 143, "SIGTERM"),
                (raise_pipe, 120, "BrokenPipe"),
            ):
                with (unittest.mock.patch.object(sys, "argv", ["ox", "chat", "--resume", "oxs_0123456789abcdef"]),
                      unittest.mock.patch.object(Path, "cwd", return_value=cwd),
                      unittest.mock.patch.object(ox_cli, "desktop_home", return_value=Path(tmp) / "home"),
                      unittest.mock.patch.object(ox_cli, "load_bridge", return_value=bridge),
                      unittest.mock.patch.object(bridge, "open_local_project", return_value=_Ctx((new_uri, "tok", None))),
                      unittest.mock.patch.object(bridge, "terminal_backends", return_value=["claude"]),
                      unittest.mock.patch.object(bridge, "chat_from_terminal", side_effect=fn)):
                    err_buf = io.StringIO()
                    with redirect_stderr(err_buf):
                        rc = ox_cli.main()
                    self.assertEqual(rc, code, err_buf.getvalue())
                    self.assertIn(marker, err_buf.getvalue())

    def test_doctor_shows_unconfirmed_exit_code_and_caches_kiro_version_probe(self):
        import importlib.util
        import io
        from contextlib import redirect_stdout
        spec = importlib.util.spec_from_file_location("ox_cli_mod", ROOT / "ox-cli.py")
        ox_cli = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(ox_cli)
        with tempfile.TemporaryDirectory() as tmp:
            cwd = Path(tmp) / "proj"
            cwd.mkdir()
            calls = []

            def fake_probe(harness, command, *, on_idle=None):
                calls.append((harness, tuple(command)))
                if harness == "codex":
                    return "", {"state": "unconfirmed", "exitCode": 17}
                if harness == "kiro":
                    return "3.8.0", {"state": "ready"}
                return "", {"state": "missing"}

            with (unittest.mock.patch.object(Path, "cwd", return_value=cwd),
                  unittest.mock.patch.object(ox_cli, "desktop_home", return_value=Path(tmp) / "home"),
                  unittest.mock.patch.object(bridge, "local_project_connection", return_value=None),
                  unittest.mock.patch.object(bridge, "find_backend_commands", return_value={"kiro": ["/usr/bin/kiro-cli"]}),
                  unittest.mock.patch.object(bridge, "probe_cli_startup", side_effect=fake_probe),
                  unittest.mock.patch.object(bridge, "probe_cli_login", return_value="signed_in"),
                  unittest.mock.patch.object(bridge, "harness_status", side_effect=lambda *a, **kw: {
                      kw.get("harness", a[1]): {
                          "label": a[1].title(),
                          "found": a[1] in ("codex", "kiro"),
                          "version": "3.8.0" if a[1] == "kiro" else "",
                          "startup": fake_probe(a[1], [f"/usr/bin/{a[1]}"])[1],
                          "authentication": "signed_in",
                      }
                  })):
                buf = io.StringIO()
                with redirect_stdout(buf):
                    ox_cli.doctor(bridge)
                out = buf.getvalue()
                self.assertIn("启动状态未知", out)
                self.assertIn("17", out)

        kiro_calls = []

        def fake_uncached(harness, command, *, on_idle=None):
            kiro_calls.append((harness, tuple(command)))
            return "3.8.0", {"state": "ready"}

        with (bridge.cached_startup_probes(),
              unittest.mock.patch.object(bridge, "_probe_cli_startup_uncached", side_effect=fake_uncached)):
            self.assertEqual(bridge.probe_cli_startup("kiro", ["/bin/kiro-cli"]), ("3.8.0", {"state": "ready"}))
            self.assertEqual(bridge.probe_cli_startup("kiro", ["/bin/kiro-cli"]), ("3.8.0", {"state": "ready"}))
        self.assertEqual(len(kiro_calls), 1)

    def test_terminal_sync_head_distinguishes_missing_session_from_old_host(self):
        class _Resp:
            def __init__(self, status, headers=None):
                self.status = status
                self._headers = headers or {}

            def getheader(self, name, default=None):
                return self._headers.get(name, default)

            def __enter__(self):
                return self

            def __exit__(self, *args):
                return False

        uri = bridge.urllib.parse.urlsplit("http://127.0.0.1:8765")
        with unittest.mock.patch.object(bridge, "terminal_request", side_effect=[_Resp(404), _Resp(404)]):
            with self.assertRaises(ValueError) as ctx1:
                bridge.terminal_sync_head(uri, "tok", "oxs_0000000000000000", "hi")
            self.assertIn("未找到会话", str(ctx1.exception))

        with unittest.mock.patch.object(bridge, "terminal_request", side_effect=[_Resp(404), _Resp(200)]):
            with self.assertRaises(ValueError) as ctx2:
                bridge.terminal_sync_head(uri, "tok", "oxs_0000000000000000", "hi")
            self.assertIn("不支持终端接续", str(ctx2.exception))

    def test_route_clear_default_preserves_model_and_profile(self):
        with tempfile.TemporaryDirectory() as tmp, \
                unittest.mock.patch.object(bridge, "read_provider_profile", return_value={}):
            routes = bridge.ProjectRoutes(Path(tmp) / "routes.json")
            routes.command({
                "name": "review",
                "backend": "claude",
                "model": "fixture/review",
                "profile": "work",
                "make_default": True,
            }, "route.set")
            res = routes.command({
                "name": "review",
                "backend": "claude",
                "make_default": False,
            }, "route.set")
            self.assertEqual(res["default"], "")
            saved = res["routes"][0]
            self.assertEqual(saved["model"], "fixture/review")
            self.assertEqual(saved["profile"], "work")

    def test_resume_strips_whitespace_and_rejects_empty_before_opening_project(self):
        import importlib.util
        import io
        from contextlib import redirect_stderr
        spec = importlib.util.spec_from_file_location("ox_cli_mod", ROOT / "ox-cli.py")
        ox_cli = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(ox_cli)
        with tempfile.TemporaryDirectory() as tmp:
            cwd = Path(tmp) / "proj"
            cwd.mkdir()
            state_root = Path(tmp) / "home"
            opened = []
            with (unittest.mock.patch.object(sys, "argv", ["ox", "chat", "--resume", "   \r\n"]),
                  unittest.mock.patch.object(Path, "cwd", return_value=cwd),
                  unittest.mock.patch.object(ox_cli, "desktop_home", return_value=state_root),
                  unittest.mock.patch.object(ox_cli, "load_bridge", return_value=bridge),
                  unittest.mock.patch.object(bridge, "open_local_project", side_effect=lambda *a, **k: opened.append(a))):
                err = io.StringIO()
                with redirect_stderr(err), self.assertRaises(SystemExit) as cm:
                    ox_cli.main()
                self.assertEqual(cm.exception.code, 2)
                self.assertEqual(opened, [])
                self.assertFalse((state_root / "projects").exists())

            seen_resume = []

            class _Ctx:
                def __init__(self, val):
                    self.val = val

                def __enter__(self):
                    return self.val

                def __exit__(self, *args):
                    return False

            def fake_chat(args, *a, **k):
                seen_resume.append(args.resume)

            ox_cli.project_state(state_root, cwd).mkdir(parents=True, exist_ok=True)
            with (unittest.mock.patch.object(sys, "argv", ["ox", "chat", "--resume", " oxs_0123456789abcdef\r\n"]),
                  unittest.mock.patch.object(Path, "cwd", return_value=cwd),
                  unittest.mock.patch.object(ox_cli, "desktop_home", return_value=state_root),
                  unittest.mock.patch.object(ox_cli, "load_bridge", return_value=bridge),
                  unittest.mock.patch.object(bridge, "open_local_project", return_value=_Ctx((urllib.parse.urlsplit("http://127.0.0.1:1"), "tok", None))),
                  unittest.mock.patch.object(bridge, "chat_from_terminal", side_effect=fake_chat)):
                rc = ox_cli.main()
                self.assertEqual(rc, 0)
                self.assertEqual(seen_resume, ["oxs_0123456789abcdef"])


if __name__ == "__main__":
    unittest.main()
