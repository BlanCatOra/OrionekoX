"""本地网关的进程内请求回执与响应重放。"""

from collections.abc import Callable
from dataclasses import dataclass, field
import hashlib
import json
import math
import threading
import time
from typing import Literal


_MAX_CONTENT_TYPE_CHARS = 1024

ReplayAction = Literal[
    "bypass", "forward", "in_progress", "conflict", "replay", "unavailable", "capacity",
]


@dataclass(frozen=True, slots=True, eq=False)
class RequestReceipt:
    """单次占位的凭证，仅由持有该凭证的请求更新占位。"""

    _identity: bytes = field(repr=False)


@dataclass(frozen=True, slots=True)
class ReplayResponse:
    status: int
    content_type: str
    chunks: tuple[bytes, ...] = field(repr=False)


@dataclass(frozen=True, slots=True)
class ReplayDecision:
    action: ReplayAction
    receipt: RequestReceipt | None = None
    response: ReplayResponse | None = None


@dataclass(slots=True)
class _Entry:
    receipt: RequestReceipt
    digest: bytes
    expires_at: float | None = None
    status: int | None = None
    content_type: str = ""
    chunks: list[bytes] | None = field(default_factory=list)
    body_bytes: int = 0
    response: ReplayResponse | None = None


def _canonical_digest(value: object) -> bytes:
    encoded = json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=True)
    return hashlib.sha256(encoded.encode("ascii")).digest()


class ReplayStore:
    """以摘要标识路由、键和原始请求 JSON，在内存中保留有界响应快照。

    按响应结束时间计算 TTL。容量耗尽时拒绝新键，现有回执保留到期。
    """

    def __init__(
        self,
        *,
        max_entries: int = 256,
        ttl_seconds: float = 900,
        max_response_bytes: int = 2 * 1024 * 1024,
        max_total_bytes: int = 32 * 1024 * 1024,
        max_response_chunks: int = 4096,
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        if max_entries < 1 or max_response_chunks < 1 or max_response_bytes < 0 or max_total_bytes < 0:
            raise ValueError("回执容量和分块上限须为正数，字节上限须为非负数")
        if not math.isfinite(ttl_seconds) or ttl_seconds <= 0:
            raise ValueError("回执保留时间须为有限正数")
        self._max_entries = max_entries
        self._ttl_seconds = ttl_seconds
        self._max_response_bytes = max_response_bytes
        self._max_total_bytes = max_total_bytes
        self._max_response_chunks = max_response_chunks
        self._clock = clock
        self._lock = threading.Lock()
        self._entries: dict[bytes, _Entry] = {}
        self._cached_bytes = 0

    def begin(self, scope: tuple[str, ...], key: str | None, body: object,
              *, by_content: bool = False) -> ReplayDecision:
        """为显式请求键或同一轮内的正文摘要保留回执。"""
        if key is None and not by_content:
            return ReplayDecision("bypass")

        digest = _canonical_digest(body)
        identity = _canonical_digest((scope, digest.hex() if by_content else key))
        with self._lock:
            self._prune_expired()
            entry = self._entries.get(identity)
            if entry is not None:
                if entry.digest != digest:
                    return ReplayDecision("conflict")
                if entry.expires_at is None:
                    return ReplayDecision("in_progress")
                if entry.response is not None:
                    return ReplayDecision("replay", response=entry.response)
                return ReplayDecision("unavailable")
            if len(self._entries) >= self._max_entries:
                return ReplayDecision("capacity")
            receipt = RequestReceipt(identity)
            self._entries[identity] = _Entry(receipt, digest)
            return ReplayDecision("forward", receipt=receipt)

    def start_response(self, receipt: RequestReceipt | None, status: int, content_type: str) -> None:
        """记录首次对外响应的状态码和 Content-Type。"""
        if receipt is None:
            return
        with self._lock:
            entry = self._active_entry(receipt)
            if entry is None or entry.status is not None:
                return
            entry.status = status
            if len(content_type) <= _MAX_CONTENT_TYPE_CHARS:
                entry.content_type = content_type
            else:
                self._discard_capture(entry)

    def append(self, receipt: RequestReceipt | None, chunk: bytes) -> None:
        """按发送顺序记录响应分块，超出上限后释放已记录的分块。"""
        if receipt is None:
            return
        size = len(chunk)
        with self._lock:
            entry = self._active_entry(receipt)
            if entry is None or entry.chunks is None:
                return
            if self._cached_bytes + size > self._max_total_bytes:
                self._prune_expired()
            if (
                entry.status is None
                or len(entry.chunks) >= self._max_response_chunks
                or entry.body_bytes + size > self._max_response_bytes
                or self._cached_bytes + size > self._max_total_bytes
            ):
                self._discard_capture(entry)
                return
            entry.chunks.append(chunk)
            entry.body_bytes += size
            self._cached_bytes += size

    def finish(self, receipt: RequestReceipt | None, *, complete: bool) -> None:
        """结束占位。完整且符合缓存上限的响应可重放，其余保留回执。"""
        if receipt is None:
            return
        with self._lock:
            entry = self._active_entry(receipt)
            if entry is None:
                return
            if complete and entry.status is not None and entry.chunks is not None:
                entry.response = ReplayResponse(entry.status, entry.content_type, tuple(entry.chunks))
                entry.chunks = None
            else:
                self._discard_capture(entry)
            entry.expires_at = self._clock() + self._ttl_seconds

    def release(self, receipt: RequestReceipt | None) -> None:
        """仅在确认请求尚未发给上游时释放占位。"""
        if receipt is None:
            return
        with self._lock:
            entry = self._active_entry(receipt)
            if entry is None:
                return
            self._discard_capture(entry)
            if entry.status is None:
                del self._entries[receipt._identity]
            else:
                entry.expires_at = self._clock() + self._ttl_seconds

    def _active_entry(self, receipt: RequestReceipt) -> _Entry | None:
        entry = self._entries.get(receipt._identity)
        if entry is not None and entry.receipt is receipt and entry.expires_at is None:
            return entry
        return None

    def _discard_capture(self, entry: _Entry) -> None:
        self._cached_bytes -= entry.body_bytes
        entry.body_bytes = 0
        entry.chunks = None
        entry.content_type = ""

    def _prune_expired(self) -> None:
        now = self._clock()
        for identity, entry in list(self._entries.items()):
            if entry.expires_at is not None and entry.expires_at <= now:
                self._cached_bytes -= entry.body_bytes
                del self._entries[identity]
