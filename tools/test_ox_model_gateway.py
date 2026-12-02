import http.client
from collections import deque
from contextlib import ExitStack
from dataclasses import replace
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import select
import socket
import tempfile
import threading
import unittest

import ox_gateway_protocol as protocol
import ox_gateway_replay as replay
import ox_model_gateway as gateway


def sse(data):
    return b"data: " + (b"[DONE]" if data == "[DONE]" else gateway.encode_json(data)) + b"\n\n"


class Stub(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_POST(self):
        fields = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        self.server.requests.append((self.path, dict(self.headers), fields))
        self.server.handlers.popleft()(self)

    def answer(self, body, *, status=200, mime="application/json", length=None):
        self.send_response(status)
        self.send_header("Content-Type", mime)
        self.send_header("Content-Length", str(len(body) if length is None else length))
        self.send_header("Connection", "close")
        self.end_headers()
        self.wfile.write(body)
        self.close_connection = True

    def log_message(self, format, *args):
        pass


class ModelGatewayTest(unittest.TestCase):
    def setUp(self):
        self.stack = ExitStack()
        self.addCleanup(self.stack.close)
        upstream = self.serve(ThreadingHTTPServer(("127.0.0.1", 0), Stub))
        upstream.handlers = deque()
        upstream.requests = []
        self.upstream = upstream
        root = Path(self.stack.enter_context(tempfile.TemporaryDirectory()))
        path = root / "gateway.json"
        base_url = f"http://127.0.0.1:{upstream.server_port}"
        path.write_text(json.dumps({"port": 0, "providers": {
            "native": {"protocol": "responses", "baseUrl": base_url + "/v1",
                       "models": {"local": "fixture/actual"}, "keyEnv": "FIXTURE_UPSTREAM"},
            "messages": {"protocol": "messages", "baseUrl": base_url + "/anthropic/v1",
                         "models": {"local": "fixture/messages"}, "keyEnv": "FIXTURE_UPSTREAM"},
            "convert": {"protocol": "chat-completions", "baseUrl": base_url + "/v1",
                        "models": {"local": "fixture/chat"}, "keyEnv": "FIXTURE_UPSTREAM",
                        "responsesAdapter": True},
        }}), encoding="utf-8")
        self.local = "fixture-local-opaque"
        self.key = "fixture-upstream-opaque"
        config = gateway.load_config(path, environment={"OX_GATEWAY_TOKEN": self.local,
                                                        "FIXTURE_UPSTREAM": self.key})
        self.logs = []
        self.server = self.serve(gateway.GatewayServer(config, protocol, replay.ReplayStore(),
                                                      log=self.logs.append))

    def serve(self, server):
        self.stack.enter_context(server)
        thread = threading.Thread(target=server.serve_forever, args=(0.02,), daemon=True)
        thread.start()
        self.stack.callback(thread.join, 2)
        self.stack.callback(server.shutdown)
        return server

    def call(self, path, body=None, **headers):
        headers = {"Authorization": f"Bearer {self.local}", **headers}
        conn = http.client.HTTPConnection("127.0.0.1", self.server.server_port, timeout=3)
        try:
            conn.request("GET" if body is None else "POST", "/providers/" + path,
                         body=None if body is None else gateway.encode_json(body), headers=headers)
            response = conn.getresponse()
            return response.status, response.getheader("Content-Type"), response.read()
        finally:
            conn.close()

    def test_models_and_route_validation_stay_local(self):
        status, _, payload = self.call("native/v1/models")
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(payload)["data"][0]["id"], "local")
        self.assertEqual(self.call("native/v1/models", Authorization="Bearer invalid")[0], 401)
        self.assertEqual(self.call("native/v1/models", Host="example.invalid")[0], 400)
        self.assertEqual(self.call("missing/v1/models")[0], 404)
        self.assertEqual(self.call("native/v1/messages", {"model": "local"})[0], 404)
        self.assertEqual(self.call("messages/v1/messages?beta=false", {"model": "local"})[0], 400)
        self.assertEqual(self.call("native/v1/responses", {"model": "other"})[0], 400)
        self.assertEqual(self.upstream.requests, [])

    def test_managed_credential_matches_only_verified_port_and_route(self):
        self.server.config = replace(self.server.config, managed=True)
        port = self.server.server_port
        base = f"http://127.0.0.1:{port}/providers/native/v1"
        key = gateway.codex_route_token(base, lambda: self.local)
        self.assertEqual(key, gateway.scoped_token(self.local, port, "native"))
        self.assertEqual(self.call("native/v1/models", Authorization="Bearer " + key)[0], 200)
        self.assertEqual(self.call("native/v1/models")[0], 401)
        self.assertEqual(self.call("convert/v1/models", Authorization="Bearer " + key)[0], 401)
        other_port = port - 1 if port > 1 else port + 1
        other = gateway.scoped_token(self.local, other_port, "native")
        self.assertEqual(self.call("native/v1/models", Authorization="Bearer " + other)[0], 401)
        with self.assertRaisesRegex(ValueError, "路由未通过验证"):
            gateway.codex_route_token(base.replace("/native/", "/messages/"), lambda: self.local)
        with self.assertRaisesRegex(ValueError, "路由未通过验证"):
            gateway.codex_route_token(base, lambda: "different-fixture")
        with self.assertRaisesRegex(ValueError, "只用于"):
            gateway.codex_route_token(base.replace("127.0.0.1", "example.invalid"), lambda: self.local)
        self.assertEqual(self.upstream.requests, [])

    def test_native_stream_alias_credentials_and_idempotent_replay(self):
        wire = (b'event: response.output_text.delta\ndata: {"delta":"ready"}\n\n'
                b'event: response.completed\ndata: {"type":"response.completed"}\n\n')
        self.upstream.handlers.append(lambda stub: stub.answer(wire, mime="text/event-stream"))
        body = {"model": "local", "input": "sample", "stream": True}
        key = {"Idempotency-Key": "turn-one"}
        first = self.call("native/v1/responses", body, **key)
        self.assertEqual(first, (200, "text/event-stream", wire))
        self.assertEqual(self.call("native/v1/responses", body, **key), first)
        self.assertEqual(self.call("native/v1/responses", {**body, "input": "other"}, **key)[0], 409)
        [(path, headers, upstream)] = self.upstream.requests
        self.assertEqual(path, "/v1/responses")
        self.assertEqual(upstream, {**body, "model": "fixture/actual"})
        self.assertEqual(headers["Authorization"], f"Bearer {self.key}")
        self.assertNotIn("Idempotency-Key", headers)

    def test_messages_headers_are_forwarded_and_scope_the_receipt(self):
        self.upstream.handlers.append(lambda stub: stub.answer(b'{"input_tokens":8}'))
        body = {"model": "local", "messages": [{"role": "user", "content": "hello"}]}
        key = {"Idempotency-Key": "count-one"}
        first = self.call("messages/v1/messages/count_tokens?beta=true", body,
                          **{"anthropic-version": "2023-06-01", "anthropic-beta": "sample-v1", **key})
        self.assertEqual(first, (200, "application/json", b'{"input_tokens":8}'))
        self.assertEqual(self.call("messages/v1/messages/count_tokens", body, **key)[0], 409)
        [(path, headers, upstream)] = self.upstream.requests
        self.assertEqual(path, "/anthropic/v1/messages/count_tokens?beta=true")
        self.assertEqual(upstream["model"], "fixture/messages")
        self.assertEqual(headers["x-api-key"], self.key)
        self.assertEqual(headers["anthropic-beta"], "sample-v1")
        self.assertNotIn("Authorization", headers)

    def test_truncated_json_cannot_be_replayed_or_submitted_again(self):
        self.upstream.handlers.append(lambda stub: stub.answer(b"{}", length=20))
        key = {"Idempotency-Key": "partial"}
        body = {"model": "local", "input": "sample"}
        status, _, payload = self.call("native/v1/responses", body, **key)
        self.assertEqual(status, 502)
        self.assertEqual(json.loads(payload)["error"]["code"], "upstream_incomplete")
        self.assertEqual(self.call("native/v1/responses", body, **key)[0], 409)
        self.assertEqual(len(self.upstream.requests), 1)

    def test_codex_retry_recovers_only_same_thread_turn_and_body(self):
        replies = [b'{"id":"first"}', b'{"id":"tool"}', b'{"id":"next"}', b'{"id":"other"}']
        for reply in replies:
            self.upstream.handlers.append(lambda stub, result=reply: stub.answer(result))
        body = {"model": "local", "input": "write a heading", "stream": False}

        def call(fields, thread="thread-one", turn="turn-one", **headers):
            metadata = json.dumps({"thread_id": thread, "turn_id": turn, "window_id": "ignored"})
            return self.call("native/v1/responses", fields, **{"x-codex-turn-metadata": metadata, **headers})

        self.assertEqual(call(body)[2], replies[0])
        self.assertEqual(call(dict(reversed(list(body.items()))))[2], replies[0])
        self.assertEqual(call({**body, "input": [{"type": "function_call_output", "call_id": "call_one",
                                                 "output": "result"}]})[2], replies[1])
        self.assertEqual(call(body, turn="turn-two")[2], replies[2])
        self.assertEqual(call(body, thread="thread-two")[2], replies[3])
        self.assertEqual(len(self.upstream.requests), 4)

    def test_codex_retry_does_not_resubmit_after_uncertain_disconnect(self):
        def disconnect(stub):
            stub.connection.shutdown(socket.SHUT_RDWR)
            stub.close_connection = True

        self.upstream.handlers.append(disconnect)
        body = {"model": "local", "input": "fixture"}
        headers = {"x-codex-turn-metadata": '{"thread_id":"thread-one","turn_id":"turn-one"}'}
        self.assertEqual(self.call("native/v1/responses", body, **headers)[0], 502)
        status, _, result = self.call("native/v1/responses", body, **headers)
        self.assertEqual(status, 409)
        self.assertEqual(json.loads(result)["error"]["code"], "unavailable")
        self.assertEqual(len(self.upstream.requests), 1)

    def test_codex_can_retry_explicit_rate_limit_but_explicit_key_has_precedence(self):
        self.upstream.handlers.append(lambda stub: stub.answer(b'{"error":{"message":"busy"}}', status=429))
        self.upstream.handlers.append(lambda stub: stub.answer(b'{"id":"retry-ok"}'))
        self.upstream.handlers.append(lambda stub: stub.answer(b'{"id":"separate-key"}'))
        body = {"model": "local", "input": "fixture"}
        headers = {"x-codex-turn-metadata": '{"thread_id":"thread-one","turn_id":"turn-one"}'}
        self.assertEqual(self.call("native/v1/responses", body, **headers)[0], 429)
        self.assertEqual(self.call("native/v1/responses", body, **headers)[2], b'{"id":"retry-ok"}')
        headers["Idempotency-Key"] = "explicit"
        self.assertEqual(self.call("native/v1/responses", body, **headers)[2], b'{"id":"separate-key"}')
        self.assertEqual(self.call("native/v1/responses", {**body, "input": "modified"}, **headers)[0], 409)
        self.assertEqual(len(self.upstream.requests), 3)

    def test_explicit_upstream_error_is_redacted_and_replayed(self):
        payload = gateway.encode_json({"error": {"message": f"Limited {self.key} and {self.local}"}})
        self.upstream.handlers.append(lambda stub: stub.answer(payload, status=429))
        body = {"model": "local", "input": "sample"}
        key = {"Idempotency-Key": "throttled"}
        first = self.call("native/v1/responses", body, **key)
        self.assertEqual(first[0], 429)
        self.assertIn("Limited", json.loads(first[2])["error"]["message"])
        self.assertNotIn(self.key.encode(), first[2])
        self.assertNotIn(self.local.encode(), first[2])
        self.assertEqual(self.call("native/v1/responses", body, **key), first)

    def test_converted_stream_reaches_response_terminal_with_usage(self):
        payload = (sse({"choices": [{"index": 0, "delta": {"content": "流式内容"}, "finish_reason": None}]})
                   + sse({"choices": [{"index": 0, "delta": {}, "finish_reason": "stop"}]})
                   + sse({"choices": [], "usage": {"prompt_tokens": 8, "completion_tokens": 4, "total_tokens": 12}})
                   + sse("[DONE]"))
        self.upstream.handlers.append(lambda stub: stub.answer(payload, mime="text/event-stream"))
        status, mime, wire = self.call("convert/v1/responses",
                                       {"model": "local", "input": "say it", "stream": True})
        self.assertEqual((status, mime), (200, "text/event-stream"))
        events = [json.loads(line[6:]) for line in wire.splitlines() if line.startswith(b"data: ")]
        self.assertTrue(any(item.get("delta") == "流式内容" for item in events))
        completed = events[-1]
        self.assertEqual(completed["type"], "response.completed")
        self.assertEqual(completed["response"]["usage"]["total_tokens"], 12)
        [(path, _, upstream)] = self.upstream.requests
        self.assertEqual(path, "/v1/chat/completions")
        self.assertEqual(upstream["model"], "fixture/chat")
        self.assertEqual(upstream["messages"][0]["content"], "say it")

    def test_downstream_cancel_closes_upstream_before_response_headers(self):
        entered, disconnected = threading.Event(), threading.Event()

        def wait_for_disconnect(stub):
            entered.set()
            ready, _, _ = select.select([stub.connection], [], [], 2.0)
            if ready and stub.connection.recv(1) == b"":
                disconnected.set()
            stub.close_connection = True

        self.upstream.handlers.append(wait_for_disconnect)
        with socket.create_connection(("127.0.0.1", self.server.server_port), timeout=2) as conn:
            body = gateway.encode_json({"model": "local", "input": "sample"})
            headers = ("POST /providers/native/v1/responses HTTP/1.1\r\n"
                       f"Host: 127.0.0.1\r\nAuthorization: Bearer {self.local}\r\n"
                       f"Content-Length: {len(body)}\r\n\r\n")
            conn.sendall(headers.encode() + body)
            self.assertTrue(entered.wait(1.5))
        self.assertTrue(disconnected.wait(1.5))


if __name__ == "__main__":
    unittest.main()
