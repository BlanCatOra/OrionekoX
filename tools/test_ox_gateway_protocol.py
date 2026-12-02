import unittest
from copy import deepcopy

from ox_gateway_protocol import ProtocolError, chat_to_responses, responses_to_chat


def function(name, **fields):
    return {"type": "function", "name": name, **fields}


def call(call_id, name, arguments="{}", **fields):
    return {"type": "function_call", "name": name, "call_id": call_id,
            "arguments": arguments, **fields}


def receipt(call_id, output):
    return {"type": "function_call_output", "call_id": call_id, "output": output}


def input_text(text):
    return {"type": "input_text", "text": text}


def chunk(delta=None, *, finish=None):
    return {"choices": [{"index": 0, "delta": delta or {}, "finish_reason": finish}]}


def tool_delta(index, arguments, *, call_id=None, name=None):
    result = {"index": index, "function": {"arguments": arguments}}
    if call_id is not None:
        result.update(id=call_id, type="function")
    if name is not None:
        result["function"]["name"] = name
    return result


class ResponsesRequestTest(unittest.TestCase):
    def test_codex_stateless_request_and_sampling_options(self):
        request = {
            "model": "display-alias",
            "instructions": "基础指令",
            "input": [
                {"role": "system", "content": "系统说明"},
                {"type": "message", "role": "developer", "content": [input_text("工作说明")]},
                {"type": "message", "role": "developer", "content": [input_text("输出规范")]},
                {"role": "user", "content": [input_text("查找"), input_text("条目")]},
                {"role": "user", "content": [input_text("给出名称")]},
            ],
            "stream": True,
            "store": False,
            "include": ["reasoning.encrypted_content"],
            "reasoning": {"summary": "auto", "effort": "low"},
            "client_metadata": {"session": "local-fixture"},
            "prompt_cache_key": "cache-fixture",
            "parallel_tool_calls": False,
            "tools": [function("lookup", description="查找条目", parameters={"type": "object"}, strict=False)],
            "tool_choice": {"type": "function", "name": "lookup"},
            "temperature": 0,
            "top_p": 0.75,
            "max_output_tokens": 128,
            "text": {"verbosity": "low", "format": {"type": "json_schema", "name": "result",
                                                     "schema": {"type": "object"}, "strict": True}},
        }
        original = deepcopy(request)
        result = responses_to_chat(request, "upstream-model")
        self.assertEqual(request, original)
        self.assertEqual(result, {
            "model": "upstream-model",
            "messages": [
                {"role": "system", "content": "基础指令"},
                {"role": "system", "content": "系统说明"},
                {"role": "developer", "content": "工作说明"},
                {"role": "developer", "content": "输出规范"},
                {"role": "user", "content": "查找条目"},
                {"role": "user", "content": "给出名称"},
            ],
            "stream": True, "stream_options": {"include_usage": True}, "store": False,
            "reasoning_effort": "low", "prompt_cache_key": "cache-fixture", "parallel_tool_calls": False,
            "tools": [{"type": "function", "function": {"name": "lookup", "description": "查找条目",
                                                         "parameters": {"type": "object"}, "strict": False}}],
            "tool_choice": {"type": "function", "function": {"name": "lookup"}},
            "temperature": 0, "top_p": 0.75, "max_completion_tokens": 128, "verbosity": "low",
            "response_format": {"type": "json_schema", "json_schema": {
                "name": "result", "schema": {"type": "object"}, "strict": True,
            }},
        })
        self.assertEqual(responses_to_chat({"input": "你好"}, "upstream-model")["messages"],
                         [{"role": "user", "content": "你好"}])

    def test_parallel_tool_receipts_and_later_turn_keep_original_order(self):
        history = [
            {"role": "user", "content": "查找"},
            {"type": "message", "role": "assistant", "content": [{"type": "output_text", "text": "查询中"}]},
            call("call_alpha", "lookup", '{"name":"A"}'),
            call("call_beta", "lookup", '{"name":"B"}'),
            receipt("call_beta", [input_text("B"), input_text("条目")]),
            receipt("call_alpha", "A 条目"),
            call("call_gamma", "summarize"),
            receipt("call_gamma", "摘要"),
            {"role": "assistant", "content": "完成"},
            {"role": "user", "content": "继续"},
        ]
        messages = responses_to_chat({"input": history}, "upstream-model")["messages"]
        self.assertEqual([m["role"] for m in messages],
                         ["user", "assistant", "tool", "tool", "assistant", "tool", "assistant", "user"])
        self.assertEqual(messages[1], {"role": "assistant", "content": "查询中", "tool_calls": [
            {"id": "call_alpha", "type": "function", "function": {"name": "lookup", "arguments": '{"name":"A"}'}},
            {"id": "call_beta", "type": "function", "function": {"name": "lookup", "arguments": '{"name":"B"}'}},
        ]})
        self.assertEqual(messages[2:4], [
            {"role": "tool", "tool_call_id": "call_beta", "content": "B条目"},
            {"role": "tool", "tool_call_id": "call_alpha", "content": "A 条目"},
        ])
        self.assertEqual(messages[4]["tool_calls"][0]["id"], "call_gamma")

    def test_unsupported_fields_report_their_path(self):
        cases = [
            ({"previous_response_id": "resp_previous"}, "previous_response_id"),
            ({"conversation": {"id": "conv_previous"}}, "conversation"),
            ({"background": True}, "background"),
            ({"store": True}, "store"),
            ({"stream": False}, "stream"),
            ({"truncation": "auto"}, "truncation"),
            ({"include": ["message.output_text.logprobs"]}, "include[0]"),
            ({"reasoning": {"summary": "detailed"}}, "reasoning.summary"),
            ({"tools": [{"type": "web_search"}]}, "tools[0].type"),
            ({"input": [{"type": "item_reference", "id": "msg_previous"}]}, "input[0].type"),
            ({"input": [{"type": "reasoning", "encrypted_content": "fixture"}]}, "input[0].type"),
            ({"input": [{"role": "user", "content": [{"type": "input_image"}]}]},
             "input[0].content[0].type"),
            ({"input": [None]}, "input[0]"),
        ]
        for update, param in cases:
            with self.subTest(param=param), self.assertRaises(ProtocolError) as error:
                responses_to_chat({"input": "行程", **update}, "upstream-model")
            self.assertEqual(error.exception.param, param)

    def test_incomplete_or_mismatched_call_receipts_are_rejected(self):
        first, second = call("call_a", "lookup"), call("call_b", "lookup")
        cases = [
            ([first], "input[0].call_id"),
            ([receipt("call_missing", "缺少调用")], "input[0].call_id"),
            ([first, first], "input[1].call_id"),
            ([first, {"role": "user", "content": "新消息"}], "input[1]"),
            ([first, second, receipt("call_a", "书"), call("call_c", "lookup")], "input[3]"),
            ([first, receipt("call_a", "书"), receipt("call_a", "第二次回执")], "input[2].call_id"),
        ]
        for items, param in cases:
            with self.subTest(param=param), self.assertRaises(ProtocolError) as error:
                responses_to_chat({"input": items}, "upstream-model")
            self.assertEqual(error.exception.param, param)

    def test_namespace_name_collision_is_detected(self):
        request = {"input": "查找", "tools": [function("catalog__lookup"),
                   {"type": "namespace", "name": "catalog", "tools": [function("lookup")]}]}
        with self.assertRaises(ProtocolError) as error:
            responses_to_chat(request, "upstream-model")
        self.assertEqual(error.exception.param, "tools[1].tools[0].name")


class ChatStreamTest(unittest.TestCase):
    def events(self, chunks, **kwargs):
        events = list(chat_to_responses(chunks, response_id="resp_fixture", model="upstream-model", **kwargs))
        for index, (kind, payload) in enumerate(events):
            self.assertEqual(payload["type"], kind)
            self.assertEqual(payload["sequence_number"], index)
            if "response" in payload:
                self.assertEqual(payload["response"]["id"], "resp_fixture")
                self.assertEqual(payload["response"]["model"], "upstream-model")
        return events

    def test_text_lifecycle_and_usage_chunk(self):
        events = self.events([
            chunk({"role": "assistant", "content": ""}),
            chunk({"content": "条目", "reasoning_content": "本地推理样例"}),
            chunk({"content": "完成"}, finish="stop"),
            {"choices": [], "usage": {"prompt_tokens": 17, "completion_tokens": 5, "total_tokens": 22,
                                     "prompt_tokens_details": {"cached_tokens": 3, "cache_write_tokens": 2},
                                     "completion_tokens_details": {"reasoning_tokens": 1}}},
        ])
        self.assertEqual([kind for kind, _ in events], [
            "response.created", "response.in_progress", "response.output_item.added",
            "response.content_part.added", "response.output_text.delta", "response.output_text.delta",
            "response.output_text.done", "response.content_part.done", "response.output_item.done",
            "response.completed",
        ])
        first, done = events[0][1]["response"], events[-1][1]["response"]
        self.assertEqual(first["output"], [])
        self.assertIsNone(first["usage"])
        self.assertEqual(events[2][1]["item"]["content"], [])
        self.assertEqual(done["output"][0]["content"][0]["text"], "条目完成")
        self.assertEqual(done["status"], "completed")
        for _, data in events[3:8]:
            self.assertEqual((data["item_id"], data["output_index"], data["content_index"]),
                             (done["output"][0]["id"], 0, 0))
        self.assertEqual(done["usage"], {
            "input_tokens": 17, "output_tokens": 5, "total_tokens": 22,
            "input_tokens_details": {"cached_tokens": 3, "cache_write_tokens": 2},
            "output_tokens_details": {"reasoning_tokens": 1},
        })

    def test_text_delta_is_emitted_before_upstream_finishes(self):
        def upstream():
            yield chunk({"content": "首段"})
            self.fail("读取后续数据前应先发送当前文字分片")

        events = chat_to_responses(upstream(), response_id="resp_fixture", model="upstream-model")
        for kind, data in events:
            if kind == "response.output_text.delta":
                self.assertEqual(data["delta"], "首段")
                break
        else:
            self.fail("缺少文本增量")
        events.close()

    def test_namespaced_parallel_tool_arguments_and_round_trip_history(self):
        request = {"input": "查找两项", "tools": [
            {"type": "namespace", "name": "catalog", "description": "目录工具",
             "tools": [function("lookup", description="查找条目")]},
            function("summarize"),
        ]}
        chat = responses_to_chat(request, "upstream-model")
        self.assertEqual(chat["tools"][0]["function"],
                         {"name": "catalog__lookup", "description": "目录工具\n\n查找条目"})
        events = self.events([
            chunk({"content": "查询中"}),
            chunk({"tool_calls": [tool_delta(0, '{"x":', call_id="call_a", name="catalog__lookup"),
                                   tool_delta(1, '{"y":', call_id="call_b", name="summarize")]}),
            chunk({"tool_calls": [tool_delta(1, '"乙"}'), tool_delta(0, '"甲"}')]}),
            chunk(finish="tool_calls"),
        ], request=request)
        complete = events[-1][1]["response"]
        self.assertIsNone(complete["usage"])
        self.assertEqual([item["type"] for item in complete["output"]], ["message", "function_call", "function_call"])
        _, alpha, beta = complete["output"]
        self.assertEqual((alpha["name"], alpha["namespace"], alpha["call_id"], alpha["arguments"]),
                         ("lookup", "catalog", "call_a", '{"x":"甲"}'))
        self.assertEqual((beta["name"], beta["call_id"], beta["arguments"]), ("summarize", "call_b", '{"y":"乙"}'))
        deltas = [data for kind, data in events if kind == "response.function_call_arguments.delta"]
        self.assertEqual([(d["item_id"], d["output_index"], d["delta"]) for d in deltas],
                         [(alpha["id"], 1, '{"x":'), (beta["id"], 2, '{"y":'),
                          (beta["id"], 2, '"乙"}'), (alpha["id"], 1, '"甲"}')])
        completed_items = [data["item"] for kind, data in events if kind == "response.output_item.done"]
        self.assertEqual(completed_items, complete["output"])
        request["input"] = [{"role": "user", "content": request["input"]}, *complete["output"],
                            receipt("call_a", "甲"), receipt("call_b", "乙")]
        second = responses_to_chat(request, "upstream-model")["messages"]
        self.assertEqual(second[1]["tool_calls"][0], {
            "type": "function", "id": "call_a", "function": {"name": "catalog__lookup", "arguments": '{"x":"甲"}'},
        })
        self.assertEqual(second[2:], [{"role": "tool", "tool_call_id": "call_a", "content": "甲"},
                                     {"role": "tool", "tool_call_id": "call_b", "content": "乙"}])

    def test_refusal_item_round_trips(self):
        events = self.events([chunk({"content": "说明", "refusal": "无法"}),
                              chunk({"refusal": "处理"}, finish="stop")])
        output = events[-1][1]["response"]["output"]
        refusal = next(payload for kind, payload in events if kind == "response.refusal.done")
        self.assertEqual((refusal["output_index"], refusal["content_index"], refusal["refusal"]),
                         (0, 1, "无法处理"))
        converted = responses_to_chat({"input": output}, "upstream-model")["messages"]
        self.assertEqual(converted, [{"role": "assistant", "content": "说明", "refusal": "无法处理"}])

    def test_incomplete_tool_stream_has_no_executable_call(self):
        first = chunk({"tool_calls": [tool_delta(0, '{"x":', call_id="call_a", name="lookup")]})
        for finish, reason in (("length", "max_output_tokens"), ("content_filter", "content_filter")):
            with self.subTest(finish=finish):
                events = self.events([first, chunk(finish=finish)])
                self.assertNotIn("response.output_item.done", [kind for kind, _ in events])
                self.assertEqual(events[-1][0], "response.incomplete")
                response = events[-1][1]["response"]
                self.assertEqual(response["incomplete_details"], {"reason": reason})
                self.assertEqual(response["output"][0]["status"], "incomplete")

    def test_upstream_failure_and_disconnect_emit_one_failed_terminal_event(self):
        first = chunk({"content": "部分输出"})
        cases = [
            ([first], "upstream_stream_interrupted"),
            ([first, {"error": {"message": "达到限制", "code": "rate_limit_exceeded", "param": "model"}}],
             "rate_limit_exceeded"),
            ([first, chunk(finish="stop"), chunk({"content": "多余分片"})], "invalid_upstream_stream"),
        ]
        for chunks, code in cases:
            with self.subTest(code=code):
                events = self.events(chunks)
                self.assertEqual([kind for kind, _ in events[-2:]], ["error", "response.failed"])
                self.assertEqual(events[-2][1]["code"], code)
                self.assertEqual(events[-1][1]["response"]["error"]["code"], code)
                self.assertEqual(events[-1][1]["response"]["output"][0]["status"], "incomplete")
                self.assertNotIn("response.completed", [kind for kind, _ in events])

    def test_unadvertised_and_conflicting_tool_calls_fail_stream(self):
        request = {"input": "查找", "tools": [function("lookup")]}
        first = chunk({"tool_calls": [tool_delta(0, "{", call_id="call_a", name="lookup")]})
        cases = [
            (chunk({"tool_calls": [tool_delta(1, "}", call_id="call_b", name="missing")]}), "function.name"),
            (chunk({"tool_calls": [tool_delta(1, "}", call_id="call_a", name="lookup")]}), ".id"),
            (chunk({"tool_calls": [tool_delta(0, "}", call_id="call_other")]}), "tool_calls[0]"),
        ]
        for follow_up, suffix in cases:
            with self.subTest(suffix=suffix):
                events = self.events([first, follow_up], request=request)
                self.assertEqual(events[-1][0], "response.failed")
                self.assertTrue(events[-2][1]["param"].endswith(suffix))
                self.assertNotIn("response.output_item.done", [kind for kind, _ in events])


if __name__ == "__main__":
    unittest.main()
