from contextlib import closing
import hashlib
import json
import os
from pathlib import Path
import re
import select
import sqlite3
import subprocess
import sys
import tempfile
import time
import unittest
import urllib.parse

from test_ox_cli import Pty, ROOT, bridge


MODEL = "fixture-team/河岸审阅"
PROFILE = "fixture-named-provider"
BACKEND = r'''
import json
from pathlib import Path
import sys

args = sys.argv[1:]
if args == ["--version"]:
    print("fixture 1.0.0")
    raise SystemExit(0)
mode = "--resume" if "--resume" in args else "--session-id"
native = args[args.index(mode) + 1]
with Path("calls.jsonl").open("a", encoding="utf-8") as log:
    print(json.dumps({"native": native, "mode": mode, "model": args[args.index("--model") + 1],
                      "prompt": args[args.index("--") + 1], "cwd": str(Path.cwd())}), file=log)
for event in (
    {"type": "system", "subtype": "init"},
    {"type": "stream_event", "event": {"type": "content_block_delta",
        "delta": {"type": "text_delta", "text": "Fixture response complete."}}},
    {"type": "result", "result": "Fixture response complete.", "is_error": False},
):
    print(json.dumps({**event, "session_id": native}), flush=True)
'''


@unittest.skipUnless(sys.platform.startswith("linux"), "requires a Linux PTY and loopback Host")
class CliContextTest(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory(prefix="ox-context-")))
        self.work = self.root / "合成工程 空格"
        self.work.mkdir()
        home = self.root / "home"
        home.mkdir()
        binaries = self.root / "bin"
        binaries.mkdir()
        data, config = self.root / "xdg-data", self.root / "xdg-config"
        self.env = {
            "HOME": str(home), "XDG_DATA_HOME": str(data), "XDG_CONFIG_HOME": str(config),
            "XDG_CACHE_HOME": str(self.root / "cache"), "TMPDIR": str(self.root),
            "PATH": str(binaries) + os.pathsep + os.defpath, "LC_ALL": "C.UTF-8",
            "TERM": "xterm-256color", "COLORTERM": "truecolor", "INPUTRC": os.devnull,
        }
        digest = hashlib.sha256(str(self.work).encode()).hexdigest()
        self.state = data / "orionekox" / "desktop-harness" / "hosts" / digest
        profile_dir = config / "orionekox" / "harness-profiles" / "claude"
        profile_dir.mkdir(parents=True)
        (profile_dir / f"{PROFILE}.json").write_text('{}', encoding="utf-8")
        backend = binaries / "claude"
        backend.write_text(f"#!{sys.executable}\n{BACKEND}", encoding="utf-8")
        backend.chmod(0o700)
        host = subprocess.Popen([
            sys.executable, "-I", "-B", str(ROOT / "ox-harness-bridge.py"),
            "--project-client", "--workdir", str(self.work), "--state-dir", str(self.state),
            "--token-file", str(self.state / "token"),
        ], env=self.env, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        self.addCleanup(self.stop_host, host)
        self.assertTrue(select.select([host.stdout], [], [], 8)[0], "Host did not initialize")
        port = json.loads(host.stdout.readline())["port"]
        self.uri = urllib.parse.urlsplit(f"http://127.0.0.1:{port}")
        self.token = (self.state / "token").read_text().strip()

    def stop_host(self, host):
        try:
            host.stdin.close()
            self.assertEqual(host.wait(timeout=8), 0)
            deadline = time.monotonic() + 4
            discovery = self.state / "local-port"
            while discovery.exists() and time.monotonic() < deadline:
                time.sleep(.05)
            self.assertFalse(discovery.exists(), "fixture Host remains on loopback")
        finally:
            if host.poll() is None:
                host.kill()
                host.wait(timeout=4)
            host.stdout.close()
            host.stderr.close()

    def terminal(self, width, *args, no_color=False):
        argv = (sys.executable, "-I", "-B", str(ROOT / "ox-cli.py"), "chat", *args)
        env = {**self.env, **({"NO_COLOR": "1"} if no_color else {})}
        terminal = Pty(argv, self.work, env, width)
        self.addCleanup(terminal.close)
        prompt = "发送 › " if width < 25 else "你 ❯ "
        terminal.expect(prompt)
        return terminal, prompt

    def sessions(self):
        return [session for name in ("sessions.json", "provider-sessions.json")
                if (path := self.state / name).is_file()
                for session in json.loads(path.read_text())["sessions"]]

    def history(self):
        with closing(sqlite3.connect(self.state / "prompt-history.sqlite3")) as connection:
            return [text for text, in connection.execute("SELECT text FROM history ORDER BY id")]

    def context(self, terminal, prompt, width, sid, *, no_color=False):
        terminal.send("\x0c")
        terminal.expect(r"\x1b\[(?:2J|H)")
        terminal.expect(prompt)
        terminal.send(":help\r")
        terminal.expect(":context")
        terminal.expect(prompt)
        terminal.send(":context\r")
        terminal.expect("当前会话\r?\n")
        start = terminal.cursor
        terminal.expect(prompt)
        raw = terminal.transcript[start:terminal.cursor]
        if no_color:
            self.assertNotRegex(raw, rb"\x1b\[[0-9;]*m")
        tui = bridge.desktop_module("ox_tui")
        lines = tui.display_text(raw.decode()).splitlines()[:-1]
        fields = {"工作区": str(self.work), "后端": "Claude Code", "模型": MODEL,
                  "Provider": PROFILE, "会话 ID": sid or "尚未创建"}
        rendered = {}
        current = None
        for line in lines:
            self.assertLess(tui.columns(line), width, line)
            if line.startswith(" ") and current:
                rendered[current] += line[1:]
                continue
            current = next((key for key in fields if line == key or line.startswith(key + " ")), None)
            self.assertIsNotNone(current, line)
            rendered[current] = line[len(current):].lstrip()
        self.assertEqual(rendered, fields)
        if sid is not None:
            self.assertTrue(any(sid in line for line in lines), lines)

    def test_context_after_clear_and_resume_keeps_single_host_session(self):
        wide, prompt = self.terminal(82, "-b", "claude", "--model", MODEL, "--profile", PROFILE)
        self.context(wide, prompt, 82, None)
        self.assertEqual(self.sessions(), [])
        self.assertEqual(self.history(), [])
        self.assertFalse((self.work / "calls.jsonl").exists())

        wide.send("First survey\r")
        sid = wide.expect(r"oxs_[0-9a-f]{16}")
        wide.expect("Fixture response complete")
        wide.expect(prompt)
        self.context(wide, prompt, 82, sid)
        self.assertEqual(self.history(), ["First survey"])
        wide.send(":exit\r")
        self.assertEqual(wide.wait(), 0)

        requested = ["First survey"]
        for width in (25, 22):
            with self.subTest(columns=width):
                resumed, prompt = self.terminal(width, "--resume", sid, no_color=True)
                self.context(resumed, prompt, width, sid, no_color=True)
                self.assertEqual(self.history(), requested)
                message = f"Resume survey at {width} columns"
                resumed.send(message + "\r")
                resumed.expect("Fixture response complete")
                resumed.expect(prompt)
                requested.append(message)
                resumed.send(":exit\r")
                self.assertEqual(resumed.wait(), 0)

        session, = self.sessions()
        self.assertEqual(session["id"], sid)
        self.assertEqual(session["provider_profile"], PROFILE)
        calls = [json.loads(row) for row in (self.work / "calls.jsonl").read_text().splitlines()]
        self.assertEqual([call["mode"] for call in calls], ["--session-id", "--resume", "--resume"])
        self.assertEqual([call["prompt"] for call in calls], requested)
        self.assertEqual({call["native"] for call in calls}, {session["native"]})
        self.assertEqual({call["model"] for call in calls}, {MODEL})
        self.assertEqual({call["cwd"] for call in calls}, {str(self.work)})
        self.assertEqual(self.history(), requested)
        turns = bridge.terminal_json(self.uri, self.token, "GET", f"/v1/sessions/{sid}/continuations?after=0")
        self.assertEqual([row["user_text"] for row in turns["continuations"]], requested)


if __name__ == "__main__":
    unittest.main()
