#!/usr/bin/env python3
"""Protocol and normalization tests for tools/ox-harness-bridge.py.

Run: python3 -m unittest tools/test_ox_harness_bridge.py -v
No external harness is contacted; fake is in-process and real CLI parsers are
fed recorded event shapes.
"""

import importlib.util
import hashlib
import http.client
import socket
import urllib.parse
from unittest import mock
import json
import os
import sys
import tempfile
import threading
import unittest
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location(
    "ox_harness_bridge", ROOT / "ox-harness-bridge.py")
bridge = importlib.util.module_from_spec(spec)
sys.modules["ox_harness_bridge"] = bridge
spec.loader.exec_module(bridge)


class BridgeHttpTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.token = "test-token-0123456789"
        args = bridge.parse_args([
            "--host", "127.0.0.1", "--port", "0",
            "--workdir", cls.tmp.name,
            "--allow-root", cls.tmp.name,
            "--state-dir", cls.tmp.name + "/state",
            "--token", cls.token, "--enable-fake",
            "--turn-timeout", "20", "--compact-timeout", "20",
        ])
        cls.bridge = bridge.Bridge(args)
        cls.server = bridge.BridgeHTTPServer(("127.0.0.1", 0), cls.bridge)
        cls.port = cls.server.server_address[1]
        cls.thread = threading.Thread(target=cls.server.serve_forever, daemon=True)
        cls.thread.start()

    @classmethod
    def tearDownClass(cls):
        cls.server.shutdown()
        cls.server.server_close()
        bridge.OPENCODE_SERVER.stop_all()
        cls.tmp.cleanup()

    def request(self, method, path, body=None, token=None, raw=False):
        data = None if body is None else json.dumps(body).encode()
        req = urllib.request.Request(
            f"http://127.0.0.1:{self.port}{path}", data=data, method=method,
            headers={"Content-Type": "application/json",
                     "Authorization": "Bearer " + (token or self.token)})
        with urllib.request.urlopen(req, timeout=20) as resp:
            payload = resp.read()
            return resp.status, (payload if raw else json.loads(payload or b"{}"))

    def create(self, harness="fake", **extra):
        body = {"harness": harness, "cwd": self.tmp.name}
        body.update(extra)
        code, obj = self.request("POST", "/v1/sessions", body)
        self.assertEqual(code, 201, obj)
        return obj["session"]

    def turn(self, sid, text, attachments=None):
        body = {"text": text}
        if attachments:
            body["attachments"] = attachments
        code, raw = self.request("POST", f"/v1/sessions/{sid}/turns", body, raw=True)
        self.assertEqual(code, 200)
        return [json.loads(line) for line in raw.decode().splitlines() if line.strip()]

    def put_upload(self, sid, chunks, size, digest, name="中文图像.png", mime="image/png", kind="image", token=None, message_source=None):
        message_source = message_source or hashlib.sha256(b"test-message").hexdigest()
        key = hashlib.sha256((digest + "\0" + mime + "\0" + kind + "\0" + name + "\0" + message_source).encode()).hexdigest()
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=20)
        conn.putrequest("PUT", f"/v1/sessions/{sid}/attachments/{key}")
        for name_, value in {"Authorization": "Bearer " + (token or self.token),
                "Content-Length": str(size), "Content-Type": "application/octet-stream",
                "X-Ox-Name": urllib.parse.quote(name), "X-Ox-Mime": mime,
                "X-Ox-Kind": kind, "X-Ox-SHA256": digest, "X-Ox-Source": message_source}.items():
            conn.putheader(name_, value)
        conn.endheaders()
        try:
            for chunk in chunks:
                conn.send(chunk)
            response = conn.getresponse()
            return key, response.status, json.loads(response.read())
        finally:
            conn.close()

    def small_upload(self, sid, data=b"\x89PNG\r\ncontrolled original image", **kwargs):
        return self.put_upload(sid, [data], len(data), hashlib.sha256(data).hexdigest(), **kwargs)

    def test_stream_upload_original_bytes_sha_and_real_turn_reference(self):
        sess = self.create(); sid = sess["session_id"]
        data = b"\x89PNG\r\nORIGINAL_BYTES_\0\xff"
        key, status, result = self.small_upload(sid, data)
        self.assertEqual(status, 201, result)
        self.assertEqual(result["attachment"]["sha256"], hashlib.sha256(data).hexdigest())
        self.assertEqual(result["attachment"]["name"], "中文图像.png")
        code, fetched = self.request("GET", f"/v1/sessions/{sid}/attachments/{key}")
        self.assertEqual(code, 200); self.assertNotIn("path", fetched["attachment"])
        events = self.turn(sid, "read original", [{"id": key}])
        self.assertEqual(events[-1]["type"], "done")
        record = self.bridge.uploaded(self.bridge.registry.get(sid), key)
        self.assertEqual(Path(record["path"]).read_bytes(), data)
        self.assertIn(record["path"], events[-1]["text"])
        self.assertEqual(Path(record["path"]).stat().st_mode & 0o777, 0o600)

    def test_stream_64m_file_is_transferred_in_chunks(self):
        sess = self.create(); block = bytes(range(256)) * 256
        checksum = hashlib.sha256()
        for _ in range(1024): checksum.update(block)
        key, status, result = self.put_upload(sess["session_id"], (block for _ in range(1024)),
                64 * 1024 * 1024, checksum.hexdigest(), name="完整64MB.bin", mime="application/octet-stream", kind="file")
        self.assertEqual(status, 201, result)
        record = self.bridge.uploaded(self.bridge.registry.get(sess["session_id"]), key)
        self.assertEqual(record["bytes"], 64 * 1024 * 1024)
        self.assertEqual(record["sha256"], checksum.hexdigest())

    def test_stream_wrong_checksum_does_not_publish_or_leave_partial(self):
        sess = self.create(); key, status, _ = self.put_upload(sess["session_id"], [b"modified"], 8, "0" * 64)
        self.assertEqual(status, 400)
        self.assertIsNone(self.bridge.uploaded(self.bridge.registry.get(sess["session_id"]), key))
        self.assertFalse(list((Path(self.tmp.name) / ".ox-attachments" / sess["session_id"]).iterdir()))

    def test_stream_uploads_cannot_cross_session_ownership(self):
        owner = self.create(); other = self.create(); key, code, _ = self.small_upload(owner["session_id"])
        self.assertEqual(code, 201)
        with self.assertRaises(urllib.error.HTTPError) as ctx:
            self.request("GET", f"/v1/sessions/{other['session_id']}/attachments/{key}")
        self.assertEqual(ctx.exception.code, 404)
        ctx.exception.close()
        events = self.turn(other["session_id"], "wrong owner", [{"id": key}])
        self.assertEqual(events[-1]["type"], "error")
        self.assertEqual(self.bridge.registry.get(other["session_id"]).turn_count, 0)

    def test_stream_retry_and_registry_reload_keep_same_owned_file(self):
        sess = self.create(); sid = sess["session_id"]; key, code, _ = self.small_upload(sid)
        self.assertEqual(code, 201); first = self.bridge.uploaded(self.bridge.registry.get(sid), key)
        key2, code, _ = self.small_upload(sid)
        self.assertEqual(code, 201); self.assertEqual(key2, key)
        second = self.bridge.uploaded(self.bridge.registry.get(sid), key)
        self.assertEqual(first["path"], second["path"])
        self.assertEqual(len(list(Path(first["path"]).parent.iterdir())), 1)
        cold = bridge.Bridge(self.bridge.args)
        self.assertEqual(cold.uploaded(cold.registry.get(sid), key)["sha256"], first["sha256"])

    def test_stream_changed_remote_file_fails_before_native_turn(self):
        sess = self.create(); sid = sess["session_id"]; key, code, _ = self.small_upload(sid)
        self.assertEqual(code, 201); record = self.bridge.uploaded(self.bridge.registry.get(sid), key)
        Path(record["path"]).write_bytes(b"changed")
        with self.assertRaises(urllib.error.HTTPError) as ctx:
            self.request("GET", f"/v1/sessions/{sid}/attachments/{key}")
        self.assertEqual(ctx.exception.code, 409)
        ctx.exception.close()
        events = self.turn(sid, "do not consume changed file", [{"id": key}])
        self.assertEqual(events[-1]["type"], "error"); self.assertEqual(self.bridge.registry.get(sid).turn_count, 0)

    def test_stream_symlink_directory_cannot_escape_workspace(self):
        folder = Path(self.tmp.name) / "symlink-upload"; folder.mkdir()
        elsewhere = Path(self.tmp.name) / "outside-upload"; elsewhere.mkdir()
        (folder / ".ox-attachments").symlink_to(elsewhere, target_is_directory=True)
        sess = self.create(cwd=str(folder)); _, code, _ = self.small_upload(sess["session_id"])
        self.assertEqual(code, 400); self.assertEqual(list(elsewhere.iterdir()), [])

    def test_stream_registry_failure_is_not_acknowledged_and_retry_recovers(self):
        sess = self.create(); sid = sess["session_id"]
        with mock.patch.object(self.bridge.registry, "save", side_effect=OSError("controlled disk failure")):
            key, code, _ = self.small_upload(sid)
        self.assertEqual(code, 500); self.assertIsNone(self.bridge.uploaded(self.bridge.registry.get(sid), key))
        key2, code, result = self.small_upload(sid)
        self.assertEqual(code, 201, result); self.assertEqual(key2, key)
        self.assertIsNotNone(self.bridge.uploaded(self.bridge.registry.get(sid), key))

    def test_stream_oversize_and_unauthorized_requests_are_rejected_before_read(self):
        sess = self.create(); sid = sess["session_id"]
        for size, kind in [(16 * 1024 * 1024 + 1, "image"), (64 * 1024 * 1024 + 1, "file")]:
            _, code, _ = self.put_upload(sid, [], size, "0" * 64, kind=kind)
            self.assertEqual(code, 400)
        _, code, _ = self.small_upload(sid, token="wrong")
        self.assertEqual(code, 401)
        self.assertEqual(self.bridge.registry.get(sid).uploads, {})

    def test_stream_more_than_eight_references_are_not_silently_dropped(self):
        sess = self.create(); key, code, _ = self.small_upload(sess["session_id"])
        self.assertEqual(code, 201)
        events = self.turn(sess["session_id"], "nine references", [{"id": key}] * 9)
        self.assertEqual(events[-1]["type"], "error")
        self.assertEqual(self.bridge.registry.get(sess["session_id"]).turn_count, 0)

    def test_stream_interrupted_upload_removes_partial_and_has_no_receipt(self):
        sess = self.create(); sid = sess["session_id"]
        content = b"x" * 65536; digest = hashlib.sha256(content).hexdigest()
        message_source = hashlib.sha256(b"partial-message").hexdigest()
        key = hashlib.sha256((digest + "\0application/octet-stream\0file\0partial.bin\0" + message_source).encode()).hexdigest()
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
        conn.putrequest("PUT", f"/v1/sessions/{sid}/attachments/{key}")
        for name, value in {"Authorization": "Bearer " + self.token, "Content-Length": str(len(content)),
                "X-Ox-SHA256": digest, "X-Ox-Source": message_source, "X-Ox-Name": "partial.bin", "X-Ox-Mime": "application/octet-stream", "X-Ox-Kind": "file"}.items():
            conn.putheader(name, value)
        conn.endheaders(); conn.send(content[:1024]); conn.sock.shutdown(socket.SHUT_WR)
        try:
            response = conn.getresponse(); body = response.read()
            self.assertEqual(response.status, 400, body)
        finally:
            conn.close()
        self.assertIsNone(self.bridge.uploaded(self.bridge.registry.get(sid), key))
        self.assertEqual(list((Path(self.tmp.name) / ".ox-attachments" / sid).iterdir()), [])

    def test_stream_image_limit_and_capability_are_actual(self):
        _, health = self.request("GET", "/v1/health")
        self.assertEqual(health["uploads"]["max_image_bytes"], 16 * 1024 * 1024)
        self.assertEqual(health["uploads"]["max_file_bytes"], 64 * 1024 * 1024)
        self.assertEqual(health["uploads"]["scope"], "session")
        sess = self.create(); block = bytes(range(256)) * 256; checksum = hashlib.sha256()
        for _ in range(256): checksum.update(block)
        key, code, result = self.put_upload(sess["session_id"], (block for _ in range(256)), 16 * 1024 * 1024,
                checksum.hexdigest(), name="原始图.png", mime="image/png", kind="image")
        self.assertEqual(code, 201, result)
        self.assertEqual(self.bridge.uploaded(self.bridge.registry.get(sess["session_id"]), key)["bytes"], 16 * 1024 * 1024)

    def test_stream_same_bytes_under_different_names_do_not_mutate_prior_receipt(self):
        sess = self.create(); sid = sess["session_id"]
        first, code, _ = self.small_upload(sid, name="first.png"); self.assertEqual(code, 201)
        second, code, _ = self.small_upload(sid, name="second.png"); self.assertEqual(code, 201)
        self.assertNotEqual(first, second)
        self.assertEqual(self.bridge.uploaded(self.bridge.registry.get(sid), first)["name"], "first.png")
        self.assertEqual(self.bridge.uploaded(self.bridge.registry.get(sid), second)["name"], "second.png")

    def test_stream_explicit_new_message_can_reupload_without_overwriting_changed_old_copy(self):
        sess = self.create(); sid = sess["session_id"]
        old, code, _ = self.small_upload(sid); self.assertEqual(code, 201)
        old_path = Path(self.bridge.uploaded(self.bridge.registry.get(sid), old)["path"])
        old_path.write_bytes(b"remote edited working copy")
        new, code, _ = self.small_upload(sid, message_source=hashlib.sha256(b"explicit-new-message").hexdigest())
        self.assertEqual(code, 201); self.assertNotEqual(old, new)
        self.assertEqual(old_path.read_bytes(), b"remote edited working copy")
        self.assertNotEqual(Path(self.bridge.uploaded(self.bridge.registry.get(sid), new)["path"]), old_path)

    def test_stream_historical_index_keeps_more_than_eight_distinct_files(self):
        sess = self.create(); sid = sess["session_id"]; refs=[]
        for i in range(9):
            key, code, _ = self.small_upload(sid, message_source=hashlib.sha256(("history-"+str(i)).encode()).hexdigest())
            self.assertEqual(code, 201); refs.append({"id":key})
        code, raw = self.request("POST", f"/v1/sessions/{sid}/turns", {"text":"review historical files","history_attachments":refs}, raw=True)
        events=[json.loads(line) for line in raw.decode().splitlines() if line.strip()]
        self.assertEqual(code,200); self.assertEqual(events[-1]["type"],"done")
        for ref in refs:
            self.assertIn(self.bridge.uploaded(self.bridge.registry.get(sid),ref["id"])["path"],events[-1]["text"])
        self.assertEqual(self.bridge.registry.get(sid).turn_count,1)

    def test_stream_historical_index_cannot_borrow_another_sessions_upload(self):
        owner=self.create();other=self.create();key,code,_=self.small_upload(owner["session_id"]);self.assertEqual(code,201)
        _, raw=self.request("POST", f"/v1/sessions/{other['session_id']}/turns", {"text":"wrong historical source","history_attachments":[{"id":key}]},raw=True)
        events=[json.loads(line) for line in raw.decode().splitlines() if line.strip()]
        self.assertEqual(events[-1]["type"],"error");self.assertEqual(self.bridge.registry.get(other["session_id"]).turn_count,0)

    def test_stream_publication_does_not_require_hard_link_permission(self):
        sess=self.create()
        with mock.patch.object(bridge.os,"link",side_effect=PermissionError("Android sandbox forbids hard links")):
            key,code,result=self.small_upload(sess["session_id"])
        self.assertEqual(code,201,result)
        stored=self.bridge.uploaded(self.bridge.registry.get(sess["session_id"]),key)
        self.assertTrue(Path(stored["path"]).is_file())

    def test_stream_old_flat_receipt_survives_upgrade_reload_and_retry(self):
        sess = self.create(); sid = sess["session_id"]
        key, code, _ = self.small_upload(sid)
        self.assertEqual(code, 201)
        stored = self.bridge.uploaded(self.bridge.registry.get(sid), key)
        current = Path(stored["path"])
        flat = current.parent.parent / (key + ".png")
        current.rename(flat); current.parent.rmdir()
        with self.bridge.registry.lock:
            self.bridge.registry.get(sid).uploads[key]["file"] = flat.name
            self.bridge.registry.save()
        cold = bridge.Bridge(self.bridge.args)
        self.assertEqual(cold.uploaded(cold.registry.get(sid), key)["path"], str(flat))
        _, receipt = self.request("GET", f"/v1/sessions/{sid}/attachments/{key}")
        self.assertEqual(receipt["attachment"]["sha256"], stored["sha256"])
        _, code, _ = self.small_upload(sid)
        self.assertEqual(code, 201)
        self.assertEqual(self.bridge.uploaded(self.bridge.registry.get(sid), key)["path"], str(flat))
        self.assertFalse((flat.parent / key).exists())

    def test_health_requires_token(self):
        with self.assertRaises(urllib.error.HTTPError) as ctx:
            self.request("GET", "/v1/health", token="wrong")
        self.assertEqual(ctx.exception.code, 401)
        ctx.exception.close()
        code, obj = self.request("GET", "/v1/health")
        self.assertEqual(code, 200)
        self.assertTrue(obj["ok"])
        self.assertEqual(obj["bridge"], "orionekox-harness-bridge")
        self.assertIn("fake", obj["harnesses"])
        self.assertTrue(obj["harnesses"]["fake"]["found"])

    def test_fake_turn_events_and_done(self):
        sess = self.create()
        events = self.turn(sess["session_id"], "hello")
        kinds = [e["type"] for e in events]
        self.assertIn("text", kinds)
        self.assertIn("tool_call", kinds)
        self.assertIn("tool_result", kinds)
        self.assertEqual(kinds[-1], "done")
        self.assertEqual(events[0]["type"], "session")
        done = events[-1]
        self.assertEqual(done["text"], "fake:hello")
        self.assertEqual(done["native_session"], sess["session_id"])
        self.assertIn("context", done)
        self.assertEqual(done["context"]["prompt_tokens"], len("hello"))
        self.assertEqual(done["context"]["context_budget"], 1000)
        # second turn resumes the same fake session
        events2 = self.turn(sess["session_id"], "again")
        self.assertEqual(events2[-1]["session_id"], sess["session_id"])

    def test_context_endpoint_reports_harness_state(self):
        sess = self.create()
        code, obj = self.request("GET", f"/v1/sessions/{sess['session_id']}/context")
        self.assertEqual(code, 200)
        self.assertTrue(obj["ok"])
        self.assertEqual(obj["context"], {})
        self.turn(sess["session_id"], "hello context")
        code, obj = self.request("GET", f"/v1/sessions/{sess['session_id']}/context")
        self.assertEqual(code, 200)
        self.assertEqual(obj["harness"], "fake")
        self.assertEqual(obj["context"]["prompt_tokens"], len("hello context"))
        self.assertEqual(obj["context"]["context_budget"], 1000)
        self.assertFalse(obj["context"]["should_compact"])
        self.assertIn("usage", obj["context"])

    def test_fake_attachment_is_written(self):
        sess = self.create()
        payload = {"name": "../evil name.txt", "mime": "text/plain",
                   "kind": "file",
                   "base64": "aGVsbG8tYXR0YWNobWVudA=="}
        events = self.turn(sess["session_id"], "with file", [payload])
        joined = " ".join(e.get("text", "") for e in events)
        self.assertIn("attachments=", joined)
        files = list((Path(self.tmp.name) / ".ox-attachments").glob("*"))
        self.assertTrue(files)
        self.assertNotIn("evil name", files[0].name)
        self.assertEqual(files[0].read_text(), "hello-attachment")

    def test_fake_error_event(self):
        sess = self.create()
        events = self.turn(sess["session_id"], "please fail")
        self.assertIn("error", [e["type"] for e in events])
        self.assertNotIn("done", [e["type"] for e in events])

    def test_fake_compact(self):
        sess = self.create()
        code, obj = self.request(
            "POST", f"/v1/sessions/{sess['session_id']}/compact", {})
        self.assertEqual(code, 200)
        self.assertTrue(obj["ok"])
        self.assertIn("fake compaction", obj["result"])
        self.assertEqual(obj["session_id"], sess["session_id"])

    def test_session_persistence(self):
        sess = self.create()
        reloaded = bridge.Registry(Path(self.tmp.name) / "state" / "sessions.json")
        found = reloaded.get(sess["session_id"])
        self.assertIsNotNone(found)
        self.assertEqual(found.harness, "fake")

    def test_unknown_session_and_harness(self):
        with self.assertRaises(urllib.error.HTTPError) as ctx:
            self.request("POST", "/v1/sessions/oxs_0000000000000000/turns",
                         {"text": "x"})
        self.assertEqual(ctx.exception.code, 404)
        ctx.exception.close()
        with self.assertRaises(urllib.error.HTTPError) as ctx:
            self.request("POST", "/v1/sessions", {"harness": "nope"})
        self.assertEqual(ctx.exception.code, 400)
        ctx.exception.close()

    def test_delete_session(self):
        sess = self.create()
        code, obj = self.request("DELETE", f"/v1/sessions/{sess['session_id']}")
        self.assertEqual(code, 200)
        self.assertTrue(obj["ok"])
        with self.assertRaises(urllib.error.HTTPError) as ctx:
            self.request("GET", f"/v1/sessions/{sess['session_id']}")
        self.assertEqual(ctx.exception.code, 404)
        ctx.exception.close()


class ParserTest(unittest.TestCase):
    def state(self, sid="oxs_0123456789abcdef", native=""):
        return {"session": sid, "native": native, "text": "", "final": "",
                "usage": {}, "is_error": False, "error_text": "",
                "result_seen": False, "saw_partial": False,
                "tools_seen": set(), "tool_names": {}}

    def test_commandcode_text_tool_and_done(self):
        st = self.state()
        events = []
        fixtures = [
            {"type": "event", "event": {"type": "run_start", "sessionId": "abc"}},
            {"type": "event", "event": {"type": "text_delta", "delta": "O"}},
            {"type": "event", "event": {"type": "text_delta", "delta": "K"}},
            {"type": "event", "event": {"type": "tool_queued",
                                        "toolCallId": "t1", "toolName": "bash",
                                        "input": {"command": "echo hi"}}},
            {"type": "event", "event": {"type": "tool_completed",
                                        "toolCallId": "t1", "toolName": "bash",
                                        "result": "hi"}},
            {"type": "event", "event": {"type": "run_end", "result": {
                "finalText": "OK", "nextState": {"sessionId": "abc"}}}},
            {"type": "result", "subtype": "success", "sessionId": "abc",
             "finalText": "OK"},
        ]
        for fixture in fixtures:
            events.extend(bridge.parse_commandcode_event(fixture, st))
        kinds = [e["type"] for e in events]
        self.assertEqual(st["native"], "abc")
        self.assertEqual(st["final"], "OK")
        self.assertIn("tool_call", kinds)
        self.assertIn("tool_result", kinds)
        self.assertEqual([e["text"] for e in events if e["type"] == "text"], ["O", "K"])

    def test_commandcode_error_result(self):
        st = self.state()
        list(bridge.parse_commandcode_event(
            {"type": "result", "subtype": "error", "sessionId": "abc",
             "error": "Rate limit exceeded."}, st))
        self.assertTrue(st["is_error"])
        self.assertIn("Rate limit", st["error_text"])

    def test_opencode_text_and_tool(self):
        st = self.state()
        events = []
        events.extend(bridge.parse_opencode_event(
            {"type": "step_start", "sessionID": "ses_1", "part": {}}, st))
        events.extend(bridge.parse_opencode_event(
            {"type": "tool_use", "sessionID": "ses_1", "part": {
                "type": "tool", "tool": "shell",
                "state": {"status": "completed", "input": {"command": "printf x"},
                          "output": "x"}}}, st))
        events.extend(bridge.parse_opencode_event(
            {"type": "text", "sessionID": "ses_1",
             "part": {"text": "x"}}, st))
        self.assertEqual(st["native"], "ses_1")
        self.assertIn("session", [e["type"] for e in events])
        call = [e for e in events if e["type"] == "tool_call"][0]
        self.assertEqual(call["name"], "shell")
        result = [e for e in events if e["type"] == "tool_result"][0]
        self.assertEqual(result["content"], "x")

    def test_claude_partial_and_tool(self):
        st = self.state(native="11111111-1111-1111-1111-111111111111")
        events = []
        events.extend(bridge.parse_claude_event(
            {"type": "system", "subtype": "init",
             "session_id": st["native"], "model": "m", "tools": ["Bash"]}, st))
        events.extend(bridge.parse_claude_event(
            {"type": "stream_event", "event": {
                "type": "content_block_delta",
                "delta": {"type": "text_delta", "text": "hi"}}}, st))
        events.extend(bridge.parse_claude_event(
            {"type": "assistant", "message": {"content": [
                {"type": "text", "text": "hi"},
                {"type": "tool_use", "id": "tu1", "name": "Bash",
                 "input": {"command": "true"}}]}}, st))
        events.extend(bridge.parse_claude_event(
            {"type": "user", "message": {"content": [
                {"type": "tool_result", "tool_use_id": "tu1",
                 "content": [{"type": "text", "text": "done"}]}]}}, st))
        events.extend(bridge.parse_claude_event(
            {"type": "result", "session_id": st["native"], "result": "hi",
             "is_error": False, "usage": {"input_tokens": 3}}, st))
        self.assertTrue(st["saw_partial"])
        self.assertEqual(st["final"], "hi")
        # partial delta only once, not duplicated by the assistant message
        self.assertEqual([e["text"] for e in events if e["type"] == "text"], ["hi"])
        result = [e for e in events if e["type"] == "tool_result"][0]
        self.assertEqual(result["name"], "Bash")
        self.assertEqual(result["content"], "done")

    def test_opencode_context_normalization(self):
        ctx = bridge.merge_opencode_session_context({}, {"data": {
            "tokens": {"input": 1197, "output": 73, "reasoning": 320,
                       "cache": {"read": 15296, "write": 5}},
            "model": {"id": "mimo-v2.6-flash-free", "providerID": "opencode"},
            "cost": 0}})
        self.assertEqual(ctx["usage"]["input"], 1197)
        self.assertEqual(ctx["usage"]["cache_read"], 15296)
        self.assertEqual(ctx["model"], "mimo-v2.6-flash-free")
        self.assertEqual(ctx["provider"], "opencode")

    def test_claude_auth_error(self):
        st = self.state()
        list(bridge.parse_claude_event(
            {"type": "assistant", "message": {"content": [
                {"type": "text", "text": "Failed to authenticate."}]}}, st))
        list(bridge.parse_claude_event(
            {"type": "result", "session_id": "x", "result": "Failed to authenticate.",
             "is_error": True}, st))
        self.assertTrue(st["is_error"])
        self.assertIn("authenticate", st["error_text"])


class HarnessRegistryTest(unittest.TestCase):
    """Harness protocol behavior."""

    def test_every_harness_has_turner(self):
        missing = set(bridge.HARNESSES) - set(bridge.TURNERS)
        self.assertEqual(set(), missing,
                         f"HARNESSES 里这些没有 TURNERS: {sorted(missing)}")

    def test_every_harness_has_compacter(self):
        missing = set(bridge.HARNESSES) - set(bridge.COMPACTERS)
        self.assertEqual(set(), missing,
                         f"HARNESSES 里这些没有 COMPACTERS: {sorted(missing)}")

    def test_every_harness_has_capabilities(self):
        missing = set(bridge.HARNESSES) - set(bridge.CAPABILITIES)
        self.assertEqual(set(), missing,
                         f"HARNESSES 里这些没有 CAPABILITIES: {sorted(missing)}")

    def test_generic_cli_harnesses_have_templates(self):
        # 这 5 个走通用 CLI 模板，必须有 CLI_TEMPLATES 条目
        for name in ("hermes", "codebuddy", "dsh", "pi", "generic"):
            self.assertIn(name, bridge.CLI_TEMPLATES,
                          f"{name} 缺 CLI_TEMPLATES 条目")

    def test_template_placeholders_are_known(self):
        allowed = {"{prompt}", "{model}", "{session}"}
        for name, tpl in bridge.CLI_TEMPLATES.items():
            for part in list(tpl.get("args", [])) + list(tpl.get("resume", [])):
                for token in allowed:
                    part = part.replace(token, "")
                # 剩下的不该再有花括号占位符
                self.assertNotIn("{", part,
                                 f"{name} 模板里有未知占位符: {part!r}")

    def test_generic_requires_binary_override(self):
        # generic 的 binary 是空串——必须用户自己填
        self.assertEqual("", bridge.CLI_TEMPLATES["generic"]["binary"],
                         "generic 的 binary 应为空，强制用户填路径")

    def test_harness_count_matches_adapter(self):
        # Adapter 声明 13 个 id，其中 4 个不走 bridge：
        #   api / lan  → OpenAI 兼容直连
        #   oxlinux    → 容器内 shell
        #   device     → 需要传输层
        # 所以 bridge 应有 13 - 4 + fake = 10 个
        self.assertEqual(10, len(bridge.HARNESSES),
                         f"bridge harness 数应为 10，实际 {len(bridge.HARNESSES)}")

    def test_compact_returns_explicit_unsupported(self):
        # 新 harness 没有原生 compact，必须返回明确「不支持」而不是假成功
        sess = bridge.Session("oxs_test", "hermes", "/tmp")
        result = bridge.generic_cli_compact(sess, 30)
        self.assertFalse(result.get("ok"),
                         "没有原生 compact 的 harness 不该返回 ok=True")
        self.assertIn("compact", result.get("message", "").lower(),
                      "应说明是 compact 的问题")

    def test_generic_turn_reports_missing_binary(self):
        # generic 没填 binary 时，turn 应报错而不是伪造回复
        sess = bridge.Session("oxs_test2", "generic", "/tmp")
        events = list(bridge.generic_cli_turn(sess, "hi", [], 10))
        self.assertTrue(events, "应至少产出一个事件")
        self.assertEqual("error", events[0].get("type"),
                         f"缺 binary 应报 error，实际 {events[0]}")

    def test_unknown_harness_rejected(self):
        # 不在 HARNESSES 里的名字不该被接受
        self.assertNotIn("not-a-harness", bridge.HARNESSES)


class MediaAttachmentTest(unittest.TestCase):
    """Harness protocol behavior."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    # ── 造测试文件 ──

    def _png(self, name="a.png", w=800, h=600):
        # 最小 PNG 头：magic + IHDR 长度/类型 + 宽高
        data = (b"\x89PNG\r\n\x1a\n"
                + b"\x00\x00\x00\x0dIHDR"
                + w.to_bytes(4, "big") + h.to_bytes(4, "big")
                + b"\x08\x02\x00\x00\x00"
                + b"\x00" * 16)
        p = self.dir / name
        p.write_bytes(data)
        return p

    def _gif(self, name="a.gif", w=320, h=240):
        data = (b"GIF89a"
                + w.to_bytes(2, "little") + h.to_bytes(2, "little")
                + b"\x00" * 16)
        p = self.dir / name
        p.write_bytes(data)
        return p

    def _webp(self, name="a.webp"):
        data = b"RIFF" + (100).to_bytes(4, "little") + b"WEBPVP8 " + b"\x00" * 32
        p = self.dir / name
        p.write_bytes(data)
        return p

    def _text(self, name="a.txt", body="第一行\n第二行\n第三行"):
        p = self.dir / name
        p.write_text(body, encoding="utf-8")
        return p

    def _binary(self, name="a.bin", body=b"\xff\xfe\xfd\xfc\xfb\xfa\xf9\xf8rest"):
        # 用非法 UTF-8 字节（0xFF 0xFE 是 UTF-16 BOM 但单独出现不合法）
        # 这样才会落到「二进制」分支，而不是被当文本读
        p = self.dir / name
        p.write_bytes(body)
        return p

    # ── 断言 ──

    def test_png_dimensions_are_read(self):
        p = self._png(w=800, h=600)
        d = bridge._describe_attachment({"path": str(p)})
        self.assertIn("png:800x600", d,
                      f"应读出真实宽高，实际 {d!r}")

    def test_png_different_size(self):
        # 换一组尺寸，证明不是硬编码
        p = self._png(name="b.png", w=1920, h=1080)
        d = bridge._describe_attachment({"path": str(p)})
        self.assertIn("png:1920x1080", d)

    def test_gif_dimensions_are_read(self):
        p = self._gif(w=320, h=240)
        d = bridge._describe_attachment({"path": str(p)})
        self.assertIn("gif:320x240", d)

    def test_webp_is_detected(self):
        p = self._webp()
        d = bridge._describe_attachment({"path": str(p)})
        self.assertIn("webp", d)

    def test_text_first_line_and_line_count(self):
        p = self._text(body="第一行\n第二行\n第三行")
        d = bridge._describe_attachment({"path": str(p)})
        self.assertIn("text:3lines", d, f"应数出行数，实际 {d!r}")
        self.assertIn("第一行", d, f"应读出首行，实际 {d!r}")

    def test_text_single_line(self):
        p = self._text(name="one.txt", body="只有一行")
        d = bridge._describe_attachment({"path": str(p)})
        self.assertIn("text:1lines", d)

    def test_binary_magic_is_read(self):
        p = self._binary()
        d = bridge._describe_attachment({"path": str(p)})
        self.assertIn("bin:", d)
        self.assertIn("magic=fffefdfcfbfaf9f8", d,
                      f"应读出前 8 字节，实际 {d!r}")

    def test_missing_file_reports_unreadable(self):
        d = bridge._describe_attachment({"path": str(self.dir / "nope.bin")})
        self.assertIn("unreadable", d, f"缺失文件应报 unreadable，实际 {d!r}")
        self.assertIn("FileNotFoundError", d)

    def test_empty_file_reports_empty(self):
        p = self.dir / "empty.txt"
        p.write_bytes(b"")
        d = bridge._describe_attachment({"path": str(p)})
        self.assertIn("empty", d, f"空文件应报 empty，实际 {d!r}")

    def test_size_is_real(self):
        p = self._text(body="abc")
        d = bridge._describe_attachment({"path": str(p)})
        size = p.stat().st_size
        self.assertIn(f"{size}B", d, f"应含真实字节数 {size}，实际 {d!r}")

    def test_filename_is_included(self):
        p = self._png(name="screenshot.png")
        d = bridge._describe_attachment({"path": str(p)})
        self.assertIn("screenshot.png", d)

    def test_no_path_does_not_crash(self):
        d = bridge._describe_attachment({})
        self.assertIn("unreadable", d)

    def test_fake_turn_uses_describe(self):
        # fake_turn 必须调 _describe_attachment，不是只拼路径
        src = (ROOT / "ox-harness-bridge.py").read_text(encoding="utf-8")
        self.assertIn("_describe_attachment(a)", src,
                      "fake_turn 应调用 _describe_attachment")

    def test_fake_turn_reports_attachment_features(self):
        # 端到端：造一个 PNG，跑 fake_turn，断言回复里含真实宽高
        p = self._png(w=640, h=480)
        sess = bridge.Session("oxs_media", "fake", str(self.dir))
        events = list(bridge.fake_turn(
            sess, "看看这张图", [{"path": str(p)}], 10))
        text = "".join(e.get("text", "") for e in events)
        self.assertIn("png:640x480", text,
                      f"Agent 回复应含真实图片尺寸，实际 {text!r}")

    def test_fake_turn_text_attachment(self):
        p = self._text(name="note.txt", body="会议纪要\n第二行")
        sess = bridge.Session("oxs_media2", "fake", str(self.dir))
        events = list(bridge.fake_turn(
            sess, "读一下", [{"path": str(p)}], 10))
        text = "".join(e.get("text", "") for e in events)
        self.assertIn("会议纪要", text,
                      f"Agent 回复应含文本首行，实际 {text!r}")

    def test_fake_turn_multiple_attachments(self):
        p1 = self._png(name="one.png", w=100, h=200)
        p2 = self._text(name="two.txt", body="内容")
        sess = bridge.Session("oxs_media3", "fake", str(self.dir))
        events = list(bridge.fake_turn(
            sess, "两个附件", [{"path": str(p1)}, {"path": str(p2)}], 10))
        text = "".join(e.get("text", "") for e in events)
        self.assertIn("png:100x200", text)
        self.assertIn("text:1lines", text)

    def test_no_attachment_no_attachment_text(self):
        sess = bridge.Session("oxs_media4", "fake", str(self.dir))
        events = list(bridge.fake_turn(sess, "纯文字", [], 10))
        text = "".join(e.get("text", "") for e in events)
        self.assertNotIn("attachments=", text,
                         "没附件时不该出现 attachments 段")


class SessionResumeTest(unittest.TestCase):
    """Harness protocol behavior."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.state = Path(self.tmp.name) / "state"
        self.work = Path(self.tmp.name) / "work"
        self.work.mkdir(parents=True, exist_ok=True)

    def tearDown(self):
        self.tmp.cleanup()

    def _args(self):
        return bridge.parse_args([
            "--host", "127.0.0.1", "--port", "0",
            "--workdir", str(self.work),
            "--allow-root", str(self.tmp.name),
            "--state-dir", str(self.state),
            "--token", "test-token-0123456789",
            "--enable-fake",
        ])

    def test_session_persists_to_disk(self):
        b = bridge.Bridge(self._args())
        s = b.registry.create("fake", str(self.work), "", "", "", "ask")
        sid = s.id
        # 落盘文件存在
        registry_file = self.state / "sessions.json"
        self.assertTrue(registry_file.is_file(),
                        f"应写 sessions.json，实际 {list(self.state.iterdir())}")
        # 内容含这个 session
        data = json.loads(registry_file.read_text(encoding="utf-8"))
        ids = [x["id"] for x in data.get("sessions", [])]
        self.assertIn(sid, ids, f"session {sid} 应落盘，实际 {ids}")

    def test_session_survives_restart(self):
        # 第一个 Bridge 实例建 session
        b1 = bridge.Bridge(self._args())
        s1 = b1.registry.create("fake", str(self.work), "", "", "", "ask")
        sid = s1.id

        # 第二个实例（模拟重启）读同一个 state-dir
        b2 = bridge.Bridge(self._args())
        restored = b2.registry.get(sid)
        self.assertIsNotNone(restored, f"重启后应能恢复 {sid}")
        self.assertEqual("fake", restored.harness)
        self.assertEqual(str(self.work), restored.cwd)

    def test_restored_session_can_run_turn(self):
        b1 = bridge.Bridge(self._args())
        s1 = b1.registry.create("fake", str(self.work), "", "", "", "ask")
        sid = s1.id
        # 第一轮
        list(bridge.fake_turn(s1, "first", [], 10))
        s1.turn_count = 1
        b1.registry.save()

        # 重启
        b2 = bridge.Bridge(self._args())
        s2 = b2.registry.get(sid)
        self.assertIsNotNone(s2)
        self.assertEqual(1, s2.turn_count, "恢复的 turn_count 应为 1")

        # 第二轮
        events = list(bridge.fake_turn(s2, "second", [], 10))
        text = "".join(e.get("text", "") for e in events)
        self.assertIn("fake:second", text, f"恢复后应能继续跑，实际 {text!r}")

        s2.turn_count += 1
        b2.registry.save()

        # 再重启一次，确认累加
        b3 = bridge.Bridge(self._args())
        s3 = b3.registry.get(sid)
        self.assertEqual(2, s3.turn_count, "两次 turn 后应为 2")

    def test_malformed_registry_is_skipped(self):
        # 坏数据不该让整个 registry 崩
        self.state.mkdir(parents=True, exist_ok=True)
        (self.state / "sessions.json").write_text(
            '{"version":1,"sessions":[{"id":"bad id with spaces","harness":"fake"},'
            '{"id":"oxs_0123456789abcdef","harness":"fake","cwd":"/tmp","turn_count":3}]}',
            encoding="utf-8")
        b = bridge.Bridge(self._args())
        # 合法的那个应该被读进来
        ok = b.registry.get("oxs_0123456789abcdef")
        self.assertIsNotNone(ok, "合法 session 应被读入")
        self.assertEqual(3, ok.turn_count)

    def test_unknown_session_returns_none(self):
        b = bridge.Bridge(self._args())
        self.assertIsNone(b.registry.get("oxs_doesnotexist000"))

    def test_delete_removes_from_disk(self):
        b = bridge.Bridge(self._args())
        s = b.registry.create("fake", str(self.work), "", "", "", "ask")
        sid = s.id
        self.assertTrue(b.registry.delete(sid))
        # 重启后不该再出现
        b2 = bridge.Bridge(self._args())
        self.assertIsNone(b2.registry.get(sid), "删掉的 session 不该恢复")


if __name__ == "__main__":
    unittest.main()
