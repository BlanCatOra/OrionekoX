#!/usr/bin/env python3
"""Fake OpenAI-compatible endpoint for end-to-end testing of the OxUI chat pipeline.

Why this exists: the app has never been proven end-to-end because no API key is
configured on the emulator. This server speaks the same wire protocol
(/v1/chat/completions with SSE streaming, plus /v1/models), so the app's real
code path — OxModelHub -> OxAgentRuntime -> OxChatActivity — runs unmodified.

Usage:
    python3 fake_openai.py [port]
The emulator reaches the host at 10.0.2.2:<port>.
"""
import json
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8765

# Multi-sentence reply: exercises the sentence splitter (longform mode => one line per sentence).
SPLIT_REPLY = "第一句是开场。第二句带一个问号？第三句收尾！"

# Reply containing a tool call: exercises the fold-card UI and the tool executor.
TOOL_REPLY = "我来查一下容器的系统信息。"

LOG = []

# Pipe-form argument order for TOOL:<name>:a|b|c on devices where `adb shell
# input text` cannot type quotes or braces.
PIPE_KEYS = {
    "edit_file": ["path", "oldText", "newText"],
    "read_file": ["path"],
    "write_file": ["path", "content"],
    "list_dir": ["path"],
    "glob": ["pattern", "path"],
    "grep": ["query", "path"],
    "view_image": ["path"],
    "memory_search": ["query"],
    "open_url": ["url"],
    "http_get": ["url"],
    "shell_in_container": ["command"],
    "container_status": [],
    "device_info": [],
    "get_time": [],
}


def sse(handler, chunks):
    # Connection: close 是必须的。
    #
    # BaseHTTPRequestHandler 默认 keep-alive；SSE 响应又没有 Content-Length，
    # 客户端读 InputStream 会一直等下一批字节，readLine() 永远不返回 null。
    # 第一版就是漏了这一条：回复能流到屏幕上，但 onFinal 永远不触发 ——
    # 消息停在「流式中」，既不入库也不落盘，看起来像「回复没保存」。
    # 真服务器要么关连接，要么用 chunked；这里显式关门。
    handler.send_response(200)
    handler.send_header("Content-Type", "text/event-stream; charset=utf-8")
    handler.send_header("Cache-Control", "no-cache")
    handler.send_header("Connection", "close")
    handler.close_connection = True
    handler.end_headers()
    for c in chunks:
        handler.wfile.write(("data: " + json.dumps(c, ensure_ascii=False) + "\n\n").encode())
        handler.wfile.flush()
        time.sleep(0.12)
    handler.wfile.write(b"data: [DONE]\n\n")
    handler.wfile.flush()


def text_stream(text):
    first = {"id": "cmpl-fake", "object": "chat.completion.chunk", "model": "fake-model",
             "choices": [{"index": 0, "delta": {"role": "assistant", "content": ""}}]}
    out = [first]
    # Emit one character at a time so the app's streaming append is exercised.
    for ch in text:
        out.append({"id": "cmpl-fake", "object": "chat.completion.chunk", "model": "fake-model",
                    "choices": [{"index": 0, "delta": {"content": ch}}]})
    out.append({"id": "cmpl-fake", "object": "chat.completion.chunk", "model": "fake-model",
                "choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]})
    return out


def tool_stream(name="container_status", args="{}"):
    """Ask for one tool call.

    The name and arguments are driven by the user message so a single fake
    backend can exercise every registered tool (NX01-NX08 verification).
    Arguments are streamed in two halves on purpose: the app must accumulate
    partial argument deltas, and a single-chunk argument would not prove that.
    """
    half = len(args) // 2
    return [
        {"id": "cmpl-fake", "object": "chat.completion.chunk", "model": "fake-model",
         "choices": [{"index": 0, "delta": {"role": "assistant", "content": ""}}]},
        {"id": "cmpl-fake", "object": "chat.completion.chunk", "model": "fake-model",
         "choices": [{"index": 0, "delta": {"content": TOOL_REPLY}}]},
        {"id": "cmpl-fake", "object": "chat.completion.chunk", "model": "fake-model",
         "choices": [{"index": 0, "delta": {"tool_calls": [
             {"index": 0, "id": "call-1", "type": "function",
              "function": {"name": name, "arguments": args[:half]}}]}}]},
        {"id": "cmpl-fake", "object": "chat.completion.chunk", "model": "fake-model",
         "choices": [{"index": 0, "delta": {"tool_calls": [
             {"index": 0, "function": {"arguments": args[half:]}}]}}]},
        {"id": "cmpl-fake", "object": "chat.completion.chunk", "model": "fake-model",
         "choices": [{"index": 0, "delta": {}, "finish_reason": "tool_calls"}]},
    ]


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, fmt, *args):
        sys.stderr.write("[fake-openai] " + fmt % args + "\n")

    def _json(self, obj, code=200):
        body = json.dumps(obj, ensure_ascii=False).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        if self.path.startswith("/v1/models"):
            # 多个模型，含中文名——用来验 LB20 的换形过渡和完整字形布局。
            self._json({"object": "list", "data": [
                {"id": "fake-model", "object": "model", "owned_by": "fake"},
                {"id": "qwen-3.8-max", "object": "model", "owned_by": "fake"},
                {"id": "深度求索-V4-超长上下文", "object": "model", "owned_by": "fake"}]})
            return
        if self.path == "/log":
            self._json(LOG)
            return
        self._json({"error": "not found"}, 404)

    def do_POST(self):
        n = int(self.headers.get("Content-Length") or 0)
        raw = self.rfile.read(n).decode("utf-8", "replace") if n else "{}"
        try:
            req = json.loads(raw)
        except Exception:
            req = {}
        msgs = req.get("messages") or []
        last = ""
        for m in reversed(msgs):
            if m.get("role") == "user":
                c = m.get("content")
                if isinstance(c, list):
                    last = " ".join(p.get("text", "") for p in c if p.get("type") == "text")
                    last += " [IMG]" if any(p.get("type") == "image_url" for p in c) else ""
                else:
                    last = str(c)
                break
        # Only the LAST message matters.
        #
        # Checking "any tool message exists" was wrong: once a conversation has
        # run one tool call, every later turn still contains that old tool row,
        # so the fake backend answered as if the new call had already returned
        # and never emitted a tool_calls chunk. The app then showed the canned
        # "工具回来了" reply without ever invoking the tool.
        has_tool_result = bool(msgs) and msgs[-1].get("role") == "tool"
        tool_names = [((t.get("function") or {}).get("name")) for t in (req.get("tools") or [])]
        LOG.append({"path": self.path, "user": last, "hasToolResult": has_tool_result,
                    "roles": [m.get("role") for m in msgs],
                    "lastMsg": str(msgs[-1])[:300] if msgs else None,
                    "tools": len(req.get("tools") or []),
                    "toolNames": tool_names,
                    # The LAST tool message is the one this turn produced; the
                    # first one belongs to an older turn and would misreport.
                    "toolResultPreview": next((str(m.get("content"))[:300]
                                               for m in reversed(msgs)
                                               if m.get("role") == "tool"), None)})

        if not req.get("stream"):
            self._json({"id": "cmpl-fake", "object": "chat.completion", "model": "fake-model",
                        "choices": [{"index": 0, "message": {"role": "assistant", "content": "OK"},
                                     "finish_reason": "stop"}]})
            return

        # First turn asks for a tool; the turn after the tool result answers.
        #
        # Two ways to ask for a tool call:
        #   TOOLTEST                      -> container_status {} (legacy smoke test)
        #   TOOL:<name>:<json-arguments>  -> that exact tool, so one backend can
        #                                    drive every registered tool.
        name, args = None, "{}"
        if not has_tool_result:
            if last.startswith("TOOL:"):
                rest = last[5:]
                sep = rest.find(":")
                if sep > 0:
                    name, args = rest[:sep], rest[sep + 1:]
                else:
                    name = rest
                # Tilde form: TOOL:<name>:a~b~c
                #
                # `adb shell input text` cannot type quotes or braces reliably, so
                # the tilde form lets a device test drive any tool without them.
                # The fake backend turns it into the real JSON arguments.
                if "~" in args:
                    parts = args.split("~")
                    args = json.dumps(dict(zip(PIPE_KEYS.get(name, []), parts)), ensure_ascii=False)
                elif args and not args.startswith("{"):
                    args = json.dumps({PIPE_KEYS.get(name, ["path"])[0]: args}, ensure_ascii=False)
            elif "TOOLTEST" in last:
                name = "container_status"
        if name and not has_tool_result:
            sse(self, tool_stream(name, args))
        elif has_tool_result:
            sse(self, text_stream("工具回来了。容器是就绪的。"))
        else:
            sse(self, text_stream(SPLIT_REPLY))


if __name__ == "__main__":
    srv = ThreadingHTTPServer(("0.0.0.0", PORT), Handler)
    sys.stderr.write("[fake-openai] listening on 0.0.0.0:%d\n" % PORT)
    srv.serve_forever()
