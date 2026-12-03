"""Inline presentation for the Ox project terminal."""

from contextlib import contextmanager, suppress
from itertools import zip_longest
import os
from pathlib import Path
import re
import select
import shutil
import signal
import subprocess
import unicodedata

from ox_harness_bridge import DisplayText


COMMANDS = (
    (":help", "查看命令和快捷键", "快捷键"),
    (":context", "查看当前会话", "会话信息"),
    (":cat", "查看扣尾", "查看扣尾"),
    (":multi", "逐行写入草稿", "多行草稿"),
    (":history", "输入历史，可接页码或关键词", "输入历史"),
    (":edit [编号]", "打开编辑器，或编辑指定历史草稿", "草稿"),
    (":attach", "处理首条消息的附件", "附件"),
    (":exit", "退出当前对话", "退出"),
)

# 扣尾的单色点阵待机帧，16 列 × 6 行。
_MASCOT_FRAME = (
    " " * 16,
    " ⢰⢶⡄ ⢀⣰⣦⣤⠤⠤⠤⡀   ",
    " ⢸⠇⣿⣾⣿⣿⣿⣿⣤⣀⡀⠈⠱⣠ ",
    " ⣾⣏⣹⣿⣉⣿⣿⣿⣿⣿⣿⣤⣤⣿⣧",
    " ⠘⣻⣿⣾⣿⣿⣿⣿⣿⣿⣿⠿⢫⣿⣿",
    "  ⠙⠛⠛⠻⢿⣿⣿⣏⣽⣃⠽⠿⠻⠃",
)

_MASCOT_FRAMES = (
    _MASCOT_FRAME,
    _MASCOT_FRAME[:3] + (" ⣾⣟⣛⣿⣛⣻⣿⣿⣿⣿⣿⣤⣤⣿⣧",) + _MASCOT_FRAME[4:],
    _MASCOT_FRAME[:3] + (" ⣾⣟⢟⣿⡻⣻⣿⣿⣿⣿⣿⣤⣤⣿⣧",) + _MASCOT_FRAME[4:],
    (
        " " * 16,
        " ⢸⡻⣆ ⢀⣼⣧⣤⠤⠤⠤⡀   ",
        " ⢸⣃⣿⣿⣿⣿⣿⣿⣤⣀⡀⠈⠱⣠ ",
        " ⢿⣧⣼⢿⣤⣿⣿⣿⣿⣿⣿⣤⣤⣿⣧",
        " ⠈⣹⣿⣿⣿⣿⣿⣿⣿⣿⣿⠿⢫⣿⣿",
        "  ⠙⠛⠛⠻⢿⣿⣿⣏⣽⣃⠽⠿⠻⠃",
    ),
    (
        " ⢀⣀   ⢀⡀        ",
        " ⢸⡝⣧⣀⣀⣾⣧⣤⠤⠤⠤⡀   ",
        " ⣸⡥⢿⣿⠿⣿⣿⣿⣤⣀⡀⠈⠱⣠ ",
        " ⢻⣷⣾⣻⣶⣿⣿⣿⣿⣿⣿⣤⣤⣿⣧",
        "  ⢈⣽⣿⣿⣿⣿⣿⣿⣿⣿⠿⢫⣿⣿",
        "  ⠈⠛⠛⠋⠟⣿⣿⣏⣽⣃⠽⠿⠻⠃",
    ),
    (
        " ⢀⣀   ⢀⡀        ",
        " ⢸⡝⣧⣀⣀⣾⣧⣤⠤⠤⠤⡀   ",
        " ⣸⣥⣿⣿⣿⣿⣿⣿⣤⣀⡀⠈⠱⣠ ",
        " ⢻⣷⣶⣻⣶⣾⣿⣿⣿⣿⣿⣤⣤⣿⣧",
        "  ⢈⣽⣿⣿⣿⣿⣿⣿⣿⣿⠿⢫⣿⣿",
        "  ⠈⠛⠛⠋⠟⣿⣿⣏⣽⣃⠽⠿⠻⠃",
    ),
    (
        " " * 16,
        " ⢸⡻⣆ ⢀⣼⣧⣤⠤⠤⠤⡀   ",
        " ⢸⣃⣿⣿⣿⣿⣿⣿⣤⣀⡀⠈⠱⣠ ",
        " ⢿⣯⣭⢿⣭⣽⣿⣿⣿⣿⣿⣤⣤⣿⣧",
        " ⠈⢙⣿⣿⣿⣿⣿⣿⣿⣿⣿⠿⢫⣿⣿",
        "  ⠈⠛⠛⠋⠟⣿⣿⣏⣽⣃⠽⠿⠻⠃",
    ),
    _MASCOT_FRAME[:3] + (
        " ⣾⣟⢟⣿⡻⣻⣿⣿⣿⣿⣿⣤⣤⣿⣧",
        " ⠘⢻⣿⣾⣿⣿⣿⣿⣿⣿⣿⠿⢫⣿⣿",
        "  ⠈⠛⠛⠋⠟⣿⣿⣏⣽⣃⠽⠿⠻⠃",
    ),
)
# 帧索引与停留秒数。相邻重复帧共用一次绘制。
_MASCOT_PLAYBACK = (
    (0, .8), (1, .05), (2, .1), (1, .05), (0, .55),
    (3, .05), (4, .7), (5, .05), (4, .35), (6, .05), (7, .95),
)

_MARKER_PREFIX = re.compile(r" {0,3}(?:#{1,6}|`+|~+)?")
_HEADING = re.compile(r" {0,3}#{1,6} ")
_FENCE = re.compile(r" {0,3}(`{3,}|~{3,})")
_FENCE_CLOSE = re.compile(r" {0,3}(`{3,}|~{3,})[ \t]*\n?")
_TOOL_NOTICE_LIMIT = 12
_JOIN_CONTROLS = "\u200c\u200d"


class ReadlineInput:
    """Keep bracketed paste bytes and history selection available to the chat prompt."""

    start = b"\x1b[200~"
    end = b"\x1b[201~"

    @classmethod
    def create(cls, readline, fd, bracketed, max_text):
        if os.name != "posix":
            return None
        try:
            return cls(readline, fd, bracketed, max_text)
        except (AttributeError, ImportError, OSError, ValueError):
            return None

    def __init__(self, readline, fd, bracketed, max_text):
        import ctypes

        self.native = native = ctypes.CDLL(readline.__file__)
        self.history_length = readline.get_current_history_length
        native.where_history.argtypes = ()
        native.where_history.restype = ctypes.c_int
        self.fd = fd
        self.limit = max_text * 4 + len(self.end)
        self.keymaps = ()
        self.complete = None
        if not bracketed:
            return

        pointer = ctypes.c_void_p
        native.rl_get_keymap_by_name.argtypes = (ctypes.c_char_p,)
        native.rl_get_keymap_by_name.restype = pointer
        native.rl_function_of_keyseq.argtypes = (ctypes.c_char_p, pointer, ctypes.POINTER(ctypes.c_int))
        native.rl_function_of_keyseq.restype = pointer
        native.rl_bind_keyseq_in_map.argtypes = (ctypes.c_char_p, pointer, pointer)
        native.rl_insert_text.argtypes = (ctypes.c_char_p,)
        native.rl_variable_value.argtypes = (ctypes.c_char_p,)
        native.rl_variable_value.restype = ctypes.c_char_p
        self.default = ctypes.cast(native.rl_bracketed_paste_begin, pointer).value
        self.complete = ctypes.cast(native.rl_complete, pointer).value
        self.done = ctypes.c_int.in_dll(native, "rl_done")
        self.mark = ctypes.c_int.in_dll(native, "rl_mark")
        self.point = ctypes.c_int.in_dll(native, "rl_point")
        self.activate_mark = getattr(native, "rl_activate_mark", None)
        if self.activate_mark:
            self.activate_mark.argtypes = ()
            self.activate_mark.restype = None
        callback = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_int, ctypes.c_int)
        self.callback = callback(self.paste)
        self.binding = ctypes.cast(self.callback, pointer).value
        self.kind = ctypes.c_int()
        self.kind_pointer = ctypes.pointer(self.kind)
        self.keymaps = tuple(filter(None, (native.rl_get_keymap_by_name(name)
                                           for name in (b"emacs", b"vi-insert", b"vi-move"))))

    def key_function(self, keymap, key):
        address = self.native.rl_function_of_keyseq(key, keymap, self.kind_pointer)
        return address if self.kind.value == 0 else None  # Readline's ISFUNC

    def supports_paste(self):
        return any(self.key_function(keymap, self.start) == self.default for keymap in self.keymaps)

    @contextmanager
    def bind_key(self, key, replacement, *, original=None):
        modified = []
        try:
            for keymap in self.keymaps:
                previous = self.key_function(keymap, key)
                if (previous is not None and previous != replacement and original in (None, previous)
                        and self.native.rl_bind_keyseq_in_map(key, replacement, keymap) == 0):
                    modified.append((keymap, previous))
            yield
        finally:
            for keymap, previous in modified:
                if self.key_function(keymap, key) == replacement:
                    self.native.rl_bind_keyseq_in_map(key, previous, keymap)

    def selection_tab(self):
        return self.bind_key(b"\t", self.complete)

    def read(self, reader, prefix):
        self.pasted = False
        self.error = None
        if self.keymaps:
            with self.bind_key(self.start, self.binding, original=self.default):
                line = reader(prefix)
        else:
            line = reader(prefix)
        if self.error is not None:
            raise self.error
        return line, self.pasted or self.native.where_history() < self.history_length()

    def paste(self, _count, _key):
        # Read only through the closing marker so a queued Enter stays with Readline.
        data = bytearray()
        overflow = False
        try:
            while not data.endswith(self.end):
                char = os.read(self.fd, 1)
                if not char:
                    raise EOFError
                data.extend(char)
                if overflow or len(data) > self.limit:
                    overflow = True
                    del data[:-len(self.end)]
            if overflow:
                raise ValueError("消息超过长度上限。")
            text = bytes(data[:-len(self.end)]).replace(b"\r\n", b"\n").replace(b"\r", b"\n")
            if b"\0" in text:
                raise ValueError("粘贴内容含有空字符。")
            if text:
                self.pasted = True
                self.mark.value = self.point.value
                self.native.rl_insert_text(text)
                if self.activate_mark and self.native.rl_variable_value(b"enable-active-region") == b"on":
                    self.activate_mark()
        except (EOFError, KeyboardInterrupt, OSError, ValueError) as exc:
            self.error = exc
            self.done.value = 1
        return 0


def display_text(value):
    return DisplayText().feed(str(value), final=True)


def tool_name(value):
    return display_text(value).replace("\n", " ").replace("\t", " ").strip()[:96]


def cell_width(char):
    if char in _JOIN_CONTROLS or unicodedata.category(char) in ("Mn", "Me"):
        return 0
    return 2 if unicodedata.east_asian_width(char) in ("W", "F") else 1


def text_spans(text):
    """Keep combining marks, joined symbols and flag pairs with their base characters."""
    if text.isascii():
        yield from text
        return
    start = 0
    for index in range(1, len(text)):
        char = text[index]
        flags = (index == start + 1 and "\U0001f1e6" <= text[start] <= "\U0001f1ff"
                 and "\U0001f1e6" <= char <= "\U0001f1ff")
        if (char in _JOIN_CONTROLS or text[index - 1] == "\u200d" or flags
                or unicodedata.category(char).startswith("M") or "\U0001f3fb" <= char <= "\U0001f3ff"):
            continue
        yield text[start:index]
        start = index
    if text:
        yield text[start:]


def span_width(span, measure):
    if len(span) == 1:
        return measure(span)
    cells = [measure(char) for char in span]
    if ("\u200d" in span or "\U0001f3fb" <= span[-1] <= "\U0001f3ff") and all(
            unicodedata.category(char) in ("So", "Sk") for char, size in zip(span, cells) if size):
        return max(cells)
    return sum(cells)


def columns(text):
    return sum(span_width(span, cell_width) for span in text_spans(text))


def conservative_cell_width(char):
    if char == "\t":
        return 8
    if char in "\ufe0f\u20e3":
        return 1
    cells = cell_width(char)
    return 2 if cells == 1 and unicodedata.east_asian_width(char) == "A" else cells


def fit(text, width, *, measure=cell_width):
    if sum(span_width(span, measure) for span in text_spans(text)) <= width:
        return text
    end = 0
    remaining = width - measure("…")
    for span in text_spans(text):
        remaining -= span_width(span, measure)
        if remaining < 0:
            break
        end += len(span)
    return text[:end] + "…"


def wrapped(text, width):
    """按终端列数换行，保留审批详情中的空格、换行及完整内容。"""
    for line in text.expandtabs(4).split("\n"):
        start = offset = size = 0
        for span in text_spans(line):
            cells = span_width(span, cell_width)
            if offset > start and size + cells > width:
                yield line[start:offset]
                start, size = offset, 0
            size += cells
            offset += len(span)
        yield line[start:]


def context_lines(fields, width):
    label_width = max(columns(label) for label, _ in fields)
    for label, value in fields:
        value = display_text(value).replace("\n", " ").expandtabs(4)
        prefix = label + " " * (label_width - columns(label) + 2)
        if columns(prefix + value) <= width:
            yield prefix + value
        else:
            yield label
            yield from (" " + line for line in wrapped(value, width - 1))


def supports_vt(stream):
    if os.name != "nt":
        return os.environ.get("TERM", "dumb") not in ("", "dumb", "unknown")
    import ctypes
    from ctypes import wintypes
    import msvcrt

    mode = wintypes.DWORD()
    handle = wintypes.HANDLE(msvcrt.get_osfhandle(stream.fileno()))
    return ctypes.windll.kernel32.GetConsoleMode(handle, ctypes.byref(mode)) and mode.value & 4


def tmux_alternate_screen(terminal):
    pane = os.environ.get("TMUX_PANE", "")
    server = os.environ.get("TMUX", "").rsplit(",", 2)
    if not re.fullmatch(r"%[0-9]+", pane) or len(server) != 3 or not os.path.isabs(server[0]):
        return None
    tmux = shutil.which("tmux")
    if tmux is None:
        return None
    try:
        result = subprocess.run(
            [tmux, "-S", server[0], "display-message", "-p", "-t", pane, "#{pane_id}\t#{pane_tty}\t#{alternate_on}"],
            stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True,
            timeout=.3, check=True,
        )
    except (OSError, subprocess.SubprocessError, UnicodeError):
        return None
    fields = result.stdout.rstrip("\n").split("\t")
    if fields == [pane, terminal, "1"]:
        return True
    if fields == [pane, terminal, "0"]:
        return False
    return None


@contextmanager
def editor_terminal(input_stream, status):
    if os.name != "posix" or not (input_stream.isatty() and status.isatty()):
        yield
        return

    import termios

    attributes = None
    with suppress(OSError, termios.error):
        fd = input_stream.fileno()
        terminal = os.ttyname(fd)
        if terminal == os.ttyname(status.fileno()):
            attributes = termios.tcgetattr(fd)
    if attributes is None:
        yield
        return

    alternate = tmux_alternate_screen(terminal) if supports_vt(status) else None
    try:
        yield
    finally:
        with suppress(OSError, termios.error):
            termios.tcsetattr(fd, termios.TCSANOW, attributes)
        if alternate is not None:
            current = tmux_alternate_screen(terminal)
            if current is not None and current != alternate:
                with suppress(OSError):
                    status.write("\x1b[?1049h" if alternate else "\x1b[?1049l")
                    status.flush()


def styled(text, sgr):
    return f"\x1b[{sgr}m{text}\x1b[0m" if text and sgr and "NO_COLOR" not in os.environ else text


@contextmanager
def _mascot_keyboard(stream):
    if os.name != "posix":
        yield None
        return
    import termios
    import tty

    try:
        fd = stream.fileno()
        settings = termios.tcgetattr(fd)
    except (OSError, termios.error):
        yield None
        return
    if not settings[3] & termios.ISIG or settings[6][termios.VINTR] != b"\x03":
        yield None
        return
    try:
        try:
            tty.setcbreak(fd, termios.TCSANOW)
        except (OSError, termios.error):
            yield None
        else:
            yield fd
    finally:
        with suppress(OSError, termios.error):
            termios.tcsetattr(fd, termios.TCSANOW, settings)


class Answer:
    """突出 Markdown 标题和代码围栏，普通回复文本逐段输出。"""

    def __init__(self, accent):
        self.clean = DisplayText()
        self.accent = accent
        self.prefix = ""
        self.style = None
        self.fence = ""
        self.at_margin = True
        self.margin = "  "
        self.line_width = 0

    def feed(self, value, *, end=False):
        text = self.prefix + self.clean.feed(value, final=end)
        self.prefix = ""
        parts = []
        for line in text.splitlines(keepends=True):
            newline = line.endswith("\n")
            if self.style is None:
                fence = _FENCE_CLOSE.fullmatch(line) if self.fence else _FENCE.match(line)
                prefix = _MARKER_PREFIX.fullmatch(line) or (self.fence and fence)
                if not newline and not end and len(line) <= 128 and prefix:
                    self.prefix = line
                    break
                if self.fence and not newline and not end:
                    fence = None
                self.margin = "" if self.fence or fence or line.startswith(("    ", "\t")) else "  "
                if fence and (not self.fence or fence[1].startswith(self.fence)):
                    self.fence = "" if self.fence else fence[1]
                    self.style = self.accent
                else:
                    heading = _HEADING.match(line) if not self.fence else None
                    self.style = "1" if heading else ""
                    if heading:
                        if "NO_COLOR" in os.environ:
                            self.margin = ""
                        else:
                            line = line[heading.end():]
            body = line.removesuffix("\n")
            if body:
                if self.at_margin:
                    parts.append(self.margin)
                    self.line_width = len(self.margin)
                    self.at_margin = False
                parts.append(styled(body, self.style))
                self.line_width += sum(map(conservative_cell_width, body))
            if newline:
                parts.append("\n")
                self.style = None
                self.at_margin = True
                self.line_width = 0
        return "".join(parts)


class TerminalView:
    command_names = tuple(command.partition(" ")[0] for command, _, _ in COMMANDS)

    @classmethod
    def create(cls, input_stream, output, status, *, minimum_width=24):
        if (not all(stream.isatty() for stream in (input_stream, output, status))
                or not supports_vt(output) or not supports_vt(status)):
            return None
        if os.name != "nt" and os.ttyname(output.fileno()) != os.ttyname(status.fileno()):
            return None
        view = cls(input_stream, output, status)
        return view if view.width >= minimum_width else None

    def __init__(self, input_stream, output, status):
        self.input, self.output, self.status = input_stream, output, status
        self.color = "NO_COLOR" not in os.environ
        term = os.environ.get("TERM", "")
        background = os.environ.get("COLORFGBG", "").rsplit(";", 1)[-1]
        light = background in ("7", "15")
        if os.environ.get("COLORTERM", "").lower() in ("truecolor", "24bit"):
            self.accent = "38;2;143;75;42" if light else "38;2;196;121;75"
        else:
            self.accent = ("38;5;130" if light else "38;5;173") if "256color" in term else "33"
        self.answer = None
        self.response_started = False
        self.line_open = False
        self.stage_text = ""
        self.stage_cells = 0
        self._stage_below_size = None
        self._stage_resize_previous = None
        self.active_tools = {}
        self.tool_notices = []
        self.extra_tool_notices = {}

    @property
    def terminal_size(self):
        try:
            size = os.get_terminal_size(self.status.fileno())
        except OSError:
            return shutil.get_terminal_size()
        if size.columns and size.lines:
            return size
        fallback = shutil.get_terminal_size()
        return os.terminal_size((size.columns or fallback.columns, size.lines or fallback.lines))

    @property
    def width(self):
        return max(12, min(self.terminal_size.columns - 1, 88))

    def ink(self, text):
        return styled(text, self.accent)

    def write(self, text):
        self.status.write(text)
        self.status.flush()

    @property
    def short_intro(self):
        # 窄栏的细节和快捷键会多占几行，给首个输入提示留一行。
        return self.terminal_size.lines < (14 if self.width < 60 else 10)

    def title(self):
        heading = self.ink("▌") + "  " + styled("Ox", "1") + "   项目对话"
        if self.short_intro:
            self.write("  " + heading + "\n")
        else:
            self.write("\n  " + heading + "\n" + "  " + self.ink("─" * (self.width - 4)) + "\n")

    def context(self, cwd, *, backend, model, profile, route, sid, turns, attachments, approvals):
        path = Path(cwd)
        if path.is_relative_to(home := Path.home()):
            path = Path("~") / path.relative_to(home)
        backend_model = f"{backend}  /  {model}"
        provider = f"Provider {profile}"
        session = f"会话 {sid}" if sid else "新会话"
        extras = [session]
        if turns is not None:
            extras.append(f"已保存 {turns} 轮对话")
        if route:
            extras.append(f"路由 {route}")
        if attachments:
            extras.append(f"待发附件 {attachments} 个")
        if approvals:
            extras.append("启用工具审批")
        short = self.short_intro
        if short or self.width < 60:
            location = display_text(str(path)).replace("\n", " ").expandtabs(4)
            width = self.width - 2
            if short and columns(location) > width:
                leaf = display_text(path.name).replace("\n", " ").expandtabs(4)
                location = fit(f"…/{leaf}", width)
            identity = display_text(f"{backend} / {model}").replace("\n", " ").expandtabs(4)
            identities = (identity,) if columns(identity) <= width else (backend, model)
            self.meta((location,), indent="  ")
            self.meta(identities, indent="  ")
            self.meta((provider, *extras), indent="  ")
            return

        groups = ((str(path),), (backend_model, provider), extras)
        if not sid and self._mascot_context(groups):
            return
        for items in groups:
            self.meta(items)

    def _mascot_context(self, groups):
        size = self.terminal_size
        if size.columns < 64 or size.lines < 18 or not self._mascot_available:
            return False
        indent, gap = "     ", "   "
        width = min(size.columns - 1, 88) - len(indent) - len(gap) - len(_MASCOT_FRAME[0])
        rows = [row for items in groups for row in self._meta_rows(items, width)]
        if len(rows) > len(_MASCOT_FRAME):
            return False
        lines = []
        for row, pixels in zip_longest(rows, _MASCOT_FRAME, fillvalue=""):
            padding = " " * (width - columns(row))
            lines.append(indent + row + padding + gap + pixels + "\n")
        self.write("".join(lines))
        return True

    @property
    def _mascot_available(self):
        encoding = (getattr(self.status, "encoding", None) or "").lower().replace("-", "")
        return encoding in ("utf8", "cp65001") and os.environ.get("OX_NO_MASCOT") != "1"

    def show_mascot(self):
        size = self.terminal_size
        if size.columns < 20 or size.lines < 8 or not self._mascot_available:
            return False
        if size.columns >= 40 and size.lines >= 10 and os.environ.get("OX_REDUCE_MOTION") != "1":
            with _mascot_keyboard(self.input) as fd:
                if fd is not None:
                    self._play_mascot(fd, size)
                    return True
        self.heading("扣尾")
        self.write(self._mascot_rows(_MASCOT_FRAME))
        return True

    @staticmethod
    def _mascot_rows(frame):
        return "".join("  " + row + "\n" for row in frame)

    def _play_mascot(self, fd, size):
        self.heading("扣尾 · Ctrl+C 停止")
        for index, (picture, delay) in enumerate(_MASCOT_PLAYBACK):
            if self.terminal_size != size:
                return
            frame = _MASCOT_FRAMES[picture]
            above = f"\x1b[{len(frame)}A\r" if index else ""
            self.write(above + self._mascot_rows(frame))
            # Leave queued bytes for the next chat prompt.
            if select.select([fd], [], [], delay)[0]:
                return

    @staticmethod
    def _meta_rows(items, width):
        row = ""
        for value in items:
            value = display_text(value).replace("\n", " ").expandtabs(4)
            combined = row + "   ·   " + value if row else value
            if row and columns(combined) > width:
                yield row
                row = ""
            elif row:
                row = combined
                continue
            *extra, row = wrapped(value, width)
            yield from extra
        if row:
            yield row

    def meta(self, items, *, indent="     "):
        for row in self._meta_rows(items, self.width - len(indent)):
            self.write(indent + row + "\n")

    def hints(self, editing):
        if self.short_intro:
            self.write("  " + styled(":help", "1") + " 命令   " + styled(":context", "1") + "\n")
            return
        items = [(":help", "命令"), (":multi", "多行")]
        if editing:
            items.extend((("Tab", "补全"), ("↑↓", "历史")))
        self.write("\n")
        row = []
        size = 2
        for key, label in items:
            width = columns(key + " " + label) + (3 if row else 0)
            if row and size + width > self.width:
                self.write("  " + "   ".join(row) + "\n")
                row = []
                size = 2
                width -= 3
            row.append(styled(key, "1") + " " + label)
            size += width
        self.write("  " + "   ".join(row) + "\n\n")

    def help(self, editing, *, completion=True, notes=()):
        options = list(COMMANDS)
        if editing:
            options.append(("↑ / ↓", "浏览历史", "浏览历史"))
            if completion:
                options.append(("Tab", "补全命令和历史编号", "补全命令"))
        options.append(("Ctrl+C", "放弃草稿或停止本轮", "取消/停止"))
        if os.name != "nt":
            options.append(("Ctrl+D", "在空输入时退出", "空行退出"))

        width = self.width
        compact = width < 36
        self.heading("输入帮助")
        for command, summary, short in options:
            if not compact:
                self.option(command, summary, width=13)
            elif columns(command) + columns(short) + 1 <= width:
                self.write(styled(command, "1") + " " + short + "\n")
            else:
                self.write(styled(command, "1") + "\n")
                for line in wrapped(short, width - 1):
                    self.write(" " + line + "\n")
        self.write("\n")
        for note, short_lines in notes:
            if compact:
                self.write("\n".join(short_lines) + "\n")
            else:
                self.notice(note)

    def option(self, label, value, *, width=4):
        label = display_text(label)
        column = "  " + label + " " * max(1, width - columns(label))
        lines = wrapped(display_text(value), self.width - columns(column))
        self.write(styled(column, "1") + next(lines) + "\n" +
                   "".join(" " * columns(column) + line + "\n" for line in lines))

    def history_item(self, ident, first, lines):
        label = str(ident)
        suffix = f"  ·  {lines} 行" if lines > 1 else ""
        text = display_text(first).expandtabs(4)
        self.option(label, fit(text, self.width - max(len(label) + 1, 6) - 2 - columns(suffix)) + suffix, width=6)

    def heading(self, label, *, compact=False):
        self.write(("" if compact else "\n") + "  " + self.ink("──") + "  " + styled(label, "1") + "\n")

    def prompt(self, prefix="  你 ❯ ", *, readline_colors=False):
        if readline_colors and self.color:
            prefix = f"\x01\x1b[1m\x02{prefix}\x01\x1b[0m\x02"
        return input(prefix)

    def _watch_stage_resize(self, size):
        winch = getattr(signal, "SIGWINCH", None)
        if winch is None:
            return
        previous = signal.getsignal(winch)
        if previous is None:
            return

        def resized(signum, frame):
            # 终端可能在两个分片之间缩小后恢复，尺寸相同也需要重画。
            self._stage_below_size = None
            if callable(previous):
                previous(signum, frame)

        try:
            if os.tcgetpgrp(self.status.fileno()) != os.getpgrp():
                return
            self._stage_below_size = size
            signal.signal(winch, resized)
        except (OSError, ValueError):
            self._stage_below_size = None
        else:
            self._stage_resize_previous = previous

    def clear_stage(self):
        self._stage_below_size = None
        if self._stage_resize_previous is not None:
            signal.signal(signal.SIGWINCH, self._stage_resize_previous)
            self._stage_resize_previous = None
        if self.stage_text:
            size = self.terminal_size
            erase = "\x1b[J" if self.stage_cells > size.columns else "\x1b[2K"
            if self.line_open:
                if size.lines > 1:
                    self.write_stage_row(erase)
            else:
                self.write("\r" + erase)
            self.stage_text = ""

    def write_stage_row(self, row):
        # IND 在终端底部滚动一行，并保持正文所在列。
        self.write("\x1bD\x1b7\r" + row + "\x1b8\x1b[A")

    def finish_answer(self):
        self.clear_stage()
        if self.answer is not None:
            last = self.answer.feed("", end=True)
            if last or self.line_open:
                self.output.write(last + "\n")
                self.output.flush()
            self.answer = None
        self.line_open = False

    def stage(self, text="", *, prefer_tools=True):
        count = len(self.active_tools) if prefer_tools else 0
        if count == 1:
            name = next(iter(self.active_tools.values()))
            text = f"执行工具  {name}".rstrip()
        elif count:
            text = f"{count} 个工具执行中"
        if self.stage_text == text:
            return
        self.clear_stage()
        if not text:
            return
        size = self.terminal_size
        width = min(size.columns - 1, 88)
        if width < 12 or (self.line_open and (self.answer.line_width >= width - 1 or size.lines < 2)):
            return
        label = fit(text, width - 5, measure=conservative_cell_width)
        row = "  " + self.ink("┊") + " " + label
        if self.line_open:
            self._watch_stage_resize(size)
            self.write_stage_row(row)
        else:
            self.write(row + "\r")
        self.stage_text = text
        self.stage_cells = 5 + sum(map(conservative_cell_width, label))

    def notice(self, text, *, mark="·"):
        self.finish_answer()
        lines = wrapped(display_text(text), self.width - 4)
        self.write("  " + self.ink(mark) + " " + next(lines) + "\n" +
                   "".join("    " + line + "\n" for line in lines))

    def begin(self):
        self.response_started = False
        self.stage("正在准备本轮")

    def tool_notice(self, label, name, mark):
        text = f"{label}  {name}".rstrip()
        if self.answer is None and not self.response_started:
            self.notice(text, mark=mark)
        elif len(self.tool_notices) < _TOOL_NOTICE_LIMIT:
            self.tool_notices.append((text, mark))
        else:
            key = (label, mark)
            self.extra_tool_notices[key] = self.extra_tool_notices.get(key, 0) + 1

    def tool_call(self, ident, name):
        name = tool_name(name)
        if isinstance(ident, str) and ident:
            self.active_tools[ident] = name
            self.stage()
        else:
            self.tool_notice("工具调用", name, "◇")

    def tool_result(self, ident, name, failed):
        previous = self.active_tools.pop(ident, "") if isinstance(ident, str) else ""
        label, mark = ("工具失败", "!") if failed else ("工具完成", "✓")
        self.tool_notice(label, tool_name(name) or previous, mark)
        self.stage("工具已返回，等待回复" if self.response_started else "")

    def reply(self, value, *, final=False):
        if self.answer is None:
            self.answer = Answer(self.accent)
        text = self.answer.feed(value, end=final)
        if text:
            # 同一终端行内追加正文时，保留下方的工具状态。
            size = self._stage_below_size
            same_row = (
                not final and self.active_tools and size is not None
                and "\n" not in text
                and self.answer.line_width < min(size.columns - 1, 88) - 1
                and size == self.terminal_size
                and self._stage_below_size is not None
            )
            if not same_row:
                self.clear_stage()
            if not self.response_started:
                self.heading("Ox")
                self.response_started = True
            self.output.write(text)
            self.output.flush()
            self.line_open = not text.endswith("\n")
        if self.active_tools and not final:
            self.stage()

    def final_reply(self, value):
        self.finish_answer()
        self.heading("最终回复")
        self.response_started = True
        self.reply(value, final=True)

    def end(self):
        self.finish_answer()
        for text, mark in self.tool_notices:
            self.notice(text, mark=mark)
        self.tool_notices.clear()
        for (label, mark), count in self.extra_tool_notices.items():
            self.notice(f"另有 {count} 项{label}", mark=mark)
        self.extra_tool_notices.clear()
        for name in self.active_tools.values():
            self.notice(f"工具结果待确认  {name}".rstrip(), mark="◇")
        self.active_tools.clear()
        self.write("\n")

    def approval(self, title, detail):
        self.finish_answer()
        self.heading("工具审批")
        for block in (title, detail):
            if block:
                self.write("".join("  " + line + "\n" for line in wrapped(display_text(block), self.width - 2)))
        options = (("[y]", "允许本次"), ("[n] [Enter]", "默认拒绝"))
        inline = "  " + "    ".join(styled(key, "1") + " " + action for key, action in options) + "  ❯ "
        if columns(display_text(inline)) <= self.width:
            self.write(inline)
            prompt = ""
        else:
            for key, action in options:
                self.option(key, action)
            prompt = "  选择 ❯ "
        try:
            return self.prompt(prompt).strip().lower() == "y"
        except EOFError:
            self.write("\n")
            return False
