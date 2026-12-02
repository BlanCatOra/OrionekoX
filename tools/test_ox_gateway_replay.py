from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import json
import threading
import unittest

from ox_gateway_replay import ReplayStore


_SCOPE = ("primary", "responses")
_BODY = {"model": "example", "input": "hello"}


class _Clock:
    def __init__(self) -> None:
        self.now = 0.0

    def __call__(self) -> float:
        return self.now


class ReplayStoreTest(unittest.TestCase):
    def test_requests_without_keys_bypass_the_store(self):
        store = ReplayStore(max_entries=1)
        decision = store.begin(_SCOPE, None, object())
        self.assertEqual(decision.action, "bypass")
        self.assertIsNone(decision.receipt)
        store.start_response(decision.receipt, 200, "application/json")
        store.append(decision.receipt, b"{}")
        store.finish(decision.receipt, complete=True)
        store.release(decision.receipt)
        self.assertEqual(store.begin(_SCOPE, "a", _BODY).action, "forward")

    def test_canonical_request_replays_status_content_type_and_original_chunks(self):
        store = ReplayStore()
        body = json.loads('{"model":"example","input":[{"role":"user","text":"hello"}],"stream":true}')
        reordered = json.loads(' { "stream":true, "input":[{"text":"hello","role":"user"}], "model":"example" } ')
        changed = {**body, "model": "different"}
        receipt = store.begin(_SCOPE, "a", body).receipt
        self.assertEqual(store.begin(_SCOPE, "a", reordered).action, "in_progress")
        self.assertEqual(store.begin(_SCOPE, "a", changed).action, "conflict")

        content_type = "text/event-stream; charset=utf-8"
        chunks = (b"data: {\"text\":\"\xe4", b"\xbd\xa0\"}\r\n\r\n", b"data: [DONE]\r\n\r\n")
        store.start_response(receipt, 201, content_type)
        for chunk in chunks:
            store.append(receipt, chunk)
        store.finish(receipt, complete=True)

        retry = store.begin(_SCOPE, "a", reordered)
        self.assertEqual(retry.action, "replay")
        self.assertEqual(retry.response.status, 201)
        self.assertEqual(retry.response.content_type, content_type)
        self.assertEqual(retry.response.chunks, chunks)
        self.assertEqual(store.begin(_SCOPE, "a", changed).action, "conflict")

    def test_provider_and_protocol_scopes_are_independent(self):
        store = ReplayStore()
        for scope in (_SCOPE, ("secondary", "responses"), ("primary", "chat-completions")):
            with self.subTest(scope=scope):
                self.assertEqual(store.begin(scope, "a", _BODY).action, "forward")
                self.assertEqual(store.begin(scope, "a", _BODY).action, "in_progress")

    def test_only_one_concurrent_caller_reserves_the_key(self):
        store = ReplayStore()
        caller_count = 12
        gate = threading.Barrier(caller_count, timeout=10)

        def begin():
            gate.wait()
            return store.begin(_SCOPE, "a", _BODY).action

        with ThreadPoolExecutor(max_workers=caller_count) as pool:
            pending = [pool.submit(begin) for _ in range(caller_count)]
            actions = Counter(future.result() for future in pending)
        self.assertEqual(actions, {"forward": 1, "in_progress": caller_count - 1})

    def test_active_request_and_interrupted_response_survive_until_terminal_ttl(self):
        clock = _Clock()
        store = ReplayStore(max_entries=1, ttl_seconds=10, clock=clock)
        receipt = store.begin(_SCOPE, "a", _BODY).receipt
        clock.now = 100
        self.assertEqual(store.begin(_SCOPE, "a", _BODY).action, "in_progress")
        self.assertEqual(store.begin(_SCOPE, "b", _BODY).action, "capacity")
        store.start_response(receipt, 200, "text/event-stream")
        store.append(receipt, b"data: partial\n")
        store.finish(receipt, complete=False)

        clock.now = 109
        self.assertEqual(store.begin(_SCOPE, "a", _BODY).action, "unavailable")
        self.assertEqual(store.begin(_SCOPE, "a", {**_BODY, "input": "new"}).action, "conflict")
        self.assertEqual(store.begin(_SCOPE, "b", _BODY).action, "capacity")
        clock.now = 110
        self.assertEqual(store.begin(_SCOPE, "a", _BODY).action, "forward")

    def test_completed_response_keeps_its_slot_and_expires_without_refresh(self):
        clock = _Clock()
        store = ReplayStore(max_entries=1, ttl_seconds=10, clock=clock)
        receipt = store.begin(_SCOPE, "a", _BODY).receipt
        store.start_response(receipt, 204, "")
        store.finish(receipt, complete=True)

        clock.now = 9
        self.assertEqual(store.begin(_SCOPE, "b", _BODY).action, "capacity")
        response = store.begin(_SCOPE, "a", _BODY).response
        self.assertEqual(response.status, 204)
        self.assertEqual(response.content_type, "")
        self.assertEqual(response.chunks, ())
        clock.now = 10
        self.assertEqual(store.begin(_SCOPE, "b", _BODY).action, "forward")

    def test_release_allows_retry_and_previous_receipt_cannot_update_it(self):
        store = ReplayStore(max_entries=1)
        first = store.begin(_SCOPE, "a", _BODY).receipt
        store.release(first)
        second = store.begin(_SCOPE, "a", _BODY)
        self.assertEqual(second.action, "forward")

        store.start_response(first, 202, "text/plain")
        store.append(first, b"old")
        store.finish(first, complete=True)
        store.release(first)
        self.assertEqual(store.begin(_SCOPE, "a", _BODY).action, "in_progress")

        store.start_response(second.receipt, 200, "application/json")
        store.append(second.receipt, b"fresh")
        store.finish(second.receipt, complete=True)
        response = store.begin(_SCOPE, "a", _BODY).response
        self.assertEqual(response.status, 200)
        self.assertEqual(response.chunks, (b"fresh",))

    def test_release_after_response_start_keeps_the_receipt(self):
        store = ReplayStore()
        receipt = store.begin(_SCOPE, "a", _BODY).receipt
        store.start_response(receipt, 200, "text/event-stream")
        store.release(receipt)
        self.assertEqual(store.begin(_SCOPE, "a", _BODY).action, "unavailable")

    def test_uncertain_send_without_upstream_headers_keeps_the_receipt(self):
        store = ReplayStore()
        receipt = store.begin(_SCOPE, "a", _BODY).receipt
        store.finish(receipt, complete=False)
        self.assertEqual(store.begin(_SCOPE, "a", _BODY).action, "unavailable")

    def test_response_byte_and_chunk_limits_keep_the_receipt(self):
        for limits, chunks in (
            ({"max_response_bytes": 3}, (b"ab", b"cd")),
            ({"max_response_chunks": 2}, (b"a", b"b", b"c")),
        ):
            with self.subTest(limits=limits):
                store = ReplayStore(**limits)
                receipt = store.begin(_SCOPE, "a", _BODY).receipt
                store.start_response(receipt, 200, "text/event-stream")
                for chunk in chunks:
                    store.append(receipt, chunk)
                self.assertEqual(store.begin(_SCOPE, "a", _BODY).action, "in_progress")
                store.finish(receipt, complete=True)
                retry = store.begin(_SCOPE, "a", _BODY)
                self.assertEqual(retry.action, "unavailable")
                self.assertIsNone(retry.response)

    def test_total_byte_limit_counts_active_and_completed_responses(self):
        store = ReplayStore(max_total_bytes=4)
        first = store.begin(_SCOPE, "a", _BODY).receipt
        second = store.begin(_SCOPE, "b", _BODY).receipt
        store.start_response(first, 200, "text/plain")
        store.start_response(second, 200, "text/plain")
        store.append(first, b"123")
        store.append(second, b"4")
        store.append(second, b"5")
        store.finish(second, complete=True)
        store.finish(first, complete=True)
        self.assertEqual(store.begin(_SCOPE, "b", _BODY).action, "unavailable")

        third = store.begin(_SCOPE, "c", _BODY).receipt
        store.start_response(third, 200, "text/plain")
        store.append(third, b"6")
        store.finish(third, complete=True)
        self.assertEqual(store.begin(_SCOPE, "a", _BODY).response.chunks, (b"123",))
        self.assertEqual(store.begin(_SCOPE, "c", _BODY).response.chunks, (b"6",))

        fourth = store.begin(_SCOPE, "d", _BODY).receipt
        store.start_response(fourth, 200, "text/plain")
        store.append(fourth, b"7")
        store.finish(fourth, complete=True)
        self.assertEqual(store.begin(_SCOPE, "d", _BODY).action, "unavailable")

    def test_expired_responses_release_byte_budget_during_capture(self):
        clock = _Clock()
        store = ReplayStore(max_total_bytes=4, ttl_seconds=10, clock=clock)
        first = store.begin(_SCOPE, "a", _BODY).receipt
        store.start_response(first, 200, "text/plain")
        store.append(first, b"1234")
        store.finish(first, complete=True)

        second = store.begin(_SCOPE, "b", _BODY).receipt
        store.start_response(second, 200, "text/plain")
        clock.now = 10
        store.append(second, b"5678")
        store.finish(second, complete=True)
        self.assertEqual(store.begin(_SCOPE, "b", _BODY).response.chunks, (b"5678",))


if __name__ == "__main__":
    unittest.main()
