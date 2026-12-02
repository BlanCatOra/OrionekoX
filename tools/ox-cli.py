#!/usr/bin/env python3
"""OrionekoX's project terminal."""

import argparse
from contextlib import closing
import hashlib
import http.client
import importlib.util
import os
from pathlib import Path
import shlex
import shutil
import sqlite3
import subprocess
import sys
import tempfile


def load_bridge():
    path = Path(__file__).with_name("ox-harness-bridge.py")
    spec = importlib.util.spec_from_file_location("ox_harness_bridge", path)
    if spec is None or spec.loader is None:
        raise ValueError("找不到 Ox Host。请重新解压完整的桌面包。")
    bridge = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = bridge
    spec.loader.exec_module(bridge)
    return bridge


def desktop_home():
    home = Path.home()
    if os.name == "nt":
        data = Path(os.environ.get("APPDATA") or home / "AppData" / "Roaming")
    else:
        data = Path(os.environ.get("XDG_DATA_HOME") or home / ".local" / "share")
    return data / "orionekox" / "desktop-harness"


def project_state(base, cwd):
    return base / "hosts" / hashlib.sha256(str(cwd).encode("utf-8")).hexdigest()


class History:
    def __init__(self, state):
        path = state / "prompt-history.sqlite3"
        fd = os.open(path, os.O_CREAT | os.O_WRONLY, 0o600)
        os.close(fd)
        self.path = path
        with closing(sqlite3.connect(path)) as db, db:
            db.execute("CREATE TABLE IF NOT EXISTS history (id INTEGER PRIMARY KEY, text TEXT NOT NULL)")

    def recent(self, limit=100):
        with closing(sqlite3.connect(self.path)) as db:
            return db.execute("SELECT id, text FROM history ORDER BY id DESC LIMIT ?", (limit,)).fetchall()

    def save(self, text):
        if len(text.encode("utf-8")) > 8192:
            return
        with closing(sqlite3.connect(self.path)) as db, db:
            db.execute("INSERT INTO history (text) VALUES (?)", (text,))
            db.execute("DELETE FROM history WHERE id NOT IN (SELECT id FROM history ORDER BY id DESC LIMIT 100)")

    def edit(self, prompt):
        editor = os.environ.get("VISUAL") or os.environ.get("EDITOR")
        if not editor:
            editor = "notepad.exe" if os.name == "nt" else "vi"
        command = shlex.split(editor, posix=os.name != "nt")
        if os.name == "nt":
            command = [word.removeprefix('"').removesuffix('"') for word in command]
        with tempfile.TemporaryDirectory(prefix="ox-draft-") as temp:
            path = Path(temp) / "prompt.txt"
            path.write_text(prompt, encoding="utf-8")
            subprocess.run([*command, str(path)], check=True)
            choice = input("保存草稿后输入 send 发送，回车放弃 › ")
            if choice != "send":
                return ""
            with path.open(encoding="utf-8-sig") as source:
                return source.read(1_000_001)


def prompt_reader(history, bridge):
    try:
        import readline
    except ImportError:
        pass
    else:
        for _, entry in reversed(history.recent()):
            if "\n" not in entry:
                readline.add_history(entry)

    print("输入消息或 :help。Ctrl+C 停止回复。", file=sys.stderr)

    def read():
        while True:
            try:
                line = input("发送 › ")
                if line == ":exit":
                    return None
                if line == ":help":
                    print(":multi 多行输入 · :edit [编号] 编辑草稿 · :history 历史 · :exit 退出",
                          file=sys.stderr)
                    continue
                if line == ":history":
                    for ident, text in reversed(history.recent(10)):
                        print(f"{ident:4}  {bridge.terminal_text(text.splitlines()[0][:96])}",
                              file=sys.stderr)
                    continue
                if line == ":multi":
                    print(":send 发送 · :cancel 放弃", file=sys.stderr)
                    rows = []
                    size = 0
                    while (part := input("   … ")) not in (":send", ":cancel"):
                        rows.append(part)
                        size += len(part) + 1
                        if size > bridge.MAX_TEXT:
                            raise ValueError("消息超过长度上限。")
                    line = "\n".join(rows) if part == ":send" else ""
                elif line == ":edit" or line.startswith(":edit "):
                    index = line[5:].strip()
                    rows = dict(history.recent())
                    if index and (not index.isdecimal() or int(index) not in rows):
                        raise ValueError("找不到历史编号。")
                    line = history.edit(rows[int(index)] if index else "")
                if line.strip():
                    try:
                        history.save(line)
                    except sqlite3.Error:
                        print("本条输入未写入历史。", file=sys.stderr)
                    return line
            except EOFError:
                return None
            except KeyboardInterrupt:
                print(file=sys.stderr)
            except (OSError, ValueError, sqlite3.Error, subprocess.CalledProcessError) as exc:
                print(bridge.terminal_text(str(exc)), file=sys.stderr)

    return read


def doctor(bridge):
    print(f"Ox Host {bridge.BRIDGE_VERSION} · Python {sys.version.split()[0]}")
    if os.name == "nt":
        print("PowerShell 7：" + ("已找到" if shutil.which("pwsh.exe") else "未找到 · 安装后可在桌面终端使用"))
    login = {"signed_in": "已登录", "signed_out": "需要登录", "api_key": "API Key",
             "token": "访问令牌", "external": "外部认证", "unknown": "登录状态未知"}
    for name in ("codex", "claude", "opencode"):
        info = bridge.harness_status(False, name, probe_login=True)[name]
        if not info["found"]:
            status = "未安装或命令不在 PATH"
        elif info["startup"]["state"] != "ready":
            status = "启动失败"
        else:
            status = f'{info["version"]} · {login.get(info["authentication"], "登录状态未知")}'
            if info["authentication"] == "signed_out":
                status += " · " + ("codex login" if name == "codex" else "claude auth login")
        print(f'{info["label"]}  {bridge.terminal_text(status)}')


def select_model(bridge, uri, token, name, cwd):
    if name not in bridge.MODEL_CATALOGS:
        return ""
    try:
        models = bridge.terminal_models(uri, token, name, str(cwd))
    except (OSError, ValueError, http.client.HTTPException):
        models = []
    for index, model in enumerate(models[:20], 1):
        print(f"  {index}. {model}", file=sys.stderr)
    try:
        response = input("模型编号或 ID（回车用 CLI 的默认模型） › ").strip()
    except EOFError:
        return ""
    if (len(response) <= 2 and response.isascii() and response.isdecimal()
            and 1 <= int(response) <= min(20, len(models))):
        return models[int(response) - 1]
    return response


def main(argv=None):
    if sys.version_info < (3, 10):
        print("Ox 需要 Python 3.10 或更新版本。", file=sys.stderr)
        return 2
    values = sys.argv[1:] if argv is None else argv
    parser = argparse.ArgumentParser(prog="ox", description="在当前项目与 CLI 会话对话。")
    parser.add_argument("--version", action="store_true")
    commands = parser.add_subparsers(dest="command")
    commands.add_parser("doctor", help="检查 Python、CLI 与原生登录状态")
    backend = commands.add_parser("backend", help="查看已安装的 CLI")
    backend.add_argument("action", choices=["list"])
    chat = commands.add_parser("chat", help="开始或恢复项目会话")
    chat.add_argument("-b", "--backend", dest="harness", help="选择 CLI，例如 codex、claude、opencode")
    chat.add_argument("--model", help="选择新会话的模型 ID")
    chat.add_argument("--resume", metavar="会话 ID", help="恢复已有的 Ox Host 会话")
    chat.add_argument("--attach", action="append", default=[], metavar="文件")
    args = parser.parse_args(values or ["chat"])
    try:
        bridge = load_bridge()
        if args.version:
            print(f"Ox Host {bridge.BRIDGE_VERSION}")
            return 0
        if args.command == "doctor":
            doctor(bridge)
            return 0
        if args.command == "backend":
            for name in bridge.installed_backends():
                print(name)
            return 0
        if args.command != "chat":
            parser.print_help()
            return 0
        if args.resume and (args.harness or args.model):
            parser.error("--resume 使用原会话的 CLI 和模型。")
        if args.harness and args.harness not in bridge.CAPABILITIES.keys() - {"fake", "generic"}:
            parser.error("请选择 ox backend list 中的 CLI。")
        if args.resume and not bridge.SESSION_ID_RE.fullmatch(args.resume):
            parser.error("请输入终端显示的 oxs_ 会话 ID。")
        cwd = Path.cwd().resolve(strict=True)
        state = project_state(desktop_home(), cwd)
        with bridge.open_local_project(state, state / "token", cwd) as (uri, token, _):
            if args.harness and args.harness not in bridge.terminal_backends(uri, token):
                raise ValueError("项目 Host 找不到所选 CLI。请运行 ox doctor 检查安装和 PATH。")
            interactive = sys.stdin.isatty()
            if interactive and not args.resume:
                args.harness = args.harness or bridge.select_terminal_backend(uri, token, sys.stdin, sys.stderr)
                if not args.harness:
                    return 0
                if args.model is None:
                    args.model = select_model(bridge, uri, token, args.harness, cwd)
            args.chat = uri.geturl()
            args.workdir = None  # use the work directory owned by this project Host
            args.share = args.sync = args.live_sync = True
            read = prompt_reader(History(state), bridge) if interactive else None
            bridge.chat_from_terminal(args, token, sys.stdin, sys.stdout, sys.stderr, read_prompt=read)
    except KeyboardInterrupt:
        return 130
    except (OSError, ValueError, sqlite3.Error, http.client.HTTPException) as exc:
        print(str(exc), file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
