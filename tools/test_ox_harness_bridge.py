#!/usr/bin/env python3
"""Protocol and normalization tests for tools/ox-harness-bridge.py.

Run: python3 -m unittest tools/test_ox_harness_bridge.py -v
No external harness is contacted; fake is in-process and real CLI parsers are
fed recorded event shapes.
"""

import importlib.util
import io
import itertools
import base64
import concurrent.futures
import hashlib
import http.client
import socket
import urllib.parse
from unittest import mock
import json
import os
import re
import queue
import select
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request
from contextlib import ExitStack, closing, contextmanager, nullcontext
from pathlib import Path

ROOT = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location(
    "ox_harness_bridge", ROOT / "ox-harness-bridge.py")
bridge = importlib.util.module_from_spec(spec)
sys.modules["ox_harness_bridge"] = bridge
spec.loader.exec_module(bridge)

def valid_host_signature(key, proof, message):
    signature = int(proof, 16)
    modulus = int(key, 16)
    block = "0001" + "ff" * 202 + "003031300d060960864801650304020105000420"
    return (signature < modulus and f"{pow(signature, 65537, modulus):0512x}"
            == block + hashlib.sha256(message).hexdigest())


ACP_FIXTURE = r"""
import json
import os
import sys
import time
from pathlib import Path

grok = sys.argv[1:] == ["--no-auto-update", "agent", "stdio"]
assert grok or sys.argv[1:] == ["acp"]

def send(**fields):
    sys.stdout.write(json.dumps({"jsonrpc": "2.0", **fields}, ensure_ascii=False) + "\n")

def update(session, kind, **fields):
    send(method="session/update", params={"sessionId": session,
         "update": {"sessionUpdate": kind, **fields}})

session = "acp-fixture"
for line in sys.stdin:
    msg = json.loads(line)
    method = msg.get("method")
    params = msg.get("params", {})
    if method == "initialize":
        result = {"protocolVersion": 1,
                  "agentCapabilities": {"sessionCapabilities": {"resume": {}}}}
        if grok:
            result["authMethods"] = [{"id": "cached_token"}]
    elif method == "authenticate":
        assert grok and params == {"methodId": "cached_token", "_meta": {"headless": True}}
        authenticated = True
        result = {}
    elif method in ("session/new", "session/resume"):
        assert not grok or authenticated
        if method == "session/resume":
            assert params["sessionId"] == session
            update(session, "agent_message_chunk", content={"type": "text", "text": "旧回放"})
        result = {"sessionId": session, "configOptions": [
            {"id": "model", "category": "model", "currentValue": "default"},
        ]}
        if Path("effort-catalog").exists():
            result["models"] = {
                "currentModelId": "sample-high",
                "availableModels": [{"modelId": "sample-medium"}, {"modelId": "sample-high"}],
            }
            result["configOptions"][0]["currentValue"] = "sample"
    elif method == "session/set_model":
        assert params == {"sessionId": session, "modelId": "sample-medium"}
        selected = "sample-medium"
        result = {}
    elif method == "session/set_config_option":
        assert params == {"sessionId": session, "configId": "model", "value": "fixture-model"}
        selected = params["value"]
        result = {}
    elif method == "session/prompt":
        assert params["sessionId"] == session
        assert selected == ("sample-medium" if Path("effort-catalog").exists() else "fixture-model")
        prompt = params["prompt"][0]["text"]
        if prompt == "wait silently":
            Path("agy-waiting.pid").write_text(str(os.getpid()))
            assert json.loads(sys.stdin.readline())["method"] == "session/cancel"
            sys.exit(0)
        send(id="permission", method="session/request_permission",
             params={"sessionId": session, "toolCall": {"title": "read", "rawInput": {"path": "demo.txt"}}, "options": [
                 {"kind": "allow_once", "optionId": "allow"},
                 {"kind": "reject_once", "optionId": "reject"},
             ]})
        sys.stdout.flush()
        reply = json.loads(sys.stdin.readline())
        assert reply["id"] == "permission"
        expected = "allow" if prompt == "approve fixture" else "reject"
        assert reply["result"] == {"outcome": {"outcome": "selected", "optionId": expected}}
        update("different-session", "agent_message_chunk",
               content={"type": "text", "text": "错会话"})
        update(session, "agent_thought_chunk", content={"type": "text", "text": "核对"})
        update(session, "agent_message_chunk", content={"type": "text", "text": "你好"})
        for tool_id in ("call-a", "call-b"):
            update(session, "tool_call", toolCallId=tool_id, title="read", status="pending")
        for tool_id in ("call-b", "call-a", "call-b"):
            update(session, "tool_call_update", toolCallId=tool_id, status="in_progress",
                   rawInput={"path": tool_id})
            update(session, "tool_call_update", toolCallId=tool_id, status="completed",
                   rawOutput={"metadata": {}},
                   content=[{"type": "content", "content": {"type": "text", "text": tool_id}}])
        if prompt == "exit without done":
            sys.stdout.flush()
            sys.exit(0)
        result = {"stopReason": "end_turn"}
        if grok:
            send(id=msg["id"], result=result)
            sys.stdout.flush()
            time.sleep(0.05)
        update(session, "agent_message_chunk", content={"type": "text", "text": "，世界"})
        if grok:
            sys.stdout.flush()
            continue
    else:
        raise AssertionError(msg)
    send(id=msg["id"], result=result)
    sys.stdout.flush()
"""


KIRO_ACP_FIXTURE = r"""
import json
import os
import sys
import time
from pathlib import Path

args = sys.argv[1:]
signed_out = os.environ.get('OX_TEST_KIRO_SIGNED_OUT') == '1'
if args == ['--version']:
    print(os.environ.get('OX_TEST_KIRO_VERSION', 'kiro-cli 3.8.0'))
    sys.exit(0)
if args == ['whoami', '--format', 'json']:
    print(json.dumps({'account': None} if signed_out else {
        'accountType': 'BuilderId', 'email': 'private@example.invalid',
    }))
    sys.exit(1 if signed_out else 0)
assert args == ['acp', '--agent-engine=v2']
if signed_out and os.environ.get('OX_TEST_KIRO_VERSION') == 'kiro-cli 2.36.0':
    sys.exit(1)

native = 'kiro-fixture-native'
session_lock = Path('kiro-session.lock')
session_open = False

def send(**fields):
    print(json.dumps({'jsonrpc': '2.0', **fields}, ensure_ascii=False), flush=True)

def update(event_type, session=native, **fields):
    send(method='session/update', params={'sessionId': session,
         'update': {'sessionUpdate': event_type, **fields}})

for line in sys.stdin:
    msg = json.loads(line)
    method, params = msg['method'], msg['params']
    with Path('kiro-rpc').open('a') as log:
        log.write(method + '\n')
    if method == 'initialize':
        assert params == {'protocolVersion': 1, 'clientCapabilities': {}}
        can_load = not signed_out and not Path('disable-continuation').exists()
        result = {'protocolVersion': 1, 'agentCapabilities': {'loadSession': can_load},
                  'authMethods': [{'id': 'kiro-login'}] if signed_out else []}
    elif method in ('session/new', 'session/load'):
        assert not signed_out and params['cwd'] == str(Path.cwd()) and params['mcpServers'] == []
        session_lock.touch(exist_ok=False)
        session_open = True
        result = {'models': {'currentModelId': 'auto', 'availableModels': [{'modelId': 'fixture-model'}]}}
        if method == 'session/new':
            result['sessionId'] = native
        else:
            assert params['sessionId'] == native
            update('agent_message_chunk', content={'type': 'text', 'text': '旧回复'})
            update('turn_end')
            if Path('changed-session-id').exists():
                result['sessionId'] = 'foreign-native'
    elif method == 'session/set_model':
        assert params == {'sessionId': native, 'modelId': 'fixture-model'}
        result = {}
    elif method == 'session/prompt':
        assert params['sessionId'] == native
        prompt = params['prompt'][0]['text']
        if prompt == 'refuse':
            send(id=msg['id'], result={'stopReason': 'refusal'})
            continue
        answer_early = prompt in ('approve', 'exit before turn end')
        result = {'stopReason': 'end_turn'}
        if answer_early:
            send(id=msg['id'], result=result)
        if prompt == 'exit before turn end':
            session_lock.unlink()
            sys.exit(0)
        update('turn_end', session='foreign-native')
        update('agent_message_chunk', session='foreign-native', content={'type': 'text', 'text': '错会话'})
        update('agent_thought_chunk', content={'type': 'text', 'text': '检查'})
        update('tool_call', toolCallId='call-1', title='Read sample', status='pending', rawInput={'path': 'sample.txt'})
        send(id='permission', method='session/request_permission', params={
            'sessionId': native, 'toolCall': {'toolCallId': 'call-1'}, 'options': [
                {'kind': 'allow_always', 'optionId': 'always'},
                {'kind': 'allow_once', 'optionId': 'allow'},
                {'kind': 'reject_once', 'optionId': 'deny'},
            ]})
        reply = json.loads(sys.stdin.readline())
        assert reply == {'jsonrpc': '2.0', 'id': 'permission', 'result': {'outcome': {
            'outcome': 'selected', 'optionId': 'allow' if prompt == 'approve' else 'deny',
        }}}
        update('tool_call_update', toolCallId='call-1', status='completed', rawOutput='sample')
        update('agent_message_chunk', content={'type': 'text', 'text': '收到 ' + prompt})
        update('turn_end')
        if answer_early:
            continue
    else:
        raise AssertionError(method)
    send(id=msg['id'], result=result)
if session_open:
    time.sleep(.05)
    session_lock.unlink()
"""


REUSED_ACP_FIXTURE = r"""
import json
import sys
from pathlib import Path

backend = Path(sys.argv[0]).name
assert backend in ('hermes', 'dsh') and sys.argv[1:] == ['acp']
native = f'{backend}-native-session'
state = Path('native-session')
assert Path('fixture-workspace').is_file()

def send(**fields):
    print(json.dumps({'jsonrpc': '2.0', **fields}, ensure_ascii=False), flush=True)

def update(kind, **fields):
    send(method='session/update', params={'sessionId': native,
         'update': {'sessionUpdate': kind, **fields}})

def permission(request_id, session_id, allow):
    call = {'toolCallId': 'call-1'}
    accept, reject = 'allow-once', 'reject-once'
    options = []
    if backend == 'hermes':
        call.update(title='read_file', rawInput={'path': 'sample.txt'})
        accept, reject = 'allow_once', 'deny'
        options = [{'kind': 'allow_always', 'optionId': 'allow_session'},
                   {'kind': 'allow_always', 'optionId': 'allow_always'}]
    options += [{'kind': 'allow_once', 'optionId': accept},
                {'kind': 'reject_once', 'optionId': reject}]
    send(id=request_id, method='session/request_permission',
         params={'sessionId': session_id, 'toolCall': call, 'options': options})
    reply = json.loads(sys.stdin.readline())
    assert reply['id'] == request_id
    assert reply['result'] == {'outcome': {'outcome': 'selected', 'optionId': accept if allow else reject}}

for line in sys.stdin:
    msg = json.loads(line)
    method, params = msg['method'], msg['params']
    result = {}
    if method == 'initialize':
        assert params['protocolVersion'] == 1 and params['clientCapabilities'] == {}
        caps = {'sessionCapabilities': {'resume': {}}}
        if backend == 'hermes':
            caps['loadSession'] = True
        else:
            caps['sessionCapabilities']['close'] = {}
        if Path('disable-continuation').exists():
            caps = {}
        result = {'protocolVersion': 1, 'agentCapabilities': caps, 'authMethods': []}
    elif method in ('session/new', 'session/resume', 'session/load'):
        assert params['cwd'] == str(Path.cwd()) and params['mcpServers'] == []
        if method == 'session/new':
            assert not state.exists()
            state.write_text(native)
            result = {'sessionId': native}
        else:
            assert method == ('session/load' if backend == 'hermes' else 'session/resume')
            assert state.read_text() == native
            if params['sessionId'] != native:
                send(id=msg['id'], error={'code': -32602, 'message': 'Unknown native session'})
                continue
            if Path('changed-session-id').exists():
                result['sessionId'] = 'different-session'
            if backend == 'hermes':
                update('agent_message_chunk', content={'type': 'text', 'text': '之前的回复'})
    elif method == 'session/prompt':
        assert params['sessionId'] == native
        prompt = params['prompt'][0]['text']
        update('agent_thought_chunk', content={'type': 'text', 'text': '查看文件'})
        update('tool_call', toolCallId='call-1', status='in_progress', title='read_file',
               rawInput={'path': 'sample.txt'})
        if prompt == '审批本次读取':
            permission('foreign', 'different-session', False)
        permission('current', native, prompt == '审批本次读取')
        update('tool_call_update', toolCallId='call-1', status='completed',
               content=[{'type': 'content', 'content': {'type': 'text', 'text': '读取完成'}}])
        for part in ('当前', '回复'):
            update('agent_message_chunk', content={'type': 'text', 'text': part})
        result = {'stopReason': 'end_turn'}
    elif method == 'session/close':
        assert backend == 'dsh' and params['sessionId'] == native
        with Path('closed-sessions').open('a') as out:
            out.write(native + '\n')
    else:
        raise AssertionError(msg)
    send(id=msg['id'], result=result)
"""


CODEX_FIXTURE = r"""
import itertools
import json
import sys
import time
from pathlib import Path

assert sys.argv[1:] == ["app-server", "--listen", "stdio://"]
sys.stdin.reconfigure(encoding="utf-8")
sys.stdout.reconfigure(encoding="utf-8")
thread = "codex-thread-fixture"

def send(**fields):
    print(json.dumps(fields, ensure_ascii=False), flush=True)

def event(method, turn_id=None, **fields):
    send(method=method, params={"threadId": thread, "turnId": turn_id, **fields})

def staged_turn(request_id, turn):
    send(id=request_id, result={"turn": {"id": turn}})
    for index in itertools.count():
        path = Path(f"stage-{index}.json")
        while not path.is_file():
            time.sleep(0.01)
        for method, params in json.loads(path.read_text()):
            event(method, params.pop("turnId", turn), **params)
            if method == "turn/completed":
                return

for raw in sys.stdin:
    msg = json.loads(raw)
    assert "jsonrpc" not in msg
    method, params = msg["method"], msg.get("params", {})
    if method == "initialize":
        assert params["clientInfo"]["name"] == "orionekox"
        result = {"userAgent": "fixture"}
    elif method == "initialized":
        assert "id" not in msg
        continue
    elif method in ("thread/start", "thread/resume"):
        assert params["model"] == "fixture-model"
        assert params["sandbox"] == "workspace-write"
        if method == "thread/resume":
            assert params["threadId"] == thread
            assert params["excludeTurns"] is True
        result = {"thread": {"id": thread}}
    elif method == "turn/start":
        assert params["threadId"] == thread
        prompt = params["input"][0]["text"]
        if len(params["input"]) > 1:
            image = params["input"][1]
            assert image["type"] == "localImage"
            assert image["path"].endswith(".png")
        turn = "turn-fixture"
        if prompt == "observe stages":
            staged_turn(msg["id"], turn)
            continue
        event("item/agentMessage/delta", "old", itemId="old", delta="旧回复")
        event("item/agentMessage/delta", turn, itemId="reply", delta="Codex ")
        send(id=msg["id"], result={"turn": {"id": turn}})
        send(method="turn/completed", params={"threadId": "other", "turn": {
            "id": turn, "status": "completed",
        }})
        event("item/reasoning/summaryTextDelta", turn, itemId="reason", delta="整理")
        event("item/started", turn, item={"id": "cli-1", "type": "commandExecution",
              "command": "pwd", "status": "inProgress"})
        send(method="item/commandExecution/requestApproval", id="approval",
             params={"threadId": thread, "turnId": turn, "itemId": "cli-1", "command": "pwd"})
        decision = json.loads(sys.stdin.readline())
        expected = "accept" if prompt == "codex approval" else "decline"
        assert decision["id"] == "approval" and decision["result"]["decision"] == expected
        event("item/completed", turn, item={"id": "cli-1", "type": "commandExecution",
              "status": "completed" if expected == "accept" else "declined",
              "aggregatedOutput": expected})
        event("item/completed", turn, item={"id": "reply", "type": "agentMessage",
              "text": "Codex 回复"})
        event("thread/tokenUsage/updated", turn, tokenUsage={
            "last": {"inputTokens": 80, "outputTokens": 12, "totalTokens": 92},
            "modelContextWindow": 12345,
        })
        status = "failed" if prompt == "provider error" else "completed"
        event("turn/completed", turn={"id": turn, "status": status,
              "error": {"message": "fixture failed"} if status == "failed" else None})
        continue
    elif method == "thread/compact/start":
        assert params == {"threadId": thread}
        event("item/completed", "compact-fixture", item={
            "id": "compact-item", "type": "contextCompaction",
        })
        event("thread/tokenUsage/updated", "compact-fixture", tokenUsage={
            "last": {"inputTokens": 18}, "modelContextWindow": 12345,
        })
        event("turn/completed", turn={"id": "compact-fixture", "status": "completed"})
        result = {}
    else:
        raise AssertionError(msg)
    send(id=msg["id"], result=result)
"""


NATIVE_WORKSPACE_FIXTURE = r"""
import json
import os
import sys
from pathlib import Path
from urllib.parse import parse_qs, urlsplit

if sys.argv[1:3] == ["--no-auto-update", "export"]:
    data = json.loads(Path("native-catalog.json").read_text())
    assert sys.argv[3:] == [data["native"]]
    with Path("native-rpc.log").open("a") as trace:
        print("export", file=trace)
    print(data["export"])
    sys.exit(0)

if sys.argv[1:3] == ["api", "GET"]:
    api = json.loads(Path("native-catalog.json").read_text()).get("opencode")
    if not api:
        sys.exit(1)
    url = urlsplit(sys.argv[3])
    if url.path == "/openapi.json":
        fields = ("directory", "parentID", "archived", "order", "limit", "cursor")
        result = {"paths": {"/api/session": {"get": {"operationId": "session.list", "parameters": [
            {"in": "query", "name": field} for field in fields]}},
            "/api/session/{sessionID}": {"get": {"operationId": "session.get"}}}}
    elif url.path == "/api/session":
        query = parse_qs(url.query)
        cursor = query.get("cursor", [""])[0]
        assert query == ({"cursor": [cursor], "limit": ["25"]} if cursor else {
            "directory": [os.getcwd()], "parentID": ["null"], "archived": ["false"], "order": ["desc"], "limit": ["25"]})
        result = api["pages"][cursor]
    else:
        if url.path != "/api/session/" + api["native"] or not api.get("info"):
            sys.exit(1)
        result = {"data": api["info"]}
    print(json.dumps(result))
    sys.exit(0)

def send(**fields):
    print(json.dumps({"jsonrpc": "2.0", **fields}), flush=True)

for line in sys.stdin:
    msg = json.loads(line)
    method = msg["method"]
    args = msg["params"]
    cwd = os.getcwd()
    data = json.loads(Path("native-catalog.json").read_text())
    with Path("native-rpc.log").open("a") as trace:
        print(method, file=trace)
    if method == "initialize":
        result = {"protocolVersion": 1, "agentCapabilities": data["capabilities"]}
        if data.get("grok"):
            result["_meta"] = {"currentWorkingDirectory": cwd, "grokShell": True}
    elif method == "session/list":
        assert args["cwd"] == cwd and set(args) <= {"cwd", "cursor"}
        if data.get("login"):
            send(id=msg["id"], error={"code": -32000, "message": "private-account-detail"})
            continue
        result = data["pages"][args.get("cursor", "")]
    elif method == "session/load":
        assert args == {"cwd": cwd, "sessionId": data["native"], "mcpServers": []}
        for event in data["events"]:
            send(method="session/update", params={"sessionId": event.get("session", args["sessionId"]),
                                                  "update": event["update"]})
        send(id="approval", method="session/request_permission",
             params={"sessionId": args["sessionId"], "options": [{"kind": "allow_once", "optionId": "allow"}]})
        assert json.loads(sys.stdin.readline())["result"]["outcome"] == {"outcome": "cancelled"}
        result = {"sessionId": data.get("opened_id", args["sessionId"]), "models": {"currentModelId": data["model"]}}
    elif method == "session/resume":
        assert args == {"cwd": cwd, "sessionId": data["native"], "mcpServers": []}
        result = {"sessionId": data.get("opened_id", args["sessionId"]), "models": {"currentModelId": data["model"]}}
    elif method == "session/prompt":
        assert args["sessionId"] == data["native"] and args["prompt"] == [{"type": "text", "text": "One more note"}]
        send(method="session/update", params={"sessionId": args["sessionId"], "update": {
            "sessionUpdate": "agent_message_chunk", "content": {"type": "text", "text": "Still the same notebook."}}})
        result = {"stopReason": "end_turn"}
    else:
        raise AssertionError(method)
    if method in ("session/load", "session/resume") and "opencode" in data:
        result = {"configOptions": data["opencode"]["configOptions"]}
    send(id=msg["id"], result=result)
"""


CODEX_WORKSPACE_FIXTURE = r"""
import json
import os
import sys
from pathlib import Path

if sys.argv[1:3] == ["app-server", "generate-json-schema"]:
    schemas = json.loads(Path(sys.argv[0]).with_suffix(".schema").read_text())
    target = Path(sys.argv[sys.argv.index("--out") + 1]) / "v2"
    target.mkdir()
    for name, fields in schemas.items():
        schema = {"properties": {k: {} for k in fields}}
        if name.endswith("Response"):
            schema = {"definitions": {"Thread": schema}}
        (target / (name + ".json")).write_text(json.dumps(schema))
    sys.exit(0)
assert sys.argv[1:] == ["app-server", "--listen", "stdio://"]
def send(**msg):
    print(json.dumps(msg), flush=True)
for line in sys.stdin:
    msg = json.loads(line)
    method, params = msg["method"], msg["params"]
    data = json.loads(Path("codex-thread.json").read_text())
    with Path("codex-rpc.log").open("a") as trace:
        print(json.dumps([method, params]), file=trace)
    if method == "initialize":
        result = {}
    elif method == "initialized":
        continue
    elif method == "thread/list":
        assert {k: v for k, v in params.items() if k != "cursor"} == {
            "cwd": os.getcwd(), "sourceKinds": ["cli", "exec"], "currentAccountOnly": True,
            "archived": False, "modelProviders": [], "limit": 25}
        result = data["pages"][params.get("cursor", "")]
    elif method == "thread/read":
        assert params["threadId"] == data["thread"]["id"]
        thread = dict(data["thread"])
        if not params["includeTurns"]:
            thread.update(turns=[], **data.get("metadata_override", {}))
        result = {"thread": thread}
    elif method == "thread/resume":
        assert params == {"threadId": data["thread"]["id"], "excludeTurns": True}
        thread = dict(data["thread"], turns=[])
        result = {"thread": thread, "cwd": thread["cwd"], "model": thread["model"],
                  "modelProvider": thread["modelProvider"], **data.get("resume_override", {})}
    elif method == "turn/start":
        assert params == {"threadId": data["thread"]["id"], "input": [{"type": "text", "text": "Continue the map"}]}
        thread_id = params["threadId"]
        send(id=msg["id"], result={"turn": {"id": "current-turn"}})
        send(method="item/agentMessage/delta", params={"threadId": thread_id, "turnId": "current-turn",
                                                       "itemId": "answer", "delta": "The same map."})
        send(method="turn/completed", params={"threadId": thread_id, "turn": {"id": "current-turn", "status": "completed"}})
        continue
    else:
        raise AssertionError(method)
    send(id=msg["id"], result=result)
"""


class ProjectRouteFileTest(unittest.TestCase):
    def test_windows_path_and_handle_compare_creation_time(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "project-routes.json"
            routes = bridge.ProjectRoutes(path)
            routes.command({"name": "内容审阅", "backend": "opencode", "make_default": True}, "route.set")
            info = path.lstat()
            fields = dict(st_mode=info.st_mode, st_dev=info.st_dev, st_ino=info.st_ino,
                          st_mtime_ns=info.st_mtime_ns, st_size=info.st_size, st_birthtime_ns=10)
            entry = mock.Mock(st_ctime_ns=10, **fields)
            opened = mock.Mock(st_ctime_ns=20, **fields)
            with mock.patch.object(routes, "file_entry", return_value=entry), \
                    mock.patch.object(os, "fstat", return_value=opened), \
                    mock.patch.object(sys, "platform", "win32"):
                self.assertEqual(routes.load()[1], "内容审阅")
                opened.st_ino += 1
                with self.assertRaises(bridge.SessionOperationError) as error:
                    routes.load()
                self.assertEqual(error.exception.code, "route_storage_changed")


class DevicePairingTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.master = bridge.secrets.token_urlsafe(32)
        self.token_file = self.root / "master"
        self.token_file.write_text(self.master)
        self.logs = []
        self.log_patch = mock.patch.object(bridge, "log", self.logs.append)
        self.log_patch.start()
        self.addCleanup(self.log_patch.stop)
        self.start()
        self.addCleanup(self.stop)

    def start(self, workspace_args=None):
        if workspace_args is None:
            workspace_args = ["--workdir", str(self.root), "--allow-root", str(self.root)]
        args = bridge.parse_args(["--state-dir", str(self.root / "state"), "--token=" + self.master,
                                  "--enable-fake", *workspace_args])
        self.host = bridge.Bridge(args)
        self.server = bridge.BridgeHTTPServer(("127.0.0.1", 0), self.host)
        self.port = self.server.server_address[1]
        self.thread = threading.Thread(target=self.server.serve_forever, kwargs={"poll_interval": 0.025}, daemon=True)
        self.thread.start()

    def stop(self):
        self.server.shutdown()
        self.server.server_close()
        self.thread.join(2)

    def cli(self, *flags, token_file=None, success=True):
        env = {"PATH": os.defpath, "HOME": str(self.root), "PYTHONIOENCODING": "utf-8"}
        result = subprocess.run([sys.executable, str(ROOT / "ox-harness-bridge.py"),
            "--state-dir", str(self.root / "state"), "--token-file", str(token_file or self.token_file), *flags],
            env=env, capture_output=True, text=True, timeout=5)
        self.assertEqual(result.returncode, 0 if success else 2)
        self.assertNotIn(self.master, result.stderr)
        if not success:
            self.assertEqual(result.stdout, "")
        return result.stdout.strip()

    def req(self, method, path, body=None, token=None, content_type="application/json", *, request_id=None):
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
        headers = {"Content-Type": content_type, "Connection": "close"}
        if token is not None:
            headers["Authorization"] = "Bearer " + token
        if request_id is not None:
            headers["X-Ox-Turn-Request-Id"] = request_id
        payload = json.dumps(body, ensure_ascii=False).encode() if body is not None else None
        try:
            conn.request(method, path, body=payload, headers=headers)
            response = conn.getresponse()
            raw = response.read()
            if response.getheader("Content-Type", "").startswith("application/x-ndjson"):
                return response.status, [json.loads(line) for line in raw.splitlines() if line.strip()]
            self.assertEqual(response.getheader("Cache-Control"), "no-store")
            return response.status, json.loads(raw)
        finally:
            conn.close()

    def test_workspaces_exposes_only_explicit_accessible_paths_to_paired_devices(self):
        home = self.root / "home"
        first = home / "Current Folder"
        one = home / "one" / "书架"
        two = home / "two" / "书架"
        for path in [first, one, two, one / "unlisted", home / "orionekox-harness"]:
            path.mkdir(parents=True)
        def get(token=None):
            return self.req("GET", "/v1/workspaces", token=token)
        def restart(*flags):
            self.stop()
            self.start(list(flags))
        with mock.patch.object(Path, "home", return_value=home):
            restart()
            self.assertEqual(get(self.master), (200, {"ok": True, "workspaces": []}))
            self.assertEqual(self.host.check_cwd(str(one)), str(one))
            restart("--workdir", str(first))
            self.assertEqual(get(self.master)[1]["workspaces"], [str(first)])
            restart("--workdir", str(first), "--allow-root", str(two), "--allow-root", str(one),
                    "--allow-root", str(two), "--allow-root", str(first), "--allow-root", str(home))
            self.assertEqual(get()[0], 401)
            self.assertEqual(get("incorrect")[0], 401)
            status, phone = self.redeem(self.host.device_pairing.issue())
            self.assertEqual(status, 201)
            self.assertEqual(get(phone["token"]), (200, {"ok": True, "workspaces": list(map(str, (first, two, one)))}))
            two.rmdir()
            two.write_text("not a directory")
            self.assertEqual(get(self.master)[1]["workspaces"], list(map(str, (first, one))))
            self.host.device_pairing.revoke(phone["device"]["id"])
            self.assertEqual(get(phone["token"])[0], 401)
            restart("--workdir", str(first), "--allow-root", str(one))
            self.assertEqual(get(self.master)[1]["workspaces"], [str(one)])
            if os.name != "nt":
                link = home / "linked"
                link.symlink_to(one, target_is_directory=True)
                control = home / "line\nfeed"
                control.mkdir()
                restart("--allow-root", str(link), "--allow-root", str(one), "--allow-root", str(control))
                self.assertEqual(get(self.master)[1]["workspaces"], [str(link)])
                link.unlink()
                link.symlink_to(first, target_is_directory=True)
                self.assertEqual(get(self.master)[1]["workspaces"], [str(one)])

    def redeem(self, code, name="手边的手机"):
        return self.req("POST", "/v1/pairing/redeem", {"code": code, "name": name})

    @unittest.skipUnless(shutil.which("openssl"), "OpenSSL is required for Host identity")
    def test_origin_proof_survives_listener_restart_and_requires_unrevoked_device(self):
        status, original = self.redeem(self.cli("--pair-device"))
        self.assertEqual(status, 201)
        status, opened = self.req("POST", "/v1/sessions",
                                  {"harness": "fake", "terminal_sync": True}, self.master)
        self.assertEqual(status, 201)
        route = "/v1/sessions/" + opened["session"]["session_id"]
        self.assertEqual(self.req("POST", route + "/turns", {"text": "Reference card"}, self.master)[0], 200)
        status, payload = self.req("GET", route, token=original["token"])
        self.assertEqual(status, 200)
        anchor = payload["session"]["continuity_public_key"]
        nonce = "a" * 64
        proof_path = "/v1/host-identity?nonce=" + nonce

        def verify(token, origin):
            result, payload = self.req("GET", proof_path, token=token)
            self.assertEqual(result, 200)
            message = f"ox-host-continuity-v1:{nonce}:{token}:{origin}".encode()
            self.assertTrue(valid_host_signature(anchor, payload["proof"], message))

        before = f"http://127.0.0.1:{self.port}"
        verify(original["token"], before)
        self.stop()
        self.start()
        status, paired = self.redeem(self.cli("--pair-device"))
        self.assertEqual(status, 201)
        self.assertNotEqual(paired["token"], original["token"])
        after = f"http://127.0.0.1:{self.port}"
        verify(paired["token"], after)
        self.assertEqual(self.req("GET", proof_path, token=self.master)[0], 401)
        self.assertEqual(self.req("GET", "/v1/host-identity?nonce=incomplete", token=paired["token"])[0], 400)
        self.cli("--revoke-device", paired["device"]["id"])
        self.assertEqual(self.req("GET", proof_path, token=paired["token"])[0], 401)
        self.assertEqual(self.req("GET", route, token=original["token"])[1]["session"]["continuity_public_key"], anchor)

    def test_two_devices_chat_restart_revoke_and_legacy_master(self):
        endpoint = f"http://127.0.0.1:{self.port}"
        legacy = self.cli("--connection-code", endpoint).removeprefix("oxh1:")
        self.assertEqual(json.loads(base64.urlsafe_b64decode(legacy + "=" * (-len(legacy) % 4))),
                         {"endpoint": endpoint, "token": self.master})
        self.assertEqual(json.loads(self.cli("--list-devices")), [])
        self.assertEqual(self.redeem("123456")[1]["code"], "pairing_unavailable")
        code = self.cli("--pair-device")
        self.assertRegex(code, r"^[0-9]{6}$")
        status, phone = self.redeem(code, "  借阅室手机  ")
        self.assertEqual(status, 201)
        self.assertEqual(set(phone), {"ok", "device", "token"})
        self.assertEqual(phone["device"]["name"], "借阅室手机")
        self.assertRegex(phone["device"]["id"], r"^oxd_[0-9a-f]{16}$")
        self.assertRegex(phone["token"], r"^oxdt_[A-Za-z0-9_-]{43}$")
        self.assertEqual(self.redeem(code)[0], 403)
        second_code = self.cli("--pair-device")
        code2, tablet = self.redeem(second_code, "平板")
        self.assertEqual(code2, 201)
        self.assertNotEqual(phone["device"]["id"], tablet["device"]["id"])
        self.assertEqual(len({phone["token"], tablet["token"], self.master}), 3)
        self.assertEqual({(d["id"], d["name"]) for d in json.loads(self.cli("--list-devices"))},
                         {(phone["device"]["id"], "借阅室手机"), (tablet["device"]["id"], "平板")})
        status, opened = self.req("POST", "/v1/sessions", {"harness": "fake"}, token=phone["token"])
        self.assertEqual(status, 201)
        sid = opened["session"]["session_id"]
        turn = f"/v1/sessions/{sid}/turns"
        status, events = self.req("POST", turn, {"text": "借阅室核对书单"}, phone["token"])
        self.assertEqual(status, 200)
        self.assertTrue(any(event["type"] == "done" for event in events))
        self.stop()
        self.start()
        self.assertEqual(self.req("GET", f"/v1/sessions/{sid}", token=phone["token"])[0], 200)
        self.cli("--revoke-device", phone["device"]["id"])
        self.assertEqual(self.req("GET", f"/v1/sessions/{sid}", token=phone["token"])[0], 401)
        for token in (tablet["token"], self.master):
            status, events = self.req("POST", turn, {"text": "继续核对"}, token)
            self.assertEqual(status, 200)
            self.assertTrue(any(event["type"] == "done" for event in events))
        self.assertEqual([d["id"] for d in json.loads(self.cli("--list-devices"))], [tablet["device"]["id"]])
        self.stop()
        self.start()
        self.assertEqual(self.req("GET", "/v1/backends", token=phone["token"])[0], 401)
        listing = self.cli("--list-devices")
        store = self.host.device_pairing.path
        if os.name == "posix":
            self.assertEqual(store.stat().st_mode & 0o777, 0o600)
        for secret in (self.master, code, second_code, phone["token"], tablet["token"]):
            self.assertNotIn(secret, "\n".join(self.logs))
            self.assertNotIn(secret, listing)
            self.assertNotIn(secret.encode(), store.read_bytes())

    def test_turn_request_replay_and_duplicate_receipt_survive_restart(self):
        _, phone = self.redeem(self.host.device_pairing.issue())
        token = phone["token"]
        _, session = self.req("POST", "/v1/sessions", {"harness": "fake"}, token)
        _, other = self.req("POST", "/v1/sessions", {"harness": "fake"}, token)
        sid, other_sid = (entry["session"]["session_id"] for entry in (session, other))
        request_id = "2" * 32
        turns = f"/v1/sessions/{sid}/turns"
        receipt = f"/v1/sessions/{sid}/turn-requests/{request_id}"
        status, original = self.req("POST", turns, {"text": "Original reply"}, token, request_id=request_id)
        self.assertEqual(status, 200)
        turn_id = self.host.replay(sid, request_id, by_request=True).id
        self.assertEqual(original[-1]["type"], "done")

        self.stop()
        self.start()
        self.assertEqual(self.req("GET", receipt + "?after=0", token=token), (200, original))
        self.assertEqual(self.req("GET", f"{turns}/{turn_id}?after=1", token=token), (200, original[1:]))
        self.assertEqual(self.req("GET", receipt.replace(sid, other_sid) + "?after=0", token=token)[0], 404)
        self.assertEqual(self.req("GET", receipt + "?after=0")[0], 401)
        self.assertEqual(self.req("DELETE", receipt, token=token),
                         (409, {"ok": False, "code": "turn_already_finished"}))
        status, reopened = self.req("GET", f"/v1/sessions/{sid}", token=token)
        self.assertEqual(status, 200)
        self.assertEqual(reopened["session"]["turn_count"], 1)
        self.assertEqual(reopened["session"]["native_session"], original[-1]["native_session"])

        store = self.host.continuations
        with store.connection() as db:
            old = int(time.time()) - store.request_event_seconds
            db.execute("UPDATE turn_requests SET finished_at=? WHERE sid=?", (old, sid))
            store.prune_requests(db, int(time.time()))
        self.assertEqual(self.req("GET", receipt + "?after=0", token=token)[1]["code"], "replay_unavailable")
        status, repeat = self.req("POST", turns, {"text": "Original reply"}, token, request_id=request_id)
        self.assertEqual((status, repeat["code"]), (409, "turn_request_conflict"))
        self.host.device_pairing.revoke(phone["device"]["id"])
        self.assertEqual(self.req("GET", receipt + "?after=0", token=token)[0], 401)
        self.assertEqual(self.req("DELETE", f"/v1/sessions/{sid}", token=self.master)[0], 200)
        with store.connection() as db:
            self.assertEqual(db.execute("SELECT COUNT(*) FROM turn_requests WHERE sid=?", (sid,)).fetchone()[0], 0)

    def test_received_turn_without_terminal_event_is_interrupted_after_restart(self):
        _, session = self.req("POST", "/v1/sessions", {"harness": "fake"}, self.master)
        sid = session["session"]["session_id"]
        replay = bridge.TurnReplay(request_id="3" * 32)
        self.host.continuations.reserve_request(sid, replay)
        self.stop()
        self.start()
        for route in (f"turns/{replay.id}", f"turn-requests/{replay.request_id}"):
            path = f"/v1/sessions/{sid}/{route}"
            for method, target in (("GET", path + "?after=0"), ("DELETE", path)):
                with self.subTest(method=method, route=route):
                    status, body = self.req(method, target, token=self.master)
                    self.assertEqual((status, body["code"]), (410, "turn_interrupted"))
        status, body = self.req("POST", f"/v1/sessions/{sid}/turns", {"text": "Retry"}, self.master,
                                request_id=replay.request_id)
        self.assertEqual((status, body["code"]), (409, "turn_request_conflict"))
        self.assertEqual(self.host.registry.get(sid).turn_count, 0)

    def test_admin_is_local_and_requires_master_for_each_action(self):
        code = self.cli("--pair-device")
        _, device = self.redeem(code)
        ident = device["device"]["id"]
        token_path = self.root / "phone"
        token_path.write_text(device["token"])
        for flags in (["--pair-device"], ["--list-devices"], ["--revoke-device", ident]):
            self.cli(*flags, token_file=token_path, success=False)
        for token in [self.master, device["token"]]:
            for method, path in [("POST", "/v1/pairing/code"), ("GET", "/v1/pairing/devices"),
                                 ("DELETE", "/v1/pairing/devices/" + ident)]:
                self.assertEqual(self.req(method, path, token=token)[0], 404)
        self.cli("--revoke-device", "not-a-device", success=False)
        self.assertEqual(self.req("GET", "/v1/backends", token=device["token"])[0], 200)

    def test_global_attempt_limit_replacement_and_leading_zeros(self):
        with mock.patch.object(bridge.secrets, "randbelow", return_value=42):
            old = self.host.device_pairing.issue()
            code = self.host.device_pairing.issue()
        self.assertEqual(old, "000042")
        self.assertNotEqual(old, code)
        unavailable = self.redeem(old)
        self.assertEqual(unavailable[0], 403)
        other_code = f"{(int(code) + 1) % 1_000_000:06d}"
        self.assertEqual(self.redeem(other_code, "不同设备"), unavailable)
        self.stop()
        self.start()
        for _ in range(3):
            self.assertEqual(self.redeem(other_code), unavailable)
        self.assertEqual(self.redeem(code), unavailable)
        self.assertEqual(json.loads(self.cli("--list-devices")), [])
        with mock.patch.object(bridge.secrets, "randbelow", return_value=7):
            fresh = self.host.device_pairing.issue()
        self.assertEqual(fresh, "000007")
        self.assertEqual(self.redeem(fresh)[0], 201)

    def test_expiry_and_storage_failure_leave_existing_device_usable(self):
        import sqlite3
        store = self.host.device_pairing
        known = self.redeem(store.issue())[1]
        for wall, mono in ((1300.0, 2001.0), (1001.0, 2300.0), (999.0, 2001.0)):
            with mock.patch.object(bridge.time, "time", return_value=1000.0), \
                    mock.patch.object(bridge.time, "monotonic", return_value=2000.0):
                code = store.issue()
            with mock.patch.object(bridge.time, "time", return_value=wall), \
                    mock.patch.object(bridge.time, "monotonic", return_value=mono):
                with self.assertRaises(bridge.SessionOperationError) as error:
                    store.redeem({"code": code, "name": "登记"})
            self.assertEqual((error.exception.status, error.exception.code), (403, "pairing_unavailable"))
        code = store.issue()
        with closing(sqlite3.connect(store.path)) as db, db:
            db.execute("CREATE TRIGGER paused BEFORE INSERT ON devices BEGIN SELECT RAISE(ABORT, 'fixture'); END")
        status, failure = self.redeem(code)
        self.assertEqual((status, failure["code"]), (503, "pairing_storage_unavailable"))
        self.assertEqual(len(json.loads(self.cli("--list-devices"))), 1)
        self.assertEqual(self.req("GET", "/v1/backends", token=known["token"])[0], 200)
        with closing(sqlite3.connect(store.path)) as db, db:
            db.execute("DROP TRIGGER paused")
        self.assertEqual(self.redeem(code)[0], 201)
        self.assertEqual(self.redeem(code)[0], 403)

    def test_private_host_state_and_primary_token_rotation(self):
        current = self.host.device_pairing
        known = self.redeem(current.issue())[1]
        old_code = current.issue()
        separate = bridge.DevicePairing(self.root / "another-host", self.master)
        separate.register_host()
        self.assertFalse(separate.authorizes(known["token"]))
        with self.assertRaises(bridge.SessionOperationError) as error:
            separate.redeem({"code": old_code, "name": "读者"})
        self.assertEqual((error.exception.status, error.exception.code), (403, "pairing_unavailable"))
        self.assertEqual(separate.list_devices(), [])
        self.stop()
        old_master = self.master
        self.master = bridge.secrets.token_urlsafe(32)
        self.token_file.write_text(self.master)
        self.start()
        self.assertEqual(self.redeem(old_code)[0], 403)
        self.assertEqual(self.req("GET", "/v1/backends", token=old_master)[0], 401)
        self.assertEqual(self.req("GET", "/v1/backends", token=known["token"])[0], 200)
        self.assertEqual(json.loads(self.cli("--list-devices"))[0]["id"], known["device"]["id"])
        wrong = self.root / "old-master"
        wrong.write_text(old_master)
        self.cli("--revoke-device", known["device"]["id"], token_file=wrong, success=False)

    def test_discarded_success_receipt_can_be_revoked_by_name_and_id(self):
        code = self.cli("--pair-device")
        with closing(http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)) as conn:
            conn.request("POST", "/v1/pairing/redeem", json.dumps({"code": code, "name": "读书手机"}),
                         {"Content-Type": "application/json"})
            with conn.getresponse() as response:
                self.assertEqual(response.status, 201)
        self.assertEqual(self.redeem(code)[0], 403)
        listing = json.loads(self.cli("--list-devices"))
        self.assertEqual([row["name"] for row in listing], ["读书手机"])
        self.cli("--revoke-device", listing[0]["id"])
        self.assertEqual(json.loads(self.cli("--list-devices")), [])

    def test_concurrent_consumers_and_input_boundaries(self):
        code = self.cli("--pair-device")
        for payload in ({"code": int(code), "name": "手机"}, {"code": "１２３４５６", "name": "手机"},
                        {"code": code, "name": " \t"}, {"code": code, "name": "书\n架"},
                        {"code": code, "name": "字" * 65}, {"code": code, "name": "字", "scope": "admin"}):
            status, obj = self.req("POST", "/v1/pairing/redeem", payload)
            self.assertEqual((status, obj["code"]), (400, "invalid_pairing_request"))
        status, obj = self.req("POST", "/v1/pairing/redeem", {"code": code, "name": "手机"},
                               content_type="text/plain")
        self.assertEqual((status, obj["code"]), (400, "invalid_pairing_request"))
        with concurrent.futures.ThreadPoolExecutor(2) as pool:
            results = list(pool.map(lambda name: self.redeem(code, name), ["甲" * 64, "乙" * 64]))
        self.assertEqual(sorted(status for status, _ in results), [201, 403])
        self.assertEqual(len(json.loads(self.cli("--list-devices"))), 1)

    def test_gui_link_migrates_legacy_pairings_and_bounds_pending_tickets(self):
        pairing = self.host.device_pairing
        primary, alternate, extra = [self.redeem(pairing.issue(), name)[1]
                                     for name in ("Phone", "Alternate", "Reader")]
        with pairing.connection(write=True) as db:
            db.execute("DROP TABLE gui_link_tickets")
            db.execute("DROP TABLE gui_links")
        self.cli("--revoke-device", extra["device"]["id"])
        self.stop()
        self.start()
        pairing = self.host.device_pairing
        self.assertEqual({item["id"] for item in pairing.list_devices()},
                         {primary["device"]["id"], alternate["device"]["id"]})
        ident = alternate["device"]["id"]
        with mock.patch.object(pairing, "max_link_tickets", 1), \
                mock.patch.object(bridge.time, "time", return_value=1000.0) as wall, \
                mock.patch.object(bridge.time, "monotonic", return_value=2000.0) as clock:
            expired = pairing.issue_gui_link(primary["token"], ident)["link_ticket"]
            with pairing.connection() as db:
                self.assertEqual(db.execute("SELECT digest FROM gui_link_tickets").fetchall(),
                                 [(hashlib.sha256(expired.encode()).digest(),)])
            with self.assertRaises(bridge.SessionOperationError) as failure:
                pairing.issue_gui_link(alternate["token"], primary["device"]["id"])
            self.assertEqual((failure.exception.status, failure.exception.code), (429, "gui_link_busy"))
            wall.return_value += pairing.link_ticket_ttl
            clock.return_value += pairing.link_ticket_ttl
            with self.assertRaises(bridge.SessionOperationError) as failure:
                pairing.accept_gui_link(alternate["token"], expired)
            self.assertEqual((failure.exception.status, failure.exception.code), (404, "gui_link_unavailable"))
            ticket = pairing.issue_gui_link(primary["token"], ident)["link_ticket"]
            self.assertEqual(pairing.accept_gui_link(alternate["token"], ticket), {"ok": True})
        self.assertEqual(pairing.gui_origin_digest(alternate["token"]), pairing.token_digest(primary["token"]))
        self.assertFalse(pairing.authorizes_gui_origin(pairing.token_digest(alternate["token"])))
        self.stop()
        self.start()
        self.assertEqual(self.host.device_pairing.gui_link_status(primary["token"])["alternate_id"], ident)
        self.cli("--revoke-device", primary["device"]["id"])
        self.assertEqual(self.host.device_pairing.list_devices(), [])
        for device in (primary, alternate):
            self.assertFalse(self.host.device_pairing.authorizes(device["token"]))

    def test_gui_link_concurrent_accepts_bind_alternate_once(self):
        pairing = self.host.device_pairing
        first, second, alternate = [self.redeem(pairing.issue(), name)[1]
                                    for name in ("Phone A", "Phone B", "Alternate")]
        ident = alternate["device"]["id"]
        tickets = [pairing.issue_gui_link(device["token"], ident)["link_ticket"] for device in (first, second)]
        ready = threading.Barrier(2)

        def accept(ticket):
            connection = bridge.DevicePairing(pairing.path.parent, self.master)
            ready.wait(timeout=2)
            try:
                connection.accept_gui_link(alternate["token"], ticket)
            except bridge.SessionOperationError as error:
                return error.status, error.code
            return 200, None

        with concurrent.futures.ThreadPoolExecutor(2) as pool:
            results = list(pool.map(accept, tickets))
        self.assertCountEqual(results, [(200, None), (404, "gui_link_unavailable")])
        winner, loser = (first, second) if results[0][0] == 200 else (second, first)
        self.assertEqual(pairing.gui_link_status(winner["token"])["alternate_id"], ident)
        self.assertEqual(pairing.gui_link_status(alternate["token"])["primary_id"], winner["device"]["id"])
        self.assertIsNone(pairing.gui_link_status(loser["token"])["alternate_id"])


@unittest.skipUnless(sys.platform.startswith("linux"), "requires a separate Linux loopback address")
class ManagedSharingTest(unittest.TestCase):
    owner = "127.0.0.1"
    shared = "127.0.0.2"

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.work = self.root / "work"
        self.work.mkdir()
        self.state = self.root / "state"
        self.token = bridge.secrets.token_urlsafe(32)
        self.token_file = self.root / "master"
        self.token_file.write_text(self.token)
        self.identifiers = itertools.count(1)

    def start_host(self, cwd=None, *, fixture_bin=None, expected_exit=0):
        path = os.defpath if fixture_bin is None else str(fixture_bin) + os.pathsep + os.defpath
        proc = subprocess.Popen([
            sys.executable, str(ROOT / "ox-harness-bridge.py"), "--enable-fake",
            "--host", self.owner, "--port", "0", "--announce-stdio", "--exclusive-state",
            "--stop-on-stdin-eof", "--managed-sharing", "--workdir", str(cwd or self.work),
            "--state-dir", str(self.state), "--token-file", str(self.token_file),
        ], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, bufsize=0,
            env={"PATH": path, "PYTHONIOENCODING": "utf-8"})
        self.addCleanup(self.close_host, proc, expected_exit)
        self.proc = proc
        # Queue a command immediately. The bound owner port must arrive first.
        self.write_command({"id": next(self.identifiers), "action": "share_status"})
        bound = self.receive()
        self.assertEqual(set(bound), {"port"})
        self.port = bound["port"]
        self.assertTrue(0 < self.port <= 65535)
        initial = self.receive()
        self.assertTrue(initial["ok"])
        self.assertIsNone(initial["endpoint"])
        return initial

    def close_host(self, proc, expected_exit=0):
        proc.stdin.close()
        try:
            self.assertEqual(proc.wait(timeout=6), expected_exit)
        except subprocess.TimeoutExpired:
            proc.kill()
            proc.wait(timeout=2)
            raise
        finally:
            proc.stderr.close()
            proc.stdout.close()

    def receive(self):
        self.assertTrue(select.select([self.proc.stdout], [], [], 5)[0], "no Host response")
        return json.loads(self.proc.stdout.readline())

    def write_command(self, obj):
        self.proc.stdin.write((json.dumps(obj) + "\n").encode())
        self.proc.stdin.flush()

    def command(self, action, *, ok=True, **args):
        ident = next(self.identifiers)
        self.write_command({"id": ident, "action": action, **args})
        result = self.receive()
        self.assertEqual((result.pop("id"), result.pop("ok")), (ident, ok))
        return result

    def share(self, port=0):
        endpoint = self.command("share_start", address=self.shared, port=port)["endpoint"]
        uri = urllib.parse.urlsplit(endpoint)
        self.assertEqual((uri.scheme, uri.hostname), ("http", self.shared))
        self.share_port = uri.port
        return endpoint

    def request(self, method, path, body=None, *, token=None, shared=False, headers=None, expected_turn=None,
                expected_sha256=None):
        address, port = (self.shared, self.share_port) if shared else (self.owner, self.port)
        with closing(http.client.HTTPConnection(address, port, timeout=5)) as conn:
            fields = {"Content-Type": "application/json", "Connection": "close", **(headers or {})}
            if token is not None:
                fields["Authorization"] = "Bearer " + token
            data = body if isinstance(body, bytes) or body is None else json.dumps(body)
            conn.request(method, path, data, fields)
            with conn.getresponse() as response:
                self.assertIsNone(response.getheader("Location"))
                if expected_turn is not None:
                    self.assertEqual(response.getheader("X-Ox-Turn-Id"), expected_turn)
                if expected_sha256 is not None:
                    self.assertEqual(response.getheader("X-Ox-SHA256"), expected_sha256)
                raw = response.read()
                content_type = response.getheader("Content-Type", "")
                if content_type == "application/octet-stream":
                    self.assertEqual(int(response.getheader("Content-Length")), len(raw))
                    return response.status, raw
                if content_type.startswith("application/x-ndjson"):
                    return response.status, [json.loads(line) for line in raw.splitlines() if line.strip()]
                return response.status, json.loads(raw)

    def pair(self):
        issue = self.command("pair_issue")
        self.assertRegex(issue["code"], r"^[0-9]{6}$")
        self.assertEqual(issue["expiresInSeconds"], 300)
        path = "/v1/pairing/redeem"
        body = {"code": issue["code"], "name": "测试手机"}
        self.assertEqual(self.request("POST", path, body, token=self.token, shared=True)[0], 401)
        status, device = self.request("POST", path, body, shared=True)
        self.assertEqual(status, 201)
        self.assertEqual(self.request("POST", path, body, shared=True)[0], 403)
        return device["device"]["id"], device["token"]

    def session(self, cwd=None):
        body = {"harness": "fake", **({"cwd": str(cwd)} if cwd else {})}
        status, obj = self.request("POST", "/v1/sessions", body, token=self.token)
        self.assertEqual(status, 201)
        return "/v1/sessions/" + obj["session"]["session_id"]

    def publish_approval_session(self, harness, *, permission_mode=""):
        status, result = self.request("POST", "/v1/sessions", {
            "harness": harness, "model": "fixture-model", "permission_mode": permission_mode,
        }, token=self.token)
        self.assertEqual(status, 201)
        sid = "/v1/sessions/" + result["session"]["session_id"]
        status, events = self.request("POST", sid + "/turns", {"text": "ready"}, token=self.token)
        self.assertEqual((status, events[-1]["type"]), (200, "done"), events)
        status, result = self.request("POST", sid + "/gui-share", token=self.token)
        self.assertEqual(status, 201)
        self.assertIs(result["session"]["supports_approvals"], True)
        return sid, result["session"]

    @contextmanager
    def gui_stream(self, path, body, token):
        with closing(http.client.HTTPConnection(self.shared, self.share_port, timeout=5)) as conn:
            conn.request("POST", path, json.dumps(body), {
                "Authorization": "Bearer " + token, "Content-Type": "application/json",
            })
            with conn.getresponse() as response:
                self.assertEqual(response.status, 200)
                self.assertEqual(response.getheader("X-Ox-Turn-Id"), body["turn_id"])
                yield (json.loads(line) for line in response if line.strip())

    def through_gui_event(self, events, kind):
        seen = []
        for row in events:
            seen.append(row)
            if row["type"] == kind:
                return seen
        self.fail(f"missing {kind}: {seen}")

    def gui_activity(self, share, token, **fields):
        status, page = self.request("POST", f"/v1/sessions/{share['session_id']}/gui-activity",
                                    {"receipt": share["receipt"], **fields}, token=token, shared=True)
        self.assertEqual(status, 200)
        self.assertEqual(set(page), {"ok", "session_id", "revision", "turns"})
        self.assertEqual((page["ok"], page["session_id"]), (True, share["session_id"]))
        self.assertEqual(page["revision"], hashlib.sha256(
            json.dumps(page["turns"], separators=(",", ":"), sort_keys=True).encode()).hexdigest())
        for row in page["turns"]:
            self.assertEqual(set(row) - {"stage", "approval_origin"},
                             {"turn_id", "sequence", "status", "started_at_ms", "updated_at_ms", "can_approve"})
            if row["status"] == "waiting_for_approval":
                self.assertIn(row["approval_origin"], ("desktop", "phone"))
            else:
                self.assertNotIn("approval_origin", row)
            if "stage" in row:
                self.assertEqual(row["status"], "running")
                self.assertIn(row["stage"], ("thinking", "tool", "responding"))
            self.assertRegex(row["turn_id"], r"^[0-9a-f]{32}$")
            self.assertGreater(row["sequence"], 0)
            self.assertGreater(row["started_at_ms"], 0)
            self.assertGreaterEqual(row["updated_at_ms"], row["started_at_ms"])
        return page

    @contextmanager
    def wait_gui_activity(self, share, token, revision):
        path = f"/v1/sessions/{share['session_id']}/gui-activity"
        body = {"receipt": share["receipt"], "known": revision, "wait_ms": 15_000}
        with closing(http.client.HTTPConnection(self.shared, self.share_port, timeout=4)) as conn:
            conn.request("POST", path, json.dumps(body), {
                "Authorization": "Bearer " + token, "Content-Type": "application/json", "Connection": "close",
            })
            self.assertFalse(select.select([conn.sock], [], [], .08)[0])
            yield conn

    @staticmethod
    def receive_gui_activity(conn):
        with conn.getresponse() as response:
            return response.status, json.loads(response.read())

    @unittest.skipUnless(shutil.which("openssl"), "OpenSSL is required for Host identity")
    def test_gui_link_authentication_replacement_and_revocation(self):
        self.start_host()
        self.share()
        primary_id, primary = self.pair()
        first_id, first = self.pair()
        next_id, replacement = self.pair()
        other_id, other = self.pair()
        path = "/v1/gui-link"

        def call(method, token, body=None, *, accept=False, shared=True):
            return self.request(method, path + ("/accept" if accept else ""), body, token=token, shared=shared)

        def error(result, status, code):
            self.assertEqual((result[0], result[1]["code"]), (status, code))

        def issue(ident):
            status, body = call("POST", primary, {"alternate_id": ident})
            self.assertEqual(status, 200)
            self.assertRegex(body["link_ticket"], r"^oxgl_[A-Za-z0-9_-]{43}$")
            return {"link_ticket": body["link_ticket"]}

        def linked(token, ident, alternate):
            self.assertEqual(call("GET", token), (200, {"ok": True, "device_id": ident, "primary_id": primary_id,
                                                       "alternate_id": alternate, "continuity_public_key": key}))

        error(call("GET", self.token, shared=False), 403, "device_sharing_required")
        for credential in (None, self.token, "invalid"):
            error(call("GET", credential), 401, "unauthorized")
        with closing(http.client.HTTPConnection(self.shared, self.share_port, timeout=5)) as conn:
            conn.putrequest("GET", path)
            for credential in (primary, first):
                conn.putheader("Authorization", "Bearer " + credential)
            conn.endheaders()
            with conn.getresponse() as response:
                error((response.status, json.loads(response.read())), 401, "unauthorized")
        key = call("GET", primary)[1]["continuity_public_key"]
        self.assertRegex(key, r"^[89a-f][0-9a-f]{511}$")
        linked(primary, primary_id, None)
        error(call("POST", primary, {"alternate_id": [first_id]}), 400, "invalid_gui_link_request")
        error(call("POST", primary, {"alternate_id": first_id, "credential": first}), 400, "invalid_gui_link_request")
        error(call("POST", primary, {"alternate_id": "oxd_" + "0" * 16}), 404, "device_not_found")
        error(call("POST", primary, {"alternate_id": primary_id}), 409, "gui_link_conflict")
        wrong = issue(first_id)
        ticket = issue(first_id)
        error(call("POST", first, wrong, accept=True), 404, "gui_link_unavailable")
        error(call("POST", replacement, ticket, accept=True), 404, "gui_link_unavailable")
        self.assertEqual(call("POST", first, ticket, accept=True), (200, {"ok": True}))
        error(call("POST", first, ticket, accept=True), 404, "gui_link_unavailable")
        linked(primary, primary_id, first_id)
        linked(first, first_id, first_id)
        error(call("POST", first, {"alternate_id": next_id}), 403, "gui_link_primary_required")
        error(call("POST", other, {"alternate_id": primary_id}), 409, "gui_link_conflict")
        error(call("DELETE", other, {"alternate_id": first_id}), 404, "gui_link_unavailable")
        error(call("DELETE", primary, {"alternate_id": next_id}), 404, "gui_link_unavailable")

        ticket = issue(next_id)
        error(call("POST", other, ticket, accept=True), 404, "gui_link_unavailable")
        linked(first, first_id, first_id)
        self.assertEqual(call("POST", replacement, ticket, accept=True), (200, {"ok": True}))
        error(call("GET", first), 401, "unauthorized")
        error(call("DELETE", primary, {"alternate_id": first_id}), 404, "gui_link_unavailable")
        linked(replacement, next_id, next_id)
        ticket = issue(other_id)
        self.assertEqual(call("DELETE", replacement, {"alternate_id": next_id}), (200, {"ok": True}))
        error(call("GET", replacement), 401, "unauthorized")
        error(call("POST", other, ticket, accept=True), 404, "gui_link_unavailable")
        linked(primary, primary_id, None)

        self.assertEqual(call("POST", other, issue(other_id), accept=True), (200, {"ok": True}))
        self.assertEqual(self.command("device_revoke", deviceId=other_id), {})
        error(call("GET", other), 401, "unauthorized")
        linked(primary, primary_id, None)
        end_id, end = self.pair()
        self.assertEqual(call("POST", end, issue(end_id), accept=True), (200, {"ok": True}))
        self.assertEqual(self.command("device_revoke", deviceId=primary_id), {})
        for credential in (primary, end):
            error(call("GET", credential), 401, "unauthorized")
        self.assertEqual(self.command("devices_list"), {"devices": []})

    def test_gui_link_revocation_closes_alternate_replay_and_keeps_primary_approval(self):
        fixture_bin = self.root / "bin"
        fixture_bin.mkdir()
        cli = fixture_bin / "codex"
        cli.write_text(f"#!{sys.executable}\n" + CODEX_FIXTURE)
        cli.chmod(0o700)
        self.start_host(fixture_bin=fixture_bin)
        self.share()
        _, primary = self.pair()
        alternate_id, alternate = self.pair()

        def request(method, path, body, token):
            return self.request(method, path, body, token=token, shared=True)

        link = "/v1/gui-link"
        target = {"alternate_id": alternate_id}
        status, ticket = request("POST", link, target, primary)
        self.assertEqual(status, 200)
        self.assertEqual(request("POST", link + "/accept", {"link_ticket": ticket["link_ticket"]}, alternate),
                         (200, {"ok": True}))
        _, share = self.publish_approval_session("codex")
        path = f"/v1/sessions/{share['session_id']}"
        replay = {"receipt": share["receipt"], "turn_id": bridge.uuid.uuid4().hex}
        body = {**replay, "after": share["after"], "text": "codex approval", "interactive_permissions": True}
        with self.gui_stream(path + "/gui-continuations", body, alternate) as original:
            before = self.through_gui_event(original, "permission_request")
            choice = {**replay, "approval_id": before[-1]["approval_id"], "decision": "allow_once"}
            with self.gui_stream(path + "/gui-replay", replay, primary) as active:
                self.assertEqual(self.through_gui_event(active, "permission_request"), before)
                self.assertEqual(request("DELETE", link, target, primary), (200, {"ok": True}))
                self.assertEqual(request("POST", path + "/gui-permission", choice, alternate)[0], 401)
                self.assertTrue(self.gui_activity(share, primary)["turns"][0]["can_approve"])
                self.assertEqual(request("POST", path + "/gui-permission", choice, primary), (200, {"ok": True}))
                remaining = list(active)
                self.assertEqual((remaining[-1]["type"], remaining[-1]["text"]), ("done", "Codex 回复"))
            self.assertEqual(list(original), [])

    def test_gui_approval_is_bound_to_the_submitting_device_and_replay(self):
        fixture_bin = self.root / "bin"
        fixture_bin.mkdir()
        cli = fixture_bin / "codex"
        cli.write_text(f"#!{sys.executable}\n" + CODEX_FIXTURE)
        cli.chmod(0o700)
        self.start_host(fixture_bin=fixture_bin)
        self.share()
        _, phone = self.pair()
        _, observer = self.pair()
        sid, share = self.publish_approval_session("codex")
        alias = share["session_id"]
        remote = f"/v1/sessions/{alias}"
        turn_id = bridge.uuid.uuid4().hex
        replay_body = {"receipt": share["receipt"], "turn_id": turn_id}
        body = {**replay_body, "after": share["after"], "text": "codex approval",
                "interactive_permissions": True}

        def paired(action, payload, token=phone):
            return self.request("POST", remote + "/" + action, payload, token=token, shared=True)

        self.assertEqual(paired("gui-continuations", {**body, "interactive_permissions": 1})[0], 400)
        self.assertTrue(any(row["supports_approvals"] for row in
                            self.request("GET", "/v1/gui-shares", token=phone, shared=True)[1]["sessions"]))
        with self.gui_stream(remote + "/gui-continuations", body, phone) as first:
            before = self.through_gui_event(first, "permission_request")
        approval = before[-1]
        approval_id = approval["approval_id"]
        self.assertRegex(approval_id, r"^[0-9a-f]{32}$")
        self.assertEqual(approval, {"type": "permission_request", "session_id": alias,
                                    "event_seq": len(before), "approval_id": approval_id,
                                    "title": "运行命令", "detail": "pwd"})
        phone_activity = self.gui_activity(share, phone)
        observing = self.gui_activity(share, observer)
        self.assertNotEqual(phone_activity["revision"], observing["revision"])
        pending, = phone_activity["turns"]
        self.assertEqual((pending["turn_id"], pending["sequence"], pending["status"], pending["can_approve"]),
                         (turn_id, share["after"] + 1, "waiting_for_approval", True))
        self.assertEqual(pending["approval_origin"], "phone")
        self.assertEqual(observing["turns"], [{**pending, "can_approve": False}])
        choice = {**replay_body, "approval_id": approval_id, "decision": "allow_once"}
        with self.gui_stream(remote + "/gui-replay", replay_body, observer) as reading:
            generic = self.through_gui_event(reading, "permission")
            self.assertEqual(generic[-1], {"type": "permission", "event_seq": len(before), "session_id": alias,
                                           "approval_origin": "phone"})
            with self.gui_stream(remote + "/gui-replay", replay_body, phone) as resumed:
                self.assertEqual(self.through_gui_event(resumed, "permission_request"), before)
                self.assertEqual(paired("gui-permission", choice, observer)[0], 404)
                self.assertEqual(paired("gui-permission", choice, share["receipt"])[0], 401)
                self.assertEqual(paired("gui-permission", {**choice, "receipt": "A" * 43})[0], 404)
                self.assertEqual(paired("gui-permission", {**choice, "turn_id": "0" * 32})[0], 404)
                self.assertEqual(paired("gui-permission", {**choice, "approval_id": "0" * 32})[0], 409)
                self.assertEqual(paired("gui-permission", {**choice, "extra": True})[0], 400)
                self.assertEqual(self.request("POST", sid + "/permissions/" + approval_id,
                                              {"decision": "allow_once"}, token=self.token)[0], 409)
                self.assertEqual(paired("gui-permission", choice), (200, {"ok": True}))
                self.assertEqual(paired("gui-permission", choice), (200, {"ok": True}))
                self.assertEqual(paired("gui-permission", {**choice, "decision": "reject"})[0], 409)
                after = list(resumed)
            other = [*generic, *reading]
        answered, = (row for row in after if row["type"] == "permission_answered")
        self.assertEqual(answered, {"type": "permission_answered", "approval_id": approval_id,
                                    "allowed": True, "session_id": alias, "event_seq": len(before) + 1})
        self.assertEqual((after[-1]["type"], after[-1]["text"]), ("done", "Codex 回复"))
        settled, = self.gui_activity(share, phone)["turns"]
        self.assertEqual((settled["turn_id"], settled["sequence"], settled["status"], settled["can_approve"]),
                         (turn_id, pending["sequence"], "completed", False))
        self.assertEqual(settled["started_at_ms"], pending["started_at_ms"])
        self.assertGreaterEqual(settled["updated_at_ms"], pending["updated_at_ms"])
        complete = [*before, *after]
        self.assertEqual([row["event_seq"] for row in complete], list(range(1, len(complete) + 1)))
        self.assertTrue(all(row["session_id"] == alias for row in complete))
        self.assertNotIn(sid.rsplit("/", 1)[-1], json.dumps(complete))
        self.assertNotIn("codex-thread-fixture", json.dumps(complete))
        marker = {"type": "permission_resolved", "session_id": alias, "event_seq": approval["event_seq"]}
        replayed = [*before[:-1], marker, *after]
        self.assertEqual(paired("gui-replay", replay_body), (200, replayed))
        self.assertEqual(paired("gui-continuations", body), (200, replayed))
        self.assertEqual([row["event_seq"] for row in other], [row["event_seq"] for row in complete])
        self.assertTrue(all("approval_id" not in row and "detail" not in row for row in other))
        self.assertEqual([row["type"] for row in other if row["type"].startswith("permission")],
                         ["permission", "permission_resolved"])
        other_replayed = [*generic[:-1], marker, *other[len(generic):]]
        self.assertEqual(paired("gui-replay", replay_body, observer), (200, other_replayed))
        self.assertEqual(paired("gui-continuations", body, observer), (200, other_replayed))
        self.assertEqual(paired("gui-permission", choice), (200, {"ok": True}))
        _, local = self.request("GET", f"{sid}/turns/{turn_id}?after=0", token=self.token)
        self.assertNotIn(approval_id, json.dumps(local))
        _, viewing = self.request("POST", f"{sid}/turns/{turn_id}/watch", token=self.token)
        _, watched = self.request("POST", "/v1/watch", {"code": viewing["code"]}, token=self.token)
        self.assertIn("permission", [row["type"] for row in watched])
        self.assertIn("permission_resolved", [row["type"] for row in watched])
        self.assertNotIn(approval_id, json.dumps(watched))

        legacy_id = bridge.uuid.uuid4().hex
        status, legacy = paired("gui-continuations", {**replay_body, "turn_id": legacy_id,
                                                     "after": share["after"] + 1, "text": "legacy continuation"})
        self.assertEqual((status, legacy[-1]["type"]), (200, "done"))
        self.assertTrue(all(not row["type"].startswith("permission") for row in legacy))
        self.assertEqual(paired("gui-permission", {**choice, "turn_id": legacy_id})[0], 404)
        saved, = json.loads((self.state / "sessions.json").read_text())["sessions"]
        self.assertEqual((saved["native"], saved["turn_count"]), ("codex-thread-fixture", 3))

    def test_gui_pending_approval_is_rejected_when_the_share_or_device_is_revoked(self):
        fixture_bin = self.root / "bin"
        fixture_bin.mkdir()
        cli = fixture_bin / "opencode"
        cli.write_text(f"#!{sys.executable}\n" + ACP_FIXTURE)
        cli.chmod(0o700)
        self.start_host(fixture_bin=fixture_bin)
        self.share()
        sid, share = self.publish_approval_session("opencode", permission_mode=bridge.OPENCODE_APPROVAL_MODE)
        for revocation, expected in (("share", 404), ("device", 401)):
            with self.subTest(revocation=revocation):
                ident, phone = self.pair()
                remote = f"/v1/sessions/{share['session_id']}"
                turn_id = bridge.uuid.uuid4().hex
                body = {"receipt": share["receipt"], "turn_id": turn_id, "after": share["after"],
                        "text": "waiting for approval", "interactive_permissions": True}
                with self.gui_stream(remote + "/gui-continuations", body, phone) as events:
                    request = self.through_gui_event(events, "permission_request")[-1]
                    if revocation == "share":
                        self.assertEqual(self.request("DELETE", sid + "/gui-share", token=self.token)[0], 200)
                    else:
                        self.assertEqual(self.command("device_revoke", deviceId=ident), {})
                    choice = {"receipt": share["receipt"], "turn_id": turn_id,
                              "approval_id": request["approval_id"], "decision": "allow_once"}
                    self.assertEqual(self.request("POST", remote + "/gui-permission", choice,
                                                  shared=True, token=phone)[0], expected)
                    self.assertEqual(list(events), [])
                status, raw = self.request("GET", f"{sid}/turns/{turn_id}?after=0", token=self.token)
                self.assertEqual((status, raw[-1]["type"]), (200, "done"), raw)
                self.assertTrue(any(row.get("state") == "permission_denied" for row in raw), raw)
                if revocation == "share":
                    status, published = self.request("POST", sid + "/gui-share", token=self.token)
                    self.assertEqual(status, 201)
                    share = published["session"]
                    self.assertEqual(self.request(
                        "POST", f"/v1/sessions/{share['session_id']}/gui-permission",
                        {**choice, "receipt": share["receipt"]}, shared=True, token=phone,
                    )[0], 404)

    def test_gui_activity_stages_follow_the_shared_owner_replay(self):
        fixture_bin = self.root / "bin"
        fixture_bin.mkdir()
        cli = fixture_bin / "codex"
        cli.write_text(f"#!{sys.executable}\n" + CODEX_FIXTURE)
        cli.chmod(0o700)
        self.start_host(fixture_bin=fixture_bin)
        self.share()
        _, phone = self.pair()
        observer_id, observer = self.pair()
        sid, share = self.publish_approval_session("codex")
        other = self.session()
        self.assertEqual(self.request("POST", other + "/turns", {"text": "ready"}, token=self.token)[0], 200)
        _, other_share = self.request("POST", other + "/gui-share", token=self.token)
        remote = f"/v1/sessions/{share['session_id']}"
        receipt = {"receipt": share["receipt"]}
        steps = itertools.count()

        def emit(*rows):
            target = self.work / f"stage-{next(steps)}.json"
            draft = target.with_suffix(".tmp")
            draft.write_text(json.dumps(rows))
            draft.replace(target)

        def delta(method, item, text, **params):
            return f"item/{method}", {"itemId": item, "delta": text, **params}

        def tool(method, item):
            return f"item/{method}", {"item": {"id": item, "type": "commandExecution",
                                                "status": "inProgress" if method == "started" else "completed",
                                                "command": "fixture command",
                                                "aggregatedOutput": "fixture tool output"}}

        headers = {"Authorization": "Bearer " + self.token, "Content-Type": "application/json",
                   "X-Ox-Gui-Owner-Turn": "1"}
        with closing(http.client.HTTPConnection(self.owner, self.port, timeout=5)) as owner:
            owner.request("POST", sid + "/turns", json.dumps({"text": "observe stages"}), headers)
            with owner.getresponse() as response:
                self.assertEqual(response.status, 200)
                turn_id = response.getheader("X-Ox-Turn-Id")
                stream = (json.loads(line) for line in response if line.strip())

                def assert_stage(page, stage, status="running"):
                    row, = page["turns"]
                    self.assertEqual((row["turn_id"], row["status"], row.get("stage")), (turn_id, status, stage))
                    if stage is None:
                        self.assertNotIn("stage", row)

                def advance(page, event, stage, *quiet, status="running"):
                    with self.wait_gui_activity(share, phone, page["revision"]) as wait:
                        if quiet:
                            context = ("thread/tokenUsage/updated", {"tokenUsage": {
                                "last": {"inputTokens": 12, "outputTokens": 4, "totalTokens": 16},
                                "modelContextWindow": 1000,
                            }})
                            emit(*quiet, context)
                            self.through_gui_event(stream, "status")
                            self.assertFalse(select.select([wait.sock], [], [], .08)[0])
                            self.assertEqual(self.gui_activity(share, phone), page)
                        emit(event)
                        code, changed = self.receive_gui_activity(wait)
                    self.assertEqual(code, 200)
                    self.assertEqual(changed, self.gui_activity(share, phone))
                    assert_stage(changed, stage, status)
                    return changed

                empty = self.gui_activity(share, phone)
                assert_stage(empty, None)
                self.assertEqual(response.readline(), b"\n")
                thinking = advance(empty, delta("reasoning/summaryTextDelta", "reason", "fixture reasoning"),
                                   "thinking", delta("agentMessage/delta", "old", "old answer", turnId="previous"))

                tools = advance(thinking, tool("started", "first"), "tool",
                                delta("reasoning/summaryTextDelta", "reason", " continued"))
                self.assertEqual(self.gui_activity(share, observer), tools)
                self.assertEqual(self.gui_activity(other_share["session"], observer)["turns"], [])
                path = remote + "/gui-activity"
                self.assertEqual(self.request("POST", path, receipt, shared=True)[0], 401)
                self.assertEqual(self.request("POST", path, {"receipt": other_share["session"]["receipt"]},
                                              token=observer, shared=True)[0], 404)
                with self.wait_gui_activity(share, observer, tools["revision"]) as waiting:
                    self.command("device_revoke", deviceId=observer_id)
                    status, denied = self.receive_gui_activity(waiting)
                    self.assertEqual((status, denied["code"]), (401, "unauthorized"))

                between = advance(tools, tool("completed", "second"), None,
                                  tool("started", "second"), tool("completed", "first"), tool("started", "first"),
                                  delta("agentMessage/delta", "reply", "fixture interleaved text"))
                responding = advance(between, delta("agentMessage/delta", "reply", "fixture answer"), "responding")
                advance(responding, ("turn/completed", {"turn": {"id": "turn-fixture", "status": "completed"}}),
                        None, delta("agentMessage/delta", "reply", " continued"), status="completed")
                self.assertEqual(list(stream)[-1]["type"], "done")

    def test_gui_owner_turn_activity_uses_original_turn_and_permission(self):
        fixture_bin = self.root / "bin"
        fixture_bin.mkdir()
        cli = fixture_bin / "codex"
        decision = '        assert decision["id"] == "approval" and decision["result"]["decision"] == expected\n'
        gate = """
        if prompt == "codex approval":
            from pathlib import Path
            import time
            deadline = time.monotonic() + 6
            while not Path("release-owner").exists():
                assert time.monotonic() < deadline
                time.sleep(.01)
"""
        cli.write_text(f"#!{sys.executable}\n" + CODEX_FIXTURE.replace(decision, decision + gate, 1))
        cli.chmod(0o700)
        self.start_host(fixture_bin=fixture_bin)
        self.share()
        _, phone = self.pair()
        release = self.work / "release-owner"
        self.addCleanup(release.touch)
        status, created = self.request("POST", "/v1/sessions", {"harness": "codex", "model": "fixture-model"},
                                       token=self.token)
        self.assertEqual(status, 201)
        sid = "/v1/sessions/" + created["session"]["session_id"]
        marker = {"X-Ox-Gui-Owner-Turn": "1"}
        for token, shared in ((self.token, False), (phone, True)):
            status, reply = self.request("POST", sid + "/turns", {"text": "private before publication"},
                                         token=token, shared=shared, headers=marker)
            self.assertEqual((status, reply[-1]["type"]), (200, "done"))
        status, published = self.request("POST", sid + "/gui-share", token=self.token)
        self.assertEqual(status, 201)
        share = published["session"]
        self.assertEqual(share["after"], 0)
        remote = f"/v1/sessions/{share['session_id']}"
        history_body = {"receipt": share["receipt"], "after": 0}
        empty = self.gui_activity(share, phone)
        self.assertEqual(empty["turns"], [])
        self.assertEqual(self.request("POST", sid + "/turns", {"text": "forged owner"}, token=phone,
                                      shared=True, headers=marker)[0], 404)
        self.assertEqual(self.request("POST", sid + "/turns", {"text": "private API call"},
                                      token=self.token)[1][-1]["type"], "done")
        private_turn = {"text": "private terminal continuation", "after": 0, "turn_id": bridge.uuid.uuid4().hex}
        self.assertEqual(self.request("POST", sid + "/continuations", private_turn,
                                      token=self.token)[1][-1]["type"], "done")
        self.assertEqual(self.gui_activity(share, phone), empty)

        body = {"text": "codex approval", "interactive_permissions": True}
        request_id = bridge.uuid.uuid4().hex
        turn_headers = {**marker, "X-Ox-Turn-Request-Id": request_id}
        owner_headers = {"Authorization": "Bearer " + self.token, "Content-Type": "application/json", **turn_headers}
        with self.wait_gui_activity(share, phone, empty["revision"]) as started, \
                closing(http.client.HTTPConnection(self.owner, self.port, timeout=5)) as owner:
            owner.request("POST", sid + "/turns", json.dumps(body), owner_headers)
            with owner.getresponse() as response:
                self.assertEqual(response.status, 200)
                turn_id = response.getheader("X-Ox-Turn-Id")
                self.assertRegex(turn_id, r"^[0-9a-f]{32}$")
                events = (json.loads(line) for line in response if line.strip())
                pending = self.through_gui_event(events, "permission_request")[-1]
            status, wake = self.receive_gui_activity(started)
            self.assertEqual(status, 200)
            self.assertEqual(wake["turns"][0]["turn_id"], turn_id)
            self.assertIn(wake["turns"][0]["status"], ("running", "waiting_for_approval"))

        waiting = self.gui_activity(share, phone)
        row, = waiting["turns"]
        self.assertEqual((row["turn_id"], row["sequence"], row["status"], row["can_approve"]),
                         (turn_id, 2, "waiting_for_approval", False))
        self.assertEqual(row["approval_origin"], "desktop")
        self.assertNotIn("stage", row)
        replay_body = {"receipt": share["receipt"], "turn_id": turn_id}
        with self.gui_stream(remote + "/gui-replay", replay_body, phone) as events:
            permission = self.through_gui_event(events, "permission")[-1]
            self.assertEqual(permission, {"type": "permission", "session_id": share["session_id"],
                                          "event_seq": pending["event_seq"], "approval_origin": "desktop"})
        choice = {"decision": "allow_once"}
        approval = {"approval_id": pending["approval_id"]}
        self.assertEqual(self.request("POST", remote + "/gui-permission", {**replay_body, **approval, **choice},
                                      token=phone, shared=True)[0], 404)
        lookup = sid + f"/turn-requests/{request_id}?after=0"
        with closing(http.client.HTTPConnection(self.owner, self.port, timeout=5)) as owner:
            owner.request("GET", lookup, headers=owner_headers)
            with owner.getresponse() as response:
                self.assertEqual((response.status, response.getheader("X-Ox-Turn-Id")), (200, turn_id))
                restored = (json.loads(line) for line in response if line.strip())
                self.assertEqual(self.through_gui_event(restored, "permission_request")[-1], pending)
                with self.wait_gui_activity(share, phone, waiting["revision"]) as resumed:
                    self.assertEqual(self.request("POST", sid + f"/permissions/{approval['approval_id']}",
                                                  choice, token=self.token), (200, {"ok": True}))
                    status, activity = self.receive_gui_activity(resumed)
                self.assertEqual(status, 200)
                live, = activity["turns"]
                self.assertEqual((live["turn_id"], live["sequence"], live["status"], live["can_approve"]),
                                 (turn_id, 2, "running", False))
                self.assertEqual(live["stage"], "tool")
                status, history = self.request("POST", remote + "/gui-history", history_body, token=phone, shared=True)
                self.assertEqual(status, 200)
                running, = history["continuations"]
                self.assertEqual((running["turn_id"], running["seq"], running["status"], running["user_text"]),
                                 (turn_id, 2, "running", body["text"]))
                self.assertTrue(self.through_gui_event(restored, "permission_answered")[-1]["allowed"])
                with self.wait_gui_activity(share, phone, self.gui_activity(share, phone)["revision"]) as finished:
                    release.touch()
                    self.assertEqual(list(restored)[-1]["type"], "done")
                    status, ended = self.receive_gui_activity(finished)
                self.assertEqual(status, 200)
                self.assertIn(ended["turns"][0]["status"], ("running", "completed"))
                self.assertNotIn("stage", ended["turns"][0])
                self.assertEqual(self.gui_activity(share, phone)["turns"][0]["status"], "completed")

        status, replayed = self.request("POST", remote + "/gui-replay", replay_body, token=phone, shared=True)
        self.assertEqual(status, 200)
        self.assertEqual([event for event in replayed if event["type"].startswith("permission")], [
            {"type": "permission_resolved", "session_id": share["session_id"], "event_seq": pending["event_seq"]},
            {"type": "permission_resolved", "session_id": share["session_id"], "event_seq": pending["event_seq"] + 1},
        ])
        _, history = self.request("POST", remote + "/gui-history", history_body, token=phone, shared=True)
        finished_turn, = history["continuations"]
        self.assertEqual((finished_turn["turn_id"], finished_turn["seq"], finished_turn["assistant_text"]),
                         (turn_id, 2, "Codex 回复"))
        _, owner_history = self.request("GET", sid + "/continuations", token=self.token)
        self.assertEqual([(row["seq"], row["user_text"], row["assistant_text"]) for row in owner_history["continuations"]],
                         [(1, private_turn["text"], "Codex 回复"), (2, "", "")])
        self.assertNotIn("activity", finished_turn)
        self.assertNotIn("activity", owner_history["continuations"][1])
        self.assertEqual(self.request("DELETE", sid + "/gui-share", token=self.token)[0], 200)
        _, renewed = self.request("POST", sid + "/gui-share", token=self.token)
        self.assertNotEqual(renewed["session"]["session_id"], share["session_id"])
        self.assertEqual(self.gui_activity(renewed["session"], phone)["turns"], [])
        self.assertEqual(self.request("POST", remote + "/gui-activity", {"receipt": share["receipt"]},
                                      token=phone, shared=True)[1]["code"], "gui_share_unavailable")
        self.close_host(self.proc)
        self.start_host(fixture_bin=fixture_bin)
        self.share()
        self.assertEqual(self.request("GET", lookup, token=self.token, expected_turn=turn_id)[1][-1]["type"], "done")
        _, republished = self.request("POST", sid + "/gui-share", token=self.token)
        new_share = republished["session"]
        self.assertEqual(new_share["after"], 2)
        status, duplicate = self.request("POST", sid + "/turns", body, token=self.token, headers=turn_headers)
        self.assertEqual((status, duplicate["code"]), (409, "turn_request_conflict"))
        self.assertEqual(self.gui_activity(new_share, phone)["turns"], [])
        self.assertEqual(self.request("GET", sid + "/continuations", token=self.token)[1], owner_history)

    def test_gui_owner_native_reset_revokes_old_share_and_keeps_owner_reply(self):
        fixture_bin = self.root / "bin"
        fixture_bin.mkdir()
        cli = fixture_bin / "claude"
        cli.write_text(f"#!{sys.executable}\n" + r"""
import json
import sys

def emit(**fields):
    print(json.dumps(fields), flush=True)

flag = "--resume" if "--resume" in sys.argv else "--session-id"
prior = sys.argv[sys.argv.index(flag) + 1]
prompt = sys.argv[-1]
if prompt == "reset conversation":
    emit(type="system", subtype="init", session_id=prior)
    emit(type="conversation_reset", session_id=prior)
    native = "next-native"
else:
    native = prior
emit(type="system", subtype="init", session_id=native)
emit(type="result", session_id=native, result="fixture " + prompt, is_error=False)
""")
        cli.chmod(0o700)
        self.start_host(fixture_bin=fixture_bin)
        self.share()
        _, phone = self.pair()
        _, created = self.request("POST", "/v1/sessions", {"harness": "claude", "model": "fixture-model"},
                                  token=self.token)
        sid = "/v1/sessions/" + created["session"]["session_id"]
        _, ready = self.request("POST", sid + "/turns", {"text": "ready"}, token=self.token)
        prior = ready[-1]["native_session"]
        _, published = self.request("POST", sid + "/gui-share", token=self.token)
        share = published["session"]
        reset = {"text": "reset conversation"}
        status, owner = self.request("POST", sid + "/turns", reset, token=self.token,
                                     headers={"X-Ox-Gui-Owner-Turn": "1"})
        self.assertEqual((status, owner[-1]["type"], owner[-1]["native_session"], owner[-1]["text"]),
                         (200, "done", "next-native", "fixture reset conversation"))
        self.assertNotEqual(prior, owner[-1]["native_session"])
        remote = f"/v1/sessions/{share['session_id']}"
        self.assertEqual(self.request("POST", remote + "/gui-activity", {"receipt": share["receipt"]},
                                      token=phone, shared=True)[1]["code"], "gui_share_unavailable")
        self.assertEqual(self.request("POST", remote + "/gui-history", {"receipt": share["receipt"], "after": 0},
                                      token=phone, shared=True)[1]["code"], "gui_share_unavailable")
        self.assertEqual(self.request("GET", "/v1/gui-shares", token=phone, shared=True)[1]["sessions"], [])
        _, replacement = self.request("POST", sid + "/gui-share", token=self.token)
        self.assertEqual(self.gui_activity(replacement["session"], phone)["turns"], [])

    def test_gui_activity_bounds_recent_rows_and_reports_stop_and_failure(self):
        self.start_host()
        self.share()
        _, phone = self.pair()
        sid = self.session()
        self.assertEqual(self.request("POST", sid + "/turns", {"text": "ready"}, token=self.token)[0], 200)
        _, published = self.request("POST", sid + "/gui-share", token=self.token)
        share = published["session"]
        remote = f"/v1/sessions/{share['session_id']}"
        receipt = share["receipt"]
        for seq in range(9):
            text = "fail test" if seq == 8 else f"test {seq}"
            status, events = self.request("POST", remote + "/gui-continuations",
                                          {"receipt": receipt, "text": text, "after": seq, "turn_id": bridge.uuid.uuid4().hex},
                                          token=phone, shared=True)
            self.assertEqual((status, events[-1]["type"]), (200, "error" if seq == 8 else "done"))
        stable = self.gui_activity(share, phone)
        self.assertEqual([(row["sequence"], row["status"]) for row in stable["turns"]],
                         [(9, "failed"), *[(seq, "completed") for seq in range(8, 1, -1)]])
        self.assertEqual(self.gui_activity(share, phone, known=stable["revision"], wait_ms=30), stable)
        turn_id = bridge.uuid.uuid4().hex
        body = {"receipt": receipt, "text": "slow stop", "after": 9, "turn_id": turn_id}
        with self.gui_stream(remote + "/gui-continuations", body, phone) as events:
            self.through_gui_event(events, "status")
            running = self.gui_activity(share, phone)
            self.assertEqual([row["sequence"] for row in running["turns"]], list(range(10, 2, -1)))
            self.assertEqual((running["turns"][0]["status"], running["turns"][0]["stage"]), ("running", "thinking"))
            with self.wait_gui_activity(share, phone, running["revision"]) as stopping:
                self.assertEqual(self.request("DELETE", sid + f"/turns/{turn_id}", token=self.token), (200, {"ok": True}))
                status, interim = self.receive_gui_activity(stopping)
            self.assertEqual(status, 200)
            self.assertEqual((interim["turns"][0]["turn_id"], interim["turns"][0]["status"]), (turn_id, "stopping"))
            self.assertNotIn("stage", interim["turns"][0])
            self.assertEqual(list(events)[-1]["type"], "error")
        settled = self.gui_activity(share, phone)
        self.assertEqual([(row["sequence"], row["status"]) for row in settled["turns"][:2]], [(10, "stopped"), (9, "failed")])
        self.assertEqual({row["can_approve"] for row in settled["turns"]}, {False})
        body = {**body, "turn_id": bridge.uuid.uuid4().hex, "after": 10,
                "text": "x" * (bridge.Continuations.text_limit - 2)}
        _, events = self.request("POST", remote + "/gui-continuations", body, token=phone, shared=True)
        self.assertEqual(events[-1]["type"], "done")
        _, history = self.request("POST", remote + "/gui-history", {"receipt": receipt, "after": 10},
                                  token=phone, shared=True)
        overflow, = history["continuations"]
        self.assertEqual((overflow["status"], overflow["assistant_text"]), ("overflow", ""))
        self.assertEqual(self.gui_activity(share, phone)["turns"][0]["status"], "completed")

    def test_gui_activity_caps_waiters_and_rechecks_revocation(self):
        self.start_host()
        self.share()
        device, phone = self.pair()
        _, observer = self.pair()
        sessions = []
        for index in range(5):
            sid = self.session()
            self.assertEqual(self.request("POST", sid + "/turns", {"text": f"test {index}"}, token=self.token)[0], 200)
            _, published = self.request("POST", sid + "/gui-share", token=self.token)
            sessions.append((sid, published["session"]))
        fifth = sessions[-1][1]
        path = f"/v1/sessions/{fifth['session_id']}/gui-activity"
        body = {"receipt": fifth["receipt"]}
        revision = self.gui_activity(fifth, phone)["revision"]
        for payload in ({}, {**body, "known": "A" * 64}, {**body, "known": None}, {**body, "wait_ms": True},
                        {**body, "wait_ms": -1}, {**body, "wait_ms": 15_001}, {**body, "after": 0}):
            self.assertEqual(self.request("POST", path, payload, token=phone, shared=True)[0], 400)
        self.assertEqual(self.request("POST", path, body, token=self.token)[0], 403)
        self.assertEqual(self.request("POST", path, body, token=self.token, shared=True)[0], 401)
        self.assertEqual(self.request("POST", path, body, token=body["receipt"], shared=True)[0], 401)
        self.assertEqual(self.request("POST", path, {**body, "receipt": sessions[0][1]["receipt"]},
                                      token=phone, shared=True)[0], 404)
        self.assertEqual(self.gui_activity(fifth, phone, known="0" * 64, wait_ms=15_000)["revision"], revision)
        with ExitStack() as clients:
            waits = [clients.enter_context(self.wait_gui_activity(share, phone, revision)) for _, share in sessions[:4]]
            duplicate = {"receipt": sessions[0][1]["receipt"], "known": revision, "wait_ms": 15_000}
            first = f"/v1/sessions/{sessions[0][1]['session_id']}/gui-activity"
            self.assertEqual(self.request("POST", first, duplicate, token=phone, shared=True)[0], 429)
            status, busy = self.request("POST", path, {**body, "known": revision, "wait_ms": 15_000},
                                        token=phone, shared=True)
            self.assertEqual((status, busy["code"]), (429, "gui_activity_busy"))
            self.assertEqual(self.gui_activity(fifth, phone)["revision"], revision)
            with self.wait_gui_activity(fifth, observer, revision) as also_waiting:
                self.assertEqual(self.command("device_revoke", deviceId=device), {})
                for waiting in waits:
                    status, denied = self.receive_gui_activity(waiting)
                    self.assertEqual((status, denied["code"]), (401, "unauthorized"))
                self.assertTrue(self.request("DELETE", sessions[-1][0] + "/gui-share", token=self.token)[1]["ok"])
                status, revoked = self.receive_gui_activity(also_waiting)
                self.assertEqual((status, revoked["code"]), (404, "gui_share_unavailable"))
        share = sessions[0][1]
        with self.wait_gui_activity(share, observer, revision):
            pass
        deadline = time.monotonic() + 2
        while True:
            status, page = self.request("POST", first, {**duplicate, "wait_ms": 50}, token=observer, shared=True)
            if status != 429:
                break
            self.assertLess(time.monotonic(), deadline, "disconnected request kept its wait slot")
            time.sleep(.03)
        self.assertEqual((status, page["revision"]), (200, revision))
        with self.wait_gui_activity(share, observer, revision) as shared_close:
            self.command("share_stop")
            try:
                status, revoked = self.receive_gui_activity(shared_close)
            except (http.client.RemoteDisconnected, ConnectionResetError):
                pass
            else:
                self.assertEqual((status, revoked["code"]), (404, "gui_share_unavailable"))

    def test_shared_auth_workspaces_and_revocation(self):
        self.assertIsNone(self.start_host()["lastEndpoint"])
        self.share()
        sid = self.session()
        self.assertEqual(self.request("GET", sid, token=self.token)[0], 200)
        self.assertEqual(self.request("GET", sid, token=self.token, shared=True)[0], 401)
        self.assertEqual(self.request("GET", sid, shared=True)[0], 401)
        ident, token = self.pair()
        self.assertEqual(self.request("GET", sid, token=token, shared=True)[0], 200)
        self.assertEqual(self.request("GET", "/v1/workspaces", token=token, shared=True)[1]["workspaces"], [str(self.work)])
        outside = self.root / "outside"
        outside.mkdir()
        self.assertEqual(self.request("POST", "/v1/sessions", {"harness": "fake", "cwd": str(outside)},
                                      token=token, shared=True)[0], 400)
        for path, headers in ((sid, {"Host": "fiction.invalid"}), (sid, {"Origin": "http://fiction.invalid"}),
                              ("http://fiction.invalid" + sid, {}), ("//fiction.invalid" + sid, {})):
            self.assertEqual(self.request("GET", path, token=token, shared=True, headers=headers)[0], 400)
        device, = self.command("devices_list")["devices"]
        self.assertEqual(device["id"], ident)
        self.assertEqual(device["name"], "测试手机")
        self.assertIs(type(device["created_at"]), int)
        self.assertEqual(self.command("device_revoke", deviceId=ident), {})
        self.assertEqual(self.command("device_revoke", deviceId=ident, ok=False)["code"], "device_not_found")
        self.assertEqual(self.request("GET", sid, token=token, shared=True)[0], 401)
        self.assertEqual(self.request("GET", sid, token=self.token)[0], 200)

    def test_share_stop_closes_sockets_and_preserves_in_flight_turn(self):
        self.start_host()
        endpoint = self.share()
        _, token = self.pair()
        sid = self.session()
        fields = {"Content-Type": "application/json", "Authorization": "Bearer " + token}
        with closing(socket.create_connection((self.shared, self.share_port), timeout=5)) as idle, \
                closing(http.client.HTTPConnection(self.shared, self.share_port, timeout=5)) as share:
            idle.sendall(b"GET /v1/workspaces HTTP/1.1\r\nHost: ")
            share.request("POST", sid + "/turns", json.dumps({"text": "slow sharing test"}), fields)
            with share.getresponse() as response:
                turn = response.getheader("X-Ox-Turn-Id")
                self.assertRegex(turn, r"^[a-f0-9]{32}$")
                self.assertEqual(json.loads(response.readline())["type"], "session")
                self.assertEqual(self.request("POST", sid + "/compact", {}, token=self.token)[0], 409)
                self.assertEqual(self.command("share_stop"), {"endpoint": None, "lastEndpoint": endpoint})
                self.assertEqual(idle.recv(1), b"")
                self.assertNotIn(b'"type": "done"', response.read())
        with self.assertRaises(ConnectionRefusedError):
            socket.create_connection((self.shared, self.share_port), timeout=1).close()
        status, replay = self.request("GET", f"{sid}/turns/{turn}?after=0", token=self.token)
        self.assertEqual(status, 200)
        self.assertEqual(replay[-1]["text"], "fake:slow sharing test")
        self.assertEqual(replay[-1]["type"], "done")
        self.assertEqual(self.share(), endpoint)
        self.assertEqual(self.request("GET", sid, token=token, shared=True)[0], 200)

    def test_gui_share_resumes_original_session_and_limits_history_to_publication(self):
        self.start_host()

        def owner(method, path, body=None, **kwargs):
            return self.request(method, path, body, token=self.token, **kwargs)

        config = {"harness": "fake", "model": "原模型", "agent": "原角色",
                  "system": "仅本机的角色设定", "permission_mode": "原权限"}
        status, created = owner("POST", "/v1/sessions", config)
        self.assertEqual(status, 201)
        real_id = created["session"]["session_id"]
        sid = f"/v1/sessions/{real_id}"
        publication = sid + "/gui-share"
        desk_history = sid + "/continuations"
        empty_status = {"ok": True, "share": None}
        self.assertEqual(owner("GET", publication), (200, empty_status))
        self.assertEqual(self.request("GET", publication)[0], 401)
        self.assertEqual(owner("POST", publication)[1]["code"], "gui_sharing_inactive")
        self.share()
        _, device = self.pair()

        def phone(method, path, body=None, **kwargs):
            return self.request(method, path, body, token=device, shared=True, **kwargs)

        self.assertEqual(phone("GET", "/v1/gui-shares")[1], {"ok": True, "sessions": []})
        self.assertEqual(self.request("GET", "/v1/gui-shares", shared=True)[0], 401)
        self.assertEqual(owner("POST", publication)[1]["code"], "gui_session_not_ready")
        self.assertEqual(phone("GET", publication)[0], 403)
        self.assertEqual(self.request("GET", publication, token=device)[0], 403)
        self.assertEqual(phone("POST", publication)[1]["code"], "local_owner_required")
        self.assertEqual(owner("POST", sid + "/turns", {"text": "桌面原有消息"})[0], 200)
        self.assertEqual(phone("GET", sid)[0], 200)
        desktop_turn = bridge.uuid.uuid4().hex
        private = {"turn_id": desktop_turn, "text": "仅本机的账本首轮", "after": 0}
        self.assertEqual(owner("POST", desk_history, private)[0], 200)
        _, viewing = owner("POST", f"{sid}/turns/{desktop_turn}/watch")

        recent = [{"role": "user", "text": "桌面可见的原问"},
                  {"role": "assistant", "text": "桌面可见的原答"}]
        for invalid in ([recent[1], recent[0]],
                        [{**recent[0], "path": "/not-for-share"}, recent[1]],
                        [*recent] * 7,
                        [{**recent[0], "text": "字" * 8192}, recent[1]]):
            self.assertEqual(owner("POST", publication, {"recent_messages": invalid})[0], 400)
        status, published = owner("POST", publication, {"title": "研发对话", "recent_messages": recent})
        self.assertEqual(status, 201)
        share = published["session"]
        self.assertEqual(set(share), {"session_id", "harness", "model", "title", "receipt", "after",
                                      "expires_in", "recent_message_count", "supports_attachments", "supports_turn_replay",
                                      "supports_attachment_read", "supports_approvals"})
        self.assertIs(share["supports_approvals"], False)
        self.assertEqual(share["recent_message_count"], 2)
        self.assertEqual((share["harness"], share["model"], share["title"], share["after"], share["expires_in"]),
                         ("fake", "原模型", "研发对话", 1, 900))
        alias, receipt = share["session_id"], share["receipt"]
        owner_status = owner("GET", publication, headers={"X-Ox-Expected-Native-Session": real_id})[1]
        self.assertEqual(set(owner_status), {"ok", "share"})
        self.assertTrue(owner_status["ok"])
        self.assertEqual(set(owner_status["share"]), {"title", "expires_in", "recent_message_count"})
        self.assertEqual(owner_status["share"]["recent_message_count"], 2)
        self.assertEqual(owner_status["share"]["title"], "研发对话")
        self.assertTrue(0 < owner_status["share"]["expires_in"] <= 900)
        self.assertEqual(owner("GET", publication, headers={"X-Ox-Expected-Native-Session": "other-native"})[1],
                         empty_status)
        self.assertEqual(owner("GET", publication, headers={"X-Ox-Expected-Native-Session": "invalid native"})[0], 400)
        self.assertEqual(self.request("GET", publication, token=self.token, shared=True)[0], 401)
        self.assertEqual(self.request("GET", publication, token=device)[0], 401)
        self.assertEqual(phone("GET", publication)[0], 404)
        self.assertRegex(alias, r"^oxg_[a-f0-9]{32}$")
        self.assertRegex(receipt, r"^[-_A-Za-z0-9]{43}$")
        discovered, = phone("GET", "/v1/gui-shares")[1]["sessions"]
        self.assertLessEqual(discovered["expires_in"], share["expires_in"])
        self.assertEqual({k: v for k, v in discovered.items() if k != "expires_in"},
                         {k: v for k, v in share.items() if k != "expires_in"})
        remote = f"/v1/sessions/{alias}"
        history = remote + "/gui-history"
        chat = remote + "/gui-continuations"
        self.assertEqual(phone("GET", sid)[0], 404)
        self.assertEqual(phone("GET", desk_history)[0], 404)
        self.assertEqual(phone("GET", remote)[0], 404)
        self.assertEqual(phone("POST", "/v1/watch", {"code": viewing["code"], "after": 0})[0], 200)
        self.assertEqual(owner("POST", history, {"receipt": receipt, "after": 0})[0], 403)
        _, empty = phone("POST", history, {"receipt": receipt, "after": 0})
        self.assertEqual(empty, {"ok": True, "session_id": alias, "harness": "fake", "after": 1,
                                 "retained_after": 1, "next_after": 1, "has_more": False,
                                 "continuations": [], "recent_messages": recent})
        self.assertEqual(phone("POST", history, {"receipt": "0" * 43, "after": 0})[1]["code"], "gui_share_unavailable")
        self.assertNotIn("recent_messages", phone("POST", history, {"receipt": receipt, "after": 1})[1])
        turn = bridge.uuid.uuid4().hex
        prompt = {"receipt": receipt, "text": "手机继续第一轮", "turn_id": turn, "after": 1}
        self.assertEqual(phone("POST", chat, {**prompt, "interactive_permissions": True})[1]["code"],
                         "gui_approvals_unsupported")
        for field in ("cwd", "model", "agent", "system", "permission_mode", "terminal_sync"):
            with self.subTest(field=field):
                self.assertEqual(phone("POST", chat, {**prompt, field: "override"})[0], 400)
        status, events = phone("POST", chat, prompt, expected_turn=turn)
        self.assertEqual(status, 200)
        self.assertEqual(events[-1]["text"], "fake:手机继续第一轮")
        self.assertEqual([item["event_seq"] for item in events], list(range(1, len(events) + 1)))
        for event in events:
            self.assertEqual(event["session_id"], alias)
            self.assertLessEqual(set(event), {"type", "session_id", "event_seq", "state", "text", "name", "is_error"})
        tool_events = [event for event in events if event["type"] in ("tool_call", "tool_result")]
        self.assertEqual([(event["type"], event["name"], event.get("is_error")) for event in tool_events],
                         [("tool_call", "echo", None), ("tool_result", "echo", False)])
        self.assertEqual(phone("POST", chat, prompt, expected_turn=turn), (status, events))
        self.assertEqual(phone("POST", chat, {**prompt, "text": "冲突"})[1]["code"], "continuation_conflict")

        self.assertEqual(owner("POST", desk_history, {"turn_id": bridge.uuid.uuid4().hex,
                                                     "text": "仅本机的账本中间轮", "after": 2})[0], 200)
        second = {**prompt, "turn_id": bridge.uuid.uuid4().hex, "text": "手机继续第二轮"}
        self.assertEqual(phone("POST", chat, second)[1]["code"], "continuation_changed")
        self.assertEqual(phone("POST", chat, {**second, "after": 3})[0], 200)
        _, page = phone("POST", history, {"receipt": receipt, "after": 0})
        self.assertEqual((page["after"], page["retained_after"], page["next_after"], page["has_more"]), (4, 1, 4, False))
        self.assertEqual([(row["seq"], row["status"], row["assistant_text"]) for row in page["continuations"]],
                         [(2, "completed", "fake:手机继续第一轮"), (4, "completed", "fake:手机继续第二轮")])
        self.assertNotIn("仅本机", json.dumps(page, ensure_ascii=False))
        self.assertEqual(page["recent_messages"], recent)
        _, owner_page = owner("GET", desk_history)
        self.assertNotIn("recent_messages", owner_page)
        self.assertEqual([row["seq"] for row in owner_page["continuations"]], [1, 2, 3, 4])
        self.assertTrue(all("activity" not in row for row in page["continuations"]))
        self.assertEqual(owner_page["continuations"][1], {
            **page["continuations"][0], "activity": [{"kind": "tool", "name": "echo", "status": "completed"}],
        })
        original, = json.loads((self.state / "sessions.json").read_text())["sessions"]
        self.assertNotIn("桌面可见", json.dumps(original, ensure_ascii=False))
        self.assertEqual({key: original[key] for key in config}, config)
        self.assertEqual((original["cwd"], original["native"], original["terminal_sync"], original["turn_count"]),
                         (str(self.work), real_id, False, 5))

        repeated = owner("POST", publication, {"title": "研发对话", "recent_messages": recent})[1]["session"]
        self.assertEqual((repeated["session_id"], repeated["receipt"]), (alias, receipt))
        self.assertLessEqual(repeated["expires_in"], owner_status["share"]["expires_in"])
        self.assertEqual(phone("POST", history, {"receipt": receipt, "after": 0})[0], 200)
        replacement = owner("POST", publication, {"title": "研发对话"})[1]["session"]
        self.assertNotEqual(replacement["session_id"], alias)
        self.assertEqual(phone("POST", history, {"receipt": receipt, "after": 0})[0], 404)
        new_history = f"/v1/sessions/{replacement['session_id']}/gui-history"
        new_page = phone("POST", new_history, {"receipt": replacement["receipt"], "after": 0})[1]
        self.assertEqual(new_page["continuations"], [])
        self.assertNotIn("recent_messages", new_page)
        self.assertEqual(owner("DELETE", publication), (200, {"ok": True}))
        self.assertEqual(owner("GET", publication), (200, empty_status))
        self.assertEqual(phone("GET", "/v1/gui-shares")[1]["sessions"], [])
        self.assertEqual(phone("GET", sid)[0], 404)
        self.assertEqual(owner("GET", sid)[0], 200)

    def test_gui_attachment_reaches_original_cli_once(self):
        fixture_bin = self.root / "bin"
        fixture_bin.mkdir()
        cli = fixture_bin / "claude"
        cli.write_text(f"#!{sys.executable}\n" + r"""
import hashlib
import json
import sys
from pathlib import Path

args = sys.argv
flag = "--resume" if "--resume" in args else "--session-id"
native = args[args.index(flag) + 1]
prompt = args[-1]
answer = "ready"
if prompt.startswith("Read this file"):
    assert flag == "--resume"
    path = Path(prompt.splitlines()[-1].split(": ", 1)[1])
    answer = hashlib.sha256(path.read_bytes()).hexdigest()
    with (Path(__file__).resolve().parent.parent / "attachment-calls").open("a") as trace:
        trace.write(native + "\n")
print(json.dumps({"type": "system", "subtype": "init", "session_id": native}), flush=True)
print(json.dumps({"type": "result", "session_id": native, "result": answer, "is_error": False}), flush=True)
""")
        cli.chmod(0o700)
        self.start_host(fixture_bin=fixture_bin)
        self.share()
        _, device = self.pair()

        def owner(method, path, body=None):
            return self.request(method, path, body, token=self.token)

        _, created = owner("POST", "/v1/sessions", {"harness": "claude"})
        sid = "/v1/sessions/" + created["session"]["session_id"]
        _, initialized = owner("POST", sid + "/turns", {"text": "ready"})
        self.assertEqual(initialized[-1]["type"], "done")
        native = initialized[-1]["native_session"]
        _, published = owner("POST", sid + "/gui-share", {"title": "Shared project"})
        share = published["session"]
        self.assertIs(share["supports_attachments"], True)
        alias = share["session_id"]
        remote = f"/v1/sessions/{alias}"
        data = ("样稿\n".encode() + b"\0\x81\x0A") * 9000
        digest = hashlib.sha256(data).hexdigest()
        turn_id = bridge.uuid.uuid4().hex
        source = hashlib.sha256((alias + "\0" + turn_id).encode()).hexdigest()
        name, mime, kind = "样稿.txt", "application/octet-stream", "file"
        key = bridge.Bridge.upload_id(digest, mime, kind, name, source)
        manifest = {"id": key, "name": name, "mime": mime, "kind": kind, "bytes": len(data),
                    "sha256": digest, "source": source}
        payload = {"receipt": share["receipt"], "turn_id": turn_id, "after": share["after"],
                   "text": "Read this file", "attachment": manifest}

        def frame(body, asset):
            prefix = json.dumps(body, ensure_ascii=False).encode()
            return prefix + asset, {"Content-Type": "application/octet-stream", "X-Ox-Input-Bytes": str(len(prefix))}

        def phone(body, asset=data, token=device, expected_turn=None):
            wire, headers = frame(body, asset)
            return self.request("POST", remote + "/gui-continuations", wire, token=token, shared=True,
                                headers=headers, expected_turn=expected_turn)

        self.assertEqual(phone(payload, token=None)[0], 401)
        self.assertEqual(phone(dict(payload, receipt=bridge.secrets.token_urlsafe(32)))[0], 404)
        self.assertEqual(phone(dict(payload, turn_id=bridge.uuid.uuid4().hex))[1]["code"], "gui_attachment_invalid")
        self.assertEqual(phone(payload, data[:-1] + b"?")[1]["code"], "gui_attachment_invalid")
        attachments = self.work / ".ox-attachments"
        self.assertFalse(attachments.exists())
        attachments.write_text("directory temporarily unavailable")
        self.assertEqual(phone(payload)[1]["code"], "gui_attachment_storage")
        self.assertFalse((self.root / "attachment-calls").exists())
        attachments.unlink()
        status, result = phone(payload, expected_turn=turn_id)
        self.assertEqual(status, 200)
        self.assertEqual((result[-1]["type"], result[-1]["text"]), ("done", digest))
        self.assertTrue(all(event["session_id"] == alias for event in result))
        self.assertEqual(phone(payload), (200, result))
        self.assertEqual((self.root / "attachment-calls").read_text().splitlines(), [native])
        self.assertEqual(phone(dict(payload, text="Read this file again"))[1]["code"], "continuation_conflict")
        self.assertEqual(self.request("GET", sid + f"/attachments/{key}", token=device, shared=True)[0], 404)
        _, history = owner("GET", sid + "/continuations?after=0")
        row, = history["continuations"]
        self.assertEqual((row["turn_id"], row["user_text"], row["assistant_text"]), (turn_id, "Read this file", digest))
        file_receipt = {field: value for field, value in manifest.items() if field != "source"}
        local_file = f".ox-attachments/{sid.rsplit('/', 1)[-1]}/{key}/input.txt"
        self.assertEqual(row["attachment"], dict(file_receipt, file=local_file))
        self.assertEqual((self.work / local_file).read_bytes(), data)
        _, already_received = owner("GET", sid + f"/continuations?after={row['seq']}")
        self.assertEqual(already_received["continuations"], [])
        restored, = already_received["received_attachments"]
        self.assertEqual(restored, {
            "seq": row["seq"], "turn_id": turn_id,
            "user_digest": hashlib.sha256(b"user\0Read this file").hexdigest(),
            "attachment": row["attachment"],
        })
        _, remote_page = self.request("POST", remote + "/gui-history", {"receipt": share["receipt"], "after": 0},
                                      token=device, shared=True)
        self.assertEqual(remote_page["continuations"], [dict(row, attachment=file_receipt)])
        requested = {"receipt": share["receipt"], "turn_id": turn_id, "attachment_id": key}
        read_path = remote + "/gui-attachment"
        self.assertEqual(self.request("POST", read_path, requested, shared=True)[0], 401)
        self.assertEqual(owner("POST", read_path, requested)[0], 403)
        self.assertEqual(self.request("POST", read_path, dict(requested, attachment_id="0" * 64),
                                      token=device, shared=True)[0], 404)
        self.assertEqual(self.request("POST", read_path, requested, token=device, shared=True,
                                      expected_sha256=digest), (200, data))
        materialized = self.work / local_file
        materialized.write_bytes(b"?" + data[1:])
        status, mismatch = self.request("POST", read_path, requested, token=device, shared=True)
        self.assertEqual((status, mismatch["code"]), (409, "gui_attachment_changed"))
        materialized.unlink()
        outside = self.root / "outside-workspace.txt"
        outside.write_bytes(data)
        materialized.symlink_to(outside)
        self.assertEqual(self.request("POST", read_path, requested, token=device, shared=True)[0], 409)
        materialized.unlink()
        materialized.write_bytes(data)
        _, remote_caught_up = self.request("POST", remote + "/gui-history",
                                           {"receipt": share["receipt"], "after": row["seq"]}, token=device, shared=True)
        self.assertNotIn("received_attachments", remote_caught_up)

        new_id = bridge.uuid.uuid4().hex
        new_source = hashlib.sha256((alias + "\0" + new_id).encode()).hexdigest()
        new_key = bridge.Bridge.upload_id(digest, mime, kind, name, new_source)
        new_manifest = dict(manifest, id=new_key, source=new_source)
        new_payload = dict(payload, turn_id=new_id, after=row["seq"], attachment=new_manifest)
        wire, headers = frame(new_payload, data)
        with closing(http.client.HTTPConnection(self.shared, self.share_port, timeout=5)) as upload:
            upload.putrequest("POST", remote + "/gui-continuations")
            for header, value in dict(headers, Authorization="Bearer " + device).items():
                upload.putheader(header, value)
            upload.putheader("Content-Length", str(len(wire)))
            upload.endheaders(wire[:-4096])
            self.assertEqual(owner("DELETE", sid + "/gui-share")[0], 200)
            upload.send(wire[-4096:])
            with upload.getresponse() as response:
                self.assertEqual(response.status, 404)
        self.assertEqual((self.root / "attachment-calls").read_text().splitlines(), [native])
        self.assertEqual(owner("GET", sid + f"/attachments/{new_key}")[0], 404)

        # Host restart restores both the original continuation and its upload receipt.
        self.close_host(self.proc)
        self.start_host(fixture_bin=fixture_bin)
        self.assertEqual(owner("GET", sid + "/continuations?after=0")[1]["continuations"], [row])
        self.share()
        _, next_share = owner("POST", sid + "/gui-share", {"title": "New share"})
        next_share = next_share["session"]
        status, new_page = self.request("POST", f"/v1/sessions/{next_share['session_id']}/gui-history",
                                        {"after": 0, "receipt": next_share["receipt"]}, token=device, shared=True)
        self.assertEqual(status, 200)
        self.assertEqual(new_page["continuations"], [])
        replay = {"receipt": next_share["receipt"], "turn_id": turn_id}
        self.assertEqual(self.request("POST", f"/v1/sessions/{next_share['session_id']}/gui-replay",
                                      replay, token=device, shared=True)[0], 404)
        self.assertEqual(self.request("POST", f"/v1/sessions/{next_share['session_id']}/gui-attachment",
                                      dict(requested, receipt=next_share["receipt"]),
                                      token=device, shared=True)[0], 404)

    def test_revoke_gui_share_stops_public_stream_without_stopping_desktop_turn(self):
        self.start_host()
        self.share()
        _, device = self.pair()
        sid = self.session()
        publication = sid + "/gui-share"
        self.assertEqual(self.request("POST", sid + "/turns", {"text": "ready"}, token=self.token)[0], 200)
        _, publication_result = self.request("POST", publication, token=self.token)
        share = publication_result["session"]
        turn_id = bridge.uuid.uuid4().hex
        prompt = {"receipt": share["receipt"], "after": share["after"], "turn_id": turn_id, "text": "slow GUI chat"}
        headers = {"Content-Type": "application/json", "Authorization": "Bearer " + device}
        with closing(http.client.HTTPConnection(self.shared, self.share_port, timeout=5)) as conn:
            conn.request("POST", f"/v1/sessions/{share['session_id']}/gui-continuations", json.dumps(prompt), headers)
            with conn.getresponse() as response:
                self.assertEqual(response.getheader("X-Ox-Turn-Id"), turn_id)
                self.assertEqual(json.loads(response.readline())["session_id"], share["session_id"])
                self.assertEqual(self.request("DELETE", publication, token=self.token)[0], 200)
                self.assertNotIn(b'"type": "done"', response.read())
        _, events = self.request("GET", f"{sid}/turns/{turn_id}?after=0", token=self.token)
        self.assertEqual((events[-1]["type"], events[-1]["text"]), ("done", "fake:slow GUI chat"))

    def test_running_gui_share_can_be_rediscovered_and_resumed_after_disconnect(self):
        fixture_bin = self.root / "bin"
        fixture_bin.mkdir()
        cli = fixture_bin / "claude"
        cli.write_text(f"#!{sys.executable}\n" + r"""
import json
import sys
import time
from pathlib import Path

root = Path(__file__).resolve().parent.parent
prompt = sys.argv[-1]
native_flag = "--resume" if "--resume" in sys.argv else "--session-id"
sid = sys.argv[sys.argv.index(native_flag) + 1]
print(json.dumps({"type": "system", "subtype": "init", "session_id": sid}), flush=True)
if prompt == "mobile continuation":
    with (root / "mobile-calls").open("a") as calls:
        calls.write("one\n")
    print(json.dumps({"type": "stream_event", "event": {"type": "content_block_delta",
                     "delta": {"type": "text_delta", "text": "partial answer"}}}), flush=True)
    deadline = time.monotonic() + 12
    while not (root / "allow-finish").exists():
        if time.monotonic() >= deadline:
            raise TimeoutError("fixture did not receive release")
        time.sleep(.01)
print(json.dumps({"type": "result", "session_id": sid,
                  "result": "finished " + prompt, "is_error": False}), flush=True)
""")
        cli.chmod(0o700)
        self.start_host(fixture_bin=fixture_bin)
        self.share()
        _, token = self.pair()
        self.addCleanup((self.root / "allow-finish").touch)
        _, created = self.request("POST", "/v1/sessions", {"harness": "claude", "model": "fixture-model"},
                                  token=self.token)
        sid = "/v1/sessions/" + created["session"]["session_id"]
        _, initialized = self.request("POST", sid + "/turns", {"text": "ready"}, token=self.token)
        self.assertEqual(initialized[-1]["type"], "done")
        _, private = self.request("POST", sid + "/continuations", {
            "turn_id": bridge.uuid.uuid4().hex, "after": 0, "text": "private desktop note",
        }, token=self.token)
        self.assertEqual(private[-1]["type"], "done")
        unrelated = self.session()
        self.assertEqual(self.request("POST", unrelated + "/turns", {"text": "unpublished"},
                                      token=self.token)[1][-1]["type"], "done")
        _, published = self.request("POST", sid + "/gui-share", {"title": "Shared project"}, token=self.token)
        share = published["session"]
        remote = f"/v1/sessions/{share['session_id']}"
        headers = {"Content-Type": "application/json", "Authorization": "Bearer " + token}
        submit = {"receipt": share["receipt"], "turn_id": bridge.uuid.uuid4().hex,
                  "after": share["after"], "text": "mobile continuation"}

        def read_progress(response):
            self.assertEqual(response.getheader("X-Ox-Turn-Id"), submit["turn_id"])
            seen = []
            for _ in range(8):
                line = response.readline()
                if not line.strip():
                    continue
                row = json.loads(line)
                seen.append(row)
                if row["type"] == "text":
                    self.assertEqual(row["text"], "partial answer")
                    return seen
            self.fail("fixture did not emit the gated text")

        with closing(http.client.HTTPConnection(self.shared, self.share_port, timeout=5)) as conn:
            conn.request("POST", remote + "/gui-continuations", json.dumps(submit), headers)
            with conn.getresponse() as response:
                first_events = read_progress(response)
        self.assertFalse((self.root / "allow-finish").exists())
        denied = self.request("GET", "/v1/gui-shares", shared=True)
        self.assertEqual(denied[0], 401)
        status, listed = self.request("GET", "/v1/gui-shares", token=token, shared=True)
        self.assertEqual(status, 200)
        self.assertEqual(len(listed["sessions"]), 1)
        active, = listed["sessions"]
        self.assertEqual({k: v for k, v in active.items() if k != "expires_in"},
                         {k: v for k, v in {**share, "after": 2}.items() if k != "expires_in"})
        self.assertLessEqual(active["expires_in"], share["expires_in"])
        lookup = {"receipt": active["receipt"], "after": 0}
        status, page = self.request("POST", remote + "/gui-history", lookup, token=token, shared=True)
        self.assertEqual(status, 200)
        self.assertEqual((page["after"], page["next_after"], page["has_more"]), (2, 1, False))
        running, = page["continuations"]
        self.assertEqual((running["seq"], running["turn_id"], running["status"], running["user_text"],
                          running["assistant_text"], running["finished_at"]),
                         (2, submit["turn_id"], "running", "mobile continuation", "", None))
        self.assertEqual(self.request("POST", remote + "/gui-history", {**lookup, "receipt": "x" * 43},
                                      token=token, shared=True)[0], 404)
        competing = {**submit, "turn_id": bridge.uuid.uuid4().hex, "after": active["after"]}
        self.assertEqual(self.request("POST", remote + "/gui-continuations", competing,
                                     token=token, shared=True)[1]["code"], "session_busy")

        resume = {"receipt": share["receipt"], "turn_id": submit["turn_id"]}
        with closing(http.client.HTTPConnection(self.shared, self.share_port, timeout=5)) as conn:
            conn.request("POST", remote + "/gui-replay", json.dumps(resume), headers)
            with conn.getresponse() as response:
                replayed = read_progress(response)
                self.assertEqual(replayed, first_events)
                (self.root / "allow-finish").touch()
                replayed.extend(json.loads(line) for line in response.read().splitlines() if line.strip())
        self.assertEqual((replayed[-1]["type"], replayed[-1]["text"]),
                         ("done", "finished mobile continuation"))
        self.assertEqual(self.request("POST", remote + "/gui-continuations", submit, token=token,
                                      shared=True, expected_turn=submit["turn_id"]), (200, replayed))
        self.assertEqual(self.request("POST", remote + "/gui-replay", resume, token=token,
                                      shared=True, expected_turn=submit["turn_id"]), (200, replayed))
        self.assertEqual((self.root / "mobile-calls").read_text().splitlines(), ["one"])
        _, page = self.request("POST", remote + "/gui-history", lookup, token=token, shared=True)
        final, = page["continuations"]
        self.assertEqual((page["next_after"], final["turn_id"], final["status"], final["assistant_text"]),
                         (2, submit["turn_id"], "completed", "finished mobile continuation"))

    def test_gui_share_stop_reopen_preserves_receipts_and_hides_original_id(self):
        self.start_host()
        endpoint = self.share()
        _, token = self.pair()
        sid = self.session()
        self.assertEqual(self.request("POST", sid + "/turns", {"text": "ready"}, token=self.token)[0], 200)
        publication = sid + "/gui-share"
        share = self.request("POST", publication, token=self.token)[1]["session"]
        path = f"/v1/sessions/{share['session_id']}"
        headers = {"Content-Type": "application/json", "Authorization": "Bearer " + token}
        prompt = {"receipt": share["receipt"], "text": "slow GUI chat", "turn_id": bridge.uuid.uuid4().hex, "after": 0}
        with closing(http.client.HTTPConnection(self.shared, self.share_port, timeout=5)) as conn:
            conn.request("POST", path + "/gui-continuations", json.dumps(prompt), headers)
            with conn.getresponse() as response:
                self.assertEqual(response.getheader("X-Ox-Turn-Id"), prompt["turn_id"])
                self.assertEqual(json.loads(response.readline())["session_id"], share["session_id"])
                active, = self.request("GET", "/v1/gui-shares", token=token, shared=True)[1]["sessions"]
                self.assertEqual((active["session_id"], active["receipt"], active["after"]),
                                 (share["session_id"], share["receipt"], 1))
                self.assertEqual(self.request("GET", publication, token=self.token)[1]["share"]["title"], share["title"])
                _, running = self.request("POST", path + "/gui-history", {"receipt": share["receipt"], "after": 0},
                                          token=token, shared=True)
                self.assertEqual((running["after"], running["next_after"], running["continuations"][0]["status"]),
                                 (1, 0, "running"))
                self.assertEqual(self.command("share_stop"), {"endpoint": None, "lastEndpoint": endpoint})
                self.assertNotIn(b'"type": "done"', response.read())
        self.assertIsNone(self.request("GET", publication, token=self.token)[1]["share"])
        desk_replay = f"{sid}/turns/{prompt['turn_id']}?after=0"
        self.assertEqual(self.request("GET", desk_replay, token=self.token)[1][-1]["type"], "done")
        self.assertEqual(self.share(), endpoint)
        self.assertEqual(self.request("GET", "/v1/gui-shares", token=token, shared=True)[1]["sessions"], [])
        self.assertEqual(self.request("POST", path + "/gui-continuations", prompt, token=token, shared=True)[0], 404)
        self.close_host(self.proc)
        self.start_host()
        self.assertEqual(self.share(), endpoint)
        self.assertIsNone(self.request("GET", publication, token=self.token)[1]["share"])
        self.assertEqual(self.request("GET", sid, token=token, shared=True)[0], 404)
        self.assertEqual(self.request("GET", sid + "/continuations", token=self.token)[1]["next_after"], 1)

    def test_remembers_endpoint_and_fails_if_its_port_is_taken(self):
        self.start_host()
        endpoint = self.share()
        port = self.share_port
        self.assertEqual(self.share(), endpoint)
        self.assertEqual(self.command("share_start", address="127.0.0.3", port=0, ok=False)["code"], "share_already_active")
        self.command("share_stop")
        with closing(socket.socket(socket.AF_INET, socket.SOCK_STREAM)) as other:
            other.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            other.bind((self.shared, port))
            other.listen()
            self.assertEqual(self.command("share_start", address=self.shared, port=0, ok=False)["code"], "share_bind_failed")
            self.assertEqual(self.command("share_status"), {"endpoint": None, "lastEndpoint": endpoint})
            self.assertEqual(self.request("GET", "/v1/workspaces", token=self.token)[0], 200)
        receipt = self.state / "managed-sharing-endpoint"
        self.assertEqual(receipt.stat().st_mode & 0o777, 0o600)
        self.assertEqual(receipt.read_text(), endpoint + "\n")
        self.close_host(self.proc)
        self.assertEqual(self.start_host()["lastEndpoint"], endpoint)
        self.assertEqual(self.share(), endpoint)

    def test_stopping_share_invalidates_its_code_and_keeps_devices_and_ordinary_code(self):
        self.start_host()
        endpoint = self.share()
        ident, token = self.pair()
        old = self.command("pair_issue")["code"]
        self.command("share_stop")
        self.assertEqual(self.share(), endpoint)
        body = {"code": old, "name": "测试平板"}
        redeem = "/v1/pairing/redeem"
        self.assertEqual(self.request("POST", redeem, body, shared=True)[0], 403)
        self.assertEqual(self.request("GET", "/v1/workspaces", token=token, shared=True)[0], 200)
        only, = self.command("devices_list")["devices"]
        self.assertEqual(only["id"], ident)

        shared = self.command("pair_issue")["code"]
        ordinary = subprocess.run([
            sys.executable, str(ROOT / "ox-harness-bridge.py"), "--state-dir", str(self.state),
            "--token-file", str(self.token_file), "--pair-device",
        ], capture_output=True, check=True, text=True, timeout=5).stdout.strip()
        self.assertNotEqual(shared, ordinary)
        self.command("share_stop")
        self.assertEqual(self.share(), endpoint)
        self.assertEqual(self.request("POST", redeem, {"code": ordinary, "name": "测试平板"}, shared=True)[0], 201)

    def test_managed_restart_clears_a_code_left_by_an_interrupted_share(self):
        self.start_host()
        self.close_host(self.proc)
        pairing = bridge.DevicePairing(self.state, self.token)
        old = pairing.issue()
        with pairing.connection(write=True) as db:
            # 模拟旧版 Host 保存的配对记录。
            db.execute("DROP TABLE sharing_challenge")
            db.execute("""CREATE TABLE sharing_challenge (
                singleton INTEGER PRIMARY KEY CHECK(singleton = 1), nonce BLOB NOT NULL)""")
            db.execute("INSERT INTO sharing_challenge SELECT singleton, nonce FROM challenge")
        self.start_host()
        status, result = self.request("POST", "/v1/pairing/redeem", {"code": old, "name": "测试平板"})
        self.assertEqual((status, result["code"]), (403, "pairing_unavailable"))

    def test_stored_session_outside_new_workdir_is_not_shared(self):
        self.start_host()
        endpoint = self.share()
        _, token = self.pair()
        sid = self.session()
        self.close_host(self.proc)
        elsewhere = self.root / "different-work"
        elsewhere.mkdir()
        self.start_host(cwd=elsewhere)
        self.assertEqual(self.share(), endpoint)
        self.assertEqual(self.request("GET", sid, token=self.token)[0], 200)
        self.assertEqual(self.request("GET", sid, token=token, shared=True),
                         (403, {"ok": False, "code": "workspace_denied", "error": "workspace_denied"}))
        self.assertEqual(self.request("POST", sid + "/turns", {"text": "test"}, token=token, shared=True)[0], 403)

    def tailscale_cli(self, config=None):
        self.cli = self.root / "tailscale-fixture"
        self.cli.mkdir()
        self.dns = "host.example.ts.net"
        self.tailscale_config = config or {}
        (self.cli / "config.json").write_text(json.dumps(self.tailscale_config))
        (self.cli / "status.json").write_text(json.dumps({
            "BackendState": "Running",
            "Self": {"Online": True, "DNSName": self.dns + "."},
            "CertDomains": [self.dns],
        }))
        fixture = self.cli / "tailscale"
        fixture.write_text(f"#!{sys.executable}\n" + r"""
import json
import os
import signal
import sys
from pathlib import Path

directory = Path(__file__).parent
record = directory / "foreground.json"

def read(name):
    return json.loads((directory / name).read_text())

def is_running(pid):
    try:
        return Path(f"/proc/{pid}/stat").read_text().rsplit(") ", 1)[1][0] != "Z"
    except FileNotFoundError:
        return False

args = sys.argv[1:]
if args == ["status", "--json", "--peers=false"]:
    print(json.dumps(read("status.json")))
elif args == ["serve", "status", "--json"]:
    config = read("config.json")
    if record.is_file():
        live = read("foreground.json")
        if is_running(live["pid"]):
            layer = live["layer"]
            if (directory / "alter-target").exists():
                site, = layer["Web"].values()
                handler, = site["Handlers"].values()
                handler["Proxy"] = "http://127.0.0.1:1234"
            config.setdefault("Foreground", {})["fixture-managed"] = layer
    print(json.dumps(config))
else:
    command, https, path, target = args
    assert command == "serve" and https.startswith("--https=") and path.startswith("--set-path=/ox-")
    assert target.startswith("http://127.0.0.1:") and "OX_BRIDGE_TOKEN" not in os.environ
    port, mount = https.split("=", 1)[1], path.split("=", 1)[1]
    site = "host.example.ts.net:" + port
    layer = {"TCP": {port: {"HTTPS": True}}, "Web": {site: {"Handlers": {mount: {"Proxy": target}}}}}
    signal.signal(signal.SIGINT, lambda *_: sys.exit())
    temporary = record.with_suffix(".tmp")
    temporary.write_text(json.dumps({"pid": os.getpid(), "target": target, "layer": layer}))
    temporary.replace(record)
    while True:
        signal.pause()
""")
        fixture.chmod(0o700)
        return self.cli

    def serve_status(self):
        return json.loads(subprocess.check_output([self.cli / "tailscale", "serve", "status", "--json"], timeout=3))

    def serve_record(self):
        return json.loads((self.cli / "foreground.json").read_text())

    def tailscale_share(self, port=0):
        receipt = self.command("share_start_tailscale", port=port)
        endpoint = receipt.get("tailscaleEndpoint", receipt["endpoint"])
        self.assertEqual(receipt["lastTailscaleEndpoint"], endpoint)
        self.assertRegex(endpoint, rf"^https://{re.escape(self.dns)}(?::[0-9]+)?/ox-[0-9a-f]{{16}}$")
        self.tailscale_url = urllib.parse.urlsplit(endpoint)
        target = urllib.parse.urlsplit(self.serve_record()["target"])
        self.assertEqual((target.scheme, target.hostname), ("http", self.owner))
        self.assertNotEqual(target.port, self.port)
        return receipt

    @contextmanager
    def tailscale_response(self, method, path, body=None, *, login="phone@example.net", headers=None, token=None):
        target = urllib.parse.urlsplit(self.serve_record()["target"])
        with closing(http.client.HTTPConnection(target.hostname, target.port, timeout=5)) as conn:
            fields = {"Host": self.tailscale_url.netloc, "Content-Type": "application/json",
                      "Connection": "close", **(headers or {})}
            if login is not None:
                fields["Tailscale-User-Login"] = login
            if token is not None:
                fields["Authorization"] = "Bearer " + token
            conn.request(method, path, None if body is None else json.dumps(body), fields)
            with conn.getresponse() as response:
                yield response

    def tailscale_request(self, method, path, body=None, **kwargs):
        with self.tailscale_response(method, path, body, **kwargs) as response:
            return response.status, json.loads(response.read())

    def await_serve_cleanup(self):
        target = urllib.parse.urlsplit(self.serve_record()["target"])
        deadline = time.monotonic() + 3
        while True:
            inactive = self.serve_status() == self.tailscale_config
            if inactive:
                with closing(socket.socket()) as conn:
                    conn.settimeout(.1)
                    inactive = conn.connect_ex((target.hostname, target.port)) != 0
            if inactive:
                return
            if time.monotonic() >= deadline:
                self.fail("the foreground mapping or sharing listener is still active")
            time.sleep(.05)

    def test_tailscale_pairs_with_identity_and_remembers_transport(self):
        config = {"AllowFunnel": {"host.example.ts.net:443": True},
                  "Foreground": {"other": {"TCP": {"8443": {"HTTPS": True}}}}}
        fixture = self.tailscale_cli(config)
        self.start_host(fixture_bin=fixture)
        response, opened = self.request("POST", "/v1/sessions", {"harness": "fake", "terminal_sync": True},
                                        token=self.token)
        self.assertEqual(response, 201)
        route = "/v1/sessions/" + opened["session"]["session_id"]
        self.assertEqual(self.request("POST", route + "/turns", {"text": "Reference card"}, token=self.token)[0], 200)
        anchor = self.request("GET", route, token=self.token)[1]["session"].get("continuity_public_key")
        lan = self.share()
        status = self.tailscale_share()
        endpoint = status["tailscaleEndpoint"]
        self.assertEqual(status["endpoint"], lan)
        self.assertEqual(status["lastEndpoint"], lan)
        self.assertEqual(self.tailscale_url.port, 10000)
        self.assertEqual(self.command("share_start_tailscale", port=0), status)
        self.assertEqual(self.command("share_start", address=self.shared, port=0), status)
        self.assertEqual(self.command("share_start_tailscale", port=10443, ok=False)["code"], "share_already_active")
        issue = self.command("pair_issue_tailscale")
        self.assertRegex(issue["code"], "^[0-9]{6}$")
        self.assertEqual(issue["expiresInSeconds"], 300)
        body = {"code": issue["code"], "name": "Fixture phone"}
        redeem = "/v1/pairing/redeem"
        for _ in range(5):
            self.assertEqual(self.request("POST", redeem, body, shared=True)[0], 403)
        for login, headers in ((None, {}), ("", {}), ("other@example.net,phone@example.net", {}),
                               ("phone@example.net", {"Tailscale-Funnel-Request": "?1"})):
            response, result = self.tailscale_request("POST", redeem, body, login=login, headers=headers)
            self.assertEqual((response, result["code"]), (403, "tailscale_identity_required"))
        response, result = self.tailscale_request("POST", redeem, body, headers={"Host": "wrong.example.ts.net"})
        self.assertEqual((response, result["code"]), (400, "invalid_share_request"))
        response, result = self.tailscale_request("POST", redeem, body,
                                                  headers={"Origin": "http://" + self.tailscale_url.netloc})
        self.assertEqual((response, result["code"]), (400, "invalid_share_request"))
        response, result = self.tailscale_request("POST", redeem, body,
                                                  headers={"Origin": "https://" + self.tailscale_url.netloc})
        self.assertEqual(response, 201)
        device = result["device"]["id"]
        restricted = result["token"]
        self.assertEqual(self.tailscale_request("POST", redeem, body)[0], 403)
        self.assertEqual(self.tailscale_request("GET", "/v1/workspaces", token=self.token)[0], 401)
        self.assertEqual(self.tailscale_request("GET", "/v1/workspaces", token=restricted)[0], 200)
        nonce = "b" * 64
        proof_path = "/v1/host-identity?nonce=" + nonce
        if shutil.which("openssl"):
            self.assertIsNotNone(anchor)
            result, payload = self.tailscale_request("GET", proof_path, token=restricted)
            self.assertEqual(result, 200)
            message = f"ox-host-continuity-v1:{nonce}:{restricted}:{endpoint}".encode()
            self.assertTrue(valid_host_signature(anchor, payload["proof"], message))
            self.assertFalse(valid_host_signature(anchor, payload["proof"], message + b"/another-mount"))
        self.assertEqual(self.tailscale_request("GET", proof_path, token=restricted, login=None)[0], 403)
        self.command("device_revoke", deviceId=device)
        self.assertEqual(self.tailscale_request("GET", proof_path, token=restricted)[0], 401)
        self.assertEqual(self.tailscale_request("GET", "/v1/workspaces", token=restricted)[0], 401)
        pending = self.command("pair_issue_lan")["code"]
        stopped = self.command("share_stop_tailscale")
        self.await_serve_cleanup()
        self.assertEqual(stopped["endpoint"], lan)
        self.assertNotIn("tailscaleEndpoint", stopped)
        self.assertEqual(self.request("POST", redeem, {"code": pending, "name": "LAN fixture"}, shared=True)[0], 201)

        receipt = self.state / "managed-sharing-tailscale-endpoint"
        self.assertEqual(receipt.stat().st_mode & 0o777, 0o600)
        self.assertEqual(receipt.read_text(), endpoint + "\n")
        # Reopening first considers this project's last port, even if 443 becomes free.
        self.tailscale_config = {}
        (fixture / "config.json").write_text("{}")
        self.close_host(self.proc)
        restarted = self.start_host(fixture_bin=fixture)
        self.assertEqual((restarted["lastEndpoint"], restarted["lastTailscaleEndpoint"]), (lan, endpoint))
        self.assertEqual(self.tailscale_share()["endpoint"], endpoint)

    @unittest.skipUnless(shutil.which("openssl"), "requires OpenSSL for Host continuity")
    def test_terminal_turn_and_approval_resume_on_the_other_shared_route(self):
        fixture = self.tailscale_cli()
        cli = fixture / "codex"
        cli.write_text(f"#!{sys.executable}\n" + CODEX_FIXTURE)
        cli.chmod(0o700)
        self.start_host(fixture_bin=fixture)
        lan = self.share()
        _, lan_token = self.pair()
        tailscale = self.tailscale_share()["tailscaleEndpoint"]
        code = self.command("pair_issue_tailscale")["code"]
        status, device = self.tailscale_request("POST", "/v1/pairing/redeem", {"code": code, "name": "Tailnet fixture"})
        self.assertEqual(status, 201)
        tail_token = device["token"]
        self.assertNotEqual(lan_token, tail_token)

        status, opened = self.request("POST", "/v1/sessions", {
            "harness": "codex", "model": "fixture-model", "terminal_sync": True,
        }, token=self.token)
        self.assertEqual(status, 201)
        sid = "/v1/sessions/" + opened["session"]["session_id"]
        self.assertEqual(self.request("POST", sid + "/turns", {"text": "ready"}, token=self.token)[1][-1]["type"], "done")
        settings = self.request("GET", sid, token=lan_token, shared=True)[1]["session"]
        receipt = settings["terminal_settings"]["receipt"]
        self.assertTrue(settings["terminal_settings"]["interactive_permissions"])
        self.assertEqual(settings["cwd"], str(self.work))
        nonce = "d" * 64
        identity = "/v1/host-identity?nonce=" + nonce
        status, proof = self.request("GET", identity, token=lan_token, shared=True)
        key = settings["continuity_public_key"]
        self.assertEqual(status, 200)
        self.assertTrue(valid_host_signature(key, proof["proof"], f"ox-host-continuity-v1:{nonce}:{lan_token}:{lan}".encode()))

        prompt = {"text": "codex approval", "terminal_receipt": receipt, "interactive_permissions": True}
        request_id = bridge.uuid.uuid4().hex
        with closing(http.client.HTTPConnection(self.shared, self.share_port, timeout=5)) as conn:
            conn.request("POST", sid + "/turns", json.dumps(prompt), {
                "Content-Type": "application/json", "Authorization": "Bearer " + lan_token,
                "X-Ox-Turn-Request-Id": request_id,
            })
            with conn.getresponse() as response:
                self.assertEqual(response.status, 200)
                turn_id = response.getheader("X-Ox-Turn-Id")
                before = self.through_gui_event((json.loads(line) for line in response if line.strip()),
                                                "permission_request")
                self.assertIn("Codex ", [row.get("text") for row in before])
                self.assertEqual(self.command("share_stop_lan")["endpoint"], tailscale)
                self.assertNotIn(b'"type": "done"', response.read())
        with self.assertRaises(ConnectionRefusedError):
            socket.create_connection((self.shared, self.share_port), timeout=1).close()

        status, proof = self.tailscale_request("GET", identity, token=tail_token)
        self.assertEqual(status, 200)
        self.assertTrue(valid_host_signature(
            key, proof["proof"], f"ox-host-continuity-v1:{nonce}:{tail_token}:{tailscale}".encode()))
        self.assertFalse(valid_host_signature(
            key, proof["proof"], f"ox-host-continuity-v1:{nonce}:{lan_token}:{tailscale}".encode()))
        status, current = self.tailscale_request("GET", sid, token=tail_token)
        self.assertEqual(status, 200)
        current = current["session"]
        for field in ("cwd", "native_session", "model", "continuity_public_key"):
            self.assertEqual(current[field], settings[field])
        self.assertEqual(current["terminal_settings"]["receipt"], receipt)

        approval = before[-1]
        cursor = approval["event_seq"] - 1
        with self.tailscale_response("GET", f"{sid}/turn-requests/{request_id}?after={cursor}", token=tail_token) as response:
            self.assertEqual(response.status, 200)
            self.assertEqual(response.getheader("X-Ox-Turn-Id"), turn_id)
            resumed = (json.loads(line) for line in response if line.strip())
            self.assertEqual(next(resumed), approval)
            permission = f"{sid}/permissions/{approval['approval_id']}"
            choice = {"decision": "allow_once"}
            self.assertEqual(self.tailscale_request("POST", permission, choice, token=self.token)[0], 401)
            self.assertEqual(self.tailscale_request("POST", permission, choice, token=tail_token), (200, {"ok": True}))
            after = list(resumed)
        self.assertEqual([row["event_seq"] for row in after],
                         list(range(approval["event_seq"] + 1, approval["event_seq"] + 1 + len(after))))
        self.assertEqual([row["allowed"] for row in after if row["type"] == "permission_answered"], [True])
        self.assertEqual((after[-1]["type"], after[-1]["text"]), ("done", "Codex 回复"))
        with self.tailscale_response("GET", f"{sid}/turns/{turn_id}?after=0", token=tail_token) as response:
            self.assertEqual(response.status, 200)
            self.assertEqual(response.getheader("X-Ox-Turn-Id"), turn_id)
            self.assertEqual([json.loads(line) for line in response if line.strip()], before + after)
        saved, = json.loads((self.state / "sessions.json").read_text())["sessions"]
        self.assertEqual(saved["turn_count"], 2)

    @unittest.skipUnless(shutil.which("openssl"), "OpenSSL is required for Host identity")
    def test_gui_turn_and_approval_resume_on_linked_shared_route(self):
        fixture = self.tailscale_cli()
        cli = fixture / "codex"
        cli.write_text(f"#!{sys.executable}\n" + CODEX_FIXTURE)
        cli.chmod(0o700)
        self.start_host(fixture_bin=fixture)
        self.share()
        primary_id, primary = self.pair()
        _, observer = self.pair()
        endpoint = self.tailscale_share()["tailscaleEndpoint"]
        code = self.command("pair_issue_tailscale")["code"]
        status, device = self.tailscale_request("POST", "/v1/pairing/redeem", {"code": code, "name": "Alternate"})
        self.assertEqual(status, 201)
        alternate_id, alternate = device["device"]["id"], device["token"]
        self.assertNotEqual(primary, alternate)

        link = "/v1/gui-link"
        key = self.request("GET", link, token=primary, shared=True)[1]["continuity_public_key"]
        status, current = self.tailscale_request("GET", link, token=alternate)
        self.assertEqual((status, current["continuity_public_key"]), (200, key))
        nonce = "e" * 64
        status, proof = self.tailscale_request("GET", "/v1/host-identity?nonce=" + nonce, token=alternate)
        self.assertEqual(status, 200)
        self.assertTrue(valid_host_signature(key, proof["proof"],
                        f"ox-host-continuity-v1:{nonce}:{alternate}:{endpoint}".encode()))

        _, share = self.publish_approval_session("codex")
        path = f"/v1/sessions/{share['session_id']}"
        turn_id = bridge.uuid.uuid4().hex
        replay = {"receipt": share["receipt"], "turn_id": turn_id}
        body = {**replay, "after": share["after"], "text": "codex approval", "interactive_permissions": True}
        with self.gui_stream(path + "/gui-continuations", body, primary) as original:
            before = self.through_gui_event(original, "permission_request")
            approval = before[-1]
            choice = {**replay, "approval_id": approval["approval_id"], "decision": "allow_once"}
            self.assertEqual(self.tailscale_request("POST", path + "/gui-permission", choice, token=alternate)[0], 404)
            self.assertFalse(self.gui_activity(share, observer)["turns"][0]["can_approve"])
            with self.gui_stream(path + "/gui-replay", replay, observer) as observer_events:
                public = self.through_gui_event(observer_events, "permission")
            self.assertEqual(public[-1], {"type": "permission", "session_id": share["session_id"],
                                          "event_seq": approval["event_seq"], "approval_origin": "phone"})

            status, ticket = self.request("POST", link, {"alternate_id": alternate_id}, token=primary, shared=True)
            self.assertEqual(status, 200)
            invitation = {"link_ticket": ticket["link_ticket"]}
            status, rejected = self.tailscale_request("POST", link + "/accept", invitation, token=alternate, login=None)
            self.assertEqual((status, rejected["code"]), (403, "tailscale_identity_required"))
            self.assertEqual(self.tailscale_request("POST", link + "/accept", invitation, token=alternate),
                             (200, {"ok": True}))
            status, linked = self.tailscale_request("GET", link, token=alternate)
            self.assertEqual((status, linked["primary_id"], linked["alternate_id"]), (200, primary_id, alternate_id))
            pending = self.gui_activity(share, primary)
            self.assertEqual(self.tailscale_request("POST", path + "/gui-activity", {"receipt": share["receipt"]},
                                                    token=alternate), (200, pending))
            self.assertTrue(pending["turns"][0]["can_approve"])
            self.assertEqual(self.command("share_stop_lan")["endpoint"], endpoint)
            self.assertEqual(list(original), [])
        with self.assertRaises(ConnectionRefusedError):
            socket.create_connection((self.shared, self.share_port), timeout=1).close()

        with self.tailscale_response("POST", path + "/gui-replay", replay, token=alternate) as response:
            self.assertEqual((response.status, response.getheader("X-Ox-Turn-Id")), (200, turn_id))
            resumed = (json.loads(line) for line in response if line.strip())
            self.assertEqual(self.through_gui_event(resumed, "permission_request"), before)
            for _ in range(2):
                self.assertEqual(self.tailscale_request("POST", path + "/gui-permission", choice, token=alternate),
                                 (200, {"ok": True}))
            after = list(resumed)
        self.assertEqual([row["event_seq"] for row in before + after], list(range(1, len(before + after) + 1)))
        self.assertEqual([row.get("approval_id") for row in after if row["type"] == "permission_answered"],
                         [approval["approval_id"]])
        self.assertEqual((after[-1]["type"], after[-1]["text"]), ("done", "Codex 回复"))
        with self.tailscale_response("POST", path + "/gui-continuations", body, token=alternate) as response:
            self.assertEqual((response.status, response.getheader("X-Ox-Turn-Id")), (200, turn_id))
            received = [json.loads(line) for line in response if line.strip()]
        self.assertEqual(received, before[:-1] + [{"type": "permission_resolved", "session_id": share["session_id"],
                                                   "event_seq": approval["event_seq"]}] + after)
        saved, = json.loads((self.state / "sessions.json").read_text())["sessions"]
        self.assertEqual((saved["native"], saved["turn_count"]), ("codex-thread-fixture", 2))

    def test_tailscale_preflight_rejects_occupied_ports_and_unavailable_https(self):
        config = {"TCP": {"443": {"HTTP": True}},
                  "AllowFunnel": {"host.example.ts.net:8443": True},
                  "Foreground": {"other": {"Web": {"host.example.ts.net:10000": {"Handlers": {}}}}}}
        fixture = self.tailscale_cli(config)
        self.start_host(fixture_bin=fixture)
        for port in (0, 443, 8443, 10000):
            self.assertEqual(self.command("share_start_tailscale", port=port, ok=False)["code"],
                             "tailscale_port_unavailable")
        self.assertEqual(self.command("share_start_tailscale", port=True, ok=False)["code"], "invalid_request")
        status = {"BackendState": "Running", "Self": {"Online": True, "DNSName": self.dns + "."}}
        (fixture / "status.json").write_text(json.dumps(status))
        self.assertEqual(self.command("share_start_tailscale", port=4443, ok=False)["code"],
                         "tailscale_https_unavailable")
        status["BackendState"] = "NeedsLogin"
        (fixture / "status.json").write_text(json.dumps(status))
        self.assertEqual(self.command("share_start_tailscale", port=4443, ok=False)["code"], "tailscale_not_connected")
        self.assertFalse((fixture / "foreground.json").exists())
        self.assertEqual(self.serve_status(), config)
        self.assertEqual(self.command("share_status"), {"endpoint": None, "lastEndpoint": None})

    def test_tailscale_rolls_back_a_mismatched_target_or_failed_receipt(self):
        fixture = self.tailscale_cli()
        self.start_host(fixture_bin=fixture)
        marker = fixture / "alter-target"
        marker.touch()
        self.assertEqual(self.command("share_start_tailscale", port=0, ok=False)["code"], "tailscale_port_unavailable")
        self.await_serve_cleanup()
        marker.unlink()
        (self.state / "managed-sharing-tailscale-endpoint").mkdir()
        self.assertEqual(self.command("share_start_tailscale", port=0, ok=False)["code"], "share_state_unavailable")
        self.await_serve_cleanup()
        self.assertEqual(self.command("share_status"), {"endpoint": None, "lastEndpoint": None})
        self.assertEqual(self.request("GET", "/v1/workspaces", token=self.token)[0], 200)

    def test_tailscale_config_changes_invalidate_codes_and_leave_other_config(self):
        fixture = self.tailscale_cli()
        self.start_host(fixture_bin=fixture)
        endpoint = self.tailscale_share()["endpoint"]
        lan = self.share()
        _, token = self.pair()
        sid = self.session()
        self.assertEqual(self.request("POST", sid + "/turns", {"text": "ready"}, token=self.token)[0], 200)
        self.assertEqual(self.request("POST", sid + "/gui-share", token=self.token)[0], 201)
        code = self.command("pair_issue_tailscale")["code"]
        self.tailscale_config = {"AllowFunnel": {self.dns + ":443": True}}
        (fixture / "config.json").write_text(json.dumps(self.tailscale_config))
        self.assertEqual(self.command("pair_issue_tailscale", ok=False)["code"], "tailscale_share_inactive")
        self.await_serve_cleanup()
        self.assertEqual(self.command("share_status"), {
            "endpoint": lan, "lastEndpoint": lan, "lastTailscaleEndpoint": endpoint,
        })
        status, result = self.request("GET", "/v1/gui-shares", token=token, shared=True)
        self.assertEqual(status, 200)
        self.assertEqual(len(result["sessions"]), 1)
        status, result = self.request("POST", "/v1/pairing/redeem", {"code": code, "name": "Fixture phone"}, shared=True)
        self.assertEqual((status, result["code"]), (403, "pairing_unavailable"))
        with bridge.DevicePairing(self.state, self.token).connection() as db:
            self.assertIsNone(db.execute("SELECT nonce FROM challenge").fetchone())
        self.assertEqual(self.command("pair_issue_tailscale", ok=False)["code"], "tailscale_share_inactive")

    def test_tailscale_cli_exit_stops_the_listener_and_host_exit_stops_the_cli(self):
        fixture = self.tailscale_cli()
        self.start_host(fixture_bin=fixture)
        endpoint = self.tailscale_share()["endpoint"]
        os.kill(self.serve_record()["pid"], signal.SIGKILL)
        self.await_serve_cleanup()
        self.assertEqual(self.command("pair_issue", ok=False)["code"], "tailscale_share_inactive")
        self.assertEqual(self.tailscale_share()["endpoint"], endpoint)
        self.close_host(self.proc)
        self.await_serve_cleanup()

        self.start_host(fixture_bin=fixture, expected_exit=-signal.SIGKILL)
        self.assertEqual(self.tailscale_share()["endpoint"], endpoint)
        self.proc.kill()
        self.close_host(self.proc, -signal.SIGKILL)
        self.await_serve_cleanup()

    def test_invalid_control_commands_leave_listener_closed(self):
        self.start_host()
        for address in ("0.0.0.0", "8.8.8.8", "224.0.0.1", "127.0.0.1", "127.0.0.255",
                        "localhost", "::ffff:100.64.50.2", "100.64.50.2:80", "http://100.64.50.2"):
            self.assertEqual(self.command("share_start", ok=False, address=address, port=0)["code"], "invalid_share_address")
        self.assertEqual(self.command("share_start", ok=False, address=self.shared, port=True)["code"], "invalid_request")
        self.assertEqual(self.command("share_status", ok=False, extra=True)["code"], "invalid_request")
        self.assertEqual(self.command("unknown", ok=False)["code"], "invalid_action")
        self.proc.stdin.write(b"x" * 5000 + b"\n" + b'{"id":false,"action":"share_status"}\n')
        self.assertEqual(self.command("share_status"), {"endpoint": None, "lastEndpoint": None})

    @unittest.skipUnless(os.environ.get("OX_TEST_LAN_IPV6"), "requires an assigned private IPv6 fixture address")
    def test_private_ipv6_sharing_pairs_and_restores_the_bound_endpoint(self):
        self.shared = str(bridge.ipaddress.IPv6Address(os.environ["OX_TEST_LAN_IPV6"]))
        self.assertTrue(bridge.assigned_share_address(bridge.ipaddress.IPv6Address(self.shared)))
        self.start_host()
        endpoint = self.share()
        self.assertEqual(endpoint, f"http://[{self.shared}]:{self.share_port}")
        _, token = self.pair()
        path = "/v1/workspaces"
        self.assertEqual(self.request("GET", path, token=self.token, shared=True)[0], 401)
        self.assertEqual(self.request("GET", path, token=token, shared=True)[0], 200)
        headers = {"Host": f"{self.shared}:{self.share_port}"}
        self.assertEqual(self.request("GET", path, token=token, shared=True, headers=headers)[0], 400)
        self.command("share_stop")
        self.close_host(self.proc)

        self.assertEqual(self.start_host()["lastEndpoint"], endpoint)
        self.assertEqual(self.share(), endpoint)
        self.assertEqual(self.request("GET", path, token=token, shared=True)[0], 200)

    def test_private_address_validation_and_managed_launch_flags(self):
        for octets in ((10, 20, 30, 40), (172, 31, 0, 1), (192, 168, 10, 1),
                       (100, 64, 50, 2), (100, 127, 50, 2)):
            address = str(bridge.ipaddress.IPv4Address(bytes(octets)))
            self.assertEqual(str(bridge.managed_share_address(address)), address)
        for address in ("fd33:1::10", "fd7a:115c:a1e0::22"):
            self.assertEqual(str(bridge.managed_share_address(address)), address)
        for address in ("172.32.0.1", "100.128.50.2", "169.254.0.1", "240.0.0.1",
                        "::", "::1", "fe80::4%eth0", "2001:db8::9", "::ffff:100.64.50.2"):
            self.assertIsNone(bridge.managed_share_address(address))
        self.assertTrue(bridge.assigned_share_address(bridge.ipaddress.IPv4Address(self.owner)))
        with mock.patch.object(sys, "stderr", io.StringIO()):
            with self.assertRaises(SystemExit):
                bridge.parse_args(["--managed-sharing"])
            with self.assertRaises(SystemExit):
                bridge.parse_args(["--managed-sharing", "--host", "0.0.0.0", "--announce-stdio",
                                   "--stop-on-stdin-eof", "--exclusive-state"])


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

    def request(self, method, path, body=None, token=None, raw=False, headers=None):
        data = None if body is None else json.dumps(body).encode()
        req = urllib.request.Request(
            f"http://127.0.0.1:{self.port}{path}", data=data, method=method,
            headers={"Content-Type": "application/json",
                     "Authorization": "Bearer " + (token or self.token),
                     **(headers or {})})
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

    def executable_fixture(self, name, script):
        binary = Path(self.tmp.name) / name
        binary.write_text(f"#!{sys.executable}\n" + script, encoding="utf-8")
        binary.chmod(0o700)
        return mock.patch.object(bridge.shutil, "which", return_value=str(binary))

    @unittest.skipUnless(os.name == "posix", "POSIX executable fixture")
    def test_kiro_discovery_and_turn_gate_the_version(self):
        headers = {"X-Ox-Health-Harness": "kiro", "X-Ox-Health-Auth": "status"}
        with tempfile.TemporaryDirectory(dir=self.tmp.name) as cwd, \
                self.executable_fixture("kiro-cli", KIRO_ACP_FIXTURE) as locate:
            for output in ("kiro-cli 2.35.9", "unsupported binary 9.9.9", "kiro-cli 2.36.0-beta.1"):
                with self.subTest(output=output), mock.patch.dict(os.environ, {"OX_TEST_KIRO_VERSION": output}):
                    _, report = self.request("GET", "/v1/health", headers=headers)
                    entry = report["harnesses"]["kiro"]
                    self.assertFalse(entry["found"])
                    self.assertEqual(entry["startup"], {"state": "failed", "reason": "unsupported_version",
                                                        "minimumVersion": "2.36.0"})
                    self.assertEqual(entry["authentication"], "unknown")
                    self.assertNotIn("kiro", self.request("GET", "/v1/backends")[1]["backends"])
                    sid = self.create(harness="kiro", cwd=cwd)["session_id"]
                    events = self.turn(sid, "hello")
                    self.assertEqual([(e["type"], e["code"]) for e in events],
                                     [("error", "kiro_unsupported_version")])
                    self.assertIn("2.36.0", events[0]["message"])
            self.assertFalse((Path(cwd) / "kiro-rpc").exists())
            with mock.patch.object(bridge, "probe_cli_startup") as probe:
                _, general = self.request("GET", "/v1/health")
                _, metadata = self.request("GET", "/v1/health", headers={
                    "X-Ox-Health-Harness": "kiro", "X-Ox-Health-Probe": "capabilities",
                })
                for report in (general, metadata):
                    self.assertEqual(report["harnesses"]["kiro"]["startup"], {"state": "found"})
                probe.assert_not_called()
            locate.reset_mock()
            _, report = self.request("GET", "/v1/health", headers=headers)
            locate.assert_called_once_with("kiro-cli")
            entry = report["harnesses"]["kiro"]
            self.assertEqual((entry["found"], entry["version"], entry["authentication"]),
                             (True, "3.8.0", "signed_in"))
            self.assertEqual(entry["startup"], {"state": "ready"})
            self.assertEqual(entry["capabilities"], {"compact": False, "resume": False,
                                                     "nonTextEvents": True, "interactivePermissions": True})
            self.assertNotIn("private@example.invalid", json.dumps(report))
            self.assertIn("kiro", self.request("GET", "/v1/backends")[1]["backends"])

    @unittest.skipUnless(os.name == "posix", "POSIX executable fixture")
    def test_kiro_signed_out_uses_native_login_without_creating_a_session(self):
        headers = {"X-Ox-Health-Harness": "kiro", "X-Ox-Health-Auth": "status"}
        with self.executable_fixture("kiro-cli", KIRO_ACP_FIXTURE):
            for version, calls in (("3.8.0", ["initialize"]), ("2.36.0", [])):
                with self.subTest(version=version), tempfile.TemporaryDirectory(dir=self.tmp.name) as cwd, \
                        mock.patch.dict(os.environ, {"OX_TEST_KIRO_SIGNED_OUT": "1",
                                                    "OX_TEST_KIRO_VERSION": "kiro-cli " + version}):
                    _, report = self.request("GET", "/v1/health", headers=headers)
                    entry = report["harnesses"]["kiro"]
                    self.assertTrue(entry["found"])
                    self.assertEqual(entry["authentication"], "signed_out")
                    sid = self.create(harness="kiro", cwd=cwd)["session_id"]
                    session = self.bridge.registry.get(sid)
                    for native in ("", "kiro-existing-native"):
                        session.native = native
                        events = self.turn(sid, "hello")
                        self.assertEqual([(e["type"], e["code"]) for e in events],
                                         [("error", "kiro_login_required")])
                        self.assertIn("kiro-cli login", events[0]["message"])
                        self.assertEqual(session.native, native)
                    rpc = Path(cwd) / "kiro-rpc"
                    self.assertEqual(rpc.read_text().splitlines() if rpc.exists() else [], calls * 2)

    @unittest.skipUnless(os.name == "posix", "POSIX executable fixture")
    def test_kiro_turn_replays_approval_and_resumes_its_own_session(self):
        with tempfile.TemporaryDirectory(dir=self.tmp.name) as cwd, \
                self.executable_fixture("kiro-cli", KIRO_ACP_FIXTURE):
            info = self.create(harness="kiro", model="fixture-model", cwd=cwd)
            self.assertEqual((info["transport"], info["interactivePermissions"]), ("acp-stdio", True))
            sid = info["session_id"]
            session_path = f"/v1/sessions/{sid}"
            request_id = "d" * 32
            with closing(http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)) as conn:
                conn.request("POST", session_path + "/turns", json.dumps({
                    "text": "approve", "resume_event_stream": True, "interactive_permissions": True,
                }), {"Authorization": "Bearer " + self.token, "Content-Type": "application/json",
                     "X-Ox-Turn-Request-Id": request_id})
                with conn.getresponse() as response:
                    self.assertEqual(response.status, 200)
                    for line in response:
                        if line.strip() and (event := json.loads(line))["type"] == "permission_request":
                            break
                    else:
                        self.fail("the Kiro tool did not receive an approval request")
            self.assertEqual((event["title"], json.loads(event["detail"])), ("Read sample", {"path": "sample.txt"}))
            self.assertEqual(self.request("POST", session_path + "/permissions/" + event["approval_id"],
                                          {"decision": "allow_once"})[0], 200)
            path = session_path + f"/turn-requests/{request_id}?after={event['event_seq']}"
            _, raw = self.request("GET", path, raw=True)
            remaining = [json.loads(line) for line in raw.splitlines() if line.strip()]
            self.assertEqual([e["content"] for e in remaining if e["type"] == "tool_result"], ["sample"])
            first = remaining[-1]
            followup = self.turn(sid, "continue")[-1]
            for event, text in ((first, "收到 approve"), (followup, "收到 continue")):
                self.assertEqual((event["type"], event["text"], event["native_session"]),
                                 ("done", text, "kiro-fixture-native"))
            self.assertEqual((Path(cwd) / "kiro-rpc").read_text().splitlines(), [
                "initialize", "session/new", "session/set_model", "session/prompt",
                "initialize", "session/load", "session/set_model", "session/prompt",
            ])

    @unittest.skipUnless(os.name == "posix", "POSIX executable fixture")
    def test_kiro_terminal_sync_runs_followup_on_the_same_native_session(self):
        class Keyboard(io.StringIO):
            def isatty(self):
                return True

        fixture = KIRO_ACP_FIXTURE.replace(
            "title='Read sample', status='pending'",
            "title='pwd', status='pending', name='read_file' if prompt == 'named' else None, "
            "kind='execute' if prompt in ('approve', 'named') else 'unregistered'",
        )
        with tempfile.TemporaryDirectory(dir=self.tmp.name) as cwd, \
                self.executable_fixture("kiro-cli", fixture):
            args = bridge.parse_args(["--chat", f"http://127.0.0.1:{self.port}",
                                      "--harness", "kiro", "--workdir", cwd, "--live-sync"])
            output, status = io.StringIO(), io.StringIO()
            bridge.chat_from_terminal(args, self.token, Keyboard("approve\ny\ncontinue\nn\nnamed\nn\n"), output, status)
            self.assertEqual(output.getvalue().splitlines(), ["收到 approve", "收到 continue", "收到 named"],
                             status.getvalue())
            sid = re.search(r"会话 (oxs_[0-9a-f]{16})", status.getvalue())[1]
            path = f"/v1/sessions/{sid}"
            _, page = self.request("GET", path + "/continuations?after=0")
            self.assertEqual([row["status"] for row in page["continuations"]], ["completed"] * 3)
            self.assertEqual([row["activity"] for row in page["continuations"]], [
                [{"kind": "tool", "name": name, "status": "completed"}, {"kind": "approval", "status": choice}]
                for name, choice in (("execute", "approved"), ("tool", "denied"), ("read_file", "denied"))
            ])
            first = page["continuations"][0]["turn_id"]
            _, raw = self.request("GET", path + f"/turns/{first}?after=0", raw=True)
            live = [json.loads(line) for line in raw.splitlines() if line.strip()]
            call = next(event for event in live if event["type"] == "tool_call")
            self.assertEqual(set(call), {"type", "id", "name", "arguments", "session_id", "event_seq"})
            self.assertEqual((call["name"], json.loads(call["arguments"])), ("pwd", {"path": "sample.txt"}))
            approval = next(event for event in live if event["type"] == "permission_request")
            wire = json.dumps(page, ensure_ascii=False)
            for detail in ("pwd", "sample.txt", '"sample"', "call-1", "检查", approval["approval_id"]):
                self.assertNotIn(detail, wire)
            info = self.bridge.session_info(self.bridge.registry.get(sid))
            self.assertEqual(info["native_session"], "kiro-fixture-native")
            self.assertFalse(info["terminal_settings"]["ready"])
            self.assertEqual((Path(cwd) / "kiro-rpc").read_text().splitlines(), [
                "initialize", "session/new", "session/prompt", "initialize", "session/load", "session/prompt",
                "initialize", "session/load", "session/prompt",
            ])

    @unittest.skipUnless(os.name == "posix", "POSIX executable fixture")
    def test_kiro_rejects_unverified_resume_and_premature_completion(self):
        with tempfile.TemporaryDirectory(dir=self.tmp.name) as cwd, \
                self.executable_fixture("kiro-cli", KIRO_ACP_FIXTURE):
            sid = self.create(harness="kiro", cwd=cwd)["session_id"]
            events = self.turn(sid, "exit before turn end")
            self.assertEqual([e["type"] for e in events], ["session", "error"])
            self.assertEqual(events[-1]["code"], "kiro_turn_incomplete")
            native = events[0]["native_session"]
            events = self.turn(sid, "refuse")
            self.assertEqual([e["type"] for e in events], ["error"])
            self.assertIn("refusal", events[0]["message"])
            (Path(cwd) / "changed-session-id").touch()
            events = self.turn(sid, "continue")
            self.assertEqual([(e["type"], e["code"]) for e in events], [("error", "native_selection_changed")])
            (Path(cwd) / "disable-continuation").touch()
            events = self.turn(sid, "continue")
            self.assertEqual([(e["type"], e["code"]) for e in events], [("error", "kiro_resume_unsupported")])
            self.assertEqual(self.bridge.registry.get(sid).native, native)
            self.assertEqual((Path(cwd) / "kiro-rpc").read_text().splitlines(), [
                "initialize", "session/new", "session/prompt", "initialize", "session/load", "session/prompt",
                "initialize", "session/load", "initialize",
            ])

    def test_reused_clis_continue_their_native_ids_and_stream_current_updates(self):
        for backend in ("hermes", "dsh"):
            with self.subTest(backend=backend), tempfile.TemporaryDirectory(dir=self.tmp.name) as cwd:
                workdir = Path(cwd).resolve()
                (workdir / "fixture-workspace").touch()
                with self.executable_fixture(backend, REUSED_ACP_FIXTURE):
                    sid = self.create(harness=backend, cwd=str(workdir))["session_id"]
                    first = self.turn(sid, "核对文件")
                    followup = self.turn(sid, "继续")
                native = f"{backend}-native-session"
                self.assertEqual(first[0]["native_session"], native)
                self.assertEqual(self.bridge.registry.get(sid).native, native)
                self.assertNotIn("session", [event["type"] for event in followup])
                for events in (first, followup):
                    self.assertEqual([event["text"] for event in events if event["type"] == "text"], ["当前", "回复"])
                    self.assertEqual([event["text"] for event in events if event["type"] == "thinking"], ["查看文件"])
                    self.assertEqual([event["name"] for event in events if event["type"] == "tool_call"], ["read_file"])
                    self.assertEqual([event["content"] for event in events if event["type"] == "tool_result"], ["读取完成"])
                    self.assertEqual([event["state"] for event in events if event["type"] == "status"], ["permission_denied"])
                    self.assertEqual((events[-1]["type"], events[-1]["text"], events[-1]["native_session"]),
                                     ("done", "当前回复", native))
                if backend == "dsh":
                    self.assertEqual((workdir / "closed-sessions").read_text().splitlines(), [native, native])

    def test_reused_clis_approve_only_the_current_tool_from_the_current_session(self):
        for backend in ("hermes", "dsh"):
            with self.subTest(backend=backend), tempfile.TemporaryDirectory(dir=self.tmp.name) as cwd:
                (Path(cwd) / "fixture-workspace").touch()
                with self.executable_fixture(backend, REUSED_ACP_FIXTURE), closing(
                    http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
                ) as conn:
                    sid = self.create(harness=backend, cwd=cwd)["session_id"]
                    conn.request("POST", f"/v1/sessions/{sid}/turns", json.dumps({
                        "text": "审批本次读取", "interactive_permissions": True,
                    }), {"Authorization": "Bearer " + self.token, "Content-Type": "application/json"})
                    with conn.getresponse() as response:
                        self.assertEqual(response.status, 200)
                        for line in response:
                            if line.strip() and (event := json.loads(line))["type"] == "permission_request":
                                break
                        else:
                            self.fail("the current tool did not receive an approval request")
                        self.assertEqual((event["title"], json.loads(event["detail"])),
                                         ("read_file", {"path": "sample.txt"}))
                        path = f"/v1/sessions/{sid}/permissions/{event['approval_id']}"
                        self.assertEqual(self.request("POST", path, {"decision": "allow_once"})[0], 200)
                        rest = [json.loads(line) for line in response if line.strip()]
                    self.assertEqual([row["state"] for row in rest if row["type"] == "status"],
                                     ["permission_allowed"])
                    self.assertEqual(rest[-1]["type"], "done")

    def test_reused_cli_rejects_unknown_saved_native_ids(self):
        for backend in ("hermes", "dsh"):
            with self.subTest(backend=backend), tempfile.TemporaryDirectory(dir=self.tmp.name) as cwd:
                (Path(cwd) / "fixture-workspace").touch()
                (Path(cwd) / "native-session").write_text(f"{backend}-native-session")
                with self.executable_fixture(backend, REUSED_ACP_FIXTURE):
                    sid = self.create(harness=backend, cwd=cwd)["session_id"]
                    self.bridge.registry.get(sid).native = "unknown-native-id"
                    events = self.turn(sid, "继续")
                    self.assertEqual([event["type"] for event in events], ["error"])
                    self.assertIn("Unknown native session", events[-1]["message"])
                    self.assertEqual(self.bridge.registry.get(sid).native, "unknown-native-id")

    def test_reused_cli_preserves_native_id_when_continuation_cannot_be_verified(self):
        for backend in ("hermes", "dsh"):
            with self.subTest(backend=backend), tempfile.TemporaryDirectory(dir=self.tmp.name) as cwd:
                (Path(cwd) / "fixture-workspace").touch()
                with self.executable_fixture(backend, REUSED_ACP_FIXTURE):
                    sid = self.create(harness=backend, cwd=cwd)["session_id"]
                    native = self.turn(sid, "核对文件")[-1]["native_session"]
                    (Path(cwd) / "changed-session-id").touch()
                    wrong = self.turn(sid, "继续")
                    self.assertEqual([event["type"] for event in wrong], ["error"])
                    self.assertEqual(wrong[0]["code"], "native_selection_changed")
                    (Path(cwd) / "disable-continuation").touch()
                    unavailable = self.turn(sid, "继续")
                    self.assertEqual([event["type"] for event in unavailable], ["error"])
                    self.assertIn("cannot resume its native session", unavailable[0]["message"])
                self.assertEqual(self.bridge.registry.get(sid).native, native)

    def test_reused_acp_native_history_does_not_start_a_cli(self):
        with mock.patch.object(bridge, "find_cli_command") as find:
            for backend in ("hermes", "dsh", "kiro"):
                status, report = self.request("POST", f"/v1/backends/{backend}/native-sessions/capabilities",
                                              {"cwd": self.tmp.name})
                self.assertEqual((status, report["state"], report["list"], report["load"]),
                                 (200, "unsupported", False, False))
            find.assert_not_called()

    def test_acp_turn_and_resume_streams_only_current_events(self):
        with self.executable_fixture("agy-fixture", ACP_FIXTURE):
            session = self.create(harness="agy", model="fixture-model")
            sid = session["session_id"]
            first = self.turn(sid, "begin")
            second = self.turn(sid, "continue")
        self.assertEqual(first[0]["native_session"], "acp-fixture")
        self.assertEqual(self.bridge.registry.get(sid).native, "acp-fixture")
        self.assertNotIn("session", [event["type"] for event in second])
        for events in (first, second):
            self.assertTrue(all(event["session_id"] == sid for event in events))
            self.assertEqual([event["text"] for event in events if event["type"] == "text"],
                             ["你好", "，世界"])
            self.assertEqual([event["text"] for event in events if event["type"] == "thinking"],
                             ["核对"])
            self.assertEqual([event["id"] for event in events if event["type"] == "tool_call"],
                             ["call-a", "call-b"])
            results = [event for event in events if event["type"] == "tool_result"]
            self.assertEqual([(e["id"], e["content"], json.loads(e["arguments"])["path"]) for e in results],
                             [("call-b", "call-b", "call-b"), ("call-a", "call-a", "call-a")])
            self.assertEqual([event["state"] for event in events if event["type"] == "status"],
                             ["permission_denied"])
            self.assertEqual([event["text"] for event in events if event["type"] == "done"],
                             ["你好，世界"])
            self.assertEqual(events[-1]["type"], "done")
            self.assertEqual(events[-1]["native_session"], first[0]["native_session"])
            self.assertEqual(set(events[-1]["turn_metrics"]), {"elapsed_ms"})

    def test_grok_uses_cached_login_and_preserves_stream_chunks_after_prompt_ack(self):
        with self.executable_fixture("grok-fixture", ACP_FIXTURE):
            sess = self.create(harness="grok", model="fixture-model")
            sid = sess["session_id"]
            events = self.turn(sid, "start")
            followup = self.turn(sid, "continue")
        for turn in (events, followup):
            self.assertEqual(turn[-1]["type"], "done")
            self.assertEqual(turn[-1]["text"], "你好，世界")
        self.assertEqual(self.bridge.registry.get(sid).native, "acp-fixture")

    def test_acp_stream_eof_preserves_native_session_without_done(self):
        with self.executable_fixture("agy-fixture", ACP_FIXTURE):
            session = self.create(harness="agy", model="fixture-model")
            sid = session["session_id"]
            interrupted = self.turn(sid, "exit without done")
            retry = self.turn(sid, "try again")
        self.assertNotIn("done", [event["type"] for event in interrupted])
        self.assertEqual(interrupted[-1]["type"], "error")
        self.assertEqual(retry[-1]["type"], "done")

    def test_http_disconnect_stops_silent_acp_child(self):
        with self.executable_fixture("agy-fixture", ACP_FIXTURE):
            sess = self.create(harness="agy", model="fixture-model")
            path = f"/v1/sessions/{sess['session_id']}/turns"
            conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
            conn.request("POST", path, json.dumps({"text": "wait silently"}),
                         {"Authorization": "Bearer " + self.token, "Content-Type": "application/json"})
            response = conn.getresponse()
            try:
                self.assertEqual(response.status, 200)
                self.assertEqual(json.loads(response.readline())["type"], "session")
                marker = Path(self.tmp.name) / "agy-waiting.pid"
                deadline = time.monotonic() + 3
                while not marker.exists() and time.monotonic() < deadline:
                    time.sleep(0.025)
                pid = int(marker.read_text())
            finally:
                response.close()
                conn.close()
            deadline = time.monotonic() + 4
            while time.monotonic() < deadline:
                try:
                    os.kill(pid, 0)
                except ProcessLookupError:
                    break
                time.sleep(0.05)
            else:
                self.fail("closing the HTTP stream left the silent ACP process running")

    def test_turn_replay_continues_same_process_and_requires_session_and_token(self):
        fixture = """
import json, sys, time
from pathlib import Path
session = sys.argv[sys.argv.index('--session-id') + 1]
print(json.dumps({'type':'system','subtype':'init','session_id':session}), flush=True)
while not Path('replay-release').exists():
    time.sleep(.025)
print(json.dumps({'type':'result','subtype':'success','result':'resumed'}), flush=True)
"""
        release = Path(self.tmp.name) / "replay-release"
        with self.executable_fixture("claude-stream-fixture", fixture):
            sid = self.create(harness="claude")["session_id"]
            path = f"/v1/sessions/{sid}/turns"
            conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
            conn.request("POST", path, json.dumps({"text": "test", "resume_event_stream": True}),
                         {"Authorization": "Bearer " + self.token, "Content-Type": "application/json"})
            try:
                with conn.getresponse() as response:
                    self.assertEqual(response.status, 200)
                    turn = response.getheader("X-Ox-Turn-Id")
                    first = json.loads(response.readline())
                    self.assertEqual(first["event_seq"], 1)
                    self.assertEqual(json.loads(response.readline())["type"], "session")
                conn.close()
                with self.assertRaises(urllib.error.HTTPError) as busy:
                    self.request("POST", path, {"text": "do not start a second process"})
                self.assertEqual(busy.exception.code, 409)
                busy.exception.close()
                with self.assertRaises(urllib.error.HTTPError) as denied:
                    self.request("GET", f"{path}/{turn}?after=2", token="invalid")
                self.assertEqual(denied.exception.code, 401)
                denied.exception.close()
                other = self.create()["session_id"]
                with self.assertRaises(urllib.error.HTTPError) as missing:
                    self.request("GET", f"/v1/sessions/{other}/turns/{turn}?after=2")
                self.assertEqual(missing.exception.code, 404)
                missing.exception.close()
                release.touch()
                code, replayed = self.request("GET", f"{path}/{turn}?after=2", raw=True)
                self.assertEqual(code, 200)
                events = [json.loads(line) for line in replayed.splitlines() if line]
                self.assertEqual([e["event_seq"] for e in events],
                                 list(range(3, 3 + len(events))))
                self.assertEqual(events[-1]["text"], "resumed")
                self.assertEqual(events[-1]["type"], "done")
                self.assertGreaterEqual(events[-1]["turn_metrics"]["elapsed_ms"], 0)
                _, again = self.request("GET", f"{path}/{turn}?after=" + str(events[-1]["event_seq"] - 1), raw=True)
                self.assertEqual(json.loads(again), events[-1])
                self.assertEqual(self.bridge.registry.get(sid).turn_count, 1)
            finally:
                conn.close()
                release.touch()

    def test_turn_request_lookup_uses_same_session_receipt_and_rejects_duplicate_submission(self):
        sid = self.create()["session_id"]
        path = f"/v1/sessions/{sid}/turns"
        request_id = "4" * 32
        lookup = f"/v1/sessions/{sid}/turn-requests/{request_id}?after=0"
        body = {"text": "recover this request", "resume_event_stream": True}
        with self.assertRaises(urllib.error.HTTPError) as malformed:
            self.request("POST", path, body, headers={"X-Ox-Turn-Request-Id": "invalid"})
        self.assertEqual(malformed.exception.code, 400)
        malformed.exception.close()

        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
        with closing(conn):
            conn.request("POST", path, json.dumps(body), {
                "Authorization": "Bearer " + self.token, "Content-Type": "application/json",
                "X-Ox-Turn-Request-Id": request_id,
            })
            with conn.getresponse() as response:
                actual_id = response.getheader("X-Ox-Turn-Id")
                self.assertEqual(response.status, 200)
        self.assertRegex(actual_id, r"^[a-f0-9]{32}$")
        self.assertNotEqual(actual_id, request_id)

        for url, token, status in ((lookup, "invalid", 401),
                                   (lookup.replace(sid, self.create()["session_id"]), self.token, 404),
                                   (f"{path}/{request_id}?after=0", self.token, 404)):
            with self.assertRaises(urllib.error.HTTPError) as refused:
                self.request("GET", url, token=token)
            self.assertEqual(refused.exception.code, status)
            refused.exception.close()
        code, events = self.request("GET", lookup, raw=True)
        self.assertEqual(code, 200)
        self.assertEqual(json.loads(events.splitlines()[-1])["text"], "fake:recover this request")
        self.assertEqual(self.request("GET", f"{path}/{actual_id}?after=0", raw=True), (200, events))

        with self.assertRaises(urllib.error.HTTPError) as duplicate:
            self.request("POST", path, body, headers={"X-Ox-Turn-Request-Id": request_id})
        self.assertEqual(duplicate.exception.code, 409)
        with duplicate.exception as response:
            self.assertEqual(json.load(response)["code"], "turn_request_conflict")
        self.assertEqual(self.bridge.registry.get(sid).turn_count, 1)

    def test_turn_request_can_be_stopped_before_client_learns_replay_id(self):
        sid = self.create()["session_id"]
        path = f"/v1/sessions/{sid}/turns"
        request_id = "5" * 32
        lookup = f"/v1/sessions/{sid}/turn-requests/{request_id}"
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
        with closing(conn):
            conn.request("POST", path, json.dumps({"text": "slow", "resume_event_stream": True}), {
                "Authorization": "Bearer " + self.token, "Content-Type": "application/json",
                "X-Ox-Turn-Request-Id": request_id,
            })
            with conn.getresponse() as response:
                self.assertEqual(response.status, 200)
                self.assertEqual(self.request("DELETE", lookup), (200, {"ok": True}))
        status, stopped = self.request("GET", lookup + "?after=0", raw=True)
        self.assertEqual(status, 200)
        events = [json.loads(line) for line in stopped.splitlines() if line]
        self.assertEqual((events[-1]["type"], events[-1]["message"]), ("error", "turn stopped"))
        self.assertNotIn("text", [event["type"] for event in events])
        self.assertEqual(self.bridge.registry.get(sid).turn_count, 1)
        self.assertEqual(self.request("DELETE", lookup), (200, {"ok": True}))

    def test_late_stop_preserves_turn_during_cleanup_and_after_completion(self):
        sid = self.create()["session_id"]
        path = f"/v1/sessions/{sid}/turns"
        request_id = "6" * 32
        lookup = f"/v1/sessions/{sid}/turn-requests/{request_id}"
        cleaning_up = threading.Event()
        release = threading.Event()

        def run_turn(sess, _body, **_options):
            try:
                yield {"type": "done", "session_id": sess.id, "text": "The original answer"}
            finally:
                cleaning_up.set()
                release.wait(timeout=5)

        def expect_finished(target):
            with self.assertRaises(urllib.error.HTTPError) as refused:
                self.request("DELETE", target)
            with refused.exception as response:
                self.assertEqual(response.code, 409)
                self.assertEqual(json.load(response), {"ok": False, "code": "turn_already_finished"})

        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
        with closing(conn), mock.patch.object(self.bridge, "run_turn", side_effect=run_turn) as worker:
            try:
                conn.request("POST", path, json.dumps({"text": "Continue", "resume_event_stream": True}), {
                    "Authorization": "Bearer " + self.token, "Content-Type": "application/json",
                    "X-Ox-Turn-Request-Id": request_id,
                })
                with conn.getresponse() as response:
                    self.assertEqual(response.status, 200)
                    turn = response.getheader("X-Ox-Turn-Id")
                self.assertTrue(cleaning_up.wait(timeout=5))
                expect_finished(f"{path}/{turn}")
            finally:
                release.set()

            status, replay = self.request("GET", lookup + "?after=0", raw=True)
            self.assertEqual(status, 200)
            self.assertEqual(json.loads(replay), {
                "type": "done", "session_id": sid, "text": "The original answer", "event_seq": 1,
            })
            expect_finished(lookup)
            self.assertEqual(self.request("GET", f"{path}/{turn}?after=0", raw=True), (200, replay))
            self.assertEqual(worker.call_count, 1)

    def test_terminal_chat_shares_one_reply_and_resumes_without_resending_history(self):
        cli = [sys.executable, str(ROOT / "ox-harness-bridge.py")]
        endpoint = f"http://127.0.0.1:{self.port}"
        env = {**os.environ, "OX_BRIDGE_TOKEN": self.token}

        def run(args, text):
            return subprocess.run([*cli, *args], input=text, capture_output=True, text=True,
                                  env=env, timeout=12)

        prompt = "第一行\n第二行"
        first = run(["--chat", endpoint, "--harness", "fake", "--share"], prompt)
        self.assertEqual((first.returncode, first.stdout), (0, f"fake:{prompt}\n"), first.stderr)
        sid = next(line.split()[1] for line in first.stderr.splitlines() if line.startswith("会话 "))
        code = next(line.split()[1] for line in first.stderr.splitlines() if line.startswith("观看码 "))
        viewer = run(["--watch", endpoint], code)
        self.assertEqual((viewer.returncode, viewer.stdout), (0, first.stdout), viewer.stderr)
        self.assertIn("[工具完成] echo", viewer.stderr)
        resumed = run(["--chat", endpoint, "--resume", sid], "下一条")
        self.assertEqual((resumed.returncode, resumed.stdout), (0, "fake:下一条\n"), resumed.stderr)
        self.assertNotIn("观看码", resumed.stderr)
        self.assertEqual(self.bridge.registry.get(sid).turn_count, 2)
        invalid = run(["--chat", endpoint, "--resume", "../bad"], "keep")
        self.assertNotEqual(invalid.returncode, 0)
        self.assertEqual(self.bridge.registry.get(sid).turn_count, 2)

    def test_terminal_chat_resumes_after_temporary_gateway_errors(self):
        paired = self.bridge.device_pairing.redeem({
            "code": self.bridge.device_pairing.issue(), "name": "Terminal",
        })
        self.addCleanup(self.bridge.device_pairing.revoke, paired["device"]["id"])
        sid = self.create()["session_id"]
        upstream_port = self.port
        requests = []
        failures = [502, 503]
        checkpoint = {}

        class Gateway(bridge.BaseHTTPRequestHandler):
            def relay(self):
                requests.append((self.command, self.path))
                if self.command == "GET" and failures:
                    self.send_response_only(failures.pop(0))
                    self.end_headers()
                    return
                headers = {"Authorization": self.headers["Authorization"],
                           "Content-Type": "application/json"}
                body = self.rfile.read(int(self.headers.get("Content-Length", "0")))
                with closing(http.client.HTTPConnection("127.0.0.1", upstream_port, timeout=4)) as origin:
                    origin.request(self.command, self.path, body, headers)
                    with origin.getresponse() as response:
                        self.send_response_only(response.status)
                        for name in ("Content-Type", "X-Ox-Turn-Id"):
                            self.send_header(name, response.getheader(name))
                        self.end_headers()
                        if self.command == "POST":
                            checkpoint["turn"] = response.getheader("X-Ox-Turn-Id")
                            for line in response:
                                self.wfile.write(line)
                                if line.strip() and (event := json.loads(line))["type"] == "tool_call":
                                    checkpoint["seq"] = event["event_seq"]
                                    self.wfile.write(b'{"type":')
                                    return
                        else:
                            self.wfile.write(response.read())

            do_POST = do_GET = relay

        with bridge.ThreadingHTTPServer(("127.0.0.1", 0), Gateway) as gateway:
            serving = threading.Thread(target=gateway.serve_forever, daemon=True)
            serving.start()
            try:
                result = subprocess.run([
                    sys.executable, str(ROOT / "ox-harness-bridge.py"),
                    "--chat", f"http://127.0.0.1:{gateway.server_port}", "--resume", sid,
                ], input="整理目录", capture_output=True, text=True, timeout=10,
                   env={**os.environ, "OX_BRIDGE_TOKEN": paired["token"]})
            finally:
                gateway.shutdown()
        self.assertEqual((result.returncode, result.stdout), (0, "fake:整理目录\n"), result.stderr)
        self.assertEqual(result.stderr.count("[工具调用] echo"), 1)
        self.assertEqual(result.stderr.count("[工具完成] echo"), 1)
        path = f"/v1/sessions/{sid}/turns"
        replay = f"{path}/{checkpoint['turn']}?after={checkpoint['seq']}"
        self.assertEqual(requests, [("POST", path)] + [("GET", replay)] * 3)
        self.assertEqual(self.bridge.registry.get(sid).turn_count, 1)

    def test_terminal_chat_recovers_unconfirmed_receipts_using_the_original_turn(self):
        endpoint = f"http://127.0.0.1:{self.port}"
        request = bridge.terminal_request
        for mode in ("plain", "sync", "legacy"):
            with self.subTest(mode=mode):
                sid = self.create()["session_id"]
                submissions = []
                lookups = []

                @contextmanager
                def lose_receipt(uri, token, method, path, body=None, **options):
                    if method == "GET":
                        lookups.append(path)
                    request_id = options.get("request_id")
                    if mode == "legacy":
                        options.pop("request_id", None)
                    with request(uri, token, method, path, body, **options) as response:
                        if method == "POST":
                            submissions.append((body, request_id))
                            if len(submissions) == 1:
                                self.assertEqual(response.status, 200)
                                self.assertEqual(list(bridge.terminal_events(response))[-1]["type"], "done")
                                yield mock.Mock(status=504)
                                return
                        yield response

                args = bridge.parse_args(["--chat", endpoint, "--resume", sid,
                                          *(["--sync"] if mode == "sync" else [])])
                output, status = io.StringIO(), io.StringIO()
                with mock.patch.object(bridge, "terminal_request", lose_receipt):
                    if mode == "legacy":
                        with self.assertRaisesRegex(ValueError, "主机未确认收件"):
                            bridge.chat_from_terminal(args, self.token, io.StringIO("查阅清单"), output, status)
                    else:
                        bridge.chat_from_terminal(args, self.token, io.StringIO("查阅清单"), output, status)

                self.assertEqual(self.bridge.registry.get(sid).turn_count, 1)
                self.assertEqual(output.getvalue(), "" if mode == "legacy" else "fake:查阅清单\n")
                if mode == "sync":
                    self.assertEqual(submissions, [submissions[0]] * 2)
                    self.assertEqual(lookups, [])
                    row, = self.request("GET", f"/v1/sessions/{sid}/continuations?after=0")[1]["continuations"]
                    self.assertEqual((row["turn_id"], row["status"]), (submissions[0][0]["turn_id"], "completed"))
                else:
                    self.assertEqual(len(submissions), 1)
                    self.assertRegex(submissions[0][1], r"^[a-f0-9]{32}$")
                    self.assertEqual(lookups, [f"/v1/sessions/{sid}/turn-requests/{submissions[0][1]}?after=0"])

    def test_terminal_watch_recovers_from_temporary_gateway_errors_at_last_event(self):
        def stream(*records):
            body = io.BytesIO(b"".join(json.dumps(r).encode() + b"\n" for r in records))
            response = mock.Mock(status=200)
            response.readline = body.readline
            response.getheader.return_value = "application/x-ndjson"
            return response

        first = stream({"seq": 1, "type": "text", "text": "北"})
        final = stream({"seq": 2, "type": "done", "text": "北星"})
        attempts = [first, *(mock.Mock(status=n) for n in (408, 502, 503, 504)), final]
        output, status = io.StringIO(), io.StringIO()
        with mock.patch.object(bridge, "terminal_request",
                               side_effect=[nullcontext(r) for r in attempts]) as request, \
                mock.patch.object(bridge.time, "sleep") as sleep:
            bridge.watch_from_terminal("http://127.0.0.1", self.token, "A" * 12, output, status)
        self.assertEqual(output.getvalue(), "北星\n")
        self.assertEqual(status.getvalue().count("正在重新连接"), 1)
        self.assertEqual([c.args[2:] for c in request.call_args_list],
                         [("POST", "/v1/watch", {"code": "A" * 12, "after": n})
                          for n in [0, 1, 1, 1, 1, 1]])
        self.assertEqual([c.args[0] for c in sleep.call_args_list], [.5, 1, 2, 4, 8])

    def test_terminal_watch_bounds_retries_and_rejects_invalid_code_or_token_immediately(self):
        for code, attempts, message in ((503, 6, "连接已中断"), (401, 1, "令牌无效"),
                                        (404, 1, "观看码已失效"), (409, 1, "移出主机回放")):
            with self.subTest(code=code), \
                    mock.patch.object(bridge, "terminal_request",
                                      return_value=nullcontext(mock.Mock(status=code))) as request, \
                    mock.patch.object(bridge.time, "sleep") as sleep:
                with self.assertRaisesRegex(ValueError, message):
                    bridge.watch_from_terminal("http://127.0.0.1", self.token, "B" * 12,
                                               io.StringIO(), io.StringIO())
                self.assertEqual(request.call_count, attempts)
                self.assertEqual(sleep.call_count, attempts - 1)

    def test_terminal_watch_resumes_a_rotated_code_and_writes_only_new_text(self):
        endpoint = f"http://127.0.0.1:{self.port}"
        sid = self.create()["session_id"]
        for final, expected in (("已读首段尾段新增", "尾段新增\n"), ("修订后的正文", "尾段\n")):
            with self.subTest(final=final):
                replay = bridge.TurnReplay()
                with self.bridge.replay_lock:
                    self.bridge.replays[sid, replay.id] = replay
                older = self.bridge.issue_watch(sid, replay.id)["code"]
                replay.publish({"type": "text", "text": "已读首段"})
                replay.revoke_watch()
                newer = self.bridge.issue_watch(sid, replay.id)["code"]
                self.assertNotEqual(older, newer)
                replay.publish({"type": "delta", "text": "尾段"})
                replay.publish({"type": "done", "text": final})
                replay.finished_at = time.monotonic()

                with self.assertRaisesRegex(ValueError, "观看码已失效"):
                    bridge.watch_from_terminal(endpoint, self.token, older, io.StringIO(), io.StringIO(), after=1)
                with self.assertRaisesRegex(ValueError, "主机令牌无效"):
                    bridge.watch_from_terminal(endpoint, "unpaired", newer, io.StringIO(), io.StringIO(), after=1)
                output, status = io.StringIO(), io.StringIO()
                bridge.watch_from_terminal(endpoint, self.token, newer, output, status, after=1)
                self.assertEqual(output.getvalue(), expected)
                self.assertEqual("最终回复已修订" in status.getvalue(), final == "修订后的正文")
                _, raw = self.request("POST", "/v1/watch", {"code": newer, "after": 1}, raw=True)
                generic = [json.loads(line) for line in raw.splitlines()]
                self.assertEqual(generic[-1], {"type": "done", "seq": 3, "text": final})

    def test_terminal_watch_reports_the_last_delivered_event_on_interrupt(self):
        def interrupted_events(_):
            yield {"seq": 1, "type": "update"}
            yield {"seq": 2, "type": "text", "text": "已收到"}
            raise KeyboardInterrupt

        output, status = io.StringIO(), io.StringIO()
        with mock.patch.object(bridge, "terminal_request", return_value=nullcontext(mock.Mock(status=200))), \
                mock.patch.object(bridge, "terminal_events", interrupted_events), self.assertRaises(KeyboardInterrupt):
            bridge.watch_from_terminal("http://127.0.0.1", self.token, "A" * 12, output, status)
        self.assertEqual(output.getvalue(), "已收到")
        self.assertIn("--watch-after 2", status.getvalue())

    def test_terminal_attachments_keep_order_and_ownership_only_on_first_prompt(self):
        class Keyboard(io.StringIO):
            def isatty(self):
                return True

        endpoint = f"http://127.0.0.1:{self.port}"
        with tempfile.TemporaryDirectory() as local:
            first = Path(local) / "说明 A.txt"
            other = Path(local) / "同内容.txt"
            image = Path(local) / "对照 #1.png"
            data = "原始一行\r\n".encode() * 10000
            first.write_bytes(data)
            other.write_bytes(data)
            image.write_bytes(base64.b64decode(
                "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+//1sAAAAASUVORK5CYII="))
            files = [first, image, first, other]
            flags = [part for path in files for part in ("--attach", str(path))]
            args = bridge.parse_args(["--chat", endpoint, "--harness", "fake", *flags])
            output, status = io.StringIO(), io.StringIO()
            with mock.patch.object(self.bridge, "run_turn", wraps=self.bridge.run_turn) as turns, \
                 mock.patch.object(self.bridge, "upload", wraps=self.bridge.upload) as uploads:
                bridge.chat_from_terminal(args, self.token, Keyboard("\n  \n第一条\n继续\n"), output, status)
            self.assertEqual((turns.call_count, uploads.call_count), (2, 3))
            (session, body), (_, second) = [call.args[:2] for call in turns.call_args_list]
            self.assertEqual((body["text"], second["text"]), ("第一条", "继续"))
            self.assertNotIn("attachments", second)
            self.assertNotIn(local, json.dumps(body))
            self.assertEqual(status.getvalue().count("主机已确认 4 个附件"), 1)
            refs = body["attachments"]
            self.assertEqual(len(refs), len(files))
            self.assertTrue(all(set(ref) == {"id"} for ref in refs))
            self.assertEqual(refs[0], refs[2])
            self.assertNotEqual(refs[0], refs[3])
            records = [self.bridge.uploaded(session, ref["id"]) for ref in refs]
            self.assertEqual(len({record["source"] for record in records}), 1)
            for path, record in zip(files, records):
                actual = path.read_bytes()
                self.assertEqual((record["name"], record["bytes"], record["sha256"]),
                                 (path.name, len(actual), hashlib.sha256(actual).hexdigest()))
                self.assertEqual(Path(record["path"]).read_bytes(), actual)
            self.assertEqual((records[1]["kind"], records[1]["mime"]), ("image", "image/png"))
            self.assertEqual((records[0]["kind"], records[0]["mime"]), ("file", "text/plain"))
            self.assertTrue(output.getvalue().endswith("fake:继续\n"))

            # An explicit attachment on a later invocation belongs to that new message.
            resumed = subprocess.run([
                sys.executable, str(ROOT / "ox-harness-bridge.py"), "--chat", endpoint,
                "--resume", session.id, "--attach", str(first)
            ], input="再读", text=True, capture_output=True, timeout=12,
                env={**os.environ, "OX_BRIDGE_TOKEN": self.token})
            self.assertEqual(resumed.returncode, 0, resumed.stderr)
            self.assertEqual(len(session.uploads), 4)
            self.assertEqual(len({record["source"] for record in session.uploads.values()}), 2)

    def test_terminal_attachments_require_verified_receipts_before_submitting(self):
        sid = self.create()["session_id"]
        endpoint = f"http://127.0.0.1:{self.port}"
        original = bridge.Handler.send_json
        with tempfile.TemporaryDirectory() as local:
            first = Path(local) / "first.bin"
            second = Path(local) / "second.bin"
            first.write_bytes(b"a")
            second.write_bytes(b"b")
            for fail_on, wrong in (("PUT", {"bytes": True}), ("PUT", {"source": "0" * 64}),
                                   ("GET", {"name": "different.bin"})):
                with self.subTest(method=fail_on, wrong=wrong):
                    def change_receipt(handler, code, obj):
                        receipt = obj.get("attachment")
                        if receipt and handler.command == fail_on and receipt["name"] == second.name:
                            obj = dict(obj, attachment={**receipt, **wrong})
                        return original(handler, code, obj)
                    args = bridge.parse_args(["--chat", endpoint, "--resume", sid,
                                              "--attach", str(first), "--attach", str(second), "--attach", str(second)])
                    with mock.patch.object(bridge.Handler, "send_json", change_receipt), \
                         mock.patch.object(self.bridge, "run_turn", wraps=self.bridge.run_turn) as turns:
                        with self.assertRaisesRegex(ValueError, "附件回执与本地文件不符"):
                            bridge.chat_from_terminal(args, self.token, io.StringIO("须完整发送"), io.StringIO(), io.StringIO())
                    turns.assert_not_called()
                    self.assertEqual(self.bridge.registry.get(sid).turn_count, 0)

    def test_terminal_rechecks_repeated_attachments_using_the_selected_bytes(self):
        original_upload = self.bridge.upload
        send_json = bridge.Handler.send_json

        def existing_receipt(handler, code, obj):
            if handler.command == "PUT" and code == 201:
                return send_json(handler, 200, {"attachment": obj["attachment"]})
            return send_json(handler, code, obj)

        for change in ("remove", "edit"):
            with self.subTest(change=change), tempfile.TemporaryDirectory() as local:
                sid = self.create()["session_id"]
                source = Path(local) / "说明.txt"
                source.write_bytes(b"selected bytes\r\n")

                def change_files_after_upload(*args):
                    result = original_upload(*args)
                    if uploads.call_count == 1:
                        source.write_bytes(b"updated after selection")
                        stored = self.bridge.uploaded(args[0], args[1])
                        target = Path(stored["path"])
                        if change == "edit":
                            target.write_bytes(b"edited on host")
                        else:
                            target.unlink()
                    return result

                args = bridge.parse_args(["--chat", f"http://127.0.0.1:{self.port}", "--resume", sid,
                                          "--attach", str(source), "--attach", str(source)])
                expected = self.assertRaisesRegex(ValueError, "attachment file changed") if change == "edit" else nullcontext()
                with mock.patch.object(bridge.Handler, "send_json", existing_receipt), \
                     mock.patch.object(self.bridge, "upload", side_effect=change_files_after_upload) as uploads, expected:
                    bridge.chat_from_terminal(args, self.token, io.StringIO("读取"), io.StringIO(), io.StringIO())
                session = self.bridge.registry.get(sid)
                self.assertEqual((uploads.call_count, len(session.uploads)), (2, 1))
                self.assertEqual(session.turn_count, 0 if change == "edit" else 1)
                record = next(iter(session.uploads.values()))
                target = self.bridge.upload_directory(session) / record["file"]
                self.assertEqual(target.read_bytes(), b"edited on host" if change == "edit" else b"selected bytes\r\n")
                self.assertEqual(source.read_bytes(), b"updated after selection")

    def test_terminal_attachment_failure_on_old_host_or_invalid_token_skips_turn(self):
        sid = self.create()["session_id"]
        with tempfile.TemporaryDirectory() as local:
            source = Path(local) / "note.txt"
            source.write_text("first")
            args = bridge.parse_args(["--chat", f"http://127.0.0.1:{self.port}", "--resume", sid,
                                      "--attach", str(source)])
            def no_upload(handler):
                handler.send_json(405, {"ok": False})
            with mock.patch.object(bridge.Handler, "do_PUT", no_upload):
                for token, message in (("invalid", "令牌无效"), (self.token, "找不到附件接口")):
                    with self.assertRaisesRegex(ValueError, message):
                        bridge.chat_from_terminal(args, token, io.StringIO("读取"), io.StringIO(), io.StringIO())
            session = self.bridge.registry.get(sid)
            self.assertEqual((session.turn_count, session.uploads), (0, {}))

    def test_terminal_attachment_limits_and_empty_input_do_not_contact_host(self):
        endpoint = f"http://127.0.0.1:{self.port}"
        with tempfile.TemporaryDirectory() as local, mock.patch.object(bridge, "terminal_request") as network:
            def send(files, text="发送"):
                flags = [part for path in files for part in ("--attach", str(path))]
                args = bridge.parse_args(["--chat", endpoint, "--harness", "fake", *flags])
                bridge.chat_from_terminal(args, self.token, io.StringIO(text), io.StringIO(), io.StringIO())

            missing = Path(local) / "missing"
            with mock.patch("sys.stderr", new_callable=io.StringIO), self.assertRaises(SystemExit):
                bridge.parse_args(["--attach", str(missing)])
            send([missing], "   \n")
            first = Path(local) / "first.txt"
            first.write_bytes(b"1234")
            with self.assertRaises(FileNotFoundError):
                send([first, missing])
            with self.assertRaisesRegex(ValueError, "最多可发送 8"):
                send([first] * 9)
            with mock.patch.object(bridge, "MAX_UPLOAD_TOTAL", 7), self.assertRaisesRegex(ValueError, "合计"):
                send([first, first])
            first.write_bytes(b"")
            with self.assertRaisesRegex(ValueError, "为空"):
                send([first])
            for name, limit in (("photo.png", bridge.MAX_UPLOAD_IMAGE), ("file.bin", bridge.MAX_UPLOAD_FILE)):
                path = Path(local) / name
                with path.open("wb") as stream:
                    stream.truncate(limit + 1)
                with self.assertRaisesRegex(ValueError, "超过"):
                    send([path])
            network.assert_not_called()

    def test_chat_approval_uses_source_terminal_and_denies_piped_input(self):
        class Keyboard(io.StringIO):
            def isatty(self):
                return True

        uri = f"http://127.0.0.1:{self.port}"
        for backend in ("agy", "opencode"):
            args = bridge.parse_args(["--chat", uri, "--harness", backend, "--model", "fixture-model"])
            with self.subTest(backend=backend), self.executable_fixture(backend, ACP_FIXTURE), \
                    mock.patch.object(self.bridge.args, "opencode_acp", True):
                for stream in (Keyboard("approve fixture\ny\n"), io.StringIO("reject fixture")):
                    answer, status = io.StringIO(), io.StringIO()
                    bridge.chat_from_terminal(args, self.token, stream, answer, status)
                    self.assertIn("你好", answer.getvalue())
                    self.assertIn("demo.txt" if stream.isatty() else "已拒绝", status.getvalue())

    def test_opencode_session_approval_survives_reload_without_changing_other_sessions(self):
        class Keyboard(io.StringIO):
            def isatty(self):
                return True

        with self.executable_fixture("opencode", ACP_FIXTURE):
            plain = self.create("opencode", model="fixture-model")
            approved = self.create("opencode", model="fixture-model", permission_mode=bridge.OPENCODE_APPROVAL_MODE)
            self.assertEqual((plain["transport"], approved["transport"]), ("run-session", "acp"))
            args = bridge.parse_args(["--chat", f"http://127.0.0.1:{self.port}", "--resume", approved["session_id"]])
            answer, status = io.StringIO(), io.StringIO()
            bridge.chat_from_terminal(args, self.token, Keyboard("approve fixture\ny\n"), answer, status)
            self.assertIn("demo.txt", status.getvalue())
            self.assertIn("你好", answer.getvalue())
            cold = bridge.Bridge(self.bridge.args)
            legacy = cold.registry.get(plain["session_id"])
            selected = cold.registry.get(approved["session_id"])
            self.assertFalse(cold.opencode_uses_acp(legacy))
            self.assertTrue(cold.opencode_uses_acp(selected))
            self.assertEqual((legacy.turn_count, selected.turn_count), (0, 1))
            _, live = self.request("GET", "/v1/sessions/" + plain["session_id"])
            self.assertEqual(live["session"]["transport"], "run-session")
            with mock.patch.object(self.bridge.args, "opencode_acp", True):
                self.assertTrue(cold.opencode_uses_acp(legacy))
                self.assertTrue(cold.opencode_uses_acp(selected))

    def test_opencode_uses_session_workdir_for_new_and_resumed_turns(self):
        script = """
import json, os, sys
from pathlib import Path
directory = Path.cwd()
body = [str(directory), os.environ.get("PWD"), "--session" in sys.argv]
print(json.dumps({"type": "text", "sessionID": "ses_" + directory.name,
                  "part": {"text": json.dumps(body)}}))
"""
        with tempfile.TemporaryDirectory(dir=self.tmp.name) as root, \
                self.executable_fixture("opencode-workdir", script), \
                mock.patch.dict(os.environ, {"PWD": root}):
            projects = [Path(root, "project A"), Path(root, "project B")]
            for path in projects:
                path.mkdir()
            sessions = [self.create("opencode", cwd=str(path)) for path in projects]
            for i, resumed in [(0, False), (1, False), (0, True)]:
                events = self.turn(sessions[i]["session_id"], "Working directory")
                result = next(event for event in events if event["type"] == "done")
                self.assertEqual(json.loads(result["text"]),
                                 [str(projects[i]), str(projects[i]), resumed])
            self.assertEqual(os.environ["PWD"], root)

    def test_opencode_health_reports_selected_transport_and_permissions(self):
        for enabled, transport in ((False, "run-session"), (True, "acp")):
            with mock.patch.object(self.bridge.args, "opencode_acp", enabled), \
                    mock.patch.object(bridge.shutil, "which", return_value=None):
                health = self.bridge.health("opencode")["harnesses"]["opencode"]
            self.assertEqual(health["transport"], transport)
            self.assertEqual(health["capabilities"]["interactivePermissions"], enabled)
            self.assertIn(bridge.OPENCODE_APPROVAL_MODE, health["capabilities"]["sessionPermissionModes"])

    def test_terminal_selects_detected_cli_before_creating_session(self):
        class Keyboard(io.StringIO):
            def isatty(self):
                return True

        uri = f"http://127.0.0.1:{self.port}"
        args = bridge.parse_args(["--chat", uri, "--model", "fixture-model"])
        before = set(self.bridge.registry.sessions)
        with mock.patch.object(bridge, "installed_backends", return_value=["agy", "fake", "agy", "future"]):
            bridge.chat_from_terminal(args, self.token, Keyboard("\n"), io.StringIO(), io.StringIO())
            self.assertEqual(before, set(self.bridge.registry.sessions))
            status, answer = io.StringIO(), io.StringIO()
            with self.executable_fixture("agy-selection", ACP_FIXTURE):
                bridge.chat_from_terminal(args, self.token, Keyboard("bad option\n1\nhello\nn\n"), answer, status)
            self.assertIn("你好", answer.getvalue())
            self.assertEqual(status.getvalue().count("(agy)"), 1)
            self.assertNotIn("future", status.getvalue())
            self.assertIn("请输入列表中的编号", status.getvalue())
        created, = set(self.bridge.registry.sessions) - before
        self.assertEqual(self.bridge.registry.get(created).harness, "agy")

    def test_terminal_backend_listing_and_piped_input_do_not_create_sessions(self):
        uri = f"http://127.0.0.1:{self.port}"
        cli = [sys.executable, str(ROOT / "ox-harness-bridge.py")]
        env = {**os.environ, "OX_BRIDGE_TOKEN": self.token}
        before = set(self.bridge.registry.sessions)
        with mock.patch.object(bridge, "installed_backends", return_value=["claude", "agy"]) as inventory:
            listed = subprocess.run([*cli, "--list-harnesses", uri], capture_output=True, text=True, env=env, timeout=8)
            self.assertEqual((listed.returncode, listed.stdout.splitlines()), (0, ["claude", "agy"]), listed.stderr)
            piped = subprocess.run([*cli, "--chat", uri], input="choose a model", capture_output=True,
                                   text=True, env=env, timeout=8)
            self.assertNotEqual(piped.returncode, 0)
            self.assertIn("--harness", piped.stderr)
            inventory.assert_called_once_with()
        self.assertEqual(before, set(self.bridge.registry.sessions))

    def test_terminal_receiver_requires_original_mark_native_and_settings(self):
        ordinary = self.create()
        self.assertIs(ordinary["terminal_sync"], False)
        self.assertNotIn("terminal_settings", ordinary)
        old = self.bridge.registry.get(ordinary["session_id"]).to_json()
        old.pop("terminal_sync")
        self.assertNotIn("terminal_sync", self.bridge.session_info(bridge.Session.from_json(old)))
        created = self.create(terminal_sync=True)
        sid = created["session_id"]
        route = "/v1/sessions/" + sid
        self.assertFalse(created["terminal_settings"]["ready"])
        self.turn(sid, "initial message")
        info = self.request("GET", route)[1]["session"]
        settings = info["terminal_settings"]
        self.assertTrue(settings["ready"] and settings["default_cwd"] and settings["system_empty"])
        self.assertFalse(settings["interactive_permissions"])
        self.assertNotIn("system", info)
        recovered = bridge.Session.from_json(self.bridge.registry.get(sid).to_json())
        self.assertEqual(self.bridge.session_info(recovered)["terminal_settings"]["receipt"], settings["receipt"])
        common = {"text": "current message", "resume_event_stream": True, "terminal_receipt": settings["receipt"]}
        for changes in ({"terminal_receipt": "0" * 64}, {"interactive_permissions": True},
                        {"memory_context": {"records": ["private"]}}, {"history_attachments": ["old"]}):
            with self.assertRaises(urllib.error.HTTPError) as error:
                self.request("POST", route + "/turns", {**common, **changes}, raw=True)
            self.assertEqual(error.exception.code, 409)
            error.exception.close()
        for method, suffix, body, headers in (
                ("POST", "/compact", {"terminal_receipt": "different"}, {}),
                ("PUT", "/attachments/" + "0" * 64, {}, {"X-Ox-Terminal-Receipt": "different"})):
            with self.assertRaises(urllib.error.HTTPError) as error:
                self.request(method, route + suffix, body, headers=headers)
            self.assertEqual(error.exception.code, 409)
            error.exception.close()
        self.assertEqual(self.request("GET", route)[1]["session"]["turn_count"], 1)
        code, raw = self.request("POST", route + "/turns", common, raw=True)
        self.assertEqual(code, 200)
        self.assertEqual(json.loads(raw.splitlines()[-1])["native_session"], info["native_session"])
        self.assertEqual(self.request("GET", route)[1]["session"]["turn_count"], 2)

    def test_terminal_retry_receipt_requires_a_final_error_before_results(self):
        sid = self.create(terminal_sync=True)["session_id"]
        route = f"/v1/sessions/{sid}"
        self.turn(sid, "Initial message")
        receipt = self.request("GET", route)[1]["session"]["terminal_settings"]["receipt"]

        def rejected(_session, prompt, *_args):
            if prompt == "Tool used":
                yield {"type": "tool_call", "name": "write", "id": "fixture"}
            if prompt == "Output sent":
                yield {"type": "text", "text": "Partial response"}
            if prompt == "Process lost":
                raise OSError("Fixture disconnected")
            yield {"type": "error", "message": "Provider unavailable"}

        with mock.patch.dict(bridge.TURNERS, {"fake": rejected}):
            for prompt, retry in (("Provider down", True), ("Tool used", False),
                                  ("Output sent", False), ("Process lost", False)):
                with self.subTest(prompt=prompt):
                    code, raw = self.request(
                        "POST", route + "/turns", {"text": prompt, "terminal_receipt": receipt},
                        headers={"X-Ox-Turn-Request-Id": bridge.uuid.uuid4().hex}, raw=True,
                    )
                    self.assertEqual(code, 200)
                    terminal = json.loads(raw.splitlines()[-1])
                    self.assertEqual(terminal["type"], "error")
                    self.assertIs(terminal.get("terminal_retry", False), retry)

    def test_only_explicit_terminal_continuations_enter_history(self):
        sid = self.create()["session_id"]
        other = self.create()["session_id"]
        path = f"/v1/sessions/{sid}/continuations"
        args = bridge.parse_args(["--chat", f"http://127.0.0.1:{self.port}", "--resume", sid, "--sync", "--share"])
        marker = "普通聊天"
        self.request("POST", f"/v1/sessions/{sid}/turns",
                     {"text": marker, "sync": True, "source": "terminal", "resume_event_stream": True}, raw=True)
        self.assertEqual(self.request("GET", path)[1]["continuations"], [])
        answer, output = io.StringIO(), io.StringIO()
        bridge.chat_from_terminal(args, self.token, io.StringIO("保存这句"), answer, output)
        self.assertEqual(answer.getvalue(), "fake:保存这句\n")
        watch = re.search(r"观看码 ([A-Z2-7]{12})", output.getvalue())[1]
        for method in ("GET", "HEAD", "POST"):
            with self.assertRaises(urllib.error.HTTPError) as denied:
                self.request(method, path, token=watch)
            self.assertEqual(denied.exception.code, 401)
            denied.exception.close()
        page = self.request("GET", path + "?after=0")[1]
        self.assertEqual((page["session_id"], page["harness"], page["next_after"], page["retained_after"], page["has_more"]),
                         (sid, "fake", 1, 0, False))
        row, = page["continuations"]
        self.assertEqual((row["status"], row["seq"], row["user_text"], row["assistant_text"]),
                         ("completed", 1, "保存这句", "fake:保存这句"))
        self.assertEqual(row["activity"], [{"kind": "tool", "name": "echo", "status": "completed"}])
        self.assertRegex(row["turn_id"], "^[a-f0-9]{32}$")
        self.assertLessEqual(row["created_at"], row["finished_at"])
        self.assertEqual(self.request("GET", path + "?after=0")[1], page)
        self.assertEqual(self.request("GET", path + "?after=1")[1]["continuations"], [])
        self.assertEqual(self.request("GET", f"/v1/sessions/{other}/continuations")[1]["continuations"], [])
        self.assertNotIn(marker, json.dumps(page, ensure_ascii=False))
        self.request("DELETE", f"/v1/sessions/{sid}")
        with self.assertRaises(urllib.error.HTTPError) as deleted:
            self.request("GET", path)
        self.assertEqual(deleted.exception.code, 404)
        deleted.exception.close()
        with self.bridge.continuations.connection() as db:
            self.assertFalse(db.execute("SELECT 1 FROM turns WHERE sid=?", (sid,)).fetchone())

    def test_continuation_activity_uses_paired_events_in_first_seen_order(self):
        sid = self.create()["session_id"]
        path = f"/v1/sessions/{sid}/continuations"
        filler_names = [f"tool-{i}" for i in range(25)]

        def events(*args, **kwargs):
            yield from (
                {"type": "tool_result", "id": "orphan", "name": "read", "is_error": False},
                {"type": "tool_result", "id": "shared-id", "is_error": True},
                {"type": "tool_call", "id": "shared-id", "name": "mcp.read:notes",
                 "arguments": "sample input data"},
                {"type": "permission_request", "approval_id": "shared-id", "title": "Review sample",
                 "detail": "/tmp/notes"},
                {"type": "tool_call", "id": "shared-id", "name": "duplicate"},
                {"type": "tool_result", "id": "other-id", "name": "mcp.read:notes", "is_error": True},
                {"type": "tool_result", "id": "shared-id", "is_error": "false"},
                {"type": "permission_answered", "approval_id": "other-id", "allowed": False},
                {"type": "permission_answered", "approval_id": "shared-id", "allowed": 1},
                {"type": "permission_request", "approval_id": "shared-id", "title": "Duplicate review"},
                {"type": "tool_call", "id": "invalid-path", "name": "./sample.txt"},
                {"type": "tool_result", "id": "invalid-path", "name": "read", "is_error": False},
                {"type": "tool_call", "id": "invalid-length", "name": "a" * 97},
                {"type": "tool_call", "id": "invalid-name", "name": "工具"},
                {"type": "tool_call", "id": ["invalid-id"], "name": "read"},
                {"type": "permission_request", "approval_id": " "},
                {"type": "tool_call", "id": "failed-id", "name": "write"},
                {"type": "permission_request", "approval_id": "denied-id"},
                {"type": "tool_call", "id": "pending-id", "name": "search"},
                {"type": "permission_request", "approval_id": "expired-id"},
                {"type": "permission_request", "approval_id": "pending-id"},
                {"type": "tool_result", "id": "failed-id", "is_error": True},
                {"type": "tool_result", "id": "pending-id", "content": "sample result data"},
                {"type": "permission_answered", "approval_id": "denied-id", "allowed": False},
                {"type": "permission_expired", "approval_id": "expired-id"},
                {"type": "status", "state": "permission_allowed"},
                {"type": "thinking", "text": "sample intermediate thought"},
            )
            for name in (*filler_names, "over-limit"):
                yield {"type": "tool_call", "id": name, "name": name}
            yield {"type": "permission_request", "approval_id": "over-limit"}
            yield {"type": "tool_result", "id": "shared-id", "is_error": False}
            yield {"type": "tool_result", "id": "shared-id", "is_error": True}
            yield {"type": "permission_answered", "approval_id": "shared-id", "allowed": True}
            yield {"type": "permission_expired", "approval_id": "shared-id"}
            yield {"type": "done", "text": "answer", "session_id": sid}

        with mock.patch.object(self.bridge, "run_turn", events):
            _, raw = self.request("POST", path, {"text": "query", "after": 0, "turn_id": "a" * 32}, raw=True)
            self.assertEqual(json.loads(raw.splitlines()[-1])["type"], "done")
        row, = self.request("GET", path)[1]["continuations"]
        expected = [
            {"kind": "tool", "name": "mcp.read:notes", "status": "completed"},
            {"kind": "approval", "status": "approved"},
            {"kind": "tool", "name": "write", "status": "failed"},
            {"kind": "approval", "status": "denied"},
            {"kind": "tool", "name": "search", "status": "unconfirmed"},
            {"kind": "approval", "status": "expired"},
            {"kind": "approval", "status": "unconfirmed"},
            *({"kind": "tool", "name": name, "status": "unconfirmed"} for name in filler_names),
        ]
        self.assertEqual(row["activity"], expected)
        with self.bridge.continuations.connection() as db:
            stored, size = db.execute("SELECT activity, bytes FROM turns WHERE sid=?", (sid,)).fetchone()
        self.assertEqual(json.loads(stored), expected)
        self.assertEqual(size, len(stored.encode()) + len(b'"query"') + len(b'"answer"'))

    def test_gui_publication_expiry_capacity_and_native_identity(self):
        self.bridge.set_gui_sharing(True)
        self.addCleanup(self.bridge.set_gui_sharing, False)
        terminal = self.create(terminal_sync=True)["session_id"]
        first, second = (self.create()["session_id"] for _ in range(2))
        for sid in (terminal, first, second):
            self.assertEqual(self.turn(sid, "ready")[-1]["type"], "done")
        with self.assertRaises(bridge.SessionOperationError) as denied:
            self.bridge.publish_gui_share(terminal, {})
        self.assertEqual(denied.exception.code, "gui_session_not_ready")
        with mock.patch.object(bridge.GuiShare, "capacity", 1):
            previous = self.bridge.publish_gui_share(first, {"recent_messages": [
                {"role": "user", "text": "原问题"}, {"role": "assistant", "text": "原答复"}
            ]})
            with self.assertRaises(bridge.SessionOperationError) as full:
                self.bridge.publish_gui_share(second, {})
            self.assertEqual(full.exception.code, "gui_share_limit")
            self.bridge.gui_shares[previous["session_id"]].expires = 0
            share = self.bridge.publish_gui_share(second, {})
            self.bridge.gui_shares[share["session_id"]].expires -= 60
            retry = self.bridge.publish_gui_share(second, {})
            self.assertEqual(retry["session_id"], share["session_id"])
            self.assertLessEqual(retry["expires_in"], share["expires_in"] - 60)
        self.assertEqual([row["session_id"] for row in self.bridge.list_gui_shares()], [share["session_id"]])
        with self.assertRaises(bridge.SessionOperationError) as expired:
            self.bridge.gui_share_history(previous["session_id"], {"receipt": previous["receipt"], "after": 0})
        self.assertEqual(expired.exception.code, "gui_share_unavailable")

        sess = self.bridge.registry.get(second)
        self.assertIsNone(self.bridge.gui_share_status(first))
        self.assertEqual(self.bridge.gui_share_status(second)["title"], share["title"])
        with sess.lock:
            self.assertEqual([row["session_id"] for row in self.bridge.list_gui_shares()], [share["session_id"]])
            with mock.patch.object(sess, "native", "changed-native"):
                self.assertIsNone(self.bridge.gui_share_status(second))
                self.assertEqual(self.bridge.list_gui_shares(), [])
                with self.assertRaises(bridge.SessionOperationError) as closed:
                    self.bridge.gui_share_history(share["session_id"], {"receipt": share["receipt"], "after": 0})
                self.assertEqual(closed.exception.code, "gui_share_unavailable")
        near_precision_change = bridge.GuiShare(sess, (), "", 124.4)
        self.assertEqual(near_precision_change.public(0, 124.4)["expires_in"],
                         bridge.GuiShare.ttl)
        alias = share["session_id"]
        raw_delta = json.dumps({"type": "delta", "text": "片段", "session_id": sess.id, "event_seq": 1}).encode()
        self.assertEqual(json.loads(bridge.gui_continuation_event(alias, raw_delta)),
                         {"type": "text", "text": "片段", "session_id": alias, "event_seq": 1})

        def wrong_native(*args):
            yield {"type": "session", "native_session": "other-native"}

        prompt = {"receipt": share["receipt"], "after": 0, "turn_id": bridge.uuid.uuid4().hex, "text": "继续"}
        with mock.patch.dict(bridge.TURNERS, {"fake": wrong_native}):
            replay = self.bridge.start_gui_continuation(alias, prompt)
            with replay.listen(0) as lines:
                self.assertEqual([json.loads(line)["type"] for line in lines if line.strip()], ["error"])
        self.assertEqual(sess.native, second)
        page = self.bridge.gui_share_history(alias, {"receipt": share["receipt"], "after": 0})
        self.assertEqual(page["continuations"][0]["status"], "failed")

    def test_gui_progress_reuses_public_fields_and_keeps_event_sequence(self):
        alias = "oxg_" + "a" * 32
        private = {"session_id": "local-session", "native_session": "local-native", "id": "tool-private",
                   "system": "persona-private", "arguments": "argument-private", "content": "result-private",
                   "approval_id": "approval-private", "title": "title-private", "detail": "detail-private"}
        rows = [
            ({"type": "thinking", "text": "正在核对"}, {"type": "thinking", "text": "正在核对"}),
            ({"type": "tool_call", "name": "workspace.读取"}, {"type": "tool_call", "name": "workspace.读取"}),
            ({"type": "tool_result", "name": "workspace.读取", "is_error": True},
             {"type": "tool_result", "name": "workspace.读取", "is_error": True}),
            ({"type": "tool_result", "name": "/private/path"}, {"type": "tool_result", "is_error": False}),
            ({"type": "permission_request"}, {"type": "permission"}),
            ({"type": "permission_answered", "allowed": False}, {"type": "permission_resolved"}),
            ({"type": "permission_expired"}, {"type": "permission_resolved"}),
            ({"type": "error", "message": "error-private"},
             {"type": "error", "message": "The Host could not finish this continuation"}),
        ]
        for seq, (raw, expected) in enumerate(rows, start=1):
            with self.subTest(event=raw["type"], seq=seq):
                line = json.dumps({**private, **raw, "event_seq": seq}).encode()
                self.assertEqual(json.loads(bridge.gui_continuation_event(alias, line)),
                                 {**expected, "session_id": alias, "event_seq": seq})
        self.assertEqual(bridge.gui_continuation_event(alias, b"\n"), b"\n")

    def test_gui_approval_projection_preserves_order_and_keeps_watch_read_only(self):
        alias = "oxg_" + "a" * 32
        approval = "b" * 32
        output, status = io.StringIO(), io.StringIO()
        viewer = bridge.TerminalReply(output, status)
        for sequence, (kind, details, public_kind) in enumerate([
            ("permission_request", {"title": "Read file", "detail": "notes.txt"}, "permission"),
            ("permission_answered", {"allowed": False}, "permission_resolved"),
            ("permission_expired", {}, "permission_resolved"),
        ], start=1):
            event = {"type": kind, "event_seq": sequence, "session_id": "private", "internal": "private",
                     "approval_id": approval, **details}
            line = json.dumps(event).encode()
            public = json.loads(bridge.watch_event(line))
            self.assertEqual(public, {"seq": sequence, "type": public_kind})
            viewer.write(public)
            origin = "phone" if kind == "permission_request" else None
            projected = bridge.gui_continuation_event(
                alias, line, approvals=True, pending_approval_origin=lambda _: origin)
            self.assertEqual(json.loads(projected),
                             {"type": kind, "event_seq": sequence, "session_id": alias,
                              "approval_id": approval, **details})
        self.assertEqual(output.getvalue(), "")
        self.assertEqual(status.getvalue(), "\n[等待审批]\n\n[审批已结束]\n\n[审批已结束]\n")

    def test_gui_replay_projects_only_the_current_pending_approval_before_its_result(self):
        self.bridge.set_gui_sharing(True)
        self.addCleanup(self.bridge.set_gui_sharing, False)
        pairing = self.bridge.device_pairing
        device = pairing.redeem({"code": pairing.issue(), "name": "Replay test"})
        observer = pairing.redeem({"code": pairing.issue(), "name": "Replay observation test"})
        self.addCleanup(pairing.revoke, device["device"]["id"])
        self.addCleanup(pairing.revoke, observer["device"]["id"])
        with self.executable_fixture("agy-replay-fixture", ACP_FIXTURE):
            sid = self.create(harness="agy", model="fixture-model")["session_id"]
            self.assertEqual(self.turn(sid, "ready")[-1]["type"], "done")
        sess = self.bridge.registry.get(sid)
        share = self.bridge.publish_gui_share(sid, {})
        alias, token = share["session_id"], device["token"]
        replay = bridge.TurnReplay(gui_activity_changed=self.bridge.notify_gui_activity)
        scope = bridge.GuiApprovalScope(alias, replay.id, pairing.token_digest(token))
        replay.gui_approval = scope
        handler = object.__new__(bridge.Handler)
        handler.server = self.server

        def project(receiver=token):
            lines = handler.gui_replay_events(alias, share["receipt"], receiver, replay, replay.lines)
            return [json.loads(line) for line in lines]

        with closing(self.bridge.request_permission(sess, None, "Read file", "notes.txt",
                                                    time.monotonic() + 60, gui_scope=scope)) as permissions:
            request = next(permissions)
            replay.publish(request)
            approval_id = request["approval_id"]
            marker = {"type": "permission_resolved", "event_seq": 1, "session_id": alias}
            self.assertEqual(project(), [marker])
            with self.bridge.permission_lock:
                pending = self.bridge.pending_permissions[(sid, approval_id)]
                pending["published"] = True
            self.assertEqual(project(), [{**request, "event_seq": 1, "session_id": alias}])
            settings = (("expired", {"deadline": 0}), ("other_scope", {"gui_scope": bridge.GuiApprovalScope(*scope)}))
            for case, fields in settings:
                with self.subTest(case=case), mock.patch.dict(pending, fields):
                    self.assertEqual(project(), [marker])
            for field, value in (("gui_approval_id", "0" * 32), ("cancelled", True)):
                with self.subTest(field=field), mock.patch.object(replay, field, value):
                    self.assertEqual(project(), [marker])
            self.assertTrue(self.bridge.decide_permission(sess, approval_id, "reject", gui_scope=scope))
            self.assertEqual(project(), [marker])
            self.assertEqual(project(observer["token"]), [marker])
            replay.publish(next(permissions))
            answered = {"type": "permission_answered", "event_seq": 2, "session_id": alias,
                        "approval_id": approval_id, "allowed": False}
            self.assertEqual(project(), [marker, answered])

    def test_gui_share_expiry_releases_pending_permission_and_returns_native_reject(self):
        self.bridge.set_gui_sharing(True)
        self.addCleanup(self.bridge.set_gui_sharing, False)
        pairing = self.bridge.device_pairing
        device = pairing.redeem({"code": pairing.issue(), "name": "Expiration test"})
        self.addCleanup(pairing.revoke, device["device"]["id"])
        with self.executable_fixture("agy-fixture", ACP_FIXTURE):
            sid = self.create(harness="agy", model="fixture-model")["session_id"]
            self.assertEqual(self.turn(sid, "ready")[-1]["type"], "done")
            share = self.bridge.publish_gui_share(sid, {})
            alias = share["session_id"]
            turn_id = bridge.uuid.uuid4().hex
            replay = self.bridge.start_gui_continuation(
                alias, {"receipt": share["receipt"], "turn_id": turn_id, "after": share["after"],
                        "text": "waiting for approval", "interactive_permissions": True},
                device_token=device["token"],
            )
            with replay.listen(0) as lines:
                stream = (json.loads(line) for line in lines if line.strip())
                request = next(row for row in stream if row["type"] == "permission_request")
                with self.bridge.gui_share_lock:
                    self.bridge.gui_shares[alias].expires = 0
                rest = list(stream)
            self.assertEqual((rest[0]["type"], rest[0]["approval_id"]),
                             ("permission_expired", request["approval_id"]))
            self.assertEqual(rest[-1]["type"], "done")
            self.assertTrue(any(row.get("state") == "permission_denied" for row in rest))
            with self.bridge.permission_lock:
                self.assertNotIn((sid, request["approval_id"]), self.bridge.pending_permissions)
            with self.assertRaises(bridge.SessionOperationError) as expired:
                self.bridge.decide_gui_permission(
                    alias, {"receipt": share["receipt"], "turn_id": turn_id,
                            "approval_id": request["approval_id"], "decision": "allow_once"},
                    device_token=device["token"],
                )
            self.assertEqual((expired.exception.status, expired.exception.code), (404, "gui_share_unavailable"))

    def test_terminal_live_link_is_directed_to_running_synced_turn_only(self):
        for flags in (["--live-sync"], ["--sync", "--share"]):
            with self.subTest(flags=flags):
                sid = self.create()["session_id"]
                other = self.create()["session_id"]
                path = f"/v1/sessions/{sid}/continuations"
                args = bridge.parse_args(["--chat", f"http://127.0.0.1:{self.port}", "--resume", sid, *flags])
                issued, release = threading.Event(), threading.Event()
                original_issue = self.bridge.issue_watch
                original_turn = self.bridge.run_turn

                def issue(*args):
                    receipt = original_issue(*args)
                    issued.set()
                    return receipt

                def gated(*args, **kwargs):
                    release.wait(8)
                    yield from original_turn(*args, **kwargs)

                answer, status = io.StringIO(), io.StringIO()
                with mock.patch.object(self.bridge, "issue_watch", issue), mock.patch.object(self.bridge, "run_turn", gated), concurrent.futures.ThreadPoolExecutor() as pool:
                    client = pool.submit(bridge.chat_from_terminal, args, self.token, io.StringIO("书号"), answer, status)
                    try:
                        self.assertTrue(issued.wait(4))
                        page = self.request("GET", path)[1]
                        self.assertIs(page["supports_live_view"], True)
                        row, = page["continuations"]
                        self.assertEqual((row["status"], page["next_after"]), ("running", 0))
                        self.assertFalse(self.request("GET", f"/v1/sessions/{other}/continuations")[1]["continuations"])
                        if args.live_sync:
                            code = row["live_view"]
                            self.assertEqual(self.bridge.find_watch(code).id, row["turn_id"])
                            turn = f"/v1/sessions/{sid}/turns/{row['turn_id']}"
                            self.request("DELETE", turn + "/watch")
                            self.assertNotIn("live_view", self.request("GET", path)[1]["continuations"][0])
                        else:
                            self.assertNotIn("live_view", row)
                    finally:
                        release.set()
                    client.result(timeout=5)
                final, = self.request("GET", path)[1]["continuations"]
                self.assertNotIn("live_view", final)
                self.assertEqual(final["assistant_text"], "fake:书号")
                if args.live_sync:
                    self.assertNotIn(code, status.getvalue())
                    self.assertNotIn(code, json.dumps(self.bridge.registry.get(sid).to_json()))

    def test_continuation_retries_active_progress_and_stale_data(self):
        sid = self.create()["session_id"]
        path = f"/v1/sessions/{sid}/continuations"
        started, release = threading.Event(), threading.Event()
        original = self.bridge.run_turn
        def gated(*args, **kwargs):
            started.set()
            release.wait(5)
            yield from original(*args, **kwargs)
        item = {"text": "one", "after": 0, "turn_id": "a" * 32}
        with mock.patch.object(self.bridge, "run_turn", gated), concurrent.futures.ThreadPoolExecutor() as pool:
            try:
                one = pool.submit(self.request, "POST", path, item, raw=True)
                self.assertTrue(started.wait(2))
                duplicate = pool.submit(self.request, "POST", path, item, raw=True)
                active = self.request("GET", path)[1]
                self.assertEqual((active["next_after"], active["has_more"]), (0, False))
                row, = active["continuations"]
                self.assertEqual((row["status"], row["assistant_text"], row["finished_at"]), ("running", "", None))
                with self.assertRaises(urllib.error.HTTPError) as busy:
                    self.request("POST", path, {**item, "turn_id": "b" * 32}, raw=True)
                self.assertEqual(busy.exception.code, 409)
                busy.exception.close()
            finally:
                release.set()
            self.assertEqual(one.result(), duplicate.result())
        self.assertEqual(self.bridge.registry.get(sid).turn_count, 1)
        with self.assertRaises(urllib.error.HTTPError) as conflict:
            self.request("POST", path, {**item, "text": "changed"}, raw=True)
        self.assertEqual(conflict.exception.code, 409)
        conflict.exception.close()
        with mock.patch.object(self.bridge.continuations, "keep_per_session", 0):
            page = self.request("GET", path)[1]
            self.assertEqual((page["retained_after"], page["next_after"], page["continuations"]), (1, 1, []))
            with self.assertRaises(urllib.error.HTTPError) as stale:
                self.request("POST", path, item, raw=True)
            self.assertEqual(stale.exception.code, 409)
            stale.exception.close()
        self.assertEqual(self.bridge.registry.get(sid).turn_count, 1)

    def test_continuation_archive_reopens_paginates_and_marks_output_overflow(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            sess = bridge.Session("oxs_" + "0"*16, "opencode", directory)
            store = bridge.Continuations(root)
            activity = [{"kind": "tool", "name": "read", "status": "completed"}]
            origin = "terminal:" + "1" * 64
            other = bridge.Continuations(root / "unused")
            self.assertEqual(other.page(sess, 0)["continuations"], [])
            self.assertFalse(other.path.exists())
            for i in range(9):
                store.reserve(sess.id, i, f"{i:032x}", origin, "input")
                store.finish(sess.id, f"{i:032x}", "completed", "result", activity=activity)
            store.reserve(sess.id, 9, "b"*32, "hash", "large reply")
            store.finish(sess.id, "b"*32, "completed", "x"*store.text_limit, activity=activity)
            store.reserve(sess.id, 10, "c"*32, "hash", "unfinished")
            store.close()
            restored = bridge.Continuations(root)
            try:
                page = restored.page(sess, 0)
                self.assertTrue(page["has_more"])
                self.assertEqual((page["next_after"], len(page["continuations"])), (8, 8))
                rest = restored.page(sess, 8)
                self.assertEqual([row["status"] for row in rest["continuations"]],
                                 ["completed", "overflow", "interrupted"])
                self.assertEqual(rest["continuations"][0]["activity"], activity)
                self.assertTrue(all("activity" not in row for row in rest["continuations"][1:]))
                received = restored.page(sess, 8, terminal_origin=origin)["continuations"][0]
                self.assertEqual((received["seq"], received["user_text"], received["assistant_text"]), (9, "", ""))
                self.assertNotIn("activity", received)
                self.assertEqual(rest["continuations"][1]["user_text"], "large reply")
                self.assertEqual(rest["continuations"][1]["assistant_text"], "")
                self.assertEqual((rest["next_after"], rest["has_more"]), (11, False))
                with self.assertRaises(bridge.SessionOperationError) as ahead:
                    restored.page(sess, 12)
                self.assertEqual(ahead.exception.status, 409)
            finally:
                restored.close()

    def test_continuation_storage_retries_finalization_and_keeps_live_host_ownership(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            sess = bridge.Session("oxs_" + "1"*16, "opencode", directory)
            owner = bridge.Continuations(root)
            duplicate = bridge.Continuations(root)
            try:
                owner.reserve(sess.id, 0, "1"*32, "hash", "question")
                with self.assertRaises(bridge.SessionOperationError) as busy:
                    duplicate.page(sess, 0)
                self.assertEqual(busy.exception.status, 503)
                self.assertEqual(owner.page(sess, 0)["continuations"][0]["status"], "running")
                with owner.connection() as db:
                    db.execute("""CREATE TEMP TRIGGER delay_finish BEFORE UPDATE ON turns
                                  BEGIN SELECT RAISE(FAIL, 'temporarily unavailable'); END""")
                with self.assertRaises(bridge.SessionOperationError):
                    owner.finish(sess.id, "1"*32, "completed", "final response",
                                 activity=[{"kind": "approval", "status": "denied"}])
                owner.db.execute("DROP TRIGGER delay_finish")
                page = owner.page(sess, 0)
                self.assertEqual((page["next_after"], page["continuations"][0]["assistant_text"]), (1, "final response"))
                self.assertEqual(page["continuations"][0]["activity"], [{"kind": "approval", "status": "denied"}])
            finally:
                duplicate.close()
                owner.close()

    def test_gui_activity_reads_preexisting_continuation_timestamps(self):
        import sqlite3
        with tempfile.TemporaryDirectory() as directory:
            sess = bridge.Session("oxs_" + "0"*16, "opencode", directory)
            share = bridge.GuiShare(sess, (), "", time.monotonic())
            store = bridge.Continuations(Path(directory))
            created = int(time.time()) - 10
            with closing(sqlite3.connect(store.path)) as db, db:
                db.execute("""CREATE TABLE turns (
                    sid TEXT NOT NULL, seq INTEGER NOT NULL, turn_id TEXT NOT NULL, request_hash TEXT NOT NULL,
                    status TEXT NOT NULL, created_at INTEGER NOT NULL, finished_at INTEGER,
                    user_text TEXT NOT NULL, assistant_text TEXT NOT NULL, bytes INTEGER NOT NULL,
                    PRIMARY KEY(sid, seq), UNIQUE(sid, turn_id))""")
                db.execute("CREATE TABLE cursors (sid TEXT PRIMARY KEY, head INTEGER NOT NULL)")
                db.execute("INSERT INTO cursors VALUES(?,2)", (sess.id,))
                db.executemany("INSERT INTO turns VALUES(?,?,?,?,?,?,?,?,?,?)", [
                    (sess.id, 1, "1"*32, share.alias + ":" + "a"*64, "completed",
                     created, created + 2, "input", "reply", 12),
                    (sess.id, 2, "2"*32, share.alias + ":" + "b"*64, "running",
                     created + 4, None, "unfinished", "", 12),
                ])
            try:
                interrupted, saved = store.gui_activity(share)
                self.assertEqual((saved["status"], saved["started_at_ms"], saved["updated_at_ms"]),
                                 ("completed", created * 1000, (created + 2) * 1000))
                self.assertEqual((interrupted["status"], interrupted["started_at_ms"]),
                                 ("interrupted", (created + 4) * 1000))
                self.assertGreaterEqual(interrupted["updated_at_ms"], interrupted["started_at_ms"])
                self.assertEqual(store.page(sess, 0, share=share)["continuations"][0]["assistant_text"], "reply")
                self.assertTrue(all("activity" not in row for row in store.page(sess, 0)["continuations"]))
                store.reserve(sess.id, 2, "3"*32, share.alias + ":" + "c"*64, "new input")
                active = store.gui_activity(share)[0]
                self.assertEqual((active["seq"], active["status"]), (3, "running"))
                self.assertEqual(active["started_at_ms"], active["updated_at_ms"])
            finally:
                store.close()

    def test_sync_terminal_retries_post_after_missing_receipt_without_running_twice(self):
        sid = self.create()["session_id"]
        args = bridge.parse_args(["--chat", f"http://127.0.0.1:{self.port}", "--resume", sid, "--sync"])
        original = bridge.Handler.send_event_stream
        requests = []
        def drop_headers_once(handler, lines, turn_id):
            requests.append((handler.path, turn_id))
            if len(requests) == 1:
                handler.close_connection = True
                return
            original(handler, lines, turn_id)
        answer = io.StringIO()
        with mock.patch.object(bridge.Handler, "send_event_stream", drop_headers_once):
            bridge.chat_from_terminal(args, self.token, io.StringIO("confirmed once"), answer, io.StringIO())
        self.assertEqual(answer.getvalue(), "fake:confirmed once\n")
        self.assertEqual(len(requests), 2)
        self.assertEqual(requests[0], requests[1])
        self.assertEqual(self.bridge.registry.get(sid).turn_count, 1)

    def test_sync_unavailable_or_oversized_input_precedes_upload_and_model(self):
        sid = self.create()["session_id"]
        attachment = Path(self.tmp.name) / "handoff-input.txt"
        attachment.write_text("local only", encoding="utf-8")
        args = bridge.parse_args(["--chat", f"http://127.0.0.1:{self.port}", "--resume", sid,
                                  "--sync", "--attach", str(attachment)])
        def unavailable(handler):
            handler.send_response(501)
            handler.send_header("Content-Length", "0")
            handler.end_headers()
        with mock.patch.object(bridge.Handler, "do_HEAD", unavailable):
            with self.assertRaisesRegex(ValueError, "未提供"):
                bridge.chat_from_terminal(args, self.token, io.StringIO("local"), io.StringIO(), io.StringIO())
        with self.assertRaisesRegex(ValueError, "512 KiB"):
            bridge.chat_from_terminal(args, self.token, io.StringIO("x"*bridge.Continuations.text_limit), io.StringIO(), io.StringIO())
        sess = self.bridge.registry.get(sid)
        self.assertEqual((sess.turn_count, sess.uploads), (0, {}))
        self.assertEqual(self.request("GET", f"/v1/sessions/{sid}/continuations")[1]["continuations"], [])

    def test_sync_stopped_and_failed_turns_do_not_publish_partial_answers(self):
        sid = self.create()["session_id"]
        path = f"/v1/sessions/{sid}/continuations"
        reached = threading.Event()
        def events(sess, body, on_idle):
            yield {"type": "text", "text": "partial only", "session_id": sid}
            yield {"type": "tool_call", "id": "current", "name": "read", "session_id": sid}
            if body["text"] == "stop":
                reached.set()
                while True:
                    on_idle()
                    time.sleep(.02)
            elif body["text"] == "fail":
                yield {"type": "tool_result", "id": "current", "is_error": False,
                       "content": "private result", "session_id": sid}
                yield {"type": "tool_call", "id": "missing", "name": "unconfirmed", "session_id": sid}
                yield {"type": "permission_request", "approval_id": "fixture", "session_id": sid}
                yield {"type": "permission_answered", "approval_id": "fixture", "allowed": False, "session_id": sid}
                yield {"type": "error", "message": "private diagnostic", "session_id": sid}
            else:
                yield {"type": "thinking", "text": "private thinking", "session_id": sid}
                yield {"type": "done", "text": "", "session_id": sid}
        with mock.patch.object(self.bridge, "run_turn", events), concurrent.futures.ThreadPoolExecutor() as pool:
            task = pool.submit(self.request, "POST", path, {"text": "stop", "after": 0, "turn_id": "d"*32}, raw=True)
            self.assertTrue(reached.wait(2))
            self.request("DELETE", f"/v1/sessions/{sid}/turns/" + "d"*32)
            task.result(timeout=4)
            self.request("POST", path, {"text": "fail", "after": 1, "turn_id": "e"*32}, raw=True)
            self.request("POST", path, {"text": "ok", "after": 2, "turn_id": "f"*32}, raw=True)
        page = self.request("GET", path)[1]
        self.assertEqual([(r["status"], r["assistant_text"]) for r in page["continuations"]],
                         [("stopped", ""), ("failed", ""), ("completed", "partial only")])
        self.assertNotIn("activity", page["continuations"][0])
        self.assertEqual(page["continuations"][1]["activity"],
                         [{"kind": "tool", "name": "read", "status": "completed"}])
        self.assertEqual(page["continuations"][2]["activity"],
                         [{"kind": "tool", "name": "read", "status": "unconfirmed"}])
        self.assertNotIn("private", json.dumps(page))

    def test_terminal_sender_reconnects_from_last_event_without_a_second_turn(self):
        original = bridge.Handler.send_event_stream
        connections = []
        requests = []
        elapsed = 0.0

        def advance(delay):
            nonlocal elapsed
            elapsed += delay

        def interrupt_first(handler, lines, turn_id=None):
            connections.append(handler.path)
            if len(connections) == 1:
                lines = itertools.islice(lines, 1)
            original(handler, lines, turn_id)

        terminal_request = bridge.terminal_request

        @contextmanager
        def unavailable_until_reconnected(uri, token, method, path, body=None, **options):
            requests.append((method, path))
            if method == "GET" and elapsed < 16:
                raise ConnectionRefusedError
            with terminal_request(uri, token, method, path, body, **options) as response:
                yield response

        sid = self.create()["session_id"]
        args = bridge.parse_args(["--chat", f"http://127.0.0.1:{self.port}", "--resume", sid])
        answer = io.StringIO()
        clock = mock.Mock(wraps=time, monotonic=lambda: elapsed, sleep=advance)
        with (mock.patch.object(bridge.Handler, "send_event_stream", interrupt_first),
              mock.patch.object(bridge, "terminal_request", unavailable_until_reconnected),
              mock.patch.object(bridge, "time", clock)):
            bridge.chat_from_terminal(args, self.token, io.StringIO("重连"), answer, io.StringIO())
        self.assertEqual(answer.getvalue(), "fake:重连\n")
        self.assertEqual(len(connections), 2)
        self.assertTrue(connections[1].endswith("?after=1"))
        self.assertGreater(len(requests), 4)
        self.assertEqual(requests[0], ("POST", connections[0]))
        self.assertTrue(all(request == ("GET", connections[1]) for request in requests[1:]))
        self.assertEqual(self.bridge.registry.get(sid).turn_count, 1)

    def test_viewing_code_streams_one_turn_without_granting_actions(self):
        sid = self.create()["session_id"]
        path = f"/v1/sessions/{sid}/turns"
        finish = threading.Event()
        auth = {"Authorization": "Bearer " + self.token, "Content-Type": "application/json"}

        def events(session, body, on_idle=None):
            yield {"type": "session", "session_id": sid, "native_session": "private-session"}
            yield {"type": "thinking", "text": "核对题目"}
            finish.wait(5)
            yield {"type": "permission_request", "approval_id": "private-approval", "detail": "private-command"}
            yield {"type": "tool_call", "name": "catalogue", "arguments": "private-arguments"}
            yield {"type": "tool_result", "name": "catalogue", "content": "private-output", "is_error": True}
            yield {"type": "text", "text": "答"}
            yield {"type": "done", "text": "答复", "native_session": "private-session"}

        def denied(status, method, route, body=None, token=None):
            with self.assertRaises(urllib.error.HTTPError) as error:
                self.request(method, route, body, token=token)
            self.assertEqual(error.exception.code, status)
            error.exception.close()

        def connect():
            client = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
            self.addCleanup(client.close)
            return client

        with mock.patch.object(self.bridge, "run_turn", side_effect=events):
            owner = connect()
            owner.request("POST", path, json.dumps({"text": "开始", "resume_event_stream": True}), auth)
            with owner.getresponse() as source:
                turn = source.getheader("X-Ox-Turn-Id")
                self.assertEqual(source.status, 200)
                source.readline()
                route = f"{path}/{turn}/watch"
                _, grant = self.request("POST", route, {})
                code = grant["code"]
                self.assertRegex(code, r"^[A-Z2-7]{12}$")
                self.assertEqual(grant["expires_in"], 600)
                self.assertEqual(self.request("POST", route, {})[1]["code"], code)
                denied(401, "POST", "/v1/watch", {"code": code}, token="other")
                other = self.create()["session_id"]
                denied(404, "POST", route.replace(sid, other), {})
                denied(400, "POST", "/v1/watch", {"code": code, "after": True})
                denied(409, "POST", "/v1/watch", {"code": code, "after": 900})
                viewer = connect()
                viewer.request("POST", "/v1/watch", json.dumps({"code": code, "after": 0}), auth)
                with viewer.getresponse() as stream:
                    self.assertEqual(stream.status, 200)
                    self.assertIsNone(stream.getheader("X-Ox-Turn-Id"))
                    self.assertEqual(json.loads(stream.readline()), {"seq": 1, "type": "update"})
                    self.assertEqual(json.loads(stream.readline()), {"seq": 2, "type": "thinking", "text": "核对题目"})
                    self.assertEqual(self.bridge.replay(sid, turn).listeners, 1)
                    self.request("DELETE", route)
                    self.assertFalse(stream.read().strip())
                denied(404, "POST", "/v1/watch", {"code": code})
                new_code = self.request("POST", route, {})[1]["code"]
                self.assertNotEqual(new_code, code)
                finish.set()
                status, raw = self.request("POST", "/v1/watch", {"code": new_code, "after": 2}, raw=True)
                self.assertEqual(status, 200)
                rows = [json.loads(line) for line in raw.splitlines() if line]
                self.assertEqual([row["seq"] for row in rows], list(range(3, 8)))
                self.assertEqual(rows[0], {"seq": 3, "type": "permission"})
                self.assertEqual(rows[1], {"seq": 4, "type": "tool_call", "name": "catalogue"})
                self.assertEqual(rows[2], {"seq": 5, "type": "tool_result", "name": "catalogue", "failed": True})
                self.assertEqual(rows[-1], {"seq": 7, "type": "done", "text": "答复"})
                self.assertNotIn(b"private-", raw)
                self.assertIn(b"private-output", source.read())
                cli = subprocess.run([sys.executable, str(ROOT / "ox-harness-bridge.py"),
                                      "--watch", f"http://127.0.0.1:{self.port}"],
                                     input=new_code + "\n", text=True, capture_output=True, timeout=8,
                                     env={**os.environ, "OX_BRIDGE_TOKEN": self.token})
                self.assertEqual((cli.returncode, cli.stdout), (0, "答复\n"), cli.stderr)
                self.assertIn("核对题目", cli.stderr)
                self.assertIn("[工具失败] catalogue", cli.stderr)
                self.assertNotIn("private-", cli.stderr)
                self.request("DELETE", f"/v1/sessions/{sid}")
                denied(404, "POST", "/v1/watch", {"code": new_code})

    def test_gui_replay_stage_changes_once_per_semantic_transition(self):
        changed = mock.Mock()
        replay = bridge.TurnReplay(gui_activity_changed=changed)
        events = [
            ({"type": "status", "state": "starting"}, None),
            ({"type": "text", "text": ""}, None),
            ({"type": "thinking"}, None),
            ({"type": "tool_call", "id": ""}, None),
            ({"type": "tool_result", "id": "old"}, None),
            ({"type": "tool_call", "id": "old"}, None),
            ({"type": "status", "state": "thinking"}, "thinking"),
            ({"type": "thinking", "text": "checking"}, "thinking"),
            ({"type": "tool_call", "id": "first"}, "tool"),
            ({"type": "tool_call", "id": "first"}, "tool"),
            ({"type": "tool_call", "id": "second"}, "tool"),
            ({"type": "tool_result", "id": "first"}, "tool"),
            ({"type": "tool_result", "id": "first"}, "tool"),
            ({"type": "tool_call", "id": "first"}, "tool"),
            ({"type": "tool_result", "id": "second", "is_error": True}, None),
            ({"type": "delta", "text": "reply"}, "responding"),
            ({"type": "text", "text": " continued"}, "responding"),
            ({"type": "tool_result", "id": "second"}, "responding"),
        ]
        previous = None
        for event, stage in events:
            with self.subTest(event=event, stage=stage):
                changed.reset_mock()
                replay.publish(event)
                self.assertEqual(replay.gui_stage, stage)
                self.assertEqual(changed.call_count, int(previous != stage))
                previous = stage

    def test_observer_expiry_and_replay_bounds_do_not_keep_owner_running(self):
        replay = bridge.TurnReplay()
        replay.watch_code = "A" * 12
        replay.watch_expires = time.monotonic() + 600
        replay.byte_limit = 110
        for index in range(4):
            replay.publish({"type": "text", "text": str(index) * 45})
        with self.assertRaises(bridge.SessionOperationError) as missed:
            with replay.watch(replay.watch_code, 0):
                self.fail("an incomplete prefix was presented as a replay")
        self.assertEqual(missed.exception.status, 409)
        with replay.watch(replay.watch_code, replay.sequence) as observer:
            replay.detached_at = time.monotonic() - replay.disconnect_grace - 1
            with self.assertRaises(bridge.ClientDisconnected):
                replay.check_running()
            replay.watch_expires = time.monotonic() - 1
            self.assertEqual(list(observer), [])
        self.assertEqual(replay.watchers, 0)
        self.assertEqual(replay.listeners, 0)

    def test_turn_replay_can_stop_a_silent_process(self):
        marker = Path(self.tmp.name) / "agy-waiting.pid"
        marker.unlink(missing_ok=True)
        with self.executable_fixture("agy-fixture", ACP_FIXTURE):
            sid = self.create(harness="agy", model="fixture-model")["session_id"]
            path = f"/v1/sessions/{sid}/turns"
            conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=6)
            conn.request("POST", path, json.dumps({
                "text": "wait silently", "resume_event_stream": True,
            }), {"Authorization": "Bearer " + self.token, "Content-Type": "application/json"})
            try:
                with conn.getresponse() as response:
                    turn = response.getheader("X-Ox-Turn-Id")
                    first = json.loads(response.readline())
                    self.assertEqual(first["type"], "session")
                    deadline = time.monotonic() + 3
                    while not marker.exists() and time.monotonic() < deadline:
                        time.sleep(0.025)
                    pid = int(marker.read_text())
                    self.assertEqual(self.request("DELETE", f"{path}/{turn}")[0], 200)
                    remaining = [json.loads(line) for line in response if line.strip()]
                    self.assertEqual(remaining[-1]["type"], "error")
                    self.assertEqual(remaining[-1]["message"], "turn stopped")
                with self.assertRaises(ProcessLookupError):
                    os.kill(pid, 0)
                self.assertEqual(self.turn(sid, "continue")[-1]["type"], "done")
            finally:
                conn.close()

    def test_http_disconnect_stops_stream_json_cli_and_releases_session(self):
        fixture = """
import json, os, signal, sys, time
from pathlib import Path
session = sys.argv[sys.argv.index('--session-id') + 1] if '--session-id' in sys.argv else None
if 'wait silently' in sys.argv:
    assert session
    Path('claude-waiting.pid').write_text(str(os.getpid()))
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
    print(json.dumps({'type':'system','subtype':'init','session_id':session}), flush=True)
    time.sleep(30)
else:
    assert '--resume' in sys.argv
    print(json.dumps({'type':'result','subtype':'success','result':'resumed'}), flush=True)
"""
        with self.executable_fixture("claude-stream-fixture", fixture):
            sid = self.create(harness="claude")["session_id"]
            conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
            conn.request("POST", f"/v1/sessions/{sid}/turns", '{"text":"wait silently"}',
                         {"Authorization": "Bearer " + self.token, "Content-Type": "application/json"})
            with conn.getresponse() as response:
                self.assertEqual(response.status, 200)
                self.assertEqual(json.loads(response.readline())["state"], "starting")
                self.assertEqual(json.loads(response.readline())["type"], "session")
                pid = int((Path(self.tmp.name) / "claude-waiting.pid").read_text())
            conn.close()
            try:
                deadline = time.monotonic() + 4
                while True:
                    try:
                        os.kill(pid, 0)
                    except ProcessLookupError:
                        break
                    if time.monotonic() >= deadline:
                        self.fail("closing HTTP left the stream-json process running")
                    time.sleep(0.05)
                self.assertEqual(self.turn(sid, "resume")[-1]["text"], "resumed")
            finally:
                try:
                    os.kill(pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass

    def test_stream_json_timeout_with_partial_output_is_an_error(self):
        session = bridge.Session("fixture", "opencode", self.tmp.name)
        script = """
import json, time
print(json.dumps({'type':'text','part':{'text':'partial'}}, ensure_ascii=False), flush=True)
time.sleep(30)
"""
        started = time.monotonic()
        events = list(bridge.run_json_lines(
            session, [sys.executable, "-c", script], 1, "opencode",
            bridge.parse_opencode_event))
        self.assertLess(time.monotonic() - started, 4)
        self.assertEqual([event["type"] for event in events], ["status", "text", "error"])
        self.assertIn("timed out", events[-1]["message"])

    def test_active_turn_rejects_remote_turn_compact_and_delete(self):
        sid = self.create()["session_id"]
        other = self.create()["session_id"]
        path = f"/v1/sessions/{sid}"
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
        conn.request("POST", path + "/turns", '{"text":"slow first turn"}',
                     {"Authorization": "Bearer " + self.token, "Content-Type": "application/json"})
        with conn.getresponse() as active:
            self.assertEqual(active.status, 200)
            self.assertEqual(json.loads(active.readline())["type"], "session")
            for method, suffix in (("POST", "/turns"), ("POST", "/compact"), ("DELETE", "")):
                with self.subTest(method=method, suffix=suffix):
                    client = http.client.HTTPConnection("127.0.0.1", self.port, timeout=0.5)
                    try:
                        client.request(method, path + suffix, '{"text":"second turn"}' if method == "POST" else None,
                                       {"Authorization": "Bearer " + self.token, "Content-Type": "application/json"})
                        with client.getresponse() as busy:
                            self.assertEqual(busy.status, 409)
                            self.assertEqual(json.load(busy)["code"], "session_busy")
                    finally:
                        client.close()
            self.assertEqual(self.turn(other, "independent")[-1]["type"], "done")
            rows = [json.loads(line) for line in active if line.strip()]
            self.assertEqual(rows[-1]["type"], "done")
        conn.close()
        session = self.bridge.registry.get(sid)
        self.assertIsNotNone(session)
        self.assertEqual(session.turn_count, 1)
        self.assertEqual(self.turn(sid, "retry intentionally")[-1]["type"], "done")

    def test_active_compact_rejects_remote_turn_until_completion(self):
        sid = self.create()["session_id"]
        path = f"/v1/sessions/{sid}"
        started = threading.Event()
        release = threading.Event()
        results = []

        def compact(session, _timeout):
            started.set()
            if not release.wait(5):
                raise TimeoutError("fixture did not release compact")
            return bridge.fake_compact(session)

        def request_compact():
            results.append(self.request("POST", path + "/compact", {}))

        with mock.patch.dict(bridge.COMPACTERS, {"fake": compact}):
            worker = threading.Thread(target=request_compact)
            worker.start()
            try:
                self.assertTrue(started.wait(3))
                with self.assertRaises(urllib.error.HTTPError) as response:
                    self.request("POST", path + "/turns", {"text": "during compact"})
                with response.exception as busy:
                    self.assertEqual(busy.code, 409)
                    self.assertEqual(json.load(busy)["code"], "session_busy")
            finally:
                release.set()
                worker.join(timeout=5)

        self.assertEqual(results[0][0], 200)
        self.assertTrue(results[0][1]["ok"])
        self.assertEqual(self.bridge.registry.get(sid).turn_count, 0)
        self.assertEqual(self.turn(sid, "after compact")[-1]["type"], "done")

    def test_turn_sends_one_error_if_final_save_fails(self):
        sid = self.create()["session_id"]
        persist = self.bridge.registry.save
        calls = 0

        def save():
            nonlocal calls
            calls += 1
            if calls == 3:
                raise OSError("fixture final save failed")
            persist()

        with mock.patch.object(self.bridge.registry, "save", side_effect=save):
            rows = self.turn(sid, "check final state")
        terminals = [event["type"] for event in rows if event["type"] in ("done", "error")]
        self.assertEqual(terminals, ["error"])
        self.assertEqual(rows[-1]["session_id"], sid)
        self.assertEqual(self.turn(sid, "retry")[-1]["type"], "done")

    def test_create_failure_before_native_session_keeps_system_for_retry(self):
        sid = self.create(system="Set the first-turn style.")["session_id"]
        prompts = []

        def turn(session, prompt, _attachments, _timeout):
            prompts.append(prompt)
            if len(prompts) == 1:
                yield {"type": "error", "message": "CLI unavailable"}
                return
            yield {"type": "session", "native_session": session.id}
            yield {"type": "done", "text": "received"}

        with mock.patch.dict(bridge.TURNERS, {"fake": turn}):
            self.assertEqual(self.turn(sid, "initial")[-1]["type"], "error")
            self.assertEqual(self.turn(sid, "retry")[-1]["type"], "done")
            self.assertEqual(self.turn(sid, "continue")[-1]["type"], "done")
        self.assertEqual(prompts, [
            "Set the first-turn style.\n\n---\n\ninitial",
            "Set the first-turn style.\n\n---\n\nretry",
            "continue",
        ])

    def test_claude_uses_its_native_system_prompt_file(self):
        fixture = """
import json, sys
from pathlib import Path
args = sys.argv[1:]
file = Path(args[args.index('--append-system-prompt-file') + 1])
assert file.read_text(encoding='utf-8') == '保持简洁。'
assert args[args.index('--') + 1:] in (['--ordinary-user-text'], ['continue'], ['/compact'])
Path('claude-system-path').write_text(str(file))
key = '--resume' if '--resume' in args else '--session-id'
session = args[args.index(key) + 1]
print(json.dumps({'type':'system','subtype':'init','session_id':session}))
print(json.dumps({'type':'result','result':'received'}), flush=True)
"""
        with self.executable_fixture("claude-system-fixture", fixture):
            sid = self.create(harness="claude", system="保持简洁。")["session_id"]
            for text in ("--ordinary-user-text", "continue"):
                self.assertEqual(self.turn(sid, text)[-1]["text"], "received")
                marker = Path(self.tmp.name) / "claude-system-path"
                self.assertFalse(Path(marker.read_text()).exists())
            status, result = self.request("POST", f"/v1/sessions/{sid}/compact", {})
            self.assertEqual(status, 200)
            self.assertTrue(result["ok"])
            self.assertFalse(Path(marker.read_text()).exists())

    @unittest.skipUnless(os.name == "posix", "POSIX executable fixture")
    def test_claude_resume_rejects_another_session_and_keeps_the_original_binding(self):
        fixture = """
import json
import sys
from pathlib import Path

args = sys.argv[1:]
flag = '--resume' if '--resume' in args else '--session-id'
native = args[args.index(flag) + 1]
prompt = args[-1]

def send(**event):
    print(json.dumps(event), flush=True)

with Path('claude-arguments.jsonl').open('a') as log:
    print(json.dumps([flag, native]), file=log)
if prompt == 'Start another conversation':
    Path('other-conversation').write_text(native)
if prompt == 'Unexpected init':
    native = Path('other-conversation').read_text()
send(type='system', subtype='init', session_id=native)
if prompt == 'Unexpected result':
    native = Path('other-conversation').read_text()
send(type='result', subtype='success', session_id=native, result='Fixture answer', is_error=False)
"""
        with tempfile.TemporaryDirectory(dir=self.tmp.name) as cwd, \
                self.executable_fixture("claude-resume-fixture", fixture):
            original = self.create(harness="claude", cwd=cwd)
            sid, native = original["session_id"], original["native_session"]
            for prompt in ("Start a conversation", "Continue the conversation"):
                done = self.turn(sid, prompt)[-1]
                self.assertEqual((done["type"], done["native_session"]), ("done", native))
            other = self.create(harness="claude", cwd=cwd)
            other_sid, other_native = other["session_id"], other["native_session"]
            self.assertNotEqual(other_native, native)
            self.assertEqual(self.turn(other_sid, "Start another conversation")[-1]["native_session"], other_native)

            for prompt in ("Unexpected init", "Unexpected result"):
                with self.subTest(prompt=prompt):
                    events = self.turn(sid, prompt)
                    self.assertEqual(events[-1]["type"], "error")
                    self.assertEqual(events[-1]["code"], "native_selection_changed")
                    self.assertFalse(any(event["type"] in ("text", "done") or
                                         event.get("native_session") == other_native for event in events))
                    registry = bridge.Registry(self.bridge.registry.path)
                    self.assertEqual(registry.get(sid).native, native)
                    self.assertTrue(registry.get(sid).native_ready)
                    self.assertEqual(registry.get(other_sid).native, other_native)

            recovered = self.turn(sid, "Continue after the rejection")[-1]
            self.assertEqual((recovered["type"], recovered["native_session"], recovered["text"]),
                             ("done", native, "Fixture answer"))
            calls = [json.loads(line) for line in (Path(cwd) / "claude-arguments.jsonl").read_text().splitlines()]
            self.assertEqual(calls, [
                ["--session-id", native], ["--resume", native], ["--session-id", other_native],
                ["--resume", native], ["--resume", native], ["--resume", native],
            ])

    @unittest.skipUnless(os.name == "posix", "POSIX executable fixture")
    def test_claude_unconfirmed_start_recovers_only_the_verified_native_record(self):
        fixture = """
import json
import sys
from pathlib import Path

args = sys.argv[1:]
flag = '--resume' if '--resume' in args else '--session-id'
native = args[args.index(flag) + 1]
prompt = args[-1]
with Path('claude-calls.jsonl').open('a') as log:
    print(json.dumps([flag, native, prompt]), file=log)
if prompt == 'Unexpected confirmation':
    native = 'e0a56448-a24e-4335-98f1-7ca61e6ba42a'
print(json.dumps({'type': 'system', 'subtype': 'init', 'session_id': native}), flush=True)
print(json.dumps({'type': 'result', 'session_id': native, 'result': 'Resumed'}), flush=True)
"""
        with tempfile.TemporaryDirectory(dir=self.tmp.name) as directory, \
                self.executable_fixture("claude-unconfirmed-start", fixture), \
                mock.patch.dict(os.environ, {"CLAUDE_CONFIG_DIR": directory,
                                             "CLAUDE_CODE_PROJECT_DIR_NAME": "fixture-project",
                                             "CLAUDE_CODE_SKIP_PROMPT_HISTORY": ""}):
            root = Path(directory)
            workspace = root / "workspace"
            workspace.mkdir()
            saved = root / "projects" / "fixture-project"
            saved.mkdir(parents=True)
            created = self.create(harness="claude", cwd=str(workspace), terminal_sync=True)
            sid, native = created["session_id"], created["native_session"]
            session = self.bridge.registry.get(sid)
            session.turn_count = 1
            session.claude_start_pending = None
            self.bridge.registry.save()
            original = bridge.uuid.uuid4().hex
            continuations = self.bridge.continuations
            continuations.reserve(sid, 0, original, "fixture", "Original question")
            continuations.finish(sid, original, "interrupted")

            transcript = saved / (native + ".jsonl")
            calls = workspace / "claude-calls.jsonl"
            record = {"type": "user", "sessionId": native, "cwd": str(root),
                      "uuid": str(bridge.uuid.uuid4()), "parentUuid": None,
                      "message": {"role": "user", "content": "Original question"}}
            for source_present in (False, True):
                with self.subTest(source_present=source_present):
                    if source_present:
                        transcript.write_text(json.dumps(record) + "\n")
                    rejected = self.turn(sid, "Continue the saved conversation")
                    self.assertIn("native_session_recovering", [e.get("state") for e in rejected])
                    self.assertEqual(rejected[-1]["code"], "native_state_unavailable")
                    self.assertFalse(calls.exists())
                    persisted = bridge.Registry(self.bridge.registry.path).get(sid)
                    self.assertTrue(persisted.claude_start_pending)
                    self.assertFalse(persisted.native_ready)
                    self.assertEqual(persisted.native, native)

            record["cwd"] = str(workspace)
            transcript.write_text(json.dumps(record) + "\n")
            events = self.turn(sid, "Unexpected confirmation")
            self.assertEqual(events[-1]["code"], "native_selection_changed")
            self.assertTrue(session.claude_start_pending)
            accepted = self.turn(sid, "Continue the saved conversation")[-1]
            self.assertEqual((accepted["type"], accepted["native_session"], accepted["text"]),
                             ("done", native, "Resumed"))
            persisted = bridge.Registry(self.bridge.registry.path).get(sid)
            self.assertTrue(persisted.native_ready)
            self.assertFalse(persisted.claude_start_pending)
            self.assertEqual(persisted.native, native)
            row, = continuations.page(session, 0)["continuations"]
            self.assertEqual((row["turn_id"], row["status"], row["user_text"]),
                             (original, "interrupted", "Original question"))

            created = self.create(harness="claude", cwd=str(workspace), terminal_sync=True)
            old_sid, old_native = created["session_id"], created["native_session"]
            old_session = self.bridge.registry.get(old_sid)
            old_session.turn_count = 1
            old_session.claude_start_pending = None
            self.bridge.registry.save()
            self.assertEqual(continuations.page(old_session, 0)["continuations"], [])
            blocked = self.turn(old_sid, "Continue without a saved receipt")[-1]
            self.assertEqual(blocked["code"], "native_state_unavailable")
            record.update(sessionId=old_native, uuid=str(bridge.uuid.uuid4()))
            (saved / (old_native + ".jsonl")).write_text(json.dumps(record) + "\n")
            resumed = self.turn(old_sid, "Continue a conversation with expired receipts")[-1]
            self.assertEqual((resumed["type"], resumed["native_session"]), ("done", old_native))
            self.assertEqual([json.loads(line) for line in calls.read_text().splitlines()], [
                ["--resume", native, "Unexpected confirmation"],
                ["--resume", native, "Continue the saved conversation"],
                ["--resume", old_native, "Continue a conversation with expired receipts"],
            ])

    @unittest.skipUnless(os.name == "posix", "POSIX executable fixture")
    def test_claude_provider_retry_checks_for_a_saved_or_late_native_record(self):
        fixture = r"""
import json, os, sys, uuid
from pathlib import Path

args = sys.argv[1:]
flag = '--resume' if '--resume' in args else '--session-id'
native = args[args.index(flag) + 1]
prompt = args[-1]
folder = Path(os.environ['CLAUDE_CONFIG_DIR']) / 'projects' / 'fixture-project'
folder.mkdir(parents=True, exist_ok=True)
transcript = folder / (native + '.jsonl')
with Path('claude-retry.jsonl').open('a') as log:
    print(json.dumps([flag, native]), file=log)
assert transcript.is_file() == (flag == '--resume')
print(json.dumps({'type': 'system', 'subtype': 'init', 'session_id': native}), flush=True)
if flag == '--session-id' and prompt != 'Fail before saving':
    record = {'type': 'user', 'sessionId': native, 'cwd': os.getcwd(), 'uuid': str(uuid.uuid4()),
              'parentUuid': None, 'message': {'role': 'user', 'content': prompt}}
    transcript.write_text(json.dumps(record) + '\n')
print(json.dumps({'type': 'result', 'session_id': native, 'result': 'Fixture response',
                  'is_error': prompt.startswith('Fail')}), flush=True)
"""
        with tempfile.TemporaryDirectory(dir=self.tmp.name) as directory, \
                self.executable_fixture("claude-provider-retry", fixture), \
                mock.patch.object(bridge, "claude_history_sdk", return_value=None), \
                mock.patch.dict(os.environ, {"XDG_CONFIG_HOME": directory, "CLAUDE_CONFIG_DIR": directory,
                                             "CLAUDE_CODE_PROJECT_DIR_NAME": "", "CLAUDE_CODE_SKIP_PROMPT_HISTORY": ""}):
            root = Path(directory)
            profile = root / "orionekox" / "harness-profiles" / "claude" / "fixture.json"
            profile.parent.mkdir(parents=True)
            profile.write_text("{}")
            stamp = hashlib.sha256(profile.read_bytes()).hexdigest()
            for state in ("saved", "missing", "late"):
                with self.subTest(state=state):
                    cwd = root / state
                    cwd.mkdir()
                    session = self.bridge.registry.create("claude", str(cwd), "fixture-model", "", "", "",
                                                          provider_profile="fixture", provider_stamp=stamp)
                    seed = "Fail after saving" if state == "saved" else "Fail before saving"
                    first = self.turn(session.id, seed)[-1]
                    self.assertEqual(first["type"], "error")
                    persisted = bridge.Registry(self.bridge.registry.path).get(session.id)
                    self.assertEqual(persisted.native, session.native)
                    self.assertTrue(persisted.claude_native_pending)
                    self.assertFalse(persisted.native_ready)

                    log = cwd / "claude-retry.jsonl"
                    if state == "late":
                        transcript = root / "projects" / "fixture-project" / (session.native + ".jsonl")
                        row = {"type": "user", "sessionId": session.native, "cwd": str(root),
                               "uuid": str(bridge.uuid.uuid4()), "parentUuid": None,
                               "message": {"role": "user", "content": seed}}
                        transcript.write_text(json.dumps(row) + "\n")
                        rejected = self.turn(session.id, "Attempt with unrelated record")[-1]
                        self.assertEqual((rejected["type"], rejected["code"]), ("error", "native_state_unavailable"))
                        self.assertEqual(len(log.read_text().splitlines()), 1)
                        row["cwd"] = str(cwd)
                        transcript.write_text(json.dumps(row) + "\n")

                    events = self.turn(session.id, "Retry original conversation")
                    self.assertEqual((events[-1]["type"], events[-1]["native_session"]), ("done", session.native))
                    self.assertEqual(any(event.get("state") == "native_session_retry" for event in events), state == "missing")
                    later = self.turn(session.id, "Fail after confirmation")[-1]
                    self.assertEqual(later["type"], "error")
                    self.assertTrue(session.native_ready)
                    self.assertFalse(session.claude_native_pending)
                    calls = [json.loads(line) for line in log.read_text().splitlines()]
                    retry_flag = "--session-id" if state == "missing" else "--resume"
                    self.assertEqual(calls, [["--session-id", session.native], [retry_flag, session.native],
                                             ["--resume", session.native]])

    def test_codex_system_instructions_are_outside_user_message(self):
        fixture = CODEX_FIXTURE.replace(
            'assert params["sandbox"] == "workspace-write"',
            'assert params["sandbox"] == "workspace-write"\n'
            '        assert params["developerInstructions"] == "Keep replies short."',
        ).replace(
            'prompt = params["input"][0]["text"]',
            'prompt = params["input"][0]["text"]\n'
            '        assert prompt in ("first input", "second input")',
        )
        with self.executable_fixture("codex-system-fixture", fixture):
            sid = self.create(harness="codex", model="fixture-model",
                              system="Keep replies short.")["session_id"]
            self.assertEqual(self.turn(sid, "first input")[-1]["type"], "done")
            self.assertEqual(self.turn(sid, "second input")[-1]["type"], "done")

    def test_acp_decision_is_scoped_and_one_shot(self):
        with self.executable_fixture("agy-fixture", ACP_FIXTURE):
            sid = self.create(harness="agy", model="fixture-model")["session_id"]
            other = self.create(harness="agy", model="fixture-model")["session_id"]
            for allow in (True, False):
                conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
                conn.request("POST", f"/v1/sessions/{sid}/turns", json.dumps({
                    "text": "approve fixture" if allow else "reject fixture",
                    "interactive_permissions": True,
                }), {"Authorization": "Bearer " + self.token, "Content-Type": "application/json"})
                with conn.getresponse() as response:
                    while True:
                        row = response.readline()
                        self.assertTrue(row)
                        if row.strip() and (event := json.loads(row))["type"] == "permission_request":
                            break
                    self.assertIn("demo.txt", event["detail"])
                    approval = event["approval_id"]
                    url = f"/v1/sessions/{sid}/permissions/{approval}"
                    result = {"decision": "allow_once" if allow else "reject"}
                    with self.assertRaises(urllib.error.HTTPError) as wrong:
                        self.request("POST", url.replace(sid, other), result)
                    self.assertEqual(wrong.exception.code, 409)
                    wrong.exception.close()
                    with self.assertRaises(urllib.error.HTTPError) as unauth:
                        self.request("POST", url, result, token="wrong-token")
                    self.assertEqual(unauth.exception.code, 401)
                    unauth.exception.close()
                    self.assertEqual(self.request("POST", url, result)[0], 200)
                    self.assertEqual(self.request("POST", url, result)[0], 200)
                    with self.assertRaises(urllib.error.HTTPError) as conflict:
                        self.request("POST", url, {"decision": "reject" if allow else "allow_once"})
                    self.assertEqual(conflict.exception.code, 409)
                    conflict.exception.close()
                    events = [json.loads(row) for row in response if row.strip()]
                    self.assertEqual(events[0]["type"], "permission_answered")
                    self.assertEqual(events[0]["allowed"], allow)
                    self.assertEqual(sum(e["type"] == "permission_answered" for e in events), 1)
                    self.assertEqual(events[-1]["type"], "done")
                    self.assertEqual(self.request("POST", url, result)[0], 200)
                conn.close()

    def test_disconnect_revokes_outstanding_approval(self):
        with self.executable_fixture("agy-fixture", ACP_FIXTURE):
            sid = self.create(harness="agy", model="fixture-model")["session_id"]
            conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
            conn.request("POST", f"/v1/sessions/{sid}/turns", json.dumps({
                "text": "waiting for approval", "interactive_permissions": True,
            }), {"Authorization": "Bearer " + self.token, "Content-Type": "application/json"})
            with conn.getresponse() as response:
                while True:
                    row = response.readline()
                    self.assertTrue(row)
                    if row.strip() and (event := json.loads(row))["type"] == "permission_request":
                        break
            conn.close()
            key = (sid, event["approval_id"])
            deadline = time.monotonic() + 4
            while time.monotonic() < deadline:
                with self.bridge.permission_lock:
                    if key not in self.bridge.pending_permissions:
                        break
                time.sleep(0.05)
            else:
                self.fail("disconnect left a tool approval pending")
            with self.assertRaises(urllib.error.HTTPError) as expired:
                self.request("POST", f"/v1/sessions/{sid}/permissions/{key[1]}", {
                    "decision": "allow_once",
                })
            self.assertEqual(expired.exception.code, 409)

    def test_codex_command_approval_forwards_single_accept(self):
        with self.executable_fixture("codex-fixture", CODEX_FIXTURE):
            sid = self.create(harness="codex", model="fixture-model")["session_id"]
            conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=5)
            conn.request("POST", f"/v1/sessions/{sid}/turns", json.dumps({
                "text": "codex approval", "interactive_permissions": True,
            }), {"Authorization": "Bearer " + self.token, "Content-Type": "application/json"})
            with conn.getresponse() as response:
                while True:
                    row = response.readline()
                    self.assertTrue(row)
                    if row.strip() and (event := json.loads(row))["type"] == "permission_request":
                        break
                self.assertEqual(event["title"], "运行命令")
                self.assertEqual(event["detail"], "pwd")
                approval_id = event["approval_id"]
                self.assertEqual(self.request("POST", f"/v1/sessions/{sid}/permissions/{approval_id}",
                                              {"decision": "allow_once"})[0], 200)
                events = [json.loads(row) for row in response if row.strip()]
                self.assertTrue(events[0]["allowed"])
                self.assertEqual(next(e for e in events if e["type"] == "tool_result")["outcome"], "success")
                self.assertEqual(events[-1]["type"], "done")
            conn.close()

    def test_codex_terminal_continuation_projects_real_tool_and_permission_events(self):
        class Keyboard(io.StringIO):
            def isatty(self):
                return True

        args = bridge.parse_args(["--chat", f"http://127.0.0.1:{self.port}",
                                  "--harness", "codex", "--model", "fixture-model", "--sync"])
        output, status = io.StringIO(), io.StringIO()
        with self.executable_fixture("codex-fixture", CODEX_FIXTURE):
            bridge.chat_from_terminal(args, self.token, Keyboard("codex approval\ny\n"), output, status)
        self.assertEqual(output.getvalue().splitlines(), ["Codex 回复"], status.getvalue())
        sid = re.search(r"会话 (oxs_[0-9a-f]{16})", status.getvalue())[1]
        _, page = self.request("GET", f"/v1/sessions/{sid}/continuations")
        row, = page["continuations"]
        self.assertEqual(row["activity"], [
            {"kind": "tool", "name": "terminal", "status": "completed"},
            {"kind": "approval", "status": "approved"},
        ])
        wire = json.dumps(page, ensure_ascii=False)
        for private in ("cli-1", "pwd", "运行命令", "整理", "accept"):
            self.assertNotIn(private, wire)

    def test_codex_owns_thread_and_turn_streams_summary_tools_and_local_image(self):
        with self.executable_fixture("codex-fixture", CODEX_FIXTURE):
            sess = self.create(harness="codex", model="fixture-model")
            sid = sess["session_id"]
            key, status, _ = self.small_upload(sid)
            self.assertEqual(status, 201)
            first = self.turn(sid, "begin", attachments=[{"id": key}])
            second = self.turn(sid, "continue")
            failed = self.turn(sid, "provider error")
            _, compact = self.request("POST", f"/v1/sessions/{sid}/compact", {})
            _, context = self.request("GET", f"/v1/sessions/{sid}/context")
        native = next(event for event in first if event["type"] == "session")
        self.assertEqual(native["native_session"], "codex-thread-fixture")
        self.assertNotIn("session", [event["type"] for event in second])
        for events in (first, second):
            self.assertEqual([event["text"] for event in events if event["type"] == "text"],
                             ["Codex "])
            self.assertEqual([event["text"] for event in events if event["type"] == "thinking"],
                             ["整理"])
            self.assertEqual([(event["id"], event["item_type"])
                              for event in events if event["type"] == "tool_call"],
                             [("cli-1", "commandExecution")])
            result = next(event for event in events if event["type"] == "tool_result")
            self.assertEqual(result["id"], "cli-1")
            self.assertEqual(result["outcome"], "rejected")
            self.assertEqual(events[-1]["text"], "Codex 回复")
            self.assertEqual(events[-1]["type"], "done")
            self.assertEqual(events[-1]["context"]["prompt_tokens"], 80)
            self.assertEqual(events[-1]["context"]["context_budget"], 12345)
        self.assertNotIn("done", [event["type"] for event in failed])
        self.assertEqual(failed[-1]["message"], "fixture failed")
        self.assertTrue(compact["ok"])
        self.assertEqual(context["context"]["prompt_tokens"], 18)

    def test_codex_interpreter_command_supports_turn_and_compaction(self):
        with tempfile.TemporaryDirectory(prefix="codex npm ", dir=self.tmp.name) as cwd:
            entry = Path(cwd, "codex.js")
            entry.write_text(CODEX_FIXTURE, encoding="utf-8")
            command = [sys.executable, str(entry)]
            with mock.patch.object(bridge, "find_cli_command", return_value=command):
                sid = self.create(harness="codex", model="fixture-model", cwd=cwd)["session_id"]
                reply = self.turn(sid, "begin")[-1]
                self.assertEqual((reply["type"], reply["text"]), ("done", "Codex 回复"))
                _, compact = self.request("POST", f"/v1/sessions/{sid}/compact", {})
                self.assertTrue(compact["ok"], compact)

    def test_memory_context_is_opt_in_per_turn_and_stays_out_of_registry(self):
        _, health = self.request("GET", "/v1/health")
        self.assertEqual(health["memory_context"], 1)
        sid = self.create()["session_id"]
        path = f"/v1/sessions/{sid}/turns"
        memory = {"records": [{"id": "memo-a", "layer": "l0", "content": "合成记忆片段"}]}
        _, raw = self.request("POST", path, {"text": "yes", "memory_context": memory}, raw=True)
        with_memory = json.loads(raw.splitlines()[-1])
        self.assertEqual(with_memory["type"], "done")
        self.assertIn("合成记忆片段", with_memory["text"])
        without_memory = self.turn(sid, "no")[-1]
        self.assertNotIn("合成记忆片段", without_memory["text"])
        self.assertNotIn("合成记忆片段", self.bridge.registry.path.read_text())

    def test_invalid_memory_context_is_rejected_before_turn_starts(self):
        sid = self.create()["session_id"]
        path = f"/v1/sessions/{sid}/turns"
        valid = {"id": "memo", "layer": "l0", "content": "ok"}
        for records in (
            [{**valid, "layer": "l3"}],
            [{**valid, "content": "中" * 2001}],
            [{**valid, "id": "invalid\nidentity"}],
            [{**valid, "path": "extra"}],
            [valid, valid],
            [valid] * 9,
            [{**valid, "id": f"memo-{i}", "content": "字" * 1900} for i in range(3)],
        ):
            with self.subTest(records=len(records)):
                _, raw = self.request("POST", path, {
                    "text": "test", "memory_context": {"records": records},
                }, raw=True)
                self.assertEqual(json.loads(raw.splitlines()[-1])["type"], "error")
        self.assertEqual(self.bridge.registry.get(sid).turn_count, 0)

    def test_cli_announces_ephemeral_port_after_binding(self):
        with tempfile.TemporaryDirectory() as root:
            token_file = Path(root) / "token"
            command = [
                sys.executable, str(ROOT / "ox-harness-bridge.py"),
                "--port", "0", "--announce-stdio",
                "--token-file", str(token_file), "--state-dir", root + "/state",
                "--workdir", root, "--allow-root", root, "--enable-fake",
            ]
            env = dict(os.environ)
            env.pop("OX_BRIDGE_TOKEN", None)
            with subprocess.Popen(command, stdout=subprocess.PIPE, env=env) as process:
                try:
                    self.assertTrue(select.select([process.stdout], [], [], 5)[0])
                    address = json.loads(process.stdout.readline())
                    self.assertEqual(set(address), {"port"})
                    self.assertGreater(address["port"], 0)
                    token = token_file.read_text().strip()
                    self.assertTrue(token)
                    self.assertEqual(token_file.stat().st_mode & 0o777, 0o600)
                    request = urllib.request.Request(
                        f"http://127.0.0.1:{address['port']}/v1/health",
                        headers={"Authorization": "Bearer " + token},
                    )
                    with urllib.request.urlopen(request, timeout=5) as response:
                        self.assertEqual(response.status, 200)
                        self.assertTrue(json.load(response)["harnesses"]["fake"]["found"])
                finally:
                    process.terminate()
                    process.wait(timeout=5)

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

    def test_model_catalog_checks_auth_and_project_before_starting_cli(self):
        route = "/v1/backends/codex/models"
        with mock.patch.object(bridge, "backend_models", return_value=[{"id": "sample", "label": "Sample"}]) as lookup:
            for token, cwd, status in [("wrong", "", 401), (self.token, "/", 400)]:
                with self.assertRaises(urllib.error.HTTPError) as error:
                    self.request("POST", route, {"cwd": cwd}, token=token)
                self.assertEqual(error.exception.code, status)
                error.exception.close()
            lookup.assert_not_called()
            code, reply = self.request("POST", route, {"cwd": self.tmp.name})
            self.assertEqual(code, 200)
            self.assertEqual(reply, {"ok": True, "backend": "codex", "models": [{"id": "sample", "label": "Sample"}]})
            lookup.assert_called_once_with("codex", str(Path(self.tmp.name).resolve()))

    def test_claude_model_catalog_uses_only_initialize_and_preserves_cli_choices(self):
        script = """
import json, sys
assert "--no-session-persistence" in sys.argv and "--safe-mode" in sys.argv
requests = [json.loads(row) for row in sys.stdin]
assert len(requests) == 1
message = requests[0]
assert message["type"] == "control_request" and message["request"] == {"subtype": "initialize"}
reply = {"type": "control_response", "response": {"subtype": "success",
         "request_id": message["request_id"], "response": {"account": "private account",
         "models": [{"value": "default", "displayName": "Recommended by CLI", "resolvedModel": "example-pro"},
                    {"value": "custom-alias", "displayName": "Workshop model", "description": "private option"}]}}}
print(json.dumps({"type": "system", "subtype": "ui_invalidate"}))
print(json.dumps(reply))
"""
        count = self.bridge.registry.count()
        with self.executable_fixture("catalog-probe", script):
            _, result = self.request("POST", "/v1/backends/claude/models", {"cwd": self.tmp.name})
        self.assertEqual(result["models"], [{"id": "default", "label": "Recommended by CLI"},
                                            {"id": "custom-alias", "label": "Workshop model"}])
        self.assertEqual(self.bridge.registry.count(), count)

    def test_acp_models_preserve_effort_ids_and_ignore_login_text(self):
        agy = "import sys\nassert sys.argv[1:] == ['models']\nprint('sample-medium\\tSample (Medium)')"
        grok = """import sys
assert sys.argv[1:] == ['--no-auto-update', 'models']
print('Account status: offline')
print('Default model: sample')
print('Available models:')
print('  * sample (default)')
print('  - sample-fast')"""
        count = self.bridge.registry.count()
        for harness, script, rows in [
            ("agy", agy, [{"id": "sample-medium", "label": "Sample (Medium)"}]),
            ("grok", grok, [{"id": "sample", "label": "sample"}, {"id": "sample-fast", "label": "sample-fast"}]),
        ]:
            with self.subTest(harness=harness), self.executable_fixture("model-reader", script):
                _, result = self.request("POST", f"/v1/backends/{harness}/models", {"cwd": self.tmp.name})
                self.assertEqual(result["models"], rows)
        self.assertEqual(self.bridge.registry.count(), count)

    def test_agy_turn_selects_combined_model_and_effort_on_new_and_resume(self):
        marker = Path(self.tmp.name) / "effort-catalog"
        marker.touch()
        self.addCleanup(marker.unlink)
        with self.executable_fixture("agy-fixture", ACP_FIXTURE):
            sid = self.create(harness="agy", model="sample-medium")["session_id"]
            for text in ("begin", "continue"):
                events = self.turn(sid, text)
                self.assertEqual(events[-1]["type"], "done", events)

    def test_codex_catalog_uses_model_id_and_paginates_without_opening_threads(self):
        command = [sys.executable, str(Path(self.tmp.name, "Codex CLI", "codex.js"))]
        with mock.patch.object(bridge, "find_cli_command", return_value=command), \
                mock.patch.object(bridge, "CodexConnection") as client:
            rpc = client.return_value
            rpc.call.side_effect = [{"data": [{"id": "picker-id", "model": "chat-id", "displayName": "Chat"},
                                              {"model": "hidden", "hidden": True}], "nextCursor": "more"},
                                    {"data": [{"model": "chat-id"}, {"id": "second"}], "nextCursor": None}]
            rows = bridge.backend_models("codex", self.tmp.name)
            self.assertEqual(rows, [{"id": "chat-id", "label": "Chat"}, {"id": "second", "label": "second"}])
            client.assert_called_once_with(command, self.tmp.name, 12)
            self.assertEqual([call.args[0] for call in rpc.call.call_args_list], ["model/list", "model/list"])
            self.assertEqual(rpc.call.call_args_list[1].args[1]["cursor"], "more")
            rpc.open_thread.assert_not_called()
            rpc.close.assert_called_once()

    def native_fixture(self):
        folder = tempfile.TemporaryDirectory(dir=self.tmp.name)
        self.addCleanup(folder.cleanup)
        cwd = Path(folder.name)
        native = "session-" + cwd.name
        row = {"sessionId": native, "cwd": str(cwd), "title": "Orchard", "updatedAt": "2026-01-02T03:04:05Z"}
        data = {"native": native, "capabilities": {"loadSession": True, "sessionCapabilities": {"list": {}, "resume": {}}},
                "model": "original-low", "pages": {"": {"sessions": [row]}}, "events": []}
        (cwd / "native-catalog.json").write_text(json.dumps(data))
        binary = self.executable_fixture("native-workspace-cli", NATIVE_WORKSPACE_FIXTURE)
        binary.start()
        self.addCleanup(binary.stop)
        return cwd, data, row

    def native_request(self, cwd, action, *, backend="agy", status=200, token=None, **fields):
        try:
            code, body = self.request("POST", f"/v1/backends/{backend}/native-sessions/{action}",
                                      {"cwd": str(cwd), **fields}, token=token)
        except urllib.error.HTTPError as error:
            with error:
                code, body = error.code, json.load(error)
        self.assertEqual(code, status, body)
        return body

    def codex_native_fixture(self, *, account_filter=True, interpreter=False):
        temp = tempfile.TemporaryDirectory(dir=self.tmp.name)
        self.addCleanup(temp.cleanup)
        cwd = Path(temp.name)
        name = f"codex workspace {cwd.name}.js" if interpreter else f"codex-workspace-{cwd.name}"
        entry = Path(self.tmp.name, name)
        if interpreter:
            entry.write_text(CODEX_WORKSPACE_FIXTURE, encoding="utf-8")
            lookup = mock.patch.object(bridge, "find_cli_command", return_value=[sys.executable, str(entry)])
        else:
            lookup = self.executable_fixture(name, CODEX_WORKSPACE_FIXTURE)
        lookup.start()
        self.addCleanup(lookup.stop)
        listing = ["cwd", "sourceKinds", "archived", "modelProviders", "limit", "cursor"]
        if account_filter:
            listing.append("currentAccountOnly")
        entry.with_suffix(".schema").write_text(json.dumps({
            "ThreadListParams": listing, "ThreadReadParams": ["threadId", "includeTurns"],
            "ThreadResumeParams": ["threadId", "excludeTurns"], "ThreadReadResponse": ["id", "cwd", "source", "ephemeral"],
            "ThreadListResponse": ["id", "cwd", "source", "ephemeral"]}))
        native = "thread-" + cwd.name
        thread = {"id": native, "cwd": str(cwd), "source": "exec", "ephemeral": False,
                  "model": "original", "modelProvider": "local", "status": {"type": "notLoaded"},
                  "preview": "Map?", "updatedAt": 1700000000, "path": "private-rollout",
                  "historyMode": "paginated", "turns": [{"itemsView": "full", "items": [
                    {"type": "userMessage", "content": [{"type": "text", "text": "Map?"},
                        {"type": "localImage", "path": "private-image"}, {"type": "skill", "path": "private-skill"}]},
                    {"type": "reasoning", "summary": ["private-reasoning"]},
                    {"type": "commandExecution", "aggregatedOutput": "private-command"},
                    {"type": "agentMessage", "text": "private-hidden", "moderation": {
                        "moderated": True, "display": {"mode": "hide", "replacement": {"type": "unknown"}}}},
                    {"type": "agentMessage", "text": "It is blue.", "phase": "final_answer",
                     "memoryCitation": {"path": "private-citation"}}]}]}
        pages = {"": {"data": [dict(thread, turns=[]), dict(thread, id="other", cwd=str(cwd.parent)),
                               dict(thread, id="child", source={"subAgent": "review"}),
                               dict(thread, id="volatile", ephemeral=True),
                               dict(thread, id="attached", attachedToThreadId=native)],
                      "nextCursor": "private-next"},
                 "private-next": {"data": [], "nextCursor": None}}
        data = {"thread": thread, "pages": pages}
        (cwd / "codex-thread.json").write_text(json.dumps(data))
        return cwd, data

    def test_native_catalog_preserves_joined_names_in_list_and_preview(self):
        cwd, data = self.codex_native_fixture(interpreter=True)
        title = "编排 👩🏽‍💻 · 👨‍👩‍👧 · می\u200cروم"
        for item in (data["thread"], data["pages"][""]["data"][0]):
            item["name"] = "\x07" + title + "\u202e\x1b"
        (cwd / "codex-thread.json").write_text(json.dumps(data))
        rows = self.native_request(cwd, "list", backend="codex")["sessions"]
        self.assertEqual([row["title"] for row in rows], [title])
        result = self.native_request(cwd, "preview", backend="codex", selection=rows[0]["selection"])
        self.assertEqual(result["title"], title)
        self.assertEqual(bridge.native_catalog_title("a" * 299 + "\u200d" + "b"), "a" * 299)
        self.assertEqual(bridge.native_catalog_title("\u200dA \u200d B\u200c"), "A B")

    def test_native_codex_blank_name_and_messages_preserve_visible_receipt(self):
        cwd, data = self.codex_native_fixture(interpreter=True)
        path = cwd / "codex-thread.json"
        args = {"backend": "codex"}
        original = self.native_request(cwd, "list", **args)["sessions"][0]
        args["selection"] = original["selection"]
        before = self.native_request(cwd, "preview", **args)
        item = data["pages"][""]["data"][0]
        item["name"] = " \t\n\x07"
        data["thread"]["turns"][0]["items"].insert(1, {"type": "agentMessage", "text": " \t\n\ufeff"})
        path.write_text(json.dumps(data))
        self.assertEqual(self.native_request(cwd, "list", backend="codex")["sessions"][0]["title"], "Map?")
        self.assertEqual(self.native_request(cwd, "preview", **args), before)
        item["preview"] = " \n"
        path.write_text(json.dumps(data))
        self.assertEqual(self.native_request(cwd, "list", backend="codex")["sessions"][0]["title"], "")
        self.assertEqual(self.native_request(cwd, "adopt", receipt=before["receipt"], status=409,
                                             **args)["code"], "native_preview_changed")

    def test_native_opencode_long_preview_is_complete_and_read_only(self):
        cwd, _, _ = self.opencode_native_fixture()
        path = cwd / "native-catalog.json"
        data = json.loads(path.read_text())
        args = {"backend": "opencode", "selection": self.native_request(cwd, "list", backend="opencode")["sessions"][0]["selection"]}
        count = self.bridge.registry.count()
        events = [{"update": {"sessionUpdate": "agent_message_chunk" if i % 2 else "user_message_chunk",
                               "messageId": str(i), "content": {"type": "text", "text": str(i)}}}
                  for i in range(4097)]
        for length in (512, 513, 4096):
            data["events"] = events[:length]
            path.write_text(json.dumps(data))
            preview = self.native_request(cwd, "preview", **args)
            self.assertEqual([row["text"] for row in preview["messages"]], list(map(str, range(length))))
            if length == 512:
                receipt = preview["receipt"]
            else:
                self.assertTrue(preview["browse_only"])
                self.assertFalse(preview["adopt"])
                self.assertNotIn("receipt", preview)
        self.assertEqual(self.native_request(cwd, "adopt", receipt=receipt, status=422,
                                             **args)["code"], "native_history_limit")
        data["events"] = events
        path.write_text(json.dumps(data))
        self.assertEqual(self.native_request(cwd, "preview", status=422, **args)["code"], "native_history_limit")
        self.assertEqual(self.bridge.registry.count(), count)

    def test_native_codex_requires_scoped_schema_before_listing_threads(self):
        cwd, _ = self.codex_native_fixture(account_filter=False)
        caps = self.native_request(cwd, "capabilities", backend="codex")
        self.assertEqual((caps["state"], caps["list"], caps["load"]), ("unverified_scope", True, True))
        error = self.native_request(cwd, "list", backend="codex", status=409)
        self.assertEqual(error["code"], "native_unverified_scope")
        self.assertFalse((cwd / "codex-rpc.log").exists())

    def test_native_codex_reads_only_visible_items_and_resumes_without_overrides(self):
        cwd, data = self.codex_native_fixture(interpreter=True)
        current = data["thread"]
        count = self.bridge.registry.count()
        caps = self.native_request(cwd, "capabilities", backend="codex")
        self.assertEqual(caps["state"], "available")
        listed = self.native_request(cwd, "list", backend="codex")
        self.assertEqual([row["native_session"] for row in listed["sessions"]], [current["id"]])
        row = listed["sessions"][0]
        self.assertEqual((row["title"], row["updated_at"]), ("Map?", "2023-11-14T22:13:20Z"))
        self.assertNotIn("private-", json.dumps(listed))
        details = {"selection": row["selection"], "backend": "codex"}
        preview = self.native_request(cwd, "preview", **details)
        self.assertEqual(preview["messages"], [{"role": "user", "text": "Map?"},
                                             {"role": "assistant", "text": "It is blue."}])
        self.assertNotIn("private-", json.dumps(preview))
        self.assertEqual(self.bridge.registry.count(), count)
        record = cwd / "codex-thread.json"
        current["modelProvider"] = "new-local"
        record.write_text(json.dumps(data))
        self.assertEqual(self.native_request(cwd, "adopt", receipt=preview["receipt"], status=409,
                                            **details)["code"], "native_preview_changed")
        current["modelProvider"] = "local"
        record.write_text(json.dumps(data))
        session = self.native_request(cwd, "adopt", receipt=preview["receipt"], **details)["session"]
        sid = session["session_id"]
        self.assertTrue(session["native_adopted"])
        self.assertFalse(session["terminal_sync"])
        self.assertEqual(session["native_session"], current["id"])
        read_methods = [json.loads(line)[0] for line in (cwd / "codex-rpc.log").read_text().splitlines()]
        self.assertNotIn("thread/resume", read_methods)
        self.assertNotIn("thread/start", read_methods)
        self.assertNotIn("turn/start", read_methods)
        self.assertEqual(self.turn(sid, "Continue the map")[-1]["text"], "The same map.")
        restored = bridge.Registry(self.bridge.registry.path).get(sid)
        self.assertTrue(restored.native_adopted)
        self.assertEqual(restored.native, current["id"])
        data["resume_override"] = {"model": "different-model"}
        record.write_text(json.dumps(data))
        self.assertEqual(self.turn(sid, "Continue the map")[-1]["code"], "native_settings_changed")
        methods = [json.loads(line)[0] for line in (cwd / "codex-rpc.log").read_text().splitlines()]
        self.assertEqual(methods.count("turn/start"), 1)
        self.assertNotIn("thread/start", methods)

    def test_codex_workspace_schema_cache_tracks_each_command_file(self):
        with tempfile.TemporaryDirectory(dir=self.tmp.name) as directory:
            runtime = Path(directory, "node.exe")
            entry = Path(directory, "codex.js")
            runtime.touch()
            entry.touch()
            command = [str(runtime), str(entry)]
            with mock.patch.object(bridge, "cli_run", return_value=subprocess.CompletedProcess(command, 1)) as run, \
                    mock.patch.object(bridge, "time") as clock:
                clock.monotonic.return_value = 0
                for count, changed in enumerate((None, entry, runtime), 1):
                    if changed is not None:
                        changed.write_bytes(b"updated")
                    for _ in range(2):
                        self.assertEqual(bridge.codex_workspace_capabilities(command)["state"], "unsupported")
                    self.assertEqual(run.call_count, count)

    def test_native_codex_rechecks_metadata_before_loading_private_turns(self):
        cwd, data = self.codex_native_fixture()
        selection = self.native_request(cwd, "list", backend="codex")["sessions"][0]["selection"]
        record = cwd / "codex-thread.json"
        for override, code in [({"cwd": str(cwd.parent)}, "native_selection_changed"),
                               ({"source": "appServer"}, "native_selection_changed"),
                               ({"status": {"type": "active"}}, "native_busy")]:
            data["metadata_override"] = override
            record.write_text(json.dumps(data))
            self.assertEqual(self.native_request(cwd, "preview", selection=selection, backend="codex",
                                                status=409)["code"], code)
        calls = [json.loads(line) for line in (cwd / "codex-rpc.log").read_text().splitlines()]
        self.assertTrue(all(not args["includeTurns"] for method, args in calls if method == "thread/read"))
        data.pop("metadata_override")
        data["thread"]["turns"][0]["itemsView"] = "summary"
        record.write_text(json.dumps(data))
        self.assertEqual(self.native_request(cwd, "preview", selection=selection, backend="codex",
                                            status=422)["code"], "native_history_limit")

    def opencode_native_fixture(self):
        cwd, data, _ = self.native_fixture()
        native = "ses_" + hashlib.sha256(cwd.name.encode()).hexdigest()[:16]
        data["native"] = native
        data["events"] = [{"update": {"sessionUpdate": kind, "messageId": str(index),
                                      "content": {"type": "text", "text": text}}}
                          for index, (kind, text) in enumerate([
                              ("user_message_chunk", "Map?"), ("agent_message_chunk", "Checking. "),
                              ("tool_call_update", "tool details"), ("agent_message_chunk", "Maple.")])]
        info = {"id": native, "title": "Field notes", "projectID": "local-project",
                "location": {"directory": str(cwd)}, "time": {"created": 1000, "updated": 2000},
                "model": {"providerID": "local", "id": "cedar", "variant": "high"}, "agent": "plan"}
        api = data["opencode"] = {
            "native": native, "info": info, "pages": {"": {"data": [dict(info)], "cursor": {"next": None}}},
            "configOptions": [{"category": "model", "currentValue": "local/cedar"},
                              {"category": "thought_level", "currentValue": "high"},
                              {"category": "mode", "currentValue": "plan"}]}
        def persist():
            (cwd / "native-catalog.json").write_text(json.dumps(data))
        persist()
        return cwd, api, persist

    def test_native_opencode_filters_each_official_page_before_exposing_titles(self):
        cwd, api, persist = self.opencode_native_fixture()
        info = api["info"]
        foreign = {"directory": str(cwd.parent)}
        other = dict(info, id="ses_duplicate", location=foreign, title="Foreign")
        api["pages"] = {
            "": {"data": [other, dict(info, id="ses_duplicate"), dict(info, id="ses_missing", location={}),
                          dict(info, id="ses_no_project", projectID=""),
                          dict(info, id="ses_child", parentID=info["id"]), dict(info, id="ses_archive", time={"archived": 100}),
                          dict(info, id="ses_remote", location={**info["location"], "workspaceID": "other-workspace"})],
                 "cursor": {"next": "private-cursor"}},
            "private-cursor": {"data": [info, dict(info, id="ses_notebook")], "cursor": {"next": None}}}
        persist()
        self.assertEqual(self.native_request(cwd, "capabilities", backend="opencode")["state"], "available")
        listed = self.native_request(cwd, "list", backend="opencode")
        rows = listed["sessions"]
        self.assertEqual([(row["native_session"], row["title"]) for row in rows],
                         [(info["id"], "Field notes"), ("ses_notebook", "Field notes")])
        self.assertNotEqual(rows[0]["selection"], rows[1]["selection"])
        self.assertEqual(rows[0]["updated_at"], "1970-01-01T00:00:02.000Z")
        self.assertNotIn("Foreign", json.dumps(listed))
        self.assertNotIn("private-cursor", json.dumps(listed))
        self.assertEqual((cwd / "native-rpc.log").read_text().splitlines(), ["initialize"] * 2)

    def test_native_opencode_confirms_scoped_metadata_and_original_acp_settings(self):
        cwd, api, persist = self.opencode_native_fixture()
        target = self.native_request(cwd, "list", backend="opencode")["sessions"][0]["selection"]
        args = {"selection": target, "backend": "opencode"}
        info = api["info"]
        for changed, code in (({"id": "ses_else"}, "native_selection_changed"),
                              ({"location": {"directory": str(cwd.parent)}}, "native_selection_changed"),
                              ({"location": {**info["location"], "workspaceID": "other"}}, "native_selection_changed"),
                              ({"time": {"busy": 5, "idle": 4}}, "native_busy"),
                              ({"revert": {"messageID": "pending"}}, "native_settings_changed")):
            api["info"] = {**info, **changed}
            persist()
            self.assertEqual(self.native_request(cwd, "preview", status=409, **args)["code"], code)
        self.assertNotIn("session/load", (cwd / "native-rpc.log").read_text())
        for changed in ({"model": {"providerID": "other", "id": "cedar"}},
                        {"model": {**info["model"], "variant": "low"}}, {"agent": "build"}):
            api["info"] = {**info, **changed}
            persist()
            self.assertEqual(self.native_request(cwd, "preview", status=409, **args)["code"], "native_settings_changed")
        api["info"] = info
        persist()
        preview = self.native_request(cwd, "preview", **args)
        self.assertEqual(preview["messages"], [{"role": "user", "text": "Map?"}, {"role": "assistant", "text": "Checking. "},
                                               {"role": "assistant", "text": "Maple."}])
        self.assertEqual(preview["model"], "local/cedar")
        info["time"]["viewed"] = 3000
        info["model"] = dict(reversed(list(info["model"].items())))
        persist()
        session = self.native_request(cwd, "adopt", receipt=preview["receipt"], **args)["session"]
        sid = session["session_id"]
        self.assertEqual((session["native_session"], session["transport"], session["interactivePermissions"]),
                         (info["id"], "acp", True))
        self.assertIs(session["terminal_sync"], False)
        self.assertNotIn("terminal_settings", session)
        info["model"]["id"] = "maple"
        api["configOptions"][0]["currentValue"] = "local/maple"
        persist()
        self.assertEqual(self.native_request(cwd, "adopt", receipt=preview["receipt"], status=409, **args)["code"],
                         "native_preview_changed")
        newer = self.native_request(cwd, "preview", **args)
        with mock.patch.object(self.bridge.registry, "_save_locked", side_effect=OSError):
            self.assertEqual(self.native_request(cwd, "adopt", receipt=newer["receipt"], status=503, **args)["code"],
                             "native_store_unavailable")
        self.assertEqual(self.bridge.registry.get(sid).model, "local/cedar")
        updated = self.native_request(cwd, "adopt", receipt=newer["receipt"], **args)["session"]
        self.assertEqual((updated["session_id"], updated["model"]), (sid, "local/maple"))
        self.assertEqual(bridge.Registry(self.bridge.registry.path).get(sid).model, "local/maple")
        self.assertEqual(self.request("GET", "/v1/sessions/" + sid)[1]["session"]["interactivePermissions"], True)
        self.assertEqual(self.turn(sid, "One more note")[-1]["text"], "Still the same notebook.")
        api["info"] = None
        persist()
        self.assertEqual(self.turn(sid, "One more note")[-1]["code"], "native_selection_changed")
        calls = (cwd / "native-rpc.log").read_text().splitlines()
        self.assertEqual(calls.count("session/prompt"), 1)
        self.assertNotIn("session/new", calls)
        self.assertNotIn("session/list", calls)

    def test_native_opencode_context_and_compact_recheck_the_servers_session_location(self):
        cwd, api, _ = self.opencode_native_fixture()
        session = bridge.Session("oxs_notebook", "opencode", str(cwd), "local/cedar")
        session.native = api["native"]
        session.native_ready = True
        session.native_adopted = True
        info = dict(api["info"], location={"directory": str(cwd.parent)})
        methods = []
        def read(req, timeout):
            methods.append(req.get_method())
            return io.BytesIO(json.dumps({"data": info}).encode())
        with mock.patch.object(bridge.OPENCODE_SERVER, "get", return_value=(8123, "sample")), \
             mock.patch.object(bridge.urllib.request, "urlopen", side_effect=read):
            self.assertEqual(self.bridge.context(session)["context"], {})
            response = bridge.opencode_compact(session, 5)
            self.assertFalse(response["ok"])
            self.assertEqual(response["code"], "native_selection_changed")
            session.cwd = str(cwd.parent.parent)
            for operation in (self.bridge.context, self.bridge.compact):
                with self.assertRaises(bridge.SessionOperationError) as denied:
                    operation(session)
                self.assertEqual(denied.exception.code, "native_workspace_denied")
        self.assertEqual(methods, ["GET", "GET"])

    def test_claude_read_only_library_requires_optional_sdk(self):
        with mock.patch.object(bridge.shutil, "which", return_value="claude"), mock.patch.object(bridge, "claude_history_sdk", return_value=None):
            cap = self.native_request(self.tmp.name, "capabilities", backend="claude")
            self.assertEqual((cap["state"], cap["list"], cap["load"], cap["adopt"]), ("sdk_required", False, False, False))
            self.assertEqual(self.native_request(self.tmp.name, "list", backend="claude", status=409)["code"], "native_sdk_required")

    def test_claude_read_only_library_isolates_project_and_verifies_snapshot(self):
        import types
        import uuid
        native = "790cd03a-5f22-4aad-9e5f-237cf09ae0ea"
        q, a, hidden, tool = [str(uuid.uuid4()) for _ in range(4)]
        async def read_messages(store, sid, *, directory):
            self.assertEqual(sid, native)
            self.assertIsNone(await store.load({"project_key": "foreign", "session_id": sid}))
            items = await store.load({"project_key": "shared-encoding", "session_id": sid})
            return [types.SimpleNamespace(type=m["type"], uuid=m["uuid"], session_id=sid,
                                          parent_tool_use_id=None, message=m["message"]) for m in items]
        with tempfile.TemporaryDirectory(dir=self.tmp.name) as temp, mock.patch.dict(os.environ, {"CLAUDE_CONFIG_DIR": temp}), \
                mock.patch.object(bridge.shutil, "which", return_value="claude"), mock.patch.object(
                    bridge, "claude_history_sdk", return_value=(lambda _: "shared-encoding", read_messages)):
            root = Path(temp)
            cwd, other = root / "fern-bed", root / "fern" / "bed"
            cwd.mkdir()
            other.mkdir(parents=True)
            folder = root / "projects" / "shared-encoding"
            folder.mkdir(parents=True)
            path = folder / (native + ".jsonl")
            def message(key, parent, role, content):
                return {"type": role, "cwd": str(cwd), "sessionId": native, "parentUuid": parent, "uuid": key,
                        "message": {"role": role, "content": content}}
            events = [message(q, None, "user", "Atlas"), message(a, q, "assistant", [
                        {"type": "thinking", "thinking": "internal"}, {"type": "text", "text": "North."}]),
                      dict(message(hidden, a, "user", "Compressed detail"), isCompactSummary=True),
                      message(tool, hidden, "user", [{"type": "tool_result", "content": "Private result"}])]
            def write():
                path.write_text("".join(json.dumps(s) + "\n" for s in events))
            write()
            def req(room, action, **kwargs):
                return self.native_request(room, action, backend="claude", **kwargs)
            count = self.bridge.registry.count()
            self.assertEqual(req(other, "list")["sessions"], [])
            row, = req(cwd, "list")["sessions"]
            self.assertEqual(row["title"], "Atlas")
            handle = {"selection": row["selection"]}
            preview = req(cwd, "preview", **handle)
            self.assertIs(preview["adopt"], False)
            self.assertEqual(preview["messages"], [{"role": "user", "text": "Atlas"}, {"role": "assistant", "text": "North."}])
            self.assertEqual(req(cwd, "adopt", status=409, receipt=preview["receipt"], **handle)["code"], "native_read_only")
            self.assertEqual(self.bridge.registry.count(), count)
            events[1]["cwd"] = str(other)
            write()
            self.assertEqual(req(cwd, "list")["sessions"], [])
            self.assertEqual(req(cwd, "preview", status=409, **handle)["code"], "native_selection_changed")
            events[1]["cwd"] = str(cwd)
            events[1]["parentUuid"] = str(uuid.uuid4())
            write()
            self.assertEqual(req(cwd, "list")["sessions"], [])
            path.unlink()
            path.symlink_to(root / "missing")
            self.assertEqual(req(cwd, "list")["sessions"], [])

    def test_claude_native_binding_rechecks_activity_identity_and_saved_reply(self):
        import types
        native = "790cd03a-5f22-4aad-9e5f-237cf09ae0eb"
        user_id = "18c52225-6264-4ad2-bbc3-2bc39a68b87c"
        assistant_id = "141330b5-1c53-4765-9789-97830f226ab7"
        async def read_messages(store, sid, *, directory):
            rows = await store.load({"project_key": "garden", "session_id": sid})
            return [types.SimpleNamespace(type=row["type"], uuid=row["uuid"], session_id=sid,
                                          parent_tool_use_id=None, message=row["message"]) for row in rows]

        cli = """
import json, os, sys, uuid
from pathlib import Path
args = sys.argv[1:]
if args == ["--version"]:
    print("2.1.169 (Claude Code)")
elif args == ["agents", "--json"]:
    print(Path("claude-processes.json").read_text())
else:
    assert "--session-id" not in args
    source = Path(args[args.index("--resume") + 1])
    assert source.is_absolute() and source.exists()
    native = source.stem
    cwd = os.getcwd()
    prompt = args[-1]
    reply = str(uuid.uuid4())
    parent = [row["uuid"] for row in map(json.loads, source.read_text().splitlines()) if "uuid" in row][-1]
    print(json.dumps({"type": "system", "subtype": "init", "session_id": native,
                      "cwd": cwd + "-other" if prompt == "different directory" else cwd}))
    for role, text in (("user", prompt), ("assistant", "The map is ready.")):
        uid = reply if role == "assistant" else str(uuid.uuid4())
        message = {"role": role, "content": [{"type": "text", "text": text}]}
        if prompt not in ("different directory", "unsaved", "unrelated root"):
            with source.open("a") as output:
                output.write(json.dumps({"type": role, "sessionId": native, "cwd": cwd, "uuid": uid,
                                         "parentUuid": parent, "message": message}) + "\\n")
        parent = uid
        if role == "assistant":
            if prompt == "unrelated root":
                with source.open("a") as output:
                    output.write(json.dumps({"type": role, "sessionId": native, "cwd": cwd, "uuid": uid,
                                             "parentUuid": None, "message": message}) + "\\n")
            print(json.dumps({"type": role, "session_id": native, "uuid": uid, "message": message}))
    print(json.dumps({"type": "result", "subtype": "success", "session_id": native,
                      "is_error": False, "result": "The map is ready."}))
"""
        with tempfile.TemporaryDirectory(dir=self.tmp.name) as directory, \
                mock.patch.dict(os.environ, {"CLAUDE_CONFIG_DIR": directory, "CLAUDE_CODE_PROJECT_DIR_NAME": "",
                                             "CLAUDE_CODE_SKIP_PROMPT_HISTORY": ""}), \
                self.executable_fixture("native-claude-adoption", cli), \
                mock.patch.object(bridge, "claude_history_sdk", return_value=(lambda _: "garden", read_messages)):
            cwd = Path(directory)
            roster = cwd / "claude-processes.json"
            roster.write_text("[]")
            folder = cwd / "projects" / "garden"
            folder.mkdir(parents=True)
            path = folder / (native + ".jsonl")
            nodes = [{"type": role, "sessionId": native, "cwd": directory, "uuid": uid, "parentUuid": parent,
                      "message": {"role": role, "content": text}}
                     for uid, parent, role, text in [(user_id, None, "user", "Draw a map."),
                                                       (assistant_id, user_id, "assistant", "I have a draft.")]]
            path.write_text("".join(json.dumps(row) + "\n" for row in nodes))

            def req(action, **fields):
                return self.native_request(cwd, action, backend="claude", **fields)

            self.assertIs(req("capabilities")["adopt"], True)
            selection = req("list")["sessions"][0]["selection"]
            first = req("preview", selection=selection)
            self.assertIs(first["adopt"], True)
            roster.write_text(json.dumps([{"kind": "interactive", "sessionId": native, "cwd": directory,
                                           "status": "idle"}]))
            self.assertEqual(req("adopt", selection=selection, receipt=first["receipt"], status=409)["code"],
                             "native_terminal_active")
            roster.write_text("{}")
            self.assertEqual(req("adopt", selection=selection, receipt=first["receipt"], status=409)["code"],
                             "native_state_unavailable")
            roster.write_text("[]")
            with path.open("a") as output:
                output.write(json.dumps({"type": "permission-mode", "sessionId": native, "permissionMode": "plan"}) + "\n")
            self.assertEqual(req("adopt", selection=selection, receipt=first["receipt"], status=409)["code"],
                             "native_preview_changed")
            preview = req("preview", selection=selection)
            self.assertEqual(preview["messages"], first["messages"])
            binding = req("adopt", selection=selection, receipt=preview["receipt"])["session"]
            self.assertEqual(binding["native_session"], native)
            self.assertEqual((binding["transport"], binding["interactivePermissions"]), ("print-session", False))
            self.assertNotIn("native_source", binding)
            sid = binding["session_id"]
            saved = bridge.Registry(self.bridge.registry.path).get(sid)
            self.assertEqual(saved.native_source, str(path))
            self.assertEqual(req("adopt", selection=selection, receipt=preview["receipt"])["session"]["session_id"], sid)
            with self.assertRaises(urllib.error.HTTPError) as command:
                self.turn(sid, "/clear")
            with command.exception as rejected:
                self.assertEqual((rejected.code, json.load(rejected)["code"]), (409, "native_terminal_command"))
            self.assertEqual(self.turn(sid, "different directory")[-1]["code"], "native_selection_changed")
            self.assertEqual(self.turn(sid, "unsaved")[-1]["code"], "native_result_unverified")
            self.assertEqual(self.turn(sid, "unrelated root")[-1]["code"], "native_result_unverified")
            current = self.turn(sid, "Complete this map.")
            self.assertEqual((current[-1]["type"], current[-1]["native_session"]), ("done", native))
            self.assertEqual(current[-1]["text"], "The map is ready.")

    def test_pi_workspace_reads_only_saved_branch_and_never_binds(self):
        with tempfile.TemporaryDirectory(dir=self.tmp.name) as temp, mock.patch.dict(
                os.environ, {"PI_CODING_AGENT_DIR": temp}), mock.patch.object(bridge.shutil, "which", return_value="pi"):
            base = Path(temp)
            cwd, other = base / "fern-bed", base / "fern" / "bed"
            cwd.mkdir()
            other.mkdir(parents=True)
            directory = bridge.pi_workspace_directory(str(cwd))
            self.assertEqual(directory, bridge.pi_workspace_directory(str(other)))
            directory.mkdir(parents=True)
            def save(name, workspace, native, events):
                path = directory / (name + ".jsonl")
                rows = [{"type": "session", "version": 3, "cwd": str(workspace), "id": native}, *events]
                path.write_text("".join(json.dumps(row) + "\n" for row in rows))
                return path
            def message(key, parent, role, content):
                return {"type": "message", "id": key, "parentId": parent, "message": {"role": role, "content": content}}
            items = [
                {"type": "model_change", "id": "model", "parentId": None, "provider": "garden", "modelId": "elm"},
                message("first", "model", "user", "How tall?"),
                message("other", "first", "assistant", "Abandoned branch."),
                message("second", "first", "assistant", [{"type": "text", "text": "Eight"}, {"type": "thinking", "thinking": "private"},
                                                       {"type": "text", "text": " metres."}]),
                message("tool", "second", "toolResult", [{"type": "text", "text": "private tool transcript"}]),
                {"type": "context_edit", "id": "edit", "parentId": "tool", "targetId": "first", "replacement": None},
            ]
            source = save("one", cwd, "pine", items)
            before = source.read_bytes()
            foreign = save("two", other, "fir", [message("x", None, "user", "Foreign room")])
            (directory / "mirror.jsonl").symlink_to(foreign)
            count = self.bridge.registry.count()
            def request(action, **kwargs):
                return self.native_request(cwd, action, backend="pi", **kwargs)
            self.assertIs(request("capabilities")["adopt"], False)
            rows = request("list")["sessions"]
            self.assertEqual([(r["native_session"], r["title"]) for r in rows], [("pine", "How tall?")])
            token = rows[0]["selection"]
            result = request("preview", selection=token)
            self.assertEqual(result["messages"], [{"role": "user", "text": "How tall?"},
                                                   {"role": "assistant", "text": "Eight metres."}])
            self.assertEqual(result["model"], "garden/elm")
            self.assertIs(result["adopt"], False)
            self.assertEqual(request("adopt", selection=token, receipt=result["receipt"], status=409)["code"], "native_read_only")
            self.assertEqual(self.bridge.registry.count(), count)
            self.assertEqual(source.read_bytes(), before)
            save("one", other, "pine", items)
            self.assertEqual(request("preview", selection=token, status=409)["code"], "native_selection_changed")

    def test_pi_legacy_linear_history_and_latest_session_name(self):
        with tempfile.TemporaryDirectory(dir=self.tmp.name) as temp, mock.patch.dict(
                os.environ, {"PI_CODING_AGENT_DIR": temp}), mock.patch.object(bridge.shutil, "which", return_value="pi"):
            directory = bridge.pi_workspace_directory(temp)
            directory.mkdir(parents=True)
            path = directory / "book.jsonl"
            def check(header, events, title, text):
                raw = "\n\n".join(json.dumps(row) for row in [dict(type="session", cwd=temp, id="book", **header), *events])
                path.write_text(raw)
                row, = self.native_request(temp, "list", backend="pi")["sessions"]
                preview = self.native_request(temp, "preview", backend="pi", selection=row["selection"])
                self.assertEqual((row["title"], preview["title"]), (title, title))
                self.assertEqual([m["text"] for m in preview["messages"]], text)
                self.assertEqual(path.read_text(), raw)
            def message(role, text, **ids):
                return {"type": "message", "message": {"role": role, "content": text}, **ids}
            legacy = [message("user", "Orchard"), message("assistant", "Cedar"),
                      {"type": "compaction", "firstKeptEntryIndex": 1, "summary": "Earlier"},
                      message("user", "Valley"), message("assistant", "Elm")]
            for header in ({}, {"version": 1}):
                check(header, legacy, "Orchard", ["Orchard", "Cedar", "Valley", "Elm"])
            tree = [message("user", "Orchard", id="q", parentId=None),
                    {"type": "session_info", "id": "name", "parentId": "q", "name": "First"},
                    message("hookMessage", "Extension", id="extension", parentId="name"),
                    message("assistant", "Other branch", id="other", parentId="extension"),
                    {"type": "session_info", "id": "rename", "parentId": "other", "name": "Second"},
                    message("assistant", "Cedar", id="reply", parentId="q")]
            check({"version": 2}, tree, "Second", ["Orchard", "Cedar"])
            tree.append({"type": "session_info", "id": "clear", "parentId": "reply", "name": " "})
            check({"version": 2}, tree, "Orchard", ["Orchard", "Cedar"])

    def test_pi_native_adoption_verifies_rpc_session_and_saved_turn(self):
        program = r'''
import json, os, sys
from pathlib import Path

if sys.argv[1:] == ["--version"]:
    print("1.6.1")
    sys.exit()
cwd = Path.cwd()
mode = (cwd / "rpc-mode").read_text()
source = Path(sys.argv[4])
assert sys.argv[1:] == ["--mode", "rpc", "--session", str(source)]
assert source.parent.parent.parent == Path(os.environ["PI_CODING_AGENT_DIR"])
header, *entries = map(json.loads, source.read_text().splitlines())
assert header["cwd"] == str(cwd) and source.name == "ordinary.jsonl"

def send(kind, **fields):
    print(json.dumps({"type": kind, **fields}), flush=True)

def respond(command, **data):
    send("response", id=command["id"], command=command["type"], success=True, data=data)

def persist(message, key, parent):
    entry = {"type": "message", "id": key, "parentId": parent, "message": message}
    with source.open("a") as output:
        output.write(json.dumps(entry) + "\n")

for line in sys.stdin:
    command = json.loads(line)
    kind = command["type"]
    with (cwd / "rpc-log").open("a") as trace:
        trace.write(kind + "\n")
    if kind == "get_state":
        respond(command, sessionId=header["id"],
                sessionFile=str(source if mode != "wrong-file" else source.with_name("other.jsonl")),
                isStreaming=False, isCompacting=False, pendingMessageCount=0,
                model={"provider": "garden", "id": "elm" if mode != "wrong-model" else "spruce"})
    elif kind == "prompt":
        user = {"role": "user", "content": command["message"], "timestamp": 2}
        answer = {"role": "assistant", "content": [{"type": "text", "text": "Tall enough."}],
                  "stopReason": "stop", "timestamp": 3, "usage": {"input": 4, "output": 2}}
        respond(command, disposition="started")
        send("message_end", message=user)
        send("turn_start")
        if mode == "dialog":
            send("extension_ui_request", id="confirm-1", method="confirm")
            assert json.loads(sys.stdin.readline()) == {"type": "extension_ui_response", "id": "confirm-1", "cancelled": True}
        send("message_update", assistantMessageEvent={"type": "text_delta", "delta": "Tall "})
        if mode == "stop":
            continue
        send("message_update", assistantMessageEvent={"type": "text_delta", "delta": "enough."})
        if mode in ("dialog", "abandoned"):
            user_id = "user-" + mode
            persist(user, user_id, entries[-1]["id"])
            persist(answer, "answer-" + mode, user_id)
        if mode == "abandoned":
            persist({"role": "user", "content": "Another saved branch."}, "another-branch", entries[-1]["id"])
        send("turn_end", message=answer, toolResults=[])
        send("agent_settled", aborted=False)
    elif kind == "abort":
        send("agent_settled", aborted=True)
        respond(command)
    else:
        raise AssertionError(kind)
'''
        with tempfile.TemporaryDirectory(dir=self.tmp.name) as temp, \
                mock.patch.dict(os.environ, {"PI_CODING_AGENT_DIR": temp}), \
                self.executable_fixture("pi-native-fixture", program):
            cwd = Path(temp) / "garden"
            cwd.mkdir()
            directory = bridge.pi_workspace_directory(str(cwd))
            directory.mkdir(parents=True)
            source = directory / "ordinary.jsonl"
            header = {"type": "session", "version": 3, "id": "pine", "cwd": str(cwd)}
            model = {"type": "model_change", "id": "model", "parentId": None, "provider": "garden", "modelId": "elm"}
            user = {"type": "message", "id": "user", "parentId": "model",
                    "message": {"role": "user", "content": "Measure the tree."}}
            answer = {"type": "message", "id": "answer", "parentId": "user",
                      "message": {"role": "assistant", "content": [{"type": "text", "text": "Eight metres."}]}}
            source.write_text("".join(json.dumps(row) + "\n" for row in (header, model, user, answer)))

            def request(action, **kwargs):
                return self.native_request(cwd, action, backend="pi", **kwargs)

            self.assertIs(request("capabilities")["adopt"], True)
            selection = request("list")["sessions"][0]["selection"]
            preview = request("preview", selection=selection)
            self.assertIs(preview["adopt"], True)
            with source.open("a") as transcript:
                transcript.write(json.dumps({"type": "custom", "id": "custom", "parentId": "answer", "data": "Note"}) + "\n")
            self.assertEqual(request("adopt", selection=selection, receipt=preview["receipt"], status=409)["code"],
                             "native_preview_changed")
            current = request("preview", selection=selection)
            self.assertEqual(current["messages"], preview["messages"])
            original = source.read_bytes()
            session = request("adopt", selection=selection, receipt=current["receipt"])["session"]
            sid = session["session_id"]
            self.assertEqual(request("adopt", selection=selection, receipt=current["receipt"])["session"], session)
            self.assertEqual((session["harness"], session["native_session"], session["transport"]), ("pi", "pine", "pi-rpc"))
            self.assertIs(session["native_adopted"], True)
            self.assertIs(session["interactivePermissions"], False)
            self.assertEqual(source.read_bytes(), original)
            trace, mode = cwd / "rpc-log", cwd / "rpc-mode"
            self.assertFalse(trace.exists())
            restored = bridge.Registry(self.bridge.registry.path).get(sid)
            self.assertEqual(restored.native_source, str(source))
            self.assertEqual(restored.native_source_identity, bridge.pi_source_identity(source.stat()))
            for setting, code in (("wrong-file", "native_selection_changed"), ("wrong-model", "native_settings_changed")):
                mode.write_text(setting)
                self.assertEqual(self.turn(sid, "Measure again.")[-1]["code"], code)
            self.assertNotIn("prompt", trace.read_text().splitlines())

            for setting in ("unsaved", "abandoned"):
                mode.write_text(setting)
                self.assertEqual(self.turn(sid, "Measure again.")[-1]["code"], "native_result_unverified")
            mode.write_text("dialog")
            events = self.turn(sid, "Measure again.")
            self.assertEqual([event["text"] for event in events if event["type"] == "text"], ["Tall ", "enough."])
            self.assertEqual((events[-1]["type"], events[-1]["native_session"], events[-1]["text"]),
                             ("done", "pine", "Tall enough."))
            self.assertTrue(source.read_bytes().startswith(original))
            self.assertEqual(request("preview", selection=selection)["messages"][-2:], [
                {"role": "user", "text": "Measure again."}, {"role": "assistant", "text": "Tall enough."},
            ])

            mode.write_text("stop")
            request_id = bridge.uuid.uuid4().hex
            route = f"/v1/sessions/{sid}"
            with concurrent.futures.ThreadPoolExecutor(1) as executor:
                running = executor.submit(self.request, "POST", route + "/turns", {"text": "Stop this turn."},
                                          raw=True, headers={"X-Ox-Turn-Request-Id": request_id})
                deadline = time.monotonic() + 5
                while trace.read_text().splitlines().count("prompt") < 4 and time.monotonic() < deadline:
                    time.sleep(0.01)
                self.assertEqual(trace.read_text().splitlines().count("prompt"), 4)
                self.assertEqual(self.request("DELETE", route + "/turn-requests/" + request_id)[0], 200)
                status, records = running.result(timeout=5)
            self.assertEqual(status, 200)
            self.assertEqual(json.loads(records.splitlines()[-1])["message"], "turn stopped")
            self.assertIn("abort", trace.read_text().splitlines())

            duplicate = source.with_suffix(".tmp")
            duplicate.write_bytes(source.read_bytes())
            duplicate.replace(source)
            with self.assertRaises(urllib.error.HTTPError) as replaced:
                self.turn(sid, "Measure again.")
            with replaced.exception as response:
                self.assertEqual((response.code, json.load(response)["code"]), (409, "native_selection_changed"))
            self.assertEqual(trace.read_text().splitlines().count("prompt"), 4)

    def test_pi_catalog_excludes_ambiguous_ids_and_bounds_reads(self):
        with tempfile.TemporaryDirectory(dir=self.tmp.name) as temp, mock.patch.dict(
                os.environ, {"PI_CODING_AGENT_DIR": temp}), mock.patch.object(bridge.shutil, "which", return_value="pi"):
            cwd = Path(temp)
            directory = bridge.pi_workspace_directory(temp)
            directory.mkdir(parents=True)
            header = json.dumps({"type": "session", "cwd": temp, "id": "orchard", "version": 1}) + "\n"
            path = directory / "first.jsonl"
            path.write_text(header + json.dumps({"type": "message", "message": {"role": "user", "content": "Legacy"}}) + "\n")
            copy = directory / "second.jsonl"
            copy.write_bytes(path.read_bytes())
            def request(action, **kwargs):
                return self.native_request(cwd, action, backend="pi", **kwargs)
            self.assertEqual(request("list")["sessions"], [])
            copy.unlink()
            token = request("list")["sessions"][0]["selection"]
            self.assertEqual(request("preview", selection=token)["messages"], [{"role": "user", "text": "Legacy"}])
            with path.open("ab") as large:
                large.truncate(17 * 1024 * 1024)
            self.assertEqual(request("preview", selection=token, status=422)["code"], "native_history_limit")

    def test_grok_workspace_crosschecks_scoped_export_with_typed_messages(self):
        import uuid
        cwd, data, row = self.native_fixture()
        native = str(uuid.uuid4())
        question = "Read the note.\n\n## Assistant\n\nA heading inside the request."
        answer = "The note is blue."
        row.update(sessionId=native, _meta={"x.ai/session": {"kind": "build", "facets": {"cwd": str(cwd), "kind": "build"}}})
        def entry(identity, kind, directory):
            return {**row, "sessionId": identity, "_meta": {"x.ai/session": {"kind": kind, "facets": {"cwd": directory, "kind": kind}}}}
        other = str(uuid.uuid4())
        rows = [row, entry(str(uuid.uuid4()), "conversation", str(cwd)), entry(other, "build", str(cwd)),
                entry(other, "build", "/another-folder"), {**row, "sessionId": str(uuid.uuid4()), "_meta": {}}]
        page = {"sessions": rows, "_meta": {"x.ai/facets": {"scope": "window"}}}
        export = f"## User\n\n{question}\n\n## Assistant\n\nChecking.\n\n## Tools\n\n- Tool: read_file\n\n## Assistant\n\n{answer}"
        data.update(grok=True, native=native, export=export, pages={"": page})
        def save():
            (cwd / "native-catalog.json").write_text(json.dumps(data))
        home = cwd / "grok"
        path = home / "sessions" / urllib.parse.quote(str(cwd), safe="") / native
        path.mkdir(parents=True)
        (path / "summary.json").write_text(json.dumps({"info": {"id": native, "cwd": str(cwd)}, "current_model_id": "grok-lab"}))
        def event(role, text, **fields):
            return {"method": "session/update", "params": {"sessionId": native, "update": {
                "sessionUpdate": role, "content": {"type": "text", "text": text, **fields}}}}
        tool = {"method": "session/update", "params": {"sessionId": native, "update": {
            "sessionUpdate": "tool_call", "toolCallId": "call_one", "_meta": {"x.ai/tool": {"name": "read_file"}}}}}
        updates = [event("user_message_chunk", question), event("agent_message_chunk", "Checking."), tool,
                   event("agent_thought_chunk", "private"),
                   event("agent_message_chunk", "private", annotations={"audience": ["assistant"]}),
                   event("agent_message_chunk", "The note "), event("agent_message_chunk", "is blue.")]
        (path / "updates.jsonl").write_text("".join(json.dumps(e) + "\n" for e in updates))
        def req(action, **fields):
            return self.native_request(cwd, action, backend="grok", **fields)
        with mock.patch.dict(os.environ, GROK_HOME=str(home)):
            save()
            self.assertIs(req("capabilities")["adopt"], False)
            sessions = req("list")["sessions"]
            self.assertEqual([record["native_session"] for record in sessions], [native])
            selection = {"selection": sessions[0]["selection"]}
            preview = req("preview", **selection)
            self.assertEqual(preview["messages"], [
                {"role": "user", "text": question}, {"role": "assistant", "text": "Checking."}, {"role": "assistant", "text": answer}])
            self.assertEqual(preview["model"], "grok-lab")
            self.assertIs(preview["adopt"], False)
            self.assertEqual(req("adopt", status=409, receipt=preview["receipt"], **selection)["code"], "native_read_only")
            data["export"] += "New message"
            save()
            self.assertEqual(req("preview", status=409, **selection)["code"], "native_history_unverified")
            (path / "summary.json").write_text(json.dumps({"info": {"id": native, "cwd": "/another-folder"}}))
            self.assertEqual(req("preview", status=409, **selection)["code"], "native_selection_changed")
            del page["_meta"]
            save()
            self.assertEqual(req("capabilities")["state"], "unverified_scope")
            self.assertEqual(req("list", status=409)["code"], "native_unverified_scope")
        commands = set((cwd / "native-rpc.log").read_text().splitlines())
        self.assertEqual(commands, {"initialize", "session/list", "export"})

    def test_native_workspace_handshake_scope_and_login(self):
        cwd, data, _ = self.native_fixture()
        self.native_request(cwd, "capabilities", token="unknown", status=401)
        self.assertEqual(self.native_request(cwd.parent.parent, "capabilities", status=403)["code"],
                         "native_workspace_denied")
        self.assertFalse((cwd / "native-rpc.log").exists())
        for backend in ("opencode", "grok"):
            result = self.native_request(cwd, "capabilities", backend=backend)
            self.assertEqual((result["state"], result["list"], result["load"]), ("unverified_scope", True, True))
            self.assertEqual(self.native_request(cwd, "list", backend=backend, status=409)["code"],
                             "native_unverified_scope")
        self.assertEqual((cwd / "native-rpc.log").read_text().splitlines(), ["initialize"] * 4)
        data["login"] = True
        (cwd / "native-catalog.json").write_text(json.dumps(data))
        self.assertEqual(self.native_request(cwd, "capabilities")["state"], "login_required")
        result = self.native_request(cwd, "list", status=409)
        self.assertEqual(result["code"], "native_login_required")
        self.assertNotIn("private-account-detail", str(result))
        data["capabilities"]["loadSession"] = False
        (cwd / "native-catalog.json").write_text(json.dumps(data))
        self.assertEqual(self.native_request(cwd, "capabilities")["state"], "unsupported")
        with mock.patch.object(bridge.shutil, "which", return_value=None):
            self.assertEqual(self.native_request(cwd, "capabilities")["state"], "not_installed")

    def test_native_workspace_pages_hide_other_roots_and_upstream_cursors(self):
        cwd, data, row = self.native_fixture()
        count = self.bridge.registry.count()
        own = [{**row, "sessionId": f"{row['sessionId']}-{index}", "_meta": {"path": "external-detail"}}
               for index in range(29)]
        wrong = {**row, "cwd": str(cwd.parent), "title": "foreign-secrets"}
        upstream = "upstream-internal-directory"
        data["pages"] = {"": {"sessions": [wrong, row, *own[:27]], "nextCursor": upstream},
                         upstream: {"sessions": own[27:]}}
        (cwd / "native-catalog.json").write_text(json.dumps(data))
        first = self.native_request(cwd, "list")
        second = self.native_request(cwd, "list", cursor=first["next_cursor"])
        self.assertEqual(len(first["sessions"]), 25)
        self.assertEqual([r["native_session"] for r in first["sessions"] + second["sessions"]],
                         [r["sessionId"] for r in own])
        self.assertEqual(second["next_cursor"], "")
        for value in ("foreign-secrets", "external-detail", upstream, str(cwd.parent) + '", "title": "foreign'):
            self.assertNotIn(value, json.dumps([first, second]))
        selection = first["sessions"][0]["selection"]
        self.assertEqual(self.native_request(cwd.parent, "preview", selection=selection, status=409)["code"],
                         "native_selection_expired")
        self.assertEqual(self.native_request(cwd, "list", cursor=selection, status=409)["code"], "native_selection_expired")
        self.assertEqual(self.native_request(cwd, "preview", selection=own[0]["sessionId"], status=409)["code"],
                         "native_selection_expired")
        handles = self.bridge.native_handles
        with handles.lock:
            handles.handles[selection] = (0, *handles.handles[selection][1:])
        self.assertEqual(self.native_request(cwd, "preview", selection=selection, status=409)["code"],
                         "native_selection_expired")
        data["pages"][upstream]["nextCursor"] = upstream
        (cwd / "native-catalog.json").write_text(json.dumps(data))
        self.assertEqual(self.native_request(cwd, "list", cursor=first["next_cursor"], status=422)["code"],
                         "native_list_limit")
        self.assertEqual(self.bridge.registry.count(), count)
        self.assertNotIn("session/load", (cwd / "native-rpc.log").read_text())

    def test_native_workspace_preview_adopt_and_continue_same_session(self):
        cwd, data, _ = self.native_fixture()
        count = self.bridge.registry.count()
        def chunk(kind, text, **kwargs):
            return {"update": {"sessionUpdate": kind, "content": {"type": "text", "text": text}, **kwargs}}
        events = [chunk("user_message_chunk", "Cedar", messageId="q"),
                  chunk("user_message_chunk", "?", messageId="q"),
                  chunk("agent_thought_chunk", "private-thought"),
                  chunk("tool_call_update", "private-tool", rawOutput={"details": "private-tool"}),
                  {**chunk("agent_message_chunk", "foreign-history"), "session": "another-session"},
                  {"update": {"sessionUpdate": "agent_message_chunk", "content": {"type": "resource", "uri": "file:///secret"}}},
                  {"update": {"sessionUpdate": "agent_message_chunk", "content": {"type": "text", "text": "private-audience",
                                                                                  "annotations": {"audience": ["assistant"]}}}},
                  chunk("agent_message_chunk", "Blue", messageId="a"), chunk("agent_message_chunk", ".", messageId="a")]
        data["events"] = events
        storage = cwd / "native-catalog.json"
        storage.write_text(json.dumps(data))
        selection = self.native_request(cwd, "list")["sessions"][0]["selection"]
        before = self.native_request(cwd, "preview", selection=selection)
        self.assertEqual(before["messages"], [{"role": "user", "text": "Cedar?"}, {"role": "assistant", "text": "Blue."}])
        self.assertEqual(before["model"], "original-low")
        self.assertEqual(self.bridge.registry.count(), count)
        events.append(chunk("user_message_chunk", "New terminal note"))
        storage.write_text(json.dumps(data))
        self.assertEqual(self.native_request(cwd, "adopt", selection=selection, receipt=before["receipt"], status=409)["code"],
                         "native_preview_changed")
        self.assertEqual(self.bridge.registry.count(), count)
        current = self.native_request(cwd, "preview", selection=selection)
        with mock.patch.object(self.bridge.registry, "_save_locked", side_effect=OSError("test persistence")):
            self.assertEqual(self.native_request(cwd, "adopt", selection=selection, receipt=current["receipt"], status=503)["code"],
                             "native_store_unavailable")
        self.assertEqual(self.bridge.registry.count(), count)
        def accept():
            return self.native_request(cwd, "adopt", selection=selection, receipt=current["receipt"])["session"]
        with concurrent.futures.ThreadPoolExecutor(2) as pool:
            first, second = [future.result() for future in (pool.submit(accept), pool.submit(accept))]
        self.assertEqual(first["session_id"], second["session_id"])
        self.assertEqual(first["native_session"], data["native"])
        self.assertIs(first["native_adopted"], True)
        self.assertIs(first["terminal_sync"], False)
        self.assertEqual(self.bridge.registry.count(), count + 1)
        sid = first["session_id"]
        restored = bridge.Registry(self.bridge.registry.path).get(sid)
        self.assertTrue(restored.native_adopted)
        self.assertEqual(restored.native, data["native"])
        self.assertNotIn("session/prompt", (cwd / "native-rpc.log").read_text())
        with self.assertRaises(urllib.error.HTTPError) as rejected:
            self.request("POST", f"/v1/sessions/{sid}/turns", {"text": "One more note", "system": "Another profile"})
        with rejected.exception as error:
            self.assertEqual((error.code, json.load(error)["code"]), (409, "native_settings_changed"))
        loads = (cwd / "native-rpc.log").read_text().count("session/load")
        with self.bridge.registry.get(sid).lock:
            self.assertEqual(self.native_request(cwd, "preview", selection=selection, status=409)["code"], "native_busy")
        self.assertEqual((cwd / "native-rpc.log").read_text().count("session/load"), loads)
        data["model"] = "terminal-updated-model"
        storage.write_text(json.dumps(data))
        self.assertEqual(self.turn(sid, "One more note")[-1]["text"], "Still the same notebook.")
        self.assertEqual(self.request("GET", f"/v1/sessions/{sid}")[1]["session"]["model"], data["model"])
        data["opened_id"] = "different-session"
        storage.write_text(json.dumps(data))
        self.assertEqual(self.turn(sid, "One more note")[-1]["code"], "native_selection_changed")
        data["pages"][""]["sessions"] = []
        storage.write_text(json.dumps(data))
        self.assertEqual(self.native_request(cwd, "preview", selection=selection, status=409)["code"], "native_selection_changed")
        self.assertEqual(self.turn(sid, "One more note")[-1]["code"], "native_selection_changed")
        trace = (cwd / "native-rpc.log").read_text().splitlines()
        self.assertEqual(trace.count("session/prompt"), 1)
        self.assertNotIn("session/new", trace)
        self.assertNotIn("session/set_model", trace)
        self.assertNotIn("session/set_config_option", trace)

    def test_native_device_catalog_excludes_gui_share_only_sessions(self):
        cwd, data, _ = self.native_fixture()
        native = data["native"]
        request = {"cwd": str(cwd)}
        before = self.bridge.native_workspace_request("agy", "list", request, device=True)
        selection = next(row["selection"] for row in before["sessions"] if row["native_session"] == native)
        ordinary = self.bridge.registry.create("agy", str(cwd), "", "", "", "")
        ordinary.native = native
        self.bridge.registry.restrict_gui_share(ordinary)
        visible = self.bridge.native_workspace_request("agy", "list", request, device=True)
        self.assertNotIn(native, [row["native_session"] for row in visible["sessions"]])
        self.assertIn(native, [row["native_session"] for row in
                              self.bridge.native_workspace_request("agy", "list", request)["sessions"]])
        with self.assertRaises(bridge.SessionOperationError) as denied:
            self.bridge.native_workspace_request("agy", "preview", {**request, "selection": selection}, device=True)
        self.assertEqual((denied.exception.status, denied.exception.code), (404, "session_not_found"))

    def test_native_workspace_refuses_empty_oversized_or_existing_host_history(self):
        cwd, data, _ = self.native_fixture()
        count = self.bridge.registry.count()
        selection = self.native_request(cwd, "list")["sessions"][0]["selection"]
        self.assertEqual(self.native_request(cwd, "preview", selection=selection, status=422)["code"], "native_history_empty")
        for text in ("x" * (1024 * 1024 + 1), "\x01" * 400_000):
            data["events"] = [{"update": {"sessionUpdate": "agent_message_chunk", "content": {"type": "text", "text": text}}}]
            (cwd / "native-catalog.json").write_text(json.dumps(data))
            self.assertEqual(self.native_request(cwd, "preview", selection=selection, status=422)["code"], "native_history_limit")
        self.assertEqual(self.bridge.registry.count(), count)
        old = self.bridge.create_session({"harness": "agy", "cwd": str(cwd), "terminal_sync": True})
        old.native = data["native"]
        self.bridge.registry.save()
        self.assertEqual(self.native_request(cwd, "preview", selection=selection, status=409)["code"], "native_already_bound")
        self.assertIs(old.terminal_sync, True)
        self.assertFalse(old.native_adopted)

    def test_terminal_model_catalog_exits_without_reading_stdin_or_creating_sessions(self):
        endpoint = f"http://127.0.0.1:{self.port}"
        args = ["--list-models", endpoint, "--harness", "pi", "--workdir", self.tmp.name, "--token", self.token]
        initial = self.bridge.registry.count()
        with mock.patch.object(bridge, "backend_models", return_value=[{"id": "notes/sample", "label": "Sample"}]), \
                mock.patch.object(sys, "stdout", new_callable=io.StringIO) as output, \
                mock.patch.object(bridge, "watch_from_terminal") as watch:
            self.assertEqual(bridge.main(args), 0)
            self.assertEqual(output.getvalue(), "notes/sample\n")
            watch.assert_not_called()
        self.assertEqual(self.bridge.registry.count(), initial)

    def test_pi_models_keep_provider_identity_and_only_publish_picker_fields(self):
        with mock.patch.object(bridge.shutil, "which", return_value="/pi"), \
                mock.patch.object(bridge, "StdioRpcConnection") as client:
            rpc = client.return_value
            rpc.read.side_effect = [{"type": "other"}, {
                "id": "models", "type": "response", "command": "get_available_models",
                "success": True, "data": {"models": [
                    {"provider": "first", "id": "same", "name": "One", "headers": {"internal": "example"}},
                    {"provider": "second", "id": "same", "name": "Two"},
                ]},
            }]
            rows = bridge.backend_models("pi", self.tmp.name)
            self.assertEqual(rows, [{"id": "first/same", "label": "One"}, {"id": "second/same", "label": "Two"}])
            client.assert_called_once_with(["/pi", "--mode", "rpc", "--no-session"], self.tmp.name, 12, jsonrpc=False)
            rpc.send.assert_called_once_with({"id": "models", "type": "get_available_models"})
            rpc.close.assert_called_once()

    def test_installed_backends_require_auth_and_only_list_executables(self):
        with mock.patch.object(bridge, "installed_backends") as inventory:
            for auth in ("", "Bearer wrong"):
                with self.assertRaises(urllib.error.HTTPError) as rejected:
                    self.request("GET", "/v1/backends", headers={"Authorization": auth})
                self.assertEqual(rejected.exception.code, 401)
                rejected.exception.close()
            inventory.assert_not_called()

        with tempfile.TemporaryDirectory() as directory, \
                mock.patch.dict(os.environ, {"PATH": directory}), \
                mock.patch.object(bridge.subprocess, "Popen") as launch:
            root = Path(directory)
            suffix = ".exe" if os.name == "nt" else ""
            for name in ("codex", "hermes", "generic", "fake", "unrelated"):
                command = root / (name + suffix)
                command.touch()
                command.chmod(0o755)
            (root / ("pi" + suffix)).mkdir()
            if os.name != "nt":
                (root / "opencode").touch(mode=0o600)
            code, result = self.request("GET", "/v1/backends")
            self.assertEqual(code, 200)
            self.assertEqual(result, {"ok": True, "backends": ["hermes", "codex"]})
            for name in ("hermes", "codex"):
                (root / (name + suffix)).unlink()
            self.assertEqual(self.request("GET", "/v1/backends")[1]["backends"], [])
            launch.assert_not_called()

    @unittest.skipUnless(os.name == "posix", "POSIX CLI status probes")
    def test_backend_discovery_reports_actionable_states_without_private_data(self):
        headers = {"X-Ox-Backend-Diagnostics": "1"}
        with tempfile.TemporaryDirectory() as directory, \
                mock.patch.dict(os.environ, {"PATH": directory}), \
                mock.patch.object(bridge, "desktop_module", return_value=None):
            root = Path(directory)
            calls = root / "calls"
            version = root / "version"
            scripts = {
                "kiro-cli": f"""
if args == ['--version']:
    print(Path({str(version)!r}).read_text())
elif args == ['whoami', '--format', 'json']:
    print('{{"account": null}}')
    sys.exit(1)
else:
    sys.exit(9)
""",
                "codex": """
if args == ['--version']:
    print('codex-cli 1.2.3')
elif args == ['login', 'status']:
    print('Not logged in', file=sys.stderr)
    sys.exit(1)
else:
    sys.exit(9)
""",
                "claude": """
if args == ['--version']:
    print('1.2.3 (Claude Code)')
elif args == ['auth', 'status', '--json']:
    print('{"loggedIn": true, "authMethod": "claude.ai", "email": "fixture@example.invalid"}')
else:
    sys.exit(9)
""",
                "opencode": "print('Cannot read /example/private/config', file=sys.stderr)\nsys.exit(127)\n",
                "pi": "print('Unknown option', file=sys.stderr)\nsys.exit(2)\n",
            }
            for name, script in scripts.items():
                binary = root / name
                binary.write_text(
                    f"#!{sys.executable}\nimport sys\nfrom pathlib import Path\nargs = sys.argv[1:]\n"
                    f"with Path({str(calls)!r}).open('a') as log:\n"
                    f"    log.write(' '.join([{name!r}, *args]) + '\\n')\n" + script,
                    encoding="utf-8")
                binary.chmod(0o700)

            version.write_text("kiro-cli 2.35.9+fixture.build", encoding="utf-8")
            with self.assertRaises(urllib.error.HTTPError) as rejected:
                self.request("GET", "/v1/backends", token="wrong", headers=headers)
            self.assertEqual(rejected.exception.code, 401)
            rejected.exception.close()
            self.assertFalse(calls.exists())
            base = ["claude", "opencode", "pi", "codex"]
            self.assertEqual(self.request("GET", "/v1/backends"), (200, {"ok": True, "backends": base}))
            self.assertEqual(calls.read_text().splitlines(), ["kiro-cli --version"])

            for output, available, kiro_issue in (
                ("kiro-cli 2.35.9+fixture.build", False,
                 {"state": "unsupported_version", "minimumVersion": "2.36.0", "version": "2.35.9"}),
                ("/example/private/kiro-cli 2.35.9", False,
                 {"state": "unsupported_version", "minimumVersion": "2.36.0"}),
                ("kiro-cli v3.8.0", True, {"state": "login_required", "version": "v3.8.0"}),
            ):
                with self.subTest(output=output):
                    version.write_text(output, encoding="utf-8")
                    calls.write_text("", encoding="utf-8")
                    code, result = self.request("GET", "/v1/backends", headers=headers)
                    self.assertEqual((code, result), (200, {
                        "ok": True,
                        "backends": [*base, "kiro"] if available else base,
                        "diagnostics": [
                            {"backend": "opencode", "state": "startup_failed",
                             "reason": "exit", "exitCode": 127},
                            {"backend": "codex", "state": "login_required"},
                            {"backend": "kiro", **kiro_issue},
                        ],
                    }))
                    expected = [f"{name} --version" for name in scripts]
                    expected += ["codex login status", "claude auth status --json"]
                    if available:
                        expected.append("kiro-cli whoami --format json")
                    self.assertCountEqual(calls.read_text().splitlines(), expected)

            (root / "kiro-cli").chmod(0o600)
            calls.write_text("", encoding="utf-8")
            code, result = self.request("GET", "/v1/backends", headers=headers)
            self.assertEqual((code, result["backends"]), (200, base))
            self.assertIn({"backend": "kiro", "state": "startup_failed",
                           "reason": "not_executable"}, result["diagnostics"])
            self.assertNotIn("kiro-cli", calls.read_text(encoding="utf-8"))

    @unittest.skipUnless(os.name == "posix", "POSIX CLI status probes")
    def test_backend_discovery_bounds_concurrent_scans_and_cleans_up_disconnected_probes(self):
        headers = {"X-Ox-Backend-Diagnostics": "1"}
        with tempfile.TemporaryDirectory() as directory, \
                mock.patch.dict(os.environ, {"PATH": directory}), \
                mock.patch.object(bridge, "desktop_module", return_value=None), ExitStack() as stack:
            binary = Path(directory) / "opencode"
            binary.write_text(f"#!{sys.executable}\nimport time\ntime.sleep(60)\n", encoding="utf-8")
            binary.chmod(0o700)
            connections = [stack.enter_context(closing(http.client.HTTPConnection(
                "127.0.0.1", self.port, timeout=5))) for _ in range(2)]
            for conn in connections:
                conn.request("GET", "/v1/backends", headers={**headers, "Authorization": "Bearer " + self.token})

            deadline = time.monotonic() + 3
            while True:
                with self.bridge.children.lock:
                    active = [proc for proc in self.bridge.children.processes if proc.args[0] == str(binary)]
                if len(active) == 2:
                    break
                self.assertLess(time.monotonic(), deadline, "status probes were not registered as host children")
                time.sleep(.02)

            with self.assertRaises(urllib.error.HTTPError) as busy:
                self.request("GET", "/v1/backends", headers=headers)
            with busy.exception as response:
                self.assertEqual((response.code, json.load(response)["code"]), (429, "backend_diagnostics_busy"))
            self.assertEqual(self.request("GET", "/v1/backends"), (200, {"ok": True, "backends": ["opencode"]}))

            for conn in connections:
                conn.close()
            with self.server.requests_changed:
                self.assertTrue(self.server.requests_changed.wait_for(lambda: not self.server.open_requests, timeout=3))
            self.assertTrue(all(proc.returncode is not None for proc in active))

            with mock.patch.object(bridge, "BACKEND_DIAGNOSTICS_TIMEOUT", .2):
                self.assertEqual(self.request("GET", "/v1/backends", headers=headers), (200, {
                    "ok": True, "backends": ["opencode"], "diagnostics": [],
                }))

    def test_health_requires_token(self):
        with self.assertRaises(urllib.error.HTTPError) as ctx:
            self.request("GET", "/v1/health", token="wrong")
        self.assertEqual(ctx.exception.code, 401)
        ctx.exception.close()
        code, obj = self.request("GET", "/v1/health")
        self.assertEqual(code, 200)
        self.assertTrue(obj["ok"])
        self.assertEqual(obj["bridge"], "orionekox-harness-bridge")
        self.assertEqual(obj["version"], bridge.BRIDGE_VERSION)
        self.assertCountEqual(obj["harnesses"], bridge.HARNESSES)
        self.assertTrue(obj["harnesses"]["fake"]["found"])

    def test_health_checks_only_the_requested_backend(self):
        with tempfile.TemporaryDirectory() as directory, mock.patch.dict(os.environ, {"PATH": directory}):
            root = Path(directory)
            calls = root / "calls"
            for name in ("codex", "claude"):
                binary = root / name
                binary.write_text(f"#!{sys.executable}\n"
                                  f"open({str(calls)!r}, 'a').write({name!r} + '\\n')\n"
                                  "import sys\nprint('v1.2.3', file=sys.stderr)\n")
                binary.chmod(0o700)
            _, listing = self.request("GET", "/v1/backends")
            self.assertEqual(set(listing["backends"]), {"codex", "claude"})
            _, general = self.request("GET", "/v1/health")
            self.assertEqual(general["harnesses"]["codex"]["startup"]["state"], "found")
            _, metadata = self.request("GET", "/v1/health", headers={
                "X-Ox-Health-Harness": "codex", "X-Ox-Health-Probe": "capabilities",
            })
            self.assertEqual(metadata["harnesses"]["codex"]["startup"]["state"], "found")
            _, unknown = self.request("GET", "/v1/health", headers={"X-Ox-Health-Harness": "unknown"})
            self.assertEqual(unknown["harnesses"], {})
            self.assertFalse(calls.exists())
            _, health = self.request("GET", "/v1/health", headers={"X-Ox-Health-Harness": "codex"})
            self.assertEqual(set(health["harnesses"]), {"codex"})
            self.assertEqual(health["memory_context"], 1)
            actual = health["harnesses"]["codex"]
            self.assertTrue(actual["found"])
            self.assertEqual((actual["version"], actual["startup"]), ("v1.2.3", {"state": "ready"}))
            self.assertEqual(calls.read_text().splitlines(), ["codex"])

    @unittest.skipUnless(os.name == "posix", "POSIX CLI status probes")
    def test_login_probe_is_selected_explicit_and_returns_only_the_method(self):
        with tempfile.TemporaryDirectory() as directory, mock.patch.dict(os.environ, {"PATH": directory}):
            root = Path(directory)
            calls = root / "calls"
            for name in ("codex", "claude", "agy"):
                binary = root / name
                binary.write_text(
                    f"#!{sys.executable}\nimport json, sys\n"
                    f"with open({str(calls)!r}, 'a') as log: "
                    f"log.write(' '.join([{name!r}, *sys.argv[1:]]) + '\\n')\n"
                    "if sys.argv[1:] == ['--version']: print('v2.0.0')\n"
                    "elif sys.argv[1:] == ['login', 'status']: "
                    "print('API key configured - synthetic-key', file=sys.stderr)\n"
                    "elif sys.argv[1:] == ['auth', 'status', '--json']: "
                    "print(json.dumps({'loggedIn': True, 'authMethod': 'claude.ai', "
                    "'email': 'private@example.invalid'}))\n"
                    "else: raise SystemExit(9)\n")
                binary.chmod(0o700)
            headers = {"X-Ox-Health-Auth": "status"}
            with self.assertRaises(urllib.error.HTTPError) as denied:
                self.request("GET", "/v1/health", token="wrong",
                             headers={**headers, "X-Ox-Health-Harness": "codex"})
            self.assertEqual(denied.exception.code, 401)
            denied.exception.close()
            for extra in ({}, {"X-Ox-Health-Harness": "codex", "X-Ox-Health-Probe": "capabilities"}):
                _, report = self.request("GET", "/v1/health", headers={**headers, **extra})
                self.assertNotIn("authentication", report["harnesses"]["codex"])
            self.assertFalse(calls.exists())
            for name, expected in (("codex", "api_key"), ("claude", "signed_in"), ("agy", "unknown")):
                _, report = self.request("GET", "/v1/health", headers={**headers, "X-Ox-Health-Harness": name})
                self.assertEqual(report["harnesses"][name]["authentication"], expected)
                self.assertNotIn("private@example.invalid", json.dumps(report))
                self.assertNotIn("synthetic-key", json.dumps(report))
            self.assertEqual(calls.read_text().splitlines(), [
                "codex --version", "codex login status", "claude --version", "claude auth status --json",
                "agy --version"])

    def test_login_probe_distinguishes_account_credentials_and_unreadable_status(self):
        for code, message, expected in (
            (0, "Logged in using ChatGPT", "signed_in"),
            (1, "Not logged in", "signed_out"),
            (0, "Logged in using workload identity", "external"),
            (0, "Logged in using personal access token", "token"),
            (1, "Error checking login status: unavailable", "unknown"),
            (0, "Not logged in", "unknown"),
            (0, "help: codex login status", "unknown"),
        ):
            with self.subTest(message=message):
                self.assertEqual(bridge.cli_login_state("codex", code, b"", message.encode()), expected)
        for code, report, expected in (
            (1, {"loggedIn": False, "authMethod": "none"}, "signed_out"),
            (0, {"loggedIn": True, "authMethod": "oauth_token"}, "signed_in"),
            (0, {"loggedIn": True, "authMethod": "api_key_helper"}, "api_key"),
            (0, {"loggedIn": True, "authMethod": "third_party"}, "external"),
            (0, {"loggedIn": True, "authMethod": "other"}, "unknown"),
            (1, {"loggedIn": True, "authMethod": "claude.ai"}, "unknown"),
            (0, {"loggedIn": 1, "authMethod": "claude.ai"}, "unknown"),
            (1, {}, "unknown"),
        ):
            with self.subTest(code=code, report=report):
                self.assertEqual(bridge.cli_login_state("claude", code, json.dumps(report).encode(), b""), expected)
        self.assertEqual(bridge.cli_login_state("claude", 1, b"not JSON", b""), "unknown")

    @unittest.skipUnless(os.name == "posix", "POSIX CLI status probes")
    def test_failed_login_probe_preserves_startup(self):
        with tempfile.TemporaryDirectory() as directory, mock.patch.dict(os.environ, {"PATH": directory}):
            binary = Path(directory) / "codex"
            for attempt in ("print('x' * 17000)", "import time; time.sleep(8)"):
                binary.write_text(f"#!{sys.executable}\nimport sys\n"
                                  "if sys.argv[1:] == ['--version']: print('1.0')\n"
                                  f"else: {attempt}\n")
                binary.chmod(0o700)
                with mock.patch.object(bridge, "CLI_LOGIN_TIMEOUT", .2):
                    result = bridge.harness_status(False, "codex", probe_login=True)["codex"]
                self.assertEqual(result["startup"], {"state": "ready"})
                self.assertEqual(result["authentication"], "unknown")

    @unittest.skipUnless(os.name == "posix", "POSIX executable modes and signals")
    def test_cli_startup_distinguishes_failures_and_optional_version(self):
        with tempfile.TemporaryDirectory() as directory, mock.patch.dict(os.environ, {"PATH": directory}):
            binary = Path(directory) / "opencode"

            def probe(script=None, mode=0o700):
                if script is not None:
                    binary.write_text(script)
                    binary.chmod(mode)
                _, health = self.request("GET", "/v1/health", headers={"X-Ox-Health-Harness": "opencode"})
                return health["harnesses"]["opencode"]

            head = f"#!{sys.executable}\n"
            self.assertEqual(probe()["startup"]["state"], "missing")
            self.assertEqual(probe(head, 0o600)["startup"]["reason"], "not_executable")
            self.assertEqual(probe("#!/missing/cli/interpreter\n")["startup"]["reason"], "cannot_start")
            self.assertEqual(probe(head)["startup"]["state"], "ready")
            unknown = probe(head + "import sys; print('unknown option', file=sys.stderr); sys.exit(2)")
            self.assertEqual((unknown["version"], unknown["startup"]), ("", {"state": "unconfirmed", "exitCode": 2}))
            crashed = probe(head + "print('private startup diagnostic'); raise SystemExit(134)")
            self.assertTrue(crashed["found"])
            self.assertEqual((crashed["version"], crashed["startup"]), ("", {"state": "failed", "reason": "exit", "exitCode": 134}))
            self.assertNotIn("private startup diagnostic", json.dumps(crashed))
            signalled = probe(head + "import os,signal; os.kill(os.getpid(),signal.SIGTERM)")
            self.assertEqual(signalled["startup"], {"state": "failed", "reason": "signal", "signal": signal.SIGTERM})
            with mock.patch.object(bridge, "CLI_STARTUP_TIMEOUT", .2):
                waiting = probe(head + "import time; time.sleep(9)")
            self.assertEqual(waiting["startup"]["reason"], "timeout")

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
        self.assertEqual(done["context"]["prompt_chars"], len("hello"))
        self.assertEqual(done["context"]["context_budget_chars"], 1000)
        self.assertEqual(set(done["turn_metrics"]), {"elapsed_ms"})
        self.assertGreaterEqual(done["turn_metrics"]["elapsed_ms"], 0)
        self.assertNotIn("usage", done)
        self.assertNotIn("prompt_tokens", done["context"])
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
        self.assertEqual(obj["context"]["prompt_chars"], len("hello context"))
        self.assertEqual(obj["context"]["context_budget_chars"], 1000)
        self.assertFalse(obj["context"]["should_compact"])
        self.assertNotIn("usage", obj["context"])

    def test_fake_attachment_is_written(self):
        workspace = Path(self.tmp.name) / "inline-file"
        workspace.mkdir()
        sess = self.create(cwd=str(workspace))
        payload = {"name": "../evil name.txt", "mime": "text/plain",
                   "kind": "file",
                   "base64": "aGVsbG8tYXR0YWNobWVudA=="}
        events = self.turn(sess["session_id"], "with file", [payload])
        joined = " ".join(e.get("text", "") for e in events)
        self.assertIn("attachments=", joined)
        files = list((workspace / ".ox-attachments").iterdir())
        self.assertEqual(len(files), 1)
        self.assertTrue(files[0].is_file())
        self.assertNotIn("evil name", files[0].name)
        self.assertEqual(files[0].read_text(), "hello-attachment")

    def test_old_fake_context_converts_characters_and_compact_remains_available(self):
        sid = self.create()["session_id"]
        saved = self.bridge.registry.get(sid).to_json()
        saved["last_context"] = {"prompt_tokens": 890, "context_budget": 1000,
                                 "usage": {"input_tokens": 890, "output_tokens": 905}, "should_compact": True}
        restored = bridge.Session.from_json(saved)
        self.assertEqual(restored.last_context, {"prompt_chars": 890, "context_budget_chars": 1000,
                                                "should_compact": True})
        events = self.turn(sid, "汉" * 805)
        self.assertTrue(events[-1]["context"]["should_compact"])
        self.assertEqual(events[-1]["context"]["prompt_chars"], 805)
        _, result = self.request("POST", f"/v1/sessions/{sid}/compact", {})
        self.assertTrue(result["ok"])

    def test_claude_result_is_current_turn_including_read_and_write_cache(self):
        events = [
            {"type": "system", "subtype": "init", "session_id": "native"},
            {"type": "result", "subtype": "success", "session_id": "native", "result": "ok",
             "usage": {"input_tokens": 10, "cache_read_input_tokens": 2, "cache_creation_input_tokens": 3,
                       "output_tokens": 7, "cache_creation": {"ephemeral_5m_input_tokens": 3}},
             "modelUsage": {"previous": {"inputTokens": 400}}, "duration_ms": 9000}]
        fixture = "import json\nfor event in " + repr(events + [events[-1]]) + ": print(json.dumps(event))\n"
        with self.executable_fixture("local-claude", fixture):
            sid = self.create(harness="claude")["session_id"]
            done = self.turn(sid, "known")[-1]
        self.assertEqual({"input_tokens": 15, "output_tokens": 7},
                         {k: v for k, v in done["turn_metrics"].items() if k != "elapsed_ms"})
        self.assertNotEqual(done["turn_metrics"]["elapsed_ms"], 9000)

    def test_host_elapsed_uses_monotonic_clock_in_milliseconds(self):
        sid = self.create()["session_id"]
        with mock.patch.object(bridge.time, "monotonic_ns", side_effect=(1_000_000_000, 1_327_999_999)):
            self.assertEqual(self.turn(sid, "timed")[-1]["turn_metrics"], {"elapsed_ms": 327})

    def test_claude_partial_steps_and_child_sessions_do_not_inflate_turn(self):
        usage = {"input_tokens": 8, "cache_read_input_tokens": 2, "cache_creation_input_tokens": 2,
                 "output_tokens": 9}
        start = {"type": "stream_event", "uuid": "start", "event": {"type": "message_start",
                                                                     "message": {"usage": usage}}}
        delta = {"type": "stream_event", "uuid": "delta", "event": {"type": "message_delta",
                                                                     "usage": {"output_tokens": 9}}}
        missing_input = {**start, "uuid": "unmeasured", "event": {"type": "message_start", "message": {}}}
        result = {"type": "result", "session_id": "main", "result": "ok", "usage": usage}
        cases = (
            ([start, start, delta, delta], {"input_tokens": 12, "output_tokens": 9}),
            ([missing_input, delta], {"output_tokens": 9}),
            ([start], {"input_tokens": 12}),
            ([missing_input, start, delta], {}),
            ([start, {**delta, "parent_tool_use_id": "agent-call"}], {}),
            ([{"type": "assistant", "message": {"content": [{"type": "tool_use", "name": "Agent"}]}}], {}),
        )
        for events, expected in cases:
            with self.subTest(events=events):
                stream = [{"type": "system", "subtype": "init", "session_id": "main"}, *events, result,
                          {**result, "session_id": "another", "usage": {"output_tokens": 500}}]
                script = "import json\nfor event in " + repr(stream) + ": print(json.dumps(event))\n"
                with self.executable_fixture("claude-steps", script):
                    sid = self.create(harness="claude")["session_id"]
                    done = self.turn(sid, "receipt")[-1]
                self.assertEqual(done["native_session"], "main")
                self.assertEqual({k: v for k, v in done["turn_metrics"].items() if k != "elapsed_ms"}, expected)

    def test_opencode_steps_handle_duplicates_foreign_sessions_and_partial_receipts(self):
        def step(name, inputs, output, reasoning, read, write, sid="native"):
            return {"type": "step_finish", "sessionID": sid, "part": {"id": name, "sessionID": sid,
                    "tokens": {"input": inputs, "output": output, "reasoning": reasoning,
                               "cache": {"read": read, "write": write}}}}

        one = step("a", 3, 2, 1, 4, 5)
        two = step("b", 6, 7, 2, 0, 1)
        foreign = step("foreign", 100, 100, 100, 100, 100, sid="other")
        cases = (([one, one, foreign, two, two], {"input_tokens": 19, "output_tokens": 12}),
                 ([one, step("b", 2, 4, 3, True, 1)], {"output_tokens": 10}),
                 ([one, {**one, "part": {**one["part"], "id": ""}}], {}),
                 ([one, step("b", 0, 0, 0, 0, 0)], {}),
                 ([one, step("a", 30, 2, 1, 4, 5)], {}),
                 ([one, {"type": "tool_use", "sessionID": "native", "part": {"tool": "task"}}], {}),
                 ([{"type": "step_start", "sessionID": "native", "part": {"id": "a", "messageID": "m"}},
                   {**one, "part": {**one["part"], "messageID": "different"}}], {}),
                 ([{"type": "step_start", "sessionID": "native", "part": {"id": "start-a"}},
                   {"type": "step_start", "sessionID": "native", "part": {"id": "start-b"}}, one], {}))
        for events, expected in cases:
            with self.subTest(events=events):
                fixture = "import json\nfor event in " + repr(events) + ": print(json.dumps(event))\n"
                with self.executable_fixture("local-opencode", fixture):
                    sid = self.create(harness="opencode")["session_id"]
                    done = self.turn(sid, "two steps")[-1]
                self.assertEqual(done["type"], "done")
                metrics = done["turn_metrics"].copy()
                self.assertGreaterEqual(metrics.pop("elapsed_ms"), 0)
                self.assertEqual(metrics, expected)

    def test_codex_thread_snapshots_distinguish_turn_receipts_and_missing_usage(self):
        def receipt(total, last):
            return {"total": dict(zip(("inputTokens", "outputTokens"), total)),
                    "last": dict(zip(("inputTokens", "outputTokens"), last))}
        old = receipt((100, 50), (35, 10))
        step_one = receipt((112, 55), (12, 5))
        step_two = receipt((124, 60), (12, 5))
        meter = bridge.CodexTurnUsage(False)
        meter.restore(old)
        meter.item()
        meter.observe(step_one)
        meter.observe(step_one)
        meter.item()
        meter.observe(step_two)
        self.assertEqual(meter.result(), {"input_tokens": 24, "output_tokens": 10})
        # A new response with no provider usage re-emits the unchanged thread snapshot.
        meter.item()
        meter.observe(step_two)
        self.assertEqual(meter.result(), {})
        for baseline, report in [(None, step_one), (old, step_two), (old, old),
                                 (old, receipt((80, 30), (8, 3)))]:
            meter = bridge.CodexTurnUsage(False)
            if baseline:
                meter.restore(baseline)
            meter.item()
            meter.observe(report)
            self.assertEqual(meter.result(), {})
        meter = bridge.CodexTurnUsage(True)
        meter.item(started=True)
        meter.item(tool_completed=True)
        meter.item(started=True)
        meter.observe(receipt((12, 5), (12, 5)))
        self.assertEqual(meter.result(), {})

    def test_openclaw_uses_current_agent_run_receipt_and_commandcode_uses_print_totals(self):
        for harness, message, expected in (
            ("commandcode", {"type": "result", "subtype": "success", "finalText": "ok",
                             "usage": {"inputTokens": 12, "outputTokens": 7, "cacheReadTokens": 5,
                                       "cacheWriteTokens": 3}}, {"input_tokens": 12, "output_tokens": 7}),
            ("openclaw", {"status": "ok", "result": {"payloads": [{"text": "ok"}], "meta": {"agentMeta": {
                "usage": {"input": 12, "output": 7, "cacheRead": 5, "cacheWrite": 3,
                          "cacheWrite1h": 2, "reasoningTokens": 4},
                "lastCallUsage": {"input": 90, "output": 80}, "contextBudgetStatus": {"promptTokens": 90}
            }}}}, {"input_tokens": 20, "output_tokens": 7}),
            ("openclaw", {"status": "ok", "result": {"payloads": [], "meta": {"agentMeta": {
                "usage": {"usageReport": {"state": "unavailable"}, "input": 3, "output": 8}
            }}}}, {}),
            ("openclaw", {"status": "ok", "result": {"payloads": [], "meta": {"agentMeta": {
                "usage": {"usageReport": {"state": "available"}, "input": 0, "cacheRead": 0,
                          "cacheWrite": 0, "output": 0}
            }}}}, {"input_tokens": 0, "output_tokens": 0}),
        ):
            with self.subTest(harness=harness, expected=expected):
                script = "import json\nprint(json.dumps(" + repr(message) + "))\n"
                with self.executable_fixture(harness+"-receipt", script):
                    sid = self.create(harness=harness)["session_id"]
                    done = self.turn(sid, "receipt")[-1]
                self.assertEqual(done["type"], "done")
                metrics = done["turn_metrics"].copy()
                self.assertGreaterEqual(metrics.pop("elapsed_ms"), 0)
                self.assertEqual(metrics, expected)

    def test_commandcode_omits_partial_run_totals(self):
        start = {"type": "event", "event": {"type": "model_request_start"}}
        end = {"type": "event", "event": {"type": "model_request_end", "usage": {"inputTokens": 5,
                                                                                  "outputTokens": 4}}}
        unknown = {"type": "event", "event": {"type": "model_request_end",
                                             "usage": {"inputTokens": 0, "outputTokens": 0}}}
        result = {"type": "result", "subtype": "success", "finalText": "ok",
                  "usage": {"inputTokens": 5, "outputTokens": 4}}
        for events, expected in (([start, end, end], {"input_tokens": 5, "output_tokens": 4}),
                                 ([start, unknown, start, end], {}), ([start, end, start], {})):
            with self.subTest(events=events):
                script = "import json\nfor item in " + repr([*events, result]) + ": print(json.dumps(item))\n"
                with self.executable_fixture("commandcode-steps", script):
                    sid = self.create(harness="commandcode")["session_id"]
                    metrics = self.turn(sid, "receipt")[-1]["turn_metrics"]
                self.assertEqual({k: v for k, v in metrics.items() if k != "elapsed_ms"}, expected)

    def test_pi_current_invocation_uses_native_steps_and_settled_result(self):
        program = r"""
import json, sys
args = sys.argv[1:]
from pathlib import Path
assert args[:2] == ["--mode", "json"] and args[4:7] == ["--model", "fixture/check", "--append-system-prompt"]
assert Path(args[7]).read_text() == "Keep notes."
assert args[8] == "--" and "Keep notes." not in args
native, prompt = args[3], args[9]
assert args[2] == ("--session-id" if prompt == "first" else "--session")
def send(kind, **data): print(json.dumps(dict(type=kind, **data)), flush=True)
send("session", id="foreign" if prompt == "foreign" else native)
send("agent_start")
if prompt == "retry":
    send("auto_retry_start", attempt=1)
if prompt == "malformed":
    print("not-json", flush=True)
def step(index, reason, *, missing=False, nested=None):
    usage = {"input": 8, "cacheRead": 2, "cacheWrite": 1, "output": 5, "reasoning": 3}
    if missing: usage["cacheRead"] = None
    if index == 1 and prompt in ("missing-input", "missing-output"): usage[prompt[8:]] = 0
    msg = {"role": "assistant", "timestamp": index, "responseId": str(index), "stopReason": reason,
           "content": [{"type": "text", "text": "answer"}], "usage": usage}
    receipt = [{"role": "toolResult", "usage": nested}] if nested is not None else []
    send("turn_start")
    if index == 1:
        send("message_update", assistantMessageEvent={"type": "thinking_start", "contentIndex": 0})
        for delta in ("checking ", "file"):
            send("message_update", assistantMessageEvent={"type": "thinking_delta", "contentIndex": 0,
                "delta": delta, "thinkingSignature": "opaque-marker"})
        send("message_update", assistantMessageEvent={"type": "thinking_delta", "delta": {"data": "opaque-marker"}})
        send("message_update", assistantMessageEvent={"type": "thinking_end", "content": "checking file"})
        send("message_update", assistantMessageEvent={"type": "toolcall_delta", "delta": "opaque-marker"})
    send("message_update", assistantMessageEvent={"type": "text_delta", "delta": "answer"})
    send("message_end", message=msg)
    send("turn_end", message=msg, toolResults=receipt)
    send("turn_end", message=msg, toolResults=receipt)
    return msg
if prompt in ("first", "missing-input", "missing-output"):
    nested = {"input": 1, "cacheRead": 1, "cacheWrite": 0, "output": 2} if prompt == "first" else None
    step(1, "toolUse", nested=nested)
    send("tool_execution_start", toolCallId="read-1", toolName="read", args={"path": "day.txt"})
    send("tool_execution_end", toolCallId="read-1", toolName="read", result={
        "content": [{"type": "text", "text": "Friday"}, {"type": "image", "data": "opaque-marker"}],
        "details": {"artifact": "opaque-marker"}}, isError=False)
last = step(2, "length" if prompt == "limit" else "stop", missing=prompt == "partial")
send("agent_end", messages=[last], willRetry=False)
if prompt == "unterminated":
    print(json.dumps({"type": "agent_settled", "aborted": False}), end="")
elif prompt != "truncated":
    send("agent_settled", aborted=prompt == "aborted")
if prompt == "new-unsettled-step": send("turn_start")
"""
        with self.executable_fixture("local-pi", program):
            sid = self.create(harness="pi", model="fixture/check", system="Keep notes.")["session_id"]
            for prompt, expected in (("first", {"input_tokens": 24, "output_tokens": 12}),
                                     ("--second", {"input_tokens": 11, "output_tokens": 5}),
                                     ("partial", {"output_tokens": 5}), ("retry", {}),
                                     ("missing-input", {"output_tokens": 10}),
                                     ("missing-output", {"input_tokens": 22})):
                events = self.turn(sid, prompt)
                done = events[-1]
                self.assertEqual(done["type"], "done", done)
                self.assertEqual(done["text"], "answer")
                self.assertEqual(done["native_session"], sid)
                metrics = done["turn_metrics"].copy()
                self.assertGreaterEqual(metrics.pop("elapsed_ms"), 0)
                self.assertEqual(metrics, expected)
                if prompt == "first":
                    self.assertEqual([e["text"] for e in events if e["type"] == "thinking"], ["checking ", "file"])
                    self.assertEqual([e["content"] for e in events if e["type"] == "tool_result"], ["Friday"])
                    self.assertNotIn("opaque-marker", json.dumps(events))
                    self.assertEqual([e["id"] for e in events if e["type"] in ("tool_call", "tool_result")],
                                     ["read-1", "read-1"])
            for prompt in ("truncated", "unterminated", "aborted", "limit", "foreign", "malformed", "new-unsettled-step"):
                events = self.turn(sid, prompt)
                self.assertEqual(events[-1]["type"], "error", events[-1])
                self.assertNotIn("done", [e["type"] for e in events])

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


class TailscalePairingTest(unittest.TestCase):
    name = "paper.example.test"
    site = name + ":443"
    port = 8765
    address = bridge.ipaddress.ip_address("127.0.0.1")
    proxy = "http://127.0.0.1:8765"

    def config(self, *, tls_port="443", path="/", proxy=None):
        site = f"{self.name}:{tls_port}"
        return {"TCP": {tls_port: {"HTTPS": True}},
                "Web": {site: {"Handlers": {path: {"Proxy": self.proxy if proxy is None else proxy}}}}}

    def match(self, config):
        return bridge.tailscale_serve_endpoint(self.name, config, self.address, self.port)

    def test_private_https_uses_current_node_port_and_mount(self):
        self.assertEqual(self.match(self.config()), "https://" + self.name)
        config = self.config(tls_port="8443", path="/my ox/工作/", proxy="8765")
        self.assertEqual(self.match({"Foreground": {"lease": config}}),
                         "https://" + self.name + ":8443/my%20ox/%E5%B7%A5%E4%BD%9C")
        self.assertEqual(self.match(self.config(path="/ox:chat")), "https://" + self.name + "/ox:chat")
        for proxy in ("127.0.0.1:8765", "http://127.0.0.1:8765/"):
            self.assertEqual(self.match(self.config(proxy=proxy)), "https://" + self.name)
        config = self.config()
        config["AllowFunnel"] = {self.site: False, self.name + ":8443": True}
        config["Web"][self.site]["Handlers"]["/info"] = {"Text": "another page"}
        self.assertEqual(self.match(config), "https://" + self.name)

    def test_rejects_other_backends_nodes_and_ambiguous_ownership(self):
        for proxy in ("http://127.0.0.2:8765", "http://127.0.0.1:8766",
                      "http://127.0.0.1:8765/prefix", "http://127.0.0.1:8765/?q=1",
                      "https://127.0.0.1:8765", "http://127.0.0.1:8765@elsewhere.test",
                      "unix:/example/socket"):
            with self.subTest(proxy=proxy), self.assertRaisesRegex(ValueError, "未找到"):
                self.match(self.config(proxy=proxy))
        config = self.config()
        config["Web"]["other.example.test:443"] = config["Web"].pop(self.site)
        for invalid in (None, config, {"Services": {"svc:example": self.config()}}):
            with self.assertRaisesRegex(ValueError, "未找到"):
                self.match(invalid)
        for handler in ({"HTTP": True}, {"TCPForward": "127.0.0.1:8765"},
                        {"HTTPS": True, "TCPForward": "127.0.0.1:8765"}):
            config = self.config()
            config["TCP"]["443"] = handler
            with self.assertRaisesRegex(ValueError, "未找到"):
                self.match(config)
        config = self.config()
        config["Web"][self.site]["Handlers"]["/second"] = {"Proxy": self.proxy}
        with self.assertRaisesRegex(ValueError, "多个"):
            self.match(config)
        for field in ("Redirect", "Text", "Path"):
            config = self.config()
            config["Web"][self.site]["Handlers"]["/"][field] = "example"
            with self.assertRaisesRegex(ValueError, "未找到"):
                self.match(config)

    def test_applies_foreground_precedence_and_funnel_across_layers(self):
        for foreground in (False, True):
            config = self.config()
            layer = config.setdefault("Foreground", {}).setdefault("lease", {}) if foreground else config
            layer["AllowFunnel"] = {self.site: True}
            with self.assertRaisesRegex(ValueError, "Funnel"):
                self.match(config)
        config = {"AllowFunnel": {self.site: True}, "Foreground": {"lease": self.config()}}
        with self.assertRaisesRegex(ValueError, "Funnel"):
            self.match(config)
        config["AllowFunnel"] = {self.name.upper() + ".:443": True}
        with self.assertRaisesRegex(ValueError, "Funnel"):
            self.match(config)
        for override in ({"TCP": {"443": {"HTTP": True}}},
                         {"Web": {self.site: {"Handlers": {"/": {"Path": "/example"}}}}}):
            config = self.config()
            config["Foreground"] = {"lease": override}
            with self.assertRaisesRegex(ValueError, "未找到"):
                self.match(config)
            config["Foreground"]["second"] = self.config()
            with self.assertRaisesRegex(ValueError, "未找到"):
                self.match(config)

    def test_specific_api_handlers_hide_the_credentialed_route(self):
        for mount, conflict in (("/", "/v1/health"), ("/", "/v1/"),
                                ("/ox/", "/ox/v1/sessions"), ("/ox", "/ox/")):
            config = self.config(path=mount)
            config["Web"][self.site]["Handlers"][conflict] = {"Redirect": "https://elsewhere.test/"}
            with self.subTest(conflict=conflict), self.assertRaisesRegex(ValueError, "未找到"):
                self.match(config)

    def test_localhost_alias_only_when_it_points_unambiguously_to_the_host(self):
        ipv4 = (socket.AF_INET, socket.SOCK_STREAM, 6, "", ("127.0.0.1", 8765))
        ipv6 = (socket.AF_INET6, socket.SOCK_STREAM, 6, "", ("::1", 8765, 0, 0))
        remote = (socket.AF_INET, socket.SOCK_STREAM, 6, "", ("192.0.2.1", 8765))
        config = self.config(proxy="http://localhost:8765")
        with (mock.patch.object(socket, "getaddrinfo", return_value=[ipv4, ipv6]),
              mock.patch.object(socket, "create_connection", side_effect=ConnectionRefusedError)):
            self.assertEqual(self.match(config), "https://" + self.name)
        with (mock.patch.object(socket, "getaddrinfo", return_value=[ipv4, ipv6]),
              mock.patch.object(socket, "create_connection"),
              self.assertRaisesRegex(ValueError, "未找到")):
            self.match(config)
        with (mock.patch.object(socket, "getaddrinfo", return_value=[ipv4, remote]),
              mock.patch.object(socket, "create_connection") as connect,
              self.assertRaisesRegex(ValueError, "未找到")):
            self.match(config)
        connect.assert_not_called()

    def test_local_probe_sends_no_credentials_and_does_not_follow_redirects(self):
        requests = []

        class OtherServer(bridge.BaseHTTPRequestHandler):
            def do_GET(self):
                requests.append((self.path, self.headers.get("Authorization")))
                self.send_response(302)
                self.send_header("Location", "/unexpected")
                self.end_headers()

            def log_message(self, *_):
                pass

        with bridge.ThreadingHTTPServer(("127.0.0.1", 0), OtherServer) as server:
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            port = server.server_port
            state = {"BackendState": "Running", "Self": {"DNSName": self.name + "."}}
            try:
                with mock.patch.object(shutil, "which", return_value="fixture"), mock.patch.object(
                        bridge, "tailscale_status_json", side_effect=[(0, state), (0, self.config(proxy=str(port)))]):
                    with self.assertRaisesRegex(ValueError, "鉴权响应"):
                        bridge.tailscale_pairing_address("127.0.0.1", port)
            finally:
                server.shutdown()
                thread.join()
        self.assertEqual(requests, [("/v1/health", None)])

    def test_missing_client_and_malformed_serve_state_withhold_address(self):
        with mock.patch.object(shutil, "which", return_value=None), self.assertRaisesRegex(ValueError, "tailscale"):
            bridge.tailscale_pairing_address("127.0.0.1", self.port)
        for config in ({"Foreground": {"lease": None}}, {"AllowFunnel": []}):
            with self.assertRaisesRegex(ValueError, "格式"):
                self.match(config)
        for name in ("", "example.test@another.test", "127.0.0.1", "../example.test"):
            with self.assertRaisesRegex(ValueError, "DNS"):
                bridge.tailscale_node({"BackendState": "Running", "Self": {"DNSName": name}}, 0)

    def test_cli_from_running_host_outputs_address_or_explicit_existing_code(self):
        with tempfile.TemporaryDirectory() as tmp, ExitStack() as cleanup:
            directory = Path(tmp)
            program = directory / "status_fixture.py"
            program.write_text(
                "import json, os, sys\nfrom pathlib import Path\n"
                "assert 'OX_BRIDGE_TOKEN' not in os.environ\n"
                "root = Path(__file__).parent\n"
                "cmd = ' '.join(sys.argv[1:])\n"
                "with (root / 'calls').open('a') as f: print(cmd, file=f)\n"
                "print('fixture-private-diagnostic', file=sys.stderr)\n"
                "if cmd == 'status --json --peers=false': name = 'node'\n"
                "elif cmd == 'serve status --json': name = 'serve'\n"
                "else: sys.exit(9)\n"
                "print((root / name).read_text())\n", encoding="utf-8")
            if os.name == "nt":
                (directory / "tailscale.cmd").write_text(f'@"{sys.executable}" "%~dp0status_fixture.py" %*\n')
            else:
                cli = directory / "tailscale"
                cli.write_text(f"#!{sys.executable}\n" + program.read_text())
                cli.chmod(0o700)
            token = "fixture-pairing-token"
            token_file = directory / "token"
            command = [sys.executable, str(ROOT / "ox-harness-bridge.py")]
            env = {**os.environ, "HOME": tmp, "USERPROFILE": tmp, "PATH": tmp, "OX_BRIDGE_TOKEN": ""}
            host = cleanup.enter_context(subprocess.Popen(
                command + ["--port", "0", "--workdir", tmp, "--state-dir", str(directory / "state"),
                           "--token", token, "--announce-stdio", "--stop-on-stdin-eof"],
                env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True))
            cleanup.callback(host.kill)
            port = json.loads(host.stdout.readline())["port"]
            node = {"BackendState": "Running", "Self": {"DNSName": self.name + ".", "Online": True}}
            (directory / "node").write_text(json.dumps(node))
            (directory / "serve").write_text(json.dumps(self.config(proxy=f"http://127.0.0.1:{port}")))
            calls = directory / "calls"
            reads = ["status --json --peers=false", "serve status --json"]

            def run(*args, **overrides):
                result = subprocess.run(command + ["--port", str(port), "--token-file", str(token_file), *args],
                                        env={**env, **overrides}, capture_output=True, text=True, timeout=15)
                self.assertNotIn(token, result.stderr)
                self.assertNotIn(self.name, result.stderr)
                self.assertNotIn("fixture-private-diagnostic", result.stderr)
                return result

            result = run("--tailscale-address", OX_BRIDGE_TOKEN=token)
            self.assertEqual((result.returncode, result.stdout.splitlines()), (0, ["https://" + self.name]))
            self.assertEqual(calls.read_text().splitlines(), reads)
            missing = run("--connection-code", "tailscale")
            self.assertEqual((missing.returncode, missing.stdout), (2, ""))
            self.assertFalse(token_file.exists())
            token_file.write_text(token)
            paired = run("--connection-code", "tailscale")
            self.assertEqual(paired.returncode, 0, paired.stderr)
            self.assertTrue(paired.stdout.startswith("oxh1:"))
            encoded = paired.stdout.strip()[5:]
            self.assertEqual(json.loads(base64.urlsafe_b64decode(encoded + "=" * (-len(encoded) % 4))),
                             {"endpoint": "https://" + self.name, "token": token})
            self.assertEqual(calls.read_text().splitlines(), reads * 3)
            for data, message in (({"BackendState": "NeedsLogin"}, "登录"),
                                  ({"BackendState": "Stopped"}, "尚未连接"),
                                  ({**node, "Self": {"Online": False}}, "未在线")):
                (directory / "node").write_text(json.dumps(data))
                result = run("--connection-code", "tailscale")
                self.assertEqual((result.returncode, result.stdout), (2, ""))
                self.assertIn(message, result.stderr)
            self.assertEqual(calls.read_text().splitlines(), reads * 3 + [reads[0]] * 3)
            (directory / "node").write_text(json.dumps(node))
            (directory / "serve").write_text("null")
            for args, message in ((["--connection-code", "tailscale"], "私有 HTTPS"),
                                  (["--tailscale-address", "--host", "0.0.0.0"], "回环"),
                                  (["--tailscale-address", "--print-token"], "--print-token")):
                result = run(*args)
                self.assertEqual((result.returncode, result.stdout), (2, ""))
                self.assertIn(message, result.stderr)
            host.stdin.close()
            self.assertEqual(host.wait(timeout=8), 0)
            (directory / "serve").write_text(json.dumps(self.config(proxy=str(port))))
            stopped = run("--connection-code", "tailscale")
            self.assertEqual((stopped.returncode, stopped.stdout), (2, ""))
            self.assertIn("Ox Host", stopped.stderr)


class LanDiscoveryTest(unittest.TestCase):
    def test_default_and_interface_selection(self):
        default = bridge.parse_args([])
        self.assertFalse(default.advertise_lan)
        self.assertEqual(default.host, "127.0.0.1")
        with mock.patch("sys.stderr"):
            for host in ("0.0.0.0", "127.0.0.2", "224.0.0.251", "255.255.255.255",
                         "localhost", "::", "::1", "fe80::1"):
                with self.subTest(host=host), self.assertRaises(SystemExit):
                    bridge.parse_args(["--advertise-lan", "--host", host])
        selected = bridge.parse_args(["--advertise-lan", "--host", "192.0.2.41"])
        self.assertTrue(selected.advertise_lan)

    def test_advertisement_requires_optional_dependency(self):
        with mock.patch.dict(sys.modules, {"zeroconf": None}):
            with self.assertRaisesRegex(RuntimeError, "pip install zeroconf"):
                with bridge.advertise_lan("192.0.2.41", 8765):
                    self.fail("registered without zeroconf")

    @unittest.skipUnless(sys.platform == "linux" and shutil.which("unshare") and shutil.which("ip")
                         and importlib.util.find_spec("zeroconf"), "requires zeroconf and Linux network namespaces")
    def test_discovery_and_withdrawal_in_private_network(self):
        probe = subprocess.run(["unshare", "-Urn", "true"], capture_output=True)
        if probe.returncode:
            self.skipTest("unprivileged network namespaces unavailable")
        subprocess.run([
            "unshare", "-Urn", sys.executable, "-c",
            "from test_ox_harness_bridge import LanDiscoveryTest; "
            "LanDiscoveryTest().check_isolated_network()",
        ], cwd=ROOT, check=True, timeout=35)

    def check_isolated_network(self):
        from zeroconf import IPVersion, ServiceBrowser, ServiceStateChange, Zeroconf

        self.assertEqual({name for _, name in socket.if_nameindex()}, {"lo"})
        address = "192.0.2.41"
        for args in (["link", "set", "lo", "up"], ["link", "add", "ox-test", "type", "dummy"],
                     ["addr", "add", address + "/24", "dev", "ox-test"]):
            subprocess.run(["ip", *args], check=True)
        added = queue.Queue()
        removed = queue.Queue()

        def observe(zeroconf, service_type, name, state_change):
            if state_change is ServiceStateChange.Added:
                added.put(name)
            elif state_change is ServiceStateChange.Removed:
                removed.put(name)

        with ExitStack() as resources:
            directory = resources.enter_context(tempfile.TemporaryDirectory())
            token_file = Path(directory, "token")
            command = [
                sys.executable, str(ROOT / "ox-harness-bridge.py"), "--advertise-lan",
                "--host", address, "--port", "0", "--announce-stdio", "--enable-fake",
                "--token", " ",
                "--token-file", str(token_file), "--state-dir", directory + "/state",
                "--workdir", directory, "--allow-root", directory,
            ]
            env = {**os.environ, "OX_BRIDGE_TOKEN": ""}
            offline = subprocess.run(command, capture_output=True, env=env, timeout=5)
            self.assertEqual(offline.returncode, 2)
            self.assertEqual(offline.stdout, b"")
            self.assertIn(b"DNS-SD registration", offline.stderr)
            subprocess.run(["ip", "link", "set", "ox-test", "up"], check=True)
            resolver = resources.enter_context(Zeroconf(interfaces=[address], ip_version=IPVersion.V4Only))
            watcher = ServiceBrowser(resolver, "_ox-harness._tcp.local.", handlers=[observe])
            resources.callback(watcher.cancel)

            def launch():
                process = resources.enter_context(subprocess.Popen(
                    [*command, "--stop-on-stdin-eof"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, env=env,
                ))
                resources.callback(process.kill)
                self.assertTrue(select.select([process.stdout], [], [], 10)[0])
                port = json.loads(process.stdout.readline())["port"]
                service_type = "_ox-harness._tcp.local."
                name = added.get(timeout=5)
                self.assertEqual(name, f"Ox Host 192-0-2-41-{port}.{service_type}")
                info = resolver.get_service_info(service_type, name, timeout=3000)
                self.assertIsNotNone(info)
                self.assertEqual(info.parsed_addresses(), [address])
                self.assertEqual(info.port, port)
                self.assertEqual(info.properties, {})
                self.assertEqual(info.server, f"ox-harness-192-0-2-41-{port}.local.")
                return process, info

            first, first_info = launch()
            second, info = launch()
            self.assertNotEqual(first_info.name, info.name)
            duplicate = subprocess.run(command + ["--port", str(first_info.port)],
                                       capture_output=True, env=env, timeout=5)
            self.assertEqual(duplicate.returncode, 2)
            self.assertEqual(duplicate.stdout, b"")
            self.assertIn(f"cannot listen on {address}:{first_info.port}".encode(), duplicate.stderr)
            first.terminate()
            self.assertEqual(first.wait(timeout=5), 0)
            self.assertEqual(removed.get(timeout=5), first_info.name)
            opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
            health = f"http://{info.parsed_addresses()[0]}:{info.port}/v1/health"
            with self.assertRaises(urllib.error.HTTPError) as denied:
                opener.open(health, timeout=3)
            self.assertEqual(denied.exception.code, 401)
            denied.exception.close()
            req = urllib.request.Request(health, headers={
                "Authorization": "Bearer " + token_file.read_text().strip(),
                "X-Ox-Health-Harness": "fake",
            })
            with opener.open(req, timeout=3) as response:
                self.assertTrue(json.load(response)["harnesses"]["fake"]["found"])
            second.send_signal(signal.SIGINT)
            self.assertEqual(second.wait(timeout=5), 0)
            self.assertEqual(removed.get(timeout=5), info.name)


class ContainerBridgeLeaseTest(unittest.TestCase):
    @unittest.skipUnless(sys.platform.startswith("linux"), "requires Linux process groups")
    def test_eof_reaps_turn_approval_and_catalog_groups_only(self):
        with tempfile.TemporaryDirectory() as tmp, ExitStack() as live:
            root = Path(tmp)
            command = [sys.executable, str(ROOT / "ox-harness-bridge.py"), "--port", "0",
                       "--announce-stdio", "--stop-on-stdin-eof", "--state-dir", str(root / "state"),
                       "--workdir", tmp, "--allow-root", tmp, "--token", "fixture-owner"]
            fixture = """
import os, signal, subprocess, sys, time
from pathlib import Path
if "--version" in sys.argv:
    print("1.0")
    sys.exit()
name = Path(sys.argv[0]).name
if "external" in sys.argv:
    name = "external"
if name != "external":
    child = subprocess.Popen([sys.executable, "-c",
        "import signal,sys,time; signal.signal(signal.SIGTERM, signal.SIG_IGN); "
        "open(sys.argv[1], 'w').write(str(__import__('os').getpid())); time.sleep(30)",
        str(Path.cwd() / (name + ".child"))], stdin=subprocess.DEVNULL,
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
Path(name + ".pid").write_text(str(os.getpid()))
if name != "agy":
    time.sleep(30)
    sys.exit()
"""
            for name in ("claude", "pi", "agy"):
                cli = root / name
                cli.write_text(f"#!{sys.executable}\n" + fixture + ACP_FIXTURE)
                cli.chmod(0o700)
            def clear_fixtures():
                for file in [*root.glob("*.pid"), *root.glob("*.child")]:
                    pid = int(file.read_text())
                    try:
                        if os.readlink(f"/proc/{pid}/cwd") == str(root):
                            os.kill(pid, signal.SIGKILL)
                    except FileNotFoundError:
                        pass
            live.callback(clear_fixtures)
            env = {**os.environ, "HOME": tmp, "PATH": tmp, "OX_BRIDGE_TOKEN": ""}
            external = live.enter_context(subprocess.Popen([str(root / "pi"), "external"], cwd=tmp, env=env))
            live.callback(external.kill)
            host = live.enter_context(subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                                       stderr=subprocess.DEVNULL, env=env))
            live.callback(host.kill)
            self.assertTrue(select.select([host.stdout], [], [], 5)[0])
            port = json.loads(host.stdout.readline())["port"]
            def post(path, body):
                conn = live.enter_context(closing(http.client.HTTPConnection("127.0.0.1", port, timeout=5)))
                conn.request("POST", path, json.dumps(body), {"Authorization": "Bearer fixture-owner",
                             "Content-Type": "application/json"})
                return conn
            for harness in ("agy", "pi"):
                with post("/v1/sessions", {"harness": harness, "model": "fixture-model"}).getresponse() as response:
                    sid = json.load(response)["session"]["session_id"]
                conn = post(f"/v1/sessions/{sid}/turns", {"text": "approve fixture", "resume_event_stream": True,
                            "interactive_permissions": harness == "agy"})
                response = live.enter_context(conn.getresponse())
                self.assertEqual(response.status, 200)
                if harness == "agy":
                    self.assertTrue(any(json.loads(line)["type"] == "permission_request"
                                        for line in response if line.strip()))
            post("/v1/backends/claude/models", {"cwd": tmp})
            deadline = time.monotonic() + 5
            while len(list(root.glob("*.child"))) != 3 and time.monotonic() < deadline:
                time.sleep(.03)
            self.assertEqual(len(list(root.glob("*.child"))), 3)
            host.stdin.close()
            self.assertEqual(host.wait(timeout=4), 0)
            def running(file):
                try:
                    return Path("/proc", file.read_text(), "stat").read_text().rsplit(")", 1)[1].split()[0] != "Z"
                except FileNotFoundError:
                    return False
            files = [root / f"{name}.{kind}" for name in ("agy", "pi", "claude") for kind in ("pid", "child")]
            deadline = time.monotonic() + .5
            while any(running(f) for f in files) and time.monotonic() < deadline:
                time.sleep(.03)
            self.assertEqual([f.name for f in files if running(f)], [])
            self.assertIsNone(external.poll())

    @unittest.skipUnless(os.name == "posix", "requires POSIX locking")
    def test_exclusive_host_state_precedes_token_and_allows_restart(self):
        with tempfile.TemporaryDirectory() as tmp, ExitStack() as cleanup:
            directory = Path(tmp)
            tokenfile = directory / "token"
            command = [sys.executable, str(ROOT / "ox-harness-bridge.py"), "--workdir", tmp,
                       "--state-dir", str(directory / "data"), "--port", "0", "--announce-stdio",
                       "--stop-on-stdin-eof", "--exclusive-state", "--enable-fake"]
            env = {**os.environ, "HOME": tmp, "OX_BRIDGE_TOKEN": ""}
            for index in range(2):
                host = cleanup.enter_context(subprocess.Popen(command + ["--token-file", str(tokenfile)],
                    stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, env=env))
                cleanup.callback(host.kill)
                self.assertTrue(select.select([host.stdout], [], [], 4)[0])
                self.assertGreater(json.loads(host.stdout.readline())["port"], 0)
                if index == 0:
                    first = tokenfile.read_bytes()
                    other = directory / "second-token"
                    result = subprocess.run(command + ["--token-file", str(other)], input=b"",
                                            capture_output=True, env=env, timeout=3)
                    self.assertEqual(result.returncode, 2)
                    self.assertIn(b"already in use", result.stderr)
                    self.assertFalse(result.stdout)
                    self.assertFalse(other.exists())
                    host.terminate()
                else:
                    self.assertEqual(tokenfile.read_bytes(), first)
                    host.stdin.close()
                self.assertEqual(host.wait(timeout=4), 0)

    @unittest.skipUnless(os.name == "posix", "requires POSIX locking")
    def test_missing_managed_workspace_stays_removed(self):
        with tempfile.TemporaryDirectory() as tmp:
            workspace = Path(tmp, "removed project")
            token = Path(tmp, "token")
            result = subprocess.run(
                [sys.executable, str(ROOT / "ox-harness-bridge.py"), "--exclusive-state",
                 "--stop-on-stdin-eof", "--announce-stdio", "--port", "0",
                 "--workdir", str(workspace), "--state-dir", str(workspace / "state"),
                 "--token-file", str(token)],
                env={**os.environ, "HOME": tmp, "OX_BRIDGE_TOKEN": ""}, input=b"",
                capture_output=True, timeout=4)
            self.assertEqual(result.returncode, 2)
            self.assertIn(b"working directory", result.stderr)
            self.assertFalse(workspace.exists())
            self.assertFalse(token.exists())
            self.assertFalse(result.stdout)

    def test_closing_launcher_pipe_stops_bridge_and_restart_keeps_session(self):
        with tempfile.TemporaryDirectory(prefix="ox host 工作区 ") as temp:
            command = [
                sys.executable, str(ROOT / "ox-harness-bridge.py"),
                "--host", "127.0.0.1", "--port", "0", "--announce-stdio",
                "--stop-on-stdin-eof", "--enable-fake",
                "--workdir", temp, "--allow-root", temp,
                "--state-dir", temp + "/state", "--token-file", temp + "/token",
            ]

            def request(port, token, path, body=None):
                payload = json.dumps(body).encode() if body is not None else None
                req = urllib.request.Request(
                    f"http://127.0.0.1:{port}{path}", data=payload,
                    headers={"Authorization": "Bearer " + token,
                             "Content-Type": "application/json"},
                )
                with urllib.request.urlopen(req, timeout=3) as response:
                    return response.read()

            for launch in range(2):
                with subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                      stderr=subprocess.DEVNULL,
                                      env={**os.environ, "OX_BRIDGE_TOKEN": ""}) as process:
                    try:
                        announced = queue.Queue(1)
                        threading.Thread(target=lambda: announced.put(process.stdout.readline()),
                                         daemon=True).start()
                        port = json.loads(announced.get(timeout=5))["port"]
                        token = Path(temp, "token").read_text().strip()
                        if launch == 0:
                            first_token = token
                            body = json.loads(request(port, token, "/v1/sessions", {"harness": "fake"}))
                            sid = body["session"]["session_id"]
                        else:
                            self.assertEqual(token, first_token)
                            body = json.loads(request(port, token, f"/v1/sessions/{sid}"))
                            self.assertEqual(body["session"]["turn_count"], 1)
                        rows = request(port, token, f"/v1/sessions/{sid}/turns", {"text": "hello"})
                        self.assertEqual(json.loads(rows.splitlines()[-1])["type"], "done")
                        process.stdin.close()
                        self.assertEqual(process.wait(timeout=3), 0)
                    finally:
                        if process.poll() is None:
                            process.kill()


class PortableCliProcessTest(unittest.TestCase):
    def test_dsh_npm_resolution_checks_the_published_node_entry(self):
        with tempfile.TemporaryDirectory() as temp:
            prefix = Path(temp).resolve()
            shim = prefix / "dsh.cmd"
            shim.write_text("@exit /b 27\n", encoding="utf-8")
            package = prefix / "node_modules" / "@deepseek-ai" / "dsh"
            entry = package / "lib" / "bin.js"
            entry.parent.mkdir(parents=True)
            entry.touch()
            node = prefix / "node.exe"
            node.touch()
            node.chmod(0o700)
            manifest = package / "package.json"
            with mock.patch.object(os, "get_exec_path", return_value=[str(prefix)]):
                manifest.write_text(json.dumps({"name": "@deepseek-ai/dsh", "bin": {"dsh": "lib/bin.js"}}))
                self.assertEqual(bridge.windows_npm_command("dsh", None), [str(node), str(entry)])
                manifest.write_text(json.dumps({"name": "@deepseek-ai/dsh", "bin": {"dsh": "../../other.js"}}))
                self.assertIsNone(bridge.windows_npm_command("dsh", None))

    def test_stdio_rpc_transfers_utf8_beyond_pipe_capacity(self):
        script = """
import json, sys
request = json.loads(sys.stdin.buffer.readline())
reply = json.dumps(request, ensure_ascii=False).encode('utf-8')
sys.stdout.buffer.write(reply + b'\\n')
sys.stdout.buffer.flush()
"""
        with tempfile.TemporaryDirectory(prefix="ox cli 工作区 ") as cwd:
            payload = {"message": '内容 " \\ %PATH% & ' * 8000}
            with closing(bridge.StdioRpcConnection(
                    [sys.executable, "-c", script], cwd, 8, jsonrpc=False)) as rpc:
                rpc.send(payload)
                self.assertEqual(rpc.read(), payload)
                with self.assertRaises(EOFError):
                    rpc.read()

    def test_stdio_rpc_times_out_when_the_cli_does_not_read_stdin(self):
        with tempfile.TemporaryDirectory() as cwd:
            command = [sys.executable, "-c", "import time; time.sleep(30)"]
            with closing(bridge.StdioRpcConnection(command, cwd, 1, jsonrpc=False)) as rpc:
                with self.assertRaisesRegex(TimeoutError, "write timed out"):
                    rpc.send({"message": "x" * 250000})
            self.assertIsNotNone(rpc.proc.poll())

    def test_streamed_process_drains_stderr_and_preserves_exit_code(self):
        script = """
import sys
sys.stderr.buffer.write(b'e' * 132000)
sys.stderr.buffer.flush()
sys.stdout.buffer.write(b'answer')
sys.stdout.buffer.flush()
sys.exit(7)
"""
        process = bridge.cli_popen([sys.executable, "-c", script], stdin=subprocess.DEVNULL,
                                   stdout=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=True)
        output = {True: bytearray(), False: bytearray()}
        try:
            for stdout, chunk in bridge.process_output(process, 8, None):
                output[stdout].extend(chunk)
        finally:
            bridge.close_cli_process(process)
        self.assertEqual((output[True], output[False], process.returncode), (b"answer", b"e" * 132000, 7))


@unittest.skipUnless(os.name == "nt", "requires Windows process jobs and executable paths")
class WindowsCliProcessTest(unittest.TestCase):
    def test_windows_cli_lookup_accepts_exe_in_quoted_path_with_spaces(self):
        with tempfile.TemporaryDirectory() as temp:
            first = Path(temp, "command shims")
            second = Path(temp, "原生 CLI")
            first.mkdir()
            second.mkdir()
            shim = first / "codex.cmd"
            binary = second / "codex.exe"
            shim.touch()
            binary.touch()
            with mock.patch.object(os, "get_exec_path", return_value=[str(first), f'"{second}"']):
                self.assertEqual(bridge.find_cli("codex"), str(binary))
                self.assertIsNone(bridge.find_cli(str(shim)))
                binary.unlink()
                self.assertNotIn("codex", bridge.installed_backends())

    def test_windows_npm_pi_uses_the_published_entry_without_running_batch(self):
        with tempfile.TemporaryDirectory() as temp:
            prefix = Path(temp, "npm 全局")
            node_dir = Path(temp, "Node runtime")
            node = node_dir / "node.exe"
            package_name = "@earendil-works/pi-coding-agent"
            package = prefix / "node_modules" / package_name
            entry = package / "dist" / "bundle" / "cli.js"
            manifest = package / "package.json"
            entry.parent.mkdir(parents=True)
            node_dir.mkdir()
            node.touch()
            entry.touch()
            shim = prefix / "pi.cmd"
            shim.write_text("@exit /b 27\n", encoding="utf-8")
            with mock.patch.object(os, "get_exec_path", return_value=[str(node_dir), f'"{prefix}"']), \
                    mock.patch.object(bridge.subprocess, "Popen") as launch:
                for name, target in (("other", "dist/bundle/cli.js"), (package_name, "../../outside.js"),
                                     (package_name, "dist/bundle/cli.cmd")):
                    with self.subTest(name=name, target=target):
                        manifest.write_text(json.dumps({"name": name, "bin": {"pi": target}}), encoding="utf-8")
                        self.assertNotIn("pi", bridge.installed_backends())
                manifest.write_text(json.dumps({"name": package_name, "bin": {"pi": "dist/bundle/cli.js"}}),
                                    encoding="utf-8")
                self.assertEqual(bridge.find_cli_command("pi"), [str(node), str(entry.resolve())])
                self.assertIn("pi", bridge.installed_backends())
                self.assertIsNone(bridge.find_cli_command(str(shim)))
                local_node = prefix / "node.exe"
                local_node.touch()
                self.assertEqual(bridge.find_cli_command("pi"), [str(local_node), str(entry.resolve())])
                native_pi = node_dir / "pi.exe"
                native_pi.touch()
                self.assertEqual(bridge.find_cli_command("pi"), [str(native_pi)])
                native_pi.unlink()
                local_node.unlink()
                node.rename(node.with_suffix(".cmd"))
                self.assertNotIn("pi", bridge.installed_backends())
            launch.assert_not_called()

    def test_stop_reaps_job_descendant_after_cli_exit_and_leaves_other_process_running(self):
        import _winapi

        descendant_script = "import os, sys, time; from pathlib import Path; " \
            "Path(sys.argv[1]).write_text(str(os.getpid())); time.sleep(30)"
        cli_script = """
import subprocess, sys
subprocess.Popen([sys.executable, '-c', sys.argv[1], sys.argv[2]],
                 stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
"""
        with tempfile.TemporaryDirectory() as cwd, ExitStack() as cleanup:
            marker = Path(cwd, "descendant.pid")
            external = cleanup.enter_context(subprocess.Popen(
                [sys.executable, "-c", "import time; time.sleep(30)"], stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL))
            cleanup.callback(external.kill)
            host = bridge.HostChildren()
            cleanup.callback(host.stop)
            cli = host.spawn([sys.executable, "-c", cli_script, descendant_script, str(marker)],
                             cwd=cwd, stdin=subprocess.DEVNULL,
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            self.assertEqual(cli.wait(timeout=5), 0)
            deadline = time.monotonic() + 4
            while not (marker.exists() and marker.stat().st_size) and time.monotonic() < deadline:
                time.sleep(0.02)
            handle = _winapi.OpenProcess(_winapi.SYNCHRONIZE, False, int(marker.read_text()))
            cleanup.callback(_winapi.CloseHandle, handle)
            self.assertEqual(_winapi.WaitForSingleObject(handle, 0), _winapi.WAIT_TIMEOUT)
            host.stop()
            self.assertEqual(_winapi.WaitForSingleObject(handle, 3000), _winapi.WAIT_OBJECT_0)
            self.assertIsNone(external.poll())


class ParserTest(unittest.TestCase):
    def test_connection_code_cli_uses_existing_token_and_validates_endpoint(self):
        with tempfile.TemporaryDirectory() as directory:
            token_file = Path(directory, "token")
            token_file.write_text("fixture-connection-token\n")
            command = [sys.executable, str(ROOT / "ox-harness-bridge.py"),
                       "--token-file", str(token_file), "--connection-code"]
            environment = {**os.environ, "OX_BRIDGE_TOKEN": ""}
            endpoint = "https://desktop.example.com/ox"
            code = subprocess.check_output(command + [endpoint], env=environment, text=True).strip()
            self.assertTrue(code.startswith("oxh1:"))
            decoded = json.loads(base64.urlsafe_b64decode(code[5:] + "=" * (-len(code[5:]) % 4)))
            self.assertEqual(decoded, {"endpoint": endpoint, "token": "fixture-connection-token"})
            for invalid in ("ftp://host.example.com", "https://a@host.example.com", "http://host:0", "https://host/?token=x"):
                with self.subTest(invalid=invalid):
                    result = subprocess.run(command + [invalid], env=environment,
                                            capture_output=True, text=True)
                    self.assertEqual(result.returncode, 2)
                    self.assertEqual(result.stdout, "")
                    self.assertNotIn("fixture-connection-token", result.stderr)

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

    def test_claude_clear_switches_to_reset_session_without_reporting_historical_usage(self):
        state = self.state(native="prior")
        stream = [
            {"type": "conversation_reset", "session_id": "prior", "new_conversation_id": "transcript"},
            {"type": "system", "subtype": "init", "session_id": "new-session"},
            {"type": "result", "session_id": "new-session", "result": "reset",
             "usage": {"input_tokens": 6, "cache_read_input_tokens": 3,
                       "cache_creation_input_tokens": 2, "output_tokens": 4}},
        ]
        for item in stream:
            list(bridge.parse_claude_event(item, state))
        self.assertEqual(state["native"], "new-session")
        self.assertEqual(state["final"], "reset")
        self.assertEqual(state["turn_metrics"], {})

    def test_claude_resume_reset_authorizes_only_the_next_top_level_init(self):
        state = self.state(native="original")
        state.update(claude_session="original", claude_resuming=True)
        reset = {"type": "conversation_reset", "session_id": "original"}
        init = {"type": "system", "subtype": "init"}
        list(bridge.parse_claude_event({**reset, "parent_tool_use_id": "agent"}, state))
        with self.assertRaises(bridge.SessionOperationError) as error:
            list(bridge.parse_claude_event({**init, "session_id": "another"}, state))
        self.assertEqual(error.exception.code, "native_selection_changed")
        self.assertEqual(state["native"], "original")

        list(bridge.parse_claude_event(reset, state))
        self.assertEqual(list(bridge.parse_claude_event(
            {**init, "session_id": "child", "parent_tool_use_id": "agent"}, state)), [])
        events = list(bridge.parse_claude_event({**init, "session_id": "reset-session"}, state))
        self.assertEqual(events[0]["native_session"], "reset-session")
        with self.assertRaises(bridge.SessionOperationError) as error:
            list(bridge.parse_claude_event({**init, "session_id": "another"}, state))
        self.assertEqual(error.exception.code, "native_selection_changed")
        self.assertEqual(state["native"], "reset-session")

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

    def test_claude_visible_blocks_keep_summary_and_complete_final_message(self):
        st = self.state()
        events = []

        def accept(obj, **more):
            events.extend(bridge.parse_claude_event({**obj, **more}, st))

        def native(kind, **fields):
            accept({"type": "stream_event", "event": {"type": kind, **fields}})

        def snapshot(identifier, kind, text):
            accept({"type": "assistant", "uuid": identifier,
                    "message": {"id": "main-step", "content": [{"type": kind, kind: text}]}})

        native("message_start", message={"id": "main-step"})
        native("content_block_delta", index=0, delta={"type": "thinking_delta", "thinking": "Filed"})
        native("content_block_delta", index=0, delta={"type": "signature_delta", "signature": "opaque"})
        snapshot("summary", "thinking", "Filed.")
        native("content_block_stop", index=0)
        native("content_block_delta", index=1, delta={"type": "text_delta", "text": "Shelf"})
        snapshot("first", "text", "Shelf A.")
        native("content_block_stop", index=1)
        accept({"type": "assistant", "message": {"content": [
            {"type": "text", "text": "Child reply"}]}}, parent_tool_use_id="child")
        native("content_block_start", index=2, content_block={"type": "text", "text": ""})
        snapshot("second", "text", "Shelf B.")
        snapshot("second", "text", "Shelf B.")
        native("content_block_stop", index=2)
        snapshot("redacted", "redacted_thinking", "hidden")
        accept({"type": "result", "result": "Shelf B."})
        self.assertEqual("".join(e["text"] for e in events if e["type"] == "thinking"), "Filed.")
        self.assertEqual("".join(e["text"] for e in events if e["type"] == "text"), "Shelf A.\n\nShelf B.")
        self.assertEqual(st["final"], "Shelf A.\n\nShelf B.")

    def test_claude_new_step_accepts_snapshot_without_partials(self):
        st = self.state()
        frames = [
            {"type": "stream_event", "event": {"type": "content_block_delta",
                "delta": {"type": "text_delta", "text": "Reading"}}},
            {"type": "assistant", "message": {"id": "before-tool", "content": [
                {"type": "text", "text": "Reading"}]}},
            {"type": "assistant", "message": {"id": "after-tool", "content": [
                {"type": "thinking", "thinking": "Checked."}, {"type": "text", "text": "Found it."}]}},
            {"type": "result", "result": "Found it."},
        ]
        events = [event for frame in frames for event in bridge.parse_claude_event(frame, st)]
        self.assertEqual([e["text"] for e in events if e["type"] == "text"], ["Reading", "Found it."])
        self.assertEqual([e["text"] for e in events if e["type"] == "thinking"], ["Checked."])
        self.assertEqual(st["final"], "Found it.")

    def test_opencode_reported_summary_keeps_body_and_session_separate(self):
        state = self.state()
        def part(kind, text, inner="current"):
            return {"type": kind, "sessionID": "current", "part": {
                "id": "p", "sessionID": inner, "type": kind, "text": text}}

        frames = [part("reasoning", "Check the shelf."), part("reasoning", "Other", inner="child"),
                  part("text", "Found it.")]
        events = [event for frame in frames for event in bridge.parse_opencode_event(frame, state)]
        self.assertEqual([e["text"] for e in events if e["type"] == "thinking"], ["Check the shelf."])
        self.assertEqual(state["text"], "Found it.")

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
        self.assertEqual(set(bridge.CLI_TEMPLATES), {"codebuddy", "generic"})

    def test_reused_cli_capabilities_identify_acp(self):
        with mock.patch.object(bridge, "find_cli_command", return_value=None):
            status = bridge.harness_status(enable_fake=False)
        for backend in ("hermes", "dsh"):
            self.assertIs(bridge.TURNERS[backend], bridge.acp_turn)
            self.assertEqual(status[backend]["transport"], "acp-stdio")
            self.assertEqual(status[backend]["capabilities"], {
                "compact": False, "resume": True, "nonTextEvents": True, "interactivePermissions": True,
            })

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

    def test_registered_harnesses_have_adapters_and_capabilities(self):
        self.assertCountEqual(bridge.HARNESSES, bridge.TURNERS)
        self.assertCountEqual(bridge.HARNESSES, bridge.CAPABILITIES)
        self.assertIn("agy", bridge.HARNESSES)

    def test_health_exposes_protocol_and_only_enabled_fake_backend(self):
        with mock.patch.object(bridge.shutil, "which", return_value=None):
            normal = bridge.harness_status(enable_fake=False)
            testing = bridge.harness_status(enable_fake=True)
        self.assertFalse(normal["fake"]["found"])
        self.assertTrue(testing["fake"]["found"])
        self.assertEqual(normal["agy"]["protocolVersion"], str(bridge.PROTOCOL_VERSION))
        self.assertEqual(normal["agy"]["capabilities"], {
            "compact": False, "resume": True, "nonTextEvents": True, "interactivePermissions": True,
        })
        self.assertFalse(normal["opencode"]["capabilities"]["interactivePermissions"])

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

    def test_stopped_turn_retains_partial_text_separately(self):
        b = bridge.Bridge(self._args())
        sess = b.registry.create("fake", str(self.work), "", "", "", "ask")
        turn_id = "0123456789abcdef0123456789abcdef"
        b.continuations.reserve(sess.id, 0, turn_id, "terminal:abc", "原问题")
        b.continuations.finish(
            sess.id, turn_id, "stopped", "", partial_text="已流出的未完成片段"
        )
        page = b.continuations.page(sess, 0)
        self.assertEqual(len(page["continuations"]), 1)
        row = page["continuations"][0]
        self.assertEqual(row["status"], "stopped")
        self.assertEqual(row["assistant_text"], "")
        self.assertEqual(row["partial_text"], "已流出的未完成片段")
        self.assertTrue(row["incomplete"])
        self.assertEqual(row["user_text"], "原问题")

    def test_paired_attachment_raw_download_and_persisted_turn_receipt_after_restart(self):
        import hashlib
        import http.client
        import io
        import urllib.parse

        b1 = bridge.Bridge(self._args())
        sess = b1.registry.create("fake", str(self.work), "", "", "", "ask")
        payload = b"hello-paired-attachment-bytes"
        digest = hashlib.sha256(payload).hexdigest()
        source = hashlib.sha256(b"cli-source").hexdigest()
        key = b1.upload_id(digest, "text/plain", "file", "notes.txt", source)
        b1.upload(sess, key, io.BytesIO(payload), len(payload), digest,
                  "notes.txt", "text/plain", "file", source)

        turn_id = "fedcba9876543210fedcba9876543210"
        b1.continuations.reserve(sess.id, 0, turn_id, "terminal:abc", "同步问题")
        b1.continuations.finish(
            sess.id, turn_id, "completed", "持久回复正文",
            activity=[{"kind": "tool", "name": "read_file", "status": "completed"}],
        )

        # Simulate Host restart with a fresh Bridge instance on same state_dir
        b1.continuations.close()
        b2 = bridge.Bridge(self._args())
        self.addCleanup(b2.continuations.close)
        srv = bridge.BridgeHTTPServer(("127.0.0.1", 0), b2)
        t = threading.Thread(target=srv.serve_forever, daemon=True)
        t.start()
        self.addCleanup(srv.shutdown)
        self.addCleanup(srv.server_close)

        port = srv.server_address[1]
        headers = {"Authorization": f"Bearer {b2.token}"}

        # 1) Raw attachment bytes + metadata headers
        conn = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
        conn.request("GET", f"/v1/sessions/{sess.id}/attachments/{key}?raw=1", headers=headers)
        resp = conn.getresponse()
        body = resp.read()
        self.assertEqual(resp.status, 200)
        self.assertEqual(body, payload)
        self.assertEqual(urllib.parse.unquote(resp.getheader("X-Ox-Attachment-Name")), "notes.txt")
        self.assertEqual(resp.getheader("X-Ox-Attachment-Sha256"), digest)
        self.assertEqual(resp.getheader("X-Ox-Session-Id"), sess.id)
        conn.close()

        # 2) Post-restart persisted turn result vs unknown turn
        conn = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
        conn.request("GET", f"/v1/sessions/{sess.id}/turns/{turn_id}?after=0", headers=headers)
        resp = conn.getresponse()
        info = json.loads(resp.read().decode("utf-8"))
        self.assertEqual(resp.status, 410)
        self.assertEqual(info["code"], "turn_persisted_only")
        self.assertTrue(info["persisted_only"])
        self.assertFalse(info["replay_available"])
        self.assertEqual(info["replay_scope"], "persisted_result_only")
        self.assertEqual(info["turn"]["assistant_text"], "持久回复正文")
        self.assertEqual(info["turn"]["activity"][0]["name"], "read_file")
        conn.close()

        conn = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
        conn.request("GET", f"/v1/sessions/{sess.id}/turns/{turn_id}?result=1", headers=headers)
        resp = conn.getresponse()
        info2 = json.loads(resp.read().decode("utf-8"))
        self.assertEqual(resp.status, 200)
        self.assertTrue(info2["persisted_only"])
        self.assertEqual(info2["turn"]["assistant_text"], "持久回复正文")
        conn.close()

        unknown_id = "00000000000000000000000000000000"
        conn = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
        conn.request("GET", f"/v1/sessions/{sess.id}/turns/{unknown_id}?after=0", headers=headers)
        resp = conn.getresponse()
        miss = json.loads(resp.read().decode("utf-8"))
        self.assertEqual(resp.status, 404)
        self.assertEqual(miss["code"], "turn_not_found")
        conn.close()

    def test_missing_cli_message_distinguishes_non_executable_from_not_found(self):
        from unittest.mock import patch
        with tempfile.TemporaryDirectory() as tmp:
            bin_dir = Path(tmp)
            exe = bin_dir / "claude"
            exe.write_text("#!/bin/sh\necho ok\n", encoding="utf-8")
            exe.chmod(0o644)
            with patch.dict(os.environ, {"PATH": str(bin_dir)}):
                msg_perm = bridge.missing_cli_message("claude")
                self.assertIn("exists at", msg_perm)
                self.assertIn("not executable", msg_perm)
            exe.unlink()
            with patch.dict(os.environ, {"PATH": str(bin_dir)}):
                msg_missing = bridge.missing_cli_message("claude")
                self.assertEqual(msg_missing, "claude CLI not found on bridge host")

    def test_run_json_lines_enforces_claude_completion_and_error_exit_codes(self):
        with tempfile.TemporaryDirectory() as tmp:
            cwd = Path(tmp)
            sess = bridge.Session(sid="oxs_1122334455667788", harness="claude", cwd=str(cwd))

            script_no_result = cwd / "no_result.py"
            script_no_result.write_text(
                "import json, sys\n"
                "print(json.dumps({'type':'assistant','message':{'id':'m1','content':[{'type':'text','text':'半截回复'}]}}), flush=True)\n",
                encoding="utf-8",
            )
            events = list(bridge.run_json_lines(
                sess, [sys.executable, str(script_no_result)], 10, "claude", bridge.parse_claude_event,
            ))
            self.assertEqual(events[-1]["type"], "error")
            self.assertIn("完成回执", events[-1]["message"])
            self.assertTrue(any(e.get("type") == "text" and "半截回复" in e.get("text", "") for e in events))

            script_empty_err = cwd / "empty_err.py"
            script_empty_err.write_text(
                "import json\n"
                "print(json.dumps({'type':'assistant','message':{'id':'m2','content':[{'type':'text','text':'片段'}]}}), flush=True)\n"
                "print(json.dumps({'type':'result','subtype':'error','is_error':True}), flush=True)\n",
                encoding="utf-8",
            )
            events_err = list(bridge.run_json_lines(
                sess, [sys.executable, str(script_empty_err)], 10, "claude", bridge.parse_claude_event,
            ))
            self.assertEqual(events_err[-1]["type"], "error")
            self.assertIn("claude", events_err[-1]["message"].lower())

            for code in (17, 23):
                script_exit = cwd / f"exit_{code}.py"
                script_exit.write_text(
                    f"import sys\nsys.stderr.write('\\x1b[31msame stderr\\x1b[0m\\n')\nsys.exit({code})\n",
                    encoding="utf-8",
                )
                ev = list(bridge.run_json_lines(
                    sess, [sys.executable, str(script_exit)], 10, "claude", bridge.parse_claude_event,
                ))
                self.assertEqual(ev[-1]["type"], "error")
                self.assertEqual(ev[-1]["exit_code"], code)
                self.assertIn(str(code), ev[-1]["message"])
                self.assertIn("same stderr", ev[-1]["message"])


if __name__ == "__main__":
    unittest.main()
