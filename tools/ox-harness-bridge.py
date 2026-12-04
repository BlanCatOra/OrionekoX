#!/usr/bin/env python3
"""OrionekoX host-side harness bridge.

The bridge runs alongside the CLI in the phone's Linux container or on a
separate host. It exposes an authenticated HTTP/NDJSON protocol:

    POST   /v1/pairing/redeem            {code, name} -> independent device Bearer token
    GET    /v1/host-identity?nonce=<hex>  proof for an independently paired device
    GET    /v1/workspaces               available working directories selected by the host operator
    GET    /v1/backends                 installed CLI identifiers
           X-Ox-Backend-Diagnostics: 1 adds diagnostics for CLI startup and login.
    POST   /v1/backends/<id>/models     project model catalog for {cwd}
    GET    /v1/sessions/<id>/continuations?after=N  explicitly handed-off terminal turns
    GET    /v1/health                   optional X-Ox-Health-Harness selects one backend
    POST   /v1/sessions                 {harness, cwd, model, agent, system}
    GET    /v1/sessions/<id>
    PUT    /v1/sessions/<id>/attachments/<id>  raw streaming body + X-Ox-* metadata
    GET    /v1/sessions/<id>/attachments/<id>  -> verified session-owned receipt
    POST   /v1/sessions/<id>/turns      {text, attachments, memory_context}  -> NDJSON
           Local GUI owner: X-Ox-Gui-Owner-Turn: 1 publishes a turn if its conversation is shared.
    GET    /v1/sessions/<id>/turns/<turn>?after=<sequence>
    DELETE /v1/sessions/<id>/turns/<turn>
    GET    /v1/sessions/<id>/turn-requests/<request>?after=<sequence>
    DELETE /v1/sessions/<id>/turn-requests/<request>
    POST / DELETE /v1/sessions/<id>/turns/<turn>/watch   create or revoke a viewing code
    POST   /v1/watch                       {code, after, final_tail?}  -> public turn events
    GET / POST / DELETE /v1/sessions/<id>/gui-share   managed project owner publication
    GET    /v1/gui-shares                      paired project discovery
    GET    /v1/gui-link                        paired device and GUI origin
    POST / DELETE /v1/gui-link                 {alternate_id} -> issue a link ticket or revoke the alternate
    POST   /v1/gui-link/accept                 {link_ticket} from the alternate credential
    POST   /v1/sessions/<alias>/gui-history    {receipt, after}
    POST   /v1/sessions/<alias>/gui-activity   {receipt, known?, wait_ms?}
    POST   /v1/sessions/<alias>/gui-replay    {receipt, turn_id}  -> NDJSON
    POST   /v1/sessions/<alias>/gui-attachment  {receipt, turn_id, attachment_id}  -> bytes
    POST   /v1/sessions/<alias>/gui-continuations  {receipt, after, turn_id, text, interactive_permissions?}  -> NDJSON
           With an attachment: application/octet-stream, X-Ox-Input-Bytes, then
           that many JSON bytes (including an attachment manifest) and the file.
    POST   /v1/sessions/<alias>/gui-permission  {receipt, turn_id, approval_id, decision}
    POST   /v1/sessions/<id>/compact
    DELETE /v1/sessions/<id>

Each harness keeps its own native session: Claude/CommandCode use
--session-id/--resume, OpenCode uses --session, OpenClaw uses a Gateway
session id. The bridge never invents a successful turn or compact. Errors
from the CLI/provider are returned as error events with the CLI's own text.

The bridge binds to loopback and uses the Python standard library by default.
LAN discovery requires zeroconf and an explicit --host IPv4 address.
"""

from __future__ import annotations

import argparse
import asyncio
import base64
import functools
import hmac
import http.client
import hashlib
import importlib.util
import io
import ipaddress
import json
import math
import mimetypes
import os
import re
import secrets
import select
import shutil
import signal
import socket
import stat
import subprocess
import sys
import tempfile
import threading
import time
import traceback
import urllib.error
import urllib.parse
import urllib.request
import uuid
from collections import deque
from concurrent.futures import ThreadPoolExecutor
from contextvars import ContextVar, copy_context
from contextlib import ExitStack, closing, contextmanager
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import NamedTuple

BRIDGE_VERSION = "0.61.65"
PROTOCOL_VERSION = 1
OPENCODE_APPROVAL_MODE = "ox-approval"
KIRO_MIN_VERSION = (2, 36, 0)
KIRO_MIN_VERSION_TEXT = ".".join(map(str, KIRO_MIN_VERSION))
LAN_SERVICE_TYPE = "_ox-harness._tcp.local."
HARNESSES = (
    "claude", "commandcode", "opencode", "openclaw",
    "hermes", "codebuddy", "dsh", "pi", "generic", "agy", "codex", "grok", "kiro",
    "fake",
)

# 通用 CLI harness 的启动模板。
#
# 每个条目：
#   binary  —— 在 PATH 里找的可执行名
#   args    —— 参数模板，{prompt} / {model} / {session} 会被替换
#   resume  —— 续会话时追加的参数模板（{session} 替换）
#   stream  —— 输出格式：jsonl（逐行 JSON）/ json（整块 JSON）/ text（纯文本）
#
# 模板是「最小可用」——真实 CLI 的参数各家不同，用户可以在
# 设置里覆盖（generic 就是给这个用的）。
CLI_TEMPLATES = {
    "codebuddy": {
        "binary": "codebuddy",
        "args": ["-p", "{prompt}", "--output-format", "jsonl"],
        "resume": ["--resume", "{session}"],
        "stream": "jsonl",
    },
    "generic": {
        "binary": "",          # 用户必须自己填
        "args": ["{prompt}"],
        "resume": [],
        "stream": "text",
    },
}
MAX_TEXT = 1_000_000
CONTINUATION_ACTIVITY_LIMIT = 32
CONTINUATION_TOOL_NAME = re.compile(r"[A-Za-z0-9_.:-]{1,96}")
MAX_UPLOAD_IMAGE = 16 * 1024 * 1024
MAX_UPLOAD_FILE = 64 * 1024 * 1024
MAX_UPLOAD_TOTAL = 128 * 1024 * 1024
MAX_UPLOAD_COUNT = 8
MAX_ATTACHMENT = 12 * 1024 * 1024
MAX_ATTACHMENTS_TOTAL = 32 * 1024 * 1024
MAX_SYSTEM = 64_000
MAX_BODY = 64 * 1024 * 1024
SESSION_ID_RE = re.compile(r"^oxs_[0-9a-f]{16}$")
SESSION_ROUTE = re.compile(r"^/v1/sessions/(oxs_[0-9a-f]{16})(?:/|\?|$)")
TURN_REPLAY_ROUTE = re.compile(r"/v1/sessions/([^/]+)/(turns|turn-requests)/([a-f0-9]{32})")
WATCH_PATH = re.compile(r"/v1/sessions/(oxs_[0-9a-f]{16})/turns/([0-9a-f]{32})/watch")
GUI_SHARE_PATH = re.compile(r"/v1/sessions/(oxs_[0-9a-f]{16})/gui-share")
GUI_SHARED_SESSION_PATH = re.compile(
    r"/v1/sessions/(oxg_[0-9a-f]{32})/(gui-continuations|gui-history|gui-activity|gui-replay|gui-attachment|gui-permission)")
WORKSPACE_CONTROL = re.compile(r"[\x00-\x1f\x7f-\x9f\u2028\u2029\ud800-\udfff]")
NATIVE_ID_RE = re.compile(r"^[A-Za-z0-9_.:@/-]{1,256}$")

STATE_DIR = Path(os.environ.get(
    "OX_BRIDGE_STATE_DIR",
    Path.home() / ".local" / "state" / "orionekox-harness-bridge"))
REGISTRY_FILE = STATE_DIR / "sessions.json"


def log(message: str) -> None:
    stamp = time.strftime("%Y-%m-%d %H:%M:%S")
    sys.stderr.write(f"{stamp} {message}\n")
    sys.stderr.flush()


def clip(value, limit: int) -> str:
    text = "" if value is None else str(value)
    return text if len(text) <= limit else text[:limit] + "…"


def sanitize_name(name: str, fallback: str) -> str:
    base = os.path.basename(name or fallback)
    base = re.sub(r"[^A-Za-z0-9._-]+", "_", base).strip("._")
    return (base or fallback)[:120]


class Session:
    def __init__(self, sid: str, harness: str, cwd: str, model: str = "",
                 agent: str = "", system: str = "", permission_mode: str = "", terminal_sync=None,
                 *, provider_profile="", provider_stamp=""):
        self.id = sid
        self.harness = harness
        self.cwd = cwd
        self.model = model
        self.agent = agent
        self.system = system
        self.permission_mode = permission_mode
        self.terminal_sync = terminal_sync
        self.provider_profile = provider_profile
        self.provider_stamp = provider_stamp
        self.native_adopted = False
        self.native_source = ""
        self.native_source_identity = ""
        self.gui_share_only = False
        self.native = ""
        self.native_ready = False
        self.claude_start_pending = False
        self.claude_native_pending = False
        self.openclaw_key = ""
        # 2026-11-12：通用 CLI harness 的二进制路径覆盖。
        # generic 必须填；其他 harness 可选（覆盖 PATH 里的默认）。
        self.binary_override = ""
        self.last_context = {}
        self.uploads = {}
        self.upload_lock = threading.Lock()
        self.created = int(time.time())
        self.last_used = self.created
        self.turn_count = 0
        self.lock = threading.Lock()

    def to_json(self) -> dict:
        return {
            "id": self.id, "harness": self.harness, "cwd": self.cwd,
            "model": self.model, "agent": self.agent, "system": self.system,
            "permission_mode": self.permission_mode, "native": self.native,
            "native_ready": self.native_ready, "terminal_sync": self.terminal_sync,
            "native_adopted": self.native_adopted,
            **({"claude_start_pending": self.claude_start_pending}
               if self.harness == "claude" and self.claude_start_pending is not None else {}),
            **({"claude_native_pending": self.claude_native_pending}
               if self.harness == "claude" and self.provider_profile and self.claude_native_pending is not None else {}),
            **({"native_source": self.native_source} if self.native_source else {}),
            **({"native_source_identity": self.native_source_identity} if self.native_source_identity else {}),
            "gui_share_only": self.gui_share_only,
            "openclaw_key": self.openclaw_key,
            "binary_override": self.binary_override,
            "last_context": self.last_context, "created": self.created,
            "last_used": self.last_used, "turn_count": self.turn_count,
            **({"provider_profile": self.provider_profile, "provider_stamp": self.provider_stamp}
               if self.provider_profile else {}),
            "uploads": dict(self.uploads),
        }

    @classmethod
    def from_json(cls, obj: dict) -> "Session":
        s = cls(obj["id"], obj["harness"], obj.get("cwd") or str(Path.home()),
                obj.get("model", ""), obj.get("agent", ""),
                obj.get("system", ""), obj.get("permission_mode", ""),
                provider_profile=obj.get("provider_profile", ""), provider_stamp=obj.get("provider_stamp", ""))
        if (not isinstance(s.provider_profile, str) or not isinstance(s.provider_stamp, str) or
                bool(s.provider_profile) != bool(s.provider_stamp) or
                (s.provider_profile and (not valid_provider_profile(s.provider_profile) or
                                         not re.fullmatch(r"[0-9a-f]{64}", s.provider_stamp)))):
            raise ValueError("invalid session Provider configuration reference")
        s.native = obj.get("native", "")
        s.native_ready = bool(obj.get("native_ready", False))
        s.claude_start_pending = obj.get("claude_start_pending")
        if s.claude_start_pending is not None and type(s.claude_start_pending) is not bool:
            raise ValueError("invalid Claude startup confirmation state")
        s.claude_native_pending = obj.get("claude_native_pending")
        if s.claude_native_pending is not None and type(s.claude_native_pending) is not bool:
            raise ValueError("invalid Claude native confirmation state")
        s.native_adopted = obj.get("native_adopted", False)
        if type(s.native_adopted) is not bool:
            raise ValueError("invalid native adoption flag")
        s.native_source = obj.get("native_source", "")
        s.native_source_identity = obj.get("native_source_identity", "")
        if not isinstance(s.native_source, str) or not isinstance(s.native_source_identity, str):
            raise ValueError("invalid native transcript path")
        if type(obj.get("terminal_sync")) is bool:
            s.terminal_sync = obj["terminal_sync"]
        s.gui_share_only = obj.get("gui_share_only") is True
        s.openclaw_key = obj.get("openclaw_key", "")
        s.binary_override = obj.get("binary_override", "")
        previous_context = obj.get("last_context")
        s.last_context = dict(previous_context) if isinstance(previous_context, dict) else {}
        if s.harness == "fake":
            # Older fake sessions stored character lengths in token fields.
            for old, new in (("prompt_tokens", "prompt_chars"), ("context_budget", "context_budget_chars")):
                if old in s.last_context:
                    s.last_context[new] = s.last_context.pop(old)
            s.last_context.pop("usage", None)
        s.uploads = obj.get("uploads") or {}
        if not isinstance(s.uploads, dict):
            raise ValueError("invalid upload registry")
        s.created = int(obj.get("created", time.time()))
        s.last_used = int(obj.get("last_used", s.created))
        s.turn_count = int(obj.get("turn_count", 0))
        return s

    def public(self) -> dict:
        return {
            "session_id": self.id, "harness": self.harness,
            "native_session": self.native, "cwd": self.cwd,
            "model": self.model, "agent": self.agent,
            **({"provider_profile": self.provider_profile} if self.provider_profile else {}),
            "turn_count": self.turn_count, "created": self.created,
            "last_used": self.last_used,
        }


def parse_memory_context(value) -> list[dict]:
    if value is None:
        return []
    if not isinstance(value, dict) or set(value) != {"records"}:
        raise ValueError("invalid memory context")
    records = value["records"]
    if not isinstance(records, list) or len(records) > 8:
        raise ValueError("memory context accepts at most eight records")
    added = set()
    content_bytes = 0
    for record in records:
        if not isinstance(record, dict) or set(record) != {"id", "layer", "content"}:
            raise ValueError("invalid memory record")
        ident, layer, content = record["id"], record["layer"], record["content"]
        if (not isinstance(ident, str) or not ident.strip() or
                len(ident.encode()) > 256 or any(ord(char) < 32 or ord(char) == 127 for char in ident)):
            raise ValueError("invalid memory record ID")
        if layer not in ("l0", "l1", "l2"):
            raise ValueError("invalid memory record layer")
        if not isinstance(content, str) or not content.strip():
            raise ValueError("memory record content is empty")
        size = len(content.encode())
        content_bytes += size
        if size > 6000 or content_bytes > 16000:
            raise ValueError("memory context exceeds its size limit")
        identity = (layer, ident)
        if identity in added:
            raise ValueError("duplicate memory record")
        added.add(identity)
    return records


def replace_sibling(source: Path, target: Path) -> None:
    """Commit a sibling rename. Android app processes use renameat."""
    if source.parent != target.parent:
        raise ValueError("atomic commit requires sibling paths")
    if os.name == "nt":
        os.replace(source, target)
        return
    parent_fd = os.open(source.parent, os.O_RDONLY | os.O_DIRECTORY)
    try:
        os.replace(source.name, target.name, src_dir_fd=parent_fd, dst_dir_fd=parent_fd)
    finally:
        os.close(parent_fd)


class Registry:
    def __init__(self, path: Path):
        self.path = path
        # The profile-aware store keeps older Hosts from opening these sessions with the default Provider.
        self.profile_path = path.with_name("provider-sessions.json")
        self._persisted = {}
        self.lock = threading.RLock()
        self.sessions: dict[str, Session] = {}
        self.load()

    def load(self) -> None:
        self._load_path(self.path, profiled=False)
        self._load_path(self.profile_path, profiled=True)

    def _load_path(self, path, *, profiled):
        try:
            raw = json.loads(path.read_text(encoding="utf-8" if os.name == "nt" else None))
            for obj in raw.get("sessions", []):
                try:
                    s = Session.from_json(obj)
                    if (SESSION_ID_RE.match(s.id) and s.harness in HARNESSES
                            and bool(s.provider_profile) == profiled and s.id not in self.sessions):
                        self.sessions[s.id] = s
                except Exception as exc:
                    log(f"registry skip malformed session: {exc}")
        except FileNotFoundError:
            pass
        except Exception as exc:
            log(f"registry load failed: {exc}")

    def save(self) -> None:
        with self.lock:
            self._save_locked()

    def _save_locked(self) -> None:
        normal = []
        profiled = []
        for session in self.sessions.values():
            (profiled if session.provider_profile else normal).append(session.to_json())
        self._write_store(self.path, normal)
        if profiled or self.profile_path in self._persisted or self.profile_path.exists():
            self._write_store(self.profile_path, profiled)

    def _write_store(self, path, records):
        data = json.dumps({"version": 1, "sessions": records}, ensure_ascii=False, indent=2)
        digest = hashlib.sha256(data.encode("utf-8")).digest()
        if self._persisted.get(path) == digest:
            return
        path.parent.mkdir(parents=True, exist_ok=True)
        fd, name = tempfile.mkstemp(prefix=".sessions-", dir=path.parent)
        tmp = Path(name)
        try:
            with os.fdopen(fd, "w", encoding="utf-8" if os.name == "nt" else None) as fh:
                fh.write(data)
                fh.flush()
                os.fsync(fh.fileno())
            replace_sibling(tmp, path)
            self._persisted[path] = digest
        finally:
            tmp.unlink(missing_ok=True)

    def create(self, harness: str, cwd: str, model: str, agent: str,
               system: str, permission_mode: str, terminal_sync=False,
               *, provider_profile="", provider_stamp="") -> Session:
        sid = "oxs_" + uuid.uuid4().hex[:16]
        s = Session(sid, harness, cwd, model, agent, system, permission_mode, terminal_sync,
                    provider_profile=provider_profile, provider_stamp=provider_stamp)
        if harness == "claude":
            s.native = str(uuid.uuid4())
        elif harness == "openclaw":
            s.native = "ox-" + uuid.uuid4().hex[:12]
        with self.lock:
            return self._insert_locked(s)

    def _insert_locked(self, session):
        self.sessions[session.id] = session
        try:
            self._save_locked()
        except BaseException:
            del self.sessions[session.id]
            raise
        return session

    def native_binding(self, harness, cwd, native):
        with self.lock:
            for session in self.sessions.values():
                if session.native != native or session.harness != harness:
                    continue
                if session.cwd != cwd or not session.native_adopted:
                    raise SessionOperationError(409, "native_already_bound",
                                                "this native session already has a Host conversation")
                return session
        return None

    def restrict_gui_share(self, session):
        with self.lock:
            if not session.gui_share_only:
                session.gui_share_only = True
                try:
                    self._save_locked()
                except OSError:
                    session.gui_share_only = False
                    raise SessionOperationError(503, "gui_share_state_unavailable", "Host could not save the GUI access boundary") from None

    def private_gui_native_ids(self, harness, cwd):
        with self.lock:
            return {sess.native for sess in self.sessions.values()
                    if sess.gui_share_only and sess.harness == harness and sess.cwd == cwd}

    def adopt_native(self, harness, cwd, native, model, *, source="", source_identity=""):
        with self.lock:
            existing = self.native_binding(harness, cwd, native)
            if existing is not None:
                if (existing.native_source, existing.native_source_identity) != (source, source_identity):
                    raise SessionOperationError(409, "native_selection_changed",
                                                "the native transcript location changed")
                if harness in ("opencode", "pi") and existing.model != model:
                    previous = existing.model
                    existing.model = model
                    try:
                        self._save_locked()
                    except OSError:
                        existing.model = previous
                        raise SessionOperationError(503, "native_store_unavailable", "could not save the Host conversation")
                return existing
            session = Session("oxs_" + uuid.uuid4().hex[:16], harness, cwd, model,
                              terminal_sync=False)
            session.native = native
            session.native_ready = True
            session.native_adopted = True
            session.native_source = source
            session.native_source_identity = source_identity
            try:
                return self._insert_locked(session)
            except OSError:
                raise SessionOperationError(503, "native_store_unavailable", "could not save the Host conversation")

    def get(self, sid: str) -> Session | None:
        with self.lock:
            return self.sessions.get(sid)

    def delete(self, sid: str) -> bool:
        with self.lock:
            previous = self.sessions.pop(sid, None)
            if previous is None:
                return False
            try:
                self._save_locked()
            except BaseException:
                self.sessions[sid] = previous
                raise
            return True

    def count(self) -> int:
        with self.lock:
            return len(self.sessions)


# --------------------------------------------------------------------------
# deterministic fake harness (tests only; exposed when --enable-fake)


def _describe_attachment(a: dict) -> str:
    """Harness protocol behavior."""
    path = a.get("path") or ""
    name = os.path.basename(path) if path else "?"
    try:
        size = os.path.getsize(path)
    except OSError as exc:
        return f"{name}(unreadable:{type(exc).__name__})"

    if size == 0:
        return f"{name}(empty)"

    try:
        with open(path, "rb") as fh:
            head = fh.read(64)
    except OSError as exc:
        return f"{name}(unreadable:{type(exc).__name__})"

    # PNG: magic + IHDR width/height
    if head[:8] == b"\x89PNG\r\n\x1a\n" and len(head) >= 24:
        w = int.from_bytes(head[16:20], "big")
        h = int.from_bytes(head[20:24], "big")
        return f"{name}(png:{w}x{h},{size}B)"

    # JPEG: FFD8FF, scan SOF segment for width/height
    if head[:3] == b"\xff\xd8\xff":
        try:
            with open(path, "rb") as fh:
                data = fh.read(65536)
            i = 2
            while i + 9 < len(data):
                if data[i] != 0xFF:
                    i += 1
                    continue
                marker = data[i + 1]
                if marker in (0xC0, 0xC1, 0xC2, 0xC3):
                    h = int.from_bytes(data[i + 5:i + 7], "big")
                    w = int.from_bytes(data[i + 7:i + 9], "big")
                    return f"{name}(jpeg:{w}x{h},{size}B)"
                seg = int.from_bytes(data[i + 2:i + 4], "big")
                i += 2 + seg
        except OSError:
            pass
        return f"{name}(jpeg:{size}B)"

    # GIF: GIF87a / GIF89a, little-endian width/height
    if head[:4] == b"GIF8" and len(head) >= 10:
        w = int.from_bytes(head[6:8], "little")
        h = int.from_bytes(head[8:10], "little")
        return f"{name}(gif:{w}x{h},{size}B)"

    # WebP: RIFF....WEBP
    if head[:4] == b"RIFF" and head[8:12] == b"WEBP":
        return f"{name}(webp:{size}B)"

    # Text: decodable as UTF-8 -> first line + line count
    try:
        with open(path, "r", encoding="utf-8") as fh:
            text = fh.read(4096)
        lines_n = text.count("\n") + (1 if text and not text.endswith("\n") else 0)
        first = text.split("\n", 1)[0][:60]
        return f"{name}(text:{lines_n}lines,{size}B,first={first!r})"
    except (UnicodeDecodeError, OSError):
        pass

    # Other: size + first 8 magic bytes
    return f"{name}(bin:{size}B,magic={head[:8].hex()})"



def fake_turn(sess: Session, prompt: str, attachments: list[dict], timeout: int):
    yield {"type": "session", "session_id": sess.id, "native_session": sess.id}
    yield {"type": "status", "state": "thinking", "harness": "fake"}
    yield {"type": "status", "state": "context", "harness": "fake",
           "prompt_chars": len(prompt), "context_budget_chars": 1000,
           "should_compact": len(prompt) > 800}
    if "fail" in prompt:
        yield {"type": "error", "message": "fake harness failure requested by prompt"}
        return
    if "slow" in prompt:
        time.sleep(1.0)
    parts = [f"fake:{prompt}"]
    if attachments:
        descs = []
        for a in attachments:
            descs.append(_describe_attachment(a))
        parts.append("attachments=" + ";".join(descs))
    yield {"type": "text", "text": parts[0]}
    yield {"type": "tool_call", "id": "fake-1", "name": "echo",
           "arguments": json.dumps({"text": prompt[:200]}, ensure_ascii=False)}
    yield {"type": "tool_result", "id": "fake-1", "name": "echo",
           "content": "echo:" + prompt[:200], "is_error": False}
    if len(parts) > 1:
        yield {"type": "text", "text": " " + parts[1]}
    yield {"type": "done", "text": "".join(parts), "native_session": sess.id,
           "exit_code": 0, "transport": "in-process"}


def fake_compact(sess: Session) -> dict:
    return {"ok": True, "harness": "fake", "transport": "in-process",
            "result": "fake compaction completed",
            "native_session": sess.id, "duration_ms": 0}


# --------------------------------------------------------------------------
# Claude Code: print mode + native session id, stream-json


@contextmanager
def system_file_args(system, flag):
    text = system.strip()
    if not text:
        yield []
        return
    with tempfile.TemporaryDirectory(prefix="ox-system-") as directory:
        path = Path(directory) / "instructions.txt"
        path.write_text(text, encoding="utf-8")
        yield [flag, str(path)]


def claude_turn(sess: Session, prompt: str, attachments: list[dict], timeout: int, on_idle=None):
    claude = find_cli("claude")
    if not claude:
        yield {"type": "error", "message": missing_cli_message("claude")}
        return
    first = not sess.native or not sess.native_ready
    cmd = [claude, "-p", "--output-format", "stream-json", "--verbose",
           "--include-partial-messages"]
    verify_result = None
    try:
        if profile := session_provider_file(sess):
            cmd += ["--settings", str(profile)]
        if sess.claude_native_pending:
            first = not claude_native_record_exists(sess, profile)
            if first:
                yield {"type": "status", "state": "native_session_retry", "harness": "claude"}
        elif first and sess.claude_start_pending:
            yield {"type": "status", "state": "native_session_recovering", "harness": "claude"}
            if not claude_native_record_exists(sess, profile):
                raise SessionOperationError(409, "native_state_unavailable",
                                            "未找到原 Claude Code 会话记录。请核对原项目的会话记录后重试。")
            first = False
        if sess.native_adopted:
            source, snapshot = claude_adopted_source(sess, claude, on_idle)
            cmd += ["--resume", str(source)]

            def verify_result(state):
                latest = state.get("claude_reply")
                parts = []
                if state.get("claude_success"):
                    for row in claude_appended_nodes(sess, source, snapshot):
                        if row["type"] != "assistant":
                            continue
                        text = claude_visible_text(row["message"])
                        if text.strip() and not (row.get("isMeta") or row.get("isCompactSummary") or row.get("isApiErrorMessage")):
                            parts.append(text)
                        if row["uuid"] == latest:
                            state["final"] = "\n\n".join(parts)
                            return
                raise SessionOperationError(409, "native_result_unverified",
                                            "Claude Code did not save this reply in the original session")
        elif first:
            cmd += ["--session-id", sess.native]
        else:
            cmd += ["--resume", sess.native]
        if sess.model:
            cmd += ["--model", sess.model]
        if sess.permission_mode:
            cmd += ["--permission-mode", sess.permission_mode]
        elif os.environ.get("OX_BRIDGE_CLAUDE_PERMISSION"):
            cmd += ["--permission-mode", os.environ["OX_BRIDGE_CLAUDE_PERMISSION"]]
        with system_file_args(sess.system, "--append-system-prompt-file") as system_args:
            cmd += [*system_args, "--", prompt]
            yield from run_json_lines(sess, cmd, timeout, "claude", parse_claude_event, on_idle,
                                      verify_result=verify_result)
    except SessionOperationError as exc:
        yield {"type": "error", "code": exc.code, "message": str(exc)}


def token_sum(usage, *keys):
    """Sum native counters only when each requested field is present and valid."""
    if not isinstance(usage, dict):
        return None
    values = [usage.get(key) for key in keys]
    return sum(values) if all(type(value) is int and value >= 0 for value in values) else None


def turn_token_fields(inputs, outputs, *, measured_zero=False):
    # Several CLIs synthesize an all-zero receipt when the model did not report usage.
    if not measured_zero and not (inputs or outputs):
        return {}
    return {name: count for name, count in (("input_tokens", inputs), ("output_tokens", outputs))
            if count is not None}


def claude_input_tokens(usage):
    return token_sum(usage, "input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens")


def check_claude_step_usage(obj, state):
    # The final result can silently sum only the steps that returned usage.
    event = obj.get("event") or {}
    kind = event.get("type")
    if obj.get("parent_tool_use_id") or kind not in ("message_start", "message_delta"):
        return
    event_id = obj.get("uuid")
    if event_id:
        seen = state.setdefault("usage_event_ids", set())
        if event_id in seen:
            return
        seen.add(event_id)
    if kind == "message_start":
        if claude_input_tokens((event.get("message") or {}).get("usage")) is None:
            state["incomplete_input"] = True
        if state.get("awaiting_output"):
            state["incomplete_output"] = True
        state["awaiting_output"] = True
    elif token_sum(event.get("usage"), "output_tokens") is not None:
        state["awaiting_output"] = False


class ClaudeVisibleMessage:
    """Visible blocks from one native message. The CLI also prints a snapshot of each block."""

    def __init__(self, message_id=""):
        self.message_id = message_id
        self.blocks = {}
        self.active = None
        self.confirmed = set()

    def separator(self, index, kind, text):
        if text[:1].isspace():
            return ""
        for key in reversed(self.blocks):
            other_kind, parts = self.blocks[key]
            if key < index and other_kind == kind and parts:
                return "" if parts[-1][-1:].isspace() else "\n\n"
        return ""

    def delta(self, index, kind, text):
        if not isinstance(text, str) or not text or index in self.confirmed:
            return ""
        block_kind, fragments = self.blocks.setdefault(index, (kind, []))
        if block_kind != kind:
            return ""
        self.active = index
        prefix = "" if fragments else self.separator(index, kind, text)
        fragments.append(text)
        return prefix + text

    def snapshot(self, ordinal, single, kind, text):
        if not isinstance(text, str) or not text:
            return ""
        if single and self.active is not None:
            index = self.active
        elif single:
            index = next((key for key, (k, _) in self.blocks.items()
                          if k == kind and key not in self.confirmed), None)
            if index is None:
                index = max(self.blocks, default=-1) + 1
        else:
            index = ordinal
        if index in self.confirmed:
            return ""
        old_kind, fragments = self.blocks.get(index, (kind, []))
        if old_kind != kind:
            return ""
        previous = "".join(fragments)
        prefix = "" if previous else self.separator(index, kind, text)
        self.blocks[index] = (kind, [text])
        self.confirmed.add(index)
        if self.active == index:
            self.active = None
        return prefix + text[len(previous):] if text.startswith(previous) else ""

    def final_text(self):
        chunks = []
        for _, (kind, parts) in sorted(self.blocks.items()):
            if kind == "text" and parts:
                if chunks and not chunks[-1][-1:].isspace() and not parts[0][:1].isspace():
                    chunks.append("\n\n")
                chunks.append("".join(parts))
        return "".join(chunks)


def claude_visible_message(state, message_id="", *, start=False):
    current = state.get("claude_visible")
    if (current is None or start or
            (message_id and current.message_id and current.message_id != message_id)):
        current = state["claude_visible"] = ClaudeVisibleMessage(message_id)
    elif message_id:
        current.message_id = message_id
    return current


def check_claude_resume_frame(obj, state):
    if obj.get("parent_tool_use_id"):
        return
    kind, subtype = obj.get("type"), obj.get("subtype")
    initialized = kind == "system" and subtype == "init"
    different = obj.get("session_id") != state["claude_session"]
    if (kind == "conversation_reset" or
            (initialized and (different or obj.get("cwd") != state["claude_bound_cwd"])) or
            (kind in ("stream_event", "assistant", "user", "result") and
             (different or not state.get("claude_initialized")))):
        raise SessionOperationError(409, "native_selection_changed", "Claude Code returned a different session or directory")
    if initialized:
        state["claude_initialized"] = True
    if kind == "result":
        state["claude_success"] = subtype == "success" and obj.get("is_error") is False
    if kind == "assistant":
        state["claude_reply"] = obj.get("uuid")


def parse_claude_event(obj: dict, state: dict):
    if "claude_bound_cwd" in state:
        check_claude_resume_frame(obj, state)
    t = obj.get("type")
    sid = obj.get("session_id")
    child = obj.get("parent_tool_use_id")
    initialized = t == "system" and obj.get("subtype") == "init"
    if initialized and sid and not child and state.pop("claude_reset_pending", False):
        state["claude_session"] = sid
    if sid and state.setdefault("claude_session", sid) != sid:
        if (state.get("claude_resuming") and not child and
                (initialized or t == "conversation_reset" or
                 (not state["result_seen"] and t in ("stream_event", "assistant", "user", "result")))):
            raise SessionOperationError(409, "native_selection_changed",
                                        "Claude Code 返回的会话与当前接续的会话不一致。请核对原会话后重试。")
        return
    if t == "conversation_reset":
        if not child:
            # The next init carries the resumable session ID. new_conversation_id is distinct.
            state["claude_reset_pending"] = state["conversation_reset"] = True
            state.pop("claude_visible", None)
        return
    if child:
        state["ran_subagent"] = True
    if t == "system":
        if initialized:
            if sid:
                state["native"] = sid
                yield {"type": "session", "session_id": state["session"], "native_session": sid}
            yield {"type": "status", "state": "ready", "harness": "claude",
                   "model": obj.get("model", ""), "tools": len(obj.get("tools", []))}
        elif obj.get("subtype") == "status":
            status = obj.get("status")
            if status:
                yield {"type": "status", "state": status, "harness": "claude"}
    elif t == "stream_event":
        event = obj.get("event") or {}
        check_claude_step_usage(obj, state)
        if obj.get("parent_tool_use_id"):
            return
        kind = event.get("type")
        if kind == "message_start":
            claude_visible_message(state, (event.get("message") or {}).get("id", ""), start=True)
            return
        visible = claude_visible_message(state)
        index = event.get("index", 0)
        if type(index) is not int or index < 0:
            return
        if kind == "content_block_start":
            visible.active = index
        elif kind == "content_block_stop" and visible.active == index:
            visible.active = None
        elif kind == "content_block_delta":
            delta = event.get("delta") or {}
            delta_type = delta.get("type") if isinstance(delta, dict) else None
            field = delta_type.removesuffix("_delta") if delta_type in ("text_delta", "thinking_delta") else None
            if field:
                text = visible.delta(index, field, delta.get(field))
                if text:
                    if field == "text":
                        state["saw_partial"] = True
                        state["text"] += text
                    yield {"type": field, "text": text}
    elif t == "assistant":
        msg = obj.get("message") or {}
        blocks = msg.get("content")
        if not isinstance(blocks, list):
            return
        snapshot_id = obj.get("uuid")
        if isinstance(snapshot_id, str) and snapshot_id:
            seen = state.setdefault("claude_snapshots", set())
            if snapshot_id in seen:
                return
            seen.add(snapshot_id)
        for ordinal, block in enumerate(blocks):
            if not isinstance(block, dict):
                continue
            field = block.get("type")
            if field in ("text", "thinking") and not obj.get("parent_tool_use_id"):
                visible = claude_visible_message(state, msg.get("id", ""))
                text = visible.snapshot(ordinal, len(blocks) == 1, field, block.get(field))
                if text:
                    if field == "text":
                        state["text"] += text
                    yield {"type": field, "text": text}
            elif block.get("type") == "tool_use":
                if block.get("name") in ("Agent", "Task"):
                    state["ran_subagent"] = True
                tid = block.get("id") or ""
                if tid and tid not in state["tools_seen"]:
                    state["tools_seen"].add(tid)
                    state["tool_names"][tid] = block.get("name", "tool")
                    yield {"type": "tool_call", "id": tid,
                           "name": block.get("name", "tool"),
                           "arguments": json.dumps(block.get("input") or {},
                                                   ensure_ascii=False)}
    elif t == "user":
        msg = obj.get("message") or {}
        for block in msg.get("content", []) if isinstance(msg.get("content"), list) else []:
            if isinstance(block, dict) and block.get("type") == "tool_result":
                content = block.get("content")
                if isinstance(content, list):
                    content = "\n".join(
                        c.get("text", "") for c in content if isinstance(c, dict))
                yield {"type": "tool_result", "id": block.get("tool_use_id", ""),
                       "name": state["tool_names"].get(block.get("tool_use_id", ""), "tool"),
                       "content": clip(content, 12_000),
                       "is_error": bool(block.get("is_error"))}
    elif t == "result":
        if obj.get("parent_tool_use_id"):
            return
        sid = obj.get("session_id")
        if sid:
            state["native"] = sid
        text = obj.get("result")
        if not isinstance(text, str):
            text = ""
        body = claude_visible_message(state).final_text()
        # For multiple text blocks, Claude Code's result contains only the last one.
        state["final"] = (body if not obj.get("is_error") and body and
                          (not text or body.endswith(text)) else text or state["text"])
        state["usage"] = obj.get("usage") or {}
        usage = state["usage"]
        state["turn_metrics"] = {} if state.get("ran_subagent") or state.get("conversation_reset") else turn_token_fields(
            None if state.get("incomplete_input") else claude_input_tokens(usage),
            None if state.get("incomplete_output") or state.get("awaiting_output") else
            token_sum(usage, "output_tokens"))
        state["is_error"] = bool(obj.get("is_error"))
        state["error_text"] = text if state["is_error"] else ""
        state["result_seen"] = True
        yield {"type": "status", "state": "finished", "harness": "claude",
               "terminal_reason": obj.get("terminal_reason"),
               "duration_ms": obj.get("duration_ms")}


def claude_compact(sess: Session, timeout: int) -> dict:
    claude = find_cli("claude")
    if not claude:
        return {"ok": False, "harness": "claude", "error": "claude CLI not found"}
    if not sess.native:
        return {"ok": False, "harness": "claude",
                "error": "no native Claude session yet"}
    source, snapshot = claude_adopted_source(sess, claude) if sess.native_adopted else (None, None)
    cmd = [claude, "-p", "--resume", str(source) if source is not None else sess.native,
           "--output-format", "stream-json", "--verbose"]
    if profile := session_provider_file(sess):
        cmd += ["--settings", str(profile)]
    if sess.model:
        cmd += ["--model", sess.model]
    started = time.time()
    try:
        with system_file_args(sess.system, "--append-system-prompt-file") as system_args:
            cmd += [*system_args, "--", "/compact"]
            p = cli_run(cmd, cwd=sess.cwd, capture_output=True, text=True,
                               timeout=timeout)
    except subprocess.TimeoutExpired:
        return {"ok": False, "harness": "claude", "error": "compact timed out"}
    final = ""
    is_error = False
    state = {"claude_session": sess.native, "claude_bound_cwd": sess.cwd}
    for line in p.stdout.splitlines():
        try:
            obj = json.loads(line)
        except Exception:
            continue
        if source is not None:
            check_claude_resume_frame(obj, state)
        if obj.get("type") == "result":
            final = obj.get("result") or ""
            is_error = bool(obj.get("is_error"))
    if p.returncode != 0 and not final:
        return {"ok": False, "harness": "claude", "transport": "print-session",
                "error": clip(p.stderr or f"exit {p.returncode}", 2000)}
    if source is not None and not is_error:
        if not state.get("claude_success") or not any(
                row.get("subtype") == "compact_boundary" for row in claude_appended_nodes(sess, source, snapshot)):
            raise SessionOperationError(409, "native_result_unverified",
                                        "Claude Code did not save compaction in the original session")
    return {"ok": not is_error, "harness": "claude", "transport": "print-session",
            "result": clip(final, 4000),
            "duration_ms": int((time.time() - started) * 1000),
            "native_session": sess.native}


# --------------------------------------------------------------------------
# CommandCode: -p NDJSON + --resume; native compact through interactive PTY


def commandcode_turn(sess: Session, prompt: str, attachments: list[dict], timeout: int, on_idle=None):
    binary = find_cli("commandcode")
    if not binary:
        yield {"type": "error", "message": missing_cli_message("commandcode")}
        return
    cmd = [binary, "-p", prompt, "--output-format", "json",
           "--skip-onboarding", "--no-auto-update"]
    if sess.native and sess.native_ready:
        cmd += ["--resume", sess.native]
    if sess.model:
        cmd += ["-m", sess.model]
    yield from run_json_lines(sess, cmd, timeout, "commandcode",
                              parse_commandcode_event, on_idle)


def parse_commandcode_event(obj: dict, state: dict):
    if obj.get("type") == "result":
        sid = obj.get("sessionId")
        if sid:
            state["native"] = sid
        text = obj.get("finalText") or state["text"]
        state["final"] = text
        state["usage"] = obj.get("usage") or {}
        # CommandCode's print result aggregates AI SDK input/output for this invocation.
        metrics = turn_token_fields(token_sum(state["usage"], "inputTokens"),
                                    token_sum(state["usage"], "outputTokens"))
        state["turn_metrics"] = {} if state.get("awaiting_model_end") else {
            key: count for key, count in metrics.items() if key not in state.get("missing_counts", ())}
        state["result_seen"] = True
        if obj.get("subtype") == "error":
            state["is_error"] = True
            state["error_text"] = obj.get("error") or "CommandCode run failed"
        yield {"type": "status", "state": "finished", "harness": "commandcode",
               "stop_reason": obj.get("stopReason"),
               "duration_ms": obj.get("durationMs")}
        return
    event = obj.get("event") or {}
    et = event.get("type")
    if et == "notice":
        yield {"type": "status", "state": "notice", "harness": "commandcode",
               "message": clip(event.get("message"), 500),
               "level": event.get("level")}
    elif et == "run_start":
        sid = event.get("sessionId")
        if sid:
            state["native"] = sid
            yield {"type": "session", "session_id": state["session"],
                   "native_session": sid}
    elif et == "model_request_start":
        if state.get("awaiting_model_end"):
            state["missing_counts"] = {"input_tokens", "output_tokens"}
        state["awaiting_model_end"] = True
        yield {"type": "status", "state": "thinking", "harness": "commandcode",
               "model": event.get("model", "")}
    elif et == "model_request_end":
        state["awaiting_model_end"] = False
        usage = event.get("usage")
        counts = turn_token_fields(token_sum(usage, "inputTokens"), token_sum(usage, "outputTokens"))
        state.setdefault("missing_counts", set()).update({"input_tokens", "output_tokens"} - counts.keys())
    elif et == "text_delta":
        piece = event.get("delta")
        if piece:
            state["text"] += piece
            yield {"type": "text", "text": piece}
    elif et == "tool_queued":
        tid = event.get("toolCallId") or ""
        name = event.get("toolName") or "tool"
        state["tool_names"][tid] = name
        yield {"type": "tool_call", "id": tid, "name": name,
               "arguments": json.dumps(event.get("input") or {},
                                       ensure_ascii=False)}
    elif et == "tool_running":
        yield {"type": "status", "state": "tool_running", "harness": "commandcode",
               "tool": event.get("toolName"), "description": clip(event.get("description"), 300)}
    elif et == "tool_completed":
        tid = event.get("toolCallId") or ""
        result = event.get("result")
        if not isinstance(result, str):
            result = json.dumps(result, ensure_ascii=False)
        yield {"type": "tool_result", "id": tid,
               "name": event.get("toolName") or state["tool_names"].get(tid, "tool"),
               "content": clip(result, 12_000),
               "is_error": bool(event.get("isError"))}
    elif et == "api_retry":
        yield {"type": "status", "state": "retrying", "harness": "commandcode",
               "attempt": event.get("attempt"),
               "message": clip(event.get("error"), 500)}
    elif et == "run_error":
        err = event.get("error") or {}
        state["is_error"] = True
        state["error_text"] = err.get("message") or "CommandCode run failed"
    elif et == "run_end":
        result = event.get("result") or {}
        if result.get("finalText"):
            state["final"] = result["finalText"]
        state["usage"] = result.get("usage") or state["usage"]
        sid = (result.get("nextState") or {}).get("sessionId")
        if sid:
            state["native"] = sid


def commandcode_compact(sess: Session, timeout: int) -> dict:
    binary = find_cli("commandcode")
    if not binary:
        return {"ok": False, "harness": "commandcode",
                "error": "commandcode CLI not found"}
    if not sess.native:
        return {"ok": False, "harness": "commandcode",
                "error": "no native CommandCode session yet"}
    try:
        import pty
    except ImportError:
        return {"ok": False, "harness": "commandcode",
                "error": "CommandCode compaction requires a POSIX pseudo-terminal"}
    cmd = [binary, "--resume", sess.native, "--skip-onboarding", "--no-auto-update"]
    if sess.model:
        cmd += ["-m", sess.model]
    started = time.time()
    master, slave = pty.openpty()
    proc = None
    output = bytearray()
    try:
        proc = cli_popen(cmd, cwd=sess.cwd, stdin=slave, stdout=slave,
                                stderr=slave, close_fds=True, start_new_session=True,
                                env={**os.environ, "TERM": "xterm-256color"})
        os.close(slave)
        slave = -1
        deadline = time.time() + timeout
        sent = False
        while time.time() < deadline:
            ready, _, _ = select.select([master], [], [], 0.5)
            if ready:
                try:
                    chunk = os.read(master, 65536)
                except OSError:
                    break
                if not chunk:
                    break
                output += chunk
            text = strip_ansi(output.decode("utf-8", "replace"))
            idle_marker = ("输入你的问题" in text or "Type your question" in text
                           or "Ask anything" in text or "What can I help" in text
                           or (time.time() - started > 20 and "❯" in text))
            if not sent and idle_marker:
                time.sleep(1.0)
                os.write(master, b"/compact")
                time.sleep(1.0)
                os.write(master, b"\r")
                sent = True
            if sent and ("对话已经过压缩" in text
                         or "Conversation compacted" in text
                         or "compacted the conversation" in text.lower()
                         or "context compacted" in text.lower()):
                return {"ok": True, "harness": "commandcode", "transport": "pty",
                        "result": clip(text[-600:], 2000),
                        "duration_ms": int((time.time() - started) * 1000),
                        "native_session": sess.native}
            if sent and ("压缩失败" in text or "Failed to compact" in text
                         or "compaction failed" in text.lower()):
                return {"ok": False, "harness": "commandcode", "transport": "pty",
                        "error": clip(text[-800:], 2000)}
        if not sent:
            return {"ok": False, "harness": "commandcode", "transport": "pty",
                    "error": "interactive prompt not reached; /compact not sent",
                    "output": clip(strip_ansi(output.decode("utf-8", "replace"))[-600:], 1500)}
        return {"ok": False, "harness": "commandcode", "transport": "pty",
                "error": "compact did not confirm before timeout"}
    except Exception as exc:
        return {"ok": False, "harness": "commandcode", "transport": "pty",
                "error": f"{type(exc).__name__}: {exc}"}
    finally:
        if slave >= 0:
            os.close(slave)
        if proc is not None and not owned_cli_closed(proc) and proc.poll() is None:
            try:
                os.killpg(os.getpgid(proc.pid), signal.SIGTERM)
            except Exception:
                proc.terminate()
            try:
                proc.wait(timeout=3)
            except Exception:
                proc.kill()
        try:
            os.close(master)
        except OSError:
            pass


# --------------------------------------------------------------------------
# OpenCode: run --format json + --session; compact through its HTTP session API


def opencode_turn(sess: Session, prompt: str, attachments: list[dict], timeout: int, on_idle=None):
    binary = find_cli("opencode")
    if not binary:
        yield {"type": "error", "message": missing_cli_message("opencode")}
        return
    profile = session_provider_file(sess)
    cmd = [binary, "run", "--format", "json", "--auto", "--thinking"]
    if profile:
        cmd += ["--standalone"]
    if sess.model:
        cmd += ["--model", sess.model]
    if sess.native and sess.native_ready:
        cmd += ["--session", sess.native]
    for att in attachments:
        cmd += ["--file", att["path"]]
    cmd += [prompt]
    yield from run_json_lines(sess, cmd, timeout, "opencode",
                              parse_opencode_event, on_idle,
                              env=opencode_provider_env(sess.cwd, profile))


def parse_opencode_event(obj: dict, state: dict):
    sid = obj.get("sessionID")
    if sid:
        if state.setdefault("opencode_session", sid) != sid:
            return
    if sid and sid != state["native"]:
        state["native"] = sid
        state["native_ready"] = True
        yield {"type": "session", "session_id": state["session"],
               "native_session": sid}
    t = obj.get("type")
    part = obj.get("part") or {}
    if t == "step_start":
        if isinstance(part.get("id"), str) and part["id"]:
            state.setdefault("started_steps", set()).add(part["id"])
        if isinstance(part.get("messageID"), str) and part["messageID"]:
            state.setdefault("started_messages", set()).add(part["messageID"])
        yield {"type": "status", "state": "thinking", "harness": "opencode"}
    elif t == "text":
        text = part.get("text") or ""
        if text:
            state["text"] += text
            yield {"type": "text", "text": text}
    elif t == "reasoning":
        text = part.get("text")
        if isinstance(text, str) and text and part.get("sessionID", sid) == sid:
            yield {"type": "thinking", "text": text}
    elif t == "tool_use":
        name = part.get("tool") or "tool"
        if name == "task":
            state["ran_subagent"] = True
        st = part.get("state") or {}
        args = st.get("input") or {}
        tid = st.get("id") or part.get("id") or ""
        yield {"type": "tool_call", "id": tid, "name": name,
               "arguments": json.dumps(args, ensure_ascii=False)}
        if st.get("status") in ("completed", "error"):
            out = st.get("output")
            if out is None:
                out = st.get("metadata") or {}
            if not isinstance(out, str):
                out = json.dumps(out, ensure_ascii=False)
            yield {"type": "tool_result", "id": tid, "name": name,
                   "content": clip(out, 12_000),
                   "is_error": st.get("status") == "error"}
    elif t == "step_finish":
        tokens = part.get("tokens") or {}
        state["usage"] = tokens or state["usage"]
        steps = state.setdefault("finished_steps", {})
        step = part.get("id")
        if not (isinstance(sid, str) and sid and isinstance(step, str) and step
                and part.get("sessionID", sid) == sid):
            state["unidentified_step"] = True
        else:
            if isinstance(part.get("messageID"), str) and part["messageID"]:
                state.setdefault("finished_messages", set()).add(part["messageID"])
            cache = tokens.get("cache") if isinstance(tokens, dict) else None
            plain = token_sum(tokens, "input")
            cached = token_sum(cache, "read", "write")
            amounts = turn_token_fields(plain + cached if plain is not None and cached is not None else None,
                                        token_sum(tokens, "output", "reasoning"))
            if step in steps and steps[step] != amounts:
                # A finished step has one identity. Conflicting receipts cannot be added.
                amounts = {}
            steps[step] = amounts
        yield {"type": "status", "state": "step_finished", "harness": "opencode",
               "usage": tokens}
    elif t == "error":
        err = obj.get("error") or {}
        state["is_error"] = True
        state["error_text"] = err.get("message") or json.dumps(err)[:500]


class OpencodeServer:
    """One private server per working directory, used only for native compact."""

    def __init__(self):
        self.lock = threading.Lock()
        self.servers: dict[tuple[str, str], tuple[subprocess.Popen, int, str]] = {}

    def get(self, cwd: str, sess=None) -> tuple[int, str] | None:
        profile = session_provider_file(sess) if sess is not None else None
        # Check native config before every use, including a cached process.
        env = opencode_provider_env(cwd, profile) if profile else None
        identity = hashlib.sha256(json.dumps(
            [str(profile), sess.provider_stamp, env["OPENCODE_CONFIG_CONTENT"]],
            ensure_ascii=False).encode("utf-8")).hexdigest() if profile else ""
        key = (cwd, identity)
        with self.lock:
            entry = self.servers.get(key)
            if entry and entry[0].poll() is None:
                return entry[1], entry[2]
            if entry:
                self._stop(entry[0])
                self.servers.pop(key, None)
            binary = find_cli("opencode")
            if not binary:
                return None
            sock = socket.socket()
            try:
                sock.bind(("127.0.0.1", 0))
                port = sock.getsockname()[1]
            finally:
                sock.close()
            try:
                proc = cli_popen(
                    [binary, "serve", "--hostname", "127.0.0.1", "--port", str(port)],
                    cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                    **({"env": env} if env is not None else {}),
                    text=True, bufsize=1, start_new_session=True)
            except Exception as exc:
                log(f"opencode serve failed: {exc}")
                return None
            password = ""
            deadline = time.time() + 25
            lines = []
            while time.time() < deadline:
                if proc.stdout is None:
                    break
                line = proc.stdout.readline()
                if not line:
                    if proc.poll() is not None:
                        break
                    continue
                lines.append(line.rstrip())
                m = re.search(r"server password (\S+)", line)
                if m:
                    password = m.group(1)
                    break
            if not password:
                log("opencode serve did not print a password: " + clip(" | ".join(lines[-4:]), 500))
                self._stop(proc)
                return None
            # Drain the rest of the server log so its pipe never fills.
            threading.Thread(target=self._drain, args=(proc,), daemon=True).start()
            self.servers[key] = (proc, port, password)
            return port, password

    @staticmethod
    def _drain(proc: subprocess.Popen) -> None:
        try:
            if proc.stdout:
                for _ in proc.stdout:
                    pass
        except Exception:
            pass

    @staticmethod
    def _stop(proc: subprocess.Popen) -> None:
        if owned_cli_closed(proc):
            return
        if proc.poll() is not None:
            return
        try:
            os.killpg(os.getpgid(proc.pid), signal.SIGTERM)
        except Exception:
            proc.terminate()
        try:
            proc.wait(timeout=4)
        except Exception:
            proc.kill()

    def stop_all(self) -> None:
        with self.lock:
            for proc, _, _ in self.servers.values():
                self._stop(proc)
            self.servers.clear()


OPENCODE_SERVER = OpencodeServer()


def opencode_server():
    host = _current_host.get()
    return host.opencode_server if host is not None else OPENCODE_SERVER


def merge_opencode_session_context(ctx: dict, payload: dict) -> dict:
    """Normalizes GET /api/session/<id> into the bridge context shape."""
    data = payload.get("data") if isinstance(payload, dict) else None
    if not isinstance(data, dict):
        return ctx
    tokens = data.get("tokens") or {}
    cache = tokens.get("cache") or {}
    usage = {
        "input": tokens.get("input", 0),
        "output": tokens.get("output", 0),
        "reasoning": tokens.get("reasoning", 0),
        "cache_read": cache.get("read", 0),
        "cache_write": cache.get("write", 0),
    }
    ctx = dict(ctx)
    ctx["usage"] = usage
    model = data.get("model") or {}
    if model.get("id"):
        ctx["model"] = model.get("id")
    if model.get("providerID"):
        ctx["provider"] = model.get("providerID")
    if data.get("cost") is not None:
        ctx["cost"] = data.get("cost")
    return ctx


def opencode_server_session(sess, port, auth, *, idle):
    if sess.native_adopted and (not isinstance(sess.native, str) or not OPENCODE_SESSION_RE.fullmatch(sess.native)):
        raise SessionOperationError(409, "native_selection_changed", "invalid OpenCode session identity")
    req = urllib.request.Request(f"http://127.0.0.1:{port}/api/session/{sess.native}",
                                 headers={"Authorization": auth})
    with urllib.request.urlopen(req, timeout=10) as resp:
        body = resp.read(200_001)
    if len(body) > 200_000:
        raise ValueError("OpenCode session metadata exceeds the size limit")
    payload = json.loads(body)
    if sess.native_adopted:
        info = payload.get("data") if isinstance(payload, dict) else None
        verified_opencode_info(info, sess.cwd, sess.native, idle=idle)
    return payload


def opencode_compact(sess: Session, timeout: int) -> dict:
    if not sess.native:
        return {"ok": False, "harness": "opencode",
                "error": "no native OpenCode session yet"}
    started = time.time()
    target = opencode_server().get(sess.cwd, sess)
    if not target:
        return {"ok": False, "harness": "opencode", "transport": "http-session-api",
                "error": "could not start the private OpenCode server for compact"}
    port, password = target
    url = f"http://127.0.0.1:{port}/api/session/{sess.native}/compact"
    auth = "Basic " + base64.b64encode(f"opencode:{password}".encode()).decode()
    if sess.native_adopted:
        try:
            opencode_server_session(sess, port, auth, idle=True)
        except SessionOperationError as exc:
            return {"ok": False, "harness": "opencode", "transport": "http-session-api",
                    "code": exc.code, "error": str(exc)}
        except (OSError, ValueError):
            return {"ok": False, "harness": "opencode", "transport": "http-session-api",
                    "error": "OpenCode could not read the original session"}
    data = json.dumps({"reason": "orionekox requested compact"}).encode()
    req = urllib.request.Request(url, data=data, method="POST",
                                 headers={"Authorization": auth,
                                          "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=max(10, timeout)) as resp:
            body = resp.read(8000).decode("utf-8", "replace")
        parsed = json.loads(body) if body else {}
        event = parsed.get("data") if isinstance(parsed, dict) else None
        ok = isinstance(event, dict) and event.get("type") == "compaction"
        return {"ok": ok, "harness": "opencode", "transport": "http-session-api",
                "result": clip(body, 4000),
                "duration_ms": int((time.time() - started) * 1000),
                "native_session": sess.native}
    except urllib.error.HTTPError as exc:
        body = exc.read(2000).decode("utf-8", "replace")
        return {"ok": False, "harness": "opencode", "transport": "http-session-api",
                "error": f"HTTP {exc.code}: {clip(body, 1500)}"}
    except Exception as exc:
        return {"ok": False, "harness": "opencode", "transport": "http-session-api",
                "error": f"{type(exc).__name__}: {exc}"}


# --------------------------------------------------------------------------
# OpenClaw: Gateway-backed session; compact through sessions.compact RPC


def openclaw_turn(sess: Session, prompt: str, attachments: list[dict], timeout: int):
    binary = find_cli("openclaw")
    if not binary:
        yield {"type": "error", "message": missing_cli_message("openclaw")}
        return
    if not sess.native:
        sess.native = "ox-" + uuid.uuid4().hex[:12]
    cmd = [binary, "agent", "--session-id", sess.native, "--message", prompt,
           "--json", "--timeout", str(timeout)]
    if sess.agent:
        cmd += ["--agent", sess.agent]
    if sess.model:
        cmd += ["--model", sess.model]
    started = time.time()
    yield {"type": "status", "state": "starting", "harness": "openclaw"}
    try:
        p = cli_run(cmd, cwd=sess.cwd, capture_output=True, text=True,
                           timeout=timeout + 15)
    except subprocess.TimeoutExpired:
        yield {"type": "error", "message": "openclaw turn timed out"}
        return
    if not p.stdout.strip():
        yield {"type": "error",
               "message": clip(p.stderr or f"openclaw exit {p.returncode}", 2000)}
        return
    try:
        obj = json.loads(p.stdout)
    except Exception:
        # The CLI can emit a log line before the JSON object.
        brace = p.stdout.find("{")
        try:
            obj = json.loads(p.stdout[brace:])
        except Exception:
            yield {"type": "error", "message": clip(p.stdout + p.stderr, 2000)}
            return
    if not obj.get("ok", True) or obj.get("status") not in (None, "ok"):
        err = obj.get("error") or {}
        yield {"type": "error", "message": clip(
            err.get("message") or obj.get("summary") or "openclaw run failed", 2000)}
        return
    result = obj.get("result") or {}
    meta = result.get("meta") or {}
    agent_meta = meta.get("agentMeta") or {}
    sid = agent_meta.get("sessionId") or sess.native
    key = agent_meta.get("sessionFile")
    if key:
        sess.openclaw_key = key
    if sid:
        sess.native = sid
    yield {"type": "session", "session_id": sess.id, "native_session": sid,
           "gateway_session_key": key or ""}
    texts = []
    for payload in result.get("payloads") or []:
        text = payload.get("text")
        if text:
            texts.append(text)
            yield {"type": "text", "text": text}
        media = payload.get("mediaUrl")
        if media:
            yield {"type": "attachment", "url": media, "kind": "remote"}
    usage = agent_meta.get("usage") or {}
    context = agent_meta.get("contextBudgetStatus") or {}
    if context:
        yield {"type": "status", "state": "context", "harness": "openclaw",
               "should_compact": bool(context.get("shouldCompact")),
               "prompt_tokens": context.get("promptTokens"),
               "context_budget": context.get("contextTokenBudget")}
    text = "\n".join(texts)
    metrics = {}
    report = usage.get("usageReport") if isinstance(usage, dict) else None
    availability = report.get("state") if isinstance(report, dict) else None
    if availability != "unavailable":
        # agentMeta.usage accumulates this run. lastCallUsage belongs to the context window.
        metrics = turn_token_fields(token_sum(usage, "input", "cacheRead", "cacheWrite"),
                                    token_sum(usage, "output"), measured_zero=availability == "available")
    yield {"type": "done", "text": text, "native_session": sid,
           "usage": usage, "turn_metrics": metrics, "exit_code": p.returncode,
           "transport": "gateway-cli",
           "duration_ms": int((time.time() - started) * 1000)}


def openclaw_compact(sess: Session, timeout: int) -> dict:
    binary = find_cli("openclaw")
    if not binary:
        return {"ok": False, "harness": "openclaw",
                "error": "openclaw CLI not found"}
    key = sess.openclaw_key
    if not key:
        return {"ok": False, "harness": "openclaw",
                "error": "no Gateway session key yet; run one turn first"}
    cmd = [binary, "sessions", "compact", key, "--json"]
    started = time.time()
    try:
        p = cli_run(cmd, capture_output=True, text=True,
                           timeout=max(20, timeout))
    except subprocess.TimeoutExpired:
        return {"ok": False, "harness": "openclaw",
                "error": "compact timed out"}
    try:
        obj = json.loads(p.stdout)
    except Exception:
        return {"ok": False, "harness": "openclaw", "transport": "gateway-rpc",
                "error": clip(p.stderr or p.stdout or f"exit {p.returncode}", 2000)}
    if not obj.get("ok") or not obj.get("compacted"):
        return {"ok": False, "harness": "openclaw", "transport": "gateway-rpc",
                "error": clip(obj.get("error") or "Gateway did not confirm compaction", 2000)}
    summary = (obj.get("result") or {}).get("summary") or ""
    return {"ok": True, "harness": "openclaw", "transport": "gateway-rpc",
            "result": clip(summary, 4000),
            "native_session": key,
            "duration_ms": int((time.time() - started) * 1000)}


# --------------------------------------------------------------------------
# shared process/event helpers


def strip_ansi(text: str) -> str:
    text = re.sub(r"\x1b\][^\x07]*\x07", "", text)
    return re.sub(r"\x1b\[[0-9;?]*[a-zA-Z]", "", text)


# Child process ownership follows the HTTP request or its replay worker.
_current_host = ContextVar("ox_host", default=None)


@functools.lru_cache(maxsize=None)
def desktop_module(name):
    # The desktop launchers run with -I. Android and standalone Hosts ship only this script.
    path = Path(__file__).with_name(name + ".py")
    if not path.is_file():
        return None
    spec = importlib.util.spec_from_file_location(name, path)
    if spec is None or spec.loader is None:
        return None
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


def valid_provider_profile(name):
    return isinstance(name, str) and bool(re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.-]{0,47}", name))


def read_provider_profile(backend, name):
    profiles = desktop_module("ox_native_profiles")
    if profiles is None:
        raise SessionOperationError(409, "profile_unavailable", "当前 Host 未提供桌面 Provider 配置。")
    try:
        profile = profiles.profile_file(backend, name)
        return profile, profiles.profile_digest(profile)
    except OSError:
        raise SessionOperationError(409, "profile_unavailable", "无法读取所选的 Provider 配置文件。") from None
    except ValueError as exc:
        raise SessionOperationError(409, "profile_unavailable", str(exc)) from None


def session_provider_file(sess):
    if not sess.provider_profile:
        return None
    profile, stamp = read_provider_profile(sess.harness, sess.provider_profile)
    if stamp != sess.provider_stamp:
        raise SessionOperationError(409, "profile_changed",
                                    "原会话的 Provider 配置已更改。请恢复该配置或新建会话。")
    return profile


def opencode_provider_env(cwd, profile):
    env = {**os.environ, "PWD": cwd}
    if profile:
        try:
            provider_overrides = desktop_module("ox_native_profiles").opencode_overrides(
                profile, env.get("OPENCODE_CONFIG_CONTENT", ""), cwd=cwd, environ=env)
        except ValueError as exc:
            raise SessionOperationError(409, "profile_unavailable", str(exc)) from None
        except (OSError, RuntimeError):
            raise SessionOperationError(409, "profile_unavailable",
                                        "无法加载 OpenCode 的 Provider 配置，请检查 JSON 或 JSONC 文件。") from None
        env.update(OPENCODE_CONFIG=str(profile), OPENCODE_CONFIG_CONTENT=provider_overrides)
    return env


def find_cli_on_path(command, *, mode=None):
    if os.name != "nt":
        return shutil.which(command) if mode is None else shutil.which(command, mode=mode)
    directory, name = os.path.split(command)
    extension = os.path.splitext(name)[1].lower()
    # Batch launchers interpret prompt arguments as cmd.exe syntax.
    if extension not in ("", ".exe"):
        return None
    name = name if extension else name + ".exe"
    for folder in [directory] if directory else os.get_exec_path():
        if folder:
            path = os.path.abspath(os.path.join(folder.strip('"'), name))
            if os.path.isfile(path) and os.access(path, os.X_OK if mode is None else mode):
                return path
    return None


def find_managed_cli(command, mode):
    if command not in ("codex", "claude", "opencode"):
        return None
    installer = desktop_module("ox_backend_install")
    if installer is not None:
        selected = installer.read_managed_backend(command)
        if selected:
            return find_cli_on_path(selected["path"], mode=mode)
    return None


def missing_cli_message(name, command=None, *, detail=None):
    target = command or name.lower()
    existing = find_cli_on_path(target, mode=os.F_OK) or find_managed_cli(target, os.F_OK)
    if existing and not os.access(existing, os.X_OK):
        return f"{name} CLI exists at {existing} but is not executable (check file permissions); turn failed"
    return detail or f"{name} CLI not found on bridge host"


WINDOWS_NPM_BINS = {
    "codex": (("@openai/codex",), "bin/codex.js"),
    "claude": (("@anthropic-ai/claude-code",), "bin/claude.exe"),
    "opencode": (("@opencode/cli", "opencode-ai"), "bin/opencode.exe"),
    "dsh": (("@deepseek-ai/dsh",), "lib/bin.js"),
    "pi": (("@earendil-works/pi-coding-agent",), "dist/bundle/cli.js"),
}


def windows_shell_launcher(command):
    if sys.platform != "win32":
        return None
    for folder in windows_npm_prefixes(windows_path_folders()):
        for extension in (".cmd", ".bat", ".ps1"):
            path = folder / (command + extension)
            if path.is_file():
                return str(path)
    return None


def windows_path_folders():
    folders = [Path(folder.strip('"')) for folder in os.get_exec_path()]
    return [folder for folder in folders if folder.is_absolute()]


def windows_npm_prefixes(search):
    prefix = Path(os.environ.get("NPM_CONFIG_PREFIX", ""))
    appdata = Path(os.environ.get("APPDATA", ""))
    return dict.fromkeys([*search, *(folder for folder in (prefix, appdata / "npm")
                                     if folder.is_absolute())])


def windows_npm_entry(folder, package_name, command, bin_path):
    try:
        package = folder.resolve(strict=True) / "node_modules" / package_name
        manifest_path = package / "package.json"
        if (not manifest_path.is_file() or
                manifest_path.resolve(strict=True) != manifest_path):
            return None
        with manifest_path.open("rb") as source:
            payload = source.read(64 * 1024 + 1)
        if len(payload) > 64 * 1024:
            return None
        manifest = json.loads(payload)
        if not isinstance(manifest, dict) or manifest.get("name") != package_name:
            return None
        bins = manifest.get("bin")
        if not isinstance(bins, dict):
            return None
        declared = bins.get(command)
        if not isinstance(declared, str) or declared.removeprefix("./") != bin_path:
            return None
        entry = package / bin_path
        if not entry.is_file() or entry.resolve(strict=True) != entry:
            return None
        return entry
    except (OSError, ValueError, RuntimeError):
        return None


def windows_npm_command(command, mode):
    packages, bin_path = WINDOWS_NPM_BINS[command]
    search = windows_path_folders()
    program_files = Path(os.environ.get("ProgramFiles", ""))
    node_dirs = [*search, *([program_files / "nodejs"] if program_files.is_absolute() else [])]
    for folder in windows_npm_prefixes(search):
        # 用 npm 启动器定位已安装的包，实际执行包声明的入口。
        if not any((folder / (command + ext)).is_file() for ext in (".cmd", ".ps1")):
            continue
        for package_name in packages:
            entry = windows_npm_entry(folder, package_name, command, bin_path)
            if entry is None:
                continue
            if bin_path.endswith(".exe"):
                binary = find_cli_on_path(str(entry), mode=mode)
                if binary:
                    try:
                        with entry.open("rb") as source:
                            if source.read(2) == b"MZ":
                                return [binary]
                    except OSError:
                        continue
            else:
                for node_dir in dict.fromkeys((folder, *node_dirs)):
                    node = find_cli_on_path(str(node_dir / "node.exe"), mode=mode)
                    if node:
                        return [node, str(entry)]
    return None


def windows_native_cli(command, mode):
    local = Path(os.environ.get("LOCALAPPDATA", ""))
    program_files = Path(os.environ.get("ProgramFiles", ""))
    folders = []
    if command == "codex":
        folders.append(Path(os.environ.get("CODEX_INSTALL_DIR", "")))
        if local.is_absolute():
            folders.append(local / "Programs/OpenAI/Codex/bin")
    elif command == "claude":
        folders.append(Path.home() / ".local/bin")
    elif command == "opencode":
        folders.append(Path.home() / ".opencode/bin")
    else:
        return None
    if local.is_absolute():
        folders.append(local / "Microsoft/WinGet/Links")
    if program_files.is_absolute():
        folders.append(program_files / "WinGet/Links")
    for folder in folders:
        if folder.is_absolute():
            binary = find_cli_on_path(str(folder / (command + ".exe")), mode=mode)
            if binary:
                return binary
    return None


def find_external_cli_command(command, *, mode=None):
    binary = find_cli_on_path(command, mode=mode)
    if binary:
        return [binary]
    if sys.platform == "win32" and command in WINDOWS_NPM_BINS:
        npm = windows_npm_command(command, mode)
        if npm:
            return npm
        if binary := windows_native_cli(command, mode):
            return [binary]
    return None


def find_cli(command, *, mode=None):
    external = find_external_cli_command(command, mode=mode)
    if external:
        return external[0] if len(external) == 1 else None
    return find_managed_cli(command, mode)


def find_cli_command(command, *, mode=None):
    external = find_external_cli_command(command, mode=mode)
    if external:
        return external
    binary = find_managed_cli(command, mode)
    return [binary] if binary else None


def unavailable_cli_reason(command):
    if find_cli_command(command, mode=os.F_OK):
        return "not_executable"
    if windows_shell_launcher(command):
        return "shell_launcher"
    return ""


def backend_binary_name(harness):
    if harness == "kiro":
        return "kiro-cli"
    return CLI_TEMPLATES.get(harness, {}).get("binary", harness)


if os.name == "nt":
    import _winapi
    import ctypes
    import msvcrt
    from ctypes import wintypes

    class JobBasicLimits(ctypes.Structure):
        _fields_ = [
            ("process_time", ctypes.c_int64), ("job_time", ctypes.c_int64),
            ("flags", wintypes.DWORD), ("working_set_min", ctypes.c_size_t),
            ("working_set_max", ctypes.c_size_t), ("active_processes", wintypes.DWORD),
            ("affinity", ctypes.c_size_t), ("priority_class", wintypes.DWORD),
            ("scheduling_class", wintypes.DWORD),
        ]

    class JobExtendedLimits(ctypes.Structure):
        _fields_ = [
            ("basic", JobBasicLimits), ("io_counters", ctypes.c_uint64 * 6),
            ("process_memory", ctypes.c_size_t), ("job_memory", ctypes.c_size_t),
            ("peak_process_memory", ctypes.c_size_t), ("peak_job_memory", ctypes.c_size_t),
        ]

    kernel32 = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel32.CreateJobObjectW.argtypes = [wintypes.LPVOID, wintypes.LPCWSTR]
    kernel32.CreateJobObjectW.restype = wintypes.HANDLE
    kernel32.SetInformationJobObject.argtypes = [wintypes.HANDLE, ctypes.c_int,
                                                 wintypes.LPVOID, wintypes.DWORD]
    kernel32.SetInformationJobObject.restype = wintypes.BOOL
    kernel32.AssignProcessToJobObject.argtypes = [wintypes.HANDLE, wintypes.HANDLE]
    kernel32.AssignProcessToJobObject.restype = wintypes.BOOL
    kernel32.SetNamedPipeHandleState.argtypes = [wintypes.HANDLE, wintypes.LPDWORD,
                                                 wintypes.LPDWORD, wintypes.LPDWORD]
    kernel32.SetNamedPipeHandleState.restype = wintypes.BOOL

    JOB_OBJECT_EXTENDED_LIMIT_INFORMATION = 9
    JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE = 0x2000
    PROCESS_TERMINATE = 0x0001
    PROCESS_SET_QUOTA = 0x0100
    PIPE_NOWAIT = 0x00000001
    ERROR_NO_DATA = 232
    ERROR_PIPE_NOT_CONNECTED = 233

    class WindowsCliJob:
        def __init__(self):
            self.handle = kernel32.CreateJobObjectW(None, None)
            if not self.handle:
                raise ctypes.WinError(ctypes.get_last_error())
            limits = JobExtendedLimits()
            limits.basic.flags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
            if not kernel32.SetInformationJobObject(self.handle, JOB_OBJECT_EXTENDED_LIMIT_INFORMATION,
                                                    ctypes.byref(limits), ctypes.sizeof(limits)):
                error = ctypes.WinError(ctypes.get_last_error())
                self.close()
                raise error

        def assign(self, pid):
            process = _winapi.OpenProcess(PROCESS_SET_QUOTA | PROCESS_TERMINATE, False, pid)
            try:
                if not kernel32.AssignProcessToJobObject(self.handle, process):
                    raise ctypes.WinError(ctypes.get_last_error())
            finally:
                _winapi.CloseHandle(process)

        def close(self):
            if self.handle:
                _winapi.CloseHandle(self.handle)
                self.handle = None

    # The launcher waits before creating the CLI so every CLI descendant inherits the job.
    WINDOWS_CLI_LAUNCHER = """
import ctypes
import msvcrt
import os
import subprocess
import sys

with os.fdopen(msvcrt.open_osfhandle(int(sys.argv[1]), os.O_RDONLY), 'rb') as gate:
    if gate.read(1) != b'\\x01':
        sys.exit(126)
try:
    code = subprocess.call(sys.argv[2:])
except OSError as exc:
    print(exc, file=sys.stderr)
    code = 126
sys.exit(ctypes.c_int32(code).value)
"""

    def windows_cli_popen(args, **options):
        if not os.path.isabs(args[0]) or not args[0].lower().endswith(".exe"):
            raise OSError("Windows Host requires an absolute path to a CLI .exe")
        job = WindowsCliJob()
        process = None
        try:
            gate_read, gate_write = os.pipe()
            with ExitStack() as gates:
                gates.callback(os.close, gate_read)
                gates.callback(os.close, gate_write)
                os.set_inheritable(gate_read, True)
                gate_handle = msvcrt.get_osfhandle(gate_read)
                startup = subprocess.STARTUPINFO(lpAttributeList={"handle_list": [gate_handle]})
                options.pop("start_new_session", None)
                command = [sys.executable, "-I", "-S", "-c", WINDOWS_CLI_LAUNCHER, str(gate_handle), *args]
                process = subprocess.Popen(command, startupinfo=startup, close_fds=True,
                                           creationflags=subprocess.CREATE_NEW_PROCESS_GROUP, **options)
                job.assign(process.pid)
                os.write(gate_write, b"\x01")
        except BaseException:
            job.close()
            if process is not None:
                process.kill()
                with process:
                    process.wait()
            raise
        process.ox_job = job
        return process

    def set_windows_pipe_nonblocking(pipe):
        mode = wintypes.DWORD(PIPE_NOWAIT)
        if not kernel32.SetNamedPipeHandleState(msvcrt.get_osfhandle(pipe.fileno()),
                                                ctypes.byref(mode), None, None):
            raise ctypes.WinError(ctypes.get_last_error())

    def read_windows_pipe(pipe):
        try:
            chunk, _ = _winapi.ReadFile(msvcrt.get_osfhandle(pipe.fileno()), 65536)
            return chunk
        except OSError as exc:
            if exc.winerror == ERROR_NO_DATA:
                return None
            if isinstance(exc, BrokenPipeError) or exc.winerror == ERROR_PIPE_NOT_CONNECTED:
                return b""
            raise


class HostChildren:
    def __init__(self):
        self.lock = threading.Lock()
        self.stopping = False
        self.processes = set()

    def spawn(self, args, **options):
        with self.lock:
            if self.stopping:
                raise OSError("Host is stopping")
            if os.name == "nt":
                proc = windows_cli_popen(args, **options)
            else:
                options["start_new_session"] = True
                proc = subprocess.Popen(args, **options)
            proc.ox_owner = self
            self.processes.add(proc)
            return proc

    @staticmethod
    def signal_group(proc, signum):
        # Once reaped, a new leader with the same PID belongs to another caller.
        if proc.returncode is not None:
            try:
                os.getpgid(proc.pid)
                return False
            except ProcessLookupError:
                pass
        try:
            os.killpg(proc.pid, signum)
            return True
        except ProcessLookupError:
            return False

    def terminate(self, proc, *, force=False):
        if os.name == "nt":
            proc.ox_job.close()
        else:
            self.signal_group(proc, signal.SIGKILL if force else signal.SIGTERM)

    def finish(self, proc):
        with self.lock:
            if proc not in self.processes:
                return
            self.terminate(proc)
        try:
            proc.wait(timeout=.35)
        except subprocess.TimeoutExpired:
            pass
        with self.lock:
            if proc in self.processes:
                self.terminate(proc, force=True)
                self.processes.remove(proc)
        proc.wait()

    def stop(self):
        with self.lock:
            self.stopping = True
            children = list(self.processes)
            for proc in children:
                self.terminate(proc)
        # All groups share a grace period, including descendants of a finished CLI.
        deadline = time.monotonic() + .35
        while os.name == "posix" and time.monotonic() < deadline:
            with self.lock:
                for proc in self.processes:
                    proc.poll()
                if not any(self.signal_group(proc, 0) for proc in self.processes):
                    break
            time.sleep(.02)
        with self.lock:
            for proc in self.processes:
                self.terminate(proc, force=True)
            self.processes.clear()
        deadline = time.monotonic() + .5
        for proc in children:
            try:
                proc.wait(timeout=max(0, deadline - time.monotonic()))
            except subprocess.TimeoutExpired:
                pass


def cli_popen(args, **options):
    host = _current_host.get()
    if host is not None:
        return host.children.spawn(args, **options)
    if os.name == "nt":
        return windows_cli_popen(args, **options)
    return subprocess.Popen(args, **options)


def cli_run(args, *, input=None, capture_output=False, timeout=None, check=False, **options):
    if _current_host.get() is None and os.name != "nt":
        return subprocess.run(args, input=input, capture_output=capture_output,
                              timeout=timeout, check=check, **options)
    if input is not None:
        options["stdin"] = subprocess.PIPE
    if capture_output:
        options.update(stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    with cli_popen(args, **options) as proc:
        try:
            stdout, stderr = proc.communicate(input, timeout)
            result = subprocess.CompletedProcess(args, proc.returncode, stdout, stderr)
            if check:
                result.check_returncode()
            return result
        finally:
            owned_cli_closed(proc)


def owned_cli_closed(proc):
    owner = getattr(proc, "ox_owner", None)
    if owner is not None:
        owner.finish(proc)
        return True
    job = getattr(proc, "ox_job", None)
    if job is not None:
        job.close()
        proc.wait()
        return True
    return False


def read_process_pipes(pipes, wait):
    if not pipes:
        time.sleep(wait)
        return []
    if os.name != "nt":
        ready, _, _ = select.select(list(pipes), [], [], wait)
        return [(pipe, os.read(pipe.fileno(), 65536)) for pipe in ready]
    deadline = time.monotonic() + wait
    while True:
        chunks = [(pipe, chunk) for pipe in pipes if (chunk := read_windows_pipe(pipe)) is not None]
        remaining = deadline - time.monotonic()
        if chunks or remaining <= 0:
            return chunks
        time.sleep(min(remaining, .02))


def write_process_pipe(pipe, payload, wait):
    fd = pipe.fileno()
    if os.name == "nt":
        written, _ = _winapi.WriteFile(msvcrt.get_osfhandle(fd), payload[:65536])
        if not written:
            time.sleep(min(wait, .02))
        return written
    if select.select([], [fd], [], wait)[1]:
        try:
            return os.write(fd, payload)
        except BlockingIOError:
            pass
    return 0


def process_output(process, timeout, on_idle):
    deadline = time.monotonic() + timeout
    next_check = time.monotonic() + 0.5
    pipes = {process.stdout: True, process.stderr: False}
    if os.name == "nt":
        for pipe in pipes:
            set_windows_pipe_nonblocking(pipe)
    while pipes or process.poll() is None:
        now = time.monotonic()
        if now >= deadline:
            raise TimeoutError("Harness turn timed out")
        if on_idle and now >= next_check:
            on_idle()
            next_check = now + 0.5
        wait = min(deadline - now, 0.5 if pipes else 0.1)
        if on_idle:
            wait = min(wait, next_check - now)
        for pipe, chunk in read_process_pipes(pipes, wait):
            if chunk:
                yield pipes[pipe], chunk
            else:
                del pipes[pipe]


def close_cli_process(process):
    try:
        if owned_cli_closed(process):
            return
        try:
            os.killpg(process.pid, signal.SIGTERM)
            process.wait(timeout=1)
        except (ProcessLookupError, subprocess.TimeoutExpired):
            pass
        try:
            os.killpg(process.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        process.wait()
    finally:
        for pipe in (process.stdin, process.stdout, process.stderr):
            if pipe is not None:
                pipe.close()


def run_json_lines(sess: Session, cmd: list[str], timeout: int, harness: str,
                   parser, on_idle=None, *, verify_result=None, env=None):
    state = {"session": sess.id, "native": sess.native, "text": "",
             "final": "", "usage": {}, "is_error": False, "error_text": "",
             "result_seen": False, "saw_partial": False,
             "tools_seen": set(), "tool_names": {}}
    if harness == "opencode" and sess.native and sess.native_ready:
        state["opencode_session"] = sess.native
    if harness == "claude":
        if sess.native_adopted:
            state.update(claude_session=sess.native, claude_bound_cwd=sess.cwd)
        elif sess.native and (sess.native_ready or sess.claude_native_pending or sess.claude_start_pending):
            state.update(claude_session=sess.native, claude_resuming=True)
    yield {"type": "status", "state": "starting", "harness": harness}
    try:
        p = cli_popen(cmd, cwd=sess.cwd, env=env, stdin=subprocess.DEVNULL,
                             stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                             start_new_session=True)
    except Exception as exc:
        event = {"type": "error", "message": f"{type(exc).__name__}: {exc}"}
        if harness == "claude":
            event["code"] = "claude_start_failed"
        yield event
        return
    stderr_tail = bytearray()
    stdout = bytearray()

    def parse_line(line):
        try:
            obj = json.loads(line)
        except ValueError:
            obj = None
        if isinstance(obj, dict):
            yield from parser(obj, state)
        elif harness == "pi":
            raise ValueError("Pi 标准输出包含无效的 JSON 事件")

    failure = None
    try:
        for is_stdout, chunk in process_output(p, timeout, on_idle):
            if not is_stdout:
                stderr_tail.extend(chunk)
                del stderr_tail[:-8192]
                continue
            stdout.extend(chunk)
            start = 0
            while (end := stdout.find(b"\n", start)) >= 0:
                if end - start > MAX_BODY:
                    raise ValueError("Harness frame is too large")
                yield from parse_line(stdout[start:end])
                start = end + 1
            if start:
                del stdout[:start]
            if len(stdout) > MAX_BODY:
                raise ValueError("Harness frame is too large")
        if stdout:
            if harness == "pi":
                raise ValueError("Pi 的 JSON 事件未完整结束")
            yield from parse_line(stdout)
    except TimeoutError:
        failure = f"{harness} turn timed out"
    except (OSError, ValueError) as exc:
        failure = clip(exc, 1000)
    finally:
        close_cli_process(p)
    if failure:
        yield {"type": "error", "message": failure}
        return
    if state["native"] and state["native"] != sess.native:
        sess.native = state["native"]
    if state["is_error"]:
        tail = strip_ansi(stderr_tail.decode("utf-8", "replace"))[-1500:].strip()
        msg = state["error_text"] or tail or f"{harness} 返回错误状态（未提供错误说明）"
        yield {"type": "error", "message": clip(msg, 2000)}
        return
    if not state["result_seen"] and not state["final"]:
        state["final"] = state["text"]
    if p.returncode:
        tail = strip_ansi(stderr_tail.decode("utf-8", "replace"))[-1500:].strip()
        code_label = (f"{harness} 信号 {-p.returncode}" if p.returncode < 0
                      else f"{harness} 退出码 {p.returncode}")
        msg = f"{tail}（{code_label}）" if tail else code_label
        yield {"type": "error",
               "message": clip(msg, 2000),
               "exit_code": p.returncode}
        return
    if harness == "claude" and not state["result_seen"]:
        yield {"type": "error", "message": "Claude Code 未返回本轮完成回执"}
        return
    if harness == "pi" and not state["result_seen"]:
        yield {"type": "error", "message": "Pi 未返回本轮的 agent_settled 完成事件"}
        return
    if verify_result is not None:
        verify_result(state)
    metrics = state.get("turn_metrics", {})
    if (harness == "opencode" and (steps := state.get("finished_steps"))
            and not state.get("unidentified_step") and not state.get("ran_subagent")
            and len(steps) >= len(state.get("started_steps", ()))
            and state.get("started_messages", set()) <= state.get("finished_messages", set())):
        metrics = {key: sum(step[key] for step in steps.values())
                   for key in ("input_tokens", "output_tokens") if all(key in step for step in steps.values())}
    yield {"type": "done", "text": state["final"], "turn_metrics": metrics,
           "native_session": sess.native, "usage": state["usage"],
           "exit_code": p.returncode, "transport": "cli-session"}


def pi_content_text(message, separator=""):
    blocks = message.get("content") if isinstance(message, dict) else None
    if not isinstance(blocks, list):
        return ""
    return separator.join(block["text"] for block in blocks if isinstance(block, dict)
                          and block.get("type") == "text" and isinstance(block.get("text"), str))


class PiTurnEvents:
    def __init__(self, native):
        self.native = native
        self.header = False
        self.step_open = False
        self.last_step = None
        self.stop_reason = None
        self.error = ""
        self.metrics = {"input_tokens": 0, "output_tokens": 0}

    def add_usage(self, usage):
        # Pi also uses zero for an unreported direction, even when cache details are present.
        inputs = token_sum(usage, "input", "cacheRead", "cacheWrite") if token_sum(usage, "input") else None
        counts = turn_token_fields(inputs, token_sum(usage, "output") or None)
        self.metrics = {k: amount + counts[k] for k, amount in self.metrics.items() if k in counts}

    def __call__(self, obj, state):
        kind = obj.get("type")
        if kind == "session":
            if self.header or obj.get("id") != self.native:
                raise ValueError("Pi 返回了不匹配的原生会话")
            self.header = True
            state["native"] = self.native
            yield {"type": "session", "native_session": self.native}
        elif not self.header:
            raise ValueError("Pi 未返回原生会话标识")
        elif kind == "message_update":
            event = obj.get("assistantMessageEvent") or {}
            if isinstance(event, dict) and isinstance(event.get("delta"), str) and event["delta"]:
                if event.get("type") == "text_delta":
                    yield {"type": "text", "text": event["delta"]}
                elif event.get("type") == "thinking_delta":
                    yield {"type": "thinking", "text": event["delta"]}
        elif kind in ("tool_execution_start", "tool_execution_end"):
            tool_id, name = obj.get("toolCallId"), obj.get("toolName")
            if not isinstance(tool_id, str) or not isinstance(name, str):
                return
            if kind == "tool_execution_start":
                yield {"type": "tool_call", "id": tool_id, "name": name,
                       "arguments": clip(json.dumps(obj.get("args") or {}, ensure_ascii=False), 12_000)}
            else:
                text = pi_content_text(obj.get("result"), "\n")
                yield {"type": "tool_result", "id": tool_id, "name": name,
                       "content": clip(text, 12_000), "is_error": obj.get("isError") is True}
        elif kind in ("auto_retry_start", "compaction_start", "summarization_retry_scheduled"):
            # Additional model calls can take place outside the ordinary assistant turns.
            state["result_seen"] = False
            self.metrics.clear()
        elif kind == "turn_start":
            state["result_seen"] = False
            if self.step_open:
                self.metrics.clear()
            self.step_open = True
        elif kind == "turn_end":
            message = obj.get("message") or {}
            if not isinstance(message, dict) or message.get("role") != "assistant":
                self.metrics.clear()
                return
            receipts = [message.get("usage")]
            results = obj.get("toolResults")
            if not isinstance(results, list):
                self.metrics.clear()
            else:
                for tool in results:
                    if isinstance(tool, dict) and ("usage" in tool or tool.get("nestedCalls")):
                        receipts.append(tool.get("usage"))
            step = (message.get("timestamp"), message.get("responseId"), message.get("stopReason"), receipts)
            if not self.step_open and step == self.last_step:
                return
            if not self.step_open:
                self.metrics.clear()
            self.step_open = False
            self.last_step = step
            self.stop_reason = message.get("stopReason")
            self.error = message.get("errorMessage") or ""
            state["final"] = pi_content_text(message)
            state["pi_assistant"] = message
            for receipt in receipts:
                self.add_usage(receipt)
        elif kind == "agent_settled":
            state["result_seen"] = True
            if obj.get("aborted") is not False or self.step_open or self.stop_reason != "stop":
                state["is_error"] = True
                reason = self.stop_reason
                if obj.get("aborted") is True:
                    reason = "aborted"
                elif self.step_open:
                    reason = "incomplete"
                state["error_text"] = clip(self.error or f"Pi 未正常完成这一轮（{reason or 'unknown'}）", 1000)
            else:
                state["turn_metrics"] = dict(self.metrics)


def pi_turn(sess: Session, prompt: str, attachments: list[dict], timeout: int, on_idle=None):
    command = find_cli_command(sess.binary_override or "pi")
    if not command:
        yield {"type": "error", "message": missing_cli_message("Pi", sess.binary_override or "pi")}
        return
    if sess.native_adopted:
        yield from pi_adopted_turn(sess, command, prompt, timeout, on_idle)
        return
    native = sess.native or sess.id
    if not re.fullmatch(r"[A-Za-z0-9_.-]{1,256}", native):
        yield {"type": "error", "message": "Pi 原生会话标识无效"}
        return
    session_flag = "--session" if sess.native_ready and sess.native else "--session-id"
    cmd = [*command, "--mode", "json", session_flag, native]
    if sess.model:
        cmd += ["--model", sess.model]
    with system_file_args(sess.system, "--append-system-prompt") as system_args:
        yield from run_json_lines(sess, [*cmd, *system_args, "--", prompt], timeout,
                                  "pi", PiTurnEvents(native), on_idle)


def generic_cli_turn(sess: Session, prompt: str, attachments: list[dict],
                     timeout: int, on_idle=None):
    """Harness protocol behavior."""
    harness = sess.harness
    tpl = CLI_TEMPLATES.get(harness)
    if not tpl:
        yield {"type": "error",
               "message": f"{harness} has no CLI template on the bridge"}
        return

    # 用户可以在 session 里覆盖二进制路径（generic 必须覆盖）
    binary = sess.binary_override or tpl["binary"]
    if not binary:
        yield {"type": "error",
               "message": f"{harness} needs a binary path; set it in the agent config"}
        return
    resolved = find_cli(binary)
    if not resolved:
        yield {"type": "error",
               "message": missing_cli_message(harness, binary, detail=f"{harness} CLI not found on bridge host: {binary}")}
        return

    def expand(parts: list[str]) -> list[str]:
        out = []
        for a in parts:
            out.append(a.replace("{prompt}", prompt)
                        .replace("{model}", sess.model or "")
                        .replace("{session}", sess.native or ""))
        return out

    cmd = [resolved] + expand(tpl["args"])
    if sess.native and sess.native_ready and tpl["resume"]:
        cmd += expand(tpl["resume"])
    if sess.model and "{model}" not in " ".join(tpl["args"]):
        # 模板没声明 model 位置时，不硬塞——各家 CLI 参数不同，
        # 硬塞会报 unknown option。用户可在模板里加 {model}。
        pass

    stream = tpl.get("stream", "jsonl")

    if stream == "text":
        # 纯文本：一次性跑完，整段返回
        yield {"type": "status", "state": "starting", "harness": harness}
        try:
            p = cli_run(cmd, cwd=sess.cwd, capture_output=True,
                               text=True, timeout=timeout + 15)
        except subprocess.TimeoutExpired:
            yield {"type": "error", "message": f"{harness} turn timed out"}
            return
        if p.returncode != 0 and not p.stdout.strip():
            yield {"type": "error",
                   "message": clip(p.stderr or f"{harness} exit {p.returncode}", 2000)}
            return
        text = p.stdout.strip()
        if not text:
            yield {"type": "error",
                   "message": clip(p.stderr or f"{harness} produced no output", 2000)}
            return
        yield {"type": "delta", "text": text}
        yield {"type": "done", "text": text,
               "native_session": sess.native, "usage": {},
               "exit_code": p.returncode, "transport": "generic-cli"}
        return

    # jsonl / json：用通用解析器
    yield from run_json_lines(sess, cmd, timeout, harness, parse_generic_event, on_idle)


def parse_generic_event(obj: dict, state: dict):
    """通用 JSON 事件解析（2026-11-12）。

    各家 CLI 的 JSON 字段名不同，这里做「尽力而为」的映射：
      - 文本：text / content / message / delta / response / output
      - 结束：done / finish / complete / result
      - 错误：error / is_error

    认不出的字段忽略，不猜。
    """
    if not isinstance(obj, dict):
        return

    # 错误
    if obj.get("is_error") or obj.get("type") == "error":
        state["is_error"] = True
        err = obj.get("error") or obj.get("message") or obj.get("text") or ""
        if isinstance(err, dict):
            err = err.get("message") or str(err)
        state["error_text"] = str(err)[:2000]
        yield {"type": "error", "message": state["error_text"]}
        return

    # 文本增量
    text = None
    for key in ("delta", "text", "content", "message", "response", "output"):
        v = obj.get(key)
        if isinstance(v, str) and v:
            text = v
            break
        if isinstance(v, dict):
            inner = v.get("text") or v.get("content")
            if isinstance(inner, str) and inner:
                text = inner
                break
    if text:
        state["text"] += text
        yield {"type": "delta", "text": text}

    # 用量
    usage = obj.get("usage") or obj.get("token_usage")
    if isinstance(usage, dict) and usage:
        state["usage"] = usage

    # 会话 id
    sid = obj.get("session_id") or obj.get("sessionId") or obj.get("thread_id")
    if isinstance(sid, str) and sid:
        state["native"] = sid

    # 结束
    typ = obj.get("type") or obj.get("event") or ""
    if typ in ("done", "finish", "finished", "complete", "completed", "result"):
        final = obj.get("result") or obj.get("text") or obj.get("content") or ""
        if isinstance(final, dict):
            final = final.get("text") or final.get("content") or ""
        if isinstance(final, str) and final:
            state["final"] = final
        state["result_seen"] = True


def generic_cli_compact(sess: Session, timeout: int) -> dict:
    """通用 compact（2026-11-12）。

    大多数第三方 CLI 没有原生 compact 命令。这里返回
    「不支持」而不是伪造成功——用户看到明确提示比看到假成功好。
    """
    return {"ok": False,
            "message": f"{sess.harness} 没有原生 compact 命令；"
                       f"如需压缩请在设置里配置自定义 compact 模板。"}


class ClientDisconnected(Exception):
    pass


class RpcFrameLimit(ValueError):
    pass


class StdioRpcConnection:
    """Line-delimited RPC over a subprocess with a single turn deadline."""

    frame_limit = MAX_BODY

    def __init__(self, command, cwd, timeout, *, jsonrpc, on_idle=None, env=None):
        self.proc = cli_popen(
            command, cwd=cwd, stdin=subprocess.PIPE,
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, start_new_session=True,
            **({"env": env} if env is not None else {}),
        )
        self.jsonrpc = jsonrpc
        self.on_idle = on_idle
        try:
            if os.name == "nt":
                set_windows_pipe_nonblocking(self.proc.stdin)
                set_windows_pipe_nonblocking(self.proc.stdout)
            else:
                os.set_blocking(self.proc.stdin.fileno(), False)
        except BaseException:
            close_cli_process(self.proc)
            raise
        self.buffer = bytearray()
        self.deadline = time.monotonic() + timeout
        self.request_id = 0

    def send(self, message, deadline=None):
        if self.jsonrpc:
            message = {"jsonrpc": "2.0", **message}
        payload = memoryview(
            (json.dumps(message, ensure_ascii=False) + "\n").encode()
        )
        deadline = self.deadline if deadline is None else deadline
        next_check = time.monotonic() + 0.5
        while payload:
            now = time.monotonic()
            remaining = deadline - now
            if remaining <= 0:
                raise TimeoutError("Harness request write timed out")
            if self.on_idle and now >= next_check:
                self.on_idle()
                next_check = now + 0.5
            wait = min(remaining, next_check - now) if self.on_idle else remaining
            payload = payload[write_process_pipe(self.proc.stdin, payload, wait):]

    def request(self, method, params):
        self.request_id += 1
        self.send({"id": self.request_id, "method": method, "params": params})
        return self.request_id

    def read(self, deadline=None):
        deadline = self.deadline if deadline is None else min(self.deadline, deadline)
        while True:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise TimeoutError("Harness turn timed out")
            line_end = self.buffer.find(b"\n")
            if line_end >= 0:
                if line_end > self.frame_limit:
                    raise RpcFrameLimit("Harness frame is too large")
                line = bytes(self.buffer[:line_end])
                del self.buffer[:line_end + 1]
                msg = json.loads(line)
                if not isinstance(msg, dict) or (self.jsonrpc and msg.get("jsonrpc") != "2.0"):
                    raise ValueError("invalid Harness message")
                return msg
            if len(self.buffer) > self.frame_limit:
                raise RpcFrameLimit("Harness frame is too large")
            wait = min(remaining, 0.5) if self.on_idle else remaining
            chunks = read_process_pipes([self.proc.stdout], wait)
            if not chunks:
                if self.on_idle and deadline > time.monotonic():
                    self.on_idle()
                    continue
                raise TimeoutError("Harness turn timed out")
            chunk = chunks[0][1]
            if not chunk:
                raise EOFError("Harness process exited before the response")
            self.buffer.extend(chunk)

    def result(self, message):
        if "error" in message:
            error = message["error"]
            raise ValueError(clip(error.get("message") if isinstance(error, dict) else error, 1000)
                             or "Harness request failed")
        result = message.get("result")
        if not isinstance(result, dict):
            raise ValueError("invalid Harness response")
        return result

    def reply_to_agent(self, message, allow=False):
        self.send({"id": message["id"], "error": {"code": -32601, "message": "Unsupported client method"}})
        return None

    def call(self, method, params):
        request_id = self.request(method, params)
        while True:
            message = self.read()
            if "method" in message and "id" in message:
                self.reply_to_agent(message)
            elif "method" not in message and message.get("id") == request_id:
                return self.result(message)

    def close(self, *, exit_grace=0):
        try:
            self.proc.stdin.close()
            if exit_grace:
                self.proc.wait(timeout=exit_grace)
        except (BrokenPipeError, subprocess.TimeoutExpired):
            pass
        finally:
            close_cli_process(self.proc)


class PiConnection(StdioRpcConnection):
    def __init__(self, command, cwd, path, timeout, on_idle):
        super().__init__([*command, "--mode", "rpc", "--session", str(path)], cwd, timeout,
                         jsonrpc=False, on_idle=on_idle)

    def request(self, command, **fields):
        self.request_id += 1
        request_id = str(self.request_id)
        self.send({"type": command, "id": request_id, **fields})
        return request_id

    def read(self, deadline=None):
        while True:
            message = super().read(deadline)
            if message.get("type") != "extension_ui_request":
                return message
            if message.get("method") in ("select", "confirm", "input", "editor"):
                request_id = message.get("id")
                if not isinstance(request_id, str) or not request_id:
                    raise ValueError("invalid Pi dialog request")
                self.send({"type": "extension_ui_response", "id": request_id, "cancelled": True})

    def result(self, response, command):
        if response.get("command") != command:
            raise ValueError("invalid Pi command response")
        if response.get("success") is not True:
            raise ValueError(clip(response.get("error"), 1000) or "Pi command failed")
        data = response.get("data", {})
        if not isinstance(data, dict):
            raise ValueError("invalid Pi response data")
        return data

    def call(self, command):
        request_id = self.request(command)
        while True:
            message = self.read()
            if message.get("type") == "response" and message.get("id") == request_id:
                return self.result(message, command)

    def abort(self):
        self.on_idle = None
        self.deadline = time.monotonic() + 2
        try:
            self.call("abort")
        except (OSError, EOFError, ValueError):
            pass  # Process ownership also covers an unresponsive Pi child.


ACP_COMMANDS = {
    "opencode": (["acp"], "OpenCode login required; run opencode auth login on the host"),
    "agy": (["acp"], "Antigravity login required; run agy acp --login on the host"),
    "hermes": (["acp"], "Hermes 需要 Provider 凭据。请在主机运行 hermes model 检查配置。"),
    "dsh": (["acp"], "DeepSeek Harness 需要 Provider 凭据。请在主机检查 DSH 的 Provider 配置。"),
    "grok": (["--no-auto-update", "agent", "stdio"], "Grok login required; run grok login on the host"),
    "kiro": (["acp", "--agent-engine=v2"], "请在主机终端运行 kiro-cli login，然后继续对话。"),
}


class AcpLoginRequired(ValueError):
    pass


class AcpConnection(StdioRpcConnection):
    def __init__(self, command, harness, cwd, timeout, on_idle=None, *, profile=None):
        self.harness = harness
        args, self.login_hint = ACP_COMMANDS[harness]
        if harness == "kiro":
            command = [os.path.abspath(command[0]), *command[1:]]
            _, startup = probe_cli_startup(harness, command, on_idle=on_idle)
            if startup.get("reason") == "unsupported_version":
                raise SessionOperationError(409, "kiro_unsupported_version",
                                            f"请在主机安装 Kiro CLI {KIRO_MIN_VERSION_TEXT} 或更新版本。")
            if startup["state"] != "ready":
                raise SessionOperationError(409, "kiro_acp_start_failed",
                                            "请在主机终端运行 kiro-cli --version 检查安装。")
        self.binary = command[0]
        env = opencode_provider_env(cwd, profile) if profile else None
        super().__init__([*command, *args], cwd, timeout, jsonrpc=True, on_idle=on_idle, env=env)

    def result(self, message):
        error = message.get("error")
        if isinstance(error, dict) and error.get("code") == -32000:
            raise AcpLoginRequired(self.login_hint)
        return super().result(message)

    def authenticate_grok(self, hello):
        methods = {method.get("id") for method in (hello.get("authMethods") or [])}
        if os.environ.get("XAI_API_KEY") and "xai.api_key" in methods:
            method_id = "xai.api_key"
        elif "cached_token" in methods:
            method_id = "cached_token"
        else:
            raise ValueError(self.login_hint)
        self.call("authenticate", {"methodId": method_id, "_meta": {"headless": True}})

    @staticmethod
    def permission_option(message, kind):
        params = message.get("params")
        options = params.get("options") if isinstance(params, dict) else None
        if not isinstance(options, list):
            return None
        options = [option for option in options if isinstance(option, dict)]
        choice = next((option["optionId"] for option in options
                       if option.get("kind") == kind and isinstance(option.get("optionId"), str)
                       and option["optionId"]), None)
        if choice and sum(option.get("optionId") == choice for option in options) == 1:
            return choice
        return None

    def reply_to_agent(self, message, allow=False):
        if message["method"] != "session/request_permission":
            return super().reply_to_agent(message)
        choice = self.permission_option(message, "allow_once" if allow else "reject_once")
        outcome = {"outcome": "selected", "optionId": choice} if choice else {"outcome": "cancelled"}
        self.send({"id": message["id"], "result": {"outcome": outcome}})
        return {"type": "status", "state": "permission_allowed" if allow and choice else "permission_denied",
                "message": "已允许本次调用" if allow and choice else "已拒绝本次调用"}

    def close(self, session_id="", cancel=False, *, close_session=False):
        try:
            if cancel and session_id:
                self.send(
                    {"method": "session/cancel", "params": {"sessionId": session_id}},
                    deadline=time.monotonic() + 0.1,
                )
            elif close_session and session_id:
                self.on_idle = None
                self.deadline = min(self.deadline, time.monotonic() + 1)
                self.call("session/close", {"sessionId": session_id})
        except (OSError, EOFError, ValueError):
            pass
        finally:
            # Kiro releases its session lock on a clean exit.
            super().close(exit_grace=0.5 if self.harness == "kiro" else 0)


class AcpToolCall(dict):
    def __init__(self, tool_id, title, update):
        super().__init__(type="tool_call", id=tool_id, name=title,
                         arguments=clip(json.dumps(update.get("rawInput") or {}, ensure_ascii=False), 12_000))
        # 历史摘要使用程序化名称，实时事件继续显示工具标题。
        meta = update.get("_meta")
        grok_tool = meta.get("x.ai/tool") if isinstance(meta, dict) else None
        grok_name = grok_tool.get("name") if isinstance(grok_tool, dict) else None
        for name in (update.get("name"), grok_name):
            if isinstance(name, str) and CONTINUATION_TOOL_NAME.fullmatch(name):
                self.activity_name = name
                return
        kind = update.get("kind")
        self.activity_name = kind if kind in (
            "read", "edit", "delete", "move", "search", "execute", "think", "fetch", "switch_mode", "other",
        ) else "tool"


def acp_turn(sess: Session, prompt: str, attachments: list[dict], timeout: int,
             on_idle=None, approve=None):
    binary = sess.binary_override if sess.harness in ("hermes", "dsh") else ""
    kiro = sess.harness == "kiro"
    command = find_cli_command(binary or backend_binary_name(sess.harness))
    if not command:
        if kiro:
            yield {"type": "error", "code": "missing_cli", "message": "请将主机上的 kiro-cli 加入 PATH。"}
        else:
            yield {"type": "error", "message": f"{sess.harness} is not installed on the host"}
        return
    connection = None
    native_session = ""
    prompting = False
    close_session = False
    try:
        profile = session_provider_file(sess)
        connection = AcpConnection(command, sess.harness, sess.cwd, timeout, on_idle,
                                   **({"profile": profile} if profile else {}))
        try:
            hello = connection.call("initialize", {"protocolVersion": 1, "clientCapabilities": {}})
        except (BrokenPipeError, EOFError) as exc:
            if sess.harness == "hermes":
                raise ValueError("Hermes ACP 启动后退出。请在主机运行 hermes acp --check 检查依赖。") from None
            if sess.harness == "dsh":
                raise ValueError("DeepSeek Harness ACP 启动后退出。请在主机检查 dsh acp 的输出。") from None
            if kiro:
                # 2.36 can exit before initialize when no account is signed in.
                if probe_cli_login("kiro", command, on_idle=on_idle) == "signed_out":
                    raise AcpLoginRequired(connection.login_hint) from None
                raise SessionOperationError(409, "kiro_acp_start_failed",
                                            "Kiro ACP 启动后退出。请在主机检查 kiro-cli acp --agent-engine=v2。") from exc
            raise
        version = hello.get("protocolVersion")
        if type(version) is not int or version != 1:
            raise ValueError("Unsupported ACP version")
        if sess.harness == "grok":
            connection.authenticate_grok(hello)
        if kiro and any(isinstance(method, dict) and method.get("id") == "kiro-login"
                        for method in (hello.get("authMethods") or [])):
            raise AcpLoginRequired(connection.login_hint)
        caps = hello.get("agentCapabilities") or {}
        methods = caps.get("sessionCapabilities") or {}
        close_session = sess.harness == "dsh" and isinstance(methods.get("close"), dict)
        params = {"cwd": sess.cwd, "mcpServers": []}
        if sess.native:
            if not isinstance(sess.native, str) or not NATIVE_ID_RE.fullmatch(sess.native):
                raise ValueError("invalid ACP session ID")
            source_info = None
            if sess.native_adopted:
                require_workspace_capability(scoped_acp_capabilities(connection, sess.harness, sess.cwd, hello))
                if sess.harness == "opencode":
                    source_info = opencode_native_info(connection, sess.cwd, sess.native)
                else:
                    connection.frame_limit = 8 * 1024 * 1024
                    try:
                        find_native_row(connection, sess.harness, sess.cwd, sess.native)
                    finally:
                        connection.frame_limit = MAX_BODY
            params["sessionId"] = sess.native
            # Hermes 的 resume 在找不到原 ID 时可能创建新会话。
            if kiro and caps.get("loadSession") is not True:
                raise SessionOperationError(409, "kiro_resume_unsupported",
                                            "当前 Kiro ACP 会话不支持恢复。请新建会话。")
            if (kiro or sess.harness == "hermes") and caps.get("loadSession") is True:
                opened = connection.call("session/load", params)
            elif isinstance(methods.get("resume"), dict):
                opened = connection.call("session/resume", params)
            elif caps.get("loadSession") is True:
                opened = connection.call("session/load", params)
            else:
                raise ValueError("This ACP agent cannot resume its native session")
            if opened.get("sessionId", sess.native) != sess.native:
                raise SessionOperationError(409, "native_selection_changed", "the CLI opened a different session")
            native_session = sess.native
            if sess.native_adopted:
                if source_info is not None:
                    current = opencode_native_info(connection, sess.cwd, sess.native)
                    if opencode_source_state(current) != opencode_source_state(source_info):
                        raise SessionOperationError(409, "native_selection_changed", "the OpenCode session changed during resume")
                    sess.model = verified_opencode_model(current, opened)
                else:
                    sess.model = native_current_model(opened)
        else:
            opened = connection.call("session/new", params)
            native_session = opened.get("sessionId", "")
            if not isinstance(native_session, str) or not NATIVE_ID_RE.fullmatch(native_session):
                raise ValueError("ACP agent returned an invalid session ID")

        # Only set the configured model when the agent exposes a model option.
        if sess.model and not sess.native_adopted:
            option = next((o for o in (opened.get("configOptions") or [])
                           if o.get("category") == "model"), None)
            models = opened.get("models") or {}
            # Antigravity publishes effort-specific IDs in availableModels. Its
            # configOptions model picker accepts the family ID separately from effort.
            combined_choice = sess.harness == "agy" and any(
                isinstance(row, dict) and row.get("modelId") == sess.model
                for row in models.get("availableModels") or []
            )
            if option is None or combined_choice or kiro:
                if not models:
                    raise ValueError("This ACP agent does not expose model selection")
                if models.get("currentModelId") != sess.model:
                    connection.call("session/set_model", {
                        "sessionId": native_session, "modelId": sess.model,
                    })
            elif option.get("currentValue") != sess.model:
                connection.call("session/set_config_option", {
                    "sessionId": native_session, "configId": option["id"], "value": sess.model,
                })

        if not sess.native:
            yield {"type": "session", "native_session": native_session}
        prompting = True
        request_id = connection.request("session/prompt", {
            "sessionId": native_session, "prompt": [{"type": "text", "text": prompt}],
        })
        text_parts = []
        tool_names = {}
        tool_inputs = {}
        finished_tools = set()
        final = None
        turn_ended = False
        drain_until = drain_limit = None
        while True:
            try:
                message = connection.read(drain_until)
            except (TimeoutError, EOFError) as exc:
                if final is None:
                    raise
                if kiro:
                    raise SessionOperationError(502, "kiro_turn_incomplete",
                                                "Kiro ACP 未报告本轮结束。") from exc
                break
            if "method" in message:
                if "id" in message:
                    allow = False
                    params = message.get("params")
                    if (approve and (not turn_ended if kiro else final is None)
                            and message["method"] == "session/request_permission"
                            and isinstance(params, dict)
                            and params.get("sessionId") == native_session
                            and connection.permission_option(message, "allow_once")):
                        call = params.get("toolCall")
                        if isinstance(call, dict):
                            tool_id = call.get("toolCallId")
                            if not isinstance(tool_id, str):
                                tool_id = ""
                            if tool_id not in finished_tools:
                                # DSH 的审批请求通过 toolCallId 引用先前的工具事件。
                                title = call.get("title") or tool_names.get(tool_id) or "工具调用"
                                detail = call.get("rawInput")
                                if detail is None:
                                    detail = tool_inputs.get(tool_id)
                                if detail is not None:
                                    allow = (yield from approve(title, detail, connection.deadline)) is True
                    event = connection.reply_to_agent(message, allow=allow)
                    if event is not None:
                        yield event
                elif message["method"] == "session/update":
                    params = message.get("params") or {}
                    if params.get("sessionId") != native_session:
                        continue
                    if drain_limit is not None:
                        drain_until = min(drain_limit, time.monotonic() + 0.35)
                    update = params.get("update") or {}
                    kind = update.get("sessionUpdate")
                    if kiro and kind == "turn_end":
                        turn_ended = True
                        if final is not None:
                            prompting = False
                            break
                    elif kind in ("agent_message_chunk", "agent_thought_chunk"):
                        content = update.get("content") or {}
                        chunk = content.get("text")
                        if content.get("type") == "text" and isinstance(chunk, str) and chunk:
                            if kind == "agent_message_chunk":
                                text_parts.append(chunk)
                                yield {"type": "text", "text": chunk}
                            else:
                                yield {"type": "thinking", "text": chunk}
                    elif kind in ("tool_call", "tool_call_update"):
                        tool_id = update.get("toolCallId")
                        if not isinstance(tool_id, str) or not tool_id:
                            continue
                        if tool_id in finished_tools:
                            continue
                        if update.get("rawInput") is not None:
                            tool_inputs[tool_id] = clip(json.dumps(update["rawInput"], ensure_ascii=False), 12_000)
                        if tool_id not in tool_names:
                            name = update.get("title") or update.get("kind") or "tool"
                            tool_names[tool_id] = name
                            yield AcpToolCall(tool_id, name, update)
                        if update.get("status") in ("completed", "failed"):
                            finished_tools.add(tool_id)
                            blocks = update.get("content") or []
                            texts = [block["content"]["text"] for block in blocks
                                     if isinstance(block, dict) and block.get("type") == "content"
                                     and isinstance(block.get("content"), dict)
                                     and block["content"].get("type") == "text"
                                     and isinstance(block["content"].get("text"), str)]
                            content = "\n".join(texts) if texts else update.get("rawOutput")
                            if content is None:
                                content = blocks
                            result = {"type": "tool_result", "id": tool_id, "name": tool_names[tool_id],
                                      "content": clip(content if isinstance(content, str) else
                                                      json.dumps(content, ensure_ascii=False), 12_000),
                                      "is_error": update.get("status") == "failed"}
                            if tool_id in tool_inputs:
                                result["arguments"] = tool_inputs.pop(tool_id)
                            yield result
                continue
            if message.get("id") != request_id or final is not None:
                continue
            final = connection.result(message)
            # Kiro V2 may acknowledge the prompt while the turn is still streaming.
            if kiro and final.get("stopReason") == "end_turn" and not turn_ended:
                continue
            prompting = False
            if sess.harness != "grok" or final.get("stopReason") != "end_turn":
                break
            # Grok may flush its last session updates after the prompt response.
            received_at = time.monotonic()
            drain_until = received_at + 0.35
            drain_limit = received_at + 2
        reason = final.get("stopReason")
        if not reason or reason in ("cancelled", "refusal"):
            yield {"type": "error", "message": f"ACP turn stopped: {reason or 'unknown'}"}
        elif reason != "end_turn":
            yield {"type": "error", "message": f"ACP turn limit reached: {reason}"}
        else:
            yield {"type": "done", "text": "".join(text_parts), "stop_reason": reason,
                   "native_session": native_session}
    except AcpLoginRequired as exc:
        yield {"type": "error", "message": str(exc), **({"code": "kiro_login_required"} if kiro else {})}
    except SessionOperationError as exc:
        yield {"type": "error", "code": exc.code, "message": str(exc)}
    except (OSError, EOFError, ValueError, KeyError, TypeError, AttributeError) as exc:
        if sess.native_adopted:
            yield {"type": "error", "code": "native_cli_error", "message": "the CLI could not continue this native session"}
        else:
            yield {"type": "error", "message": clip(exc, 1000)}
    finally:
        if connection:
            connection.close(native_session, prompting, close_session=close_session)


class CodexConnection(StdioRpcConnection):
    def __init__(self, command, cwd, timeout, on_idle=None, *, provider_config=None, env=None):
        self.command = tuple(command)
        self.provider_config = provider_config or {}
        provider = self.provider_config.get("model_provider")
        args = [*self.command, "app-server", "--listen", "stdio://"]
        if provider:
            quoted = json.dumps(provider)
            args += ["-c", f"model_provider={quoted}"]
            if provider in self.provider_config.get("model_providers", {}):
                # Older App Servers compare the thread's Provider against the startup selection.
                # Supply the full definition only in the private thread RPC.
                args += ["-c", f'model_providers={{{quoted}={{name={quoted},base_url="http://127.0.0.1:0"}}}}']
        super().__init__(args, cwd, timeout, jsonrpc=False, on_idle=on_idle, env=env)

    def initialize(self):
        self.call("initialize", {
            "clientInfo": {"name": "orionekox", "title": "OrionekoX", "version": BRIDGE_VERSION},
        })
        self.send({"method": "initialized", "params": {}})

    def open_thread(self, sess: Session) -> str:
        self.initialize()
        if sess.native_adopted:
            capability = codex_workspace_capabilities(self.command)
            require_workspace_capability(capability)
            self.frame_limit = 8 * 1024 * 1024
            try:
                find_native_row(self, "codex", sess.cwd, sess.native)
                before = codex_read_source(self, sess.cwd, sess.native, turns=False)
                result = self.call("thread/resume", {"threadId": sess.native, "excludeTurns": True})
                verified_codex_thread(result, sess.cwd, sess.native)
                if (result.get("cwd") != sess.cwd or not before.get("model") or not before.get("modelProvider")
                        or result.get("model") != before["model"] or result.get("modelProvider") != before["modelProvider"]):
                    raise SessionOperationError(409, "native_settings_changed", "Codex could not restore the original workspace and model")
                sess.model = qualified_native_model_id(result["model"])
                return sess.native
            finally:
                self.frame_limit = MAX_BODY
        params = {"cwd": sess.cwd, "approvalPolicy": "on-request", "sandbox": "workspace-write"}
        if self.provider_config:
            params["config"] = self.provider_config
            if provider := self.provider_config.get("model_provider"):
                params["modelProvider"] = provider
        if sess.model:
            params["model"] = sess.model
        if system := sess.system.strip():
            params["developerInstructions"] = system
        if sess.native:
            result = self.call("thread/resume", {
                **params, "threadId": sess.native, "excludeTurns": True,
            })
        else:
            result = self.call("thread/start", params)
        if "modelProvider" in params and result.get("modelProvider") != params["modelProvider"]:
            raise SessionOperationError(409, "profile_unavailable", "Codex 没有启用所选的 Provider。")
        thread_id = (result.get("thread") or {}).get("id")
        if not isinstance(thread_id, str) or not NATIVE_ID_RE.fullmatch(thread_id):
            raise ValueError("Codex returned an invalid thread ID")
        if sess.native and thread_id != sess.native:
            raise ValueError("Codex returned a different thread")
        return thread_id

    def reply_to_agent(self, message, allow=False):
        if message["method"] not in (
            "item/commandExecution/requestApproval", "item/fileChange/requestApproval",
        ):
            return super().reply_to_agent(message)
        self.send({"id": message["id"], "result": {"decision": "accept" if allow else "decline"}})
        return {"type": "status", "state": "permission_allowed" if allow else "permission_denied",
                "message": "已允许本次调用" if allow else "已拒绝本次调用"}


def codex_tool_fields(item: dict):
    kind = item.get("type")
    if kind == "commandExecution":
        return "terminal", item.get("command"), item.get("aggregatedOutput")
    if kind == "fileChange":
        changes = item.get("changes") or []
        return "edit", [change.get("path") for change in changes if isinstance(change, dict)], changes
    if kind == "mcpToolCall":
        return item.get("tool") or "MCP", item.get("arguments"), item.get("error") or item.get("result")
    if kind in ("webSearch", "dynamicToolCall"):
        return item.get("tool") or "search", item.get("arguments") or item.get("query"), item.get("contentItems")
    return None


def codex_usage(params: dict) -> dict:
    report = params.get("tokenUsage")
    if not isinstance(report, dict):
        return {}
    last = report.get("last")
    if not isinstance(last, dict):
        last = {}
    usage = {
        target: last[key]
        for key, target in (
            ("inputTokens", "input_tokens"),
            ("outputTokens", "output_tokens"),
            ("totalTokens", "total_tokens"),
        )
        if type(last.get(key)) is int and last[key] >= 0
    }
    context = {"usage": usage} if usage else {}
    if "input_tokens" in usage:
        context["prompt_tokens"] = usage["input_tokens"]
    window = report.get("modelContextWindow")
    if type(window) is int and window > 0:
        context["context_budget"] = window
    return context


class CodexTurnUsage:
    """Use the live thread ledger and attribute each increment to this turn's model receipt."""

    def __init__(self, fresh):
        self.last_total = (0, 0) if fresh else None
        self.inputs = self.outputs = 0
        self.incomplete = False
        self.pending_item = False
        self.unchanged_after_item = False
        self.tool_completed = False

    @staticmethod
    def counts(receipt):
        inp = token_sum(receipt, "inputTokens")
        out = token_sum(receipt, "outputTokens")
        return (inp, out) if inp is not None and out is not None else None

    def restore(self, receipt):
        self.last_total = self.counts(receipt.get("total"))

    def item(self, started=False, tool_completed=False):
        # A fresh thread may omit the first notification entirely. A later model item
        # after a completed tool then has no receipt for the preceding model step.
        if self.unchanged_after_item or (started and self.tool_completed):
            self.incomplete = True
        self.pending_item = True
        self.tool_completed |= tool_completed

    def observe(self, receipt):
        total = self.counts(receipt.get("total"))
        last = self.counts(receipt.get("last"))
        if total is None or last is None or self.last_total is None:
            self.incomplete = True
            return
        if total == self.last_total:
            # Rate-limit or missing-usage notifications can repeat the previous model receipt.
            self.unchanged_after_item = self.pending_item
            return
        delta = (total[0] - self.last_total[0], total[1] - self.last_total[1])
        if delta != last:
            self.incomplete = True
        self.inputs += last[0]
        self.outputs += last[1]
        self.last_total = total
        self.pending_item = self.unchanged_after_item = self.tool_completed = False

    def result(self):
        if self.incomplete or self.pending_item:
            return {}
        return turn_token_fields(self.inputs, self.outputs)


def codex_session_connection(command, sess, timeout, on_idle=None):
    profile = session_provider_file(sess)
    if not profile:
        return CodexConnection(command, sess.cwd, timeout, on_idle)
    try:
        config = desktop_module("ox_native_profiles").codex_provider_overrides(profile)
    except (OSError, ValueError, TypeError, RuntimeError):
        raise SessionOperationError(409, "profile_unavailable",
                                    "无法读取 Codex 的 TOML Provider 配置。") from None
    env = None
    gateway = desktop_module("ox_model_gateway")
    credentials = desktop_module("ox_gateway_credentials")
    if gateway and credentials:
        try:
            helper = Path(__file__).absolute().with_name("ox-cli.py")
            config, env = gateway.managed_codex_config(config, credentials.ENV_NAME, helper)
        except ValueError as exc:
            raise SessionOperationError(409, "profile_unavailable", str(exc)) from None
    return CodexConnection(command, sess.cwd, timeout, on_idle, provider_config=config, env=env)


def codex_turn(sess: Session, prompt: str, attachments: list[dict], timeout: int,
               on_idle=None, approve=None):
    command = find_cli_command("codex")
    if not command:
        yield {"type": "error", "message": "Codex CLI is not installed on the host"}
        return
    connection = None
    thread_id = turn_id = ""
    active = False
    try:
        connection = codex_session_connection(command, sess, timeout, on_idle)
        fresh_thread = not sess.native
        thread_id = connection.open_thread(sess)
        turn_usage = CodexTurnUsage(fresh_thread)
        observed_items = set()
        current_started = False
        inputs = [{"type": "text", "text": prompt}]
        for attachment in attachments:
            if attachment["kind"] == "image" and attachment["mime"] in (
                "image/png", "image/jpeg", "image/webp", "image/gif",
            ):
                inputs.append({"type": "localImage", "path": attachment["path"]})
        request_id = connection.request("turn/start", {"threadId": thread_id, "input": inputs})
        queued = []
        while not turn_id:
            message = connection.read()
            if "method" in message and "id" in message:
                if (message.get("params") or {}).get("threadId") == thread_id and len(queued) < 128:
                    queued.append(message)
                elif event := connection.reply_to_agent(message):
                    yield event
            elif message.get("id") == request_id:
                turn_id = (connection.result(message).get("turn") or {}).get("id")
                if not isinstance(turn_id, str) or not turn_id:
                    raise ValueError("Codex returned an invalid turn ID")
            elif (message.get("params") or {}).get("threadId") == thread_id:
                if len(queued) >= 128:
                    raise ValueError("Codex returned too many events before acknowledging the turn")
                queued.append(message)
        active = True
        text = {}
        started = set()
        finished = set()
        file_changes = {}
        queued_events = iter(queued)
        while True:
            message = next(queued_events, None) or connection.read()
            method = message.get("method", "")
            if method and "id" in message:
                params = message.get("params") or {}
                allow = False
                if (approve and params.get("threadId") == thread_id and params.get("turnId") == turn_id
                        and method in ("item/commandExecution/requestApproval", "item/fileChange/requestApproval")
                        and (params.get("availableDecisions") is None
                             or "accept" in params["availableDecisions"])):
                    network = params.get("networkApprovalContext") or {}
                    if network:
                        title, detail = "网络访问", network.get("host")
                    elif method == "item/fileChange/requestApproval":
                        title = "修改文件"
                        detail = file_changes.get(params.get("itemId"))
                    else:
                        title, detail = "运行命令", params.get("command")
                    allow = yield from approve(title, detail, connection.deadline)
                if event := connection.reply_to_agent(message, allow=allow):
                    yield event
                continue
            params = message.get("params") or {}
            if params.get("threadId") != thread_id:
                continue
            if method == "turn/completed":
                turn = params.get("turn") or {}
                if turn.get("id") != turn_id:
                    continue
                active = False
                if turn.get("status") == "completed":
                    if not sess.native:
                        yield {"type": "session", "native_session": thread_id}
                    reply = "\n\n".join(part for part in text.values() if part)
                    yield {"type": "done", "text": reply, "turn_metrics": turn_usage.result(),
                           "native_session": thread_id}
                else:
                    error = turn.get("error") or {}
                    yield {"type": "error", "message": clip(error.get("message"), 1000)
                           or f"Codex turn {turn.get('status', 'failed')}"}
                return
            if method == "turn/started" and (params.get("turn") or {}).get("id") == turn_id:
                current_started = True
            if params.get("turnId") != turn_id:
                if (method == "thread/tokenUsage/updated" and not fresh_thread and not current_started
                        and params.get("turnId") and isinstance(params.get("tokenUsage"), dict)):
                    # thread/resume replays the previous native turn after its RPC response.
                    turn_usage.restore(params["tokenUsage"])
                continue
            current_started = True
            if method == "thread/tokenUsage/updated":
                if isinstance(params.get("tokenUsage"), dict):
                    turn_usage.observe(params["tokenUsage"])
                if context := codex_usage(params):
                    yield {"type": "status", "state": "context", **context}
            elif method in ("item/agentMessage/delta", "item/reasoning/summaryTextDelta"):
                delta = params.get("delta")
                item_id = params.get("itemId")
                if isinstance(delta, str) and delta and isinstance(item_id, str):
                    if method == "item/agentMessage/delta":
                        if item_id not in text and any(text.values()):
                            yield {"type": "text", "text": "\n\n"}
                        text[item_id] = text.get(item_id, "") + delta
                        yield {"type": "text", "text": delta}
                    else:
                        yield {"type": "thinking", "text": delta}
            elif method in ("item/started", "item/completed"):
                item = params.get("item") or {}
                item_id = item.get("id")
                if not isinstance(item_id, str) or not item_id:
                    continue
                if item.get("type") in ("collabAgentToolCall", "subAgentActivity"):
                    # A separate agent thread has its own ledger.
                    turn_usage.incomplete = True
                tool_item = item.get("type") in ("commandExecution", "fileChange", "mcpToolCall",
                                                 "dynamicToolCall", "webSearch", "imageView", "sleep")
                if ((tool_item or item.get("type") in ("agentMessage", "reasoning", "plan", "imageGeneration"))
                        and (method, item_id) not in observed_items):
                    observed_items.add((method, item_id))
                    turn_usage.item(started=method == "item/started",
                                    tool_completed=tool_item and method == "item/completed")
                if method == "item/started" and item.get("type") == "fileChange":
                    paths = [change.get("path") for change in item.get("changes") or []
                             if isinstance(change, dict) and isinstance(change.get("path"), str)]
                    if paths:
                        file_changes[item_id] = "\n".join(paths)
                if item.get("type") == "agentMessage" and method == "item/completed":
                    final_text = item.get("text")
                    if isinstance(final_text, str):
                        if item_id not in text and final_text:
                            if any(text.values()):
                                yield {"type": "text", "text": "\n\n"}
                            yield {"type": "text", "text": final_text}
                        text[item_id] = final_text
                if fields := codex_tool_fields(item):
                    name, arguments, output = fields
                    if item_id not in started:
                        started.add(item_id)
                        yield {"type": "tool_call", "id": item_id, "name": name,
                               "item_type": item["type"],
                               "arguments": clip(arguments if isinstance(arguments, str) else
                                                 json.dumps(arguments, ensure_ascii=False), 12_000)}
                    if method == "item/completed" and item_id not in finished:
                        finished.add(item_id)
                        state = item.get("status")
                        yield {"type": "tool_result", "id": item_id, "name": name,
                               "content": clip(output if isinstance(output, str) else
                                               json.dumps(output, ensure_ascii=False), 12_000),
                               "is_error": state in ("failed", "declined", "interrupted"),
                               "outcome": {"declined": "rejected", "interrupted": "cancelled"}.get(
                                   state, "failed" if state == "failed" else "success")}
    except SessionOperationError as exc:
        yield {"type": "error", "code": exc.code, "message": str(exc)}
    except (OSError, EOFError, ValueError, KeyError, TypeError, AttributeError) as exc:
        if sess.native_adopted:
            yield {"type": "error", "code": "native_cli_error", "message": "Codex could not continue this native session"}
        else:
            yield {"type": "error", "message": clip(exc, 1000)}
    finally:
        if connection:
            if active:
                try:
                    connection.send({"id": -1, "method": "turn/interrupt",
                                     "params": {"threadId": thread_id, "turnId": turn_id}},
                                    deadline=time.monotonic() + 0.1)
                except OSError:
                    pass
            connection.close()


def codex_compact(sess: Session, timeout: int) -> dict:
    if not sess.native:
        return {"ok": False, "message": "请先完成一轮 Codex 对话"}
    command = find_cli_command("codex")
    if not command:
        return {"ok": False, "message": "Codex CLI is not installed on the host"}
    connection = None
    try:
        connection = codex_session_connection(command, sess, timeout)
        thread_id = connection.open_thread(sess)
        request_id = connection.request("thread/compact/start", {"threadId": thread_id})
        accepted = False
        completed_item = ""
        completed_turn = None
        context = {}
        while not (accepted and completed_turn):
            message = connection.read()
            method = message.get("method")
            if "id" in message:
                if method:
                    connection.reply_to_agent(message)
                elif message["id"] == request_id:
                    connection.result(message)
                    accepted = True
                continue
            params = message.get("params") or {}
            if params.get("threadId") != thread_id:
                continue
            if method == "item/completed":
                item = params.get("item") or {}
                if item.get("type") == "contextCompaction":
                    completed_item = params.get("turnId")
            elif method == "thread/tokenUsage/updated":
                context = codex_usage(params)
            elif method == "turn/completed":
                completed_turn = params.get("turn")
        if (completed_turn.get("status") != "completed" or not completed_item
                or completed_turn.get("id") != completed_item):
            error = completed_turn.get("error") or {}
            return {"ok": False, "message": clip(error.get("message"), 1000) or "Codex 未完成上下文压缩"}
        if context:
            sess.last_context = {**sess.last_context, **context, "harness": "codex",
                                 "updated_at": int(time.time())}
        return {"ok": True, "message": "Codex 已压缩上下文", "native_session": thread_id}
    except (OSError, EOFError, ValueError, TypeError, AttributeError) as exc:
        return {"ok": False, "message": clip(exc, 1000)}
    finally:
        if connection:
            connection.close()


TURNERS = {
    "agy": acp_turn,
    "grok": acp_turn,
    "kiro": acp_turn,
    "codex": codex_turn,
    "fake": fake_turn,
    "claude": claude_turn,
    "commandcode": commandcode_turn,
    "opencode": opencode_turn,
    "openclaw": openclaw_turn,
    "hermes": acp_turn,
    "codebuddy": generic_cli_turn,
    "dsh": acp_turn,
    "pi": pi_turn,
    "generic": generic_cli_turn,
}
COMPACTERS = {
    "agy": generic_cli_compact,
    "grok": generic_cli_compact,
    "kiro": generic_cli_compact,
    "codex": codex_compact,
    "fake": lambda s, t: fake_compact(s),
    "claude": claude_compact,
    "commandcode": commandcode_compact,
    "opencode": opencode_compact,
    "openclaw": openclaw_compact,
    # 2026-11-12：新 harness 没有原生 compact，返回明确「不支持」
    "hermes": generic_cli_compact,
    "codebuddy": generic_cli_compact,
    "dsh": generic_cli_compact,
    "pi": generic_cli_compact,
    "generic": generic_cli_compact,
}

CAPABILITIES = {
    "codex": {"label": "Codex", "transport": "app-server-stdio",
              "resume": True, "compact": True, "streaming": True,
              "tools": True, "multimodal": "native localImage"},
    "agy": {"label": "Antigravity", "transport": "acp-stdio",
            "resume": True, "compact": False, "streaming": True,
            "tools": True, "multimodal": "path-handoff"},
    "grok": {"label": "Grok Build", "transport": "acp-stdio",
             "resume": True, "compact": False, "streaming": True,
             "tools": True, "multimodal": "path-handoff"},
    # Host 创建的 Kiro 会话按 ACP 的 loadSession 能力续聊。
    "kiro": {"label": "Kiro CLI", "transport": "acp-stdio",
             "resume": False, "compact": False, "streaming": True,
             "tools": True, "multimodal": "path-handoff"},
    "claude": {"label": "Claude Code", "transport": "print-session",
               "resume": True, "compact": True, "streaming": True,
               "tools": True, "multimodal": "path-handoff",
               "compact_transport": "print /compact"},
    "commandcode": {"label": "CommandCode", "transport": "ndjson-resume",
                    "resume": True, "compact": True, "streaming": True,
                    "tools": True, "multimodal": "path-handoff",
                    "compact_transport": "interactive PTY /compact"},
    "opencode": {"label": "OpenCode", "transport": "run-session",
                 "resume": True, "compact": True, "streaming": True,
                 "tools": True, "multimodal": "native --file",
                 "compact_transport": "HTTP session compact"},
    "openclaw": {"label": "OpenClaw", "transport": "gateway-cli",
                 "resume": True, "compact": True, "streaming": False,
                 "tools": "final text only", "multimodal": "payload mediaUrl",
                 "compact_transport": "Gateway sessions.compact"},
    "hermes": {"label": "Hermes", "transport": "acp-stdio",
               "resume": True, "compact": False, "streaming": True,
               "tools": True, "multimodal": "path-handoff"},
    "codebuddy": {"label": "CodeBuddy", "transport": "generic-cli",
                  "resume": True, "compact": False, "streaming": True,
                  "tools": "CLI 自身", "multimodal": "path-handoff",
                  "compact_transport": "无（需自定义）"},
    "dsh": {"label": "DeepSeek Harness", "transport": "acp-stdio",
            "resume": True, "compact": False, "streaming": True,
            "tools": True, "multimodal": "path-handoff"},
    "pi": {"label": "Pi", "transport": "pi-json",
           "resume": True, "compact": False, "streaming": True,
           "tools": True, "multimodal": "path-handoff",
           "compact_transport": "无"},
    "generic": {"label": "通用 Harness", "transport": "generic-cli",
                "resume": False, "compact": False, "streaming": False,
                "tools": "由模板决定", "multimodal": "由模板决定",
                "compact_transport": "无（需自定义）"},
    "fake": {"label": "Fake (tests)", "transport": "in-process",
             "resume": True, "compact": True, "streaming": True,
             "tools": True, "multimodal": "test-only",
             "compact_transport": "in-process"},
}


def find_backend_commands() -> dict[str, list[str]]:
    commands = {}
    for harness in HARNESSES:
        if harness in ("fake", "generic"):
            continue
        command = find_cli_command(backend_binary_name(harness))
        if command and os.path.isfile(command[0]):
            commands[harness] = command
    return commands


def installed_backends() -> list[str]:
    return [harness for harness, command in find_backend_commands().items()
            if harness != "kiro" or probe_cli_startup(harness, command)[1]["state"] == "ready"]


def claude_models(command, cwd, timeout):
    request_id = uuid.uuid4().hex
    request = {"type": "control_request", "request_id": request_id, "request": {"subtype": "initialize"}}
    command = [*command, "--print", "--input-format", "stream-json", "--output-format", "stream-json",
               "--verbose", "--safe-mode", "--no-session-persistence"]
    with tempfile.TemporaryFile() as output:
        try:
            result = cli_run(command, cwd=cwd, input=(json.dumps(request) + "\n").encode(),
                                    stdout=output, stderr=subprocess.DEVNULL, timeout=timeout)
        except subprocess.TimeoutExpired:
            raise TimeoutError("Claude model query timed out") from None
        if result.returncode:
            raise ValueError("Claude could not list models")
        if output.seek(0, os.SEEK_END) > 8 * 1024 * 1024:
            raise ValueError("Claude initialization response is too large")
        output.seek(0)
        for line in output:
            if not line.strip():
                continue
            message = json.loads(line)
            if not isinstance(message, dict) or message.get("type") != "control_response":
                continue
            reply = message.get("response")
            if not isinstance(reply, dict) or reply.get("request_id") != request_id:
                continue
            info = reply.get("response")
            if (reply.get("subtype") != "success" or not isinstance(info, dict)
                    or not isinstance(info.get("models"), list)):
                raise ValueError("Claude did not return a model catalog")
            for row in info["models"]:
                if not isinstance(row, dict):
                    raise ValueError("invalid Claude model entry")
                yield row.get("value"), row.get("displayName") or row.get("value")
            return
    raise ValueError("Claude did not answer the model query")


def codex_models(command, cwd, timeout):
    connection = CodexConnection(command, cwd, timeout)
    try:
        connection.initialize()
        params = {"limit": 100, "includeHidden": False}
        seen_cursors = set()
        while True:
            page = connection.call("model/list", params)
            if not isinstance(page.get("data"), list):
                raise ValueError("invalid Codex model list")
            for item in page["data"]:
                if not isinstance(item, dict):
                    raise ValueError("invalid Codex model entry")
                if not item.get("hidden"):
                    yield item.get("model") or item.get("id"), item.get("displayName")
            cursor = page.get("nextCursor")
            if cursor is None:
                break
            if not isinstance(cursor, str) or not cursor or cursor in seen_cursors or len(seen_cursors) >= 64:
                raise ValueError("invalid Codex model cursor")
            seen_cursors.add(cursor)
            params = {**params, "cursor": cursor}
    finally:
        connection.close()


def opencode_models(command, cwd, timeout):
    deadline = time.monotonic() + timeout

    def output(arguments):
        proc = cli_popen([*command, "models", *arguments], cwd=cwd,
                                stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                                stderr=subprocess.PIPE, start_new_session=True,
                                env={**os.environ, "NO_COLOR": "1"})
        data = bytearray()
        try:
            for stdout, chunk in process_output(proc, deadline - time.monotonic(), None):
                if stdout:
                    data.extend(chunk)
                    if len(data) > 1024 * 1024:
                        raise ValueError("OpenCode model catalog is too large")
            if proc.wait() != 0:
                raise ValueError("OpenCode could not list models")
        finally:
            close_cli_process(proc)
        return data.decode("utf-8")

    # OpenCode 2 can read the project in a private process. OpenCode 1 uses the plain command.
    standalone = "--standalone" in output(["--help"])
    for line in output(["--standalone"] if standalone else []).splitlines():
        model = line.strip()
        if re.fullmatch(r"[^/\s]+/\S+", model):
            yield model, model


def pi_models(command, cwd, timeout):
    connection = StdioRpcConnection([*command, "--mode", "rpc", "--no-session"], cwd, timeout, jsonrpc=False)
    try:
        connection.send({"id": "models", "type": "get_available_models"})
        while True:
            reply = connection.read()
            if reply.get("type") != "response" or reply.get("id") != "models":
                continue
            data = reply.get("data")
            if (reply.get("command") != "get_available_models" or reply.get("success") is not True
                    or not isinstance(data, dict) or not isinstance(data.get("models"), list)):
                raise ValueError("invalid Pi model list")
            for model in data["models"]:
                if not isinstance(model, dict):
                    raise ValueError("invalid Pi model entry")
                provider = model.get("provider")
                model_id = model.get("id")
                if not isinstance(provider, str) or not provider or not isinstance(model_id, str) or not model_id:
                    raise ValueError("invalid Pi model identifier")
                yield provider + "/" + model_id, model.get("name")
            return
    finally:
        connection.close()


def models_command_lines(command, cwd, timeout):
    with tempfile.TemporaryFile() as output:
        try:
            result = cli_run(command, cwd=cwd, stdin=subprocess.DEVNULL, stdout=output,
                                    stderr=subprocess.DEVNULL, timeout=timeout,
                                    env={**os.environ, "NO_COLOR": "1"})
        except subprocess.TimeoutExpired:
            raise TimeoutError("CLI model query timed out") from None
        if result.returncode:
            raise ValueError("CLI could not list models")
        if output.tell() > 1024 * 1024:
            raise ValueError("CLI model catalog is too large")
        output.seek(0)
        return strip_ansi(output.read().decode("utf-8")).splitlines()


def agy_models(command, cwd, timeout):
    for line in models_command_lines([*command, "models"], cwd, timeout):
        if not line.strip():
            continue
        model, separator, label = line.partition("\t")
        if not separator or not model or any(c.isspace() for c in model):
            raise ValueError("invalid Antigravity model row")
        yield model, label.strip() or model


def grok_models(command, cwd, timeout):
    lines = models_command_lines([*command, "--no-auto-update", "models"], cwd, timeout)
    try:
        start = next(i for i, line in enumerate(lines) if line.strip() == "Available models:")
    except StopIteration:
        raise ValueError("Grok did not return a model catalog") from None
    for line in lines[start + 1:]:
        if not line.strip():
            continue
        row = re.fullmatch(r"\s*[*-]\s+(\S+)(?:\s+\(default\))?\s*", line)
        if row is None:
            raise ValueError("invalid Grok model row")
        yield row[1], row[1]


MODEL_CATALOGS = {
    "agy": agy_models, "claude": claude_models, "codex": codex_models,
    "grok": grok_models, "opencode": opencode_models, "pi": pi_models,
}


def backend_models(harness: str, cwd: str, timeout: int = 12) -> list[dict]:
    reader = MODEL_CATALOGS.get(harness)
    if reader is None:
        raise SessionOperationError(422, "unsupported_catalog", "CLI does not expose a model catalog")
    command = find_cli_command(harness)
    if not command:
        raise SessionOperationError(409, "missing_cli", "CLI is not installed")
    models = {}
    with closing(reader(command, cwd, timeout)) as entries:
        for model, label in entries:
            if not isinstance(model, str) or not 0 < len(model) <= 200 or not model.isprintable():
                raise ValueError("invalid CLI model identifier")
            if not isinstance(label, str) or not label.isprintable() or len(label) > 200:
                label = model
            models.setdefault(model, label)
            if len(models) > 4096:
                raise ValueError("CLI model catalog is too large")
    return [{"id": model, "label": label} for model, label in models.items()]


CLI_STARTUP_TIMEOUT = 6


_startup_probe_cache: ContextVar[dict | None] = ContextVar("ox_startup_probe_cache", default=None)


@contextmanager
def cached_startup_probes():
    existing = _startup_probe_cache.get()
    if existing is not None:
        yield existing
        return
    cache = {}
    token = _startup_probe_cache.set(cache)
    try:
        yield cache
    finally:
        _startup_probe_cache.reset(token)


def probe_cli_startup(harness, command, *, on_idle=None):
    cache = _startup_probe_cache.get()
    key = (harness, tuple(command)) if cache is not None and on_idle is None else None
    if key is not None and key in cache:
        version, startup = cache[key]
        return version, dict(startup)
    version, startup = _probe_cli_startup_uncached(harness, command, on_idle=on_idle)
    if key is not None:
        cache[key] = (version, dict(startup))
    return version, startup


def _probe_cli_startup_uncached(harness, command, *, on_idle=None):
    flags = {"grok": ["--no-auto-update", "--version"],
             "hermes": ["acp", "--version"]}.get(harness, ["--version"])
    try:
        proc = cli_popen([*command, *flags], stdin=subprocess.DEVNULL,
                         stdout=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=True)
        streams = [bytearray(), bytearray()]
        try:
            for stdout, chunk in process_output(proc, CLI_STARTUP_TIMEOUT, on_idle):
                captured = streams[0 if stdout else 1]
                captured.extend(chunk[:4096 - len(captured)])
            code = proc.wait()
        finally:
            close_cli_process(proc)
    except (TimeoutError, subprocess.TimeoutExpired):
        return "", {"state": "failed", "reason": "timeout", "seconds": CLI_STARTUP_TIMEOUT}
    except PermissionError:
        return "", {"state": "failed", "reason": "not_executable"}
    except OSError:
        return "", {"state": "failed", "reason": "cannot_start"}
    if code < 0 and os.name == "posix":
        return "", {"state": "failed", "reason": "signal", "signal": -code}
    if code in (126, 127) or 128 < code < 160 or not 0 <= code <= 255:
        return "", {"state": "failed", "reason": "exit", "exitCode": code}
    if code != 0:
        # Some usable CLIs reject the version option.
        return "", {"state": "unconfirmed", "exitCode": code}
    if harness == "kiro":
        for stream in streams:
            output = strip_ansi(stream.decode("utf-8", "replace")).strip()
            match = re.fullmatch(r"kiro-cli(?:\.exe)? (v?(\d{1,9})\.(\d{1,9})\.(\d{1,9})(?:\+[\w.-]+)?)", output)
            if match:
                version = match[1][:120]
                if tuple(int(number) for number in match.groups()[1:]) >= KIRO_MIN_VERSION:
                    return version, {"state": "ready"}
                break
        else:
            version = ""
        return version, {"state": "failed", "reason": "unsupported_version", "minimumVersion": KIRO_MIN_VERSION_TEXT}
    for stream in streams:
        text = strip_ansi(stream.decode("utf-8", "replace"))
        match = re.search(r"(?<![\w./])v?\d+(?:\.\d+)+(?:[-+][\w.-]+)?\b", text)
        if match:
            return match[0][:120], {"state": "ready"}
    return "", {"state": "ready"}


CLI_LOGIN_TIMEOUT = 4
CLI_LOGIN_COMMANDS = {
    "kiro": ["whoami", "--format", "json"],
    "claude": ["auth", "status", "--json"],
    "codex": ["login", "status"],
}


def cli_login_state(harness, code, output, diagnostics):
    if harness in ("claude", "kiro"):
        try:
            report = json.loads(output)
        except (ValueError, RecursionError):
            return "unknown"
        if not isinstance(report, dict):
            return "unknown"
        if harness == "kiro":
            if code == 1 and report == {"account": None}:
                return "signed_out"
            account_type = report.get("accountType")
            if code == 0 and isinstance(account_type, str) and account_type.strip():
                return "signed_in"
            return "unknown"
        method = report.get("authMethod")
        if code == 1 and report.get("loggedIn") is False and method in (None, "none"):
            return "signed_out"
        if code == 0 and report.get("loggedIn") is True:
            if method in ("claude.ai", "oauth_token"):
                return "signed_in"
            if method in ("api_key", "api_key_helper"):
                return "api_key"
            if method == "third_party":
                return "external"
        return "unknown"

    # Codex writes its status to stderr; only recognize a complete status line.
    lines = strip_ansi((diagnostics or output).decode("utf-8", "replace")).strip().splitlines()
    if code == 1 and lines == ["Not logged in"]:
        return "signed_out"
    if code != 0 or not lines:
        return "unknown"
    if lines == ["Logged in using ChatGPT"]:
        return "signed_in"
    if lines in (["Logged in using access token"], ["Logged in using personal access token"]):
        return "token"
    if lines in (["Logged in using workload identity"], ["Logged in using Amazon Bedrock API key"],
                 ["Logged in using Amazon Bedrock AWS access keys"]):
        return "external"
    if lines[0].startswith(("API key configured - ", "Logged in using an API key - ")):
        if lines[1:] in ([], ["Authentication is checked when you send a request."]):
            return "api_key"
    return "unknown"


def probe_cli_login(harness, command, *, on_idle=None):
    args = CLI_LOGIN_COMMANDS.get(harness)
    if args is None:
        return "unknown"
    env = {**os.environ, "NO_COLOR": "1", "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1"}
    try:
        proc = cli_popen([*command, *args], stdin=subprocess.DEVNULL,
                         stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                         start_new_session=True, env=env)
        output, diagnostics = bytearray(), bytearray()
        try:
            for is_stdout, chunk in process_output(proc, CLI_LOGIN_TIMEOUT, on_idle):
                if len(output) + len(diagnostics) + len(chunk) > 16384:
                    return "unknown"
                (output if is_stdout else diagnostics).extend(chunk)
            return cli_login_state(harness, proc.wait(), output, diagnostics)
        finally:
            close_cli_process(proc)
    except (OSError, TimeoutError):
        return "unknown"


# Flutter 请求默认等待 15 秒。扫描为取消检查和子进程回收预留时间。
BACKEND_DIAGNOSTICS_TIMEOUT = 12
BACKEND_DIAGNOSTICS_WORKERS = 3


class BackendDiagnosticsExpired(Exception):
    pass


def probe_backend_diagnostics(harness, command, check_running):
    available = harness != "kiro"
    try:
        check_running()
        version, startup = probe_cli_startup(harness, command, on_idle=check_running)
        startup_state = startup["state"]
        available = available or startup_state == "ready"
        if startup.get("reason") == "unsupported_version":
            state = "unsupported_version"
        elif startup_state == "failed" or not available:
            state = "startup_failed"
        elif startup_state == "ready" and harness in CLI_LOGIN_COMMANDS:
            check_running()
            if probe_cli_login(harness, command, on_idle=check_running) != "signed_out":
                return available, None
            state = "login_required"
        else:
            return available, None
    except BackendDiagnosticsExpired:
        return available, None

    issue = {"backend": harness, "state": state}
    if state == "unsupported_version":
        issue["minimumVersion"] = KIRO_MIN_VERSION_TEXT
    if state == "startup_failed":
        reason = startup.get("reason")
        if reason in ("timeout", "not_executable", "cannot_start", "signal", "exit"):
            issue["reason"] = reason
        if reason == "signal":
            issue["signal"] = startup["signal"]
        if reason == "exit":
            issue["exitCode"] = startup["exitCode"]
    # Kiro 的版本探针验证完整输出。诊断仅返回其 ASCII 版本号主体。
    if harness == "kiro":
        version = version.split("+", 1)[0]
        if re.fullmatch(r"v?[0-9]{1,9}(?:\.[0-9]{1,9}){2}", version):
            issue["version"] = version
    return available, issue


def backend_discovery(peer_closed) -> dict:
    deadline = time.monotonic() + BACKEND_DIAGNOSTICS_TIMEOUT

    def check_running():
        if peer_closed():
            raise ClientDisconnected
        if time.monotonic() >= deadline:
            raise BackendDiagnosticsExpired

    commands = find_backend_commands()
    # 共享时间预算内优先检查 Kiro 版本门槛和支持登录检查的后端。
    ordered = dict.fromkeys((*CLI_LOGIN_COMMANDS, *commands))
    with ThreadPoolExecutor(max_workers=BACKEND_DIAGNOSTICS_WORKERS) as pool:
        probes = {harness: pool.submit(copy_context().run, probe_backend_diagnostics,
                                       harness, commands[harness], check_running)
                  for harness in ordered if harness in commands}
        results = {harness: probes[harness].result() for harness in commands}
    diagnostics = [issue for _, issue in results.values() if issue is not None]
    for harness in HARNESSES:
        if harness not in ("fake", "generic") and harness not in commands:
            binary = backend_binary_name(harness)
            if reason := unavailable_cli_reason(binary):
                diagnostics.append({"backend": harness, "state": "startup_failed",
                                    "reason": reason})
    return {"ok": True,
            "backends": [harness for harness, (available, _) in results.items() if available],
            "diagnostics": diagnostics}


def harness_status(enable_fake: bool, selected: str | None = None, *, opencode_acp: bool = False,
                   probe_startup: bool = True, probe_login: bool = False) -> dict:
    out = {}
    for harness in HARNESSES:
        if selected is not None and harness != selected:
            continue
        cap = dict(CAPABILITIES[harness])
        if harness == "opencode" and opencode_acp:
            cap.update(transport="acp", multimodal="path-handoff")
        binary = backend_binary_name(harness)
        command = None if harness == "fake" else find_cli_command(binary or harness)
        found = enable_fake if harness == "fake" else command is not None
        version = ""
        startup = {"state": "found" if found else "missing"}
        if harness == "fake" and found:
            startup = {"state": "ready"}
        elif selected and probe_startup and harness != "fake":
            if command:
                version, startup = probe_cli_startup(harness, command)
                if harness == "kiro":
                    found = startup["state"] == "ready"
            elif reason := unavailable_cli_reason(binary or harness):
                startup = {"state": "failed", "reason": reason}
        cap.update({
            "found": found,
            "version": version,
            "startup": startup,
            "protocolVersion": str(PROTOCOL_VERSION),
            "capabilities": {
                "compact": cap.get("compact") is True,
                "resume": cap.get("resume") is True,
                "nonTextEvents": cap.get("tools") is True and cap.get("streaming") is True,
                "interactivePermissions": harness == "codex" or (
                    harness in ACP_COMMANDS and (harness != "opencode" or opencode_acp)),
            },
        })
        if selected and probe_startup and probe_login:
            cap["authentication"] = (probe_cli_login(harness, command)
                                     if command and startup["state"] == "ready" else "unknown")
        if harness == "opencode":
            cap["capabilities"]["sessionPermissionModes"] = [OPENCODE_APPROVAL_MODE]
        out[harness] = cap
    return out


# --------------------------------------------------------------------------
# HTTP layer


class SessionOperationError(Exception):
    def __init__(self, status, code, message):
        super().__init__(message)
        self.status = status
        self.code = code


def native_capabilities(harness, hello):
    capabilities = hello.get("agentCapabilities") or {}
    session = capabilities.get("sessionCapabilities") or {}
    version = hello.get("protocolVersion")
    v1 = type(version) is int and version == 1
    lists = v1 and isinstance(session.get("list"), dict)
    loads = v1 and capabilities.get("loadSession") is True
    if not lists or not loads:
        state = "unsupported"
    elif harness != "agy":
        state = "unverified_scope"
    else:
        state = "available"
    return {"state": state, "list": lists, "load": loads}


def require_workspace_capability(capabilities):
    state = capabilities["state"]
    if state != "available":
        raise SessionOperationError(409, "native_" + state, "workspace-scoped native history is unavailable")


@functools.lru_cache(maxsize=4)
def codex_workspace_schema(command, identity):
    # Some older servers silently ignore an unknown list filter. Inspect the installed
    # App Server's schema before allowing its first workspace history request.
    with tempfile.TemporaryDirectory(prefix="ox-codex-schema-") as directory:
        result = cli_run([*command, "app-server", "generate-json-schema", "--out", directory],
                         cwd=directory, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                         stderr=subprocess.DEVNULL, timeout=12, check=False)
        if result.returncode:
            return False, False, False
        def schema(name):
            file = Path(directory) / "v2" / (name + ".json")
            if not file.is_file() or file.stat().st_size > 1024 * 1024:
                return {}
            value = json.loads(file.read_text())
            return value if isinstance(value, dict) else {}

        listing = set(schema("ThreadListParams").get("properties", {}))
        lists = "cursor" in listing
        load = {"threadId", "includeTurns"} <= set(schema("ThreadReadParams").get("properties", {}))
        resume = {"threadId", "excludeTurns"} <= set(schema("ThreadResumeParams").get("properties", {}))
        scoped = {"cwd", "sourceKinds", "currentAccountOnly", "archived", "modelProviders", "limit"} <= listing
        for name in ("ThreadListResponse", "ThreadReadResponse"):
            thread = schema(name).get("definitions", {}).get("Thread", {})
            scoped = scoped and {"id", "cwd", "source", "ephemeral"} <= set(thread.get("properties", {}))
        return lists, load, scoped and resume


def codex_workspace_capabilities(command):
    command = tuple(command)
    identity = tuple(native_file_stamp(os.stat(part)) for part in command)
    try:
        lists, load, scoped = codex_workspace_schema(
            command, (identity, int(time.monotonic() // 600)))
    except subprocess.TimeoutExpired:
        raise SessionOperationError(504, "native_timeout", "Codex protocol lookup timed out")
    if not lists or not load:
        state = "unsupported"
    elif not scoped:
        state = "unverified_scope"
    else:
        state = "available"
    return {"state": state, "list": lists, "load": load}


def codex_source_in_workspace(thread, cwd):
    return (isinstance(thread, dict) and thread.get("cwd") == cwd
            and thread.get("source") in ("cli", "exec") and thread.get("ephemeral") is False
            and thread.get("parentThreadId") is None and thread.get("attachedToThreadId") is None
            and thread.get("threadSource") in (None, "user") and thread.get("canAcceptDirectInput") is not False)


def verified_codex_thread(reply, cwd, native):
    thread = reply.get("thread")
    if not codex_source_in_workspace(thread, cwd) or thread.get("id") != native:
        raise SessionOperationError(409, "native_selection_changed", "Codex returned a different thread or workspace")
    status = thread.get("status") or {}
    if status.get("type") == "active":
        raise SessionOperationError(409, "native_busy", "the native Codex thread is active")
    return thread


def codex_read_source(connection, cwd, native, *, turns):
    reply = connection.call("thread/read", {"threadId": native, "includeTurns": turns})
    return verified_codex_thread(reply, cwd, native)


def native_cli_read(command, cwd, timeout, limit, on_idle):
    proc = cli_popen(command, cwd=cwd, stdin=subprocess.DEVNULL,
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=True)
    output = bytearray()
    try:
        for stdout, chunk in process_output(proc, timeout, on_idle):
            if stdout:
                if len(output) + len(chunk) > limit:
                    raise RpcFrameLimit("CLI response exceeds the history limit")
                output.extend(chunk)
        if proc.wait():
            raise ValueError("the CLI could not read the requested session resource")
    finally:
        close_cli_process(proc)
    return output


def opencode_api_read(binary, cwd, path, timeout, *, limit=2 * 1024 * 1024, on_idle=None):
    """Let the installed CLI authenticate its own read-only session API."""
    reply = json.loads(native_cli_read([binary, "api", "GET", path], cwd, timeout, limit, on_idle))
    if not isinstance(reply, dict):
        raise ValueError("invalid OpenCode response")
    return reply


@functools.lru_cache(maxsize=8)
def opencode_workspace_schema(binary, cwd, identity):
    try:
        paths = opencode_api_read(binary, cwd, "/openapi.json", 8, limit=4 * 1024 * 1024)["paths"]
        listing = paths["/api/session"]["get"]
        reading = paths["/api/session/{sessionID}"]["get"]
        fields = {item["name"] for item in listing["parameters"] if item["in"] == "query"}
        return (listing.get("operationId") == "session.list" and reading.get("operationId") == "session.get" and
                {"directory", "archived", "parentID", "order", "limit", "cursor"} <= fields)
    except (KeyError, TypeError, ValueError, AttributeError):
        return False


def scoped_acp_capabilities(connection, backend, cwd, hello):
    capability = native_capabilities(backend, hello)
    if backend == "grok":
        identity = hello.get("_meta") or {}
        if (capability["state"] == "unverified_scope" and identity.get("grokShell") is True
                and identity.get("currentWorkingDirectory") == cwd):
            capability["state"] = "available"
        return {**capability, "adopt": False}
    if backend == "opencode" and capability["state"] == "unverified_scope":
        info = os.stat(connection.binary)
        identity = (info.st_dev, info.st_ino, info.st_size, info.st_mtime_ns, int(time.monotonic() // 600))
        if opencode_workspace_schema(connection.binary, cwd, identity):
            return {**capability, "state": "available"}
    return capability


OPENCODE_SESSION_RE = re.compile(r"ses_[A-Za-z0-9]{1,128}")


def opencode_record_in_workspace(info, cwd):
    if (not isinstance(info, dict) or not isinstance(info.get("time"), dict)
            or not isinstance(info.get("projectID"), str) or not info["projectID"]):
        return False
    location = info.get("location")
    return (isinstance(location, dict) and location.get("directory") == cwd and
            location.get("workspaceID") is None and info.get("parentID") is None and info["time"].get("archived") is None)


NATIVE_ADOPT_LIMIT = 512
NATIVE_BROWSE_LIMIT = 4096


def native_catalog_title(title):
    if not isinstance(title, str):
        return ""
    words = " ".join(title[:300].split())
    # Join controls shape emoji and scripts such as Persian inside a word.
    joiners = "\u200c\u200d"
    visible = []
    for i, char in enumerate(words):
        if char.isprintable():
            visible.append(char)
        elif char in joiners and 0 < i < len(words) - 1:
            adjacent = (words[i - 1], words[i + 1])
            if all(neighbor.isprintable() and not neighbor.isspace() for neighbor in adjacent):
                visible.append(char)
    return " ".join("".join(visible).split())


def opencode_workspace_page(connection, cwd, cursor):
    params = {"cursor": cursor, "limit": 25} if cursor else {
        "directory": cwd, "parentID": "null", "archived": "false", "order": "desc", "limit": 25,
    }
    page = opencode_api_read(connection.binary, cwd, "/api/session?" + urllib.parse.urlencode(params),
                             connection.deadline - time.monotonic(), on_idle=connection.on_idle)
    records, cursors = page.get("data"), page.get("cursor")
    if not isinstance(records, list) or len(records) > 25 or not isinstance(cursors, dict):
        raise ValueError("invalid OpenCode session page")
    following = cursors.get("next")
    if following is not None and (not isinstance(following, str) or len(following) > 2048):
        raise ValueError("invalid OpenCode session cursor")
    rows, foreign = {}, set()
    for info in records:
        native = info.get("id") if isinstance(info, dict) else None
        if not isinstance(native, str) or not OPENCODE_SESSION_RE.fullmatch(native):
            continue
        if not opencode_record_in_workspace(info, cwd):
            foreign.add(native)
            continue
        updated = info["time"].get("updated")
        stamp = ""
        if type(updated) is int and 0 <= updated < 253402300800000:
            stamp = time.strftime("%Y-%m-%dT%H:%M:%S", time.gmtime(updated // 1000)) + f".{updated % 1000:03d}Z"
        rows[native] = {"native_session": native, "title": native_catalog_title(info.get("title")), "updated_at": stamp}
    for native in foreign:
        rows.pop(native, None)
    return rows, following or ""


def opencode_native_info(connection, cwd, native):
    if not OPENCODE_SESSION_RE.fullmatch(native):
        raise SessionOperationError(409, "native_selection_changed", "invalid OpenCode session identity")
    try:
        info = opencode_api_read(connection.binary, cwd, "/api/session/" + native,
                                 connection.deadline - time.monotonic(), on_idle=connection.on_idle).get("data")
    except RpcFrameLimit:
        raise
    except ValueError:
        info = None
    return verified_opencode_info(info, cwd, native)


def verified_opencode_info(info, cwd, native, *, idle=True):
    if not opencode_record_in_workspace(info, cwd) or info.get("id") != native:
        raise SessionOperationError(409, "native_selection_changed", "OpenCode could not confirm this session in the workspace")
    if not idle:
        return info
    busy, last_idle = info["time"].get("busy"), info["time"].get("idle")
    if busy is not None and (type(busy) is not int or type(last_idle) is not int or busy > last_idle):
        raise SessionOperationError(409, "native_busy", "the native OpenCode session is active")
    if info.get("revert") is not None:
        raise SessionOperationError(409, "native_settings_changed", "finish the staged revert in OpenCode first")
    return info


def opencode_source_state(info):
    # Opening a session can update time.viewed independently of its content.
    state = {key: info.get(key) for key in ("projectID", "title", "model", "agent", "permissions", "outcome")}
    state["time"] = {key: info["time"].get(key) for key in ("created", "updated", "busy", "idle")}
    return json.dumps(state, sort_keys=True, ensure_ascii=False, separators=(",", ":"))


def verified_opencode_model(info, opened):
    ref = info.get("model")
    if isinstance(ref, dict):
        provider, model, variant = ref.get("providerID"), ref.get("id"), ref.get("variant", "default")
        options = opened.get("configOptions") or []
        selected = {option["category"]: option.get("currentValue") for option in options
                    if isinstance(option, dict) and isinstance(option.get("category"), str)}
        if info.get("agent") is not None and selected.get("mode") != info["agent"]:
            raise SessionOperationError(409, "native_settings_changed", "OpenCode could not confirm the original agent")
        if (isinstance(provider, str) and isinstance(model, str) and "/" not in provider and
                qualified_native_model_id(provider + "/" + model) and
                selected.get("model") == provider + "/" + model and isinstance(variant, str) and
                re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._+-]{0,63}", variant) and
                selected.get("thought_level", "default") == variant):
            return selected["model"]
    raise SessionOperationError(409, "native_settings_changed", "OpenCode could not confirm the session's model and variant")


def pi_workspace_directory(cwd):
    agent_dir = Path(os.environ.get("PI_CODING_AGENT_DIR") or Path.home() / ".pi" / "agent").expanduser()
    bucket = "--" + re.sub(r"[/\\:]", "-", re.sub(r"^[/\\]", "", cwd)) + "--"
    return agent_dir.resolve() / "sessions" / bucket


def native_file_stamp(info):
    # Windows lstat and fstat can report creation and change time respectively
    # as ctime. Use the explicit creation time on Python 3.12 and later.
    stamp = info.st_ctime_ns
    if sys.platform == "win32":
        stamp = getattr(info, "st_birthtime_ns", stamp)
    return info.st_dev, info.st_ino, info.st_mtime_ns, info.st_size, stamp


@contextmanager
def native_transcript_file(path):
    # Use only regular files in the CLI's own session store, including when a file is replaced mid-read.
    before = path.lstat()
    if not stat.S_ISREG(before.st_mode) or path.resolve() != path:
        raise FileNotFoundError()
    flags = os.O_RDONLY | getattr(os, "O_BINARY", 0) | getattr(os, "O_NONBLOCK", 0) | getattr(os, "O_NOFOLLOW", 0)
    with os.fdopen(os.open(path, flags), "rb") as source:
        opened = os.fstat(source.fileno())
        if not os.path.samestat(opened, before):
            raise FileNotFoundError()
        yield source, opened


def pi_header(source, cwd):
    line = source.readline(16 * 1024)
    if not line.endswith(b"\n"):
        return None
    header = json.loads(line)
    if (not isinstance(header, dict) or header.get("type") != "session" or header.get("cwd") != cwd or
            type(header.get("version", 1)) is not int or header.get("version", 1) not in (1, 2, 3) or
            not isinstance(header.get("id"), str) or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._-]{0,255}", header["id"])):
        return None
    return header


def pi_source_identity(info):
    return f"{info.st_dev}:{info.st_ino}"


@functools.lru_cache(maxsize=8)
def pi_rpc_version(command, cwd, binary_stamp):
    version = native_cli_read([*command, "--version"], cwd, 5, 4096, None).decode().strip()
    match = re.fullmatch(r"(\d+)\.(\d+)\.(\d+)", version)
    # The supported RPC lifecycle includes prompt disposition and agent_settled.
    return match is not None and tuple(map(int, match.groups())) >= (1, 6, 1)


def pi_can_adopt(command, cwd):
    try:
        identity = tuple(native_file_stamp(os.stat(part)) for part in command)
        return pi_rpc_version(tuple(command), cwd, identity)
    except (OSError, ValueError, TimeoutError, RpcFrameLimit):
        return False


@contextmanager
def pi_adopted_file(sess):
    path = Path(sess.native_source)
    changed = SessionOperationError(409, "native_selection_changed", "the Pi transcript could not be verified")
    try:
        if path.parent != pi_workspace_directory(sess.cwd) or path.suffix != ".jsonl":
            raise changed
        with native_transcript_file(path) as (source, info):
            header = pi_header(source, sess.cwd)
            if not header or header["id"] != sess.native or pi_source_identity(info) != sess.native_source_identity:
                raise changed
            yield path, source, header.get("version", 1), info
    except (OSError, ValueError, RuntimeError):
        raise changed from None


def pi_bound_stamp(sess):
    with pi_adopted_file(sess) as (path, source, version, info):
        if version == 3:
            source.seek(-1, os.SEEK_END)
            if source.read(1) != b"\n":
                raise SessionOperationError(409, "native_selection_changed", "the Pi transcript has an incomplete last entry")
        stamp = native_file_stamp(info)
        if native_file_stamp(path.lstat()) != stamp or path.resolve() != path:
            raise SessionOperationError(409, "native_preview_changed", "the Pi transcript changed while reading it")
        return path, version, info


def pi_verify_opened_session(connection, sess, path):
    opened = connection.call("get_state")
    reported = opened.get("sessionFile")
    if (opened.get("sessionId") != sess.native or not isinstance(reported, str) or Path(reported) != path):
        raise SessionOperationError(409, "native_selection_changed", "Pi opened a different native session")
    if (opened.get("isStreaming") is not False or opened.get("isCompacting") is not False
            or opened.get("pendingMessageCount") != 0):
        raise SessionOperationError(409, "native_busy", "the Pi session is running")
    model = opened.get("model")
    if sess.model and (not isinstance(model, dict) or sess.model != f"{model.get('provider')}/{model.get('id')}"):
        raise SessionOperationError(409, "native_settings_changed", "Pi could not restore the selected model")


def pi_verify_saved_turn(sess, offset, user, assistant, on_idle):
    unverified = SessionOperationError(409, "native_result_unverified", "Pi did not save the turn to the original session")
    if user is None or assistant is None:
        raise unverified
    with pi_adopted_file(sess) as (path, source, _, info):
        source.seek(offset)
        remaining, saved = info.st_size - offset, False
        branches = {}
        next_check = time.monotonic() + 0.5
        while remaining > 0:
            if on_idle and time.monotonic() >= next_check:
                on_idle()
                next_check = time.monotonic() + 0.5
            line = source.readline(min(remaining, MAX_BODY + 1))
            if not line.endswith(b"\n"):
                raise unverified
            remaining -= len(line)
            entry = json.loads(line)
            if not isinstance(entry, dict) or not isinstance(entry.get("id"), str):
                raise unverified
            parent = entry.get("parentId")
            if parent is not None and not isinstance(parent, str):
                raise unverified
            saw_user, saved = branches.get(parent, (False, False))
            message = entry.get("message") if entry.get("type") == "message" else None
            saw_user = saw_user or message == user
            saved = saved or (saw_user and message == assistant)
            branches[entry["id"]] = saw_user, saved
        if not saved or native_file_stamp(path.lstat()) != native_file_stamp(info) or path.resolve() != path:
            raise unverified


def pi_adopted_turn(sess, command, prompt, timeout, on_idle):
    yield {"type": "status", "state": "starting", "harness": "pi"}
    try:
        if not pi_can_adopt(command, sess.cwd):
            raise SessionOperationError(409, "native_read_only", "Pi session continuation requires Pi 1.6.1 or newer")
        path, version, initial = pi_bound_stamp(sess)
        parser = PiTurnEvents(sess.native)
        state = {"native": sess.native, "final": "", "result_seen": False, "is_error": False}
        with closing(PiConnection(command, sess.cwd, path, timeout, on_idle)) as connection:
            pi_verify_opened_session(connection, sess, path)
            yield from parser({"type": "session", "id": sess.native}, state)
            if on_idle:
                on_idle()
            _, opened_version, opened = pi_bound_stamp(sess)
            # Pi migrates v1/v2 files in place when opening them.
            if opened_version != 3 or (version == 3 and native_file_stamp(opened) != native_file_stamp(initial)):
                raise SessionOperationError(409, "native_preview_changed", "the Pi transcript changed while opening it")
            accepted, user = False, None
            try:
                request_id = connection.request("prompt", message=prompt)
                while not accepted or not state["result_seen"]:
                    event = connection.read()
                    if event.get("type") == "response":
                        if event.get("id") != request_id:
                            continue
                        if connection.result(event, "prompt").get("disposition") != "started":
                            raise ValueError("Pi did not start a model turn for the message")
                        accepted = True
                        continue
                    if event.get("type") == "message_end" and user is None:
                        message = event.get("message")
                        if isinstance(message, dict) and message.get("role") == "user":
                            user = message
                    yield from parser(event, state)
            finally:
                if not state["result_seen"]:
                    connection.abort()
            if state["is_error"]:
                yield {"type": "error", "message": state["error_text"]}
                return
            pi_verify_opened_session(connection, sess, path)
            pi_verify_saved_turn(sess, opened.st_size, user, state.get("pi_assistant"), on_idle)
        yield {"type": "done", "text": state["final"], "native_session": sess.native,
               "turn_metrics": state["turn_metrics"], "usage": {}, "transport": "pi-rpc"}
    except SessionOperationError as exc:
        yield {"type": "error", "code": exc.code, "message": str(exc)}
    except (OSError, EOFError, ValueError) as exc:
        yield {"type": "error", "message": clip(exc, 1000)}


def pi_message_text(message):
    content = message.get("content")
    if isinstance(content, str):
        return content
    if not isinstance(content, list) or any(not isinstance(block, dict) or
            (block.get("type") == "text" and not isinstance(block.get("text"), str)) for block in content):
        raise ValueError("invalid Pi message content")
    return pi_content_text(message)


class PiWorkspaceHistory:
    """Read the last saved branch without opening, migrating or changing the Pi session."""
    def __init__(self, cwd):
        self.cwd = cwd
        self.files = {}
        folder = pi_workspace_directory(cwd)
        if not folder.exists():
            return
        if folder.resolve() != folder:
            raise ValueError("unavailable Pi session directory")
        ambiguous = set()
        with os.scandir(folder) as entries:
            for index, item in enumerate(entries):
                if index >= 4096:
                    raise SessionOperationError(422, "native_list_limit", "too many Pi session files")
                if not item.name.endswith(".jsonl") or not item.is_file(follow_symlinks=False):
                    continue
                path = Path(item.path)
                try:
                    with native_transcript_file(path) as (source, info):
                        header = pi_header(source, cwd)
                    if header:
                        native = header["id"]
                        if native in self.files:
                            ambiguous.add(native)
                        self.files[native] = (path, info)
                except (FileNotFoundError, ValueError, RecursionError):
                    continue
        for native in ambiguous:
            self.files.pop(native, None)

    def rows(self):
        rows = {}
        for native, (_, info) in sorted(self.files.items(), key=lambda item: (-item[1][1].st_mtime_ns, item[0])):
            updated = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(info.st_mtime))
            rows[native] = {"native_session": native, "title": "", "updated_at": updated}
        return rows

    def preview(self, row, *, binding=False):
        path, info = self.files[row["native_session"]]
        return pi_file_preview(self.cwd, row, path, info, binding=binding)

    def title(self, row):
        path, info = self.files[row["native_session"]]
        return pi_catalog_label(self.cwd, row["native_session"], path, info, info.st_mtime_ns)


def pi_file_preview(cwd, row, path, original, *, binding=False):
    native = row["native_session"]
    changed = SessionOperationError(409, "native_selection_changed", "the Pi session changed, refresh it")
    try:
        with native_transcript_file(path) as (source, info):
            header = pi_header(source, cwd)
            if not header or header["id"] != native or native_file_stamp(info) != native_file_stamp(original):
                raise changed
            if info.st_size < source.tell():
                raise changed
            if info.st_size > 16 * 1024 * 1024:
                raise SessionOperationError(422, "native_history_limit", "the Pi session exceeds the read limit")
            # Bound this snapshot to the opened size even if another process keeps appending.
            size = info.st_size - source.tell()
            raw = source.read(size)
            if (len(raw) != size or native_file_stamp(path.lstat()) != native_file_stamp(info)
                    or path.resolve() != path):
                raise changed
    except FileNotFoundError:
        raise changed
    version = header.get("version", 1)
    entries = {}
    leaf = title = None
    for i, line in enumerate(io.BytesIO(raw), 1):
        if i > 100000:
            raise SessionOperationError(422, "native_history_limit", "too many Pi session entries")
        if not line.strip():
            continue
        event = json.loads(line)
        kind = event["type"]
        key = str(i) if version == 1 else event["id"]
        parent = leaf if version == 1 else event["parentId"]
        if (not isinstance(kind, str) or kind == "session" or not isinstance(key, str) or not 0 < len(key) <= 256 or
                key in entries or (parent is not None and (not isinstance(parent, str) or parent not in entries))):
            raise ValueError("invalid Pi session tree")
        value = None
        if kind == "session_info":
            title = native_catalog_title(event.get("name"))
        elif kind == "message":
            msg = event["message"]
            if msg["role"] in ("user", "assistant"):
                value = (msg["role"], pi_message_text(msg))
        elif kind == "model_change":
            provider, model = event["provider"], event["modelId"]
            if isinstance(provider, str) and isinstance(model, str):
                value = qualified_native_model_id(provider + "/" + model)
        entries[key] = (parent, kind, value)
        leaf = key
    messages, model, total = [], None, 0
    while leaf is not None:
        leaf, kind, value = entries[leaf]
        if kind == "model_change" and model is None:
            model = value
        elif kind == "message" and value:
            role, text = value
            if text and text.strip():
                total += len(text.encode())
                if len(messages) >= NATIVE_BROWSE_LIMIT or total > 1024 * 1024:
                    raise SessionOperationError(422, "native_history_limit", "this conversation exceeds the preview limit")
                messages.append({"role": role, "text": text})
    messages.reverse()
    first = next((m["text"] for m in messages if m["role"] == "user"), "")
    row = {**row, "title": title or native_catalog_title(first)}
    settings = [str(path), native_file_stamp(info), header, hashlib.sha256(raw).hexdigest()] if binding else None
    preview = native_preview("pi", cwd, row, model or "", messages, settings=settings)
    if binding and not preview.get("browse_only"):
        preview["adopt"] = version < 3 or raw.endswith(b"\n")
    return preview


@functools.lru_cache(maxsize=512)
def pi_catalog_label(cwd, native, path, info, mtime_ns):
    # Reading titles has a separate per-row budget. Large files remain browsable by date and ID.
    if info.st_size <= 1024 * 1024:
        try:
            return pi_file_preview(cwd, {"native_session": native}, path, info)["title"]
        except (SessionOperationError, OSError, ValueError, KeyError, TypeError, AttributeError, RecursionError):
            pass
    return ""


NATIVE_UUID = re.compile(r"[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}")
NATIVE_READ_ONLY = {"grok"}


def claude_history_sdk():
    try:
        from claude_agent_sdk import get_session_messages_from_store, project_key_for_directory
    except ImportError:
        return None
    return project_key_for_directory, get_session_messages_from_store


@functools.lru_cache(maxsize=8)
def claude_resume_version(binary, cwd, binary_stamp):
    output = native_cli_read([binary, "--version"], cwd, 5, 4096, None).decode().strip()
    match = re.fullmatch(r"(\d+)\.(\d+)\.(\d+) \(Claude Code\)", output)
    # Since 2.1.169 the active list also includes blocked and newly started background sessions.
    return match is not None and tuple(map(int, match.groups())) >= (2, 1, 169)


def claude_can_adopt(binary, cwd):
    if not binary or os.environ.get("CLAUDE_CODE_SKIP_PROMPT_HISTORY", "").strip().lower() not in (
            "", "0", "false", "off", "no"):
        return False
    try:
        return claude_resume_version(binary, cwd, native_file_stamp(os.stat(binary)))
    except (OSError, ValueError, TimeoutError, RpcFrameLimit):
        return False


def claude_require_idle(binary, cwd, native, on_idle=None):
    try:
        # The CLI filters out dead processes and includes active background sessions.
        active = json.loads(native_cli_read([binary, "agents", "--json"], cwd, 5, 2 * 1024 * 1024, on_idle))
        if not isinstance(active, list) or any(not isinstance(row, dict) or not isinstance(row.get("cwd"), str)
                                               for row in active):
            raise ValueError("invalid Claude session list")
    except (OSError, ValueError, TimeoutError, RpcFrameLimit):
        raise SessionOperationError(409, "native_state_unavailable", "could not check Claude Code session activity") from None
    if any(row.get("sessionId") == native or (not row.get("sessionId") and row["cwd"] == cwd)
           for row in active):
        raise SessionOperationError(409, "native_terminal_active", "close the Claude Code session in the terminal and retry")


def claude_projects_directory():
    return Path(os.environ.get("CLAUDE_CONFIG_DIR") or Path.home() / ".claude").expanduser().resolve() / "projects"


def claude_project_directory(project):
    config = os.environ.get("CLAUDE_CONFIG_DIR")
    custom = os.environ.get("CLAUDE_CODE_PROJECT_DIR_NAME") if config else None
    key = custom or project
    if not key or key in (".", "..") or Path(key).name != key:
        raise ValueError("invalid Claude project directory")
    return claude_projects_directory() / key


def claude_native_record_exists(sess, profile):
    unavailable = SessionOperationError(409, "native_state_unavailable",
                                       "无法核对 Claude Code 原生会话的保存状态。请核对原项目的会话记录后重试。")
    if not NATIVE_UUID.fullmatch(sess.native) or os.environ.get("CLAUDE_CODE_SKIP_PROMPT_HISTORY", "").strip().lower() not in (
            "", "0", "false", "off", "no"):
        raise unavailable
    try:
        if profile is not None:
            profiles = desktop_module("ox_native_profiles")
            with profile.open("rb") as stream:
                raw = stream.read(profiles.MAX_CONFIG_BYTES + 1)
            if len(raw) > profiles.MAX_CONFIG_BYTES:
                raise unavailable
            overrides = profiles.config_object(raw.decode("utf-8-sig")).get("env", {})
            if not isinstance(overrides, dict) or any(key in overrides and overrides[key] != os.environ.get(key, "") for key in (
                    "CLAUDE_CONFIG_DIR", "CLAUDE_CODE_PROJECT_DIR_NAME", "CLAUDE_CODE_SKIP_PROMPT_HISTORY")):
                raise unavailable
        projects = claude_projects_directory()
        if projects.resolve() != projects:
            raise unavailable
        custom = os.environ.get("CLAUDE_CONFIG_DIR") and os.environ.get("CLAUDE_CODE_PROJECT_DIR_NAME")
        sdk = claude_history_sdk() if not custom else None
        if custom or sdk:
            directories = [claude_project_directory(custom or sdk[0](sess.cwd))]
        else:
            # Without the SDK, find this UUID without reading other conversations.
            directories = []
            try:
                scan = os.scandir(projects)
            except FileNotFoundError:
                return False
            with scan as entries:
                for index, entry in enumerate(entries):
                    if index >= 4096 or entry.is_symlink():
                        raise unavailable
                    if entry.is_dir(follow_symlinks=False):
                        directories.append(Path(entry.path))
        matches = []
        for directory in directories:
            if directory.resolve() != directory:
                raise unavailable
            path = directory / (sess.native + ".jsonl")
            try:
                path.lstat()
            except FileNotFoundError:
                continue
            matches.append(path)
        if not matches:
            return False
        if len(matches) != 1:
            raise unavailable
        claude_scoped_snapshot(sess.cwd, sess.native, matches[0])
        return True
    except (OSError, ValueError, AttributeError, KeyError, TypeError, RecursionError, SessionOperationError):
        raise unavailable from None


def claude_adopted_source(sess, binary, on_idle=None):
    sdk = claude_history_sdk()
    if not sdk or not claude_can_adopt(binary, sess.cwd):
        raise SessionOperationError(409, "native_read_only", "Claude Code session continuation is unavailable")
    project = sdk[0](sess.cwd)
    path = claude_project_directory(project) / (sess.native + ".jsonl")
    if str(path) != sess.native_source or not NATIVE_UUID.fullmatch(sess.native):
        raise SessionOperationError(409, "native_selection_changed", "the Claude transcript location changed")
    claude_require_idle(binary, sess.cwd, sess.native, on_idle)
    return path, claude_bound_snapshot(sess, path)


def claude_bound_snapshot(sess, path):
    try:
        return claude_scoped_snapshot(sess.cwd, sess.native, path)
    except (OSError, ValueError, AttributeError, KeyError, TypeError, RecursionError):
        raise SessionOperationError(409, "native_selection_changed", "the Claude transcript could not be verified") from None


def claude_appended_nodes(sess, path, snapshot):
    connected = {row["uuid"] for row in snapshot.records}
    for row in claude_bound_snapshot(sess, path).records:
        uid = row["uuid"]
        if uid not in connected and (row["parentUuid"] in connected or row.get("logicalParentUuid") in connected):
            connected.add(uid)
            yield row


def claude_visible_text(message):
    if message.get("model") == "<synthetic>":
        return ""
    content = message.get("content")
    if isinstance(content, str):
        return content
    if not isinstance(content, list) or any(not isinstance(b, dict) for b in content):
        raise ValueError("invalid Claude message")
    if any(b.get("type") == "tool_result" for b in content):
        return ""
    return pi_content_text(message)


class ClaudeReadSnapshot:
    """A read-only SessionStore view of one verified, immutable transcript."""
    def __init__(self, project, native, entries):
        self.key = {"project_key": project, "session_id": native}
        self.entries = entries

    async def load(self, key):
        return self.entries if key == self.key else None


class ClaudeTranscript(NamedTuple):
    records: list[dict]
    hidden: set[str]
    title: str
    digest: str


def claude_scoped_snapshot(cwd, native, path, stamp=None):
    changed = SessionOperationError(409, "native_selection_changed", "the Claude transcript has changed")
    nodes, ids, hidden = [], set(), set()
    title = ""
    try:
        with native_transcript_file(path) as (source, info):
            current = native_file_stamp(info)
            if stamp is not None and current != stamp:
                raise changed
            if info.st_size > 16 * 1024 * 1024:
                raise SessionOperationError(422, "native_history_limit", "the Claude transcript exceeds the read limit")
            raw = source.read(info.st_size)
            if len(raw) != info.st_size or native_file_stamp(path.lstat()) != current or path.resolve() != path:
                raise changed
    except FileNotFoundError:
        raise changed
    for index, line in enumerate(io.BytesIO(raw)):
        if index >= 100000:
            raise SessionOperationError(422, "native_history_limit", "too many Claude session entries")
        if not line.strip():
            continue
        entry = json.loads(line)
        kind = entry["type"]
        if kind == "custom-title" and entry.get("sessionId") == native:
            title = native_catalog_title(entry.get("customTitle"))
        if "parentUuid" not in entry or entry.get("isSidechain") is True or entry.get("teamName"):
            continue
        uid = entry.get("uuid")
        if (entry.get("cwd") != cwd or entry.get("sessionId") != native or not isinstance(uid, str)
                or not NATIVE_UUID.fullmatch(uid) or uid in ids):
            raise changed
        for parent in (entry["parentUuid"], entry.get("logicalParentUuid")):
            if parent is not None and (not isinstance(parent, str) or parent not in ids):
                raise changed
        ids.add(uid)
        nodes.append(entry)
        if entry.get("isMeta") or entry.get("isCompactSummary") or entry.get("isApiErrorMessage"):
            hidden.add(uid)
        if kind in ("user", "assistant"):
            msg = entry["message"]
            if msg.get("role") != kind:
                raise changed
    if not nodes:
        raise changed
    return ClaudeTranscript(nodes, hidden, title, hashlib.sha256(raw).hexdigest())


@functools.lru_cache(maxsize=512)
def claude_catalog_label(cwd, project, read_messages, native, path, stamp):
    try:
        return claude_file_preview(cwd, project, read_messages, native, path, stamp, title_only=True)
    except (SessionOperationError, OSError, ValueError, AttributeError, KeyError, TypeError, RecursionError):
        return None


class ClaudeWorkspaceHistory:
    def __init__(self, cwd, sdk):
        self.cwd = cwd
        make_key, self.read_messages = sdk
        self.project = make_key(cwd)
        folder = claude_project_directory(self.project)
        self.files = {}
        if folder.exists():
            if folder.resolve() != folder:
                raise ValueError("unavailable Claude session directory")
            with os.scandir(folder) as entries:
                for index, item in enumerate(entries):
                    if index >= 4096:
                        raise SessionOperationError(422, "native_list_limit", "too many Claude session files")
                    native = item.name.removesuffix(".jsonl")
                    if not item.name.endswith(".jsonl") or not NATIVE_UUID.fullmatch(native) or not item.is_file(follow_symlinks=False):
                        continue
                    try:
                        st = item.stat(follow_symlinks=False)
                    except FileNotFoundError:
                        continue
                    self.files[native] = (Path(item.path), native_file_stamp(st))
        self.ordered = sorted(self.files, key=lambda k: (-self.files[k][1][2], k))

    def page(self, cursor):
        if cursor and cursor not in self.files:
            raise SessionOperationError(409, "native_selection_changed", "the Claude session list changed")
        start = self.ordered.index(cursor) + 1 if cursor else 0
        keys = self.ordered[start:start+25]
        rows = {}
        for native in keys:
            path, stamp = self.files[native]
            title = claude_catalog_label(self.cwd, self.project, self.read_messages, native, path, stamp)
            if title is not None:
                updated = time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(stamp[2] // 1_000_000_000))
                rows[native] = {"native_session": native, "title": title, "updated_at": updated}
        return rows, keys[-1] if start + len(keys) < len(self.ordered) else ""

    def preview(self, row):
        native = row["native_session"]
        return claude_file_preview(self.cwd, self.project, self.read_messages, native, *self.files[native])


def claude_file_preview(cwd, project, read_messages, native, path, stamp, *, title_only=False):
    records, hidden, title, digest = claude_scoped_snapshot(cwd, native, path, stamp)
    snapshot = ClaudeReadSnapshot(project, native, records)
    selected = asyncio.run(read_messages(snapshot, native, directory=cwd))
    messages, total = [], 0
    visible = False
    for item in selected:
        if (item.session_id != native or item.parent_tool_use_id is not None or item.type not in ("user", "assistant")
                or item.message.get("role") != item.type):
            raise SessionOperationError(409, "native_selection_changed", "unmatched Claude session message")
        if item.uuid in hidden:
            continue
        text = claude_visible_text(item.message)
        if text.strip():
            visible = True
            if title_only:
                if title or item.type == "user":
                    return title or native_catalog_title(text)
                continue
            total += len(text.encode())
            if len(messages) >= NATIVE_BROWSE_LIMIT or total > 1024 * 1024:
                raise SessionOperationError(422, "native_history_limit", "this conversation exceeds the preview limit")
            messages.append({"role": item.type, "text": text})
    if title_only:
        return "" if visible else None
    first = next((m["text"] for m in messages if m["role"] == "user"), "")
    return native_preview("claude", cwd, {"native_session": native, "title": title or native_catalog_title(first)}, "",
                          messages, settings=[str(path), digest])


def grok_build_in_workspace(item, cwd):
    meta = item.get("_meta")
    session = meta.get("x.ai/session") if isinstance(meta, dict) else None
    if not isinstance(session, dict) or session.get("kind") != "build":
        return False
    facets = session.get("facets")
    return (isinstance(facets, dict) and facets.get("kind") == "build" and facets.get("cwd") == cwd
            and NATIVE_UUID.fullmatch(item["sessionId"]) is not None)


def grok_export_sections(saved, native, mismatch):
    chunks = []
    tool_ids = set()
    total = 0
    for line in io.BytesIO(saved):
        event = json.loads(line)
        if event.get("method") != "session/update":
            continue
        params = event["params"]
        if params.get("sessionId") != native:
            raise mismatch
        update = params["update"]
        if update.get("sessionUpdate") == "tool_call":
            tool_id = update.get("toolCallId")
            if not isinstance(tool_id, str) or not tool_id:
                raise mismatch
            if tool_id in tool_ids:
                continue
            tool_ids.add(tool_id)
            tool = (update.get("_meta") or {}).get("x.ai/tool") or {}
            name = tool.get("name")
            if not isinstance(name, str) or not re.fullmatch(r"[\w.:-]{1,256}", name):
                raise mismatch
            if not chunks or chunks[-1][0] != "tools":
                chunks.append(("tools", []))
            chunks[-1][1].append("- Tool: " + name)
            continue
        role = {"user_message_chunk": "user", "agent_message_chunk": "assistant"}.get(update.get("sessionUpdate"))
        content = update.get("content")
        if not role or not isinstance(content, dict) or content.get("type") != "text":
            continue
        text = content.get("text")
        if not isinstance(text, str):
            raise mismatch
        annotations = content.get("annotations", {})
        if not isinstance(annotations, dict):
            raise mismatch
        audience = annotations.get("audience")
        if audience is not None and (not isinstance(audience, list) or "user" not in audience):
            continue
        if not text:
            continue
        if not chunks or chunks[-1][0] != role:
            chunks.append((role, []))
        chunks[-1][1].append(text)
        total += len(text.encode("utf-8"))
        if total > 1024 * 1024 or len(chunks) > NATIVE_BROWSE_LIMIT:
            raise RpcFrameLimit("Grok conversation exceeds the preview limit")
    messages = [{"role": role, "text": "".join(parts)} for role, parts in chunks if role != "tools"]
    sections = []
    for role, parts in chunks:
        body = "\n".join(parts) if role == "tools" else "".join(parts).strip()
        sections.append(f"## {role.title()}\n\n{body}")
    return messages, "\n\n".join(sections)


def grok_history(connection, cwd, row):
    # ACP session/load opens the project, initializes its MCP servers and updates the source.
    # Compare the CLI's read-only export with typed, workspace-owned events to preserve roles
    # even when a message contains literal Markdown headings such as "## Assistant".
    native = row["native_session"]
    if not NATIVE_UUID.fullmatch(native):
        raise SessionOperationError(409, "native_selection_changed", "invalid Grok session identity")
    home = Path(os.environ.get("GROK_HOME") or Path.home() / ".grok").expanduser().resolve()
    directory = home / "sessions" / urllib.parse.quote(cwd, safe="") / native
    mismatch = SessionOperationError(409, "native_history_unverified", "the exported transcript and its message records differ")
    try:
        with native_transcript_file(directory / "summary.json") as (source, info):
            if info.st_size > 1024 * 1024:
                raise mismatch
            summary = json.loads(source.read(1024 * 1024 + 1))
            identity = summary.get("info")
            if not isinstance(identity, dict) or identity.get("cwd") != cwd or identity.get("id") != native:
                raise SessionOperationError(409, "native_selection_changed", "Grok returned a different workspace or session")
        with native_transcript_file(directory / "updates.jsonl") as (source, info):
            limit = 16 * 1024 * 1024
            if info.st_size > limit:
                raise RpcFrameLimit("Grok session exceeds the preview limit")
            saved = source.read(limit + 1)
            if len(saved) > limit:
                raise RpcFrameLimit("Grok session exceeds the preview limit")
    except FileNotFoundError:
        raise mismatch
    messages, expected = grok_export_sections(saved, native, mismatch)
    exported = native_cli_read([connection.binary, "--no-auto-update", "export", native], cwd,
                               connection.deadline - time.monotonic(), 2 * 1024 * 1024, connection.on_idle)
    if exported.decode().strip() != expected.strip():
        raise mismatch
    if not row["title"]:
        row = {**row, "title": native_catalog_title(next((m["text"] for m in messages if m["role"] == "user"), ""))}
    return native_preview("grok", cwd, row, qualified_native_model_id(summary.get("current_model_id")), messages)


def native_list_page(connection, backend, cwd, cursor):
    if backend == "claude":
        return connection.page(cursor)
    if backend == "pi":
        return connection.rows(), ""
    if backend == "opencode":
        return opencode_workspace_page(connection, cwd, cursor)
    params = {"cwd": cwd}
    if cursor:
        params["cursor"] = cursor
    if backend == "codex":
        params.update(sourceKinds=["cli", "exec"], currentAccountOnly=True, archived=False, modelProviders=[], limit=25)
        reply = connection.call("thread/list", params)
        records = reply.get("data")
    else:
        reply = connection.call("session/list", params)
        if backend == "grok":
            facets = (reply.get("_meta") or {}).get("x.ai/facets")
            if not isinstance(facets, dict) or facets.get("scope") != "window":
                raise SessionOperationError(409, "native_unverified_scope", "Grok did not identify the scope of this session list")
        records = reply.get("sessions")
    following = reply.get("nextCursor")
    if (not isinstance(records, list) or len(records) > 16_384
            or (following is not None and (not isinstance(following, str) or len(following) > 2048))):
        raise ValueError("invalid native session page")
    rows = {}
    foreign = set()
    for item in records:
        if not isinstance(item, dict):
            continue
        native = item.get("id" if backend == "codex" else "sessionId")
        if not isinstance(native, str) or not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9._-]{0,255}", native):
            continue
        # AGY can return other workspaces alongside the requested one.
        if (item.get("cwd") != cwd or (backend == "codex" and not codex_source_in_workspace(item, cwd))
                or (backend == "grok" and not grok_build_in_workspace(item, cwd))):
            foreign.add(native)
            continue
        title = (native_catalog_title(item.get("name")) or native_catalog_title(item.get("preview"))
                 if backend == "codex" else native_catalog_title(item.get("title")))
        updated = item.get("updatedAt")
        if backend == "codex":
            updated = (time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(updated))
                       if type(updated) is int and 0 <= updated <= 253402300799 else "")
        rows[native] = {"native_session": native, "title": title,
                        "updated_at": updated if isinstance(updated, str) and re.fullmatch(
                            r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d{1,9})?(?:Z|[+-]\d\d:\d\d)", updated) else ""}
    for native in foreign:
        rows.pop(native, None)
    return rows, following or ""


def native_pages(connection, backend, cwd, start="", earlier=()):
    seen = set(earlier)
    cursor = start
    for _ in range(32):
        if cursor in seen or len(seen) >= 32:
            break
        seen.add(cursor)
        rows, following = native_list_page(connection, backend, cwd, cursor)
        if following and following in seen:
            break
        yield cursor, rows, following
        if not following:
            return
        cursor = following
    raise SessionOperationError(422, "native_list_limit", "the CLI returned too many or repeated pages")


def find_native_row(connection, backend, cwd, native):
    for _, rows, _ in native_pages(connection, backend, cwd):
        if native in rows:
            return rows[native]
    raise SessionOperationError(409, "native_selection_changed", "this session is no longer listed in this workspace")


class NativeWorkspaceHandles:
    """Keep native cursors and the workspace that issued each selection on the Host."""

    def __init__(self):
        self.lock = threading.Lock()
        self.handles = {}

    def issue(self, kind, backend, cwd, *reference):
        with self.lock:
            now = time.monotonic()
            while self.handles:
                oldest = next(iter(self.handles))
                if len(self.handles) < 4096 and self.handles[oldest][0] > now:
                    break
                del self.handles[oldest]
            key = secrets.token_hex(16)
            self.handles[key] = (now + 600, kind, backend, cwd, reference)
        return key

    def get(self, key, kind, backend, cwd):
        with self.lock:
            record = self.handles.get(key) if isinstance(key, str) else None
            if record and record[0] > time.monotonic() and record[1:4] == (kind, backend, cwd):
                return record[4]
        raise SessionOperationError(409, "native_selection_expired", "refresh the list and select the session again")

    def list_sessions(self, connection, backend, cwd, handle, *, hidden=()):
        start, previous, earlier = self.get(handle, "page", backend, cwd) if handle else ("", "", ())
        sessions = []
        seen = set()
        for cursor, rows, following in native_pages(connection, backend, cwd, start, earlier):
            if previous and previous not in rows:
                raise SessionOperationError(409, "native_selection_changed", "the list changed, refresh it")
            for native, row in rows.items():
                if previous:
                    if native == previous:
                        previous = ""
                    continue
                if native in hidden or native in seen:
                    continue
                seen.add(native)
                if backend == "pi":
                    row = {**row, "title": connection.title(row)}
                sessions.append({**row, "selection": self.issue("selection", backend, cwd, cursor, native)})
                if len(sessions) == 25:
                    if native != next(reversed(rows)):
                        next_handle = self.issue("page", backend, cwd, cursor, native, earlier)
                    else:
                        next_handle = self.issue("page", backend, cwd, following, "", (*earlier, cursor)) if following else ""
                    return {"sessions": sessions, "next_cursor": next_handle}
            earlier = (*earlier, cursor)
        return {"sessions": sessions, "next_cursor": ""}


def native_current_model(opened):
    model = (opened.get("models") or {}).get("currentModelId")
    if not isinstance(model, str) or not model:
        model = next((option.get("currentValue") for option in (opened.get("configOptions") or [])
                      if isinstance(option, dict) and option.get("category") == "model"), "")
    return model if isinstance(model, str) and re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._+:-]{0,199}", model) else ""


def qualified_native_model_id(model):
    if not isinstance(model, str) or len(model) > 200 or ":/" in model:
        return ""
    return model if re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9._+:-]*(?:/[A-Za-z0-9][A-Za-z0-9._+:-]*)*", model) else ""


def codex_history(connection, cwd, row, *, adopting):
    native = row["native_session"]
    codex_read_source(connection, cwd, native, turns=False)
    thread = codex_read_source(connection, cwd, native, turns=True)
    turns = thread.get("turns")
    if not isinstance(turns, list):
        raise ValueError("invalid Codex history")
    messages = []
    total = 0
    for turn in turns:
        if not isinstance(turn, dict) or not isinstance(turn.get("items"), list):
            raise ValueError("invalid Codex turn")
        view = turn.get("itemsView", "full" if thread.get("historyMode") != "paginated" else None)
        if view != "full":
            raise SessionOperationError(422, "native_history_limit", "Codex returned an incomplete history view")
        for item in turn["items"]:
            if not isinstance(item, dict):
                continue
            if item.get("type") == "userMessage":
                content = item.get("content")
                if not isinstance(content, list):
                    continue
                parts = [block["text"] for block in content if isinstance(block, dict)
                         and block.get("type") == "text" and isinstance(block.get("text"), str)]
                role, text = "user", "\n".join(parts)
            elif item.get("type") == "agentMessage" and item.get("phase") in (None, "commentary", "partial_answer", "final_answer"):
                moderation = item.get("moderation")
                if moderation is not None:
                    if not isinstance(moderation, dict):
                        continue
                    display = moderation.get("display")
                    if (display is not None and (not isinstance(display, dict) or display.get("mode") != "show")
                            or display is None and moderation.get("moderated") is not False):
                        continue
                role, text = "assistant", item.get("text")
            else:
                continue
            if not isinstance(text, str) or not text:
                continue
            total += len(text.encode("utf-8"))
            if total > 1024 * 1024 or len(messages) >= NATIVE_BROWSE_LIMIT:
                raise SessionOperationError(422, "native_history_limit", "this conversation exceeds the preview limit")
            messages.append({"role": role, "text": text})
    model = qualified_native_model_id(thread.get("model"))
    if adopting and (not model or not isinstance(thread.get("modelProvider"), str) or not thread["modelProvider"]):
        raise SessionOperationError(409, "native_settings_changed", "Codex did not report the original model and provider")
    return native_preview("codex", cwd, row, model, messages, settings=[thread.get("modelProvider"), thread.get("reasoningEffort")])


def native_history(connection, backend, cwd, row):
    native = row["native_session"]
    info = opencode_native_info(connection, cwd, native) if backend == "opencode" else None
    request = connection.request("session/load", {"cwd": cwd, "sessionId": native, "mcpServers": []})
    chunks = []
    ids = {}
    last_key = None
    total = 0
    while True:
        msg = connection.read()
        if "method" not in msg:
            if msg.get("id") != request:
                continue
            opened = connection.result(msg)
            if opened.get("sessionId", native) != native:
                raise SessionOperationError(409, "native_selection_changed", "the CLI opened a different session")
            break
        if "id" in msg:
            connection.reply_to_agent(msg)
            continue
        params = msg.get("params")
        if msg["method"] != "session/update" or not isinstance(params, dict) or params.get("sessionId") != native:
            continue
        update = params.get("update")
        if not isinstance(update, dict):
            continue
        role = {"user_message_chunk": "user", "agent_message_chunk": "assistant"}.get(update.get("sessionUpdate"))
        content = update.get("content")
        if not role or not isinstance(content, dict) or content.get("type") != "text":
            continue
        annotations = content.get("annotations")
        if annotations is not None:
            if not isinstance(annotations, dict):
                continue
            audience = annotations.get("audience")
            if audience is not None and (not isinstance(audience, list) or "user" not in audience):
                continue
        text = content.get("text")
        if not isinstance(text, str) or not text:
            continue
        message_id = update.get("messageId")
        if message_id is not None and (not isinstance(message_id, str) or len(message_id) > 256):
            raise ValueError("invalid ACP message ID")
        key = (role, message_id)
        if message_id and key in ids:
            parts = ids[key]
        elif not message_id and last_key == key:
            parts = chunks[-1][1]
        else:
            parts = []
            chunks.append((role, parts))
            if message_id:
                ids[key] = parts
        total += len(text.encode("utf-8"))
        if total > 1024 * 1024 or len(chunks) > NATIVE_BROWSE_LIMIT:
            raise SessionOperationError(422, "native_history_limit", "this conversation exceeds the preview limit")
        parts.append(text)
        last_key = key
    messages = [{"role": role, "text": "".join(parts)} for role, parts in chunks]
    if info is not None:
        after = opencode_native_info(connection, cwd, native)
        if opencode_source_state(after) != opencode_source_state(info):
            raise SessionOperationError(409, "native_preview_changed", "the OpenCode conversation changed during preview")
        model = verified_opencode_model(info, opened)
        row = {**row, "title": native_catalog_title(info.get("title"))}
        return native_preview(backend, cwd, row, model, messages, settings=opencode_source_state(info))
    return native_preview(backend, cwd, row, native_current_model(opened), messages)


def native_preview(backend, cwd, row, model, messages, *, settings=None):
    # Filter complete messages after assembling chunks. Spaces between chunks
    # of the same message are part of the original text.
    messages = [message for message in messages if re.search(r"[^\s\ufeff]", message["text"])]
    if not messages:
        raise SessionOperationError(422, "native_history_empty", "the CLI returned no visible conversation text")
    public = {"backend": backend, "cwd": cwd, "native_session": row["native_session"], "title": row["title"],
              "model": model, "messages": messages}
    if len(json.dumps(public, ensure_ascii=False).encode()) > 2 * 1024 * 1024 - 256:
        raise SessionOperationError(422, "native_history_limit", "this conversation exceeds the preview limit")
    if len(messages) > NATIVE_ADOPT_LIMIT:
        return {**public, "browse_only": True, "adopt": False}
    signed = public if settings is None else [public, settings]
    public["receipt"] = hashlib.sha256(json.dumps(signed, ensure_ascii=False, separators=(",", ":")).encode()).hexdigest()
    return public


class HostContinuity:
    def __init__(self, root):
        self.path = root / "continuity-key.pem"
        self.lock = threading.Lock()
        self.modulus = ""

    @staticmethod
    def openssl(*arguments, data=b""):
        binary = shutil.which("openssl")
        if binary is None:
            raise OSError("OpenSSL unavailable")
        result = subprocess.run([binary, *map(str, arguments)], input=data, capture_output=True,
                                check=True, timeout=5)
        return result.stdout

    def private_file(self):
        info = self.path.lstat()
        if not stat.S_ISREG(info.st_mode) or (os.name == "posix" and
                (info.st_uid != os.geteuid() or info.st_mode & 0o077)):
            raise OSError("Host continuity key must be a private regular file")

    def create_key(self):
        pem = self.openssl("genpkey", "-algorithm", "RSA", "-pkeyopt", "rsa_keygen_bits:2048",
                           "-pkeyopt", "rsa_keygen_pubexp:65537")
        self.path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        fd, name = tempfile.mkstemp(prefix=".host-identity-", dir=self.path.parent)
        temp = Path(name)
        try:
            with os.fdopen(fd, "wb") as stream:
                stream.write(pem)
                stream.flush()
                os.fsync(stream.fileno())
            try:
                os.link(temp, self.path)
            except FileExistsError:
                pass
        finally:
            temp.unlink(missing_ok=True)

    def public_key(self):
        with self.lock:
            if self.modulus:
                return self.modulus
            try:
                try:
                    self.private_file()
                except FileNotFoundError:
                    self.create_key()
                    self.private_file()
                public = self.openssl("rsa", "-in", self.path, "-modulus", "-noout").strip().lower()
            except (OSError, subprocess.SubprocessError):
                return ""
            match = re.fullmatch(rb"modulus=([89a-f][0-9a-f]{511})", public)
            if match is not None:
                self.modulus = match[1].decode("ascii")
            return self.modulus

    def sign(self, message):
        if not self.public_key():
            return ""
        try:
            self.private_file()
            proof = self.openssl("dgst", "-sha256", "-sign", self.path, data=message)
        except (OSError, subprocess.SubprocessError):
            return ""
        return proof.hex() if len(proof) == 256 else ""


class DevicePairing:
    """Exchange one-time codes and manage credentials in the Host's private SQLite database."""
    ttl = 300
    max_attempts = 5
    link_ticket_ttl = 120
    max_link_tickets = 64
    id_pattern = re.compile(r"oxd_[0-9a-f]{16}")
    token_pattern = re.compile(r"oxdt_[A-Za-z0-9_-]{43}")
    link_ticket_pattern = re.compile(r"oxgl_[A-Za-z0-9_-]{43}")

    def __init__(self, root: Path, master: str):
        self.path = root / "device-pairing.sqlite3"
        self.key = master.encode("utf-8")

    @contextmanager
    def connection(self, *, write=False, initialize=False):
        try:
            import sqlite3
        except ImportError:
            raise SessionOperationError(503, "pairing_storage_unavailable", "Device pairing storage unavailable") from None
        try:
            if initialize:
                self.path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
                try:
                    fd = os.open(self.path, os.O_CREAT | os.O_EXCL | os.O_RDWR, 0o600)
                except FileExistsError:
                    pass
                else:
                    os.close(fd)
            info = self.path.lstat()
            if not stat.S_ISREG(info.st_mode) or (os.name == "posix" and
                    (info.st_uid != os.geteuid() or info.st_mode & 0o077)):
                raise OSError("pairing database must be a private regular file")
            mode = "rw" if write else "ro"
            uri = self.path.absolute().as_uri() + "?mode=" + mode
            with closing(sqlite3.connect(uri, uri=True, timeout=1, isolation_level=None)) as db:
                if write:
                    db.execute("PRAGMA secure_delete = ON")
                    db.execute("PRAGMA foreign_keys = ON")
                db.execute("BEGIN IMMEDIATE" if write else "BEGIN")
                yield db
                db.commit()
        except (OSError, sqlite3.Error):
            raise SessionOperationError(503, "pairing_storage_unavailable", "Device pairing storage unavailable") from None

    def admin_proof(self, salt):
        if not isinstance(salt, bytes) or len(salt) != 32:
            raise SessionOperationError(503, "pairing_storage_unavailable", "Device pairing storage unavailable")
        return hmac.digest(self.key, b"ox-host-admin\0" + salt, "sha256")

    def code_proof(self, nonce, code):
        if not isinstance(nonce, bytes) or len(nonce) != 32:
            raise SessionOperationError(503, "pairing_storage_unavailable", "Device pairing storage unavailable")
        return hmac.digest(self.key, b"ox-pairing-code\0" + nonce + code.encode("ascii"), "sha256")

    @staticmethod
    def matches(proof, saved):
        if not isinstance(saved, bytes) or len(saved) != 32:
            raise SessionOperationError(503, "pairing_storage_unavailable", "Device pairing storage unavailable")
        return hmac.compare_digest(proof, saved)

    def register_host(self, *, clear_sharing=False):
        # Only a successfully bound Host registers its current master token.
        with self.connection(write=True, initialize=True) as db:
            db.execute("""CREATE TABLE IF NOT EXISTS host (
                singleton INTEGER PRIMARY KEY CHECK(singleton = 1), salt BLOB NOT NULL, proof BLOB NOT NULL)""")
            db.execute("""CREATE TABLE IF NOT EXISTS challenge (
                singleton INTEGER PRIMARY KEY CHECK(singleton = 1), nonce BLOB NOT NULL, proof BLOB NOT NULL,
                opened REAL NOT NULL, monotonic REAL NOT NULL, remaining INTEGER NOT NULL)""")
            db.execute("""CREATE TABLE IF NOT EXISTS devices (
                id TEXT PRIMARY KEY, name TEXT NOT NULL, created_at INTEGER NOT NULL, digest BLOB NOT NULL UNIQUE)""")
            db.execute("""CREATE TABLE IF NOT EXISTS gui_links (
                primary_id TEXT PRIMARY KEY NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
                alternate_id TEXT NOT NULL UNIQUE REFERENCES devices(id) ON DELETE CASCADE,
                CHECK(primary_id != alternate_id))""")
            db.execute("""CREATE TABLE IF NOT EXISTS gui_link_tickets (
                primary_id TEXT PRIMARY KEY NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
                alternate_id TEXT NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
                digest BLOB NOT NULL UNIQUE, opened REAL NOT NULL, monotonic REAL NOT NULL)""")
            db.execute("""CREATE TABLE IF NOT EXISTS sharing_challenge (
                singleton INTEGER PRIMARY KEY CHECK(singleton = 1), nonce BLOB NOT NULL, route TEXT)""")
            if not any(column[1] == "route" for column in db.execute("PRAGMA table_info(sharing_challenge)")):
                db.execute("ALTER TABLE sharing_challenge ADD COLUMN route TEXT")
            saved = db.execute("SELECT salt, proof FROM host WHERE singleton=1").fetchone()
            if saved is None:
                salt = secrets.token_bytes(32)
                db.execute("INSERT INTO host VALUES (1,?,?)", (salt, self.admin_proof(salt)))
            elif not self.matches(self.admin_proof(saved[0]), saved[1]):
                db.execute("UPDATE host SET proof=? WHERE singleton=1", (self.admin_proof(saved[0]),))
                db.execute("DELETE FROM challenge")
                db.execute("DELETE FROM gui_link_tickets")
            if clear_sharing:
                self.remove_sharing_challenge(db)
                db.execute("DELETE FROM gui_link_tickets")

    def registered_master(self, db):
        saved = db.execute("SELECT salt, proof FROM host WHERE singleton=1").fetchone()
        return saved is not None and self.matches(self.admin_proof(saved[0]), saved[1])

    def require_admin(self, db):
        if not self.registered_master(db):
            raise SessionOperationError(403, "admin_required", "请使用此 Host 的主令牌和状态目录。")

    def issue(self, *, route=None):
        with self.connection(write=True) as db:
            self.require_admin(db)
            number = secrets.randbelow(1_000_000)
            code = f"{number:06d}"
            old = db.execute("SELECT nonce, proof FROM challenge WHERE singleton=1").fetchone()
            if old and self.matches(self.code_proof(old[0], code), old[1]):
                code = f"{(number + 1 + secrets.randbelow(999_999)) % 1_000_000:06d}"
            nonce = secrets.token_bytes(32)
            db.execute("INSERT OR REPLACE INTO challenge VALUES (1,?,?,?,?,?)",
                       (nonce, self.code_proof(nonce, code), time.time(), time.monotonic(), self.max_attempts))
            if route is not None:
                db.execute("INSERT OR REPLACE INTO sharing_challenge VALUES (1,?,?)", (nonce, route))
        return code

    @staticmethod
    def remove_sharing_challenge(db, route=None):
        # An ordinary CLI issue can replace the active code without taking the
        # sharing marker. Only invalidate the exact code issued for sharing.
        db.execute("DELETE FROM challenge WHERE nonce=(SELECT nonce FROM sharing_challenge WHERE ? IS NULL OR route=?)",
                   (route, route))
        db.execute("DELETE FROM sharing_challenge WHERE ? IS NULL OR route=?", (route, route))

    def clear_sharing_challenge(self, route=None):
        with self.connection(write=True) as db:
            self.require_admin(db)
            self.remove_sharing_challenge(db, route)

    def redeem(self, body, *, route=None):
        code = body.get("code")
        name = body.get("name")
        if isinstance(name, str):
            name = name.strip()
        if (set(body) != {"code", "name"} or not isinstance(code, str)
                or not re.fullmatch(r"[0-9]{6}", code) or not isinstance(name, str)
                or not 1 <= len(name) <= 64 or not name.isprintable()):
            raise ValueError("invalid device name or pairing code format")
        result = None
        with self.connection(write=True) as db:
            row = db.execute("SELECT nonce, proof, opened, monotonic, remaining FROM challenge WHERE singleton=1").fetchone()
            if row is not None and self.registered_master(db) and row[4] > 0:
                nonce, proof, opened, started, remaining = row
                scoped = db.execute("SELECT route FROM sharing_challenge WHERE nonce=?", (nonce,)).fetchone()
                if scoped is not None and scoped[0] is not None and scoped[0] != route:
                    raise SessionOperationError(403, "pairing_unavailable", "Use the address on the pairing invitation")
                now = time.time()
                active = 0 <= now - opened < self.ttl and 0 <= time.monotonic() - started < self.ttl
                if active and self.matches(self.code_proof(nonce, code), proof):
                    token = "oxdt_" + secrets.token_urlsafe(32)
                    device_id = "oxd_" + secrets.token_hex(8)
                    db.execute("INSERT INTO devices VALUES (?,?,?,?)",
                               (device_id, name, int(now), self.token_digest(token)))
                    result = {"ok": True, "device": {"id": device_id, "name": name}, "token": token}
                remaining = remaining - 1 if active and result is None else 0
                db.execute("UPDATE challenge SET remaining=? WHERE singleton=1", (remaining,))
        if result is None:
            raise SessionOperationError(403, "pairing_unavailable", "Request a new pairing code on the computer")
        return result

    @staticmethod
    def token_digest(token):
        return hashlib.sha256(token.encode("ascii")).digest()

    def authorizes(self, token):
        return bool(self.token_pattern.fullmatch(token)) and self.authorizes_digest(self.token_digest(token))

    def authorizes_digest(self, digest):
        try:
            with self.connection() as db:
                return (self.registered_master(db) and
                        db.execute("SELECT 1 FROM devices WHERE digest=?", (digest,)).fetchone() is not None)
        except SessionOperationError:
            return False

    def require_gui_device(self, db, token):
        if self.token_pattern.fullmatch(token) and self.registered_master(db):
            digest = self.token_digest(token)
            row = db.execute("SELECT id FROM devices WHERE digest=?", (digest,)).fetchone()
            if row is not None:
                return row[0], digest
        raise SessionOperationError(401, "unauthorized", "use an active paired device credential")

    @staticmethod
    def gui_link_for(db, ident):
        return db.execute("SELECT primary_id, alternate_id FROM gui_links WHERE primary_id=? OR alternate_id=?",
                          (ident, ident)).fetchone()

    def gui_link_status(self, token):
        with self.connection() as db:
            ident, _ = self.require_gui_device(db, token)
            primary, alternate = self.gui_link_for(db, ident) or (ident, None)
            return {"ok": True, "device_id": ident, "primary_id": primary, "alternate_id": alternate}

    def gui_origin_digest(self, token):
        with self.connection() as db:
            ident, digest = self.require_gui_device(db, token)
            primary = db.execute("""SELECT devices.digest FROM gui_links JOIN devices ON devices.id=gui_links.primary_id
                                    WHERE gui_links.alternate_id=?""", (ident,)).fetchone()
            return primary[0] if primary is not None else digest

    def authorizes_gui_origin(self, digest):
        try:
            with self.connection() as db:
                return (self.registered_master(db) and db.execute("""SELECT 1 FROM devices
                    WHERE digest=? AND NOT EXISTS (SELECT 1 FROM gui_links WHERE alternate_id=devices.id)""",
                    (digest,)).fetchone() is not None)
        except SessionOperationError:
            return False

    def issue_gui_link(self, token, alternate):
        with self.connection(write=True) as db:
            primary, _ = self.require_gui_device(db, token)
            relationship = self.gui_link_for(db, primary)
            if relationship is not None and relationship[0] != primary:
                raise SessionOperationError(403, "gui_link_primary_required", "use the primary device credential")
            if db.execute("SELECT 1 FROM devices WHERE id=?", (alternate,)).fetchone() is None:
                raise SessionOperationError(404, "device_not_found", "device not found")
            if primary == alternate or self.gui_link_for(db, alternate) is not None:
                raise SessionOperationError(409, "gui_link_conflict", "choose a different unlinked paired device")
            now, monotonic = time.time(), time.monotonic()
            db.execute("""DELETE FROM gui_link_tickets WHERE primary_id=? OR opened<=? OR opened>?
                          OR monotonic<=? OR monotonic>?""",
                       (primary, now - self.link_ticket_ttl, now, monotonic - self.link_ticket_ttl, monotonic))
            if db.execute("SELECT count(*) FROM gui_link_tickets").fetchone()[0] >= self.max_link_tickets:
                raise SessionOperationError(429, "gui_link_busy", "too many active GUI link tickets")
            ticket = "oxgl_" + secrets.token_urlsafe(32)
            db.execute("INSERT INTO gui_link_tickets VALUES (?,?,?,?,?)",
                       (primary, alternate, self.token_digest(ticket), now, monotonic))
            return {"ok": True, "link_ticket": ticket}

    def accept_gui_link(self, token, ticket):
        unavailable = SessionOperationError(404, "gui_link_unavailable", "GUI link is unavailable")
        with self.connection(write=True) as db:
            alternate, _ = self.require_gui_device(db, token)
            invitation = db.execute("""SELECT primary_id, opened, monotonic FROM gui_link_tickets
                                       WHERE digest=? AND alternate_id=?""",
                                    (self.token_digest(ticket), alternate)).fetchone()
            if invitation is None or self.gui_link_for(db, alternate) is not None:
                raise unavailable
            primary, opened, monotonic = invitation
            if (not 0 <= time.time() - opened < self.link_ticket_ttl
                    or not 0 <= time.monotonic() - monotonic < self.link_ticket_ttl):
                raise unavailable
            previous = self.gui_link_for(db, primary)
            if previous is not None and previous[0] != primary:
                raise unavailable
            db.execute("""INSERT INTO gui_links VALUES (?,?)
                          ON CONFLICT(primary_id) DO UPDATE SET alternate_id=excluded.alternate_id""",
                       (primary, alternate))
            db.execute("DELETE FROM gui_link_tickets WHERE primary_id IN (?,?) OR alternate_id IN (?,?)",
                       (primary, alternate, primary, alternate))
            if previous is not None:
                db.execute("DELETE FROM devices WHERE id=?", (previous[1],))
        return {"ok": True}

    @staticmethod
    def revoke_gui_alternate(db, primary, alternate):
        db.execute("DELETE FROM gui_link_tickets WHERE primary_id=?", (primary,))
        db.execute("DELETE FROM devices WHERE id=?", (alternate,))

    def delete_gui_link(self, token, alternate):
        with self.connection(write=True) as db:
            caller, _ = self.require_gui_device(db, token)
            link = self.gui_link_for(db, caller)
            if link is None or link[1] != alternate:
                raise SessionOperationError(404, "gui_link_unavailable", "GUI link is unavailable")
            self.revoke_gui_alternate(db, *link)
        return {"ok": True}

    def list_devices(self):
        with self.connection() as db:
            self.require_admin(db)
            rows = db.execute("SELECT id, name, created_at FROM devices ORDER BY created_at, id")
            return [{"id": ident, "name": name, "created_at": created} for ident, name, created in rows]

    def revoke(self, ident):
        if not self.id_pattern.fullmatch(ident):
            raise ValueError("设备 ID 格式无效。请从 --list-devices 复制。")
        with self.connection(write=True) as db:
            self.require_admin(db)
            # Local device management also accepts databases created before GUI linking.
            if db.execute("SELECT 1 FROM sqlite_master WHERE type='table' AND name='gui_links'").fetchone():
                link = self.gui_link_for(db, ident)
                if link is not None:
                    self.revoke_gui_alternate(db, *link)
                    if link[1] == ident:
                        return
            if not db.execute("DELETE FROM devices WHERE id=?", (ident,)).rowcount:
                raise ValueError("未找到这个设备 ID。")


def public_turn_event(event):
    kind = event.get("type")
    public = {"seq": event["event_seq"], "type": "update"}
    if kind in ("text", "delta", "thinking", "done"):
        public["type"] = "text" if kind == "delta" else kind
        if isinstance(event.get("text"), str):
            public["text"] = event["text"]
    elif kind in ("tool_call", "tool_result"):
        public["type"] = kind
        name = event.get("name")
        if isinstance(name, str) and re.fullmatch(r"[\w][\w.:-]{0,95}", name):
            public["name"] = name
        if kind == "tool_result":
            public["failed"] = event.get("is_error") is True
    elif kind == "permission_request":
        public["type"] = "permission"
    elif kind in ("permission_answered", "permission_expired"):
        public["type"] = "permission_resolved"
    elif kind == "error":
        public["type"] = "error"
    return public


def watch_event(line: bytes, *, streamed=None) -> bytes:
    event = public_turn_event(json.loads(line))
    if streamed is not None and event["type"] == "done":
        length, digest = streamed
        text = event.get("text", "")
        event["final_tail"] = True
        if text and hashlib.sha256(text[:length].encode()).digest() != digest.digest():
            event["final_changed"] = True
            event["text"] = ""
        else:
            event["text"] = text[length:]
    return (json.dumps(event, ensure_ascii=False) + "\n").encode()


GUI_PERMISSION_FIELDS = {
    "permission_request": ("approval_id", "title", "detail"),
    "permission_answered": ("approval_id", "allowed"),
    "permission_expired": ("approval_id",),
}


def gui_continuation_event(alias, line, *, approvals=False, pending_approval_origin=None):
    if line == b"\n":
        return line
    event = json.loads(line)
    public = public_turn_event(event)
    kind = event.get("type")
    fields = GUI_PERMISSION_FIELDS.get(kind) if approvals else None
    if kind == "permission_request" and (approvals or pending_approval_origin is not None):
        origin = pending_approval_origin(event["approval_id"]) if pending_approval_origin is not None else None
        if origin is None or (approvals and origin != "phone"):
            # 保留请求的原事件序号，审批结果由对应的结果事件承载。
            public["type"] = "permission_resolved"
            fields = None
        elif not approvals:
            public["approval_origin"] = origin
    if fields:
        public["type"] = kind
        public.update({key: event[key] for key in fields})
    public["event_seq"] = public.pop("seq")
    public["session_id"] = alias
    if public["type"] == "tool_result":
        public["is_error"] = public.pop("failed")
    elif public["type"] == "error":
        public["message"] = "The Host could not finish this continuation"
    elif public["type"] == "update":
        if event.get("type") == "session":
            public["type"] = "session"
        else:
            public["type"] = "status"
            public["state"] = "thinking" if event.get("state") == "thinking" else "working"
    return (json.dumps(public, ensure_ascii=False) + "\n").encode()


def local_gui_replay_event(line):
    if line != b"\n":
        event = json.loads(line)
        if event.get("type") in GUI_PERMISSION_FIELDS:
            return gui_continuation_event(event["session_id"], line)
    return line


def record_continuation_activity(activity, event):
    event_type = event.get("type")
    if event_type in ("tool_call", "tool_result"):
        kind, event_id = "tool", event.get("id")
    elif event_type in ("permission_request", "permission_answered", "permission_expired"):
        kind, event_id = "approval", event.get("approval_id")
    else:
        return
    if not isinstance(event_id, str) or not event_id.strip():
        return
    key = (kind, event_id)
    item = activity.get(key)
    if item is None:
        if len(activity) >= CONTINUATION_ACTIVITY_LIMIT:
            return
        if event_type == "tool_call":
            name = event.activity_name if isinstance(event, AcpToolCall) else event.get("name")
            if isinstance(name, str) and CONTINUATION_TOOL_NAME.fullmatch(name):
                activity[key] = {"kind": "tool", "name": name, "status": "unconfirmed"}
        elif event_type == "permission_request":
            activity[key] = {"kind": "approval", "status": "unconfirmed"}
        return
    if item["status"] != "unconfirmed":
        return
    if event_type == "tool_result" and type(event.get("is_error")) is bool:
        item["status"] = "failed" if event["is_error"] else "completed"
    elif event_type == "permission_answered" and type(event.get("allowed")) is bool:
        item["status"] = "approved" if event["allowed"] else "denied"
    elif event_type == "permission_expired":
        item["status"] = "expired"


class Continuations:
    """Store terminal handoffs and recoverable turn requests."""
    text_limit = 512 * 1024
    page_bytes = 2 * 1024 * 1024
    keep_per_session = 32
    keep_seconds = 7 * 86400
    total_bytes = 32 * 1024 * 1024
    total_rows = 512
    request_event_seconds = 15 * 60
    request_event_bytes = 32 * 1024 * 1024
    request_receipt_seconds = 7 * 86400
    request_receipts = 2048

    def __init__(self, root):
        self.path = root / "continuations.sqlite3"
        self.lock = threading.RLock()
        self.db = None
        self.closed = False
        self.pending_finishes = {}

    def close(self):
        with self.lock:
            self.closed = True
            if self.db is not None:
                self.db.close()
                self.db = None

    @staticmethod
    def wire_size(value):
        return len(json.dumps(value, ensure_ascii=False).encode())

    @contextmanager
    def connection(self, create=False):
        with self.lock:
            if self.closed:
                raise SessionOperationError(503, "continuations_unavailable", "Host is stopping")
            if self.db is None and not create and not self.path.exists():
                yield None
                return
            try:
                import sqlite3
            except ImportError:
                raise SessionOperationError(503, "continuations_unavailable", "Python SQLite support is unavailable")
            try:
                if self.db is None:
                    self.path.parent.mkdir(parents=True, exist_ok=True)
                    try:
                        fd = os.open(self.path, os.O_CREAT | os.O_EXCL | os.O_RDWR, 0o600)
                    except FileExistsError:
                        pass
                    else:
                        os.close(fd)
                    db = sqlite3.connect(self.path, timeout=0.25, check_same_thread=False)
                    try:
                        db.row_factory = sqlite3.Row
                        db.execute("PRAGMA locking_mode = EXCLUSIVE")
                        db.execute("PRAGMA secure_delete = ON")
                        db.execute("CREATE TABLE IF NOT EXISTS cursors (sid TEXT PRIMARY KEY, head INTEGER NOT NULL)")
                        db.execute("""CREATE TABLE IF NOT EXISTS turns (
                            sid TEXT NOT NULL, seq INTEGER NOT NULL, turn_id TEXT NOT NULL, request_hash TEXT NOT NULL,
                            status TEXT NOT NULL, created_at INTEGER NOT NULL, finished_at INTEGER,
                            user_text TEXT NOT NULL, assistant_text TEXT NOT NULL, bytes INTEGER NOT NULL,
                            started_ms INTEGER, finished_ms INTEGER, activity TEXT, partial_text TEXT NOT NULL DEFAULT '',
                            PRIMARY KEY(sid, seq), UNIQUE(sid, turn_id))""")
                        columns = {column["name"] for column in db.execute("PRAGMA table_info(turns)")}
                        for column, column_type in (("started_ms", "INTEGER"), ("finished_ms", "INTEGER"),
                                                    ("activity", "TEXT"), ("partial_text", "TEXT NOT NULL DEFAULT ''")):
                            if column not in columns:
                                db.execute(f"ALTER TABLE turns ADD COLUMN {column} {column_type}")
                        db.execute("""CREATE TABLE IF NOT EXISTS turn_requests (
                            sid TEXT NOT NULL, request_id TEXT NOT NULL, turn_id TEXT NOT NULL,
                            finished_at INTEGER, sequence INTEGER NOT NULL DEFAULT 0,
                            stopped INTEGER NOT NULL DEFAULT 0, events BLOB,
                            PRIMARY KEY(sid, request_id), UNIQUE(sid, turn_id))""")
                        now_ms = time.time_ns() // 1_000_000
                        now = now_ms // 1000
                        db.execute("""UPDATE turns SET status='interrupted', finished_at=MAX(created_at,?),
                                      finished_ms=MAX(COALESCE(started_ms,created_at*1000),?)
                                      WHERE status='running'""", (now, now_ms))
                        db.execute("UPDATE turn_requests SET finished_at=? WHERE finished_at IS NULL", (now,))
                        self.prune_requests(db, now)
                        db.commit()
                    except BaseException:
                        db.close()
                        raise
                    self.db = db
                with self.db:
                    for (sid, turn_id), (status, answer, ended_ms, size, activity, partial_text) in self.pending_finishes.items():
                        self.db.execute("""UPDATE turns SET status=?, finished_at=MAX(created_at,?), assistant_text=?,
                                           finished_ms=MAX(COALESCE(started_ms,created_at*1000),?),
                                           bytes=bytes+?, activity=?, partial_text=? WHERE sid=? AND turn_id=? AND status='running'""",
                                        (status, ended_ms // 1000, answer, ended_ms, size, activity, partial_text, sid, turn_id))
                    yield self.db
                self.pending_finishes.clear()
            except (OSError, sqlite3.Error):
                raise SessionOperationError(503, "continuations_unavailable", "Host cannot access saved turn data") from None

    @staticmethod
    def head(db, sid):
        row = db.execute("SELECT head FROM cursors WHERE sid=?", (sid,)).fetchone() if db is not None else None
        return row["head"] if row else 0

    def prune(self, db):
        db.execute("""DELETE FROM turns WHERE finished_at IS NOT NULL AND seq <=
                    (SELECT MAX(old.seq) FROM turns AS old WHERE old.sid=turns.sid AND old.finished_at < ?)""",
                   (int(time.time()) - self.keep_seconds,))
        db.execute("""DELETE FROM turns WHERE finished_at IS NOT NULL AND seq <=
                    (SELECT head FROM cursors WHERE sid=turns.sid) - ?""", (self.keep_per_session,))
        count, size = db.execute("SELECT COUNT(*), COALESCE(SUM(bytes),0) FROM turns").fetchone()
        if count > self.total_rows or size > self.total_bytes:
            for row in db.execute("""SELECT rowid, bytes FROM turns WHERE finished_at IS NOT NULL
                                     ORDER BY rowid""").fetchall():
                db.execute("DELETE FROM turns WHERE rowid=?", (row["rowid"],))
                count -= 1
                size -= row["bytes"]
                if count <= self.total_rows and size <= self.total_bytes:
                    break

    @staticmethod
    def attachment_receipt(sess, row, local):
        fingerprint = row.pop("request_hash")
        alias, _, digest = fingerprint.partition(":")
        if digest == "owner" or not re.fullmatch(r"oxg_[a-f0-9]{32}", alias) or not sess.uploads:
            return None
        after, text = row["seq"] - 1, row["user_text"]
        if GuiShare.fingerprint(alias, after, text) == fingerprint:
            return None
        # 上传记录与接续摘要已在同一轮中写入。保持旧 Host 的表结构。
        source = hashlib.sha256((alias + "\0" + row["turn_id"]).encode()).hexdigest()
        for candidate, record in sess.uploads.copy().items():
            if not isinstance(record, dict) or record.get("source") != source:
                continue
            if (not re.fullmatch(r"[0-9a-f]{64}", candidate) or
                    GuiShare.fingerprint(alias, after, text, candidate) != fingerprint):
                continue
            fields = ("name", "kind", "mime", "bytes", "sha256")
            if not all(field in record for field in fields):
                continue
            receipt = {field: record[field] for field in fields}
            receipt["id"] = candidate
            file = record.get("file")
            if local and isinstance(file, str) and re.fullmatch(candidate + r"/input\.[a-z0-9]{1,12}", file):
                receipt["file"] = f".ox-attachments/{sess.id}/{file}"
            return receipt
        return None

    def received_attachments(self, db, sess, after):
        receipts = []
        rows = db.execute("""SELECT seq, turn_id, user_text, request_hash FROM turns
                             WHERE sid=? AND seq<=? AND status='completed' AND request_hash GLOB 'oxg_*:*'
                             ORDER BY seq DESC LIMIT ?""", (sess.id, after, self.keep_per_session))
        for row in rows:
            receipt = self.attachment_receipt(sess, dict(row), True)
            if receipt is not None:
                digest = hashlib.sha256(("user\0" + row["user_text"]).encode()).hexdigest()
                receipts.append({"seq": row["seq"], "turn_id": row["turn_id"],
                                 "user_digest": digest, "attachment": receipt})
        return list(reversed(receipts))

    def persisted_turn(self, sid, turn_id):
        with self.connection() as db:
            if db is None:
                return None
            row = db.execute("""SELECT seq, turn_id, status, created_at, finished_at, user_text, assistant_text,
                                request_hash, activity, partial_text
                                FROM turns WHERE sid=? AND turn_id=?""", (sid, turn_id)).fetchone()
            if row is None:
                return None
            record = {
                "seq": row["seq"],
                "turn_id": row["turn_id"],
                "status": row["status"],
                "created_at": row["created_at"],
                "finished_at": row["finished_at"],
                "user_text": row["user_text"],
                "assistant_text": row["assistant_text"],
                "activity": json.loads(row["activity"]) if row["activity"] else [],
                "source": "cli" if row["request_hash"].startswith("terminal:") else "phone",
            }
            if row["status"] in ("stopped", "failed", "interrupted") and row["partial_text"]:
                record["partial_text"] = row["partial_text"]
                record["incomplete"] = True
            return record

    def page(self, sess, after, *, share=None, local_attachments=False, terminal_origin=None):
        with self.connection() as db:
            head = self.head(db, sess.id)
            if after > head:
                raise SessionOperationError(409, "invalid_cursor", "continuation cursor is ahead of the session")
            selection, args = "sid=?", (sess.id,)
            if share is not None:
                selection += " AND request_hash GLOB ?"
                args += (share.alias + ":*",)
            retained = head
            if db is not None:
                self.prune(db)
                first = db.execute(f"SELECT MIN(seq) FROM turns WHERE {selection}", args).fetchone()[0]
                if first is not None:
                    retained = first - 1
            cursor = max(after, retained)
            items, size = [], 0
            received = []
            has_more = False
            if db is not None:
                if local_attachments and share is None and after > 0:
                    received = self.received_attachments(db, sess, after)
                    size = self.wire_size(received)
                rows = db.execute(f"""SELECT seq, turn_id, status, created_at, finished_at, user_text, assistant_text,
                                      request_hash, activity, partial_text
                                      FROM turns WHERE {selection} AND seq>? ORDER BY seq LIMIT 9""", (*args, cursor))
                for row in rows:
                    record = dict(row)
                    record["source"] = (
                        "cli" if row["request_hash"].startswith("terminal:") else "phone"
                    )
                    activity = record.pop("activity")
                    partial_text = record.pop("partial_text", "")
                    if share is None and (row["request_hash"].endswith(":owner") or
                                          row["request_hash"] == terminal_origin):
                        # Keep the sequence while skipping the sender's existing messages.
                        record["user_text"] = record["assistant_text"] = ""
                    else:
                        if share is None and row["status"] in ("completed", "failed") and activity is not None:
                            record["activity"] = json.loads(activity)
                        if row["status"] in ("stopped", "failed", "interrupted") and partial_text:
                            record["partial_text"] = partial_text
                            record["incomplete"] = True
                    attachment = self.attachment_receipt(sess, record, local_attachments and share is None)
                    if attachment is not None:
                        record["attachment"] = attachment
                    encoded = self.wire_size(record)
                    if len(items) == 8 or size + encoded > self.page_bytes - 1024:
                        has_more = True
                        break
                    items.append(record)
                    size += encoded
                    if row["status"] == "running":
                        break
                    cursor = row["seq"]
            if share is not None:
                return {"ok": True, "session_id": share.alias, "harness": share.harness, "after": head,
                        "retained_after": retained, "next_after": cursor, "has_more": has_more,
                        "continuations": items}
            return {"ok": True, "session_id": sess.id, "harness": sess.harness, "retained_after": retained,
                    "next_after": cursor, "has_more": bool(items and items[-1]["seq"] < head),
                    **({"received_attachments": received} if received else {}),
                    "continuations": items}

    def gui_activity(self, share):
        with self.connection() as db:
            if db is None:
                return []
            return db.execute("""SELECT seq, turn_id, status,
                                 COALESCE(started_ms,created_at*1000) AS started_at_ms,
                                 COALESCE(finished_ms,finished_at*1000,started_ms,created_at*1000) AS updated_at_ms
                                 FROM turns WHERE sid=? AND request_hash GLOB ?
                                 ORDER BY (status='running') DESC, seq DESC LIMIT ?""",
                              (share.sid, share.alias + ":*", share.activity_limit)).fetchall()

    def reserve(self, sid, after, turn_id, fingerprint, text, *, request_replay=None):
        with self.connection(create=True) as db:
            self.prune(db)
            head = self.head(db, sid)
            if after is not None and head != after:
                raise SessionOperationError(409, "continuation_changed", "continuation history changed; review the session")
            if db.execute("SELECT 1 FROM turn_requests WHERE sid=? AND turn_id=?", (sid, turn_id)).fetchone():
                raise SessionOperationError(409, "continuation_conflict", "turn ID already in use")
            seq = head + 1
            now_ms = time.time_ns() // 1_000_000
            db.execute("INSERT OR REPLACE INTO cursors(sid, head) VALUES(?,?)", (sid, seq))
            db.execute("""INSERT INTO turns (sid, seq, turn_id, request_hash, status, created_at,
                                            user_text, assistant_text, bytes, started_ms)
                          VALUES(?,?,?,?,'running',?,?,'',?,?)""",
                       (sid, seq, turn_id, fingerprint, now_ms // 1000, text, self.wire_size(text), now_ms))
            if request_replay is not None and request_replay.request_id is not None:
                self.insert_request(db, sid, request_replay)
            self.prune(db)

    def existing(self, sid, turn_id):
        with self.connection() as db:
            if db is None:
                return None
            row = db.execute("SELECT request_hash FROM turns WHERE sid=? AND turn_id=?", (sid, turn_id)).fetchone()
            return row["request_hash"] if row else None

    def initial_turns_failed(self, sid, count):
        if not 0 < count <= self.keep_per_session:
            return False
        with self.connection() as db:
            return db is not None and db.execute("""SELECT COUNT(*) FROM turns
                WHERE sid=? AND seq BETWEEN 1 AND ? AND status='failed'""", (sid, count)).fetchone()[0] == count

    def finish(self, sid, turn_id, status, answer="", *, last_activity_ms=0, activity=(), partial_text=""):
        if len(answer) > self.text_limit or self.wire_size(answer) > self.text_limit:
            status, answer = "overflow", ""
        if len(partial_text) > self.text_limit or self.wire_size(partial_text) > self.text_limit:
            partial_text = ""
        if status == "failed":
            activity = [item for item in activity
                        if item["kind"] == "tool" and item["status"] in ("completed", "failed")]
        saved_activity = (json.dumps(activity, separators=(",", ":"))
                          if status in ("completed", "failed") and activity else None)
        size = self.wire_size(answer) + (self.wire_size(partial_text) if partial_text else 0) + len(saved_activity or "")
        with self.lock:
            ended_ms = max(last_activity_ms, time.time_ns() // 1_000_000)
            self.pending_finishes[(sid, turn_id)] = (status, answer, ended_ms, size, saved_activity, partial_text)
            with self.connection() as db:
                self.prune(db)

    def prune_requests(self, db, now):
        db.execute("DELETE FROM turn_requests WHERE finished_at<=?", (now - self.request_receipt_seconds,))
        db.execute("UPDATE turn_requests SET events=NULL WHERE events IS NOT NULL AND finished_at<=?",
                   (now - self.request_event_seconds,))
        count, size = db.execute("SELECT COUNT(*), COALESCE(SUM(LENGTH(events)),0) FROM turn_requests").fetchone()
        if count <= self.request_receipts and size <= self.request_event_bytes:
            return
        for rowid, length in db.execute("""SELECT rowid, COALESCE(LENGTH(events),0) FROM turn_requests
                                           WHERE finished_at IS NOT NULL ORDER BY finished_at, rowid""").fetchall():
            if count > self.request_receipts:
                db.execute("DELETE FROM turn_requests WHERE rowid=?", (rowid,))
                count -= 1
            elif length:
                db.execute("UPDATE turn_requests SET events=NULL WHERE rowid=?", (rowid,))
            size -= length
            if count <= self.request_receipts and size <= self.request_event_bytes:
                break

    def reserve_request(self, sid, replay):
        with self.connection(create=True) as db:
            self.insert_request(db, sid, replay)

    def insert_request(self, db, sid, replay):
        if db.execute("SELECT 1 FROM turn_requests WHERE sid=? AND request_id=?",
                      (sid, replay.request_id)).fetchone():
            raise SessionOperationError(409, "turn_request_conflict", "turn request ID already in use")
        db.execute("INSERT INTO turn_requests (sid, request_id, turn_id) VALUES(?,?,?)",
                   (sid, replay.request_id, replay.id))
        self.prune_requests(db, int(time.time()))

    def finish_request(self, sid, replay):
        data = b"".join(replay.lines) if replay.size <= replay.byte_limit and replay.sequence else None
        with self.connection() as db:
            now = int(time.time())
            db.execute("""UPDATE turn_requests SET finished_at=?, sequence=?, stopped=?, events=?
                          WHERE sid=? AND request_id=? AND finished_at IS NULL""",
                       (now, replay.sequence, replay.cancelled, data, sid, replay.request_id))
            self.prune_requests(db, now)

    def request_replay(self, sid, ident, *, by_request, include_events):
        field = "request_id" if by_request else "turn_id"
        with self.connection() as db:
            if db is None:
                return None
            now = int(time.time())
            data = "events" if include_events else "NULL AS events"
            row = db.execute(f"""SELECT request_id, turn_id, finished_at, sequence, stopped, {data}
                                 FROM turn_requests WHERE sid=? AND {field}=?
                                 AND (finished_at IS NULL OR finished_at>?)""",
                             (sid, ident, now - self.request_receipt_seconds)).fetchone()
            if row is None:
                return None
            if not row["sequence"]:
                raise SessionOperationError(410, "turn_interrupted", "Host did not save the final event for this turn")
            if include_events and (row["events"] is None or row["finished_at"] <= now - self.request_event_seconds):
                raise SessionOperationError(409, "replay_unavailable", "turn events are no longer available")
            return TurnReplay.restore(row)

    @contextmanager
    def removing(self, sid):
        with self.connection() as db:
            if db is not None:
                db.execute("DELETE FROM turns WHERE sid=?", (sid,))
                db.execute("DELETE FROM cursors WHERE sid=?", (sid,))
                db.execute("DELETE FROM turn_requests WHERE sid=?", (sid,))
            yield

    def sweep(self, registry):
        with self.connection() as db:
            if db is not None:
                for (sid,) in db.execute("SELECT sid FROM cursors").fetchall():
                    if registry.get(sid) is None:
                        db.execute("DELETE FROM turns WHERE sid=?", (sid,))
                        db.execute("DELETE FROM cursors WHERE sid=?", (sid,))
                for (sid,) in db.execute("SELECT DISTINCT sid FROM turn_requests").fetchall():
                    if registry.get(sid) is None:
                        db.execute("DELETE FROM turn_requests WHERE sid=?", (sid,))
                self.prune(db)
                self.prune_requests(db, int(time.time()))


class GuiApprovalScope(NamedTuple):
    alias: str
    turn_id: str
    device_digest: bytes


class TurnReplay:
    retention = 60
    disconnect_grace = 30
    byte_limit = 4 * 1024 * 1024

    def __init__(self, *, keep_running=False, gui_approval=None, request_id=None,
                 gui_owner=False, gui_activity_changed=None):
        self.id = uuid.uuid4().hex
        self.request_id = request_id
        self.changed = threading.Condition()
        self.lines = deque()
        self.sequence = 0
        self.size = 0
        self.listeners = 0
        self.watch_code = ""
        self.watch_expires = 0.0
        self.link_live_view = False
        self.watchers = 0
        self.watch_text_length = 0
        self.watch_text_digest = hashlib.sha256()
        self.detached_at = time.monotonic()
        self.finishing = False
        self.finished_at = None
        self.cancelled = False
        self.keep_running = keep_running
        self.gui_approval = gui_approval
        self.gui_owner = gui_owner
        self.gui_activity_changed = gui_activity_changed
        self.gui_updated_at_ms = 0
        self.gui_approval_id = None
        self.gui_stage = None
        self.gui_active_tools = set()
        self.gui_finished_tools = set()

    @classmethod
    def restore(cls, row):
        replay = cls(request_id=row["request_id"])
        replay.id = row["turn_id"]
        replay.finishing = True
        replay.finished_at = time.monotonic()
        replay.cancelled = bool(row["stopped"])
        replay.sequence = row["sequence"]
        if row["events"] is not None:
            replay.lines.extend(row["events"].splitlines(keepends=True))
            replay.size = len(row["events"])
        return replay

    def gui_approval_for(self, alias, device_digest):
        scope = self.gui_approval
        if (scope is not None and scope.alias == alias and scope.turn_id == self.id
                and hmac.compare_digest(scope.device_digest, device_digest)):
            return scope
        return None

    def gui_approval_origin(self, scope):
        if scope is not None and scope is self.gui_approval:
            return "phone"
        if scope is None and self.gui_owner:
            return "desktop"
        return None

    def can_watch(self, code):
        now = time.monotonic()
        return (self.watch_code == code and now < self.watch_expires and
                (self.finished_at is None or now - self.finished_at < self.retention))

    def revoke_watch(self):
        with self.changed:
            self.watch_code = ""
            self.watch_expires = 0
            self.changed.notify_all()

    @contextmanager
    def watch(self, code, after, *, final_tail=False):
        with self.changed:
            if not self.can_watch(code):
                raise SessionOperationError(404, "watch_unavailable", "viewing code is no longer active")
            if not self.sequence - len(self.lines) <= after <= self.sequence:
                raise SessionOperationError(409, "replay_unavailable", "turn events unavailable at this position")
            if self.watchers >= 8:
                raise SessionOperationError(429, "watch_busy", "too many viewers")
            self.watchers += 1
        try:
            yield self._watch_lines(code, after, final_tail=final_tail)
        finally:
            with self.changed:
                self.watchers -= 1

    def _watch_lines(self, code, after, *, final_tail):
        for line in self._read(after, code):
            streamed = (self.watch_text_length, self.watch_text_digest) if final_tail else None
            yield watch_event(line, streamed=streamed) if line.strip() else line

    def request_stop(self):
        with self.changed:
            # Once a terminal event is selected, only a prior stop can be acknowledged.
            if self.finishing or self.cancelled:
                return self.cancelled
            self.cancelled = True
            self.mark_gui_activity()
            self.changed.notify_all()
            return True

    def mark_gui_activity(self):
        if self.gui_activity_changed is not None:
            self.gui_updated_at_ms = max(self.gui_updated_at_ms, time.time_ns() // 1_000_000)
            self.gui_activity_changed()

    def update_gui_stage(self, event):
        kind = event.get("type")
        stage = self.gui_stage
        if kind in ("tool_call", "tool_result"):
            tool_id = event.get("id")
            if not isinstance(tool_id, str) or not tool_id or tool_id in self.gui_finished_tools:
                return False
            if kind == "tool_call":
                self.gui_active_tools.add(tool_id)
                stage = "tool"
            else:
                self.gui_finished_tools.add(tool_id)
                if tool_id in self.gui_active_tools:
                    self.gui_active_tools.remove(tool_id)
                    # 最后一个工具结束后由下一条模型事件确认阶段。
                    if not self.gui_active_tools:
                        stage = None
        elif not self.gui_active_tools:
            if kind in ("thinking", "text", "delta") and isinstance(event.get("text"), str) and event["text"]:
                stage = "thinking" if kind == "thinking" else "responding"
            elif kind == "status" and event.get("state") == "thinking":
                stage = "thinking"
        if stage == self.gui_stage:
            return False
        self.gui_stage = stage
        return True

    def check_running(self, *, finishing=False):
        with self.changed:
            if self.cancelled or (
                not self.keep_running and not self.listeners
                and time.monotonic() - self.detached_at >= self.disconnect_grace
            ):
                raise ClientDisconnected
            if finishing:
                self.finishing = True

    def publish(self, event):
        with self.changed:
            self.sequence += 1
            if event.get("type") in ("text", "delta") and isinstance(event.get("text"), str):
                self.watch_text_length += len(event["text"])
                self.watch_text_digest.update(event["text"].encode())
            line = (json.dumps({**event, "event_seq": self.sequence},
                               ensure_ascii=False) + "\n").encode()
            self.lines.append(line)
            self.size += len(line)
            while (self.size > self.byte_limit and len(self.lines) > 1 or
                   len(self.lines) > 8192):
                self.size -= len(self.lines.popleft())
            if self.gui_activity_changed is not None:
                kind = event.get("type")
                if kind in GUI_PERMISSION_FIELDS:
                    self.gui_approval_id = event["approval_id"] if kind == "permission_request" else None
                    self.mark_gui_activity()
                elif not self.finishing and not self.cancelled and self.update_gui_stage(event):
                    self.mark_gui_activity()
            self.changed.notify_all()

    @contextmanager
    def listen(self, after, *, keep_alive=True):
        with self.changed:
            if not self.sequence - len(self.lines) <= after <= self.sequence:
                raise SessionOperationError(409, "replay_unavailable",
                                            "turn events are no longer available at this position")
            if keep_alive:
                self.listeners += 1
        try:
            yield self._read(after)
        finally:
            if keep_alive:
                with self.changed:
                    self.listeners -= 1
                    if not self.listeners:
                        self.detached_at = time.monotonic()

    def _read(self, after, watch_code=None):
        while True:
            with self.changed:
                if watch_code is not None and not self.can_watch(watch_code):
                    return
                idx = after - (self.sequence - len(self.lines))
                if idx < 0:
                    return
                if idx < len(self.lines):
                    line = self.lines[idx]
                    after += 1
                elif self.finished_at is not None:
                    return
                elif self.changed.wait(timeout=1):
                    continue
                else:
                    line = b"\n"
            yield line


class GuiShare:
    ttl = 15 * 60
    capacity = 8
    recent_limit = 12
    recent_bytes = 24 * 1024
    attachment_limit = MAX_UPLOAD_IMAGE
    activity_limit = 8
    activity_wait_ms = 15_000

    def __init__(self, sess, binding, title, now, recent=(), *, supports_approvals=False):
        self.alias = "oxg_" + secrets.token_hex(16)
        self.receipt = secrets.token_urlsafe(32)
        self.sid = sess.id
        self.binding = binding
        self.harness = sess.harness
        self.model = sess.model
        self.title = title or CAPABILITIES[sess.harness]["label"]
        self.expires = now + self.ttl
        self.recent = recent
        self.supports_approvals = supports_approvals

    @classmethod
    def recent_snapshot(cls, raw):
        if not isinstance(raw, list) or len(raw) > cls.recent_limit or len(raw) % 2:
            raise ValueError("invalid recent GUI messages")
        for index, row in enumerate(raw):
            if (not isinstance(row, dict) or set(row) != {"role", "text"}
                    or row["role"] != ("user" if index % 2 == 0 else "assistant")
                    or not isinstance(row["text"], str) or not row["text"].strip()):
                raise ValueError("invalid recent GUI message")
        encoded = json.dumps(raw, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
        if len(encoded) > cls.recent_bytes:
            raise ValueError("recent GUI messages exceed byte limit")
        return tuple((row["role"], row["text"]) for row in raw)

    def status(self, now):
        remaining = min(self.ttl, max(0, math.ceil(self.expires - now)))
        status = {"title": self.title, "expires_in": remaining}
        if self.recent:
            status["recent_message_count"] = len(self.recent)
        return status

    def public(self, after, now):
        return {"session_id": self.alias, **self.status(now),
                "harness": self.harness, "model": self.model, "receipt": self.receipt,
                "after": after, "supports_attachments": True, "supports_turn_replay": True,
                "supports_attachment_read": True, "supports_approvals": self.supports_approvals}

    @staticmethod
    def fingerprint(alias, after, text, attachment_id=None):
        identity = [after, text]
        if attachment_id is not None:
            identity.append(attachment_id)
        return alias + ":" + hashlib.sha256(json.dumps(identity, ensure_ascii=False).encode()).hexdigest()


class Bridge:
    max_gui_activity_requests = 16
    max_gui_activity_per_device = 4

    def __init__(self, args):
        self.children = HostChildren()
        self.opencode_server = OpencodeServer()
        self.closing = threading.Event()
        self.catalog_slots = threading.BoundedSemaphore(2)
        self.backend_diagnostic_slots = threading.BoundedSemaphore(2)
        self.native_handles = NativeWorkspaceHandles()
        self.args = args
        self.registry = Registry(Path(args.state_dir) / "sessions.json")
        self.started = time.time()
        self.token = load_token(args)
        self.device_pairing = DevicePairing(Path(args.state_dir), self.token)
        self.continuity = HostContinuity(Path(args.state_dir))
        self.allowed_roots = [Path(p).resolve() for p in args.allow_root]
        self.permission_lock = threading.Lock()
        self.pending_permissions = {}
        self.permission_receipts = {}
        self.replay_lock = threading.Lock()
        self.replays = {}
        self.continuations = Continuations(Path(args.state_dir))
        self.sync_submissions = threading.Lock()
        self.gui_share_lock = threading.Lock()
        self.gui_upload_slots = threading.BoundedSemaphore(2)
        self.gui_read_slots = threading.BoundedSemaphore(2)
        self.gui_sharing_enabled = False
        self.gui_shares = {}
        self.gui_activity_changed = threading.Condition()
        self.gui_activity_generation = 0
        self.gui_activity_waiters = set()

    def notify_gui_activity(self):
        with self.gui_activity_changed:
            self.gui_activity_generation += 1
            self.gui_activity_changed.notify_all()

    def set_gui_sharing(self, active):
        with self.gui_share_lock:
            self.gui_sharing_enabled = active
            if not active:
                self.gui_shares.clear()
        self.notify_gui_activity()

    def gui_share_binding(self, sess):
        if (sess is None or sess.terminal_sync is not False or sess.native_adopted
                or sess.turn_count <= 0 or not sess.native_ready or not isinstance(sess.native, str)
                or not NATIVE_ID_RE.fullmatch(sess.native) or not CAPABILITIES[sess.harness]["resume"]):
            return None
        try:
            if sess.cwd != self.check_cwd("") or sess.cwd != self.check_cwd(sess.cwd):
                return None
        except (OSError, ValueError):
            return None
        return (sess.native, sess.cwd, sess.harness, sess.model, sess.agent, sess.system,
                sess.permission_mode, sess.binary_override, sess.openclaw_key)

    def prune_gui_shares(self, now):
        for alias, share in list(self.gui_shares.items()):
            if share.expires <= now or self.registry.get(share.sid) is None:
                del self.gui_shares[alias]

    def gui_share_descriptor(self, share, now):
        with self.continuations.connection() as db:
            return share.public(self.continuations.head(db, share.sid), now)

    def publish_gui_share(self, sid, body):
        title = body.get("title", "")
        if (set(body) - {"title", "recent_messages"} or not isinstance(title, str) or len(title) > 120
                or WORKSPACE_CONTROL.search(title)):
            raise ValueError("invalid GUI conversation title")
        recent = GuiShare.recent_snapshot(body.get("recent_messages", []))
        with self.gui_share_lock:
            if not self.gui_sharing_enabled:
                raise SessionOperationError(409, "gui_sharing_inactive", "start sharing this project first")
            now = time.monotonic()
            self.prune_gui_shares(now)
            with self.session_operation(sid) as sess:
                binding = self.gui_share_binding(sess)
                if binding is None:
                    raise SessionOperationError(409, "gui_session_not_ready", "this GUI conversation cannot be shared")
                previous = next((share for share in self.gui_shares.values() if share.sid == sid), None)
                title = title.strip() or CAPABILITIES[sess.harness]["label"]
                if (previous is not None and previous.binding == binding and
                        previous.title == title and previous.recent == recent):
                    # Retries preserve the phone's conversation and original deadline.
                    return self.gui_share_descriptor(previous, now)
                if previous is None and len(self.gui_shares) >= GuiShare.capacity:
                    raise SessionOperationError(409, "gui_share_limit", "too many GUI conversations are shared")
                share = GuiShare(sess, binding, title, now, recent=recent,
                                 supports_approvals=self.supports_interactive_permissions(sess))
                descriptor = self.gui_share_descriptor(share, now)
                self.registry.restrict_gui_share(sess)
                if previous is not None:
                    del self.gui_shares[previous.alias]
                self.gui_shares[share.alias] = share
                self.notify_gui_activity()
                return descriptor

    def revoke_gui_share(self, sid):
        with self.gui_share_lock:
            for alias, share in list(self.gui_shares.items()):
                if share.sid == sid:
                    del self.gui_shares[alias]
        self.notify_gui_activity()

    def gui_share_status(self, sid, expected_native=None):
        with self.gui_share_lock:
            if not self.gui_sharing_enabled or self.closing.is_set():
                return None
            now = time.monotonic()
            self.prune_gui_shares(now)
            share = next((entry for entry in self.gui_shares.values() if entry.sid == sid), None)
            if share is None:
                return None
            sess = self.registry.get(sid)
            if self.gui_share_binding(sess) != share.binding or (
                    expected_native is not None and expected_native != sess.native):
                return None
            return share.status(now)

    def list_gui_shares(self):
        with self.gui_share_lock:
            now = time.monotonic()
            self.prune_gui_shares(now)
            result = []
            for share in reversed(self.gui_shares.values()):
                descriptor = self.gui_share_descriptor(share, now)
                if self.gui_share_binding(self.registry.get(share.sid)) == share.binding:
                    result.append(descriptor)
            return result

    def checked_gui_share(self, alias, receipt, *, device_token=None):
        if device_token is not None and not self.device_pairing.authorizes(device_token):
            raise SessionOperationError(401, "unauthorized", "device pairing was removed")
        if not isinstance(receipt, str) or not re.fullmatch(r"[A-Za-z0-9_-]{43}", receipt):
            raise ValueError("invalid GUI share receipt")
        self.prune_gui_shares(time.monotonic())
        share = self.gui_shares.get(alias)
        if share is not None and hmac.compare_digest(receipt, share.receipt):
            sess = self.registry.get(share.sid)
            if self.gui_share_binding(sess) == share.binding:
                return share, sess
        raise SessionOperationError(404, "gui_share_unavailable", "GUI share is no longer available")

    def gui_share_history(self, alias, body, *, device_token=None):
        after = body.get("after")
        if set(body) != {"receipt", "after"} or type(after) is not int or not 0 <= after < 10**12:
            raise ValueError("invalid GUI history request")
        with self.gui_share_lock:
            share, sess = self.checked_gui_share(alias, body["receipt"], device_token=device_token)
            page = self.continuations.page(sess, after, share=share)
            self.checked_gui_share(alias, body["receipt"], device_token=device_token)
            if after == 0 and share.recent:
                page["recent_messages"] = [{"role": role, "text": text} for role, text in share.recent]
            return page

    def gui_share_activity(self, alias, body, *, device_token, peer_closed):
        known, wait_ms = body.get("known"), body.get("wait_ms", 0)
        if ("receipt" not in body or set(body) - {"receipt", "known", "wait_ms"}
                or ("known" in body and (not isinstance(known, str) or not re.fullmatch(r"[0-9a-f]{64}", known)))
                or type(wait_ms) is not int or not 0 <= wait_ms <= GuiShare.activity_wait_ms):
            raise ValueError("invalid GUI activity request")
        device = self.device_pairing.token_digest(device_token)
        key = (device, alias)
        changed = self.gui_activity_changed
        waiting = False
        try:
            deadline = time.monotonic() + wait_ms / 1000
            while True:
                with changed:
                    generation = self.gui_activity_generation
                if self.closing.is_set() or peer_closed():
                    raise ClientDisconnected
                with self.gui_share_lock:
                    origin = self.device_pairing.gui_origin_digest(device_token)
                    share, _ = self.checked_gui_share(alias, body["receipt"])
                    turns = [self.gui_activity_row(share, row, origin) for row in self.continuations.gui_activity(share)]
                    encoded = json.dumps(turns, sort_keys=True, separators=(",", ":")).encode("ascii")
                    revision = hashlib.sha256(encoded).hexdigest()
                    remaining = deadline - time.monotonic()
                    if revision != known or remaining <= 0:
                        self.checked_gui_share(alias, body["receipt"], device_token=device_token)
                        return {"ok": True, "session_id": alias, "revision": revision, "turns": turns}
                # Recheck detached TCP peers, share expiry and CLI device revocations during the wait.
                with changed:
                    if not waiting:
                        waiters = self.gui_activity_waiters
                        if (key in waiters or len(waiters) >= self.max_gui_activity_requests
                                or sum(owner == device for owner, _ in waiters) >= self.max_gui_activity_per_device):
                            raise SessionOperationError(429, "gui_activity_busy",
                                                        "too many GUI activity requests are in progress")
                        waiters.add(key)
                        waiting = True
                    if generation == self.gui_activity_generation:
                        changed.wait(timeout=min(0.5, remaining))
        finally:
            if waiting:
                with changed:
                    self.gui_activity_waiters.remove(key)

    def gui_activity_row(self, share, row, origin):
        status = row["status"]
        updated = row["updated_at_ms"]
        can_approve = False
        approval_origin = None
        stage = None
        if status == "running":
            replay = self.replay(share.sid, row["turn_id"])
            if replay is None:
                status = "failed"
            else:
                with self.permission_lock, replay.changed:
                    updated = max(updated, replay.gui_updated_at_ms)
                    pending = self.pending_permissions.get((share.sid, replay.gui_approval_id))
                    if pending is not None:
                        updated = max(updated, pending.get("decided_at_ms", 0))
                    if replay.cancelled:
                        status = "stopping"
                    elif self.permission_pending(pending, time.monotonic()):
                        status = "waiting_for_approval"
                        approval_origin = replay.gui_approval_origin(pending["gui_scope"])
                        scope = replay.gui_approval_for(share.alias, origin)
                        can_approve = scope is not None and pending["gui_scope"] is scope
                    elif not replay.finishing:
                        stage = replay.gui_stage
        elif status == "overflow":
            status = "completed"
        elif status not in ("completed", "stopped"):
            status = "failed"
        return {"turn_id": row["turn_id"], "sequence": row["seq"], "status": status,
                "started_at_ms": row["started_at_ms"], "updated_at_ms": updated, "can_approve": can_approve,
                **({"stage": stage} if stage is not None else {}),
                **({"approval_origin": approval_origin} if approval_origin is not None else {})}

    def gui_share_replay(self, alias, body, *, device_token):
        turn_id = body.get("turn_id")
        if set(body) != {"receipt", "turn_id"} or not isinstance(turn_id, str) or not re.fullmatch(r"[a-f0-9]{32}", turn_id):
            raise ValueError("invalid GUI replay request")
        with self.gui_share_lock:
            share, _ = self.checked_gui_share(alias, body["receipt"], device_token=device_token)
            fingerprint = self.continuations.existing(share.sid, turn_id)
            if fingerprint is None or not fingerprint.startswith(alias + ":"):
                raise SessionOperationError(404, "gui_turn_unavailable", "turn is outside this GUI share")
            replay = self.replay(share.sid, turn_id)
            if replay is None:
                raise SessionOperationError(410, "turn_already_received", "Host already received this turn")
            return replay

    def gui_replay_pending_approval_origin(self, sid, replay, approval_id):
        with self.permission_lock, replay.changed:
            if self.closing.is_set() or replay.cancelled or replay.gui_approval_id != approval_id:
                return None
            pending = self.pending_permissions.get((sid, approval_id))
            if self.permission_pending(pending, time.monotonic()):
                return replay.gui_approval_origin(pending["gui_scope"])
            return None

    def decide_gui_permission(self, alias, body, *, device_token):
        turn_id, approval_id, choice = (body.get(key) for key in ("turn_id", "approval_id", "decision"))
        if (set(body) != {"receipt", "turn_id", "approval_id", "decision"}
                or not all(isinstance(value, str) and re.fullmatch(r"[a-f0-9]{32}", value)
                           for value in (turn_id, approval_id))
                or choice not in ("allow_once", "reject")):
            raise ValueError("invalid GUI permission decision")
        with self.gui_share_lock:
            origin = self.device_pairing.gui_origin_digest(device_token)
            share, sess = self.checked_gui_share(alias, body["receipt"])
            replay = self.replay(share.sid, turn_id)
            scope = replay.gui_approval_for(alias, origin) if replay else None
            if scope is None:
                raise SessionOperationError(404, "gui_permission_unavailable", "GUI approval is unavailable")
            if (self.closing.is_set() or replay.cancelled
                    or not self.decide_permission(sess, approval_id, choice, gui_scope=scope)):
                raise SessionOperationError(409, "gui_permission_unavailable", "GUI approval is no longer pending")
            return {"ok": True}

    def gui_permission_current(self, sid, scope):
        with self.gui_share_lock:
            share = self.gui_shares.get(scope.alias)
            if share is None or share.sid != sid:
                return False
            try:
                self.checked_gui_share(scope.alias, share.receipt)
            except SessionOperationError:
                return False
            return self.device_pairing.authorizes_gui_origin(scope.device_digest)

    @contextmanager
    def gui_share_attachment(self, alias, body, *, device_token):
        turn_id, key = body.get("turn_id"), body.get("attachment_id")
        if (set(body) != {"receipt", "turn_id", "attachment_id"}
                or not isinstance(turn_id, str) or not re.fullmatch(r"[a-f0-9]{32}", turn_id)
                or not isinstance(key, str) or not re.fullmatch(r"[a-f0-9]{64}", key)):
            raise ValueError("invalid GUI attachment request")
        receipt = body["receipt"]
        unavailable = SessionOperationError(404, "gui_attachment_unavailable", "attachment is outside this share or unavailable")
        with self.gui_share_lock:
            share, sess = self.checked_gui_share(alias, receipt, device_token=device_token)
            with self.continuations.connection() as db:
                row = db.execute("""SELECT seq, turn_id, user_text, request_hash FROM turns
                                    WHERE sid=? AND turn_id=? AND status='completed' AND request_hash GLOB ?""",
                                 (sess.id, turn_id, alias + ":*")).fetchone() if db is not None else None
                asset = self.continuations.attachment_receipt(sess, dict(row), True) if row is not None else None
            if asset is None or asset["id"] != key or "file" not in asset:
                raise unavailable
            path = Path(sess.cwd) / asset["file"]
        if not self.gui_read_slots.acquire(blocking=False):
            raise SessionOperationError(503, "gui_attachment_busy", "Host is preparing other attachments")
        try:
            size, checksum = asset["bytes"], asset["sha256"]
            if (type(size) is not int or not 0 < size <= GuiShare.attachment_limit or
                    not isinstance(checksum, str) or not re.fullmatch(r"[a-f0-9]{64}", checksum)):
                raise unavailable
            with ExitStack() as files:
                try:
                    snapshot = files.enter_context(tempfile.TemporaryFile(dir=self.args.state_dir))
                    self.copy_gui_attachment(path, size, checksum, snapshot)
                    snapshot.seek(0)
                except OSError:
                    raise SessionOperationError(507, "gui_attachment_preview_storage", "Host could not prepare the preview") from None
                with self.gui_share_lock:
                    self.checked_gui_share(alias, receipt, device_token=device_token)
                yield asset, snapshot
        finally:
            self.gui_read_slots.release()

    @staticmethod
    def copy_gui_attachment(path, size, checksum, snapshot):
        changed = SessionOperationError(409, "gui_attachment_changed", "attachment no longer matches this turn")
        try:
            if path.resolve(strict=True) != path or not path.is_file():
                raise changed
            flags = os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_NONBLOCK", 0) | getattr(os, "O_BINARY", 0)
            with os.fdopen(os.open(path, flags), "rb") as source:
                info = os.fstat(source.fileno())
                if not stat.S_ISREG(info.st_mode) or info.st_size != size or path.resolve(strict=True) != path:
                    raise changed
                digest = hashlib.sha256()
                remaining = size
                while remaining:
                    part = source.read(min(65536, remaining))
                    if not part:
                        raise changed
                    remaining -= len(part)
                    digest.update(part)
                    try:
                        snapshot.write(part)
                    except OSError:
                        raise SessionOperationError(507, "gui_attachment_preview_storage", "Host could not prepare the preview") from None
                if source.read(1) or digest.hexdigest() != checksum:
                    raise changed
        except (OSError, RuntimeError):
            raise SessionOperationError(404, "gui_attachment_unavailable", "attachment is unavailable") from None

    def start_gui_continuation(self, alias, body, *, chunks=None, attachment_bytes=0, device_token=None):
        receipt, text, turn_id, after = (body.get(field) for field in ("receipt", "text", "turn_id", "after"))
        interactive = body.get("interactive_permissions", False)
        fields = {"receipt", "text", "turn_id", "after"}
        if chunks is not None:
            fields.add("attachment")
        if (set(body) - {"interactive_permissions"} != fields or type(interactive) is not bool
                or not isinstance(text, str) or not text.strip()
                or not isinstance(turn_id, str) or not re.fullmatch(r"[a-f0-9]{32}", turn_id)
                or type(after) is not int or not 0 <= after < 10**12):
            raise ValueError("invalid GUI continuation")
        if self.continuations.wire_size(text) > self.continuations.text_limit:
            raise SessionOperationError(413, "continuation_too_large", "GUI input exceeds the handoff limit")
        turn = {"text": text}
        attachment_id = None
        if chunks is not None:
            attachment = self.gui_attachment_manifest(alias, turn_id, body["attachment"], attachment_bytes)
            attachment_id = attachment["id"]
            turn["attachments"] = [{"id": attachment_id}]
        fingerprint = GuiShare.fingerprint(alias, after, text, attachment_id)
        with self.gui_share_lock:
            share, _ = self.checked_gui_share(alias, receipt, device_token=device_token)
            if interactive:
                if not share.supports_approvals:
                    raise SessionOperationError(409, "gui_approvals_unsupported", "this GUI share does not support approvals")
                if device_token is None:
                    raise SessionOperationError(401, "unauthorized", "use the paired device credential")
                turn["interactive_permissions"] = True
            if chunks is None:
                gui_scope = (GuiApprovalScope(alias, turn_id, self.device_pairing.gui_origin_digest(device_token))
                             if interactive else None)
                return self.submit_continuation(share.sid, turn, turn_id, after, fingerprint,
                                                gui_share=share, gui_scope=gui_scope)
        if not self.gui_upload_slots.acquire(blocking=False):
            raise SessionOperationError(503, "gui_attachment_busy", "Host is receiving other attachments")
        try:
            # 阶段一只写 Host 私有暂存。分享与游标仍有效时才把文件交给原会话。
            with tempfile.TemporaryFile(dir=self.args.state_dir) as staged:
                checksum = hashlib.sha256()
                for chunk in chunks:
                    staged.write(chunk)
                    checksum.update(chunk)
                if staged.tell() != attachment_bytes or checksum.hexdigest() != attachment["sha256"]:
                    raise SessionOperationError(400, "gui_attachment_invalid", "attachment bytes did not match the manifest")
                staged.seek(0)
                with self.gui_share_lock:
                    share, _ = self.checked_gui_share(alias, receipt, device_token=device_token)
                    gui_scope = (GuiApprovalScope(alias, turn_id, self.device_pairing.gui_origin_digest(device_token))
                                 if interactive else None)
                    return self.submit_continuation(share.sid, turn, turn_id, after, fingerprint, gui_share=share,
                                                    gui_attachment=(attachment, staged), gui_scope=gui_scope)
        finally:
            self.gui_upload_slots.release()

    def gui_attachment_manifest(self, alias, turn_id, raw, size):
        invalid = SessionOperationError(400, "gui_attachment_invalid", "invalid GUI attachment manifest")
        if not isinstance(raw, dict) or set(raw) != {"id", "name", "kind", "mime", "sha256", "source", "bytes"}:
            raise invalid
        name, kind, mime, digest, source, key = (raw[k] for k in ("name", "kind", "mime", "sha256", "source", "id"))
        if (type(raw["bytes"]) is not int or raw["bytes"] != size or size <= 0
                or not all(isinstance(v, str) for v in (name, kind, mime, digest, source, key))
                or kind not in ("image", "file") or not re.fullmatch(r"[ -~]{1,120}", mime)
                or not re.fullmatch(r"[a-f0-9]{64}", digest) or not re.fullmatch(r"[a-f0-9]{64}", key)
                or name in ("", ".", "..") or WORKSPACE_CONTROL.search(name) or "/" in name or "\\" in name
                or len(name.encode()) > 4096):
            raise invalid
        if source != hashlib.sha256((alias + "\0" + turn_id).encode()).hexdigest():
            raise invalid
        if not hmac.compare_digest(key, self.upload_id(digest, mime, kind, name, source)):
            raise invalid
        return raw

    def start_continuation(self, sid, body):
        if self.registry.get(sid) is None:
            raise SessionOperationError(404, "session_not_found", "session not found")
        text, turn_id, after = body.get("text"), body.get("turn_id"), body.get("after")
        if (not isinstance(text, str) or not text.strip() or not isinstance(turn_id, str)
                or not re.fullmatch(r"[a-f0-9]{32}", turn_id) or type(after) is not int or not 0 <= after < 10**12
                or type(body.get("live_view", False)) is not bool
                or set(body) - {"text", "turn_id", "after", "attachments", "interactive_permissions", "resume_event_stream", "live_view"}):
            raise ValueError("invalid terminal submission")
        attachments = body.get("attachments", [])
        if (not isinstance(attachments, list) or len(attachments) > MAX_UPLOAD_COUNT or
                any(not isinstance(item, dict) or set(item) != {"id"} or not isinstance(item["id"], str)
                    or not re.fullmatch(r"[0-9a-f]{64}", item["id"]) for item in attachments)):
            raise ValueError("invalid terminal attachment references")
        if self.continuations.wire_size(text) > self.continuations.text_limit:
            raise SessionOperationError(413, "continuation_too_large", "terminal input exceeds the handoff limit")
        fingerprint = hashlib.sha256(json.dumps(body, sort_keys=True, ensure_ascii=False).encode()).hexdigest()
        return self.submit_continuation(sid, body, turn_id, after, fingerprint)

    def submit_continuation(self, sid, body, turn_id, after, fingerprint, *, gui_share=None,
                            gui_attachment=None, gui_scope=None):
        with self.sync_submissions:
            existing = self.continuations.existing(sid, turn_id)
            if existing is not None:
                if existing != fingerprint:
                    raise SessionOperationError(409, "continuation_conflict", "this submission ID has different input")
                replay = self.replay(sid, turn_id)
                if replay is None:
                    raise SessionOperationError(410, "turn_already_received", "Host already received this turn")
                return replay
            return self.start_replay(sid, body, (turn_id, after, fingerprint), gui_share=gui_share,
                                     gui_attachment=gui_attachment, gui_scope=gui_scope)

    def start_gui_owner_turn(self, sid, body, *, request_id):
        with self.gui_share_lock:
            self.prune_gui_shares(time.monotonic())
            share = next((entry for entry in self.gui_shares.values() if entry.sid == sid), None)
            if share is None or self.gui_share_binding(self.registry.get(sid)) != share.binding:
                return None
            return self.start_replay(sid, body, gui_share=share, gui_owner=True, request_id=request_id)

    def start_replay(self, sid, body, sync=None, *, gui_share=None, gui_attachment=None,
                     gui_scope=None, request_id=None, gui_owner=False, terminal_origin=None):
        operation = self.session_operation(sid)
        sess = operation.__enter__()
        try:
            expected_native = None
            if gui_share is not None:
                if gui_share.expires <= time.monotonic() or self.gui_share_binding(sess) != gui_share.binding:
                    raise SessionOperationError(404, "gui_share_unavailable", "GUI share is no longer available")
                if not gui_owner:
                    expected_native = sess.native
            self.verify_terminal_receiver(sess, body)
            with self.replay_lock:
                if self.closing.is_set():
                    raise SessionOperationError(503, "host_stopping", "Host is stopping")
                now = time.monotonic()
                for key, value in list(self.replays.items()):
                    if value.finished_at is not None and now - value.finished_at > value.retention:
                        self.replays.pop(key).revoke_watch()
                if request_id is not None and any(
                        owner == sid and turn.request_id == request_id
                        for (owner, _), turn in self.replays.items()):
                    raise SessionOperationError(409, "turn_request_conflict", "turn request ID already in use")
                discard = None
                if len(self.replays) >= 24:
                    finished = [key for key, turn in self.replays.items()
                                if turn.finished_at is not None]
                    if not finished:
                        raise SessionOperationError(503, "bridge_busy",
                                                    "too many active turns")
                    discard = finished[0]
                replay = TurnReplay(keep_running=gui_share is not None and not gui_owner,
                                    gui_approval=gui_scope, request_id=request_id, gui_owner=gui_owner,
                                    gui_activity_changed=self.notify_gui_activity if gui_share else None)
                owner_text_overflow = False
                received_terminal_turn = terminal_origin is not None and sess.terminal_sync is True
                if gui_owner or received_terminal_turn:
                    text = clip(body["text"], MAX_TEXT)
                    owner_text_overflow = self.continuations.wire_size(text) > self.continuations.text_limit
                    origin = gui_share.alias + ":owner" if gui_owner else terminal_origin
                    self.continuations.reserve(sid, None, replay.id, origin,
                                               "" if owner_text_overflow else text, request_replay=replay)
                elif sync is not None:
                    turn_id, after, fingerprint = sync
                    if (sid, turn_id) in self.replays:
                        raise SessionOperationError(409, "continuation_conflict", "turn ID already in use")
                    if gui_attachment is not None:
                        with self.continuations.connection() as db:
                            if self.continuations.head(db, sid) != after:
                                raise SessionOperationError(409, "continuation_changed", "continuation history changed; review the session")
                        manifest, staged = gui_attachment
                        try:
                            self.upload(sess, manifest["id"], staged, manifest["bytes"], manifest["sha256"],
                                        manifest["name"], manifest["mime"], manifest["kind"], manifest["source"])
                        except (OSError, ValueError):
                            raise SessionOperationError(409, "gui_attachment_storage", "Host could not store the attachment") from None
                    self.continuations.reserve(sid, after, turn_id, fingerprint, body["text"])
                    replay.id = turn_id
                    replay.link_live_view = body.get("live_view", False)
                elif request_id is not None:
                    self.continuations.reserve_request(sid, replay)
                if discard is not None:
                    self.replays.pop(discard).revoke_watch()
                key = (sid, replay.id)
                self.replays[key] = replay
                stored_turn = sync is not None or gui_owner or received_terminal_turn
                worker = threading.Thread(target=copy_context().run,
                                          args=(self._run_replay, operation, sess, body, replay, stored_turn,
                                                expected_native, gui_share if gui_owner else None, owner_text_overflow),
                                          daemon=True)
                try:
                    worker.start()
                except Exception:
                    del self.replays[key]
                    if stored_turn:
                        self.continuations.finish(sid, replay.id, "failed")
                    if request_id is not None:
                        self.finish_request_replay(sid, replay)
                    raise
                finally:
                    if gui_share is not None:
                        self.notify_gui_activity()
        except BaseException:
            operation.__exit__(*sys.exc_info())
            raise
        return replay

    def replay(self, sid, turn_id, *, by_request=False, read_store=False, include_events=True):
        ident = turn_id
        with self.replay_lock:
            if self.registry.get(sid) is None:
                return None
            if by_request:
                turn_id = next((key for (owner, key), turn in self.replays.items()
                                if owner == sid and turn.request_id == turn_id), None)
            result = self.replays.get((sid, turn_id))
            if (result is not None and result.finished_at is not None and
                    time.monotonic() - result.finished_at > result.retention):
                self.replays.pop((sid, turn_id)).revoke_watch()
                result = None
            if result is None and read_store:
                return self.continuations.request_replay(sid, ident, by_request=by_request,
                                                         include_events=include_events)
            return result

    def continuation_page(self, sess, after, *, local_attachments=False, terminal_origin=None):
        page = self.continuations.page(sess, after, local_attachments=local_attachments,
                                       terminal_origin=terminal_origin)
        page["supports_live_view"] = True
        for row in page["continuations"]:
            if row["status"] != "running":
                continue
            replay = self.replay(sess.id, row["turn_id"])
            if replay is not None and replay.link_live_view:
                with replay.changed:
                    if replay.watch_code and replay.can_watch(replay.watch_code):
                        row["live_view"] = replay.watch_code
        return page

    def issue_watch(self, sid, turn_id):
        replay = self.replay(sid, turn_id)
        if replay is None:
            raise SessionOperationError(404, "turn_not_found", "turn is no longer available")
        with self.replay_lock, replay.changed:
            if self.replays.get((sid, turn_id)) is not replay or self.registry.get(sid) is None:
                raise SessionOperationError(404, "turn_not_found", "turn is no longer available")
            now = time.monotonic()
            if not replay.watch_code or now >= replay.watch_expires:
                used = {value.watch_code for value in self.replays.values()}
                while True:
                    code = base64.b32encode(os.urandom(8)).decode("ascii")[:12]
                    if code not in used:
                        break
                replay.watch_code = code
                replay.watch_expires = now + 600
            expiry = replay.watch_expires
            if replay.finished_at is not None:
                expiry = min(expiry, replay.finished_at + replay.retention)
            return {"code": replay.watch_code, "expires_in": max(0, math.ceil(expiry - now))}

    def find_watch(self, code, *, shared=False):
        with self.replay_lock:
            for (sid, _), replay in self.replays.items():
                if replay.watch_code == code:
                    sess = self.registry.get(sid)
                    if sess is not None:
                        if shared:
                            self.check_shared_session(sess)
                        return replay
        raise SessionOperationError(404, "watch_unavailable", "viewing code is no longer active")

    def _run_replay(self, operation, sess, body, replay, sync=False, expected_native=None,
                    owner_share=None, owner_text_overflow=False):
        terminal = {"type": "error", "session_id": sess.id,
                    "message": "turn ended before reporting a result"}
        terminal_native = sess.native if "terminal_receipt" in body and replay.request_id else None
        has_result = False
        reported_failure = False
        text_buffer = bytearray()
        activity = {}
        text_overflow = False
        interrupted = False
        try:
            options = {"expected_native": expected_native} if expected_native is not None else {}
            if replay.gui_approval is not None:
                options["gui_scope"] = replay.gui_approval
            with closing(self.run_turn(sess, body, on_idle=replay.check_running, **options)) as events:
                for event in events:
                    if owner_share is not None and sess.native != owner_share.binding[0]:
                        with self.gui_share_lock:
                            self.gui_shares.pop(owner_share.alias, None)
                        self.notify_gui_activity()
                        owner_share = None
                    finishing = event["type"] in ("done", "error")
                    replay.check_running(finishing=finishing)
                    if finishing:
                        terminal = event
                        reported_failure = event["type"] == "error"
                        break
                    if event["type"] not in ("status", "session", "thinking"):
                        has_result = True
                    if (sync and not text_overflow and event["type"] in ("text", "delta")
                            and isinstance(event.get("text"), str)):
                        chunk = event["text"].encode()
                        if len(text_buffer) + len(chunk) <= self.continuations.text_limit:
                            text_buffer.extend(chunk)
                        else:
                            text_overflow = True
                            text_buffer.clear()
                    if replay.gui_approval is not None and event["type"] == "permission_request":
                        with self.permission_lock:
                            pending = self.pending_permissions.get((sess.id, event["approval_id"]))
                            if pending is None or pending["gui_scope"] is not replay.gui_approval:
                                continue
                            replay.publish(event)
                            pending["published"] = True
                    else:
                        replay.publish(event)
                    if sync:
                        record_continuation_activity(activity, event)
        except ClientDisconnected:
            terminal["message"] = "turn stopped"
            interrupted = True
        except Exception as exc:
            terminal["message"] = f"{type(exc).__name__}: {exc}"
            reported_failure = False
        finally:
            with replay.changed:
                replay.finishing = True
                stopped = replay.cancelled
            if stopped:
                terminal = {"type": "error", "session_id": sess.id, "message": "turn stopped"}
            elif (reported_failure and not interrupted and not has_result and terminal_native
                  and sess.native == terminal_native):
                terminal = {**terminal, "terminal_retry": True}
            if sync:
                if terminal["type"] == "done":
                    answer = terminal.get("text") or text_buffer.decode()
                    status = "overflow" if owner_text_overflow or not answer and text_overflow else "completed"
                    if owner_text_overflow:
                        answer = ""
                    partial_text = ""
                else:
                    status = "stopped" if stopped else "interrupted" if interrupted else "failed"
                    answer = ""
                    partial_text = (
                        ""
                        if owner_text_overflow or text_overflow
                        else text_buffer.decode("utf-8", errors="replace")
                    )
                try:
                    self.continuations.finish(sess.id, replay.id, status, answer,
                                              last_activity_ms=replay.gui_updated_at_ms,
                                              activity=list(activity.values()),
                                              partial_text=partial_text)
                except SessionOperationError:
                    if replay.gui_owner:
                        log("Host could not save the published GUI turn")
                    else:
                        terminal = {"type": "error", "session_id": sess.id, "message": "Host could not save the terminal handoff"}
                if replay.gui_activity_changed is not None:
                    replay.gui_activity_changed()
            with replay.changed:
                try:
                    replay.publish(terminal)
                    if replay.request_id is not None:
                        self.finish_request_replay(sess.id, replay)
                    replay.finished_at = time.monotonic()
                    replay.changed.notify_all()
                finally:
                    operation.__exit__(None, None, None)

    def finish_request_replay(self, sid, replay):
        try:
            self.continuations.finish_request(sid, replay)
        except SessionOperationError:
            log("Host could not save the turn replay")

    @contextmanager
    def session_operation(self, sid):
        session = self.registry.get(sid)
        missing = SessionOperationError(404, "session_not_found", "session not found")
        if session is None:
            raise missing
        if not session.lock.acquire(blocking=False):
            raise SessionOperationError(409, "session_busy", "session already has an active operation")
        try:
            if self.registry.get(sid) is not session:
                raise missing
            yield session
        finally:
            session.lock.release()

    def request_permission(self, sess, on_idle, title, detail, turn_deadline, *, gui_scope=None):
        if not title or detail is None or detail == "":
            return False
        detail = detail if isinstance(detail, str) else json.dumps(detail, ensure_ascii=False)
        if not detail.strip() or len(detail.encode()) > 12000:
            return False
        if gui_scope is not None and not self.gui_permission_current(sess.id, gui_scope):
            return False
        approval_id = uuid.uuid4().hex
        key = (sess.id, approval_id)
        deadline = min(time.monotonic() + 120, turn_deadline - 0.2)
        if deadline <= time.monotonic():
            return False
        decision = {"value": None, "event": threading.Event(), "deadline": deadline,
                    "gui_scope": gui_scope, "published": gui_scope is None}
        with self.permission_lock:
            if self.closing.is_set():
                raise ClientDisconnected
            self.pending_permissions[key] = decision
        try:
            yield {"type": "permission_request", "approval_id": approval_id,
                   "title": clip(title, 240), "detail": detail}
            while (remaining := deadline - time.monotonic()) > 0:
                answered = decision["event"].wait(timeout=min(0.5, remaining))
                if gui_scope is not None and not self.gui_permission_current(sess.id, gui_scope):
                    break
                if answered:
                    if self.closing.is_set():
                        raise ClientDisconnected
                    yield {"type": "permission_answered", "approval_id": approval_id,
                           "allowed": decision["value"]}
                    return decision["value"]
                if on_idle:
                    on_idle()
            yield {"type": "permission_expired", "approval_id": approval_id}
            return False
        finally:
            with self.permission_lock:
                self.pending_permissions.pop(key, None)

    @staticmethod
    def permission_pending(pending, now):
        return (pending is not None and pending["published"] and pending["value"] is None
                and pending["deadline"] > now)

    def decide_permission(self, sess, approval_id, choice, *, gui_scope=None):
        key = (sess.id, approval_id)
        allowed = choice == "allow_once"
        with self.permission_lock:
            now = time.monotonic()
            while self.permission_receipts:
                oldest = next(iter(self.permission_receipts))
                if self.permission_receipts[oldest][1] > now:
                    break
                del self.permission_receipts[oldest]
            previous = self.permission_receipts.get(key)
            if previous is not None:
                return previous[2] is gui_scope and previous[0] == allowed
            pending = self.pending_permissions.get(key)
            if not self.permission_pending(pending, now) or pending["gui_scope"] is not gui_scope:
                return False
            if len(self.permission_receipts) >= 256:
                del self.permission_receipts[next(iter(self.permission_receipts))]
            self.permission_receipts[key] = (allowed, now + 120, gui_scope)
            pending["value"] = allowed
            pending["decided_at_ms"] = time.time_ns() // 1_000_000
            pending["event"].set()
            self.notify_gui_activity()
            return True

    def check_cwd(self, value: str) -> str:
        path = Path(value or self.args.workdir).expanduser()
        try:
            path = path.resolve()
        except Exception:
            raise ValueError("invalid working directory")
        if not path.is_dir():
            raise ValueError(f"working directory does not exist: {path}")
        for root in self.allowed_roots:
            try:
                path.relative_to(root)
                return str(path)
            except ValueError:
                continue
        raise ValueError(f"working directory is outside allowed roots: {path}")

    def check_shared_session(self, sess):
        try:
            if self.check_cwd(sess.cwd) == sess.cwd:
                return
        except (OSError, ValueError):
            pass
        raise SessionOperationError(403, "workspace_denied", "working directory is no longer allowed")

    def configured_workspaces(self):
        home = Path.home().resolve()
        seen = {home}
        paths = []
        for value in self.args.workspace_choices:
            # Keep spaces, Unicode and native path separators when presenting a configured path.
            if not value or WORKSPACE_CONTROL.search(value):
                continue
            try:
                resolved = Path(self.check_cwd(value))
            except (OSError, ValueError, RuntimeError):
                continue
            if resolved in seen or WORKSPACE_CONTROL.search(str(resolved)):
                continue
            seen.add(resolved)
            paths.append(value if os.path.isabs(value) else str(resolved))
        return paths

    def native_workspace(self, value):
        if not isinstance(value, str) or len(value) > 4096 or (value and not os.path.isabs(value)):
            raise SessionOperationError(400, "native_workspace_invalid", "use an absolute working directory")
        try:
            return self.check_cwd(value)
        except (OSError, ValueError, RuntimeError):
            raise SessionOperationError(403, "native_workspace_denied", "working directory is unavailable or outside allowed roots")

    @contextmanager
    def native_preview_operation(self, session):
        if session is None:
            yield
            return
        try:
            with self.session_operation(session.id):
                yield
        except SessionOperationError as exc:
            if exc.code == "session_busy":
                raise SessionOperationError(409, "native_busy", "the Host conversation is running")
            if exc.code == "session_not_found":
                raise SessionOperationError(409, "native_selection_changed", "the Host conversation was removed")
            raise

    @contextmanager
    def native_workspace_connection(self, command, backend, cwd):
        if backend == "claude":
            sdk = claude_history_sdk()
            if sdk is None:
                yield None, {"state": "sdk_required", "list": False, "load": False, "adopt": False}
            else:
                yield ClaudeWorkspaceHistory(cwd, sdk), {
                    "state": "available", "list": True, "load": True,
                    "adopt": claude_can_adopt(command[0], cwd),
                }
            return
        if backend == "pi":
            yield PiWorkspaceHistory(cwd), {
                "state": "available", "list": True, "load": True, "adopt": pi_can_adopt(command, cwd),
            }
            return
        if backend == "codex":
            capability = codex_workspace_capabilities(command)
            if capability["state"] != "available":
                yield None, capability
                return
            connection = CodexConnection(command, cwd, 25)
        else:
            connection = AcpConnection(command, backend, cwd, 25)
        with closing(connection):
            connection.frame_limit = 8 * 1024 * 1024
            if backend == "codex":
                connection.initialize()
            else:
                hello = connection.call("initialize", {"protocolVersion": 1, "clientCapabilities": {}})
                capability = scoped_acp_capabilities(connection, backend, cwd, hello)
            yield connection, capability

    def native_workspace_request(self, backend, action, body, *, device=False):
        fields = {"capabilities": (), "list": ("cursor",), "preview": ("selection",),
                  "adopt": ("selection", "receipt")}
        if set(body) - {"cwd", *fields[action]} or any(
                not isinstance(body.get(field, ""), str) for field in fields[action]):
            raise SessionOperationError(400, "native_request_invalid", "invalid native session request")
        cwd = self.native_workspace(body.get("cwd", ""))
        public = {"ok": True, "backend": backend, "cwd": cwd}
        state = "unsupported"
        command = None
        if backend in ("agy", "claude", "codex", "opencode", "pi") or backend in NATIVE_READ_ONLY:
            command = find_cli_command(backend)
            state = "not_installed"
        if not command:
            if action == "capabilities":
                return {**public, "state": state, "list": False, "load": False}
            raise SessionOperationError(409, "native_" + state, "workspace-scoped native history is unavailable")
        if backend in NATIVE_READ_ONLY and action == "adopt":
            raise SessionOperationError(409, "native_read_only", "this workspace history is read-only")
        selection = None
        if action in ("preview", "adopt"):
            selection = self.native_handles.get(body.get("selection"), "selection", backend, cwd)
        receipt = body.get("receipt", "")
        if action == "adopt" and not re.fullmatch(r"[a-f0-9]{64}", receipt):
            raise SessionOperationError(400, "native_request_invalid", "a valid preview receipt is required")
        if not self.catalog_slots.acquire(blocking=False):
            raise SessionOperationError(429, "native_busy", "native history lookup is busy")
        capabilities = {"list": False, "load": False}
        try:
            with self.native_workspace_connection(command, backend, cwd) as (connection, capabilities):
                if action == "capabilities":
                    if capabilities["state"] == "available":
                        native_list_page(connection, backend, cwd, "")
                    return {**public, **capabilities}
                require_workspace_capability(capabilities)
                if action == "list":
                    hidden = self.registry.private_gui_native_ids(backend, cwd) if device else ()
                    page = self.native_handles.list_sessions(connection, backend, cwd, body.get("cursor"), hidden=hidden)
                    return {**public, **page}
                read_only = backend in NATIVE_READ_ONLY or capabilities.get("adopt") is False
                if action == "adopt" and read_only:
                    raise SessionOperationError(409, "native_read_only", "this workspace history is read-only")
                cursor, native = selection
                if device and native in self.registry.private_gui_native_ids(backend, cwd):
                    raise SessionOperationError(404, "session_not_found", "session not found")
                rows, _ = native_list_page(connection, backend, cwd, cursor)
                row = rows.get(native)
                if row is None:
                    raise SessionOperationError(409, "native_selection_changed", "this session is no longer listed in this workspace")
                if read_only:
                    preview = grok_history(connection, cwd, row) if backend == "grok" else connection.preview(row)
                    return {"ok": True, **preview, "adopt": False}
                try:
                    existing = self.registry.native_binding(backend, cwd, native)
                except SessionOperationError as exc:
                    if backend in ("claude", "pi") and action == "preview" and exc.code == "native_already_bound":
                        return {"ok": True, **connection.preview(row), "adopt": False}
                    raise
                with self.native_preview_operation(existing):
                    source = ""
                    source_identity = ""
                    if backend == "codex":
                        preview = codex_history(connection, cwd, row, adopting=action == "adopt")
                    elif backend == "claude":
                        path, stamp = connection.files[native]
                        source = str(path)
                        if existing is not None and existing.native_source != source:
                            raise SessionOperationError(409, "native_selection_changed", "the Claude transcript location changed")
                        preview = {"adopt": True, **connection.preview(row)}
                    elif backend == "pi":
                        path, info = connection.files[native]
                        source = str(path)
                        source_identity = pi_source_identity(info)
                        if existing is not None and (existing.native_source, existing.native_source_identity) != (source, source_identity):
                            raise SessionOperationError(409, "native_selection_changed", "the Pi transcript location changed")
                        preview = connection.preview(row, binding=True)
                    else:
                        preview = native_history(connection, backend, cwd, row)
                    if action == "preview":
                        return {"ok": True, **preview}
                    if preview.get("browse_only"):
                        raise SessionOperationError(422, "native_history_limit", "this conversation exceeds the adoption limit")
                    if preview.get("adopt") is False:
                        raise SessionOperationError(409, "native_read_only", "this workspace history is read-only")
                    if preview["receipt"] != receipt:
                        raise SessionOperationError(409, "native_preview_changed", "the conversation changed, preview it again")
                    if backend == "claude":
                        claude_require_idle(command[0], cwd, native)
                        if not path.exists() or native_file_stamp(path.lstat()) != stamp:
                            raise SessionOperationError(409, "native_preview_changed", "the conversation changed, preview it again")
                    if backend == "pi" and (not path.exists() or path.resolve() != path
                                            or native_file_stamp(path.lstat()) != native_file_stamp(info)):
                        raise SessionOperationError(409, "native_preview_changed", "the conversation changed, preview it again")
                    session = self.registry.adopt_native(backend, cwd, native, preview["model"],
                                                         source=source, source_identity=source_identity)
                    return {"ok": True, "session": self.session_info(session)}
        except SessionOperationError as exc:
            if action == "capabilities" and exc.code == "native_unverified_scope":
                return {**public, **capabilities, "state": "unverified_scope"}
            raise
        except AcpLoginRequired:
            if action == "capabilities":
                return {**public, **capabilities, "state": "login_required"}
            raise SessionOperationError(409, "native_login_required", "sign in with the CLI on the Host")
        except TimeoutError:
            raise SessionOperationError(504, "native_timeout", "native history lookup timed out")
        except RpcFrameLimit:
            raise SessionOperationError(422, "native_history_limit", "the CLI response exceeds the preview limit")
        except (OSError, EOFError, ValueError, KeyError, TypeError, AttributeError, RecursionError):
            raise SessionOperationError(502, "native_cli_error", "the CLI could not provide native session history")
        finally:
            self.catalog_slots.release()

    def health(self, selected: str | None = None, *, probe_startup: bool = True,
               probe_login: bool = False) -> dict:
        return {
            "ok": True, "bridge": "orionekox-harness-bridge",
            "version": BRIDGE_VERSION, "protocol": PROTOCOL_VERSION,
            "host_platform": {"win32": "windows", "linux": "linux", "android": "android"}.get(sys.platform, ""),
            "memory_context": 1,
            "started": self.started, "uptime_seconds": int(time.time() - self.started),
            "sessions": self.registry.count(),
            "harnesses": harness_status(self.args.enable_fake, selected, opencode_acp=self.args.opencode_acp,
                                        probe_startup=probe_startup, probe_login=probe_login),
            "uploads": {"version": 1, "max_image_bytes": MAX_UPLOAD_IMAGE,
                        "max_file_bytes": MAX_UPLOAD_FILE, "max_total_bytes": MAX_UPLOAD_TOTAL,
                        "scope": "session", "checksum": "sha256"},
            "bind": f"{self.args.host}:{self.args.port}",
        }

    def opencode_uses_acp(self, sess: Session) -> bool:
        return sess.harness == "opencode" and (
            sess.native_adopted or self.args.opencode_acp or sess.permission_mode == OPENCODE_APPROVAL_MODE
        )

    def supports_interactive_permissions(self, sess: Session) -> bool:
        if sess.harness == "opencode":
            return self.opencode_uses_acp(sess)
        return sess.harness == "codex" or sess.harness in ACP_COMMANDS

    def session_info(self, sess: Session) -> dict:
        info = sess.public()
        if sess.native_adopted:
            info["native_adopted"] = True
            try:
                self.check_shared_session(sess)
            except SessionOperationError:
                pass
            else:
                if sess.native_ready:
                    public_key = self.continuity.public_key()
                    if public_key:
                        info["continuity_public_key"] = public_key
        if sess.harness == "opencode":
            info["transport"] = "acp" if self.opencode_uses_acp(sess) else "run-session"
            if sess.native_adopted:
                info["interactivePermissions"] = True
        elif sess.harness == "kiro":
            info.update(transport=CAPABILITIES["kiro"]["transport"], interactivePermissions=True)
        elif sess.harness == "claude" and sess.native_adopted:
            info.update(transport="print-session", interactivePermissions=False)
        elif sess.harness == "pi" and sess.native_adopted:
            info.update(transport="pi-rpc", interactivePermissions=False)
        if sess.terminal_sync is not None:
            info["terminal_sync"] = sess.terminal_sync
        if sess.terminal_sync is True:
            capability = CAPABILITIES.get(sess.harness, {})
            transport = info.get("transport") or capability.get("transport", "")
            interactive = self.supports_interactive_permissions(sess)
            try:
                default_cwd = sess.cwd == self.check_cwd("")
            except ValueError:
                default_cwd = False
            try:
                allowed_cwd = self.check_cwd(sess.cwd) == sess.cwd
            except ValueError:
                allowed_cwd = False
            ready = bool(allowed_cwd and capability.get("resume") and sess.native_ready and NATIVE_ID_RE.fullmatch(sess.native))
            if ready:
                public_key = self.continuity.public_key()
                if public_key:
                    info["continuity_public_key"] = public_key
            settings = [sess.id, sess.native, sess.harness, sess.cwd, sess.model, sess.agent,
                        sess.permission_mode, not sess.system, default_cwd, transport, interactive, ready]
            if sess.provider_profile:
                settings.extend((sess.provider_profile, sess.provider_stamp))
            receipt = hashlib.sha256(json.dumps(settings, separators=(",", ":")).encode()).hexdigest()
            info["terminal_settings"] = {"ready": ready, "system_empty": not sess.system,
                                         "busy": sess.lock.locked(),
                                         "default_cwd": default_cwd, "transport": transport,
                                         "interactive_permissions": interactive, "receipt": receipt}
        return info

    def check_terminal_receipt(self, sess, receipt):
        settings = self.session_info(sess).get("terminal_settings", {})
        if not settings.get("ready") or not settings["system_empty"] or receipt != settings["receipt"]:
            raise SessionOperationError(409, "terminal_session_changed", "terminal session or settings changed")
        return settings

    def verify_terminal_receiver(self, sess, body):
        if sess.native_adopted:
            self.verify_native_turn(sess, body)
            if sess.harness == "claude":
                claude_adopted_source(sess, find_cli("claude"))
            elif sess.harness == "pi":
                pi_bound_stamp(sess)
        if "terminal_receipt" not in body:
            return
        settings = self.check_terminal_receipt(sess, body["terminal_receipt"])
        if ((body.get("interactive_permissions") is True) != settings["interactive_permissions"]
                or body.get("memory_context") or body.get("history_attachments")):
            raise SessionOperationError(409, "terminal_session_changed", "terminal session or settings changed")

    def verify_native_turn(self, sess, body):
        if (sess.harness not in ("agy", "claude", "codex", "opencode", "pi") or not sess.native_ready or not isinstance(sess.native, str)
                or not NATIVE_ID_RE.fullmatch(sess.native)):
            raise SessionOperationError(409, "native_selection_changed", "the Host binding has lost its native session")
        if self.native_workspace(sess.cwd) != sess.cwd:
            raise SessionOperationError(403, "native_workspace_denied", "working directory is no longer allowed")
        if body.get("memory_context") or body.get("history_attachments") or body.get("system"):
            raise SessionOperationError(409, "native_settings_changed", "this native conversation uses its original context")
        if sess.harness == "claude":
            if body.get("interactive_permissions") is True:
                raise SessionOperationError(409, "native_settings_changed", "Claude Code print mode uses the Host permission settings")
            if re.match(r"\s*/(?:clear|reset|new|resume|branch|fork|rewind)(?:\s|$)", str(body.get("text", ""))):
                raise SessionOperationError(409, "native_terminal_command", "run this Claude Code command in the terminal")
        if sess.harness == "pi":
            if body.get("interactive_permissions") is True:
                raise SessionOperationError(409, "native_settings_changed", "Pi uses the Host tool settings")
            if re.match(r"\s*/(?:new|resume|fork|clone|tree|reload|exit|quit)(?:\s|$)", str(body.get("text", ""))):
                raise SessionOperationError(409, "native_terminal_command", "run this Pi command in the terminal")

    def create_session(self, body: dict) -> Session:
        harness = str(body.get("harness") or "").strip()
        if harness not in HARNESSES:
            raise ValueError("harness must be one of: " + ", ".join(HARNESSES))
        if harness == "fake" and not self.args.enable_fake:
            raise ValueError("fake harness is disabled; start the bridge with --enable-fake")
        cwd = self.check_cwd(str(body.get("cwd") or ""))
        model = clip(body.get("model"), 200)
        agent = clip(body.get("agent"), 120)
        system = clip(body.get("system"), MAX_SYSTEM)
        permission = clip(body.get("permission_mode"), 40)
        profile = body.get("provider_profile", "")
        stamp = ""
        if profile:
            if not valid_provider_profile(profile) or profile == "official":
                raise ValueError("invalid Provider configuration name")
            if not getattr(self.args, "project_daemon", False):
                raise SessionOperationError(403, "profile_local_only", "桌面项目 Host 才能使用命名 Provider 配置。")
            path, stamp = read_provider_profile(harness, profile)
            if harness == "opencode":
                opencode_provider_env(cwd, path)
        elif profile != "":
            raise ValueError("invalid Provider configuration name")
        synced_terminal = body.get("terminal_sync") is True
        if synced_terminal and (system or (permission and not (
                harness == "opencode" and permission == OPENCODE_APPROVAL_MODE))):
            raise ValueError("terminal sync uses the original CLI settings")
        return self.registry.create(harness, cwd, model, agent, system, permission, synced_terminal,
                                    provider_profile=profile, provider_stamp=stamp)

    @staticmethod
    def upload_id(digest: str, mime: str, kind: str, name: str, source: str) -> str:
        return hashlib.sha256((digest + "\0" + mime + "\0" + kind + "\0" + name + "\0" + source).encode()).hexdigest()

    def upload_directory(self, sess: Session) -> Path:
        # Do not follow a pre-existing .ox-attachments/session symlink outside cwd.
        cwd = Path(self.check_cwd(sess.cwd))
        parent = cwd / ".ox-attachments"
        directory = parent / sess.id
        if not SESSION_ID_RE.fullmatch(sess.id):
            raise ValueError("invalid upload session")
        for path in (parent, directory):
            if path.is_symlink() or path.resolve() != path:
                raise ValueError("attachment directory must not be a symlink")
            path.mkdir(mode=0o700, exist_ok=True)
        return directory

    def uploaded(self, sess: Session, key: str) -> dict | None:
        if not re.fullmatch(r"[0-9a-f]{64}", key):
            raise ValueError("invalid attachment id")
        with self.registry.lock:
            raw = sess.uploads.get(key)
            record = dict(raw) if isinstance(raw, dict) else None
        if record is None:
            return None
        digest = str(record.get("sha256", ""))
        if not re.fullmatch(r"[0-9a-f]{64}", digest) or self.upload_id(digest, record.get("mime", ""), record.get("kind", ""), record.get("name", ""), record.get("source", "")) != key:
            raise ValueError("invalid attachment record")
        name = str(record.get("file", ""))
        if not re.fullmatch(re.escape(key) + r"(?:\.[a-z0-9]{1,12}|/input\.[a-z0-9]{1,12})", name):
            raise ValueError("invalid attachment filename")
        path = self.upload_directory(sess) / name
        if path.is_symlink() or path.parent.is_symlink() or not path.is_file() or path.resolve() != path:
            raise ValueError("attachment file missing or unsafe")
        checksum = hashlib.sha256()
        size = 0
        with path.open("rb") as source:
            for chunk in iter(lambda: source.read(65536), b""):
                size += len(chunk)
                if size > MAX_UPLOAD_FILE:
                    raise ValueError("attachment file exceeds limit")
                checksum.update(chunk)
        if size != record.get("bytes") or checksum.hexdigest() != digest:
            raise ValueError("attachment file changed")
        return dict(record, id=key, path=str(path))

    def upload(self, sess: Session, key: str, source, size: int, digest: str,
               name: str, mime: str, kind: str, message_source: str) -> dict:
        if kind not in ("image", "file") or not re.fullmatch(r"[0-9a-f]{64}", digest):
            raise ValueError("invalid attachment metadata")
        if not mime or len(mime) > 120 or any(ord(c) < 32 or ord(c) > 126 for c in mime):
            raise ValueError("invalid attachment MIME")
        if size <= 0 or size > (MAX_UPLOAD_IMAGE if kind == "image" else MAX_UPLOAD_FILE):
            raise ValueError("attachment size outside allowed limit")
        if not re.fullmatch(r"[0-9a-f]{64}", message_source):
            raise ValueError("invalid attachment source identity")
        if self.upload_id(digest, mime, kind, name, message_source) != key:
            raise ValueError("attachment id does not match metadata")
        if not name or len(name.encode("utf-8")) > 4096 or any(ord(c) < 32 for c in name):
            raise ValueError("invalid attachment name")
        extension = Path(name).suffix.lower().lstrip(".")
        if not re.fullmatch(r"[a-z0-9]{1,12}", extension):
            extension = "bin"
        with sess.upload_lock:
            directory = self.upload_directory(sess)
            target = directory / key
            temporary = directory / ("." + uuid.uuid4().hex + ".part")
            temporary.mkdir(mode=0o700)
            incoming = temporary / ("input." + extension)
            record = {"sha256": digest, "bytes": size, "name": name,
                      "mime": mime, "kind": kind, "file": key + "/" + incoming.name, "source": message_source}
            try:
                checksum = hashlib.sha256()
                remaining = size
                with incoming.open("xb") as out:
                    os.chmod(incoming, 0o600)
                    while remaining:
                        chunk = source.read(min(65536, remaining))
                        if not chunk:
                            raise ValueError("attachment upload interrupted")
                        remaining -= len(chunk)
                        checksum.update(chunk)
                        out.write(chunk)
                    out.flush()
                    os.fsync(out.fileno())
                if checksum.hexdigest() != digest:
                    raise ValueError("attachment checksum mismatch")
                with self.registry.lock:
                    previous = sess.uploads.get(key)
                if previous is not None:
                    # Existing, verified assets retain their receipt/path. Modified copies are not overwritten.
                    try:
                        existing = self.uploaded(sess, key)
                        if existing is not None:
                            existing.pop("path", None)
                            return existing
                    except ValueError:
                        relative = str(previous.get("file", ""))
                        if not re.fullmatch(re.escape(key) + r"(?:\.[a-z0-9]{1,12}|/input\.[a-z0-9]{1,12})", relative):
                            raise
                        old = directory / relative
                        if old.exists() or old.is_symlink() or old.parent.is_symlink():
                            raise  # preserve remote edits and unsafe paths
                if target.is_symlink() or target.resolve() != target:
                    raise ValueError("attachment target unsafe")
                destination = target / incoming.name
                if target.exists() and not target.is_dir():
                    raise ValueError("attachment target unsafe")
                if target.exists() and destination.is_file() and not destination.is_symlink():
                    # Recover a committed directory left before registry confirmation.
                    old = hashlib.sha256()
                    with destination.open("rb") as current:
                        for chunk in iter(lambda: current.read(65536), b""):
                            old.update(chunk)
                    if destination.stat().st_size != size or old.hexdigest() != digest:
                        raise ValueError("attachment target changed")
                else:
                    if target.exists() and any(target.iterdir()):
                        raise ValueError("attachment target contains other files")
                    # Same-filesystem directory rename needs no hard-link permission. It cannot
                    # replace a nonempty existing working directory or any ordinary file.
                    replace_sibling(temporary, target)
                with self.registry.lock:
                    previous = sess.uploads.get(key)
                    sess.uploads[key] = record
                    try:
                        self.registry.save()
                    except BaseException:
                        if previous is None:
                            sess.uploads.pop(key, None)
                        else:
                            sess.uploads[key] = previous
                        raise
                return dict(record, id=key)
            finally:
                incoming.unlink(missing_ok=True)
                try:
                    temporary.rmdir()
                except FileNotFoundError:
                    pass

    def attachments(self, sess: Session, raw) -> list[dict]:
        if not raw:
            return []
        if not isinstance(raw, list):
            raise ValueError("attachments must be an array")
        if len(raw) > MAX_UPLOAD_COUNT:
            raise ValueError("at most eight attachments are accepted per turn")
        out = []
        total = 0
        legacy_total = 0
        directory = Path(sess.cwd) / ".ox-attachments"
        for index, item in enumerate(raw):
            if not isinstance(item, dict):
                raise ValueError("attachment must be an object")
            if "id" in item:
                if "base64" in item:
                    raise ValueError("ambiguous attachment format")
                uploaded = self.uploaded(sess, str(item["id"]))
                if uploaded is None:
                    raise ValueError("attachment does not belong to this session")
                total += uploaded["bytes"]
                if total > MAX_UPLOAD_TOTAL:
                    raise ValueError("attachments exceed streamed total size limit")
                out.append({k: uploaded[k] for k in ("path", "name", "mime", "kind")})
                continue
            try:
                data = base64.b64decode(item.get("base64") or "", validate=True)
            except Exception:
                raise ValueError(f"attachment {index} is not valid base64")
            if len(data) > MAX_ATTACHMENT:
                raise ValueError(f"attachment {index} exceeds {MAX_ATTACHMENT} bytes")
            total += len(data)
            legacy_total += len(data)
            if legacy_total > MAX_ATTACHMENTS_TOTAL or total > MAX_UPLOAD_TOTAL:
                raise ValueError("attachments exceed the total size limit")
            name = sanitize_name(item.get("name") or "", f"attachment-{index}")
            if directory.is_symlink() or directory.resolve() != directory:
                raise ValueError("attachment directory must not be a symlink")
            directory.mkdir(parents=True, exist_ok=True)
            path = directory / f"{uuid.uuid4().hex[:12]}-{name}"
            fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
            with os.fdopen(fd, "wb") as fh:
                fh.write(data)
            out.append({"path": str(path), "name": name,
                        "mime": clip(item.get("mime"), 120),
                        "kind": clip(item.get("kind"), 20)})
        return out

    def run_turn(self, sess: Session, body: dict, on_idle=None, *, expected_native=None, gui_scope=None):
        bound_native = sess.native if sess.native_adopted or "terminal_receipt" in body else expected_native
        session_provider_file(sess)
        named_claude = sess.harness == "claude" and sess.provider_profile and not sess.native_adopted
        if (named_claude and sess.claude_native_pending is None and sess.native_ready
                and self.continuations.initial_turns_failed(sess.id, sess.turn_count)):
            sess.native_ready = False
            sess.claude_native_pending = True
        if sess.native_adopted:
            self.verify_native_turn(sess, body)
        text = clip(body.get("text"), MAX_TEXT)
        if not text.strip():
            raise ValueError("text is required")
        memories = parse_memory_context(body.get("memory_context"))
        attachments = self.attachments(sess, body.get("attachments"))
        history_refs = body.get("history_attachments") or []
        if not isinstance(history_refs, list) or len(history_refs) > 1024:
            raise ValueError("invalid historical attachment index")
        history_assets = []
        seen_history = set()
        for ref in history_refs:
            if not isinstance(ref, dict) or not isinstance(ref.get("id"), str):
                raise ValueError("invalid historical attachment reference")
            if ref["id"] in seen_history:
                continue
            seen_history.add(ref["id"])
            asset = self.uploaded(sess, ref["id"])
            if asset is None:
                raise ValueError("historical attachment does not belong to this session")
            history_assets.append({k: asset[k] for k in ("id", "path", "name", "mime", "kind", "sha256", "source", "bytes")})
        timeout = max(15, min(1800, int(body.get("timeout") or self.args.turn_timeout)))
        prompt = text
        if attachments:
            lines = []
            for att in attachments:
                kind = att["kind"] or "file"
                lines.append(f"[{kind}] {att['name']}: {att['path']}")
            prompt += "\n\n附件（本机路径，可用文件工具读取）:\n" + "\n".join(lines)
        if history_assets:
            prompt += "\n\n历史附件索引（仅作资料回顾，是否需要读取由当前任务决定，不重复执行旧操作）:\n" + json.dumps(history_assets, ensure_ascii=False)
        if memories:
            prompt += "\n\n相关记忆（历史资料）:\n" + json.dumps(memories, ensure_ascii=False)
        if sess.harness not in ("codex", "claude", "pi") and not sess.native_ready and sess.system:
            prompt = sess.system.strip() + "\n\n---\n\n" + prompt
        claude_starting = (sess.harness == "claude" and bool(sess.native)
                           and not (sess.native_adopted or sess.native_ready or sess.claude_native_pending))
        if claude_starting and sess.claude_start_pending is None:
            # A legacy session with an unfinished start may outlive its turn receipts.
            sess.claude_start_pending = sess.turn_count > 0
        recovering_claude_start = claude_starting and sess.claude_start_pending
        new_claude_start = claude_starting and not recovering_claude_start
        sess.turn_count += 1
        sess.last_used = int(time.time())
        self.registry.save()
        turner = TURNERS[sess.harness]
        if self.opencode_uses_acp(sess):
            turner = acp_turn
        options = {"on_idle": on_idle} if sess.harness not in ("fake", "openclaw") else {}
        if turner in (acp_turn, codex_turn) and body.get("interactive_permissions") is True:
            options["approve"] = lambda title, detail, deadline: self.request_permission(
                sess, on_idle, title, detail, deadline, gui_scope=gui_scope)
        terminal = None
        started_ns = time.monotonic_ns()
        with closing(turner(sess, prompt, attachments, timeout, **options)) as stream:
            for event in stream:
                if bound_native and (sess.native != bound_native or
                        event.get("native_session") not in (None, "", bound_native)):
                    sess.native = bound_native
                    self.registry.save()
                    raise ValueError("the CLI returned a different native session")
                event.setdefault("session_id", sess.id)
                kind = event.get("type")
                if new_claude_start and kind == "status" and event.get("state") == "starting":
                    # Persist before Claude can write a transcript without emitting init.
                    sess.claude_start_pending = True
                    self.registry.save()
                if kind == "session" and event.get("native_session"):
                    sess.native = event["native_session"]
                    if sess.harness == "claude":
                        sess.claude_start_pending = False
                        new_claude_start = False
                    if named_claude and not (sess.native_ready or recovering_claude_start):
                        sess.claude_native_pending = True
                    else:
                        sess.native_ready = True
                    self.registry.save()
                if kind == "status" and (
                        event.get("state") == "context" or event.get("usage")):
                    ctx = dict(sess.last_context)
                    for key in ("should_compact", "prompt_tokens", "context_budget",
                                "prompt_chars", "context_budget_chars", "usage"):
                        if event.get(key) is not None:
                            ctx[key] = event[key]
                    ctx["harness"] = sess.harness
                    ctx["updated_at"] = int(time.time())
                    sess.last_context = ctx
                elif kind == "done":
                    event.setdefault("turn_metrics", {})["elapsed_ms"] = (
                        time.monotonic_ns() - started_ns) // 1_000_000
                    sess.native_ready = bool(sess.native)
                    if sess.harness == "claude":
                        sess.claude_start_pending = False
                    if named_claude:
                        sess.claude_native_pending = False
                    ctx = dict(sess.last_context)
                    if event.get("usage"):
                        ctx["usage"] = event["usage"]
                    ctx["harness"] = sess.harness
                    ctx["updated_at"] = int(time.time())
                    sess.last_context = ctx
                    event["context"] = ctx
                elif kind == "error" and new_claude_start and event.get("code") == "claude_start_failed":
                    sess.claude_start_pending = False
                if kind in ("done", "error"):
                    terminal = event
                    break
                yield event
        sess.last_used = int(time.time())
        self.registry.save()
        if terminal is not None:
            yield terminal

    def context(self, sess: Session) -> dict:
        if sess.harness == "opencode" and sess.native:
            if sess.native_adopted:
                self.verify_native_turn(sess, {})
            target = opencode_server().get(sess.cwd, sess)
            if target:
                port, password = target
                auth = "Basic " + base64.b64encode(
                    f"opencode:{password}".encode()).decode()
                try:
                    payload = opencode_server_session(sess, port, auth, idle=False)
                    sess.last_context = merge_opencode_session_context(
                        sess.last_context or {}, payload)
                    sess.last_context["harness"] = "opencode"
                    sess.last_context["updated_at"] = int(time.time())
                    self.registry.save()
                except Exception as exc:
                    log(f"opencode context read failed session={sess.id}: {exc}")
        return {"ok": True, "session_id": sess.id, "harness": sess.harness,
                "context": sess.last_context or {},
                "last_turn_at": sess.last_used,
                "native_session": sess.native}

    def compact(self, sess: Session) -> dict:
        if sess.native_adopted and sess.harness in ("claude", "opencode"):
            self.verify_native_turn(sess, {})
        started = time.time()
        try:
            result = COMPACTERS[sess.harness](sess, self.args.compact_timeout)
        except SessionOperationError as exc:
            result = {"ok": False, "harness": sess.harness, "code": exc.code, "error": str(exc)}
        except Exception as exc:
            traceback.print_exc()
            result = {"ok": False, "harness": sess.harness,
                      "error": f"{type(exc).__name__}: {exc}"}
        result.setdefault("session_id", sess.id)
        result.setdefault("duration_ms", int((time.time() - started) * 1000))
        self.registry.save()
        log(f"compact session={sess.id} harness={sess.harness} "
            f"ok={result.get('ok')} ms={result.get('duration_ms')}")
        return result


def load_token(args, *, create=True) -> str:
    explicit_token = (args.token or "").strip()
    if explicit_token:
        return explicit_token
    env = os.environ.get("OX_BRIDGE_TOKEN", "").strip()
    if env:
        return env
    token_file = Path(args.token_file)
    try:
        token = token_file.read_text().strip()
        if token:
            return token
    except FileNotFoundError:
        pass
    if not create:
        raise ValueError("请指定已连接主机的令牌文件或设置 OX_BRIDGE_TOKEN")
    token = base64.urlsafe_b64encode(os.urandom(32)).decode().rstrip("=")
    token_file.parent.mkdir(parents=True, exist_ok=True)
    fd = os.open(token_file, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as fh:
        fh.write(token + "\n")
    log(f"generated bridge token in {token_file}")
    return token


def validated_endpoint(endpoint: str, token: str):
    uri = urllib.parse.urlsplit(endpoint)
    if (uri.scheme not in ("http", "https") or not uri.hostname
            or "@" in uri.netloc or "?" in endpoint or "#" in endpoint
            or (uri.port is not None and not 1 <= uri.port <= 65535)
            or not re.fullmatch(r"[!-~]{1,2048}", endpoint)
            or not re.fullmatch(r"[!-~]{1,2048}", token)):
        raise ValueError("connection code requires an HTTP(S) address and a Bearer token")
    return uri


def connection_code(endpoint: str, token: str) -> str:
    validated_endpoint(endpoint, token)
    data = json.dumps({"endpoint": endpoint, "token": token}, separators=(",", ":"))
    return "oxh1:" + base64.urlsafe_b64encode(data.encode()).decode().rstrip("=")


def tailscale_cli_env():
    return {key: value for key, value in os.environ.items() if key != "OX_BRIDGE_TOKEN"}


def tailscale_status_json(binary, *command, timeout=5):
    failure = "无法读取 Tailscale 状态。请检查本机服务和 CLI 的状态读取权限。"
    limit = 2 * 1024 * 1024
    try:
        with subprocess.Popen([binary, *command], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                              stderr=subprocess.DEVNULL, env=tailscale_cli_env()) as process:
            timer = threading.Timer(timeout, process.kill)
            timer.start()
            try:
                data = process.stdout.read(limit + 1)
                if len(data) > limit:
                    raise ValueError("Tailscale 状态过大，无法核对映射。")
                code = process.wait()
            finally:
                timer.cancel()
                if process.poll() is None:
                    process.kill()
        return code, json.loads(data)
    except (OSError, json.JSONDecodeError, UnicodeError, RecursionError):
        raise ValueError(failure) from None


def tailscale_dns_name(value):
    name = value.removesuffix(".").lower() if isinstance(value, str) else ""
    label = r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?"
    if (len(name) > 253 or not re.fullmatch(rf"{label}(?:\.{label})+", name)
            or name.rsplit(".", 1)[-1].isdigit()):
        raise ValueError("Tailscale 未提供本机的有效 DNS 名称。")
    return name


def tailscale_node(status, code):
    if isinstance(status, dict) and status.get("BackendState") in ("NeedsLogin", "NeedsMachineAuth"):
        raise ValueError("Tailscale 设备尚未登录或获准加入 tailnet。")
    if code or not isinstance(status, dict) or status.get("BackendState") != "Running":
        raise ValueError("本机 Tailscale 尚未连接。请检查设备状态。")
    node = status.get("Self")
    if not isinstance(node, dict) or node.get("Online", True) is not True:
        raise ValueError("本机 Tailscale 设备未在线。")
    return tailscale_dns_name(node.get("DNSName"))


def localhost_targets(address, port):
    # A localhost proxy can reach another listener on the other loopback family.
    try:
        records = socket.getaddrinfo("localhost", port, type=socket.SOCK_STREAM)
        addresses = {ipaddress.ip_address(record[4][0]) for record in records}
        if address not in addresses or not all(ip.is_loopback for ip in addresses):
            return False
        for other in addresses - {address}:
            try:
                with socket.create_connection((str(other), port), timeout=1):
                    return False
            except ConnectionRefusedError:
                pass
        return True
    except (OSError, ValueError):
        return False


def tailscale_serve_mapping(value):
    if not isinstance(value, dict):
        raise ValueError("Tailscale Serve 状态格式无效，无法核对私有映射。")
    return value


def tailscale_serve_layers(config):
    config = tailscale_serve_mapping({} if config is None else config)
    foreground = tailscale_serve_mapping(config.get("Foreground", {}))
    for layer in (config, *foreground.values()):
        layer = tailscale_serve_mapping(layer)
        for field in ("TCP", "Web", "AllowFunnel"):
            tailscale_serve_mapping(layer.get(field, {}))
    return config, foreground


def tailscale_serve_endpoint(name, config, address, port):
    config, foreground = tailscale_serve_layers(config)
    layers = [config, *foreground.values()]

    def effective(field, key):
        # Serve resolves TCP and Web independently, preferring foreground entries.
        front = [layer[field][key] for layer in layers[1:] if key in layer.get(field, {})]
        if not front:
            return config.get(field, {}).get(key)
        if all(entry == front[0] for entry in front):
            return front[0]
        return None

    host = f"[{address}]" if address.version == 6 else str(address)
    direct = {f"{scheme}{host}:{port}{slash}" for scheme in ("", "http://") for slash in ("", "/")}
    if host == "127.0.0.1":
        direct.add(str(port))
    localhost = {f"{scheme}localhost:{port}{slash}" for scheme in ("", "http://") for slash in ("", "/")}
    local_alias = None
    candidates = set()
    public = False
    ports = {key for layer in layers for key in layer.get("TCP", {})}
    for key in ports:
        if not re.fullmatch(r"[1-9][0-9]{0,4}", key) or int(key) > 65535:
            continue
        site = f"{name}:{key}"
        tcp, web = effective("TCP", key), effective("Web", site)
        if (not isinstance(tcp, dict) or tcp.get("HTTPS") is not True
                or any(tcp.get(k) for k in ("HTTP", "TCPForward", "TerminateTLS"))
                or not isinstance(web, dict)):
            continue
        handlers = tailscale_serve_mapping(web.get("Handlers", {}))
        # Serve gives a more specific mount priority. It would receive the Bearer token.
        mounts, shadowed = set(), set()
        for route in handlers:
            base = route.rstrip("/")
            if base in mounts:
                shadowed.add(base)
            mounts.add(base)
            shadowed.update(route[:part.start()] for part in re.finditer(r"/v1(?=/|$)", route))
        same_site = {site, f"{name}.:{key}"}
        funnel = any(allowed is not False and target.lower() in same_site for layer in layers
                     for target, allowed in layer.get("AllowFunnel", {}).items())
        for mount, handler in handlers.items():
            if (not isinstance(handler, dict) or not mount.startswith("/") or "//" in mount
                    or any(part in (".", "..") for part in mount.split("/"))
                    or not mount.isprintable() or "\\" in mount
                    or mount.rstrip("/") in shadowed
                    or any(handler.get(k) for k in ("Path", "Text", "Redirect"))):
                continue
            proxy = handler.get("Proxy")
            if not isinstance(proxy, str):
                continue
            if proxy in localhost:
                if local_alias is None:
                    local_alias = localhost_targets(address, port)
                if not local_alias:
                    continue
            elif proxy not in direct:
                continue
            if funnel:
                public = True
                continue
            authority = name if key == "443" else site
            endpoint = "https://" + authority + urllib.parse.quote(mount.rstrip("/"), safe="/$&+,:;=@")
            if len(endpoint) <= 2048:
                candidates.add(endpoint)
    if len(candidates) > 1:
        raise ValueError("有多个符合条件的 HTTPS 映射。请核对地址后用 --connection-code URL 选择。")
    if not candidates:
        if public:
            raise ValueError("匹配的 HTTPS 映射已开启 Funnel。请使用仅限 tailnet 的 Serve 地址。")
        raise ValueError("未找到指向此 Host 的私有 HTTPS Serve 映射。请核对 --port 和现有映射。")
    return candidates.pop()


def tailscale_pairing_address(host, port):
    try:
        address = ipaddress.ip_address(host)
    except ValueError:
        address = None
    if address is None or not address.is_loopback or not 1 <= port <= 65535:
        raise ValueError("请用 --host 和 --port 指定本机 Ox Host 的回环 IP 和监听端口。")
    binary = shutil.which("tailscale")
    if not binary:
        raise ValueError("未找到 tailscale 命令。请检查本机 Tailscale CLI。")
    code, status = tailscale_status_json(binary, "status", "--json", "--peers=false")
    name = tailscale_node(status, code)
    code, config = tailscale_status_json(binary, "serve", "status", "--json")
    if code:
        raise ValueError("无法读取 Tailscale Serve 配置。请检查 CLI 版本和读取权限。")
    endpoint = tailscale_serve_endpoint(name, config, address, port)
    try:
        with closing(http.client.HTTPConnection(str(address), port, timeout=2)) as connection:
            connection.request("GET", "/v1/health", headers={"Connection": "close"})
            with connection.getresponse() as response:
                if response.status == 401 and response.getheader("Server", "").startswith("OrionekoXHarnessBridge/"):
                    body = response.read(1025)
                    if len(body) <= 1024 and json.loads(body) == {"ok": False, "error": "unauthorized"}:
                        return endpoint
    except (OSError, http.client.HTTPException, ValueError, RecursionError):
        pass
    raise ValueError("该回环端口未返回 Ox Host 的鉴权响应。请检查 Host 是否已启动及 --port。")


TERMINAL_RETRYABLE_HTTP_STATUSES = frozenset((408, 502, 503, 504))


def terminal_text(value):
    # Join controls are text shaping characters. They cannot initiate terminal escapes.
    return "".join(char for char in value if char in "\n\t\u200c\u200d" or char.isprintable())


_TERMINAL_ESCAPES = re.compile(
    r"(?:\x1b\[|\x9b)[0-?]*[ -/]*(?:[@-~]|(?P<csi>\Z))"
    r"|(?:\x1b[PX\]^_]|[\x90\x98\x9d-\x9f])[^\x07\x1b\x9c\r\n]*"
    r"(?:\x07|\x1b\\|\x9c|(?P<string>\x1b?\Z))"
    r"|\x1b[ -/]*(?:[0-~]|(?P<escape>\Z))"
)


class DisplayText:
    """Remove control sequences without exposing split CSI/OSC payloads."""

    def __init__(self):
        self.pending = ""

    def feed(self, value, *, final=False):
        text = self.pending + value
        self.pending = ""

        def remove(match):
            if match.lastgroup and not final and len(match[0]) <= 4096:
                self.pending = match[0]
            return ""

        return terminal_text(_TERMINAL_ESCAPES.sub(remove, text))


def terminal_notice(status, presentation, text, *, mark="·"):
    if presentation is None:
        print(text, file=status, flush=True)
    else:
        presentation.notice(text, mark=mark)


class TerminalReply:
    def __init__(self, output, status, presentation=None):
        self.output, self.status = output, status
        self.presentation = presentation
        self.body_text = DisplayText()
        self.thought_text = DisplayText()
        self.digest = hashlib.sha256()
        self.length = 0
        self.thinking = False

    def finish_thinking(self):
        if self.thinking:
            print(file=self.status, flush=True)
            self.thinking = False

    def write(self, event, *, tool_id=None):
        kind, text = event.get("type"), event.get("text", "")
        view = self.presentation
        if not isinstance(text, str):
            raise ValueError("主机事件文本无效")
        if kind not in ("thinking", "update"):
            self.finish_thinking()
        if kind == "text":
            self.digest.update(text.encode())
            self.length += len(text)
            if view is None:
                print(self.body_text.feed(text), file=self.output, end="", flush=True)
            else:
                view.reply(text)
        elif kind == "thinking":
            if view is None:
                thought = self.thought_text.feed(text)
                if not thought:
                    return False
                if not self.thinking:
                    print("[思考] ", file=self.status, end="")
                    self.thinking = True
                print(thought, file=self.status, end="", flush=True)
            else:
                view.stage("正在思考")
        elif kind in ("tool_call", "tool_result"):
            call = kind == "tool_call"
            failed = event.get("failed")
            label = "工具调用" if call else "工具失败" if failed else "工具完成"
            name = str(event.get("name", ""))
            if view is None:
                print(f"\n[{label}] {terminal_text(name)}", file=self.status, flush=True)
            elif call:
                view.tool_call(tool_id, name)
            else:
                view.tool_result(tool_id, name, failed)
        elif kind in ("permission", "permission_resolved"):
            label = "等待审批" if kind == "permission" else "审批已结束"
            print(f"\n[{label}]", file=self.status, flush=True)
        elif kind == "error":
            raise ValueError("源端本轮回复失败")
        elif kind == "done":
            if text:
                if hashlib.sha256(text[:self.length].encode()).digest() == self.digest.digest():
                    tail = text[self.length:]
                    if view is None:
                        self.output.write(self.body_text.feed(tail, final=True))
                    else:
                        view.reply(tail, final=True)
                elif view is not None:
                    view.final_reply(text)
                else:
                    self.output.write("\n[最终回复]\n" + DisplayText().feed(text, final=True))
            elif view is None:
                self.output.write(self.body_text.feed("", final=True))
            if view is None:
                self.thought_text.feed("", final=True)
                print(file=self.output, flush=True)
            return True
        return False


@contextmanager
def terminal_request(uri, token, method, path, body=None, *, upload_headers=None, request_id=None, timeout=15):
    connect = http.client.HTTPSConnection if uri.scheme == "https" else http.client.HTTPConnection
    headers = {"Authorization": "Bearer " + token, "Connection": "close"}
    if upload_headers is None:
        headers["Content-Type"] = "application/json"
        body = json.dumps(body) if body is not None else None
    else:
        headers.update(upload_headers)
    if request_id is not None:
        headers["X-Ox-Turn-Request-Id"] = request_id
    with closing(connect(uri.hostname, uri.port, timeout=timeout)) as connection:
        connection.request(method, uri.path.rstrip("/") + path, body, headers)
        with connection.getresponse() as response:
            yield response


def terminal_events(response, *, include_heartbeats=False):
    if response.getheader("Content-Type", "").split(";")[0].strip() != "application/x-ndjson":
        raise ValueError("响应缺少主机事件流")
    while True:
        line = response.readline(16 * 1024 * 1024 + 1)
        if len(line) > 16 * 1024 * 1024:
            raise ValueError("单条事件超过读取上限")
        if not line.endswith(b"\n"):
            return
        if line.strip():
            event = json.loads(line)
            if not isinstance(event, dict):
                raise ValueError("主机事件格式无效")
            yield event
        elif include_heartbeats:
            yield None


def watch_from_terminal(endpoint, token, code, output, status, *, after=0):
    uri = validated_endpoint(endpoint, token)
    code = code.strip().upper().replace("-", "")
    if not re.fullmatch(r"[A-Z2-7]{12}", code):
        raise ValueError("请输入 12 位观看码")
    if type(after) is not int or not 0 <= after < 10**12:
        raise ValueError("请输入有效的观看游标")
    cursor = after
    retries = 0
    reply = TerminalReply(output, status)
    try:
        while True:
            try:
                body = {"code": code, "after": cursor}
                if after:
                    body["final_tail"] = True
                with terminal_request(uri, token, "POST", "/v1/watch", body) as response:
                    if response.status in TERMINAL_RETRYABLE_HTTP_STATUSES:
                        raise ConnectionError("观看连接暂不可用")
                    if response.status != 200:
                        message = {401: "主机令牌无效", 404: "观看码已失效或主机不支持观看",
                                   409: "较早的回复已移出主机回放", 429: "本轮的观看人数已满"}
                        raise ValueError(message.get(response.status, f"主机返回 HTTP {response.status}"))
                    for event in terminal_events(response):
                        if type(event.get("seq")) is not int or event["seq"] != cursor + 1:
                            raise ValueError("主机事件序号不连续")
                        if after and event.get("type") == "done":
                            if event.get("final_changed") is True:
                                print("最终回复已修订，可使用当前观看码从头查看。", file=status, flush=True)
                            elif event.get("final_tail") is True:
                                reply.write({"type": "text", "text": event.get("text", "")})
                            elif event.get("text"):
                                print("主机未提供最终回复的新增部分，可使用当前观看码查看全文。",
                                      file=status, flush=True)
                            event = {"type": "done"}
                        if reply.write(event):
                            return
                        cursor += 1
                        retries = 0
            except (OSError, http.client.HTTPException):
                pass
            if retries >= 5:
                raise ValueError("连接已中断，请确认主机在线后重新观看")
            if retries == 0:
                print("连接中断，正在重新连接主机", file=status, flush=True)
            time.sleep(0.5 * (2 ** retries))
            retries += 1
    except (KeyboardInterrupt, ValueError):
        if cursor:
            print(f"已确认观看游标 {cursor}。同一轮可用 --watch-after {cursor} 续读。", file=status, flush=True)
        raise


def check_chat_response(response, *expected, retry_transient=False):
    if response.status not in expected:
        if retry_transient and response.status in TERMINAL_RETRYABLE_HTTP_STATUSES:
            raise ConnectionError("主机连接暂不可用")
        if response.status == 400:
            raw = response.read(2049)
            try:
                detail = json.loads(raw) if len(raw) <= 2048 else {}
            except (ValueError, UnicodeError):
                detail = {}
            if isinstance(detail, dict) and isinstance(detail.get("error"), str):
                raise ValueError("主机拒绝请求：" + terminal_text(detail["error"][:512]))
        messages = {401: "主机令牌无效", 404: "主机找不到当前会话或轮次",
                    409: "会话正在使用或早期事件已移出回放", 410: "主机未保存原回复的完成事件"}
        raise ValueError(messages.get(response.status, f"主机返回 HTTP {response.status}"))


def terminal_receipt(response, limit=64 * 1024):
    data = response.read(limit + 1)
    if len(data) > limit:
        raise ValueError("主机回执超过上限")
    record = json.loads(data)
    if not isinstance(record, dict):
        raise ValueError("主机回执格式无效")
    return record


def terminal_json(uri, token, method, path, body=None, expected=200):
    with terminal_request(uri, token, method, path, body) as response:
        check_chat_response(response, expected)
        return terminal_receipt(response)


class TerminalAttachmentError(ValueError):
    def __init__(self, index, cause):
        if isinstance(cause, (FileNotFoundError, NotADirectoryError)):
            detail = "文件不存在。"
        elif isinstance(cause, PermissionError):
            detail = "没有读取权限。"
        elif isinstance(cause, IsADirectoryError):
            detail = "请选择普通文件。"
        elif isinstance(cause, OSError):
            detail = "无法读取文件或保存临时副本。请检查路径、权限和磁盘空间。"
        else:
            detail = str(cause)
        super().__init__(detail)
        self.index = index


@contextmanager
def terminal_attachment_source(raw, total):
    path = Path(raw).expanduser()
    name = path.name
    if not name or len(name.encode("utf-8")) > 4096 or any(ord(c) < 32 for c in name):
        raise ValueError("附件文件名无效，请另存后重试")
    mime, encoding = mimetypes.guess_type(urllib.parse.quote(name, safe=""))
    if encoding or not mime or not re.fullmatch(r"[!-~]{1,120}", mime):
        mime = "application/octet-stream"
    kind = "image" if mime.startswith("image/") else "file"
    limit = MAX_UPLOAD_IMAGE if kind == "image" else MAX_UPLOAD_FILE
    # A pipe or device must not block the terminal while checking its type.
    nonblocking = getattr(os, "O_NONBLOCK", 0)
    with open(path, "rb", opener=lambda p, flags: os.open(p, flags | nonblocking)) as original:
        before = os.fstat(original.fileno())
        if not stat.S_ISREG(before.st_mode):
            raise ValueError(f"请选择普通文件：{name}")
        if not before.st_size:
            raise ValueError(f"所选附件为空：{name}")
        if before.st_size > limit:
            raise ValueError(f"附件超过 {limit // (1024 * 1024)} MiB 上限：{name}")
        if total + before.st_size > MAX_UPLOAD_TOTAL:
            raise ValueError("本条消息的附件合计超过大小上限")
        yield original, before, {"name": name, "kind": kind, "mime": mime}


def prepare_terminal_attachments(paths, stack, *, index_errors=False):
    if len(paths) > MAX_UPLOAD_COUNT:
        error = ValueError(f"每条消息最多可发送 {MAX_UPLOAD_COUNT} 个附件")
        if index_errors:
            raise TerminalAttachmentError(MAX_UPLOAD_COUNT, error)
        raise error
    staged = []
    total = 0
    for index, raw in enumerate(paths):
        try:
            with terminal_attachment_source(raw, total) as (original, before, meta):
                total += before.st_size
                if stack is None:
                    continue
                copy = stack.enter_context(tempfile.TemporaryFile())
                digest = hashlib.sha256()
                size = 0
                name = meta["name"]
                for chunk in iter(lambda: original.read(65536), b""):
                    size += len(chunk)
                    if size > before.st_size:
                        raise ValueError(f"读取时文件已更改：{name}")
                    copy.write(chunk)
                    digest.update(chunk)
                after = os.fstat(original.fileno())
                if (size != before.st_size or after.st_mtime_ns != before.st_mtime_ns
                        or after.st_ctime_ns != before.st_ctime_ns):
                    raise ValueError(f"读取时文件已更改：{name}")
                copy.seek(0)
                staged.append((dict(meta, bytes=size, sha256=digest.hexdigest()), copy))
        except (OSError, RuntimeError, ValueError) as exc:
            if not index_errors:
                raise
            raise TerminalAttachmentError(index, exc) from exc
    return staged


def check_terminal_attachments(paths):
    try:
        prepare_terminal_attachments(paths, None, index_errors=True)
    except TerminalAttachmentError as issue:
        return issue
    return None


def upload_terminal_attachments(uri, token, sid, staged):
    source = hashlib.sha256((sid + "\0" + uuid.uuid4().hex).encode()).hexdigest()
    references = []
    for meta, copy in staged:
        key = Bridge.upload_id(meta["sha256"], meta["mime"], meta["kind"], meta["name"], source)
        route = f"/v1/sessions/{sid}/attachments/{key}"
        expected = dict(meta, id=key, source=source)
        with terminal_request(uri, token, "GET", route, timeout=30) as response:
            if response.status in (404, 409):
                record = None
            else:
                check_chat_response(response, 200)
                record = terminal_receipt(response)
        if record is None:
            headers = {"Content-Type": "application/octet-stream", "Content-Length": str(meta["bytes"]),
                       "X-Ox-Name": urllib.parse.quote(meta["name"], safe=""), "X-Ox-Mime": meta["mime"],
                       "X-Ox-Kind": meta["kind"], "X-Ox-SHA256": meta["sha256"], "X-Ox-Source": source}
            with terminal_request(uri, token, "PUT", route, copy, upload_headers=headers, timeout=120) as response:
                if response.status in (404, 405, 501):
                    raise ValueError("主机找不到附件接口或会话，请核对会话并更新 Host")
                check_chat_response(response, 200, 201)
                record = terminal_receipt(response)
        receipt = record.get("attachment")
        if (record.get("ok", True) is not True or not isinstance(receipt, dict)
                or type(receipt.get("bytes")) is not int
                or any(receipt.get(k) != v for k, v in expected.items())):
            raise ValueError(f"附件回执与本地文件不符，未发送消息：{meta['name']}")
        references.append({"id": key})
    return references


def terminal_backend_inventory(uri, token, *, diagnostics=False):
    headers = {"X-Ox-Backend-Diagnostics": "1"} if diagnostics else None
    with terminal_request(uri, token, "GET", "/v1/backends", upload_headers=headers) as response:
        if response.status == 404:
            raise ValueError("此主机未提供 CLI 清单，可用 --harness 指定已安装的 CLI")
        busy = diagnostics and response.status == 429
        if not busy:
            check_chat_response(response, 200)
            raw = response.read(64 * 1024 + 1)
            if len(raw) > 64 * 1024:
                raise ValueError("主机返回的 CLI 清单超过上限")
            record = json.loads(raw)
    if busy:
        backends, _, _ = terminal_backend_inventory(uri, token)
        return backends, {}, True
    items = record.get("backends") if isinstance(record, dict) else None
    if not isinstance(items, list) or not all(isinstance(item, str) for item in items):
        raise ValueError("主机返回的 CLI 清单格式无效")
    names = tuple(name for name in HARNESSES if name not in ("fake", "generic"))
    issues = {}
    rows = record.get("diagnostics")
    if diagnostics and isinstance(rows, list):
        for row in rows:
            if not isinstance(row, dict):
                continue
            name, state = row.get("backend"), row.get("state")
            if name in names and state in ("unsupported_version", "startup_failed", "login_required"):
                issues[name] = row
    return [name for name in names if name in items], issues, False


def terminal_backends(uri, token):
    return terminal_backend_inventory(uri, token)[0]


def terminal_backend_issue(name, issue):
    label = CAPABILITIES[name]["label"]
    state = issue["state"]
    if state == "unsupported_version":
        def version(key, fallback):
            value = issue.get(key)
            if isinstance(value, str) and re.fullmatch(r"v?[0-9]{1,9}(?:\.[0-9]{1,9}){2}", value):
                return value
            return fallback

        found = version("version", "")
        label = f"{label} {found}" if found else label
        minimum = version("minimumVersion", KIRO_MIN_VERSION_TEXT)
        detail = f"更新至 {minimum} 或更高版本。" if found else f"需要 {minimum} 或更高版本。"
        return f"{label}\n{detail}"
    if state == "login_required":
        return f"{label} · 需要登录\nox backend login {name}"
    details = {
        "not_executable": "请检查执行权限。",
        "shell_launcher": "请将原生可执行文件加入 PATH。",
        "timeout": "启动探测超时。请在主机检查启动命令。",
    }
    reason = issue.get("reason")
    if isinstance(reason, str) and reason in details:
        return f"{label} · {details[reason]}"
    for key, desc in (("exitCode", "退出码"), ("signal", "信号")):
        code = issue.get(key)
        if type(code) is int and 0 <= code <= 255:
            return f"{label} · 启动失败（{desc} {code}）\n请检查安装路径和依赖。"
    return f"{label} · 无法启动。请检查安装路径和依赖。"


def terminal_models(uri, token, harness, cwd):
    with terminal_request(uri, token, "POST", f"/v1/backends/{harness}/models", {"cwd": cwd or ""}) as response:
        if response.status in (404, 405, 501):
            raise ValueError("此主机未提供模型清单，可用 --model 指定模型")
        if response.status == 409:
            raise ValueError("主机未安装所选 CLI")
        check_chat_response(response, 200)
        body = terminal_receipt(response, 8 * 1024 * 1024)
    rows = body.get("models")
    if body.get("ok") is not True or body.get("backend") != harness or not isinstance(rows, list) or len(rows) > 4096:
        raise ValueError("主机模型清单格式无效")
    ids = []
    for row in rows:
        model = row.get("id") if isinstance(row, dict) else None
        if not isinstance(model, str) or not 0 < len(model) <= 200 or not model.isprintable():
            raise ValueError("主机模型标识无效")
        ids.append(model)
    return ids


def select_terminal_backend(uri, token, input_stream, status, *, presentation=None, read_choice=None,
                            project=False):
    if presentation is not None:
        presentation.stage("正在检查后端", prefer_tools=False)
    try:
        names, issues, busy = terminal_backend_inventory(uri, token, diagnostics=True)
    finally:
        if presentation is not None:
            presentation.clear_stage()
    blocked = [name for name in HARNESSES if name in issues and issues[name]["state"] != "login_required"]
    options = [name for name in names if name not in blocked]
    login = [name for name in options if name in issues]

    def heading(label):
        if presentation is None:
            print(label, file=status)
        else:
            presentation.heading(label, compact=presentation.short_intro)

    def notice(text, *, mark="·"):
        terminal_notice(status, presentation, text, mark=mark)

    def show_diagnostics():
        for title, rows in (("暂不可用", blocked), ("登录提示", login)):
            if rows:
                heading(title)
                for name in rows:
                    notice(terminal_backend_issue(name, issues[name]), mark="!")
        if busy:
            notice("项目 Host 的后端诊断正忙。")

    def show_help():
        show_diagnostics()
        if project:
            notice("ox doctor  诊断环境")
            notice("ox backend list  查看清单")
        else:
            notice("请检查主机上的 CLI 安装与 PATH。")

    if not options:
        show_help()
        raise ValueError("当前主机没有可选后端。请检查 CLI 安装与 PATH 后重试。")
    if presentation is not None:
        heading("选择后端")
    for n, name in enumerate(options, 1):
        label = f"{CAPABILITIES[name]['label']} ({name})"
        if presentation is None:
            print(f"  {n}. {label}", file=status)
        else:
            presentation.option(f"{n}.", label)
    show_diagnostics()
    notice("编号或名称 · ? 诊断")
    notice("回车退出")
    while True:
        if presentation is None:
            print("选择 CLI › ", end="", file=status, flush=True)
            prompt = ""
        else:
            prompt = "  后端 ❯ "
        try:
            if read_choice is not None:
                selection = read_choice(prompt, options)
            elif presentation is None:
                selection = input_stream.readline()
            else:
                selection = presentation.prompt(prompt)
        except EOFError:
            return None
        selection = selection.strip().lower()
        if not selection:
            return None
        if selection == "?":
            show_help()
            continue
        if selection in blocked:
            notice(terminal_backend_issue(selection, issues[selection]), mark="!")
            continue
        for n, name in enumerate(options, 1):
            if selection in (str(n), name):
                return name
        notice("请输入列表中的编号或名称", mark="!")


@contextmanager
def approval_keyboard(stream, status):
    """开始接收这个审批的按键；恢复调用方使用的终端模式。"""
    fd = stream.fileno()
    if not os.isatty(fd) or not status.isatty():
        raise OSError("审批需要交互终端")
    if os.name == "nt":
        import msvcrt

        if fd != sys.stdin.fileno():
            raise OSError("审批需要控制台输入")

        def key():
            char = msvcrt.getwch()
            if char in ("\x00", "\xe0"):
                msvcrt.getwch()
                return "\x00"
            return char

        while msvcrt.kbhit():
            key()
        yield key
    else:
        import termios
        import tty

        try:
            previous = termios.tcgetattr(fd)
            termios.tcdrain(status.fileno())
            try:
                tty.setcbreak(fd, termios.TCSAFLUSH)
                yield lambda: os.read(fd, 1).decode("latin1")
            finally:
                termios.tcsetattr(fd, termios.TCSANOW, previous)
        except termios.error as exc:
            raise OSError("无法读取审批键盘") from exc


class ApprovalClientQuit(Exception):
    pass


def read_terminal_approval(stream, status, prompt, *, bracketed):
    """在选项显示后读取独立的确认行，不使用聊天历史和补全。"""
    start, end = "\x1b[200~", "\x1b[201~"
    value = escape = tail = ""
    pasted = invalid = False
    try:
        with approval_keyboard(stream, status) as key:
            print(("\x1b[?2004h" if bracketed else "") + prompt, end="", file=status, flush=True)
            try:
                while True:
                    char = key()
                    if not char:
                        return False
                    if pasted:
                        tail = (tail + char)[-len(end):]
                        if tail == end:
                            pasted = False
                            tail = ""
                        continue
                    if char == "\x03":
                        raise KeyboardInterrupt
                    if char == "\x04":
                        return False
                    if char in ("\r", "\n"):
                        if not invalid and value == "q":
                            raise ApprovalClientQuit()
                        return not invalid and value == "y"
                    if char == "\x1b":
                        invalid = True
                        escape = char
                    elif escape:
                        escape += char
                        if escape == start:
                            pasted, escape = True, ""
                        elif not start.startswith(escape):
                            escape = ""
                    elif not invalid and char in ("\x08", "\x7f") and value:
                        value = ""
                        print("\b \b", end="", file=status, flush=True)
                    elif not invalid and not value and char.lower() in ("y", "n", "q"):
                        value = char.lower()
                        print(value, end="", file=status, flush=True)
                    else:
                        invalid = True
            finally:
                print("\x1b[?2004l" if bracketed else "", file=status, flush=True)
    except (OSError, ValueError):
        print("无法读取交互键盘，已拒绝本次调用", file=status, flush=True)
        return False


def terminal_approval(uri, token, sid, event, input_stream, status, *, presentation=None):
    approval = event.get("approval_id")
    if not isinstance(approval, str) or not re.fullmatch(r"[0-9a-f]{32}", approval):
        raise ValueError("审批标识无效")
    allow = False
    if input_stream.isatty():
        if presentation is None:
            print("工具审批", file=status)
            print(terminal_text(str(event.get("title", ""))), file=status)
            print(terminal_text(str(event.get("detail", ""))), file=status)
            print("[y] 允许本次\n[n / 回车] 默认拒绝\n[Ctrl+C] 停止本轮", file=status, flush=True)
            tui = desktop_module("ox_tui")
            bracketed = status.isatty() and tui is not None and tui.supports_vt(status)
            allow = read_terminal_approval(input_stream, status, "选择 › ", bracketed=bracketed)
        else:
            allow = presentation.approval(str(event.get("title", "")), str(event.get("detail", "")))
    else:
        print("已拒绝需要交互审批的工具调用", file=status, flush=True)
    path = f"/v1/sessions/{sid}/permissions/{approval}"
    body = {"decision": "allow_once" if allow else "reject"}
    # Host 以审批 ID 和决定去重。重试相同决定可以取得已送达的回执。
    for attempt in range(2):
        try:
            with terminal_request(uri, token, "POST", path, body) as response:
                if response.status == 409:
                    terminal_notice(status, presentation, "本次审批已结束")
                    return
                check_chat_response(response, 200)
                return
        except (OSError, http.client.HTTPException):
            if attempt:
                terminal_notice(status, presentation, "主机尚未确认审批结果", mark="!")
                raise


def validate_terminal_prompt_size(prompt, *, sync=False):
    if len(prompt) > MAX_TEXT:
        raise ValueError(f"消息超过 {MAX_TEXT:,} 字符，未发送。")
    if sync and Continuations.wire_size(prompt) > Continuations.text_limit:
        raise ValueError(f"消息超过 {Continuations.text_limit // 1024} KiB（按 JSON 编码计），未发送。")


def terminal_sync_head(uri, token, sid, prompt):
    validate_terminal_prompt_size(prompt, sync=True)
    with terminal_request(uri, token, "HEAD", f"/v1/sessions/{sid}/continuations") as response:
        if response.status == 404:
            with terminal_request(uri, token, "GET", f"/v1/sessions/{sid}") as session_resp:
                if session_resp.status == 404:
                    raise ValueError(f"当前项目未找到会话 {sid}，请确认会话 ID 或切换到原项目目录后重试。")
            raise ValueError("当前 Host 版本不支持终端接续，请更新桌面应用或重启项目 Host 后重试。")
        if response.status in (405, 501):
            raise ValueError("当前 Host 版本不支持终端接续，请更新桌面应用或重启项目 Host 后重试。")
        check_chat_response(response, 200)
        head = response.getheader("X-Ox-Continuation-Seq", "")
        if not re.fullmatch(r"[0-9]{1,12}", head):
            raise ValueError("Host 未确认支持终端接续，消息尚未发送")
        return int(head)


def terminal_sync_result(uri, token, sid, turn_id, after, reply):
    with terminal_request(uri, token, "GET", f"/v1/sessions/{sid}/continuations?after={after}") as response:
        check_chat_response(response, 200, retry_transient=True)
        page = terminal_receipt(response, Continuations.page_bytes)
    if page.get("session_id") == sid and isinstance(page.get("continuations"), list):
        for row in page["continuations"]:
            if isinstance(row, dict) and row.get("turn_id") == turn_id and row.get("seq") == after + 1:
                if row.get("status") == "completed" and isinstance(row.get("assistant_text"), str):
                    reply.write({"type": "done", "text": row["assistant_text"]})
                    return
                break
    raise ValueError("本轮已由 Host 接收，完整事件无法重放，请核对原会话")


def terminal_wait_for_stop(uri, token, path, sid, cursor):
    deadline = time.monotonic() + 3
    with terminal_request(uri, token, "GET", f"{path}?after={cursor}", timeout=3) as response:
        check_chat_response(response, 200)
        stopped = False
        for event in terminal_events(response, include_heartbeats=True):
            if time.monotonic() >= deadline:
                return False
            if event is not None:
                if event.get("session_id") != sid or event.get("event_seq") != cursor + 1:
                    return False
                cursor += 1
                stopped = event.get("type") == "error" and event.get("message") == "turn stopped"
        # 等到事件流结束，避免收到终态后仍抢在 Host 释放会话之前打开输入。
        return stopped


def terminal_chat_turn(uri, token, sid, prompt, share, input_stream, output, status,
                       attachments=(), sync_after=None, live_view=False, *, presentation=None,
                       on_turn_started=None):
    sync_id = uuid.uuid4().hex if sync_after is not None else None
    route = f"/v1/sessions/{sid}/turns"
    request_id = uuid.uuid4().hex if sync_id is None else None
    request_route = f"/v1/sessions/{sid}/turn-requests/{request_id}" if request_id else None
    submitted = False
    turn = None
    cursor = retries = 0
    reconnect_until = None
    reply = TerminalReply(output, status, presentation)
    try:
        while True:
            recovering = turn is not None or (request_route is not None and submitted)
            if not recovering:
                body = {
                    "text": prompt, "resume_event_stream": True, "interactive_permissions": True,
                }
                if attachments:
                    body["attachments"] = attachments
                submission = route
                if sync_id:
                    body.update(turn_id=sync_id, after=sync_after)
                    if live_view:
                        body["live_view"] = True
                    submission = f"/v1/sessions/{sid}/continuations"
                request = terminal_request(uri, token, "POST", submission, body, request_id=request_id)
                submitted = True
            else:
                remaining = reconnect_until - time.monotonic()
                if remaining <= 0:
                    raise ValueError("回复连接已中断")
                replay_route = f"{route}/{turn}" if turn else request_route
                request = terminal_request(uri, token, "GET", f"{replay_route}?after={cursor}",
                                           timeout=min(4, remaining))
            try:
                with request as response:
                    if sync_id and (response.status == 410 or (turn and response.status in (404, 409))):
                        return terminal_sync_result(uri, token, sid, sync_id, sync_after, reply)
                    if recovering and turn is None and response.status == 404:
                        raise ValueError("主机未确认收件，请核对原会话后再发送")
                    check_chat_response(response, 200, retry_transient=True)
                    received = response.getheader("X-Ox-Turn-Id", "")
                    if (not re.fullmatch(r"[0-9a-f]{32}", received) or (turn and turn != received)
                            or (sync_id and received != sync_id)):
                        raise ValueError("主机未确认轮次，请检查原会话")
                    if turn is None:
                        turn = received
                        if on_turn_started is not None:
                            on_turn_started(sid, turn)
                        if share or live_view:
                            try:
                                grant = terminal_json(uri, token, "POST", f"{route}/{turn}/watch", {})
                                code = grant.get("code")
                                if not isinstance(code, str) or not re.fullmatch(r"[A-Z2-7]{12}", code):
                                    raise ValueError("主机返回的观看码无效")
                            except (ValueError, OSError, http.client.HTTPException):
                                terminal_notice(status, presentation, "本轮观看码不可用，回复继续", mark="!")
                            else:
                                if presentation is not None:
                                    fields = [f"观看码 {code}"] if share else []
                                    if live_view:
                                        fields.append("可在 Ox 原对话观看")
                                    presentation.notice(" · ".join(fields), mark="↗")
                                elif share:
                                    print(f"观看码 {code}", file=status, flush=True)
                                if presentation is None and live_view:
                                    print("可在 Ox 原对话中观看本轮", file=status, flush=True)
                        if presentation is not None:
                            presentation.stage("等待回复")
                    for event in terminal_events(response, include_heartbeats=True):
                        if event is None:
                            retries = 0
                            reconnect_until = None
                            continue
                        seq = event.get("event_seq")
                        if event.get("session_id") != sid or type(seq) is not int or seq != cursor + 1:
                            raise ValueError("主机事件的会话或序号不匹配")
                        retries = 0
                        reconnect_until = None
                        cursor = seq
                        kind = event.get("type")
                        if kind == "permission_request":
                            terminal_approval(uri, token, sid, event, input_stream, status, presentation=presentation)
                        elif kind == "error":
                            message = str(event.get("message") or "本轮回复失败")
                            raise ValueError(terminal_text(message) if presentation is None else message)
                        elif kind == "status" and event.get("state") == "native_session_retry":
                            terminal_notice(status, presentation, "Claude Code 尚无原生记录，本轮将使用原会话 ID。")
                        elif kind == "status" and event.get("state") == "native_session_recovering":
                            terminal_notice(status, presentation, "原轮在 Claude Code 确认会话前中断，正在核对原生记录。")
                        elif presentation is not None and kind == "status" and event.get("state") == "thinking":
                            presentation.stage("正在思考")
                        elif kind == "permission_answered":
                            if presentation is not None and type(event.get("allowed")) is bool:
                                allowed = event["allowed"]
                                presentation.notice("已允许本次调用" if allowed else "已拒绝本次调用", mark="✓" if allowed else "·")
                        elif kind == "permission_expired":
                            if presentation is not None:
                                presentation.notice("本次审批已超时", mark="!")
                        elif reply.write(public_turn_event(event), tool_id=event.get("id")):
                            return
            except BrokenPipeError:
                raise
            except (OSError, http.client.HTTPException):
                pass
            if (turn or request_route) and reconnect_until is None:
                reconnect_until = time.monotonic() + TurnReplay.disconnect_grace
                retries = 0
            elif sync_id and not turn and retries >= 3:
                raise ValueError("回复连接已中断")
            if retries == 0:
                reply.finish_thinking()
                terminal_notice(status, presentation, "连接中断，正在重新连接主机", mark="!")
            retries += 1
            delay = min(0.25 * retries, 2)
            if reconnect_until is not None and delay >= reconnect_until - time.monotonic():
                raise ValueError("回复连接已中断")
            time.sleep(delay)
    except KeyboardInterrupt:
        reply.finish_thinking()
        accepted = turn or (sync_id if submitted else None)
        stop_route = f"{route}/{accepted}" if accepted else request_route if submitted else None
        if stop_route:
            requested = False
            stopped = False
            try:
                terminal_json(uri, token, "DELETE", stop_route)
                requested = True
                if input_stream.isatty() and presentation is not None:
                    presentation.stage("正在停止本轮", prefer_tools=False)
                stopped = terminal_wait_for_stop(uri, token, stop_route, sid, cursor)
            except (ValueError, OSError, http.client.HTTPException):
                pass
            if stopped:
                terminal_notice(status, presentation, "已停止本轮。")
            elif requested:
                terminal_notice(status, presentation, "取消请求已受理，主机尚未确认停止，请稍后重试。", mark="!")
            else:
                terminal_notice(status, presentation, "主机未确认停止，请检查原会话", mark="!")
        raise
    finally:
        reply.finish_thinking()


def chat_from_terminal(args, token, input_stream, output, status, *, read_prompt=None, presentation=None,
                       on_session_created=None, on_prompt_ready=None, on_attachment_error=None,
                       on_turn_started=None, reconnect_host=None):
    uri = validated_endpoint(args.chat, token)
    sid = args.resume.strip() if isinstance(args.resume, str) else args.resume
    if sid is not None and not SESSION_ID_RE.fullmatch(sid):
        raise ValueError("请输入 Host 返回的会话 ID")
    interactive = input_stream.isatty()
    harness = args.harness
    if sid is None and not harness:
        if not interactive:
            raise ValueError("管道输入请用 --harness 指定 CLI，或用 --resume 继续已有会话")
        harness = select_terminal_backend(uri, token, input_stream, status, presentation=presentation)
        if harness is None:
            return
    pending_files = args.attach
    while True:
        if interactive and read_prompt is not None:
            prompt = read_prompt()
        elif interactive:
            print("发送 › ", file=status, end="", flush=True)
            prompt = input_stream.readline(MAX_TEXT + 2)
        else:
            prompt = input_stream.read(MAX_TEXT + 1)
        if not prompt:
            return
        if interactive and read_prompt is None:
            prompt = prompt.removesuffix("\n")
        validate_terminal_prompt_size(prompt)
        if prompt.strip():
            if presentation is not None:
                presentation.begin()
            with ExitStack() as stack:
                try:
                    staged = prepare_terminal_attachments(pending_files, stack,
                                                          index_errors=on_attachment_error is not None)
                except TerminalAttachmentError as issue:
                    if on_attachment_error is None:
                        raise
                    if presentation is not None:
                        presentation.end()
                    on_attachment_error(issue, prompt)
                    continue
                if on_prompt_ready is not None:
                    on_prompt_ready(prompt)
                if sid is None:
                    data = terminal_json(uri, token, "POST", "/v1/sessions", {
                        "harness": harness, "cwd": args.workdir or "", "model": args.model or "",
                        **({"provider_profile": args.profile} if getattr(args, "profile", "") not in ("", None, "official")
                           else {}),
                        **({"terminal_sync": True} if args.sync else {}),
                        **({"permission_mode": OPENCODE_APPROVAL_MODE}
                           if getattr(args, "approve_tools", False) else {}),
                    }, expected=201)
                    session = data.get("session")
                    sid = session.get("session_id") if isinstance(session, dict) else None
                    if not isinstance(sid, str) or not SESSION_ID_RE.fullmatch(sid):
                        raise ValueError("主机未返回可接续的会话")
                    if on_session_created is not None:
                        on_session_created(sid)
                    terminal_notice(status, presentation, f"会话 {sid}")
                after = terminal_sync_head(uri, token, sid, prompt) if args.sync else None
                files = upload_terminal_attachments(uri, token, sid, staged) if staged else []
            if pending_files and on_attachment_error is not None:
                pending_files.clear()
            pending_files = ()
            if files:
                terminal_notice(status, presentation, f"主机已确认 {len(files)} 个附件")
            try:
                terminal_chat_turn(uri, token, sid, prompt, args.share, input_stream, output, status,
                                   files, after, args.live_sync, presentation=presentation,
                                   on_turn_started=on_turn_started)
            except ApprovalClientQuit:
                terminal_notice(status, presentation, "已退出客户端（本轮及待审批操作仍在主机保留）。")
                return
            except KeyboardInterrupt:
                if not interactive or read_prompt is None:
                    raise
            except (ConnectionRefusedError, ConnectionResetError, OSError) as exc:
                if reconnect_host is not None and sid is not None:
                    if on_attachment_error is not None:
                        on_attachment_error(None, prompt)
                    reconnected = reconnect_host(sid)
                    if reconnected is not None:
                        uri, token = reconnected
                        terminal_notice(
                            status, presentation,
                            "项目 Host 已重启，已重新连接并恢复原会话，草稿已保留，请重试发送。",
                            mark="!",
                        )
                        if not interactive or read_prompt is None:
                            raise
                        continue
                raise
            except ValueError as exc:
                if not interactive or read_prompt is None:
                    raise
                if presentation is None:
                    separator = "\n" if status.isatty() else ""
                    print(separator + terminal_text(str(exc)), file=status, flush=True)
                else:
                    presentation.notice(str(exc), mark="!")
            finally:
                if presentation is not None:
                    presentation.end()
        if not interactive:
            return


class Handler(BaseHTTPRequestHandler):
    server_version = "OrionekoXHarnessBridge/" + BRIDGE_VERSION
    protocol_version = "HTTP/1.1"

    @property
    def bridge(self) -> Bridge:
        return self.server.bridge  # type: ignore[attr-defined]

    def log_message(self, fmt, *args):
        if getattr(self, "path", "").startswith("/v1/pairing"):
            return
        log(f"http {self.address_string()} {fmt % args}")

    def send_json(self, code: int, obj: dict) -> None:
        data = json.dumps(obj, ensure_ascii=False).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(data)

    def authorized(self) -> bool:
        header = self.headers.get("Authorization", "")
        if not header.startswith("Bearer "):
            return False
        token = header[7:]
        if hmac.compare_digest(token.encode("utf-8"), self.bridge.token.encode("utf-8")):
            return True
        if not self.bridge.device_pairing.authorizes(token):
            return False
        sess = self.requested_session()
        return sess is None or not sess.gui_share_only

    def requested_session(self):
        match = SESSION_ROUTE.match(self.path)
        return self.bridge.registry.get(match[1]) if match else None

    def owner_bearer(self):
        authorization = self.headers.get_all("Authorization", [])
        return (len(authorization) == 1
                and hmac.compare_digest(authorization[0].encode(), b"Bearer " + self.bridge.token.encode()))

    def gui_share_owner(self):
        return (self.bridge.args.managed_sharing and not self.server.sharing
                and self.server.server_address[0] == "127.0.0.1" and self.owner_bearer())

    def terminal_origin(self):
        authorization = self.headers["Authorization"]
        if getattr(self.bridge.args, "project_daemon", False) and not self.owner_bearer():
            digest = self.bridge.device_pairing.gui_origin_digest(authorization[7:]).hex()
        else:
            digest = hashlib.sha256(authorization.encode()).hexdigest()
        return "terminal:" + digest

    def read_body(self, limit=MAX_BODY) -> dict:
        try:
            length = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            raise ValueError("invalid Content-Length")
        if length <= 0:
            return {}
        if length > limit:
            self.close_connection = True
            raise ValueError("request body too large")
        return self.json_object(self.rfile.read(length))

    @staticmethod
    def json_object(raw):
        try:
            obj = json.loads(raw)
        except Exception:
            raise ValueError("invalid JSON body")
        if not isinstance(obj, dict):
            raise ValueError("JSON body must be an object")
        return obj

    def read_gui_chunks(self, length, deadline):
        while length:
            try:
                remaining = deadline - time.monotonic()
                if remaining <= 0:
                    raise TimeoutError
                self.connection.settimeout(min(15, remaining))
                chunk = self.rfile.read1(min(65536, length))
            except TimeoutError:
                raise SessionOperationError(408, "gui_attachment_timeout", "attachment transfer timed out") from None
            if not chunk:
                raise SessionOperationError(400, "gui_attachment_invalid", "attachment transfer ended early")
            length -= len(chunk)
            yield chunk

    def receive_gui_turn(self, alias, token):
        limit = 3 * Continuations.text_limit + 64 * 1024
        if self.headers.get_content_type() != "application/octet-stream":
            body = self.read_body(limit)
            return self.bridge.start_gui_continuation(alias, body, device_token=token), body["receipt"]
        self.close_connection = True
        lengths = self.headers.get_all("Content-Length", [])
        prefixes = self.headers.get_all("X-Ox-Input-Bytes", [])
        if (self.headers.get("Transfer-Encoding") or len(lengths) != 1 or len(prefixes) != 1
                or not all(re.fullmatch(r"[0-9]{1,10}", value) for value in (lengths[0], prefixes[0]))):
            raise ValueError("invalid attachment frame length")
        content, prefix = int(lengths[0]), int(prefixes[0])
        size = content - prefix
        if not 0 < prefix <= limit or size <= 0:
            raise ValueError("invalid attachment frame")
        if size > GuiShare.attachment_limit:
            raise SessionOperationError(413, "gui_attachment_too_large", "attachment exceeds the handoff size limit")
        deadline = time.monotonic() + 120
        body = self.json_object(b"".join(self.read_gui_chunks(prefix, deadline)))
        replay = self.bridge.start_gui_continuation(alias, body, chunks=self.read_gui_chunks(size, deadline),
                                                    attachment_bytes=size, device_token=token)
        return replay, body["receipt"]

    def gui_replay_events(self, alias, receipt, token, replay, lines):
        for line in lines:
            try:
                with self.bridge.gui_share_lock:
                    origin = self.bridge.device_pairing.gui_origin_digest(token)
                    share, _ = self.bridge.checked_gui_share(alias, receipt)
                    approvals = replay.gui_approval_for(alias, origin) is not None
                    pending_approval_origin = functools.partial(
                        self.bridge.gui_replay_pending_approval_origin, share.sid, replay)
                    projected = gui_continuation_event(alias, line, approvals=approvals,
                                                       pending_approval_origin=pending_approval_origin)
            except SessionOperationError:
                return
            yield projected

    def peer_closed(self):
        if self.server.transport_closing:
            return True
        try:
            readable, _, _ = select.select([self.connection], [], [], 0)
            return bool(readable and not self.connection.recv(1, socket.MSG_PEEK))
        except (OSError, ValueError):
            return True

    def send_gui_activity(self, alias, token):
        self.close_connection = True
        self.connection.settimeout(5)
        try:
            if self.headers.get("Transfer-Encoding"):
                raise ValueError("invalid GUI activity request")
            body = self.read_body(2048)
            page = self.bridge.gui_share_activity(
                alias, body, device_token=token, peer_closed=self.peer_closed)
            self.send_json(200, page)
        except (ClientDisconnected, ConnectionError, TimeoutError):
            pass

    def send_backend_discovery(self):
        if not self.bridge.backend_diagnostic_slots.acquire(blocking=False):
            self.send_json(429, {"ok": False, "code": "backend_diagnostics_busy",
                                 "error": "backend diagnostics are busy"})
            return
        try:
            discovery = backend_discovery(self.peer_closed)
            if not self.peer_closed():
                self.send_json(200, discovery)
        except (ClientDisconnected, ConnectionError):
            pass
        finally:
            self.bridge.backend_diagnostic_slots.release()

    def stream_gui_attachment(self, alias, body, token):
        self.close_connection = True
        with self.bridge.gui_share_attachment(alias, body, device_token=token) as (asset, snapshot):
            self.connection.settimeout(5)
            self.send_response(200)
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("Content-Length", str(asset["bytes"]))
            self.send_header("X-Ox-SHA256", asset["sha256"])
            self.send_header("Cache-Control", "no-store")
            self.send_header("Connection", "close")
            self.end_headers()
            try:
                for part in iter(lambda: snapshot.read(65536), b""):
                    with self.bridge.gui_share_lock:
                        self.bridge.checked_gui_share(alias, body["receipt"], device_token=token)
                    self.wfile.write(part)
            except (SessionOperationError, OSError):
                return

    def path_id(self) -> str | None:
        m = re.match(r"^/v1/sessions/([^/]+)(?:/(turns|compact))?$", self.path)
        if not m:
            return None
        return m.group(1)

    def do_HEAD(self):
        matched = re.fullmatch(r"/v1/sessions/(oxs_[0-9a-f]{16})/continuations", self.path)
        if matched is None:
            self.send_error(501, "Unsupported method ('HEAD')")
            return
        if not self.authorized():
            code, head = 401, None
        elif self.bridge.registry.get(matched[1]) is None:
            code, head = 404, None
        else:
            try:
                with self.bridge.continuations.connection() as db:
                    head = self.bridge.continuations.head(db, matched[1])
                code = 200
            except SessionOperationError as error:
                code, head = error.status, None
        self.send_response(code)
        self.send_header("Content-Length", "0")
        self.send_header("Cache-Control", "no-store")
        if head is not None:
            self.send_header("X-Ox-Continuation-Seq", str(head))
        self.end_headers()

    def do_GET(self):
        if self.path.startswith("/v1/local-host?") and self.server.project_host:
            self.close_connection = True
            nonce = re.fullmatch(r"/v1/local-host\?nonce=([a-f0-9]{32})", self.path)
            if nonce:
                self.send_json(200, {"proof": project_proof(self.bridge.token, nonce[1])})
            else:
                self.send_json(400, {"ok": False, "code": "invalid_nonce"})
            return
        if self.path == "/v1/gui-link":
            self.handle_gui_link()
            return
        publication = GUI_SHARE_PATH.fullmatch(self.path)
        if publication:
            if not self.authorized():
                self.send_json(401, {"ok": False, "code": "unauthorized"})
                return
            if not self.gui_share_owner():
                self.send_json(403, {"ok": False, "code": "local_owner_required"})
                return
            native = self.headers.get_all("X-Ox-Expected-Native-Session", [])
            if len(native) > 1 or (native and not NATIVE_ID_RE.fullmatch(native[0])):
                self.send_json(400, {"ok": False, "code": "invalid_native_identity"})
                return
            status = self.bridge.gui_share_status(publication[1], native[0] if native else None)
            self.send_json(200, {"ok": True, "share": status})
            return
        if self.path == "/v1/gui-shares":
            if not self.server.sharing or not self.authorized():
                self.send_json(403, {"ok": False, "code": "device_sharing_required"})
                return
            try:
                self.send_json(200, {"ok": True, "sessions": self.bridge.list_gui_shares()})
            except SessionOperationError as exc:
                self.send_json(exc.status, {"ok": False, "code": exc.code, "error": str(exc)})
            return
        url = urllib.parse.urlsplit(self.path)
        if url.path == "/v1/host-identity":
            token = self.headers.get("Authorization", "").removeprefix("Bearer ")
            if not self.authorized() or not self.bridge.device_pairing.authorizes(token):
                self.send_json(401, {"ok": False, "code": "unauthorized"})
                return
            challenge = re.fullmatch(r"nonce=([0-9a-f]{64})", url.query)
            if challenge is None:
                self.send_json(400, {"ok": False, "code": "invalid_nonce"})
                return
            site = self.server.tailscale_site
            if site:
                address, port, mount = site
                endpoint = f"https://{address}{'' if port == 443 else f':{port}'}{mount}"
            else:
                address, port = self.connection.getsockname()[:2]
                endpoint = f"http://{shared_host_name(address)}{'' if port == 80 else f':{port}'}"
            proof = self.bridge.continuity.sign(f"ox-host-continuity-v1:{challenge[1]}:{token}:{endpoint}".encode("ascii"))
            if not proof:
                self.send_json(503, {"ok": False, "code": "host_identity_unavailable"})
                return
            self.send_json(200, {"ok": True, "proof": proof})
            return
        sync = re.fullmatch(r"/v1/sessions/(oxs_[0-9a-f]{16})/continuations", url.path)
        if sync:
            if not self.authorized():
                self.send_json(401, {"ok": False, "error": "unauthorized"})
                return
            sess = self.bridge.registry.get(sync[1])
            after = re.fullmatch(r"after=([0-9]{1,12})", url.query or "after=0")
            if sess is None:
                self.send_json(404, {"ok": False, "error": "session not found"})
            elif not after:
                self.send_json(400, {"ok": False, "error": "invalid continuation cursor"})
            else:
                try:
                    self.send_json(200, self.bridge.continuation_page(
                        sess, int(after[1]), local_attachments=self.gui_share_owner(),
                        terminal_origin=self.terminal_origin(),
                    ))
                except SessionOperationError as error:
                    self.send_json(error.status, {"ok": False, "code": error.code, "error": str(error)})
            return
        turn = TURN_REPLAY_ROUTE.fullmatch(url.path)
        if turn:
            if not self.authorized():
                self.send_json(401, {"ok": False, "error": "unauthorized"})
                return
            if url.query == "result=1":
                try:
                    replay = self.bridge.replay(turn[1], turn[3], by_request=turn[2] == "turn-requests",
                                                read_store=True, include_events=False)
                    saved = self.bridge.continuations.persisted_turn(turn[1], turn[3]) if turn[2] == "turns" else None
                    if replay is None and saved is None:
                        self.send_json(404, {"ok": False, "code": "turn_not_found", "error": "turn not found"})
                    else:
                        self.send_json(200, {
                            "ok": True,
                            "persisted_only": replay is None,
                            "replay_available": replay is not None,
                            "replay_scope": "live_events" if replay is not None else "persisted_result_only",
                            "turn": saved or {"turn_id": replay.id, "status": "completed" if replay.finished_at is not None else "running"},
                        })
                except SessionOperationError as exc:
                    self.send_json(exc.status, {"ok": False, "code": exc.code, "error": str(exc)})
                return
            cursor = re.fullmatch(r"after=([0-9]{1,12})", url.query)
            if cursor is None:
                self.send_json(400, {"ok": False, "error": "invalid event cursor"})
                return
            try:
                replay = self.bridge.replay(turn[1], turn[3], by_request=turn[2] == "turn-requests",
                                            read_store=True)
                if replay is None:
                    saved = self.bridge.continuations.persisted_turn(turn[1], turn[3]) if turn[2] == "turns" else None
                    if saved is not None:
                        self.send_json(410, {
                            "ok": False,
                            "code": "turn_persisted_only",
                            "error": "event replay unavailable; persisted turn result is available",
                            "persisted_only": True,
                            "replay_available": False,
                            "replay_scope": "persisted_result_only",
                            "turn": saved,
                        })
                    else:
                        self.send_json(404, {"ok": False, "code": "turn_not_found", "error": "turn not found"})
                else:
                    self.stream_replay(replay, int(cursor[1]))
            except SessionOperationError as exc:
                self.send_json(exc.status, {"ok": False, "code": exc.code, "error": str(exc)})
            return
        upload = re.fullmatch(r"/v1/sessions/([^/]+)/attachments/([0-9a-f]{64})", url.path)
        if upload:
            if not self.authorized():
                self.send_json(401, {"ok": False, "error": "unauthorized"})
                return
            sess = self.bridge.registry.get(upload[1])
            if sess is None:
                self.send_json(404, {"ok": False, "error": "session not found"})
                return
            try:
                attachment = self.bridge.uploaded(sess, upload[2])
                if attachment is None:
                    self.send_json(404, {"ok": False, "error": "attachment not found"})
                    return
                query = urllib.parse.parse_qs(url.query)
                wants_raw = (
                    query.get("raw") == ["1"]
                    or query.get("download") == ["1"]
                    or "application/octet-stream" in self.headers.get("Accept", "")
                )
                path = attachment.pop("path", None)
                if wants_raw and path:
                    data = Path(path).read_bytes()
                    self.send_response(200)
                    self.send_header("Content-Type", attachment["mime"])
                    self.send_header("Content-Length", str(len(data)))
                    self.send_header("X-Ox-Attachment-Name", urllib.parse.quote(attachment["name"], safe=""))
                    self.send_header("X-Ox-Attachment-Bytes", str(attachment["bytes"]))
                    self.send_header("X-Ox-Attachment-Sha256", attachment["sha256"])
                    self.send_header("X-Ox-Session-Id", sess.id)
                    self.end_headers()
                    self.wfile.write(data)
                    return
                self.send_json(200, {"ok": True, "attachment": attachment})
            except ValueError as exc:
                self.send_json(409, {"ok": False, "error": str(exc)})
            return

        if self.path in ("/v1/backends", "/v1/workspaces"):
            if not self.authorized():
                self.send_json(401, {"ok": False, "error": "unauthorized"})
                return
            if self.path == "/v1/workspaces":
                self.send_json(200, {"ok": True, "workspaces": self.bridge.configured_workspaces()})
            elif self.headers.get("X-Ox-Backend-Diagnostics") == "1":
                self.send_backend_discovery()
            else:
                self.send_json(200, {"ok": True, "backends": installed_backends()})
            return
        if self.path == "/v1/health":
            if not self.authorized():
                self.send_json(401, {"ok": False, "error": "unauthorized"})
                return
            self.send_json(200, self.bridge.health(
                self.headers.get("X-Ox-Health-Harness"),
                probe_startup=self.headers.get("X-Ox-Health-Probe") != "capabilities",
                probe_login=self.headers.get("X-Ox-Health-Auth") == "status"))
            return
        m = re.match(r"^/v1/sessions/([^/]+)/context$", self.path)
        if m:
            if not self.authorized():
                self.send_json(401, {"ok": False, "error": "unauthorized"})
                return
            sess = self.bridge.registry.get(m.group(1))
            if not sess:
                self.send_json(404, {"ok": False, "error": "session not found"})
                return
            try:
                self.send_json(200, self.bridge.context(sess))
            except SessionOperationError as exc:
                self.send_json(exc.status, {"ok": False, "code": exc.code, "error": str(exc)})
            return
        sid = self.path_id()
        if sid:
            if not self.authorized():
                self.send_json(401, {"ok": False, "error": "unauthorized"})
                return
            sess = self.bridge.registry.get(sid)
            if not sess:
                self.send_json(404, {"ok": False, "error": "session not found"})
                return
            self.send_json(200, {"ok": True, "session": self.bridge.session_info(sess)})
            return
        self.send_json(404, {"ok": False, "error": "not found"})

    def do_PUT(self):
        self.close_connection = True
        if not self.authorized():
            self.send_json(401, {"ok": False, "error": "unauthorized"})
            return
        try:
            match = re.fullmatch(r"/v1/sessions/([^/]+)/attachments/([0-9a-f]{64})", self.path)
            if match is None:
                self.send_json(404, {"ok": False, "error": "not found"})
                return
            with ExitStack() as guard:
                stamp = self.headers.get("X-Ox-Terminal-Receipt")
                if stamp is not None:
                    sess = guard.enter_context(self.bridge.session_operation(match[1]))
                    self.bridge.check_terminal_receipt(sess, stamp)
                else:
                    sess = self.bridge.registry.get(match[1])
                if sess is None:
                    self.send_json(404, {"ok": False, "error": "session not found"})
                    return
                size = int(self.headers.get("Content-Length", "0"))
                self.connection.settimeout(120)
                attachment = self.bridge.upload(sess, match[2], self.rfile, size,
                        self.headers.get("X-Ox-SHA256", ""),
                        urllib.parse.unquote(self.headers.get("X-Ox-Name", ""), errors="strict"),
                        self.headers.get("X-Ox-Mime", ""), self.headers.get("X-Ox-Kind", ""), self.headers.get("X-Ox-Source", ""))
            self.send_json(201, {"ok": True, "attachment": attachment})
        except SessionOperationError as exc:
            self.send_json(exc.status, {"ok": False, "code": exc.code, "error": str(exc)})
        except (ValueError, UnicodeError) as exc:
            self.send_json(400, {"ok": False, "error": str(exc)})
        except (BrokenPipeError, ConnectionResetError):
            pass
        except Exception as exc:
            self.send_json(500, {"ok": False, "error": type(exc).__name__})

    def redeem_device(self):
        self.close_connection = True
        try:
            if self.headers.get_content_type() != "application/json" or self.headers.get("Transfer-Encoding"):
                raise ValueError("invalid pairing request")
            self.connection.settimeout(5)
            route = None
            if self.server.sharing:
                route = "tailscale" if self.server.tailscale_site is not None else "lan"
            result = self.bridge.device_pairing.redeem(self.read_body(2048), route=route)
            self.send_json(201, result)
        except SessionOperationError as exc:
            self.send_json(exc.status, {"ok": False, "code": exc.code, "error": str(exc)})
        except (ValueError, TimeoutError):
            self.send_json(400, {"ok": False, "code": "invalid_pairing_request",
                                 "error": "Enter a six-digit code and a device name"})
        except ConnectionError:
            pass

    def handle_gui_link(self):
        self.close_connection = True
        if not self.server.sharing or not self.bridge.args.managed_sharing:
            self.send_json(403, {"ok": False, "code": "device_sharing_required"})
            return
        token = self.headers["Authorization"][7:]
        pairing = self.bridge.device_pairing
        try:
            self.connection.settimeout(5)
            if self.command == "GET":
                key = self.bridge.continuity.public_key()
                if not key:
                    raise SessionOperationError(503, "host_identity_unavailable", "Host identity is unavailable")
                self.send_json(200, {**pairing.gui_link_status(token), "continuity_public_key": key})
                return
            if (self.headers.get_content_type() != "application/json" or self.headers.get("Transfer-Encoding")
                    or len(self.headers.get_all("Content-Length", [])) != 1):
                raise ValueError("invalid GUI link request")
            accept = self.path == "/v1/gui-link/accept"
            field, pattern = (("link_ticket", pairing.link_ticket_pattern) if accept
                              else ("alternate_id", pairing.id_pattern))
            body = self.read_body(2048)
            value = body.get(field)
            if set(body) != {field} or not isinstance(value, str) or not pattern.fullmatch(value):
                raise ValueError("invalid GUI link request")
            with self.bridge.gui_share_lock:
                if accept:
                    result = pairing.accept_gui_link(token, value)
                elif self.command == "DELETE":
                    result = pairing.delete_gui_link(token, value)
                else:
                    result = pairing.issue_gui_link(token, value)
            if accept or self.command == "DELETE":
                self.bridge.notify_gui_activity()
            self.send_json(200, result)
        except SessionOperationError as exc:
            self.send_json(exc.status, {"ok": False, "code": exc.code, "error": str(exc)})
        except (ValueError, TimeoutError):
            self.send_json(400, {"ok": False, "code": "invalid_gui_link_request", "error": "invalid GUI link request"})
        except ConnectionError:
            pass

    def do_POST(self):
        if self.path == "/v1/local-host" and self.server.project_host:
            self.close_connection = True
            if not self.gui_share_owner():
                self.send_json(403, {"ok": False, "code": "local_owner_required"})
                return
            try:
                self.connection.settimeout(5)
                body = self.read_body(256 * 1024)
                self.send_json(200, self.server.project_host.command(body))
            except SessionOperationError as exc:
                self.send_json(exc.status, {"ok": False, "code": exc.code, "error": str(exc)})
            except (ValueError, OSError):
                self.send_json(400, {"ok": False, "code": "invalid_request"})
            return
        if self.path == "/v1/pairing/redeem":
            self.redeem_device()
            return
        if self.path in ("/v1/gui-link", "/v1/gui-link/accept"):
            self.handle_gui_link()
            return
        if not self.authorized():
            self.close_connection = True
            self.send_json(401, {"ok": False, "error": "unauthorized"})
            return
        try:
            publication = GUI_SHARE_PATH.fullmatch(self.path)
            if publication:
                if not self.gui_share_owner():
                    self.close_connection = True
                    raise SessionOperationError(403, "local_owner_required", "use the local Host owner credential")
                body = self.read_body(2048 + GuiShare.recent_bytes)
                session = self.bridge.publish_gui_share(publication[1], body)
                self.send_json(201, {"ok": True, "session": session})
                return
            continuation = GUI_SHARED_SESSION_PATH.fullmatch(self.path)
            if continuation:
                if not self.server.sharing:
                    self.close_connection = True
                    raise SessionOperationError(403, "device_sharing_required", "use the paired project endpoint")
                alias, action = continuation.groups()
                token = self.headers["Authorization"][7:]
                if action == "gui-history":
                    self.send_json(200, self.bridge.gui_share_history(alias, self.read_body(2048),
                                                                    device_token=token))
                    return
                if action == "gui-activity":
                    self.send_gui_activity(alias, token)
                    return
                if action == "gui-attachment":
                    self.stream_gui_attachment(alias, self.read_body(2048), token)
                    return
                if action == "gui-permission":
                    self.send_json(200, self.bridge.decide_gui_permission(alias, self.read_body(2048),
                                                                        device_token=token))
                    return
                if action == "gui-replay":
                    body = self.read_body(2048)
                    replay = self.bridge.gui_share_replay(alias, body, device_token=token)
                    receipt = body["receipt"]
                else:
                    replay, receipt = self.receive_gui_turn(alias, token)
                with replay.listen(0, keep_alive=not replay.gui_owner) as lines:
                    self.send_event_stream(self.gui_replay_events(alias, receipt, token, replay, lines),
                                           turn_id=replay.id)
                return
            native = re.fullmatch(r"/v1/backends/([a-z]+)/native-sessions/(capabilities|list|preview|adopt)", self.path)
            if native:
                body = self.read_body(8192)
                self.send_json(200, self.bridge.native_workspace_request(*native.groups(), body,
                                                                        device=not self.owner_bearer()))
                return
            sync = re.fullmatch(r"/v1/sessions/(oxs_[0-9a-f]{16})/continuations", self.path)
            if sync:
                body = self.read_body(3 * Continuations.text_limit + 64 * 1024)
                replay = self.bridge.start_continuation(sync[1], body)
                self.stream_replay(replay, 0)
                return
            watch = WATCH_PATH.fullmatch(self.path)
            if watch:
                self.read_body(1024)
                self.send_json(200, self.bridge.issue_watch(*watch.groups()))
                return
            catalog = re.fullmatch(r"/v1/backends/([a-z]+)/models", self.path)
            if catalog:
                body = self.read_body(8192)
                cwd = body.get("cwd", "")
                if not isinstance(cwd, str):
                    raise ValueError("invalid working directory")
                cwd = self.bridge.check_cwd(cwd)
                if not self.bridge.catalog_slots.acquire(blocking=False):
                    raise SessionOperationError(429, "catalog_busy", "model catalog is busy")
                try:
                    models = backend_models(catalog[1], cwd)
                except TimeoutError:
                    raise SessionOperationError(504, "catalog_timeout", "CLI model lookup timed out")
                except (OSError, EOFError, ValueError):
                    raise SessionOperationError(502, "catalog_error", "CLI could not provide its model catalog")
                finally:
                    self.bridge.catalog_slots.release()
                self.send_json(200, {"ok": True, "backend": catalog[1], "models": models})
                return
            if self.path == "/v1/watch":
                body = self.read_body(1024)
                code = body.get("code")
                after = body.get("after", 0)
                final_tail = body.get("final_tail", False)
                if not isinstance(code, str) or not re.fullmatch(r"[A-Z2-7]{12}", code):
                    raise ValueError("invalid viewing code")
                if type(after) is not int or not 0 <= after < 10**12 or type(final_tail) is not bool:
                    raise ValueError("invalid event position")
                replay = self.bridge.find_watch(code, shared=self.server.sharing)
                with replay.watch(code, after, final_tail=final_tail) as lines:
                    self.send_event_stream(lines)
                return
            permission = re.fullmatch(r"/v1/sessions/([^/]+)/permissions/([a-f0-9]{32})", self.path)
            if permission:
                sess = self.bridge.registry.get(permission[1])
                if sess is None:
                    self.close_connection = True
                    self.send_json(404, {"ok": False, "error": "session not found"})
                    return
                choice = self.read_body().get("decision")
                if choice not in ("allow_once", "reject"):
                    raise ValueError("invalid permission decision")
                decided = self.bridge.decide_permission(sess, permission[2], choice)
                self.send_json(200 if decided else 409, {"ok": decided})
                return
            if self.path == "/v1/sessions":
                body = self.read_body()
                if "provider_profile" in body and not self.gui_share_owner():
                    raise SessionOperationError(403, "profile_local_only", "请在桌面项目中选择 Provider 配置。")
                sess = self.bridge.create_session(body)
                log(f"session created {sess.id} harness={sess.harness} cwd={sess.cwd}")
                self.send_json(201, {"ok": True, "session": self.bridge.session_info(sess)})
                return
            m = re.match(r"^/v1/sessions/([^/]+)/(turns|compact)$", self.path)
            if not m:
                self.send_json(404, {"ok": False, "error": "not found"})
                return
            sid, action = m.group(1), m.group(2)
            body = self.read_body()
            if action == "turns" and body.get("text") is not None and str(body["text"]).strip():
                request_ids = self.headers.get_all("X-Ox-Turn-Request-Id", [])
                if request_ids and (len(request_ids) != 1 or not re.fullmatch(r"[a-f0-9]{32}", request_ids[0])):
                    raise ValueError("invalid turn request ID")
                request_id = request_ids[0] if request_ids else None
                if (self.headers.get_all("X-Ox-Gui-Owner-Turn", []) == ["1"]
                        and self.gui_share_owner()):
                    replay = self.bridge.start_gui_owner_turn(sid, body, request_id=request_id)
                    if replay is not None:
                        self.stream_replay(replay, 0)
                        return
                received = (getattr(self.bridge.args, "project_daemon", False) and
                            "terminal_receipt" in body)
                if request_id is not None or self.server.sharing or body.get("resume_event_stream") is True or received:
                    replay = self.bridge.start_replay(sid, body, request_id=request_id,
                                                      terminal_origin=self.terminal_origin() if received else None)
                    self.stream_replay(replay, 0)
                    return
            with self.bridge.session_operation(sid) as sess:
                if action == "compact":
                    if "terminal_receipt" in body:
                        self.bridge.check_terminal_receipt(sess, body["terminal_receipt"])
                    result = self.bridge.compact(sess)
                    result["session"] = self.bridge.session_info(sess)
                    self.send_json(200, result)
                elif body.get("text") is None or not str(body.get("text")).strip():
                    self.send_json(400, {"ok": False, "error": "text is required"})
                else:
                    self.bridge.verify_terminal_receiver(sess, body)
                    self.stream_turn(sess, body)
            return
        except SessionOperationError as exc:
            self.send_json(exc.status, {"ok": False, "code": exc.code, "error": str(exc)})
        except ValueError as exc:
            self.send_json(400, {"ok": False, "error": str(exc)})
        except ConnectionError:
            pass
        except Exception as exc:
            traceback.print_exc()
            try:
                if GUI_SHARED_SESSION_PATH.fullmatch(self.path):
                    self.send_json(500, {"ok": False, "code": "gui_continuation_failed"})
                else:
                    self.send_json(500, {"ok": False, "error": f"{type(exc).__name__}: {exc}"})
            except Exception:
                pass

    def stream_replay(self, replay, after):
        with replay.listen(after) as lines:
            if replay.gui_approval is not None:
                lines = (local_gui_replay_event(line) for line in lines)
            self.send_event_stream(lines, turn_id=replay.id)

    def send_event_stream(self, lines, turn_id=None):
        try:
            self.connection.settimeout(5)
            self.send_response(200)
            self.send_header("Content-Type", "application/x-ndjson; charset=utf-8")
            self.send_header("Cache-Control", "no-store")
            self.send_header("X-Accel-Buffering", "no")
            self.send_header("Connection", "close")
            if turn_id is not None:
                self.send_header("X-Ox-Turn-Id", turn_id)
            self.end_headers()
            self.close_connection = True
            for line in lines:
                self.wfile.write(line)
                self.wfile.flush()
        except (ConnectionError, TimeoutError):
            self.close_connection = True

    def stream_turn(self, sess: Session, body: dict) -> None:
        self.send_response(200)
        self.send_header("Content-Type", "application/x-ndjson; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Accel-Buffering", "no")
        self.send_header("Connection", "close")
        self.end_headers()
        self.close_connection = True
        events = 0

        def keep_alive():
            # NDJSON clients skip empty lines. Writing periodically lets the
            # bridge detect a closed socket while a CLI is waiting for output.
            try:
                self.wfile.write(b"\n")
                self.wfile.flush()
            except ConnectionError as exc:
                raise ClientDisconnected from exc

        try:
            with closing(self.bridge.run_turn(sess, body, on_idle=keep_alive)) as stream:
                for event in stream:
                    events += 1
                    line = json.dumps(event, ensure_ascii=False) + "\n"
                    self.wfile.write(line.encode())
                    self.wfile.flush()
            log(f"turn session={sess.id} harness={sess.harness} events={events}")
        except (ClientDisconnected, ConnectionError):
            log(f"turn client disconnected session={sess.id} after {events} events")
        except Exception as exc:
            traceback.print_exc()
            try:
                self.wfile.write((json.dumps(
                    {"type": "error", "session_id": sess.id,
                     "message": f"{type(exc).__name__}: {exc}"}) + "\n").encode())
                self.wfile.flush()
            except Exception:
                pass

    def do_DELETE(self):
        if self.path == "/v1/gui-link":
            self.handle_gui_link()
            return
        if not self.authorized():
            self.send_json(401, {"ok": False, "error": "unauthorized"})
            return
        publication = GUI_SHARE_PATH.fullmatch(self.path)
        if publication:
            if not self.gui_share_owner():
                self.send_json(403, {"ok": False, "code": "local_owner_required"})
            else:
                self.bridge.revoke_gui_share(publication[1])
                self.send_json(200, {"ok": True})
            return
        watch = WATCH_PATH.fullmatch(self.path)
        if watch:
            replay = self.bridge.replay(*watch.groups())
            if replay is None:
                self.send_json(404, {"ok": False, "error": "turn not found"})
            else:
                replay.revoke_watch()
                self.send_json(200, {"ok": True})
            return
        turn = TURN_REPLAY_ROUTE.fullmatch(self.path)
        if turn:
            try:
                replay = self.bridge.replay(turn[1], turn[3], by_request=turn[2] == "turn-requests",
                                            read_store=True, include_events=False)
                if replay is None:
                    self.send_json(404, {"ok": False, "error": "turn not found"})
                elif replay.request_stop():
                    if self.headers.get("X-Ox-Cancel-Detail") == "1":
                        self.send_json(200, {"ok": True, "state": "cancel_accepted", "stopped": False})
                    else:
                        self.send_json(200, {"ok": True})
                else:
                    self.send_json(409, {"ok": False, "code": "turn_already_finished"})
            except SessionOperationError as exc:
                self.send_json(exc.status, {"ok": False, "code": exc.code, "error": str(exc)})
            return
        sid = self.path_id()
        if not sid:
            self.send_json(404, {"ok": False, "error": "not found"})
            return
        try:
            with self.bridge.session_operation(sid):
                with self.bridge.continuations.removing(sid):
                    self.bridge.registry.delete(sid)
            with self.bridge.replay_lock:
                for (owner, _), replay in self.bridge.replays.items():
                    if owner == sid:
                        replay.revoke_watch()
            self.send_json(200, {"ok": True, "deleted": sid})
        except SessionOperationError as exc:
            self.send_json(exc.status, {"ok": False, "code": exc.code, "error": str(exc)})


class SharedHandler(Handler):
    def handle_expect_100(self):
        # Defer the interim response until this listener has validated the request.
        return True

    def reject_request(self, status, code):
        self.close_connection = True
        if self.command == "HEAD":
            self.send_response(status)
            self.send_header("Content-Length", "0")
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
        else:
            self.send_json(status, {"ok": False, "code": code, "error": code})
        return False

    def parse_request(self):
        self.device_authorized = False
        if not super().parse_request():
            return False
        tailscale_site = self.server.tailscale_site
        if tailscale_site is not None:
            # Serve strips incoming identity headers before adding the tailnet user's
            # identity. The dedicated proxy target listens only on loopback.
            identity = self.headers.get_all("Tailscale-User-Login", [])
            if (len(identity) != 1 or not identity[0].strip() or len(identity[0]) > 1024
                    or not identity[0].isascii() or not identity[0].isprintable()
                    or "," in identity[0] or "Tailscale-Funnel-Request" in self.headers):
                return self.reject_request(403, "tailscale_identity_required")
            address, port, _ = tailscale_site
            scheme, default_port = "https", 443
        else:
            address, port = self.server.server_address[:2]
            scheme, default_port = "http", 80
        host_name = shared_host_name(address)
        authorities = {f"{host_name}:{port}"}
        if port == default_port:
            authorities.add(host_name)
        host = self.headers.get_all("Host", [])
        origin = self.headers.get_all("Origin", [])
        target = self.requestline.split()[1]
        if (len(host) != 1 or host[0] not in authorities or len(origin) > 1
                or (origin and origin[0] != f"{scheme}://{host[0]}")
                or not target.startswith("/") or target.startswith("//") or "\\" in target):
            return self.reject_request(400, "invalid_share_request")

        # Pairing clients submit a code without a bearer. All other routes must
        # authenticate with a device token, independently of the local listener.
        authorization = self.headers.get_all("Authorization", [])
        pairing = self.command == "POST" and self.path == "/v1/pairing/redeem"
        if pairing:
            if authorization:
                return self.reject_request(401, "unauthorized")
        else:
            if len(authorization) != 1 or not authorization[0].startswith("Bearer "):
                return self.reject_request(401, "unauthorized")
            token = authorization[0][7:]
            if (hmac.compare_digest(token.encode("utf-8"), self.bridge.token.encode("utf-8"))
                    or not self.bridge.device_pairing.authorizes(token)):
                return self.reject_request(401, "unauthorized")
            self.device_authorized = True
            sess = self.requested_session()
            if sess is not None:
                if sess.gui_share_only:
                    return self.reject_request(404, "session_not_found")
                try:
                    self.bridge.check_shared_session(sess)
                except SessionOperationError as exc:
                    return self.reject_request(exc.status, exc.code)

        if (self.headers.get("Expect", "").lower() == "100-continue"
                and self.request_version >= "HTTP/1.1"):
            self.send_response_only(100)
            self.end_headers()
        return True

    def authorized(self):
        return self.device_authorized


class BridgeHTTPServer(ThreadingHTTPServer):
    daemon_threads = True
    allow_reuse_address = os.name != "nt"
    allow_reuse_port = False

    def __init__(self, addr, bridge: Bridge, *, sharing=False, tailscale_site=None):
        if tailscale_site is not None and (not sharing or addr[0] != "127.0.0.1"):
            raise ValueError("Tailscale Serve requires a separate loopback sharing listener")
        if sharing and ":" in addr[0]:
            self.address_family = socket.AF_INET6
        self.bridge = bridge
        self.sharing = sharing
        self.tailscale_site = tailscale_site
        self.requests_changed = threading.Condition()
        self.open_requests = set()
        self.transport_closing = False
        self.project_host = None
        super().__init__(addr, SharedHandler if sharing else Handler)
        if not sharing:
            try:
                bridge.device_pairing.register_host(clear_sharing=bridge.args.managed_sharing)
            except SessionOperationError:
                log("local device pairing storage unavailable")
        self.next_history_cleanup = time.monotonic() + 60

    def service_actions(self):
        if not self.sharing and time.monotonic() >= self.next_history_cleanup:
            self.next_history_cleanup = time.monotonic() + 60
            try:
                self.bridge.continuations.sweep(self.bridge.registry)
            except SessionOperationError:
                log("turn history cleanup unavailable")

    def process_request(self, request, client_address):
        with self.requests_changed:
            if self.transport_closing or self.bridge.closing.is_set():
                self.shutdown_request(request)
                return
            self.open_requests.add(request)
        try:
            super().process_request(request, client_address)
        except BaseException:
            self.release_request(request)
            raise

    def release_request(self, request):
        with self.requests_changed:
            self.open_requests.discard(request)
            self.requests_changed.notify_all()

    def process_request_thread(self, request, client_address):
        token = _current_host.set(self.bridge)
        try:
            super().process_request_thread(request, client_address)
        finally:
            _current_host.reset(token)
            self.release_request(request)

    def close_transport(self):
        with self.requests_changed:
            self.transport_closing = True
            requests = tuple(self.open_requests)
        self.bridge.notify_gui_activity()
        super().server_close()
        for request in requests:
            try:
                request.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass

    def server_close(self):
        if self.sharing:
            self.close_transport()
            return
        bridge = self.bridge
        bridge.closing.set()
        self.close_transport()
        with bridge.replay_lock:
            replays = tuple(bridge.replays.values())
        for replay in replays:
            replay.request_stop()
        with bridge.permission_lock:
            for decision in bridge.pending_permissions.values():
                decision["event"].set()
        bridge.children.stop()
        bridge.opencode_server.stop_all()
        deadline = time.monotonic() + .6
        for replay in replays:
            with replay.changed:
                replay.changed.wait_for(lambda: replay.finished_at is not None,
                                        timeout=max(0, deadline - time.monotonic()))
        with self.requests_changed:
            self.requests_changed.wait_for(lambda: not self.open_requests,
                                           timeout=max(0, deadline - time.monotonic()))
        bridge.continuations.close()


# Private LAN and Tailscale addresses eligible for an explicit sharing listener.
MANAGED_SHARE_NETWORKS = tuple(
    ipaddress.IPv4Network((ipaddress.IPv4Address(bytes(octets)), length))
    for octets, length in (
        ((10, 0, 0, 0), 8), ((172, 16, 0, 0), 12),
        ((192, 168, 0, 0), 16), ((100, 64, 0, 0), 10),
    )
) + (ipaddress.IPv6Network("fd00::/8"),)
MANAGED_SHARE_TEST_NETWORK = ipaddress.IPv4Network("127.0.0.0/24")


def shared_host_name(address):
    return f"[{address}]" if ":" in address else address


def managed_share_address(value):
    if not isinstance(value, str) or "%" in value:
        return None
    try:
        address = ipaddress.ip_address(value)
    except ValueError:
        return None
    if any(address in network for network in MANAGED_SHARE_NETWORKS):
        return address
    # Separate local listener for integration testing. The owner stays on .1.
    if address in MANAGED_SHARE_TEST_NETWORK and 2 <= address.packed[-1] <= 254:
        return address
    return None


def assigned_share_address(address):
    # Check the interface even on systems configured to permit nonlocal binds.
    import ctypes

    class InterfaceAddress(ctypes.Structure):
        pass

    pointer = ctypes.POINTER(InterfaceAddress)
    InterfaceAddress._fields_ = [("next", pointer), ("name", ctypes.c_char_p),
                                ("flags", ctypes.c_uint), ("address", ctypes.c_void_p)]
    libc = ctypes.CDLL(None)
    libc.getifaddrs.argtypes = [ctypes.POINTER(pointer)]
    libc.getifaddrs.restype = ctypes.c_int
    libc.freeifaddrs.argtypes = [pointer]
    libc.freeifaddrs.restype = None
    first = pointer()
    if libc.getifaddrs(ctypes.byref(first)) != 0:
        raise OSError("could not read local network interfaces")
    try:
        entry = first
        while entry:
            item = entry.contents
            if item.address:
                family = ctypes.string_at(item.address, 2)
                # BSD (including macOS) stores the sockaddr length first.
                family = int.from_bytes(family, sys.byteorder) if sys.platform.startswith("linux") else family[1]
                if family == socket.AF_INET and address.version == 4:
                    if ctypes.string_at(item.address + 4, 4) == address.packed:
                        return True
                if family == socket.AF_INET6 and address.version == 6:
                    if ctypes.string_at(item.address + 8, 16) == address.packed:
                        return True
            entry = item.next
        return False
    finally:
        libc.freeifaddrs(first)


# Linux delivers the parent-death signal across exec, including on Host SIGKILL.
# Check the parent PID again to cover termination before prctl was installed.
TAILSCALE_FOREGROUND_RUNNER = """\
import ctypes
import os
import signal
import sys

PR_SET_PDEATHSIG = 1
if (ctypes.CDLL(None).prctl(PR_SET_PDEATHSIG, signal.SIGKILL, 0, 0, 0) != 0
        or os.getppid() != int(sys.argv[1])):
    sys.exit(1)
os.execv(sys.argv[2], sys.argv[2:])
"""


class ManagedTailscaleServe:
    address = ipaddress.IPv4Address("127.0.0.1")

    def __init__(self, binary, name, port, mount, local_port):
        self.binary = binary
        self.name = name
        self.port = port
        self.mount = mount
        self.local_port = local_port
        self.site = f"{name}:{port}"
        self.endpoint = f"https://{name if port == 443 else self.site}{mount}"
        self.proxy = f"http://{self.address}:{local_port}"
        self.process = None
        self.session = None

    @staticmethod
    def node(binary):
        try:
            code, status = tailscale_status_json(binary, "status", "--json", "--peers=false", timeout=2)
            name = tailscale_node(status, code)
        except ValueError:
            raise SessionOperationError(503, "tailscale_not_connected", "Tailscale is not connected") from None
        # CertDomains lists the names eligible for HTTPS certificate provisioning.
        domains = status.get("CertDomains")
        if not isinstance(domains, list) or not any(
                isinstance(domain, str) and domain.removesuffix(".").lower() == name for domain in domains):
            raise SessionOperationError(409, "tailscale_https_unavailable", "enable HTTPS certificates in Tailscale")
        return name

    @staticmethod
    def config(binary):
        try:
            code, config = tailscale_status_json(binary, "serve", "status", "--json", timeout=2)
            if code == 0:
                return tailscale_serve_layers(config)
        except ValueError:
            pass
        raise SessionOperationError(503, "tailscale_serve_failed", "could not read the Tailscale Serve configuration")

    @staticmethod
    def occupied(layer, port):
        key = str(port)
        return key in layer.get("TCP", {}) or any(
            site.rpartition(":")[2] == key for field in ("Web", "AllowFunnel") for site in layer.get(field, {})
        )

    @classmethod
    def select_port(cls, binary, choices):
        config, foreground = cls.config(binary)
        layers = (config, *foreground.values())
        for port in choices:
            if not any(cls.occupied(layer, port) for layer in layers):
                return port
        raise SessionOperationError(409, "tailscale_port_unavailable", "the Tailscale Serve ports are in use")

    def mapped_session(self):
        config, foreground = self.config(self.binary)
        matches = [(session, layer) for session, layer in foreground.items() if self.occupied(layer, self.port)]
        if self.occupied(config, self.port) or len(matches) > 1:
            raise SessionOperationError(409, "tailscale_port_unavailable", "the Tailscale Serve port is in use")
        if not matches:
            return None
        session, layer = matches[0]
        expected = {self.site: {"Handlers": {self.mount: {"Proxy": self.proxy}}}}
        if not session or layer.get("Web") != expected:
            raise SessionOperationError(409, "tailscale_port_unavailable", "the Tailscale Serve port is in use")
        try:
            if tailscale_serve_endpoint(self.name, config, self.address, self.local_port) == self.endpoint:
                return session
        except ValueError:
            pass
        raise SessionOperationError(503, "tailscale_serve_failed", "could not verify the private Tailscale Serve mapping")

    def start(self):
        try:
            self.process = subprocess.Popen(
                [sys.executable, "-I", "-c", TAILSCALE_FOREGROUND_RUNNER, str(os.getpid()), self.binary,
                 "serve", f"--https={self.port}", f"--set-path={self.mount}", self.proxy],
                stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                env=tailscale_cli_env(), start_new_session=True,
            )
        except OSError:
            raise SessionOperationError(503, "tailscale_serve_failed", "could not start Tailscale Serve") from None
        deadline = time.monotonic() + 5
        while self.process.poll() is None and time.monotonic() < deadline:
            session = self.mapped_session()
            if session is not None and self.process.poll() is None:
                self.session = session
                return
            time.sleep(.05)
        raise SessionOperationError(503, "tailscale_serve_failed", "could not start a private Tailscale Serve mapping")

    def valid(self):
        try:
            return (self.process.poll() is None and self.node(self.binary) == self.name
                    and self.mapped_session() == self.session and self.process.poll() is None)
        except SessionOperationError:
            return False

    def stop(self):
        if self.process is None:
            return
        if self.process.poll() is None:
            self.process.send_signal(signal.SIGINT)
            try:
                self.process.wait(timeout=1)
            except subprocess.TimeoutExpired:
                self.process.kill()
                self.process.wait()
        if self.session is not None:
            # The daemon removes the mapping when the foreground watcher closes.
            deadline = time.monotonic() + 1
            while time.monotonic() < deadline:
                try:
                    _, foreground = self.config(self.binary)
                except SessionOperationError:
                    return
                if self.session not in foreground:
                    return
                time.sleep(.05)
            log("Tailscale Serve foreground mapping still listed after stop")


class ManagedSharing:
    fields = {
        "share_status": set(), "share_start": {"address", "port"}, "share_stop": set(),
        "share_start_tailscale": {"port"}, "share_stop_lan": set(), "share_stop_tailscale": set(),
        "pair_issue": set(), "pair_issue_lan": set(), "pair_issue_tailscale": set(),
        "devices_list": set(), "device_revoke": {"deviceId"},
    }
    max_line = 4096

    def __init__(self, bridge):
        self.bridge = bridge
        self.lock = threading.Lock()
        self.closed = False
        self.servers = {}
        self.tailscale = None
        self.tailscale_inactive = False
        directory = Path(bridge.args.state_dir)
        self.receipt = directory / "managed-sharing-endpoint"
        self.tailscale_receipt = directory / "managed-sharing-tailscale-endpoint"
        self.last = self.load_last()
        self.last_tailscale = self.load_last_tailscale()

    @staticmethod
    def endpoint(location):
        return None if location is None else f"http://{shared_host_name(location[0])}:{location[1]}"

    @staticmethod
    def read_endpoint(path, limit):
        try:
            original = None
            if os.name == "nt":
                original = path.lstat()
                if (not stat.S_ISREG(original.st_mode) or
                        original.st_file_attributes & stat.FILE_ATTRIBUTE_REPARSE_POINT):
                    return ""
                flags = os.O_RDONLY | os.O_BINARY
            else:
                flags = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK
            fd = os.open(path, flags)
            with os.fdopen(fd, "rb") as source:
                info = os.fstat(source.fileno())
                if not stat.S_ISREG(info.st_mode):
                    return ""
                if original is not None and not os.path.samestat(original, info):
                    return ""
                if os.name != "nt" and (info.st_uid != os.geteuid() or info.st_mode & 0o077):
                    return ""
                data = source.read(limit + 1)
            if len(data) > limit or not data.endswith(b"\n"):
                return ""
            return data[:-1].removesuffix(b"\r").decode("ascii")
        except (OSError, UnicodeError):
            return ""

    def load_last(self):
        match = re.fullmatch(r"http://(\[[0-9a-f:]{2,39}\]|[0-9.]{7,15}):([1-9][0-9]{0,4})",
                             self.read_endpoint(self.receipt, 64))
        if match:
            address, port = managed_share_address(match[1].strip("[]")), int(match[2])
            if address is not None and port <= 65535:
                return str(address), port
        return None

    def load_last_tailscale(self):
        endpoint = self.read_endpoint(self.tailscale_receipt, 300)
        match = re.fullmatch(r"https://([a-z0-9.-]+)(?::([1-9][0-9]{0,4}))?/ox-[0-9a-f]{16}", endpoint)
        if match and int(match[2] or "443") <= 65535:
            try:
                if tailscale_dns_name(match[1]) == match[1]:
                    return endpoint
            except ValueError:
                pass
        return None

    @staticmethod
    def save_endpoint(receipt, endpoint):
        temporary = None
        try:
            fd, name = tempfile.mkstemp(prefix=".managed-sharing-", dir=receipt.parent)
            temporary = Path(name)
            with os.fdopen(fd, "w", encoding="ascii", newline="\n") as output:
                output.write(endpoint + "\n")
                output.flush()
                os.fsync(output.fileno())
            replace_sibling(temporary, receipt)
        except OSError:
            if temporary is not None:
                try:
                    temporary.unlink(missing_ok=True)
                except OSError:
                    pass
            raise SessionOperationError(503, "share_state_unavailable", "could not save the sharing address") from None

    def status(self):
        lan = self.servers.get("lan")
        tailscale = self.tailscale.endpoint if self.tailscale is not None else None
        # 单地址调用方从 endpoint 读取共享地址。双地址同时开启时默认使用局域网。
        result = {"endpoint": self.endpoint(lan.server_address) if lan is not None else tailscale,
                  "lastEndpoint": self.endpoint(self.last)}
        if lan is not None and tailscale is not None:
            result["tailscaleEndpoint"] = tailscale
        if self.last_tailscale is not None:
            result["lastTailscaleEndpoint"] = self.last_tailscale
        return result

    @staticmethod
    def start_listener(server):
        thread = threading.Thread(target=server.serve_forever, kwargs={"poll_interval": 0.05},
                                  name="bridge-sharing", daemon=True)
        try:
            thread.start()
        except RuntimeError:
            raise SessionOperationError(503, "share_bind_failed", "could not start sharing listener") from None

    def start(self, address, port):
        selected = managed_share_address(address)
        if selected is None:
            raise SessionOperationError(400, "invalid_share_address", "select a private network address")
        address = str(selected)
        if type(port) is not int or not 0 <= port <= 65535:
            raise SessionOperationError(400, "invalid_request", "invalid sharing port")
        listener = self.servers.get("lan")
        if listener is not None:
            current = listener.server_address
            if current[0] == address and port in (0, current[1]):
                return
            raise SessionOperationError(409, "share_already_active", "stop sharing before changing its address")
        if port == 0 and self.last is not None and self.last[0] == address:
            port = self.last[1]
        try:
            if not selected.is_loopback and not assigned_share_address(selected):
                raise OSError("address is not assigned to this host")
            self.bridge.device_pairing.clear_sharing_challenge("lan")
            server = BridgeHTTPServer((address, port), self.bridge, sharing=True)
        except (OSError, AttributeError):
            raise SessionOperationError(409, "share_bind_failed", "could not listen on the selected address and port") from None
        with ExitStack() as rollback:
            rollback.callback(server.server_close)
            self.start_listener(server)
            rollback.callback(server.shutdown)
            self.save_endpoint(self.receipt, self.endpoint(server.server_address))
            rollback.pop_all()
        self.servers["lan"] = server
        self.last = server.server_address
        self.bridge.set_gui_sharing(True)

    def start_tailscale(self, port):
        if type(port) is not int or not 0 <= port <= 65535:
            raise SessionOperationError(400, "invalid_request", "invalid sharing port")
        if self.tailscale is not None:
            if port in (0, self.tailscale.port):
                return
            raise SessionOperationError(409, "share_already_active", "stop sharing before changing its address")
        self.tailscale_inactive = True
        binary = shutil.which("tailscale") if sys.platform.startswith("linux") else None
        if not binary:
            raise SessionOperationError(503, "tailscale_unavailable", "Tailscale CLI is unavailable")
        binary = os.path.abspath(binary)
        name = ManagedTailscaleServe.node(binary)
        last = urllib.parse.urlsplit(self.last_tailscale) if self.last_tailscale else None
        mount = last.path if last else "/ox-" + secrets.token_hex(8)
        automatic = (443, 8443, 10000)
        choices = (port,) if port else ((last.port or 443, *automatic) if last else automatic)
        port = ManagedTailscaleServe.select_port(binary, choices)
        self.bridge.device_pairing.clear_sharing_challenge("tailscale")
        try:
            server = BridgeHTTPServer(("127.0.0.1", 0), self.bridge,
                                      sharing=True, tailscale_site=(name, port, mount))
        except OSError:
            raise SessionOperationError(503, "share_bind_failed", "could not bind the Tailscale sharing listener") from None
        tailscale = ManagedTailscaleServe(binary, name, port, mount, server.server_port)
        with ExitStack() as rollback:
            rollback.callback(server.server_close)
            rollback.callback(tailscale.stop)
            tailscale.start()
            self.start_listener(server)
            rollback.callback(server.shutdown)
            watch = threading.Thread(target=self.watch_tailscale, args=(tailscale,),
                                     name="bridge-tailscale", daemon=True)
            try:
                watch.start()
            except RuntimeError:
                raise SessionOperationError(503, "tailscale_serve_failed", "could not watch Tailscale Serve") from None
            self.save_endpoint(self.tailscale_receipt, tailscale.endpoint)
            rollback.pop_all()
        self.servers["tailscale"] = server
        self.tailscale = tailscale
        self.last_tailscale = tailscale.endpoint
        self.tailscale_inactive = False
        self.bridge.set_gui_sharing(True)

    def watch_tailscale(self, tailscale):
        tailscale.process.wait()
        with self.lock:
            if self.tailscale is tailscale:
                self.invalidate_tailscale()

    def invalidate_tailscale(self):
        try:
            self.stop("tailscale", tailscale_inactive=True)
        except SessionOperationError:
            log("could not clear managed sharing code")

    def stop(self, route=None, *, tailscale_inactive=False):
        routes = tuple(self.servers) if route is None else (route,)
        if route is None or all(name == route for name in self.servers):
            self.bridge.set_gui_sharing(False)
        with ExitStack() as cleanup:
            if route != "lan":
                tailscale, self.tailscale = self.tailscale, None
                self.tailscale_inactive = tailscale_inactive
                if tailscale is not None:
                    cleanup.callback(tailscale.stop)
            for name in routes:
                server = self.servers.pop(name, None)
                if server is not None:
                    cleanup.callback(server.server_close)
                    server.shutdown()
            self.bridge.device_pairing.clear_sharing_challenge(route)

    def issue_pairing(self, route):
        if route not in self.servers:
            if route == "tailscale" and self.tailscale_inactive:
                raise SessionOperationError(409, "tailscale_share_inactive", "Tailscale sharing is no longer active")
            raise SessionOperationError(409, "share_not_running", "start sharing at the selected address first")
        pairing = self.bridge.device_pairing
        return {"code": pairing.issue(route=route), "expiresInSeconds": pairing.ttl}

    def close(self):
        with self.lock:
            self.closed = True
            try:
                self.stop()
            except SessionOperationError:
                log("could not clear managed sharing code")

    def command(self, request):
        action = request.get("action")
        if not isinstance(action, str) or action not in self.fields:
            raise SessionOperationError(400, "invalid_action", "unknown sharing action")
        if request.keys() != {"id", "action"} | self.fields[action]:
            raise SessionOperationError(400, "invalid_request", "invalid sharing action fields")
        with self.lock:
            if self.closed:
                raise SessionOperationError(503, "host_stopping", "Host is stopping")
            if action in ("share_status", "share_start", "share_start_tailscale", "pair_issue", "pair_issue_tailscale"):
                if self.tailscale is not None and not self.tailscale.valid():
                    self.invalidate_tailscale()
            pairing = self.bridge.device_pairing
            if action == "share_start":
                self.start(request["address"], request["port"])
            elif action == "share_start_tailscale":
                self.start_tailscale(request["port"])
            elif action in ("share_stop", "share_stop_lan", "share_stop_tailscale"):
                self.stop(action.removeprefix("share_stop_") if action != "share_stop" else None)
            elif action == "pair_issue":
                return self.issue_pairing("lan" if "lan" in self.servers else "tailscale")
            elif action in ("pair_issue_lan", "pair_issue_tailscale"):
                return self.issue_pairing(action.removeprefix("pair_issue_"))
            elif action == "devices_list":
                return {"devices": pairing.list_devices()}
            elif action == "device_revoke":
                ident = request["deviceId"]
                if not isinstance(ident, str) or not pairing.id_pattern.fullmatch(ident):
                    raise SessionOperationError(400, "invalid_request", "invalid device ID")
                try:
                    with self.bridge.gui_share_lock:
                        pairing.revoke(ident)
                except ValueError:
                    raise SessionOperationError(404, "device_not_found", "device not found") from None
                self.bridge.notify_gui_activity()
                return {}
            return self.status()

    @classmethod
    def read_commands(cls, source, output, command):
        while line := source.readline(cls.max_line + 1):
            if len(line) > cls.max_line:
                while line and not line.endswith(b"\n"):
                    line = source.readline(cls.max_line + 1)
                continue
            if not line.endswith(b"\n"):
                break
            try:
                request = json.loads(line)
            except (ValueError, RecursionError):
                continue
            ident = request.get("id") if isinstance(request, dict) else None
            if type(ident) is not int or ident <= 0:
                continue
            try:
                reply = {"id": ident, "ok": True, **command(request)}
            except SessionOperationError as exc:
                reply = {"id": ident, "ok": False, "code": exc.code}
            print(json.dumps(reply, ensure_ascii=False), file=output, flush=True)


def project_proof(token, nonce):
    return hmac.new(token.encode("utf-8"), b"ox-local-project-v1\0" + nonce.encode("ascii"),
                    hashlib.sha256).hexdigest()


def project_add_search_path(value):
    if not isinstance(value, str) or len(value) > 16000:
        raise ValueError("invalid project search path")
    current = os.get_exec_path()
    seen = {os.path.normcase(os.path.normpath(item.strip('"'))) for item in current if item}
    for item in value.split(os.pathsep):
        directory = Path(item.strip('"'))
        if not directory.is_absolute() or not directory.is_dir():
            continue
        key = os.path.normcase(os.path.normpath(directory))
        if key not in seen:
            current.append(str(directory))
            seen.add(key)
    os.environ["PATH"] = os.pathsep.join(current)


class ProjectRoutes:
    fields = {
        "route.list": set(),
        "route.profiles": {"backend"},
        "route.set": {"name", "backend", "model", "profile", "make_default"},
        "route.remove": {"name"},
        "route.resolve": {"name", "backend", "model", "profile", "provider_profiles"},
    }
    backends = frozenset(HARNESSES) - {"fake", "generic"}
    limit = 128
    max_bytes = 256 * 1024

    def __init__(self, path):
        self.path = path
        self.lock = threading.Lock()

    @staticmethod
    def parse_name(value):
        if not isinstance(value, str) or not re.fullmatch(r"[^\W_][\w.-]{0,47}", value):
            raise ValueError("路由名称使用字母、数字、下划线、连字符或点。")
        return value

    @classmethod
    def parse_selection(cls, fields):
        backend = fields.get("backend")
        if backend is not None and (not isinstance(backend, str) or backend not in cls.backends):
            raise ValueError("请选择已有的 CLI 后端。")
        model = fields.get("model")
        if model is not None and model != "":
            if (not isinstance(model, str) or len(model) > 200 or not model.isprintable() or
                    model.startswith("-") or model.strip() != model):
                raise ValueError("模型 ID 格式无效。")
        profile = fields.get("profile")
        if profile is not None and not valid_provider_profile(profile):
            raise ValueError("Provider 配置名称无效。")
        return backend, model, profile

    @staticmethod
    def route_object(pairs):
        result = {}
        for key, value in pairs:
            if key in result:
                field = json.dumps(key[:64])
                raise SessionOperationError(409, "route_config_duplicate_key",
                                            f"project-routes.json 含重复字段 {field}。请保留所需项或恢复备份后重试。")
            result[key] = value
        return result

    def file_entry(self):
        try:
            return self.path.lstat()
        except FileNotFoundError:
            return None

    def load(self):
        entry = self.file_entry()
        if entry is None:
            return {}, "", None
        linked = stat.S_ISLNK(entry.st_mode)
        if not linked and not stat.S_ISREG(entry.st_mode):
            raise ValueError("项目路由配置必须是普通文件。")
        try:
            flags = os.O_RDONLY | getattr(os, "O_BINARY", 0) | getattr(os, "O_NONBLOCK", 0)
            with os.fdopen(os.open(self.path, flags), "rb") as stream:
                opened = os.fstat(stream.fileno())
                if not stat.S_ISREG(opened.st_mode):
                    raise ValueError("项目路由配置必须是普通文件。")
                if not linked and native_file_stamp(opened) != native_file_stamp(entry):
                    raise SessionOperationError(409, "route_storage_changed", "项目路由文件已更改。请重新读取后重试。")
                raw = stream.read(self.max_bytes + 1)
        except (FileNotFoundError, NotADirectoryError):
            if linked:
                raise SessionOperationError(503, "route_storage_target_missing",
                                            "项目路由文件的外部链接目标当前不可用。请恢复目标后重试。") from None
            raise
        if len(raw) > self.max_bytes:
            raise ValueError("项目路由文件过大。")
        data = json.loads(raw, object_pairs_hook=self.route_object)
        if not isinstance(data, dict) or data.get("version") != 1:
            raise ValueError("项目路由文件格式无效。")
        routes = data.get("routes")
        if not isinstance(routes, list) or len(routes) > self.limit:
            raise ValueError("项目路由文件格式无效。")
        by_name = {}
        for route in routes:
            if not isinstance(route, dict) or route.keys() != {"name", "backend", "model", "profile"}:
                raise ValueError("项目路由文件格式无效。")
            name = self.parse_name(route["name"])
            if name in by_name or None in self.parse_selection(route):
                raise ValueError("项目路由文件格式无效。")
            by_name[name] = route
        default = data.get("default")
        if not isinstance(default, str) or (default and default not in by_name):
            raise ValueError("项目默认路由无效。")
        return by_name, default, entry

    def save(self, routes, default, entry):
        if entry is not None and stat.S_ISLNK(entry.st_mode):
            raise SessionOperationError(409, "route_storage_linked",
                                        "项目路由文件链接到外部配置。请编辑目标文件，或将配置迁移为普通文件后重试。")
        fd, filename = tempfile.mkstemp(prefix=".routes-", dir=self.path.parent)
        tmp = Path(filename)
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as stream:
                json.dump({"version": 1, "default": default, "routes": list(routes.values())},
                          stream, ensure_ascii=False)
                stream.flush()
                os.fsync(stream.fileno())
            current = self.file_entry()
            before = native_file_stamp(entry) if entry is not None else None
            after = native_file_stamp(current) if current is not None else None
            if before != after:
                raise SessionOperationError(409, "route_storage_changed", "项目路由文件已更改。请重新读取后重试。")
            replace_sibling(tmp, self.path)
        finally:
            tmp.unlink(missing_ok=True)

    def command(self, body, action):
        try:
            if action not in self.fields or body.keys() - {"action", "id"} - self.fields[action]:
                raise ValueError("项目路由请求无效。")
            name = self.parse_name(body["name"]) if "name" in body else ""
            backend, model, profile = self.parse_selection(body)
            make_default = body.get("make_default")
            if action in ("route.set", "route.remove") and not name:
                raise ValueError("请填写路由名称。")
            if action == "route.set" and (backend is None or
                                          "make_default" in body and type(make_default) is not bool):
                raise ValueError("请检查后端和默认路由设置。")
            if action == "route.profiles" and backend is None:
                raise ValueError("请选择要查看配置的 CLI。")
            if "provider_profiles" in body and type(body["provider_profiles"]) is not bool:
                raise ValueError("项目路由请求无效。")
        except ValueError as exc:
            raise SessionOperationError(400, "invalid_route", str(exc)) from None
        if action == "route.profiles":
            profiles = desktop_module("ox_native_profiles")
            try:
                if profiles is not None:
                    return {"profiles": profiles.available_profiles(backend)}
                return {"profiles": [{"id": "official", "label": "CLI 默认", "source": "native-default"}]}
            except OSError:
                raise SessionOperationError(503, "profile_storage_unavailable", "无法读取 Provider 配置目录。") from None
        if action == "route.set" and profile not in (None, "official"):
            read_provider_profile(backend, profile)

        with self.lock:
            try:
                routes, default, entry = self.load()
                if action == "route.resolve":
                    route = routes.get(name or default)
                    if name and route is None:
                        raise SessionOperationError(404, "route_not_found", "未找到这个项目路由。")
                    if route is None:
                        return {"route": None}
                    if backend is not None and backend != route["backend"]:
                        # A different backend uses its own defaults, including model selection.
                        resolved = {"name": "", "backend": backend,
                                    "model": model, "profile": profile or "official"}
                    else:
                        resolved = {**route, "model": route["model"] if model is None else model,
                                    "profile": profile or route["profile"]}
                    if resolved["profile"] != "official" and body.get("provider_profiles") is not True:
                        raise SessionOperationError(409, "profile_client_upgrade",
                                                    "此路由需要支持 Provider 配置的客户端。请更新桌面应用或 ox。")
                    return {"route": resolved}
                if action == "route.set":
                    if name not in routes and len(routes) >= self.limit:
                        raise SessionOperationError(400, "invalid_route", "项目路由数量已达上限。")
                    existing = routes.get(name)
                    if (existing is not None and make_default is False
                            and existing.get("backend") == backend):
                        kept_model = existing.get("model", "") if "model" not in body else (model or "")
                        kept_profile = existing.get("profile", "official") if "profile" not in body else (profile or "official")
                    else:
                        kept_model = model or ""
                        kept_profile = profile or "official"
                    routes[name] = {"name": name, "backend": backend, "model": kept_model,
                                    "profile": kept_profile}
                    if make_default:
                        default = name
                    elif make_default is False and default == name:
                        default = ""
                    self.save(routes, default, entry)
                elif action == "route.remove":
                    if name not in routes:
                        raise SessionOperationError(404, "route_not_found", "未找到这个项目路由。")
                    del routes[name]
                    if default == name:
                        default = ""
                    self.save(routes, default, entry)
                return {"routes": list(routes.values()), "default": default}
            except PermissionError:
                raise SessionOperationError(503, "route_storage_permission_denied",
                                            "项目路由配置访问被拒绝。请检查文件及其目录的权限。") from None
            except (OSError, ValueError, RecursionError):
                raise SessionOperationError(503, "route_storage_unavailable",
                                            "无法读取或保存项目路由。") from None


class LocalProjectHost:
    lease_seconds = 45

    def __init__(self, bridge, sharing):
        self.bridge = bridge
        self.sharing = sharing
        self.routes = ProjectRoutes(Path(bridge.args.state_dir) / "project-routes.json")
        self.lock = threading.Lock()
        self.leases = {}
        self.startup_until = time.monotonic() + 10
        self.stopping = False

    def command(self, body):
        lease = body.pop("lease", None)
        if not isinstance(lease, str) or not re.fullmatch(r"[0-9a-f]{32}", lease):
            raise ValueError("invalid project lease")
        action = body.get("action")
        with self.lock:
            if self.stopping:
                raise SessionOperationError(503, "host_stopping", "Host is stopping")
            now = time.monotonic()
            if action == "attach" and body.keys() in ({"action"}, {"action", "search_path"}):
                if "search_path" in body:
                    project_add_search_path(body["search_path"])
                self.leases[lease] = now + self.lease_seconds
                return {"ok": True}
            if self.leases.get(lease, 0) <= now:
                raise SessionOperationError(409, "project_client_expired", "reconnect to the project Host")
            if action == "detach" and body.keys() == {"action"}:
                del self.leases[lease]
                self.startup_until = min(self.startup_until, now)
                return {"ok": True, "last": not any(end > now for end in self.leases.values())}
            self.leases[lease] = now + self.lease_seconds
            if action == "keepalive" and body.keys() == {"action"}:
                return {"ok": True}
        if isinstance(action, str) and action.startswith("route."):
            return {"ok": True, **self.routes.command(body, action)}
        return {"ok": True, **self.sharing.command(body)}

    def idle(self):
        with self.lock:
            now = time.monotonic()
            self.leases = {key: end for key, end in self.leases.items() if end > now}
            if self.leases or now < self.startup_until:
                return False
            with self.bridge.registry.lock:
                self.stopping = not any(session.lock.locked() for session in self.bridge.registry.sessions.values())
            return self.stopping


def local_project_connection(state, token_path):
    raw = ManagedSharing.read_endpoint(state / "local-port", 6)
    token = ManagedSharing.read_endpoint(token_path, 2050)
    if not re.fullmatch(r"[1-9][0-9]{0,4}", raw) or int(raw) > 65535:
        return None
    if not re.fullmatch(r"[!-~]{1,2048}", token):
        return None
    nonce = uuid.uuid4().hex
    try:
        with closing(http.client.HTTPConnection("127.0.0.1", int(raw), timeout=0.4)) as conn:
            conn.request("GET", f"/v1/local-host?nonce={nonce}", headers={"Connection": "close"})
            with conn.getresponse() as response:
                if response.status != 200:
                    return None
                proof = terminal_receipt(response, 1024).get("proof")
        if isinstance(proof, str) and proof.isascii() and hmac.compare_digest(proof, project_proof(token, nonce)):
            return validated_endpoint(f"http://127.0.0.1:{raw}", token), token
    except (OSError, http.client.HTTPException, ValueError):
        pass
    return None


def local_project_command(uri, token, lease, message, *, timeout=4):
    with terminal_request(uri, token, "POST", "/v1/local-host",
                          {**message, "lease": lease}, timeout=timeout) as response:
        limit = ProjectRoutes.max_bytes if str(message.get("action")).startswith("route.") else ManagedSharing.max_line * 8
        reply = terminal_receipt(response, limit)
        if response.status != 200 or reply.get("ok") is not True:
            raise SessionOperationError(response.status, reply.get("code", "host_disconnected"),
                                        reply.get("error", "本机 Host 无法完成请求。"))
        return reply


@contextmanager
def open_local_project(state, token_path, cwd, *, on_disconnect=None, search_path=None):
    lease = uuid.uuid4().hex
    hello = {"action": "attach"}
    if search_path:
        hello["search_path"] = (
            search_path[:16000].rsplit(os.pathsep, 1)[0] if len(search_path) > 16000 else search_path
        )
    deadline = time.monotonic() + 7.5
    launcher = None
    retry_at = 0
    attempts = 0
    while True:
        found = local_project_connection(state, token_path)
        if found:
            uri, token = found
            try:
                local_project_command(uri, token, lease, hello)
                break
            except (OSError, ValueError, http.client.HTTPException, SessionOperationError):
                pass
        if time.monotonic() >= deadline:
            raise ValueError("无法连接项目 Host，请检查 Python 版本、项目目录和 Ox 数据目录。")
        if not found and attempts < 3 and (launcher is None or
                                            (launcher.poll() is not None and time.monotonic() >= retry_at)):
            args = [sys.executable, "-I", str(Path(__file__).resolve()),
                    "--project-daemon", "--managed-sharing", "--exclusive-state",
                    "--port", "0", "--state-dir", str(state), "--token-file", str(token_path),
                    "--workdir", str(cwd), "--allow-root", str(cwd)]
            options = ({"creationflags": subprocess.DETACHED_PROCESS | subprocess.CREATE_NEW_PROCESS_GROUP}
                       if os.name == "nt" else {"start_new_session": True})
            launcher = subprocess.Popen(args, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                        stderr=subprocess.DEVNULL,
                                        env={**os.environ, "OX_BRIDGE_TOKEN": ""}, **options)
            attempts += 1
            retry_at = time.monotonic() + 0.4
        time.sleep(0.08)
    stopped = threading.Event()

    def keepalive():
        failures = 0
        while not stopped.wait(10):
            try:
                local_project_command(uri, token, lease, {"action": "keepalive"}, timeout=2)
                failures = 0
            except SessionOperationError as exc:
                failures = 2 if exc.code == "project_client_expired" else failures + 1
            except (OSError, ValueError, http.client.HTTPException):
                failures += 1
            if failures >= 2:
                if on_disconnect and not stopped.is_set():
                    on_disconnect()
                return

    threading.Thread(target=keepalive, name="project-keepalive", daemon=True).start()
    try:
        yield uri, token, lease
    finally:
        stopped.set()
        try:
            result = local_project_command(uri, token, lease, {"action": "detach"}, timeout=1)
        except (OSError, ValueError, http.client.HTTPException, SessionOperationError):
            result = {"last": True}
        if result.get("last"):
            until = time.monotonic() + 1.5
            while (time.monotonic() < until and
                   ManagedSharing.read_endpoint(state / "local-port", 6) == str(uri.port)):
                time.sleep(0.05)
        if launcher is not None:
            launcher.poll()


def project_controller(args):
    with open_local_project(Path(args.state_dir), Path(args.token_file), args.workdir,
                            on_disconnect=lambda: os._exit(2)) as (uri, token, lease):
        print(json.dumps({"port": uri.port}), flush=True)

        def command(message):
            timeout = 30 if message.get("action") == "share_start_tailscale" else 6
            try:
                return local_project_command(uri, token, lease, message, timeout=timeout)
            except (OSError, ValueError, http.client.HTTPException):
                raise SessionOperationError(503, "host_disconnected", "本机 Host 已断开。") from None

        ManagedSharing.read_commands(sys.stdin.buffer, sys.stdout, command)
    return 0


@contextmanager
def advertise_lan(address: str, port: int):
    try:
        import ifaddr
        from zeroconf import IPVersion, ServiceInfo, Zeroconf
    except ImportError as exc:
        raise RuntimeError(
            "install zeroconf for --advertise-lan with 'python -m pip install zeroconf'"
        ) from exc

    if not any(ip.ip == address for adapter in ifaddr.get_adapters() for ip in adapter.ips):
        raise ValueError("--host must be assigned to a local network interface")
    packed_address = socket.inet_aton(address)
    # A disconnected adapter can keep its address. UDP connect checks the multicast route.
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as route:
        route.setsockopt(socket.IPPROTO_IP, socket.IP_MULTICAST_IF, packed_address)
        route.connect(("224.0.0.251", 5353))
    instance = f"{address.replace('.', '-')}-{port}"
    service = ServiceInfo(
        LAN_SERVICE_TYPE, f"Ox Host {instance}.{LAN_SERVICE_TYPE}",
        addresses=[packed_address], port=port, properties={},
        server=f"ox-harness-{instance}.local.",
    )
    with Zeroconf(interfaces=[address], ip_version=IPVersion.V4Only) as publisher:
        publisher.register_service(service, allow_name_change=True)
        try:
            log(f"DNS-SD registered {service.name} at {address}:{port}")
            yield
        finally:
            publisher.unregister_service(service)


def parse_args(argv=None):
    parser = argparse.ArgumentParser(
        description="Run an OrionekoX Host, start a CLI conversation, or follow a shared reply.")
    parser.add_argument("--host", default="127.0.0.1",
                        help="bind address (default 127.0.0.1)")
    parser.add_argument("--advertise-lan", action="store_true",
                        help="announce the bridge using DNS-SD on the IPv4 interface selected by --host")
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--workdir",
                        help="default working directory")
    parser.add_argument("--allow-root", action="append", default=None,
                        help="allowed working-directory root (repeatable; defaults to home)")
    parser.add_argument("--token", default="", help="bearer token (prefer --token-file)")
    parser.add_argument("--token-file",
                        default=str(Path.home() / ".config" / "orionekox" /
                                    "harness-bridge-token"))
    parser.add_argument("--state-dir", default=str(STATE_DIR))
    parser.add_argument("--turn-timeout", type=int, default=600)
    parser.add_argument("--compact-timeout", type=int, default=240)
    parser.add_argument("--opencode-acp", action="store_true",
                        help="run OpenCode through ACP and forward its tool approval requests to the chat client")
    parser.add_argument("--enable-fake", action="store_true",
                        help="enable the deterministic fake harness (tests only)")
    parser.add_argument("--print-token", action="store_true",
                        help="print the resolved token to stdout and exit")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--pair-device", action="store_true",
                      help="print a one-time six-digit code for this local Host (valid five minutes)")
    mode.add_argument("--list-devices", action="store_true",
                      help="list this local Host's paired devices and their IDs")
    mode.add_argument("--revoke-device", metavar="DEVICE_ID",
                      help="revoke one paired device on this local Host")
    mode.add_argument("--connection-code", metavar="URL|tailscale",
                      help="print a phone connection code containing the token; tailscale checks existing private Serve mappings")
    mode.add_argument("--tailscale-address", action="store_true",
                      help="print the private HTTPS address of this loopback Host from existing Tailscale Serve settings")
    mode.add_argument("--chat", metavar="URL", help="send a prompt through the host or chat interactively")
    parser.add_argument("--harness", choices=[name for name in HARNESSES if name != "generic"], help="backend for a new terminal chat")
    parser.add_argument("--resume", metavar="SESSION", help="continue a host session with --chat")
    parser.add_argument("--sync", action="store_true", help="hand off this terminal chat's submitted turns to its Ox session")
    parser.add_argument("--live-sync", action="store_true", help="sync terminal turns and offer live viewing in the paired Ox conversation")
    parser.add_argument("--share", action="store_true", help="print a viewing code for each terminal chat turn")
    parser.add_argument("--attach", metavar="PATH", action="append", default=[],
                        help="attach a local file to the first submitted prompt (repeatable)")
    parser.add_argument("--model", help="model for a new terminal chat")
    mode.add_argument("--list-harnesses", metavar="URL", help="list installed CLI identifiers on the host")
    mode.add_argument("--list-models", metavar="URL", help="list model IDs for --harness and optional --workdir")
    mode.add_argument("--watch", metavar="URL",
                        help="follow a shared turn on the specified host; enter its viewing code on stdin")
    parser.add_argument("--watch-after", type=int, metavar="SEQUENCE",
                        help="continue watching the same turn after a previously confirmed event")
    mode.add_argument("--project-client", action="store_true", help=argparse.SUPPRESS)
    mode.add_argument("--project-daemon", action="store_true", help=argparse.SUPPRESS)
    parser.add_argument("--announce-stdio", action="store_true",
                        help="write the bound port as JSON to stdout after startup")
    parser.add_argument("--exclusive-state", action="store_true",
                        help="hold an exclusive POSIX lock on the server state directory")
    parser.add_argument("--stop-on-stdin-eof", action="store_true",
                        help="stop when the launcher's stdin pipe closes")
    parser.add_argument("--managed-sharing", action="store_true",
                        help="control a separate private-network listener using launcher stdin and stdout")
    parser.add_argument("--version", action="version", version=BRIDGE_VERSION)
    args = parser.parse_args(argv)
    if args.watch_after is not None and (not args.watch or not 0 <= args.watch_after < 10**12):
        parser.error("--watch-after requires --watch and a valid event position")
    if args.exclusive_state and (os.name not in ("posix", "nt") or args.print_token or args.pair_device or
            args.list_devices or args.revoke_device is not None or args.chat or args.watch or
            args.list_harnesses or args.list_models or args.tailscale_address or args.connection_code):
        parser.error("--exclusive-state is available when starting a Host")
    launcher_managed = args.announce_stdio and args.stop_on_stdin_eof
    if args.project_daemon and not (args.managed_sharing and args.port == 0 and not launcher_managed):
        parser.error("--project-daemon requires --managed-sharing and --port 0")
    if args.managed_sharing and (args.host != "127.0.0.1" or args.advertise_lan or not (
            args.exclusive_state and (launcher_managed or args.project_daemon))):
        parser.error("--managed-sharing requires --host 127.0.0.1, --announce-stdio, "
                     "--stop-on-stdin-eof and --exclusive-state")
    if args.project_client and (not args.workdir or args.managed_sharing or args.exclusive_state):
        parser.error("--project-client requires --workdir")
    args.workspace_choices = [args.workdir, *(args.allow_root or [])]
    args.sync = args.sync or args.live_sync
    if (args.pair_device or args.list_devices or args.revoke_device is not None) and (
            args.print_token or args.advertise_lan or args.announce_stdio or args.stop_on_stdin_eof or args.opencode_acp):
        parser.error("device management uses the local Host state directory and master token")
    if (args.tailscale_address or args.connection_code == "tailscale") and (
            args.print_token or args.advertise_lan or args.opencode_acp):
        parser.error("Tailscale address lookup cannot be combined with --print-token, --advertise-lan or --opencode-acp")
    if args.advertise_lan:
        try:
            address = ipaddress.IPv4Address(args.host)
        except ipaddress.AddressValueError:
            parser.error("--advertise-lan requires --host with an explicit LAN IPv4 address")
        if (address.is_loopback or address.is_multicast or address.is_reserved
                or address in ipaddress.IPv4Network("0.0.0.0/8")):
            parser.error("--advertise-lan requires --host with a unicast LAN IPv4 address")
    if args.opencode_acp and (args.chat or args.watch or args.list_harnesses or args.list_models):
        parser.error("--opencode-acp configures the host; set it when starting the server")
    if args.chat:
        if args.harness and args.resume:
            parser.error("--harness and --resume cannot be used together")
        if args.resume and (args.workdir or args.model):
            parser.error("--resume uses the original working directory and model")
    elif args.list_models:
        if args.harness not in MODEL_CATALOGS:
            parser.error("--list-models requires --harness " + ", ".join(MODEL_CATALOGS))
        if args.resume or args.model or args.share or args.sync or args.attach:
            parser.error("--list-models accepts a backend and an optional working directory")
    elif args.harness or args.resume or args.model or args.share or args.sync or args.attach:
        parser.error("--harness, --resume, --model, --share, --sync, --live-sync and --attach require --chat")
    else:
        args.workdir = str(Path(args.workdir or Path.home() / "orionekox-harness").expanduser())
    if not args.allow_root:
        args.allow_root = [args.workdir if args.managed_sharing else str(Path.home())]
    return args


def main(argv=None) -> int:
    args = parse_args(argv)
    if args.project_client:
        try:
            return project_controller(args)
        except (OSError, ValueError, SessionOperationError) as exc:
            log(str(exc))
            return 2
    if args.pair_device or args.list_devices or args.revoke_device is not None:
        try:
            devices = DevicePairing(Path(args.state_dir), load_token(args, create=False))
            if args.pair_device:
                print(devices.issue())
            elif args.list_devices:
                print(json.dumps(devices.list_devices(), ensure_ascii=False, indent=2))
            else:
                devices.revoke(args.revoke_device)
                print(f"已撤销设备 {args.revoke_device}")
            return 0
        except (SessionOperationError, OSError, ValueError) as exc:
            log(str(exc))
            return 2
    if args.watch or args.chat or args.list_harnesses or args.list_models:
        try:
            token = load_token(args, create=False)
            if args.list_models:
                uri = validated_endpoint(args.list_models, token)
                for model in terminal_models(uri, token, args.harness, args.workdir):
                    print(model)
                return 0
            elif args.list_harnesses:
                uri = validated_endpoint(args.list_harnesses, token)
                for backend in terminal_backends(uri, token):
                    print(backend)
                return 0
            if args.chat:
                chat_from_terminal(args, token, sys.stdin, sys.stdout, sys.stderr)
                return 0
            if sys.stdin.isatty():
                import getpass
                code = getpass.getpass("观看码：")
            else:
                code = sys.stdin.readline(64)
            watch_from_terminal(args.watch, token, code, sys.stdout, sys.stderr, after=args.watch_after or 0)
            return 0
        except KeyboardInterrupt:
            return 130
        except (ValueError, OSError, EOFError, http.client.HTTPException) as exc:
            log(str(exc))
            return 2
    if args.tailscale_address or args.connection_code == "tailscale":
        try:
            endpoint = tailscale_pairing_address(args.host, args.port)
            if args.tailscale_address:
                print(endpoint)
            else:
                try:
                    code = connection_code(endpoint, load_token(args, create=False))
                except (OSError, ValueError):
                    raise ValueError("无法读取有效的 Host 令牌。请指定启动时使用的 --token-file。") from None
                print(code)
            return 0
        except ValueError as exc:
            log(str(exc))
            return 2
        except KeyboardInterrupt:
            return 130
    if args.connection_code:
        try:
            print(connection_code(args.connection_code, load_token(args)))
            return 0
        except (OSError, ValueError):
            log("cannot create connection code: check the advertised address and token")
            return 2
    if args.exclusive_state:
        if not Path(args.workdir).is_dir():
            log("selected working directory is no longer available")
            return 2
        try:
            with lock_host_state(Path(args.state_dir)):
                return serve_host(args)
        except OSError as exc:
            log(f"cannot open Host state: {exc}")
            return 2
    return serve_host(args)


@contextmanager
def lock_host_state(directory):
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    if os.name == "nt":
        fd = os.open(directory / ".host-lock", os.O_RDWR | os.O_CREAT | os.O_BINARY, 0o600)
    else:
        # The directory inode is stable across registry rewrites.
        fd = os.open(directory, os.O_RDONLY | os.O_DIRECTORY)
    try:
        try:
            if os.name == "nt":
                msvcrt.locking(fd, msvcrt.LK_NBLCK, 1)
            else:
                import fcntl
                fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except (BlockingIOError, PermissionError):
            raise OSError("Host state directory is already in use") from None
        yield
    finally:
        os.close(fd)


def serve_host(args):
    directory = Path(args.workdir)
    if args.exclusive_state:
        if not directory.is_dir():
            log("selected working directory is no longer available")
            return 2
    else:
        try:
            directory.mkdir(parents=True, exist_ok=True)
        except OSError as exc:
            log(f"cannot create workdir: {exc}")
            return 2
    bridge = Bridge(args)
    if args.print_token:
        print(bridge.token)
        return 0
    stopping = False

    def request_stop(*_):
        nonlocal stopping
        stopping = True

    def watch_launcher():
        try:
            while os.read(sys.stdin.fileno(), 4096):
                pass
        finally:
            request_stop()

    def control_sharing(sharing):
        try:
            sharing.read_commands(sys.stdin.buffer, sys.stdout, sharing.command)
        except OSError:
            pass
        finally:
            request_stop()

    try:
        with ExitStack() as handlers, ExitStack() as resources:
            try:
                server = resources.enter_context(BridgeHTTPServer((args.host, args.port), bridge))
            except OSError as exc:
                log(f"cannot listen on {args.host}:{args.port}: {exc}")
                return 2
            for name in ("SIGINT", "SIGTERM", "SIGHUP", "SIGBREAK"):
                signum = getattr(signal, name, None)
                if signum is not None and signal.getsignal(signum) != signal.SIG_IGN:
                    previous = signal.signal(signum, request_stop)
                    handlers.callback(signal.signal, signum, previous)
            if args.stop_on_stdin_eof and not args.managed_sharing:
                threading.Thread(target=watch_launcher, name="bridge-launcher", daemon=True).start()
            if args.advertise_lan:
                try:
                    resources.enter_context(advertise_lan(*server.server_address))
                except Exception as exc:
                    log(f"DNS-SD registration on {args.host} (UDP 5353) failed: {exc}")
                    return 2
            if stopping:
                return 0
            sharing = ManagedSharing(bridge) if args.managed_sharing else None
            if sharing is not None:
                resources.callback(sharing.close)
            log(f"bridge {BRIDGE_VERSION} listening on {args.host}:{server.server_port} "
                f"state={args.state_dir} fake={args.enable_fake}")
            if args.announce_stdio:
                print(json.dumps({"port": server.server_port}), flush=True)
            if args.project_daemon:
                server.project_host = LocalProjectHost(bridge, sharing)
                discovery = Path(args.state_dir) / "local-port"
                ManagedSharing.save_endpoint(discovery, str(server.server_port))
                handlers.callback(discovery.unlink, missing_ok=True)
            elif sharing is not None:
                threading.Thread(target=control_sharing, args=(sharing,), name="bridge-launcher", daemon=True).start()
            server.timeout = 0.5
            while not stopping:
                server.handle_request()
                server.service_actions()
                if server.project_host and server.project_host.idle():
                    break
    except Exception as exc:
        log(f"bridge failed: {exc}")
        return 2
    finally:
        log("bridge stopped")
    return 0


if __name__ == "__main__":
    sys.exit(main())
