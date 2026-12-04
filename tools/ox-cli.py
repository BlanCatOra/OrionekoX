#!/usr/bin/env python3
"""OrionekoX's project terminal."""

import argparse
from contextlib import ExitStack, closing, nullcontext, suppress
from functools import partial
import hashlib
import http.client
import importlib.util
import json
import os
from pathlib import Path
import shlex
import shutil
import signal
import sqlite3
import stat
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


class _ClientTerminated(BaseException):
    pass


def desktop_home():
    home = Path.home()
    if os.name == "nt":
        data = Path(os.environ.get("APPDATA") or home / "AppData" / "Roaming")
    else:
        data = Path(os.environ.get("XDG_DATA_HOME") or home / ".local" / "share")
    return data / "orionekox" / "desktop-harness"


def project_state(base, cwd):
    return base / "hosts" / hashlib.sha256(str(cwd).encode("utf-8")).hexdigest()


_PATH_LINE = (b'\ncase ":$PATH:" in *":$HOME/.local/bin:"*) ;; '
              b'*) export PATH="$HOME/.local/bin:$PATH";; esac # OrionekoX command path\n')
_FISH_PATH = b'fish_add_path --path "$HOME/.local/bin"\n'


def register_linux_path(remove):
    home = Path.home()
    shell = Path(os.environ.get("SHELL", "sh")).name
    zdir = Path(os.environ.get("ZDOTDIR") or home)
    if not zdir.is_absolute():
        zdir = home / zdir
    config = Path(os.environ.get("XDG_CONFIG_HOME") or home / ".config")
    if not config.is_absolute():
        config = home / ".config"
    bash_login = next((home / name for name in (".bash_profile", ".bash_login")
                       if (home / name).exists()), home / ".profile")
    fish = config / "fish/conf.d" / "orionekox-command.fish"
    if remove:
        profiles = {home / item for item in (".bashrc", ".bash_profile", ".bash_login", ".profile", ".zshrc")}
        profiles.add(zdir / ".zshrc")
    elif shell == "bash":
        profiles = {home / ".bashrc", bash_login}
    elif shell == "zsh":
        profiles = {zdir / ".zshrc"}
    else:
        profiles = set() if shell == "fish" else {home / ".profile"}
    succeeded = True
    for path in profiles:
        if not path.parent.resolve().is_relative_to(home.resolve()) or path.is_symlink():
            succeeded = False
            continue
        if not path.is_file() and (remove or path.exists()):
            continue
        old = path.read_bytes() if path.exists() else b""
        data = old.replace(_PATH_LINE, b"") if remove else old if _PATH_LINE in old else old + _PATH_LINE
        if data != old:
            path.parent.mkdir(parents=True, exist_ok=True)
            fd, name = tempfile.mkstemp(prefix=".ox-command-path-", dir=path.parent)
            try:
                with os.fdopen(fd, "wb") as stream:
                    stream.write(data)
                    if path.exists():
                        os.fchmod(stream.fileno(), stat.S_IMODE(path.stat().st_mode))
                os.replace(name, path)
            finally:
                Path(name).unlink(missing_ok=True)
    if fish.parent.resolve().is_relative_to(home.resolve()) and not fish.is_symlink():
        if remove:
            if fish.is_file() and fish.read_bytes() == _FISH_PATH:
                fish.unlink()
        elif shell == "fish":
            fish.parent.mkdir(parents=True, exist_ok=True)
            if not fish.exists():
                with fish.open("xb") as file:
                    file.write(_FISH_PATH)
            succeeded = fish.is_file() and fish.read_bytes() == _FISH_PATH
    elif shell == "fish":
        succeeded = False
    return 0 if succeeded or remove else 2


def register_windows_command(remove):
    import ctypes
    from ctypes import wintypes
    import winreg

    bundle = str(Path(__file__).resolve().parents[1])
    if not remove and (";" in bundle or not (Path(bundle) / "ox.exe").is_file()):
        raise ValueError("请将完整桌面包解压到目录名不含分号的位置。")
    marker = "RegisteredCommandDirectory"
    access = winreg.KEY_QUERY_VALUE | winreg.KEY_SET_VALUE

    def read(key, name, default):
        try:
            return winreg.QueryValueEx(key, name)
        except FileNotFoundError:
            return default

    with winreg.CreateKeyEx(winreg.HKEY_CURRENT_USER, "Environment", 0, access) as environment, \
            winreg.CreateKeyEx(winreg.HKEY_CURRENT_USER, r"Software\OrionekoX\Desktop", 0, access) as settings:
        old, kind = read(environment, "Path", (None, winreg.REG_EXPAND_SZ))
        if kind not in (winreg.REG_SZ, winreg.REG_EXPAND_SZ):
            raise ValueError("当前用户 PATH 的注册表类型无法读取。")
        previous, _ = read(settings, marker, ("", winreg.REG_SZ))
        parts = old.split(";") if old else []
        if previous:
            for index in range(len(parts) - 1, -1, -1):
                if parts[index].casefold() == previous.casefold():
                    del parts[index]
                    break
        owned = ""
        if not remove and bundle.casefold() not in {part.strip('"').casefold() for part in parts}:
            parts.append(bundle)
            owned = bundle
        data = ";".join(parts)
        changed = data != (old or "")
        try:
            if changed:
                winreg.SetValueEx(environment, "Path", 0, kind, data)
            if owned:
                winreg.SetValueEx(settings, marker, 0, winreg.REG_SZ, owned)
            elif previous:
                winreg.DeleteValue(settings, marker)
        except OSError:
            if changed:
                if old is None:
                    winreg.DeleteValue(environment, "Path")
                else:
                    winreg.SetValueEx(environment, "Path", 0, kind, old)
            raise

    refresh = ctypes.windll.user32.SendMessageTimeoutW
    refresh.argtypes = [wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPCWSTR,
                        wintypes.UINT, wintypes.UINT, ctypes.POINTER(ctypes.c_size_t)]
    refresh.restype = ctypes.c_ssize_t
    refresh(0xffff, 0x001a, 0, "Environment", 2, 250, ctypes.byref(ctypes.c_size_t()))
    print("已移除用户级 ox 命令。" if remove else "已注册 ox。重新打开终端后运行 ox doctor。")


class History:
    readline_bytes = 8 * 1024

    def __init__(self, state):
        path = state / "prompt-history.sqlite3"
        fd = os.open(path, os.O_CREAT | os.O_WRONLY, 0o600)
        os.close(fd)
        self.path = path
        self.draft = None
        with closing(sqlite3.connect(path)) as db, db:
            db.execute("CREATE TABLE IF NOT EXISTS history (id INTEGER PRIMARY KEY, text TEXT NOT NULL, sid TEXT NOT NULL DEFAULT '')")
            cols = {row[1] for row in db.execute("PRAGMA table_info(history)")}
            if "sid" not in cols:
                db.execute("ALTER TABLE history ADD COLUMN sid TEXT NOT NULL DEFAULT ''")

    def recent_entries(self, *, max_bytes=None, sid=None):
        clauses = []
        params = []
        if max_bytes is not None:
            clauses.append("length(CAST(text AS BLOB)) <= ?")
            params.append(max_bytes)
        if sid is not None:
            clauses.append("sid = ?")
            params.append(sid)
        where = (" WHERE " + " AND ".join(clauses)) if clauses else ""
        with closing(sqlite3.connect(self.path)) as db:
            yield from db.execute(f"SELECT id, text, sid FROM history{where} ORDER BY id DESC LIMIT 100", params)

    def recent(self, *, max_bytes=None):
        for ident, text, _ in self.recent_entries(max_bytes=max_bytes):
            yield ident, text

    def ids(self):
        with closing(sqlite3.connect(self.path)) as db:
            return [str(ident) for ident, in db.execute("SELECT id FROM history ORDER BY id DESC LIMIT 100")]

    def get_entry(self, ident):
        if 0 < ident <= (1 << 63) - 1:
            with closing(sqlite3.connect(self.path)) as db:
                row = db.execute("SELECT text, sid FROM history WHERE id = ?", (ident,)).fetchone()
                if row is not None:
                    return row[0], row[1]
        return None

    def get(self, ident):
        entry = self.get_entry(ident)
        return entry[0] if entry is not None else None

    def save(self, text, *, sid=""):
        with closing(sqlite3.connect(self.path)) as db, db:
            db.execute("INSERT INTO history (text, sid) VALUES (?, ?)", (text, sid or ""))
            db.execute("DELETE FROM history WHERE id NOT IN (SELECT id FROM history ORDER BY id DESC LIMIT 100)")

    def discard_draft(self):
        if self.draft is None:
            return False
        self.draft.cleanup()
        self.draft = None
        return True

    @staticmethod
    def draft_error(detail, path):
        recovery = "可用 :edit 重开，或用 :edit discard 放弃。退出当前 Ox 时会清理临时目录。"
        if path.is_file():
            return ValueError(f"{detail} 已保留草稿 {path}。{recovery}")
        return ValueError(f"{detail} 草稿文件已不可读。临时目录 {path.parent}。{recovery}")

    def edit(self, prompt, read, terminal, *, max_text, validate):
        editor = os.environ.get("VISUAL") or os.environ.get("EDITOR")
        if not editor:
            editor = "notepad.exe" if os.name == "nt" else "vi"
        command = shlex.split(editor, posix=os.name != "nt")
        if os.name == "nt":
            command = [word.removeprefix('"').removesuffix('"') for word in command]
        if self.draft is None:
            self.draft = tempfile.TemporaryDirectory(prefix="ox-draft-")
            try:
                (Path(self.draft.name) / "prompt.txt").write_text(prompt, encoding="utf-8")
            except (OSError, UnicodeError, KeyboardInterrupt):
                self.discard_draft()
                raise
        path = Path(self.draft.name) / "prompt.txt"
        try:
            with terminal():
                editor_output = None if sys.stdout.isatty() else sys.stderr
                subprocess.run([*command, str(path)], stdout=editor_output, check=True)
        except subprocess.CalledProcessError as exc:
            raise self.draft_error(f"编辑器退出码 {exc.returncode}。", path) from exc
        except OSError as exc:
            raise self.draft_error(f"打开编辑器失败。{exc}", path) from exc
        except KeyboardInterrupt as exc:
            raise self.draft_error("编辑已中断。", path) from exc

        prompt = "保存草稿后输入 send 发送，回车放弃 › "
        while True:
            try:
                choice = read(prompt)
            except (EOFError, KeyboardInterrupt):
                self.discard_draft()
                raise
            if choice == "send":
                break
            if choice == "":
                self.discard_draft()
                return ""
            prompt = "草稿已保留。输入 send 发送，回车放弃 › "
        try:
            with path.open(encoding="utf-8-sig") as source:
                text = source.read(max_text + 1)
            validate(text)
        except (OSError, UnicodeError) as exc:
            raise self.draft_error(f"读取草稿失败。{exc}", path) from exc
        except ValueError as exc:
            raise self.draft_error(str(exc), path) from exc
        self.discard_draft()
        return text


def prepare_readline(view, *, bracketed_terminal):
    try:
        import readline
    except ImportError:
        return None, False, False
    gnu_readline = "libedit" not in (readline.__doc__ or "").lower()
    version = getattr(readline, "_READLINE_RUNTIME_VERSION", 0) if gnu_readline else 0
    bracketed_paste = bracketed_terminal and version >= 0x0700
    readline.set_auto_history(False)
    if bracketed_paste:
        readline.parse_and_bind("set enable-bracketed-paste on")
    if view is not None:
        readline.set_completer_delims(" \t\n")
        readline.parse_and_bind("tab: complete" if gnu_readline else "bind ^I rl_complete")
        if not view.color:
            if version >= 0x0700:
                readline.parse_and_bind("set colored-completion-prefix off")
            if version >= 0x0802:
                readline.parse_and_bind("set enable-active-region off")
    return readline, gnu_readline, bracketed_paste


def show_input_history(history, args, view, bridge, *, active_sid=None):
    tokens = args.strip().split()
    scope_only = False
    if tokens and tokens[0] in ("session", "all"):
        scope_only = tokens.pop(0) == "session"
    page = 1
    if tokens and tokens[0].isascii() and tokens[0].isdecimal():
        first = tokens.pop(0)
        page = int(first) if len(first) <= 3 else 0
    query = " ".join(tokens)
    needle = query.casefold()
    matches = []
    found = 0
    start = (page - 1) * 10
    filter_sid = active_sid if (scope_only and active_sid) else None
    for ident, message, row_sid in history.recent_entries(sid=filter_sid):
        lines = message.splitlines() or [""]
        excerpt = next((line for line in lines if needle in line.casefold()), None)
        if excerpt is not None:
            if start <= found < start + 10:
                matches.append((ident, excerpt, message.count("\n") + 1, row_sid))
            found += 1
    pages = max(1, (found + 9) // 10)

    def say(text):
        if view is None:
            print(bridge.terminal_text(text), file=sys.stderr)
        else:
            view.notice(text)

    if page < 1 or page > pages:
        say(f"页码范围 1–{pages}。")
        return
    if scope_only and active_sid:
        scope_label = "当前会话"
    elif active_sid:
        scope_label = "当前会话 · 项目范围"
    else:
        scope_label = "项目范围"
    title = f"输入历史 · {page}/{pages}"
    if view is None:
        say(title)
    else:
        view.heading(title)
    say(f"范围：{scope_label}")
    if not matches:
        say("没有匹配的输入。" if needle else "当前范围暂无输入记录。")
        return
    module = bridge.desktop_module("ox_tui") if view is None else None
    for ident, excerpt, count, row_sid in reversed(matches):
        source = f" [会话 {row_sid}]" if row_sid and row_sid != active_sid else ""
        display = f"{excerpt}{source}"
        if view is None:
            text = bridge.terminal_text(display)
            print(f"{ident:4}  {module.fit(text, 96) if module else text[:96]}", file=sys.stderr)
        else:
            view.history_item(ident, display, count)
    if page < pages:
        # 带入已有筛选，翻页后仍在同一结果集。
        prefix = "session " if scope_only else ""
        say(f"更早 · :history {prefix}{page + 1}" + (f" {query}" if query else ""))
    if page > 1:
        say(f"较新 · :history {page - 1}" + (f" {query}" if query else ""))
    say("使用 :edit 编号 打开历史草稿。")


def plain_prompt(prompt):
    if sys.stdout.isatty():
        return input(prompt)
    if prompt:
        print(prompt, end="", file=sys.stderr, flush=True)
    return input()


def multiline_prompt(view, line_number):
    if view is None:
        try:
            size = os.get_terminal_size(sys.stderr.fileno())
        except (OSError, ValueError):
            return "   … "
    else:
        size = view.terminal_size
    if size.lines > 7:
        return "   … "
    if size.columns >= 56:
        return f"  草稿 {line_number} · :send 发送 · :cancel 放弃 › "
    if size.columns >= 30:
        return f"草稿 {line_number} :send/:cancel › "
    # 短窗另起一行给正文留出整行宽度。
    return f":send/:cancel\n{line_number} › "


def multiline_eof_action(view, ask, notice):
    notice("草稿未发送。")
    notice("回车 继续编辑")
    notice(":keep 保留草稿")
    notice(":cancel 放弃草稿")
    prompt = "  草稿 ❯ " if view is not None else "草稿 › "
    while True:
        try:
            choice, literal = ask(prompt)
        except EOFError:
            return ":keep"
        choice = choice.rstrip(" \t")
        if not literal and choice in ("", ":keep", ":cancel"):
            return choice
        notice("回车继续，或输入 :keep、:cancel。")


def read_multiline(view, ask, notice, rows, max_text, validate):
    if view is not None:
        view.heading("多行草稿")
    line_number = 1 + sum(part.count("\n") + 1 for part in rows)
    if rows:
        notice(f"已恢复 {line_number - 1} 行草稿。")
    notice(":send 发送 · :cancel 放弃")
    size = sum(len(part) for part in rows) + max(0, len(rows) - 1)
    try:
        while True:
            try:
                part, literal = ask(multiline_prompt(view, line_number))
            except EOFError:
                if not rows:
                    raise
                choice = multiline_eof_action(view, ask, notice)
                if not choice:
                    continue
                if choice == ":keep":
                    notice("草稿已保留。输入 :multi 继续。")
                    notice("当前 Ox 退出会清除草稿。")
                else:
                    rows.clear()
                    notice("已放弃草稿。")
                return ""
            if not literal and part in (":send", ":cancel"):
                text = "\n".join(rows) if part == ":send" else ""
                try:
                    validate(text)
                except ValueError as exc:
                    raise ValueError(f"{exc} 输入 :multi 可回到保留的草稿。") from exc
                rows.clear()
                return text
            next_size = size + len(part) + bool(rows)
            if next_size > max_text:
                notice(f"本行超过草稿的 {max_text:,} 字符上限。请缩短后重试。")
                continue
            size = next_size
            rows.append(part)
            line_number += part.count("\n") + 1
    except KeyboardInterrupt:
        rows.clear()
        raise


def local_command(line):
    if "\n" in line or "\r" in line:
        return ""
    line = line.rstrip(" \t")
    if line in (":exit", ":help", ":context", ":cat", ":history", ":multi", ":edit", ":attach"):
        return line
    if line.startswith(":history "):
        return ":history"
    return ":edit" if line.startswith(":edit ") else ""


def show_input_help(bridge, view, readline, input_adapter):
    help_view = view
    if help_view is None and (module := bridge.desktop_module("ox_tui")) is not None:
        help_view = module.TerminalView.create(sys.stdin, sys.stdout, sys.stderr, minimum_width=0)
    if input_adapter is not None and input_adapter.supports_paste():
        paste_note = ("括号粘贴的命令按正文发送。直接键入命令可执行。", ("括号粘贴作正文",))
    else:
        paste_note = ("要发送命令本身，可用 :edit 写入草稿，或用 :multi 逐行输入。",
                      ("发送命令原文", ":edit 或 :multi"))
    notes = (paste_note, ("编辑失败后用 :edit 重开草稿，或用 :edit discard 放弃。",
                          ("编辑失败后", ":edit 重开", ":edit discard", " 放弃保留草稿")))
    if help_view is not None:
        help_view.help(readline is not None, completion=view is not None, notes=notes)
    else:
        print(":context 查看当前会话 · :cat 查看扣尾",
              ":multi 多行输入 · :edit [编号] 编辑草稿 · :history [页码] [关键词] 历史 · :exit 退出",
              ":attach 处理首条消息的附件",
              *(note for note, _ in notes), sep="\n", file=sys.stderr)


def attachment_notice(bridge, paths, issue, notice):
    path = bridge.terminal_text(paths[issue.index]).replace("\n", "�").replace("\t", " ")
    notice(f"{path}\n{issue}", mark="!")


def attachment_menu(bridge, paths, issue, ask, notice, view, *, drafted):
    if issue is None and not drafted:
        notice("待发附件均可读取。" if paths else "暂无待发附件。")
        return None
    if view is not None:
        view.heading("首条消息附件", compact=view.short_intro)
    if drafted:
        notice("已保留草稿。")
    prompt = "  附件 ❯ " if view is not None else "附件 › "
    while True:
        can_replace = issue is not None and len(paths) <= bridge.MAX_UPLOAD_COUNT
        if issue is not None:
            attachment_notice(bridge, paths, issue, notice)
            notice("r 重选 · d 移除" if can_replace else "d 移除")
        if drafted:
            notice(":send 发送 · :cancel 放弃")
        notice("回车返回")
        try:
            choice, literal = ask(prompt)
            if literal:
                notice("请直接输入操作键。")
                continue
            choice = choice.strip()
            if not choice:
                return None
            if drafted and choice in (":send", ":cancel"):
                return choice
            if can_replace and choice == "r":
                notice("输入新文件路径。")
                replacement, _ = ask("  路径 › ")
                if not replacement:
                    continue
                if "\n" in replacement or "\r" in replacement:
                    notice("请输入一行路径。", mark="!")
                    continue
                paths[issue.index] = replacement
                feedback = "已重选"
            elif issue is not None and choice == "d":
                del paths[issue.index]
                feedback = "已移除附件"
            else:
                notice("请输入列表中的操作。", mark="!")
                continue
        except (EOFError, KeyboardInterrupt):
            print(file=sys.stderr)
            return None
        issue = bridge.check_terminal_attachments(paths)
        if issue is None:
            notice(f"{feedback} · 待发附件 {len(paths)} 个")
            if not drafted:
                return None


def prompt_reader(history, bridge, view, editor, input_adapter, editor_terminal, report_context, attachments,
                  *, active_session=None):
    readline, gnu_readline, bracketed_paste = editor
    multiline_rows = []
    validate = partial(bridge.validate_terminal_prompt_size, sync=True)
    held_draft = None
    attachment_issue = None
    show_attachments = False

    def remember(entry):
        if readline is None or bridge.terminal_text(entry) != entry:
            return
        if view is None and not bracketed_paste and "\n" in entry:
            return
        if input_adapter is None and (local_command(entry) or entry in (":send", ":cancel")):
            return
        readline.add_history(entry)

    if readline is not None:
        current_sid = active_session() if active_session is not None else None
        entries = list(history.recent_entries(max_bytes=history.readline_bytes))
        other_entries = [entry for _, entry, row_sid in entries if current_sid and row_sid != current_sid]
        own_entries = [entry for _, entry, row_sid in entries if not current_sid or row_sid == current_sid]
        for entry in reversed(other_entries):
            remember(entry)
        for entry in reversed(own_entries):
            remember(entry)
    if view is not None and readline is not None:
        matches = []

        def complete(text, index):
            nonlocal matches
            if index == 0:
                before = readline.get_line_buffer()[:readline.get_begidx()]
                if before.strip() == ":edit":
                    options = history.ids()
                    if text in options:
                        options = [text]
                elif not before.strip() and text.startswith(":"):
                    options = view.command_names
                else:
                    options = []
                matches = [option for option in options if option.startswith(text)]
            return matches[index] if index < len(matches) else None

        readline.set_completer(complete)

    if view is None:
        print("输入消息或 :help。Ctrl+C 停止回复。", file=sys.stderr)
    else:
        view.hints(readline is not None)

    def read_line(prefix):
        return plain_prompt(prefix) if view is None else view.prompt(prefix, readline_colors=gnu_readline)

    def ask(prefix):
        if input_adapter is not None:
            return input_adapter.read(read_line, prefix)
        return read_line(prefix), False

    def notice(message, *, mark="·"):
        if view is None:
            print(bridge.terminal_text(message), file=sys.stderr)
        else:
            view.notice(message, mark=mark)

    if not bracketed_paste:
        notice("此终端未启用括号粘贴。请用 :edit 编辑多行草稿，或用 :multi 逐行输入。")

    if attachments and (issue := bridge.check_terminal_attachments(attachments)):
        attachment_notice(bridge, attachments, issue, notice)
        notice(":attach 重选或移除附件")

    def remember_prompt(line):
        try:
            current_sid = (active_session() or "") if active_session is not None else ""
            history.save(line, sid=current_sid)
        except sqlite3.Error as exc:
            notice(f"本条输入未写入历史。{exc}")
            remember(line)
        else:
            if len(line.encode("utf-8")) <= history.readline_bytes:
                remember(line)
            else:
                notice("长输入已写入历史。用 :history 查编号，再用 :edit 编号 打开原文。")

    def hold_draft(issue, draft):
        nonlocal held_draft, attachment_issue, show_attachments
        held_draft = draft
        attachment_issue = issue
        show_attachments = issue is not None

    def read():
        nonlocal held_draft, attachment_issue, show_attachments
        while True:
            try:
                if show_attachments:
                    show_attachments = False
                    action = attachment_menu(bridge, attachments, attachment_issue, ask, notice, view,
                                             drafted=held_draft is not None)
                    if action == ":send":
                        draft, held_draft = held_draft, None
                        return draft
                    if action == ":cancel":
                        held_draft = None
                        notice("已放弃草稿。")
                    if held_draft is not None:
                        notice("草稿已保留。输入 :attach 继续。")
                line, literal = ask("发送 › " if view is None else "  你 ❯ ")
                command = "" if literal else local_command(line)
                if command == ":exit":
                    return None
                if command == ":context":
                    try:
                        report_context()
                    except (OSError, ValueError, http.client.HTTPException) as exc:
                        notice(f"无法读取当前会话。{exc}")
                    continue
                if command == ":cat":
                    if view is None or not view.show_mascot():
                        notice("扣尾，Ox 的奶牛猫。")
                    continue
                if command == ":help":
                    show_input_help(bridge, view, readline, input_adapter)
                    continue
                if command == ":history":
                    current_sid = active_session() if active_session is not None else None
                    show_input_history(history, line[len(":history"):], view, bridge, active_sid=current_sid)
                    continue
                if command == ":attach":
                    attachment_issue = bridge.check_terminal_attachments(attachments)
                    show_attachments = True
                    continue
                if held_draft is not None and line.strip():
                    if attachment_issue is not None:
                        notice("请用 :attach 发送或放弃保留的草稿。")
                        continue
                    held_draft = None
                if command == ":multi":
                    line = read_multiline(view, ask, notice, multiline_rows, bridge.MAX_TEXT, validate)
                elif command == ":edit":
                    index = line[5:].strip()
                    if index == "discard":
                        notice("已放弃保留的草稿。" if history.discard_draft() else "没有保留的编辑草稿。")
                        continue
                    if index and history.draft is not None:
                        notice("请先用 :edit 重开保留的草稿，或用 :edit discard 放弃，再编辑历史。")
                        continue
                    entry = history.get_entry(int(index)) if index.isdecimal() else None
                    if index and entry is None:
                        raise ValueError("找不到历史编号。")
                    original = entry[0] if entry is not None else None
                    current_sid = active_session() if active_session is not None else None
                    if entry is not None and entry[1] and current_sid and entry[1] != current_sid:
                        notice(f"已从会话 {entry[1]} 载入，发送将提交到当前会话 {current_sid}。")
                    line = history.edit(original or "", read_line, editor_terminal,
                                        max_text=bridge.MAX_TEXT, validate=validate)
                elif line.strip():
                    validate(line)
                if line.strip():
                    return line
            except EOFError:
                return None
            except KeyboardInterrupt:
                print(file=sys.stderr)
            except (OSError, ValueError, sqlite3.Error) as exc:
                notice(str(exc))

    return read, remember_prompt, hold_draft


def doctor(bridge):
    print(f"Ox Host {bridge.BRIDGE_VERSION} · Python {sys.version.split()[0]}")
    if os.name == "nt":
        print("PowerShell 7：" + ("已找到" if shutil.which("pwsh.exe") else "未找到 · 安装后可在桌面终端使用"))
    login = {"signed_in": "已登录", "signed_out": "需要登录", "api_key": "API Key",
             "token": "访问令牌", "external": "外部认证", "unknown": "登录状态未知"}
    cwd = Path.cwd().resolve(strict=True)
    state = project_state(desktop_home(), cwd)
    host = bridge.local_project_connection(state, state / "token")
    inventory = bridge.desktop_module("ox_backends")

    def summary(name, info):
        startup = info["startup"]
        if startup["state"] == "failed":
            detail = inventory._diagnostic(name, startup, "unknown") if inventory else ""
            return " · ".join(filter(None, (info.get("version"), detail or "启动失败")))
        if not info["found"]:
            return "未安装或命令不在 PATH"
        if startup["state"] != "ready":
            detail = inventory._diagnostic(name, startup, "unknown") if inventory else ""
            return " · ".join(filter(None, ("启动状态未知", detail)))
        auth = info.get("authentication", "unknown")
        status = f'{info["version"]} · {login.get(auth, "登录状态未知")}'
        if auth == "signed_out":
            status += f" · ox backend login {name}"
        return status

    with bridge.cached_startup_probes():
        others = bridge.installed_backends()
        if host:
            with suppress(OSError, ValueError, http.client.HTTPException):
                others += bridge.terminal_backends(*host)
        known = (name for name in ("codex", "claude", "opencode", "kiro") if name in bridge.CAPABILITIES)
        for name in dict.fromkeys((*known, *others)):
            info = bridge.harness_status(False, name, probe_login=True)[name]
            local = summary(name, info)
            print(f'{info["label"]}  {bridge.terminal_text(local)}' if not host else info["label"])
            if host:
                try:
                    headers = {"X-Ox-Health-Harness": name, "X-Ox-Health-Auth": "status"}
                    with bridge.terminal_request(*host, "GET", "/v1/health", upload_headers=headers) as response:
                        bridge.check_chat_response(response, 200)
                        status = summary(name, bridge.terminal_receipt(response)["harnesses"][name])
                except (OSError, ValueError, KeyError, TypeError, http.client.HTTPException):
                    status = "探测失败"
                print(f"  项目 Host  {bridge.terminal_text(status)}")
                if status != local:
                    print(f"  当前终端  {bridge.terminal_text(local)}")
    routes = state / "project-routes.json"
    try:
        bridge.ProjectRoutes(routes).command({"action": "route.list"}, "route.list")
    except bridge.SessionOperationError as exc:
        print(f"项目路由 [{exc.code}] {bridge.terminal_text(str(exc))}", file=sys.stderr)
        print(bridge.terminal_text(str(routes)), file=sys.stderr)
        return 2
    return 0


def read_choice(readline, input_adapter, view, prompt, options, *, case_insensitive=False):
    read = plain_prompt if view is None else view.prompt
    if readline is None:
        return read(prompt)

    matches = []

    def complete(text, index):
        nonlocal matches
        if index == 0:
            prefix = text.lstrip()
            if case_insensitive:
                prefix = prefix.lower()
                matches = [option for option in options if option.lower().startswith(prefix)]
            else:
                matches = [option for option in options if option.startswith(prefix)]
        return matches[index] if index < len(matches) else None

    previous = readline.get_completer()
    delimiters = readline.get_completer_delims()
    try:
        # A provider-qualified model ID is a single candidate.
        readline.set_completer_delims("")
        readline.set_completer(complete)
        with input_adapter.selection_tab() if input_adapter is not None else nullcontext():
            return read(prompt)
    finally:
        readline.set_completer(previous)
        readline.set_completer_delims(delimiters)


_BACK_TO_BACKENDS = object()


def select_model(bridge, uri, token, name, cwd, view=None, *, readline=None, input_adapter=None,
                 allow_back=False):
    if name not in bridge.MODEL_CATALOGS:
        return ""
    width = view.width if view is not None else shutil.get_terminal_size().columns
    page_size = 4 if width < 40 else 6
    page = 0

    def notice(text, *, mark="·"):
        bridge.terminal_notice(sys.stderr, view, text, mark=mark)

    def load_catalog():
        if view is not None:
            view.heading("选择模型")
        try:
            return bridge.terminal_models(uri, token, name, str(cwd))
        except (OSError, ValueError, http.client.HTTPException) as exc:
            reason = bridge.terminal_text(str(exc)).replace("\n", " ")
            notice("读取模型目录失败。" + reason, mark="!")
            return None

    def show_page():
        total = len(models or ())
        pages = max(1, (total + page_size - 1) // page_size)
        if models is not None:
            summary = [f"共 {total} 个模型"]
            if pages > 1:
                summary.append(f"第 {page + 1}/{pages} 页")
            if view is None:
                print(" · ".join(summary), file=sys.stderr)
            else:
                view.meta(summary, indent="  ")
        start = page * page_size
        for index, model in enumerate((models or ())[start:start + page_size], start + 1):
            if view is None:
                print(f"  {index}. {model}", file=sys.stderr)
            else:
                view.option(f"{index}.", model)
        hints = ["输入编号或模型 ID。" if models else "输入模型 ID。", "回车使用 CLI 默认模型。"]
        if page + 1 < pages:
            hints.append(":next 下一页")
        if page:
            hints.append(":prev 上一页")
        if models is None:
            hints.append(":retry 重试")
        if allow_back:
            hints.append(":back 返回后端。")
        hints.append(":exit 退出。" if os.name == "nt" else "Ctrl+D 退出。")
        if view is None:
            print(*hints, sep="\n", file=sys.stderr)
        else:
            view.meta(hints, indent="  ")
        return pages

    models = load_catalog()
    pages = show_page()
    while True:
        prompt = "模型 › " if view is None else "  模型 ❯ "
        try:
            response = read_choice(readline, input_adapter, view, prompt, models or ()).strip()
        except EOFError:
            return None
        if response == ":exit":
            return None
        if response == ":retry" and models is None:
            models = load_catalog()
            pages = show_page()
            continue
        if pages > 1 and response in (":next", ":prev"):
            target = page + (1 if response == ":next" else -1)
            if 0 <= target < pages:
                page = target
                if view is not None:
                    view.heading("选择模型")
                show_page()
                continue
            error = "已到模型目录末页。" if response == ":next" else "已在模型目录首页。"
        elif response == ":back":
            if allow_back:
                return _BACK_TO_BACKENDS
            error = "后端已由当前命令指定。"
        elif response and not response.isprintable():
            error = "请输入一行模型 ID。"
        elif models and response.isascii() and response.isdecimal():
            if len(response) <= max(2, len(str(len(models)))) and 1 <= (index := int(response)) <= len(models):
                return models[index - 1]
            error = "请输入列表中的编号。"
        else:
            return response
        notice(error, mark="!")


def backend_command(bridge, args):
    inventory = bridge.desktop_module("ox_backends")
    installer = bridge.desktop_module("ox_backend_install")
    if args.action == "list" and args.ids:
        for name in bridge.installed_backends():
            print(name)
        return 0
    if inventory is None or installer is None:
        raise ValueError("桌面包缺少后端管理组件。请重新解压完整的桌面包。")
    if args.action == "list":
        rows = inventory.list_backends(bridge, managed_lookup=installer.read_managed_backend)
        if args.json:
            print(json.dumps(rows, ensure_ascii=False))
        else:
            for row in rows:
                render_backend(bridge, row)
        return 0
    if args.action == "login":
        return inventory.login_backend(bridge, args.backend, cwd=Path.cwd())
    version = getattr(args, "backend_version", None)
    if args.action == "install" and not args.managed and version is None:
        command = bridge.find_external_cli_command(args.backend)
        if not command and bridge.windows_shell_launcher(args.backend):
            managed = bridge.find_managed_cli(args.backend, None)
            if not managed:
                raise ValueError(f"已找到 {args.backend} 的脚本启动器。请补全现有安装，或用 --managed 安装独立版本。")
            command = [managed]
        if command:
            path = os.path.abspath(command[-1])
            installed_version, startup = bridge.probe_cli_startup(args.backend, command)
            if startup["state"] != "ready":
                diagnostic = inventory._diagnostic(args.backend, startup, "unknown")
                raise ValueError(bridge.terminal_text(
                    f"已找到 {path}。{diagnostic} 请修复现有 CLI 或调整 PATH 后重试。"))
            print(bridge.terminal_text(f"{args.backend} {installed_version or '版本未知'} · 使用现有安装"))
            print(bridge.terminal_text(path))
            return 0
    result = installer.manage_backend(args.action, args.backend, version=version)
    status = {
        "installed": "已安装", "upgraded": "已升级", "repaired": "已修复",
        "rolled_back": "已回退", "up_to_date": "已是目标版本",
    }
    print(bridge.terminal_text(f'{result["backend"]} {result["version"]} · {status[result["status"]]}'))
    print(bridge.terminal_text(str(result["path"])))
    selected = bridge.find_cli_command(args.backend)
    if selected and Path(selected[-1]).resolve() != Path(result["path"]).resolve():
        print(bridge.terminal_text(f"当前仍使用 {selected[-1]}"))
    return 0


def render_backend(bridge, row):
    authentication = {
        "signed_in": "已登录", "signed_out": "需要登录", "api_key": "API Key",
        "token": "访问令牌", "external": "外部认证", "unknown": "登录状态未知",
    }
    origin = {"path": "现有安装", "managed": "Ox 托管", "missing": "未找到"}
    labels = [row["label"], row.get("version"), row.get("architecture"), origin.get(row["source"], row["source"])]
    if row["found"] and row["startup"]["state"] == "ready":
        labels.append(authentication.get(row.get("authentication"), "登录状态未知"))
    print(bridge.terminal_text(" · ".join(filter(None, labels))))
    for field in ("path", "diagnostic"):
        if row.get(field):
            print("  " + bridge.terminal_text(str(row[field])))
    for item in row["installations"]:
        if item["source"] == "managed" and not item["selected"]:
            print("  " + bridge.terminal_text(f'Ox 托管 {item["version"]} · {item["path"]}'))


def request_route(bridge, uri, token, lease, fields, *, optional=False):
    try:
        return bridge.local_project_command(uri, token, lease, fields)
    except bridge.SessionOperationError as exc:
        if exc.code == "invalid_route" and "provider_profiles" in fields:
            # Older project Hosts accept the same lookup without capability negotiation.
            legacy = {key: value for key, value in fields.items() if key != "provider_profiles"}
            return request_route(bridge, uri, token, lease, legacy, optional=optional)
        if exc.code == "invalid_action":
            if optional:
                return {"route": None}
            raise bridge.SessionOperationError(exc.status, exc.code,
                                               "当前项目 Host 版本较旧。退出打开此项目的界面和终端后重试。") from None
        raise


def route_failure(args, message, *, code="route_command_failed", status=None):
    if getattr(args, "json", False):
        result = {"ok": False, "code": code, "error": message}
        if status is not None:
            result["status"] = status
        print(json.dumps(result), file=sys.stderr)
    else:
        print(message, file=sys.stderr)
    return 2


def route_label(route):
    profile = f' · {route["profile"]}' if route["profile"] != "official" else ""
    return f'{route["name"]} · {route["backend"]} · {route["model"] or "CLI 默认模型"}{profile}'


def route_command(bridge, uri, token, lease, args):
    fields = {"action": f"route.{args.action}"}
    for key in ("name", "backend", "model", "profile", "make_default"):
        value = getattr(args, key, None)
        if value is not None:
            fields[key] = value
    try:
        result = request_route(bridge, uri, token, lease, fields)
    except bridge.SessionOperationError as exc:
        return route_failure(args, str(exc), code=exc.code, status=exc.status)
    if args.action == "profiles":
        if args.json:
            print(json.dumps(result["profiles"], ensure_ascii=False))
        else:
            for profile in result["profiles"]:
                print(bridge.terminal_text(f'{profile["id"]} · {profile["source"]}'))
        return 0
    if getattr(args, "json", False):
        print(json.dumps({"routes": result["routes"], "default": result["default"]}, ensure_ascii=False))
    elif not result["routes"]:
        print("本项目还没有路由。")
    else:
        for route in result["routes"]:
            status = " · 默认" if route["name"] == result["default"] else ""
            print(bridge.terminal_text(route_label(route) + status))
    return 0


def select_project_route(bridge, routes, cwd, view):
    """Return a route name, an empty string for the backend menu, or None to exit."""
    page_size = 4 if view is not None and view.width < 40 else 6
    pages = (len(routes) + page_size - 1) // page_size
    page = 0
    while True:
        start = page * page_size
        end = min(start + page_size, len(routes))
        heading = f"选择项目路由 · {page + 1}/{pages}"
        if view is None:
            print(heading, bridge.terminal_text(str(cwd)).replace("\n", " "), sep="\n", file=sys.stderr)
        else:
            view.heading(heading)
            view.meta((str(cwd),))
        for index, route in enumerate(routes[start:end], start + 1):
            label = route_label(route)
            if view is None:
                print(f"  {index}. {bridge.terminal_text(label)}", file=sys.stderr)
            else:
                view.option(f"{index}.", label)
        choices = ["输入本页编号"]
        if page + 1 < pages:
            choices.append("n 下一页")
        if page:
            choices.append("p 上一页")
        choices.extend(("0 选择后端", "回车退出"))
        bridge.terminal_notice(sys.stderr, view, "，".join(choices) + "。")
        try:
            if view is None:
                print("路由 › ", end="", file=sys.stderr, flush=True)
                value = input()
            else:
                value = view.prompt("  路由 ❯ ")
        except EOFError:
            return None
        selection = value.strip().lower()
        if not selection:
            return None
        if selection == "0":
            return ""
        if selection == "n" and page + 1 < pages:
            page += 1
            continue
        if selection == "p" and page:
            page -= 1
            continue
        if len(selection) <= 3 and selection.isascii() and selection.isdecimal():
            index = int(selection)
            if start < index <= end:
                return routes[index - 1]["name"]
        bridge.terminal_notice(sys.stderr, view, "请输入本页编号或选择提示中的操作。", mark="!")


def show_chat_context(bridge, view, uri, token, args, cwd, route, sid, *, requested=False):
    backend, model, profile = args.harness, args.model, args.profile
    turns = None
    approvals = args.approve_tools
    if sid:
        receipt = bridge.terminal_json(uri, token, "GET", f"/v1/sessions/{sid}")
        session = receipt.get("session")
        if not isinstance(session, dict) or session.get("session_id") != sid:
            raise ValueError("Host 未返回所选会话。请核对项目与会话 ID。")
        backend, model, profile = (session.get(key) for key in ("harness", "model", "provider_profile"))
        recorded_cwd = session.get("cwd")
        if isinstance(recorded_cwd, str) and recorded_cwd:
            cwd = recorded_cwd
        turns = session.get("turn_count")
        turns = turns if type(turns) is int and turns >= 0 else None
        settings = session.get("terminal_settings")
        if isinstance(settings, dict):
            approvals = settings.get("interactive_permissions") is True
    backend_label = bridge.CAPABILITIES.get(backend, {}).get("label", backend) if isinstance(backend, str) else None
    if requested:
        fields = (("工作区", cwd), ("后端", backend_label or "未指定"), ("模型", model or "CLI 默认模型"),
                  ("Provider", profile or "official"), ("会话 ID", sid or "尚未创建"))
        module = bridge.desktop_module("ox_tui")
        columns = shutil.get_terminal_size().columns
        with suppress(OSError):
            columns = os.get_terminal_size(sys.stderr.fileno()).columns or columns
        width = view.width if view is not None else max(12, min(columns - 1, 88))
        if module is not None:
            lines = module.context_lines(fields, width)
        else:
            lines = (label + "  " + bridge.terminal_text(str(value)).replace("\n", " ")
                     for label, value in fields)
        print("当前会话", *lines, sep="\n", file=sys.stderr, flush=True)
        return
    view.context(cwd, backend=backend_label or "未指定", model=model or "CLI 默认模型",
                 profile=profile or "official", route=route, sid=sid, turns=turns,
                 attachments=len(args.attach), approvals=approvals)


def gateway_command(bridge, args):
    module = bridge.desktop_module("ox_model_gateway")
    credentials = bridge.desktop_module("ox_gateway_credentials")
    if not (module and credentials):
        raise ValueError("找不到模型网关组件。请重新解压完整的桌面包。")
    if args.action == "init-token":
        created = credentials.init_token()
        print("已创建本机网关令牌。" if created else "本机网关令牌已就绪。")
        return 0
    if args.action == "auth-token":
        if sys.stdout.isatty():
            raise ValueError("令牌由 Codex 认证程序读取。")
        print(module.codex_route_token(args.url, credentials.read_token))
        return 0
    args.config = args.config or module.config_path()
    if args.action == "profile":
        profiles = bridge.desktop_module("ox_native_profiles")
        if profiles is None or not profiles.PROFILE_NAME.fullmatch(args.name) or args.name == "official":
            raise ValueError("请输入有效的 Codex 配置名称，official 用于原生默认配置。")
        config = module.load_config(args.config, profile_only=True)
        content = module.codex_profile(config, args.provider, args.model, credentials.ENV_NAME)
        directory = profiles.profile_directory("codex")
        directory.mkdir(mode=0o700, parents=True, exist_ok=True)
        destination = directory / (args.name + ".config.toml")
        with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", newline="\n",
                                         dir=directory, delete=False) as stream:
            draft = Path(stream.name)
            try:
                stream.write(content)
                stream.close()
                os.link(draft, destination)
            except FileExistsError:
                if (destination.is_symlink() or not destination.is_file()
                        or destination.stat().st_size != len(content.encode("utf-8"))
                        or destination.read_bytes() != content.encode("utf-8")):
                    raise ValueError("同名 Codex 配置已存在。请选择其他名称。") from None
            finally:
                stream.close()
                draft.unlink(missing_ok=True)
        print(f"Codex 配置 {args.name} 已就绪。")
        return 0
    protocol = bridge.desktop_module("ox_gateway_protocol")
    replay = bridge.desktop_module("ox_gateway_replay")
    if not (protocol and replay):
        raise ValueError("找不到模型网关组件。请重新解压完整的桌面包。")

    def read_token():
        if args.action == "serve":
            credentials.init_token()
        return credentials.read_token()

    return module.run(args, protocol=protocol, receipts=replay.ReplayStore(), read_token=read_token)


def main(argv=None):
    if sys.version_info < (3, 10):
        print("Ox 需要 Python 3.10 或更新版本。", file=sys.stderr)
        return 2
    values = sys.argv[1:] if argv is None else argv
    parser = argparse.ArgumentParser(prog="ox", description="在当前项目与 CLI 会话对话。")
    parser.add_argument("--version", action="store_true")
    parser.add_argument("--shell-paths", choices=["install", "remove"], help=argparse.SUPPRESS)
    commands = parser.add_subparsers(dest="command")
    commands.add_parser("doctor", help="检查 Python、CLI 与原生登录状态")
    if os.name == "nt":
        register = commands.add_parser("register", help="注册当前用户的 ox 命令")
        register.add_argument("--remove", action="store_true")
    backend = commands.add_parser("backend", help="查看、安装或登录 CLI")
    backends = backend.add_subparsers(dest="action", required=True)
    inventory = backends.add_parser("list", help="查看安装与登录状态")
    output = inventory.add_mutually_exclusive_group()
    output.add_argument("--json", action="store_true")
    output.add_argument("--ids", action="store_true", help="只列出已安装的后端 ID")
    for action in ("install", "upgrade", "repair", "rollback", "login"):
        operation = backends.add_parser(action)
        options = ("codex", "claude", "opencode", "kiro") if action == "login" else ("codex", "claude", "opencode")
        operation.add_argument("backend", choices=options)
        if action == "install":
            operation.description = "使用 PATH 中可运行的 CLI，或安装 Ox 托管版本。"
            operation.add_argument("--managed", action="store_true", help="安装 Ox 托管版本")
            operation.add_argument("--version", dest="backend_version", metavar="版本", help="安装指定的托管版本")
    route = commands.add_parser("route", help="管理当前项目的后端和模型")
    routes = route.add_subparsers(dest="action", required=True)
    route_json_help = "成功时向标准输出写入 JSON，失败时向标准错误写入 JSON"
    route_list = routes.add_parser("list", help="查看项目路由")
    route_list.add_argument("--json", action="store_true", help=route_json_help)
    profile_list = routes.add_parser("profiles", help="列出 CLI 可用的 Provider 配置")
    profile_list.add_argument("-b", "--backend", required=True)
    profile_list.add_argument("--json", action="store_true", help=route_json_help)
    route_set = routes.add_parser("set", help="保存项目路由")
    route_set.add_argument("name")
    route_set.add_argument("-b", "--backend", required=True)
    route_set.add_argument("--model")
    route_set.add_argument("--profile", help="配置名称，用 ox route profiles 查看")
    route_set.add_argument("--default", dest="make_default", action=argparse.BooleanOptionalAction)
    route_set.add_argument("--json", action="store_true", help=route_json_help)
    route_remove = routes.add_parser("remove", help="移除项目路由")
    route_remove.add_argument("name")
    route_remove.add_argument("--json", action="store_true", help=route_json_help)
    gateway = commands.add_parser("gateway", help="管理本机模型网关")
    gateway.add_argument("--config", type=Path, metavar="文件")
    gateway_actions = gateway.add_subparsers(dest="action", required=True)
    for action in ("check", "serve"):
        gateway_actions.add_parser(action).add_argument(
            "--config", type=Path, metavar="文件", default=argparse.SUPPRESS)
    gateway_actions.add_parser("init-token", help="生成当前用户的网关令牌")
    gateway_profile = gateway_actions.add_parser("profile", help="从网关路由生成命名 Codex 配置")
    gateway_profile.add_argument("name")
    gateway_profile.add_argument("--provider", required=True, metavar="路由")
    gateway_profile.add_argument("--model", metavar="别名")
    gateway_profile.add_argument("--config", type=Path, metavar="文件", default=argparse.SUPPRESS)
    gateway_actions.add_parser("auth-token").add_argument("--url", required=True)
    chat = commands.add_parser("chat", help="开始或恢复项目会话")
    chat.add_argument("-b", "--backend", dest="harness",
                      help="选择已安装的 CLI，例如 codex、claude、opencode、kiro")
    chat.add_argument("--model", help="选择新会话的模型 ID")
    chat.add_argument("--route", help="选择当前项目已保存的路由")
    chat.add_argument("--profile", help="本次会话使用的 Provider 配置")
    chat.add_argument("--resume", metavar="会话 ID", help="恢复已有的 Ox Host 会话")
    chat.add_argument("--attach", action="append", default=[], metavar="文件")
    chat.add_argument("--approve-tools", action="store_true", help="用 OpenCode ACP 接收工具审批")
    args = parser.parse_args(values or ["chat"])
    view = None
    interactive = False
    try:
        if args.command == "register":
            register_windows_command(args.remove)
            return 0
        if args.shell_paths and sys.platform.startswith("linux"):
            return register_linux_path(remove=args.shell_paths == "remove")
        bridge = load_bridge()
        if args.version:
            print(f"Ox Host {bridge.BRIDGE_VERSION}")
            return 0
        if args.command == "doctor":
            return doctor(bridge)
        if args.command == "backend":
            return backend_command(bridge, args)
        if args.command == "gateway":
            return gateway_command(bridge, args)
        if args.command not in ("chat", "route"):
            parser.print_help()
            return 0
        if args.command == "chat" and args.resume is not None and (
                args.harness is not None or args.model is not None or args.route is not None or
                args.profile is not None or args.approve_tools):
            parser.error("--resume 使用原会话的 CLI、模型和 Provider 配置。")
        if args.command == "chat":
            if args.harness and args.harness not in bridge.ProjectRoutes.backends:
                parser.error("请选择 ox backend list 中的 CLI。")
            if args.resume is not None:
                args.resume = args.resume.strip()
                if not args.resume or not bridge.SESSION_ID_RE.fullmatch(args.resume):
                    parser.error("请输入终端显示的 oxs_ 会话 ID。")
            if args.profile is not None and not bridge.valid_provider_profile(args.profile):
                parser.error("Provider 配置名称无效。")
        cwd = Path.cwd().resolve(strict=True)
        state = project_state(desktop_home(), cwd)
        interactive = args.command == "chat" and sys.stdin.isatty()
        editor = None
        input_adapter = None
        if interactive:
            module = bridge.desktop_module("ox_tui")
            if module is not None:
                view = module.TerminalView.create(sys.stdin, sys.stdout, sys.stderr)
            if view is not None:
                view.title()
            if sys.stdout.isatty():
                editor = prepare_readline(view, bracketed_terminal=module is not None and module.supports_vt(sys.stdout))
            else:
                # input() uses cooked input when its output is redirected.
                editor = (None, False, False)
            readline, gnu_readline, bracketed_paste = editor
            if module is not None and gnu_readline:
                input_adapter = module.ReadlineInput.create(readline, sys.stdin.fileno(), bracketed_paste, bridge.MAX_TEXT)
        with bridge.open_local_project(
                state, state / "token", cwd, search_path=os.environ.get("PATH")) as (uri, token, lease):
            if args.command == "route":
                return route_command(bridge, uri, token, lease, args)
            route_name = ""
            if not args.resume:
                fields = {"action": "route.resolve", "provider_profiles": True}
                overrides = {key: value for key, value in (("name", args.route), ("backend", args.harness),
                                                          ("model", args.model), ("profile", args.profile))
                             if value is not None}
                fields.update(overrides)
                try:
                    selected = request_route(bridge, uri, token, lease, fields, optional=args.route is None)["route"]
                    if interactive and selected is None and not overrides and not args.approve_tools:
                        saved = request_route(bridge, uri, token, lease, {"action": "route.list"}, optional=True)
                        if routes := saved.get("routes"):
                            name = select_project_route(bridge, routes, cwd, view)
                            if name is None:
                                return 0
                            if name:
                                selected = request_route(bridge, uri, token, lease, {**fields, "name": name})["route"]
                except bridge.SessionOperationError as exc:
                    raise ValueError(str(exc)) from None
                if selected:
                    args.harness, args.model, args.profile = selected["backend"], selected["model"], selected["profile"]
                    route_name = selected["name"]
                    if view is None and route_name:
                        profile = f' · {args.profile}' if args.profile != "official" else ""
                        print(bridge.terminal_text(f'项目路由 {route_name} · {args.harness} · '
                              f'{args.model or "CLI 默认模型"}{profile}'), file=sys.stderr)
            if args.harness and args.harness not in bridge.terminal_backends(uri, token):
                raise ValueError("项目 Host 找不到所选 CLI。请运行 ox doctor 检查安装和 PATH。")
            if interactive and not args.resume:
                choose_backend = args.harness is None
                while True:
                    args.harness = args.harness or bridge.select_terminal_backend(
                        uri, token, sys.stdin, sys.stderr, presentation=view,
                        read_choice=partial(read_choice, readline, input_adapter, view, case_insensitive=True),
                        project=True)
                    if not args.harness:
                        return 0
                    if args.model is None and args.profile in (None, "official"):
                        model = select_model(bridge, uri, token, args.harness, cwd, view,
                                             readline=readline, input_adapter=input_adapter,
                                             allow_back=choose_backend)
                        if model is None:
                            return 0
                        if model is _BACK_TO_BACKENDS:
                            args.harness = None
                            continue
                        args.model = model
                    break
            if args.profile not in (None, "official") and args.harness:
                profiles = request_route(bridge, uri, token, lease, {
                    "action": "route.profiles", "backend": args.harness,
                })["profiles"]
                if not any(row["id"] == args.profile for row in profiles):
                    raise ValueError("找不到所选的 Provider 配置。请运行 ox route profiles 查看可用配置。")
            if args.approve_tools and args.harness != "opencode":
                raise ValueError("--approve-tools 用于新建 OpenCode 会话。")
            if not interactive and args.resume is None and not args.harness:
                raise ValueError("管道输入请用 ox chat --backend <后端>，或用 ox chat --resume <会话 ID> 继续已有会话。")
            args.chat = uri.geturl()
            args.workdir = None  # use the work directory owned by this project Host
            args.share = args.sync = args.live_sync = True
            active_sid = args.resume
            active_turn = None
            context = partial(show_chat_context, bridge, view, uri, token, args, cwd, route_name)

            def remember_session(sid):
                nonlocal active_sid
                active_sid = sid

            def remember_turn(sid, turn_id):
                nonlocal active_sid, active_turn
                active_sid = sid
                active_turn = turn_id

            def reconnect_project_host(sid):
                try:
                    info = bridge.local_project_connection(state, state / "token")
                    if info is None:
                        return None
                    next_uri, next_token = info
                    with bridge.terminal_request(next_uri, next_token, "GET", f"/v1/sessions/{sid}") as resp:
                        bridge.check_chat_response(resp, 200)
                    args.chat = next_uri.geturl()
                    return next_uri, next_token
                except (OSError, ValueError, http.client.HTTPException):
                    return None

            def report_context():
                context(active_sid, requested=True)

            if view is not None:
                context(active_sid)
            prev_sigterm = None
            if hasattr(signal, "SIGTERM"):
                def _on_sigterm(_signum, _frame):
                    raise _ClientTerminated()
                prev_sigterm = signal.signal(signal.SIGTERM, _on_sigterm)
            try:
                with ExitStack() as cleanup:
                    read = remember_prompt = hold_draft = None
                    if interactive:
                        history = History(state)
                        cleanup.callback(history.discard_draft)
                        editor_terminal = partial(module.editor_terminal, sys.stdin, sys.stderr) if module else nullcontext
                        read, remember_prompt, hold_draft = prompt_reader(
                            history, bridge, view, editor, input_adapter, editor_terminal, report_context, args.attach,
                            active_session=lambda: active_sid)
                    bridge.chat_from_terminal(args, token, sys.stdin, sys.stdout, sys.stderr,
                                              read_prompt=read, presentation=view, on_session_created=remember_session,
                                              on_prompt_ready=remember_prompt, on_attachment_error=hold_draft,
                                              on_turn_started=remember_turn, reconnect_host=reconnect_project_host)
            except _ClientTerminated:
                if view is not None:
                    view.end()
                print(
                    f"客户端已终止（SIGTERM），已提交的主机轮次未被停止：session={active_sid or '-'} turn={active_turn or '-'}；"
                    f"如需取消请执行 DELETE /v1/sessions/{active_sid or '<sid>'}/turns/{active_turn or '<turn>'} 或用 ox chat --resume {active_sid or '<sid>'} 接续。",
                    file=sys.stderr,
                )
                return 143
            except BrokenPipeError:
                if view is not None:
                    view.end()
                with suppress(BrokenPipeError, OSError):
                    print(
                        f"下游读取端已关闭（BrokenPipe），已提交的主机轮次不会被取消：session={active_sid or '-'} turn={active_turn or '-'}；"
                        f"完成后可按原轮次 ID 查询或用 ox chat --resume {active_sid or '<sid>'} 接续。",
                        file=sys.stderr,
                    )
                with suppress(OSError):
                    sys.stdout = open(os.devnull, "w")
                return 120
            finally:
                if prev_sigterm is not None:
                    signal.signal(signal.SIGTERM, prev_sigterm)
    except KeyboardInterrupt:
        if view is not None:
            view.end()
        return 130
    except (OSError, ValueError, sqlite3.Error, http.client.HTTPException) as exc:
        if args.command == "route":
            return route_failure(args, str(exc))
        if view is None:
            message = str(exc)
            print(bridge.terminal_text(message) if interactive else message, file=sys.stderr)
        else:
            view.notice(str(exc), mark="!")
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
