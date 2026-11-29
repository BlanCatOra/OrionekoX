#!/usr/bin/env python3
"""Run the Flutter process restart contract against an isolated loopback Host."""
import argparse
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import secrets
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time

ROOT = Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location("ox_restart_bridge", ROOT / "tools/ox-harness-bridge.py")
bridge = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = bridge
spec.loader.exec_module(bridge)


def run(flutter):
    with tempfile.TemporaryDirectory(prefix="ox-harness-restart-") as directory:
        root = Path(directory)
        token = secrets.token_hex(24)
        host = bridge.Bridge(bridge.parse_args([
            "--host", "127.0.0.1", "--port", "0", "--state-dir", str(root / "host"),
            "--workdir", directory, "--allow-root", directory, "--token", token,
        ]))
        requests = []
        turns = []
        replay_times = []
        resume_backend = threading.Event()

        def backend(session, body, on_idle):
            turns.append(body["text"])
            def event(kind, **fields):
                return dict(type=kind, session_id=session.id, **fields)
            yield event("text", text="起始")
            yield event("tool_call", id="call-1", name="lookup")
            while not resume_backend.wait(0.05):
                on_idle()
            decision = host.request_permission(session, on_idle, "读取文件", "fixture.txt", time.monotonic() + 40)
            while True:
                try:
                    yield dict(next(decision), session_id=session.id)
                except StopIteration as result:
                    allowed = result.value
                    break
            if not allowed:
                yield event("error", message="审批未通过")
                return
            yield event("thinking", text="推理")
            yield event("text", text="完成")
            yield event("tool_result", id="call-1", name="lookup", content="输出")
            yield event("done", native_session="native-fixture")

        class ObservedHandler(bridge.Handler):
            def parse_request(self):
                accepted = super().parse_request()
                if accepted:
                    requests.append((self.command, self.path))
                    if self.command == "GET" and "/turns/" in self.path:
                        replay_times.append(time.monotonic())
                return accepted

            def log_message(self, *args):
                pass

        host.run_turn = backend
        server = bridge.BridgeHTTPServer(("127.0.0.1", 0), host)
        server.RequestHandlerClass = ObservedHandler
        threading.Thread(target=server.serve_forever, daemon=True).start()
        args = [flutter, "test", "--no-pub", "--reporter", "expanded",
                "test/harness_integration/chat_harness_process_restart_test.dart"]
        common = dict(os.environ, OX_RESTART_URL=f"http://127.0.0.1:{server.server_address[1]}",
                      OX_RESTART_TOKEN=token)

        def client(path, phase, kill=False):
            env = dict(common, OX_RESTART_FIXTURE=str(path), OX_RESTART_PHASE=phase)
            with (path / f"{phase}.log").open("w+") as log:
                proc = subprocess.Popen(args, cwd=ROOT / "flutter", env=env,
                                        stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
                try:
                    if kill:
                        ready = path / "ready"
                        end = time.monotonic() + 60
                        while not ready.exists() and proc.poll() is None and time.monotonic() < end:
                            time.sleep(0.025)
                        if ready.exists():
                            pid = int(ready.read_text())
                            if os.getpgid(pid) != proc.pid:
                                raise RuntimeError("test worker is outside the launched process group")
                            os.kill(pid, signal.SIGKILL)
                            proc.wait(timeout=10)
                            return
                    elif proc.wait(timeout=45) == 0:
                        return
                    log.seek(0)
                    raise RuntimeError(log.read())
                finally:
                    if proc.poll() is None:
                        os.killpg(proc.pid, signal.SIGKILL)
                        proc.wait()

        try:
            initial = root / "initial"
            initial.mkdir()
            client(initial, "send", kill=True)
            exited = time.monotonic()
            original = json.loads((initial / "state.json").read_text())
            marker = original["chatHarnessReplay"]
            assert marker["seen"] >= 2 and token not in json.dumps(marker)
            assert token not in (initial / "state.json").read_text()
            assert all(token not in f.read_text() for f in (initial / "oxharness").rglob("*.json"))
            active = root / "active"
            shutil.copytree(initial, active)
            time.sleep(0.4)
            resume_backend.set()
            client(active, "restore")
            counts = tuple(requests)
            client(active, "finished")
            assert tuple(requests) == counts
            turn_path = f"/v1/sessions/{marker['bridge']}/turns"
            replay_path = f"{turn_path}/{marker['turn']}?after=0"
            assert requests.count(("POST", turn_path)) == 1 and len(turns) == 1
            assert requests.count(("GET", replay_path)) == 1
            assert len([1 for method, url in requests if method == "POST" and "/permissions/" in url]) == 1
            print(f"Process restart: one turn, one replay GET after {replay_times[0] - exited:.2f}s, "
                  "one permission decision.")

            def altered(label, change, expected, network=0):
                case = root / label
                shutil.copytree(initial, case)
                state = json.loads((case / "state.json").read_text())
                change(state, case)
                (case / "state.json").write_text(json.dumps(state))
                before = len(requests)
                client(case, expected)
                assert len(requests) == before + network, (label, requests[before:])

            # The conversation receipt may have reached disk before the final chat write.
            def copy_receipt(state, case):
                for source in (active / "oxharness").rglob("*.json"):
                    receipt = json.loads(source.read_text())
                    if receipt.get("owner") == marker["owner"]:
                        expected = hashlib.sha256("assistant\0起始完成".encode()).hexdigest()
                        assert receipt["pending"]["generated"] == expected
                        target = case / "oxharness" / source.relative_to(active / "oxharness")
                        shutil.copyfile(source, target)
                        return
                raise AssertionError("missing completion receipt")

            altered("answered", copy_receipt, "answered", network=1)
            altered("short-prefix", lambda state, _: state["chatHarnessReplay"].update(seen=500), "failed", network=1)
            assert len([1 for method, url in requests if method == "POST" and "/permissions/" in url]) == 1
            altered("old-bridge", lambda state, _: state.pop("chatHarnessReplay"), "skip")
            altered("bound-agent", lambda state, _: next(s for s in state["chatSessions"]
                    if s["id"] == marker["owner"]).update(agentId="other"), "skip")

            def delete_chat(state, _):
                state["chatSessions"] = [s for s in state["chatSessions"] if s["id"] != marker["owner"]]
                del state["chatMessages"][marker["owner"]]

            altered("deleted-chat", delete_chat, "skip")
            def agent(state):
                return next(a for a in state["agents"] if a["id"] == "fixture")

            altered("archived", lambda state, _: agent(state).update(archived=True), "skip")
            altered("deleted", lambda state, _: state["agents"].remove(agent(state)), "skip")
            altered("connection", lambda state, _: agent(state).update(harnessModel="switched"), "skip")
            altered("owner", lambda state, _: state["chatHarnessReplay"].update(owner=state["sessionId"]), "skip")
            altered("attempt", lambda state, _: state["chatHarnessReplay"].update(attempt="different"), "failed")
            altered("turn", lambda state, _: state["chatHarnessReplay"].update(turn="f"*32), "failed")
            replay = host.replay(marker["bridge"], marker["turn"])
            replay.finished_at = time.monotonic() - replay.retention - 1
            with host.continuations.connection() as db:
                db.execute("UPDATE turn_requests SET finished_at=? WHERE sid=? AND turn_id=?",
                           (int(time.time()) - host.continuations.request_event_seconds,
                            marker["bridge"], marker["turn"]))
            altered("expired", lambda *_: None, "failed", network=1)
            print("Archived, removed, rebound, mismatched and expired records stayed isolated.")

            stopped = root / "stopped"
            stopped.mkdir()
            resume_backend.clear()
            client(stopped, "stop", kill=True)
            previous_gets = [url for method, url in requests if method == "GET"]
            client(stopped, "skip")
            assert [url for method, url in requests if method == "GET"] == previous_gets
            assert len(turns) == 2
            print("Explicit stop survived restart without another replay GET.")
        finally:
            resume_backend.set()
            server.shutdown()
            server.server_close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--flutter", default="flutter")
    if os.name != "posix":
        parser.error("the process restart test requires POSIX process groups")
    run(parser.parse_args().flutter)
