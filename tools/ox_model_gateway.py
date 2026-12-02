"""Loopback model routing for native CLI clients."""

from __future__ import annotations

from contextlib import closing, contextmanager
from dataclasses import dataclass, field
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import base64
import hmac
import http.client
import ipaddress
import json
import os
from pathlib import Path
import re
import select
import socket
import sys
import threading
import time
import urllib.parse
import urllib.request
import uuid


ENDPOINTS = {"responses": "responses", "chat-completions": "chat/completions", "messages": "messages"}
ROUTE_ID = r"[A-Za-z0-9][A-Za-z0-9_.-]{0,47}"
ROUTE = re.compile(rf"/providers/({ROUTE_ID})/v1/(responses|chat/completions|messages(?:/count_tokens)?|models)")
ENV_NAME = re.compile(r"[A-Za-z_][A-Za-z0-9_]*")
REPLAY_KEY = re.compile(r"[!-~]{1,128}")
CODEX_ID = re.compile(r"[A-Za-z0-9][A-Za-z0-9._:-]{0,127}")
MAX_JSON = 32 * 1024 * 1024
MAX_SSE_EVENT = 8 * 1024 * 1024
MAX_CONFIG = 256 * 1024
CONNECT_TIMEOUT = 12


class GatewayError(ValueError):
    def __init__(self, status, code, message):
        super().__init__(message)
        self.status = status
        self.code = code


@dataclass(frozen=True)
class Provider:
    name: str
    protocol: str
    base: urllib.parse.SplitResult
    models: dict[str, str]
    timeout: int = 180
    secret: str = field(default="", repr=False)
    responses_adapter: bool = False
    auth: str = "bearer"

    def accepts(self, endpoint):
        return endpoint == ENDPOINTS[self.protocol] or (
            self.protocol == "messages" and endpoint == "messages/count_tokens"
        ) or (
            self.protocol == "chat-completions" and self.responses_adapter and endpoint == "responses"
        )


@dataclass(frozen=True)
class GatewayConfig:
    port: int
    providers: dict[str, Provider]
    secret: str = field(repr=False)


def config_path():
    if os.name == "nt":
        base = os.environ.get("APPDATA") or str(Path.home() / "AppData" / "Roaming")
    else:
        base = os.environ.get("XDG_CONFIG_HOME") or str(Path.home() / ".config")
    return Path(base) / "orionekox" / "gateway.json"


def json_object(data):
    def reject_constant(value):
        raise ValueError("JSON 包含非有限数值。")

    result = json.loads(data, parse_constant=reject_constant)
    if not isinstance(result, dict):
        raise ValueError("JSON 根节点应为对象。")
    return result


def env_secret(name, environment):
    if not isinstance(name, str) or not ENV_NAME.fullmatch(name):
        raise ValueError("凭据环境变量名格式无效。")
    value = environment.get(name, "")
    if not isinstance(value, str) or not re.fullmatch(r"[!-~]{1,4096}", value):
        raise ValueError(f"请为环境变量 {name} 设置有效令牌。")
    return value


def load_config(path, *, environment=None):
    environment = os.environ if environment is None else environment
    with Path(path).open("rb") as stream:
        raw = stream.read(MAX_CONFIG + 1)
    if len(raw) > MAX_CONFIG:
        raise ValueError("网关配置文件过大。")
    config = json_object(raw)
    if config.keys() - {"port", "tokenEnv", "providers"}:
        raise ValueError("网关配置包含未知字段。")
    port = config.get("port", 9079)
    if type(port) is not int or not 0 <= port <= 65535:
        raise ValueError("网关端口需为 0 至 65535 的整数。")
    secret = env_secret(config.get("tokenEnv", "OX_GATEWAY_TOKEN"), environment)
    providers = config.get("providers")
    if not isinstance(providers, dict) or not providers:
        raise ValueError("请至少配置一个 Provider。")
    result = {}
    allowed_fields = {"protocol", "baseUrl", "models", "keyEnv", "auth", "timeoutSeconds", "responsesAdapter"}
    for name, item in providers.items():
        if not re.fullmatch(ROUTE_ID, name) or not isinstance(item, dict) or item.keys() - allowed_fields:
            raise ValueError("Provider 的名称或字段无效。")
        protocol = item.get("protocol")
        if not isinstance(protocol, str) or protocol not in ENDPOINTS:
            raise ValueError(f"{name} 的 protocol 应为 responses、chat-completions 或 messages。")
        base = item.get("baseUrl")
        if (not isinstance(base, str) or not base.isascii() or not base.isprintable()
                or any(char.isspace() for char in base)):
            raise ValueError(f"{name} 的服务地址无效。")
        url = urllib.parse.urlsplit(base)
        if (url.scheme not in ("https", "http") or not url.hostname or url.username is not None
                or url.query or url.fragment or url.port == 0):
            raise ValueError(f"{name} 的服务地址需为不含凭据或查询参数的 HTTP(S) API 根路径。")
        models = item.get("models")
        if (not isinstance(models, dict) or not models or
                not all(route_model(alias) and route_model(target) for alias, target in models.items())):
            raise ValueError(f"{name} 需要至少一组有效的模型别名与上游模型 ID。")
        timeout = item.get("timeoutSeconds", 180)
        if type(timeout) is not int or not 1 <= timeout <= 600:
            raise ValueError(f"{name} 的超时需为 1 至 600 秒。")
        adapter = item.get("responsesAdapter", False)
        if type(adapter) is not bool or adapter and protocol != "chat-completions":
            raise ValueError(f"{name} 的 Responses 转换需选择 Chat Completions 上游。")
        auth = item.get("auth", "x-api-key" if protocol == "messages" else "bearer")
        if auth not in ("x-api-key", "bearer"):
            raise ValueError(f"{name} 的 auth 应为 bearer 或 x-api-key。")
        key = env_secret(item["keyEnv"], environment) if "keyEnv" in item else ""
        if key and hmac.compare_digest(key, secret):
            raise ValueError(f"{name} 的上游凭据需与本机网关令牌分开。")
        result[name] = Provider(name, protocol, url, dict(models), timeout, key, adapter, auth)
    return GatewayConfig(port, result, secret)


def route_model(value):
    return (isinstance(value, str) and 0 < len(value) <= 200 and
            value.strip() == value and value.isprintable())


def loopback(hostname):
    if hostname == "localhost":
        return True
    try:
        return ipaddress.ip_address(hostname).is_loopback
    except ValueError:
        return False


def upstream_connection(provider, path, query=""):
    target = provider.base
    target_path = target.path.rstrip("/") + "/" + path
    request_target = target_path + ("?" + query if query else "")
    proxy = None
    if not loopback(target.hostname) and not urllib.request.proxy_bypass(target.netloc):
        proxy_url = urllib.request.getproxies().get(target.scheme)
        if proxy_url:
            proxy = urllib.parse.urlsplit(proxy_url)
            if proxy.scheme != "http" or not proxy.hostname:
                raise GatewayError(502, "proxy_unavailable", "网关的上游代理需为 HTTP 代理。")
    auth = {}
    if proxy is not None and proxy.username is not None:
        raw = urllib.parse.unquote(proxy.username) + ":" + urllib.parse.unquote(proxy.password or "")
        auth["Proxy-Authorization"] = "Basic " + base64.b64encode(raw.encode()).decode("ascii")
    connection_type = http.client.HTTPSConnection if target.scheme == "https" else http.client.HTTPConnection
    if proxy is None:
        return connection_type(target.hostname, target.port, timeout=CONNECT_TIMEOUT), request_target, {}
    connection = connection_type(proxy.hostname, proxy.port or 80, timeout=CONNECT_TIMEOUT)
    if target.scheme == "https":
        connection.set_tunnel(target.hostname, target.port or 443, headers=auth)
        return connection, request_target, {}
    return connection, target._replace(path=target_path, query=query).geturl(), auth


@contextmanager
def cancel_upstream_on_disconnect(downstream, upstream):
    done = threading.Event()

    def monitor():
        while not done.wait(0.15):
            try:
                readable, _, _ = select.select([downstream], [], [], 0)
                if not readable or downstream.recv(1, socket.MSG_PEEK):
                    continue
            except (OSError, ValueError):
                if done.is_set():
                    return
            try:
                upstream.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
            return

    thread = threading.Thread(target=monitor, name="ox-gateway-cancel", daemon=True)
    thread.start()
    try:
        yield
    finally:
        done.set()
        thread.join(timeout=0.25)


def sse_frames(response):
    """Yield exact wire bytes, event name and joined data for each SSE frame."""
    while True:
        lines = []
        size = 0
        data = []
        event = b""
        while True:
            line = response.readline(MAX_SSE_EVENT + 1)
            if not line:
                if lines:
                    raise ValueError("上游事件流在一条事件中间断开。")
                if response.length not in (None, 0):
                    raise ValueError("上游事件流早于声明的正文长度结束。")
                return
            size += len(line)
            if size > MAX_SSE_EVENT:
                raise ValueError("上游发送的单条事件过大。")
            lines.append(line)
            raw = line.rstrip(b"\r\n")
            if not raw:
                break
            name, _, value = raw.partition(b":")
            value = value.removeprefix(b" ")
            if name == b"event":
                event = value
            elif name == b"data":
                data.append(value)
        yield b"".join(lines), event, b"\n".join(data)


def chat_chunks(response, secrets):
    try:
        for _, _, data in sse_frames(response):
            if data == b"[DONE]":
                break
            if not data:
                continue
            chunk = json_object(data)
            error = chunk.get("error")
            if error is not None:
                message = error.get("message") if isinstance(error, dict) else None
                yield {"error": {"code": "upstream_error", "message": safe_message(message, secrets)}}
                return
            yield chunk
    except (OSError, http.client.HTTPException, ValueError, RecursionError):
        yield {"error": {"code": "upstream_incomplete", "message": "上游连接在完成前断开。"}}


def safe_message(message, secrets):
    fallback = "上游 Provider 返回请求错误。"
    if not isinstance(message, str):
        return fallback
    for secret in secrets:
        if secret:
            message = message.replace(secret, "[已隐藏]")
    return "".join(char for char in message if char.isprintable())[:600].strip() or fallback


def is_terminal(endpoint, event, data):
    if endpoint == "chat/completions":
        return data == b"[DONE]"
    terminal = ({b"response.completed", b"response.incomplete", b"response.failed", b"error"}
                if endpoint == "responses" else {b"message_stop", b"error"})
    if event in terminal:
        return True
    if not event and data:
        try:
            return str(json_object(data).get("type")).encode() in terminal
        except (ValueError, RecursionError):
            pass
    return False


def encode_json(data):
    return json.dumps(data, ensure_ascii=False, separators=(",", ":"), allow_nan=False).encode("utf-8")


class GatewayServer(ThreadingHTTPServer):
    request_queue_size = 32

    def __init__(self, config, protocol, receipts, *, log=None):
        self.config = config
        self.protocol = protocol
        self.receipts = receipts
        self.report = log or (lambda message: print(message, file=sys.stderr, flush=True))
        self.slots = threading.BoundedSemaphore(16)
        super().__init__(("127.0.0.1", config.port), GatewayHandler)
        if any(loopback(provider.base.hostname) and
               (provider.base.port or (443 if provider.base.scheme == "https" else 80)) == self.server_port
               for provider in config.providers.values()):
            self.server_close()
            raise ValueError("Provider 的上游地址指向当前网关，请检查端口。")

    def process_request(self, request, client_address):
        if not self.slots.acquire(blocking=False):
            self.shutdown_request(request)
            return
        try:
            super().process_request(request, client_address)
        except BaseException:
            self.slots.release()
            raise

    def process_request_thread(self, request, client_address):
        try:
            super().process_request_thread(request, client_address)
        finally:
            self.slots.release()

    def handle_error(self, request, client_address):
        self.report("网关请求处理失败。")


class GatewayHandler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def setup(self):
        self.request.settimeout(30)
        super().setup()
        self.started = False
        self.receipt = None
        self.codex_retry = False
        self.endpoint = ""
        self.query = ""
        self.request_id = uuid.uuid4().hex[:16]

    def log_message(self, format, *args):
        pass

    def _begin(self, status, mime, length=None):
        self.close_connection = True
        self.send_response(status)
        self.send_header("Content-Type", mime)
        self.send_header("Cache-Control", "no-store")
        self.send_header("Connection", "close")
        self.send_header("X-Ox-Request-Id", self.request_id)
        if length is not None:
            self.send_header("Content-Length", str(length))
        self.end_headers()
        self.started = True
        self.server.receipts.start_response(self.receipt, status, mime)

    def _write(self, payload):
        self.wfile.write(payload)
        self.server.receipts.append(self.receipt, payload)

    def _json(self, status, data):
        payload = encode_json(data)
        self._begin(status, "application/json", len(payload))
        self._write(payload)

    def _fail(self, error):
        if self.started:
            return False
        kind = ("authentication_error" if error.status in (401, 403) else
                "rate_limit_error" if error.status == 429 else
                "api_error" if error.status >= 500 else "invalid_request_error")
        body = {"error": {"type": kind, "message": str(error), "code": error.code}}
        if self.endpoint.startswith("messages"):
            body["type"] = "error"
        try:
            self._json(error.status, body)
            return True
        except OSError:
            return False

    def _select(self):
        self.close_connection = True
        path, separator, query = self.path.partition("?")
        match = ROUTE.fullmatch(path)
        if not match:
            raise GatewayError(404, "not_found", "网关路径不存在。")
        self.endpoint = match[2]
        if separator:
            if query != "beta=true" or self.endpoint not in ("messages", "messages/count_tokens"):
                raise GatewayError(400, "query_invalid", "此接口不支持该查询参数。")
            self.query = query
        host = self.headers.get_all("Host", [])
        accepted = {"127.0.0.1", "localhost"}
        accepted |= {f"{name}:{self.server.server_port}" for name in tuple(accepted)}
        if len(host) != 1 or host[0].lower() not in accepted:
            raise GatewayError(400, "host_invalid", "请使用网关的本机地址。")
        authorization = self.headers.get_all("Authorization", [])
        api_key = self.headers.get_all("x-api-key", [])
        token = self.server.config.secret
        supplied = None
        if len(authorization) == 1 and not api_key and authorization[0].startswith("Bearer "):
            supplied = authorization[0][7:]
        elif not authorization and len(api_key) == 1:
            supplied = api_key[0]
        if not supplied or not supplied.isascii() or not hmac.compare_digest(supplied, token):
            raise GatewayError(401, "unauthorized", "需要本机网关令牌。")
        provider = self.server.config.providers.get(match[1])
        if not provider:
            raise GatewayError(404, "provider_not_found", "找不到所选 Provider 路由。")
        return provider

    def do_GET(self):
        try:
            provider = self._select()
            if self.endpoint != "models":
                raise GatewayError(405, "method_not_allowed", "此接口使用 POST。")
            self._json(200, {"object": "list", "data": [
                {"id": alias, "object": "model", "created": 0, "owned_by": provider.name}
                for alias in provider.models
            ]})
        except GatewayError as error:
            self._fail(error)

    def _read_request(self):
        content_lengths = self.headers.get_all("Content-Length", [])
        if (self.headers.get("Transfer-Encoding") is not None or len(content_lengths) != 1
                or not re.fullmatch(r"[0-9]{1,10}", content_lengths[0])):
            raise GatewayError(411, "length_required", "请求需提供正文长度。")
        size = int(content_lengths[0])
        if size > MAX_JSON:
            raise GatewayError(413, "body_too_large", "请求正文超过网关容量。")
        try:
            raw = self.rfile.read(size)
            if len(raw) != size:
                raise ValueError()
            body = json_object(raw)
        except (ValueError, RecursionError):
            raise GatewayError(400, "invalid_json", "请求正文需为完整的 JSON 对象。") from None
        if type(body.get("stream", False)) is not bool:
            raise GatewayError(400, "stream_invalid", "stream 应为布尔值。")
        return body

    def _open_receipt(self, provider, body):
        keys = self.headers.get_all("Idempotency-Key", [])
        if keys and (len(keys) != 1 or not REPLAY_KEY.fullmatch(keys[0])):
            raise GatewayError(400, "idempotency_key_invalid", "Idempotency-Key 格式无效。")
        scope = (provider.name, self.endpoint)
        if not keys and self.endpoint == "responses" and (turn := self._codex_turn()):
            scope += turn
            self.codex_retry = True
        decision = self.server.receipts.begin(
            scope, keys[0] if keys else None, body, by_content=self.codex_retry)
        if decision.action == "replay":
            reply = decision.response
            self._begin(reply.status, reply.content_type, sum(map(len, reply.chunks)))
            for chunk in reply.chunks:
                self._write(chunk)
            return False
        failures = {
            "in_progress": (409, "此请求仍在处理中，可使用原请求键再次查询。"),
            "conflict": (409, "此请求键已用于另一份请求正文。"),
            "unavailable": (409, "原请求已提交，完整响应当前无法重放。"),
            "capacity": (503, "网关回执已满，请稍后重试。"),
        }
        if decision.action in failures:
            code, message = failures[decision.action]
            raise GatewayError(code, decision.action, message)
        self.receipt = decision.receipt
        return True

    def _codex_turn(self):
        values = self.headers.get_all("x-codex-turn-metadata", [])
        if len(values) != 1 or len(values[0]) > 8192:
            return ()
        try:
            meta = json_object(values[0])
        except (ValueError, RecursionError):
            return ()
        ids = (meta.get("thread_id"), meta.get("turn_id"))
        return ids if all(isinstance(value, str) and CODEX_ID.fullmatch(value) for value in ids) else ()

    def _vendor_headers(self, provider):
        if provider.protocol != "messages":
            return {}
        versions = self.headers.get_all("anthropic-version", ["2023-06-01"])
        beta = ", ".join(self.headers.get_all("anthropic-beta", []))
        if (len(versions) != 1 or not re.fullmatch(r"\d{4}-\d{2}-\d{2}", versions[0])
                or beta and not re.fullmatch(r"[A-Za-z0-9._, -]{1,2048}", beta)):
            raise GatewayError(400, "protocol_header_invalid", "Anthropic 版本或功能标识无效。")
        return {"anthropic-version": versions[0], **({"anthropic-beta": beta} if beta else {})}

    @staticmethod
    def _upstream_headers(provider, auth, vendor):
        headers = {"Accept": "application/json, text/event-stream", "Accept-Encoding": "identity",
                   "Content-Type": "application/json", "Connection": "close", **auth, **vendor}
        if provider.secret:
            if provider.auth == "bearer":
                headers["Authorization"] = f"Bearer {provider.secret}"
            else:
                headers["x-api-key"] = provider.secret
        return headers

    def _upstream_error(self, response, provider):
        message = None
        try:
            raw = response.read(65537)
            if len(raw) <= 65536 and response.length in (None, 0):
                error = json_object(raw).get("error")
                if isinstance(error, dict):
                    message = error.get("message")
        except (ValueError, RecursionError):
            pass
        return GatewayError(response.status if response.status >= 400 else 502, "upstream_error",
                            safe_message(message, (provider.secret, self.server.config.secret)))

    def do_POST(self):
        submitted = False
        complete = False
        provider = None
        model = None
        started = time.monotonic()
        try:
            provider = self._select()
            if not provider.accepts(self.endpoint):
                raise GatewayError(404, "protocol_unavailable", "此 Provider 未启用所选协议。")
            body = self._read_request()
            vendor = self._vendor_headers(provider)
            alias = body.get("model")
            if not isinstance(alias, str) or alias not in provider.models:
                raise GatewayError(400, "model_not_found", "请选择此路由已配置的模型别名。")
            model = provider.models[alias]
            converted = self.endpoint == "responses" and provider.protocol == "chat-completions"
            upstream_path = "chat/completions" if converted else self.endpoint
            if converted:
                try:
                    mapped = self.server.protocol.responses_to_chat({**body, "stream": True}, model)
                except self.server.protocol.ProtocolError as error:
                    raise GatewayError(400, "unsupported_request", str(error)) from None
            else:
                mapped = {**body, "model": model}
            payload = encode_json(mapped)
            if not self._open_receipt(provider, [body, vendor, self.query]):
                return
            conn, path, auth = upstream_connection(provider, upstream_path, self.query)
            with closing(conn):
                conn.connect()
                transport = conn.sock
                transport.settimeout(provider.timeout)
                with cancel_upstream_on_disconnect(self.connection, transport):
                    submitted = True
                    conn.request("POST", path, body=payload, headers=self._upstream_headers(provider, auth, vendor))
                    with conn.getresponse() as response:
                        if response.status != 200:
                            raise self._upstream_error(response, provider)
                        mime = (response.getheader("Content-Type") or "").split(";", 1)[0].strip().lower()
                        if converted and mime == "text/event-stream":
                            complete = self._convert_response(response, provider, model, body)
                        elif not converted and mime == "text/event-stream":
                            self._begin(200, mime)
                            for wire, event, data in sse_frames(response):
                                self._write(wire)
                                if is_terminal(self.endpoint, event, data):
                                    complete = True
                                    break
                        elif not converted and mime == "application/json":
                            result = response.read(MAX_JSON + 1)
                            if len(result) > MAX_JSON:
                                raise GatewayError(502, "upstream_body_too_large", "上游响应超过网关容量。")
                            if response.length not in (None, 0):
                                raise GatewayError(502, "upstream_incomplete", "上游响应在完成前断开。")
                            json_object(result)
                            self._begin(200, mime, len(result))
                            self._write(result)
                            complete = True
                        else:
                            raise GatewayError(502, "upstream_protocol_invalid", "上游返回的内容类型与所选协议不符。")
        except GatewayError as error:
            if self.codex_retry and error.status == 429 and error.code == "upstream_error":
                # 429 明确拒绝了本次请求，允许原客户端按其节奏重试。
                self.server.receipts.release(self.receipt)
                self.receipt = None
            complete = self._fail(error) and error.code == "upstream_error"
        except socket.timeout:
            self._fail(GatewayError(504 if submitted else 408, "request_timeout", "等待请求或上游响应超时。"))
        except (OSError, http.client.HTTPException, ValueError, RecursionError):
            self._fail(GatewayError(502 if submitted else 503, "upstream_unavailable",
                                    "未收到完整的上游响应。请检查 Provider 的连接与响应。"))
        finally:
            if submitted:
                self.server.receipts.finish(self.receipt, complete=complete)
            else:
                self.server.receipts.release(self.receipt)
            if submitted and provider is not None:
                state = "响应结束" if complete else "连接中断"
                elapsed = int((time.monotonic() - started) * 1000)
                self.server.report(f"{self.request_id}  {provider.name}  {model}  {state}  {elapsed} ms")

    def _convert_response(self, response, provider, model, request):
        streaming = request.get("stream") is True
        if streaming:
            self._begin(200, "text/event-stream")
        final = None
        received = False
        chunks = chat_chunks(response, (provider.secret, self.server.config.secret))
        for event, data in self.server.protocol.chat_to_responses(
                chunks, response_id=f"resp_{uuid.uuid4().hex}", model=model, request=request):
            if streaming:
                self._write(b"event: " + event.encode("ascii") + b"\ndata: " + encode_json(data) + b"\n\n")
            if event in ("response.completed", "response.incomplete", "response.failed"):
                final = data.get("response")
                received = event != "response.failed"
        if not streaming:
            if not isinstance(final, dict):
                raise GatewayError(502, "upstream_incomplete", "上游连接在完成前断开。")
            self._json(200, final)
        return received


def describe(config, output):
    for provider in config.providers.values():
        formats = provider.protocol + (" + responses" if provider.responses_adapter else "")
        print(f"{provider.name}  {formats}", file=output)
        for alias, model in provider.models.items():
            print(f"  {alias} → {model}", file=output)


def run(args, *, protocol, receipts, output=sys.stdout):
    config = load_config(args.config)
    if args.action == "check":
        describe(config, output)
        return 0
    with GatewayServer(config, protocol, receipts) as server:
        print(f"Ox 网关 http://127.0.0.1:{server.server_port}", file=output, flush=True)
        server.serve_forever()
    return 0
