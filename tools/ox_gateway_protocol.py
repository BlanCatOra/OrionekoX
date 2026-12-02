"""在无状态 Responses 请求与 Chat Completions 流之间转换文本和函数工具。"""

import re
import time
from collections.abc import Iterable, Iterator


class ProtocolError(ValueError):
    """协议错误及其对应的请求字段。"""

    def __init__(self, param: str, message: str):
        self.param = param
        super().__init__(f"{param}：{message}")


_FUNCTION_NAME = re.compile(r"[A-Za-z0-9_-]{1,64}")
_CHAT_OPTIONS = (
    "temperature", "top_p", "parallel_tool_calls", "service_tier", "metadata",
    "prompt_cache_key", "prompt_cache_retention", "safety_identifier", "user",
)
_REQUEST_FIELDS = frozenset(_CHAT_OPTIONS) | {
    "background", "client_metadata", "conversation", "include", "input",
    "instructions", "max_output_tokens", "model", "previous_response_id",
    "reasoning", "store", "stream", "text", "tool_choice", "tools", "truncation",
}


def _object(value, param):
    if not isinstance(value, dict):
        raise ProtocolError(param, "应为 JSON 对象。")
    return value


def _array(value, param):
    if not isinstance(value, list):
        raise ProtocolError(param, "应为数组。")
    return value


def _string(value, param, *, nonempty=False):
    if not isinstance(value, str) or (nonempty and not value):
        raise ProtocolError(param, "应为非空字符串。" if nonempty else "应为字符串。")
    return value


def _function_name(name, namespace, param):
    name = _string(name, f"{param}.name", nonempty=True)
    if namespace is not None:
        namespace = _string(namespace, f"{param}.namespace", nonempty=True)
    chat_name = name if namespace is None else f"{namespace}__{name}"
    if not _FUNCTION_NAME.fullmatch(chat_name):
        raise ProtocolError(f"{param}.name", "转换后的函数名需由 1 至 64 个字母、数字、下划线或连字符组成。")
    return chat_name, (namespace, name)


def _function_tools(value):
    tools, names = [], {}

    def add(tool, param, namespace=None, group_description=None):
        if tool.get("type") != "function":
            raise ProtocolError(f"{param}.type", "网关支持 function 工具及其 namespace 分组。")
        chat_name, original = _function_name(tool.get("name"), namespace, param)
        if chat_name in names:
            raise ProtocolError(f"{param}.name", "转换后的函数名与另一工具冲突。")
        names[chat_name] = original
        function = {"name": chat_name}
        description = tool.get("description")
        if description is not None:
            description = _string(description, f"{param}.description")
        if group_description:
            description = "\n\n".join(part for part in (group_description, description) if part)
        if description is not None:
            function["description"] = description
        if tool.get("parameters") is not None:
            function["parameters"] = _object(tool["parameters"], f"{param}.parameters")
        if tool.get("strict") is not None:
            if type(tool["strict"]) is not bool:
                raise ProtocolError(f"{param}.strict", "应为布尔值。")
            function["strict"] = tool["strict"]
        tools.append({"type": "function", "function": function})

    for index, value in enumerate(_array(value, "tools")):
        param = f"tools[{index}]"
        tool = _object(value, param)
        if tool.get("type") == "namespace":
            namespace = _string(tool.get("name"), f"{param}.name", nonempty=True)
            description = tool.get("description")
            if description is not None:
                _string(description, f"{param}.description")
            for index, value in enumerate(_array(tool.get("tools"), f"{param}.tools")):
                child = f"{param}.tools[{index}]"
                add(_object(value, child), child, namespace, description)
        else:
            add(tool, param)
    return tools, names


def _text_content(content, param, part_type):
    if isinstance(content, str):
        return content
    parts = []
    for index, value in enumerate(_array(content, param)):
        path = f"{param}[{index}]"
        part = _object(value, path)
        if part.get("type") != part_type:
            raise ProtocolError(f"{path}.type", f"此处支持 {part_type} 文本内容。")
        parts.append(_string(part.get("text"), f"{path}.text"))
    return "".join(parts)


def _assistant_message(content, param):
    if isinstance(content, str):
        return {"role": "assistant", "content": content}
    text, refusal = [], []
    for index, value in enumerate(_array(content, param)):
        path = f"{param}[{index}]"
        part = _object(value, path)
        if part.get("type") == "output_text":
            text.append(_string(part.get("text"), f"{path}.text"))
        elif part.get("type") == "refusal":
            refusal.append(_string(part.get("refusal"), f"{path}.refusal"))
        else:
            raise ProtocolError(f"{path}.type", "支持 output_text 和 refusal。")
    message = {"role": "assistant", "content": "".join(text)}
    if refusal:
        message["refusal"] = "".join(refusal)
    return message


def _chat_messages(value, instructions, names):
    messages = []
    if instructions is not None:
        messages.append({"role": "system", "content": _string(instructions, "instructions")})
    if isinstance(value, str):
        return messages + [{"role": "user", "content": value}]

    pending = {}
    for index, value in enumerate(_array(value, "input")):
        param = f"input[{index}]"
        item = _object(value, param)
        kind = item.get("type", "message")
        if item.get("status") not in (None, "completed"):
            raise ProtocolError(f"{param}.status", "历史项需处于 completed 状态。")
        if kind == "function_call":
            call_id = _string(item.get("call_id"), f"{param}.call_id", nonempty=True)
            if call_id in pending:
                raise ProtocolError(f"{param}.call_id", "同批工具调用的 call_id 重复。")
            if pending and messages[-1]["role"] == "tool":
                raise ProtocolError(param, "需先提供同批未完成的工具回执。")
            chat_name, original = _function_name(item.get("name"), item.get("namespace"), param)
            if names.setdefault(chat_name, original) != original:
                raise ProtocolError(f"{param}.name", "历史函数名转换后与另一工具冲突。")
            arguments = _string(item.get("arguments"), f"{param}.arguments")
            if not messages or messages[-1]["role"] != "assistant":
                messages.append({"role": "assistant", "content": None})
            messages[-1].setdefault("tool_calls", []).append({
                "id": call_id, "type": "function",
                "function": {"name": chat_name, "arguments": arguments},
            })
            pending[call_id] = f"{param}.call_id"
        elif kind == "function_call_output":
            call_id = _string(item.get("call_id"), f"{param}.call_id", nonempty=True)
            if call_id not in pending:
                raise ProtocolError(f"{param}.call_id", "回执需匹配该批尚未返回的函数调用。")
            del pending[call_id]
            content = _text_content(item.get("output"), f"{param}.output", "input_text")
            messages.append({"role": "tool", "tool_call_id": call_id, "content": content})
        elif kind == "message":
            if pending:
                raise ProtocolError(param, "发送新消息前需提供同批未完成的工具回执。")
            role = item.get("role")
            if role not in ("system", "developer", "user", "assistant"):
                raise ProtocolError(f"{param}.role", "支持 system、developer、user 和 assistant。")
            if role == "assistant":
                messages.append(_assistant_message(item.get("content"), f"{param}.content"))
            else:
                content = _text_content(item.get("content"), f"{param}.content", "input_text")
                messages.append({"role": role, "content": content})
        else:
            raise ProtocolError(f"{param}.type", "支持 message、function_call 和 function_call_output。")
    if pending:
        raise ProtocolError(next(iter(pending.values())), "缺少对应的 function_call_output。")
    if not messages:
        raise ProtocolError("input", "至少需要一条消息。")
    return messages


def _tool_choice(value, names):
    if value in ("auto", "none", "required"):
        return value
    choice = _object(value, "tool_choice")
    if choice.get("type") != "function":
        raise ProtocolError("tool_choice.type", "支持选择 function 工具。")
    chat_name, original = _function_name(choice.get("name"), choice.get("namespace"), "tool_choice")
    if names.get(chat_name) != original:
        raise ProtocolError("tool_choice.name", "需选择 tools 中的函数。")
    return {"type": "function", "function": {"name": chat_name}}


def _text_options(value):
    options = {}
    text = _object(value, "text")
    if text.get("verbosity") is not None:
        options["verbosity"] = text["verbosity"]
    if text.get("format") is not None:
        fmt = _object(text["format"], "text.format")
        kind = fmt.get("type")
        if kind == "json_schema":
            schema = {key: fmt[key] for key in ("name", "schema", "description", "strict") if key in fmt}
            _string(schema.get("name"), "text.format.name", nonempty=True)
            _object(schema.get("schema"), "text.format.schema")
            options["response_format"] = {"type": "json_schema", "json_schema": schema}
        elif kind in ("json_object", "text"):
            options["response_format"] = {"type": kind}
        else:
            raise ProtocolError("text.format.type", "支持 text、json_object 和 json_schema。")
    return options


def responses_to_chat(body: dict, target_model: str) -> dict:
    """转换完整的 Responses 输入记录，向 Chat Completions 请求单条流。"""
    _object(body, "body")
    for key in sorted(body.keys() - _REQUEST_FIELDS):
        if body[key] is not None:
            raise ProtocolError(key, "网关暂不支持此请求字段。")
    for key in ("conversation", "previous_response_id"):
        if body.get(key) is not None:
            raise ProtocolError(key, "请在 input 中提供完整会话记录。")
    for key in ("store", "background"):
        if body.get(key) is not None and body[key] is not False:
            raise ProtocolError(key, "网关仅接受 false。")
    if body.get("stream", True) is not True:
        raise ProtocolError("stream", "网关需要流式请求。")
    if body.get("truncation") not in (None, "disabled"):
        raise ProtocolError("truncation", "网关仅支持 disabled。")
    if body.get("include") is not None:
        for index, name in enumerate(_array(body["include"], "include")):
            if name != "reasoning.encrypted_content":
                raise ProtocolError(f"include[{index}]", "网关没有对应的 Chat Completions 输出字段。")

    tools, names = _function_tools(body["tools"] if body.get("tools") is not None else [])
    result = {
        "model": _string(target_model, "model", nonempty=True),
        "messages": _chat_messages(body.get("input"), body.get("instructions"), names.copy()),
        "stream": True,
        "stream_options": {"include_usage": True},
    }
    result.update({key: body[key] for key in _CHAT_OPTIONS if body.get(key) is not None})
    if tools:
        result["tools"] = tools
    if body.get("store") is False:
        result["store"] = False
    if body.get("tool_choice") is not None:
        result["tool_choice"] = _tool_choice(body["tool_choice"], names)
    if body.get("max_output_tokens") is not None:
        result["max_completion_tokens"] = body["max_output_tokens"]
    if body.get("reasoning") is not None:
        reasoning = _object(body["reasoning"], "reasoning")
        for key, value in reasoning.items():
            if key == "effort" or value is None or (key == "summary" and value == "auto"):
                continue
            raise ProtocolError(f"reasoning.{key}", "Chat Completions 没有对应的推理参数。")
        if reasoning.get("effort") is not None:
            result["reasoning_effort"] = _string(reasoning["effort"], "reasoning.effort", nonempty=True)
    if body.get("text") is not None:
        result.update(_text_options(body["text"]))
    return result


def _responses_usage(usage):
    if usage is None:
        return None
    usage = _object(usage, "usage")
    prompt, completion = usage.get("prompt_tokens"), usage.get("completion_tokens")
    if prompt is None or completion is None:
        return None

    def token_count(value, param, default=0):
        if value is None:
            return default
        if type(value) is not int or value < 0:
            raise ProtocolError(param, "应为非负整数。")
        return value

    prompt = token_count(prompt, "usage.prompt_tokens")
    completion = token_count(completion, "usage.completion_tokens")
    prompt_details = _object(usage.get("prompt_tokens_details") or {}, "usage.prompt_tokens_details")
    completion_details = _object(usage.get("completion_tokens_details") or {}, "usage.completion_tokens_details")
    return {
        "input_tokens": prompt,
        "input_tokens_details": {
            "cached_tokens": token_count(prompt_details.get("cached_tokens"), "usage.prompt_tokens_details.cached_tokens"),
            "cache_write_tokens": token_count(prompt_details.get("cache_write_tokens"), "usage.prompt_tokens_details.cache_write_tokens"),
        },
        "output_tokens": completion,
        "output_tokens_details": {
            "reasoning_tokens": token_count(completion_details.get("reasoning_tokens"), "usage.completion_tokens_details.reasoning_tokens"),
        },
        "total_tokens": token_count(usage.get("total_tokens"), "usage.total_tokens", prompt + completion),
    }


def _text_part(kind, text):
    if kind == "refusal":
        return {"type": "refusal", "refusal": text}
    return {"type": "output_text", "text": text, "annotations": [], "logprobs": []}


class _ResponsesStream:
    def __init__(self, response_id, model, request):
        self.sequence = 0
        self.items = []
        self.parts = {}
        self.message_index = None
        self.tools = {}
        self.call_ids = set()
        self.tool_arguments = {}
        self.names = _function_tools(request.get("tools") or [])[1] if request is not None else None
        request = request or {}
        self.usage = None
        self.finish_reason = None
        self.base = {
            "id": response_id, "object": "response", "created_at": int(time.time()), "model": model,
            "background": False, "store": False, "truncation": "disabled",
            "instructions": request.get("instructions"), "max_output_tokens": request.get("max_output_tokens"),
            "metadata": request.get("metadata") or {}, "parallel_tool_calls": request.get("parallel_tool_calls", True),
            "temperature": request.get("temperature"), "top_p": request.get("top_p"),
            "tool_choice": request.get("tool_choice") or "auto", "tools": request.get("tools") or [],
            "text": request.get("text") or {"format": {"type": "text"}},
            "reasoning": request.get("reasoning"), "previous_response_id": None,
        }

    def event(self, kind, **fields):
        data = {"type": kind, "sequence_number": self.sequence, **fields}
        self.sequence += 1
        return kind, data

    def response(self, status, output=(), *, error=None, incomplete=None):
        return {
            **self.base, "status": status, "output": list(output), "usage": self.usage,
            "error": error,
            "incomplete_details": {"reason": incomplete} if incomplete else None,
            "completed_at": int(time.time()) if status == "completed" else None,
        }

    def _new_item(self, prefix, **fields):
        index = len(self.items)
        item_id = f"{prefix}_{self.base['id'].removeprefix('resp_')}_{index}"
        item = {"id": item_id, "status": "in_progress", **fields}
        self.items.append(item)
        return index, self.event("response.output_item.added", output_index=index, item=item)

    def text_delta(self, kind, delta):
        if self.message_index is None:
            self.message_index, event = self._new_item("msg", type="message", role="assistant", content=[])
            yield event
        index = self.message_index
        position = {"item_id": self.items[index]["id"], "output_index": index}
        if kind not in self.parts:
            self.parts[kind] = len(self.parts), []
            yield self.event("response.content_part.added", **position,
                             content_index=self.parts[kind][0], part=_text_part(kind, ""))
        content_index, fragments = self.parts[kind]
        fragments.append(delta)
        details = {"logprobs": []} if kind == "output_text" else {}
        yield self.event(f"response.{kind}.delta", **position, content_index=content_index, delta=delta, **details)

    def tool_delta(self, value, param):
        tool = _object(value, param)
        upstream_index = tool.get("index")
        if type(upstream_index) is not int or upstream_index < 0:
            raise ProtocolError(f"{param}.index", "应为非负整数。")
        if tool.get("type") not in (None, "function"):
            raise ProtocolError(f"{param}.type", "支持 function 工具。")
        function = _object(tool["function"], f"{param}.function") if tool.get("function") is not None else {}
        call_id, chat_name, arguments = tool.get("id"), function.get("name"), function.get("arguments")
        if arguments is not None:
            _string(arguments, f"{param}.function.arguments")
        if upstream_index not in self.tools:
            if upstream_index != len(self.tools):
                raise ProtocolError(f"{param}.index", "首个工具分片需按 index 顺序出现。")
            call_id = _string(call_id, f"{param}.id", nonempty=True)
            chat_name = _string(chat_name, f"{param}.function.name", nonempty=True)
            if call_id in self.call_ids:
                raise ProtocolError(f"{param}.id", "同批工具调用的 ID 重复。")
            if self.names is not None and chat_name not in self.names:
                raise ProtocolError(f"{param}.function.name", "上游返回了请求中未提供的工具。")
            namespace, name = (None, chat_name) if self.names is None else self.names[chat_name]
            extra = {"namespace": namespace} if namespace is not None else {}
            index, event = self._new_item("fc", type="function_call", call_id=call_id,
                                          name=name, arguments="", **extra)
            self.call_ids.add(call_id)
            self.tools[upstream_index] = (index, chat_name)
            self.tool_arguments[index] = []
            yield event
        index, name = self.tools[upstream_index]
        item = self.items[index]
        if call_id not in (None, "", item["call_id"]) or chat_name not in (None, "", name):
            raise ProtocolError(param, "同一工具调用的 ID 和函数名应保持一致。")
        if arguments:
            self.tool_arguments[index].append(arguments)
            yield self.event("response.function_call_arguments.delta", item_id=item["id"],
                             output_index=index, delta=arguments)

    def chat_chunk(self, chunk):
        usage = _responses_usage(chunk.get("usage"))
        if usage is not None:
            self.usage = usage
        choices = _array(chunk.get("choices"), "choices")
        if not choices:
            return
        if len(choices) != 1:
            raise ProtocolError("choices", "每个数据块仅支持一个候选结果。")
        choice = _object(choices[0], "choices[0]")
        if type(choice.get("index")) is not int or choice["index"] != 0 or self.finish_reason is not None:
            raise ProtocolError("choices[0]", "上游应只发送一个候选结果，并以 finish_reason 结束。")
        delta = _object(choice.get("delta", {}), "choices[0].delta")
        if delta.get("role") not in (None, "assistant"):
            raise ProtocolError("choices[0].delta.role", "上游消息角色应为 assistant。")
        for source, kind in (("content", "output_text"), ("refusal", "refusal")):
            if delta.get(source) is not None:
                text = _string(delta[source], f"choices[0].delta.{source}")
                if text:
                    yield from self.text_delta(kind, text)
        if delta.get("function_call") is not None or delta.get("audio") is not None:
            raise ProtocolError("choices[0].delta", "支持文本、拒绝文本和 tool_calls 函数调用。")
        if delta.get("tool_calls") is not None:
            param = "choices[0].delta.tool_calls"
            for index, tool in enumerate(_array(delta["tool_calls"], param)):
                yield from self.tool_delta(tool, f"{param}[{index}]")
        reason = choice.get("finish_reason")
        if reason is not None:
            if reason not in ("stop", "tool_calls", "length", "content_filter"):
                raise ProtocolError("choices[0].finish_reason", "上游返回了未知的结束原因。")
            self.finish_reason = reason

    def output(self, status):
        parts = [_text_part(kind, "".join(fragments)) for kind, (_, fragments) in self.parts.items()]
        for index, item in enumerate(self.items):
            fields = {"content": parts} if index == self.message_index else {
                "arguments": "".join(self.tool_arguments[index]),
            }
            yield {**item, "status": status, **fields}

    def complete(self):
        output = list(self.output("completed"))
        for index, item in enumerate(output):
            position = {"item_id": item["id"], "output_index": index}
            if item["type"] == "message":
                for content_index, part in enumerate(item["content"]):
                    fields = {"refusal": part["refusal"]} if part["type"] == "refusal" else {
                        "text": part["text"], "logprobs": part["logprobs"],
                    }
                    yield self.event(f"response.{part['type']}.done", **position,
                                     content_index=content_index, **fields)
                    yield self.event("response.content_part.done", **position,
                                     content_index=content_index, part=part)
            else:
                yield self.event("response.function_call_arguments.done", **position,
                                 name=item["name"], arguments=item["arguments"])
            yield self.event("response.output_item.done", output_index=index, item=item)
        yield self.event("response.completed", response=self.response("completed", output))

    def fail(self, code, message, param=None):
        yield self.event("error", code=code, message=message, param=param)
        error = {"code": code, "message": message}
        yield self.event("response.failed", response=self.response("failed", self.output("incomplete"), error=error))


def chat_to_responses(
    chunks: Iterable[dict], *, response_id: str, model: str, request: dict | None = None,
) -> Iterator[tuple[str, dict]]:
    """将已解析的 Chat SSE 数据块转换为 Responses 事件及其 JSON 内容。"""
    stream = _ResponsesStream(response_id, model, request)
    yield stream.event("response.created", response=stream.response("in_progress"))
    yield stream.event("response.in_progress", response=stream.response("in_progress"))
    try:
        for chunk in chunks:
            _object(chunk, "chunk")
            if chunk.get("error") is not None:
                error = chunk["error"] if isinstance(chunk["error"], dict) else {"message": chunk["error"]}
                code = error.get("code")
                message = error.get("message")
                param = error.get("param")
                yield from stream.fail(
                    code if isinstance(code, str) and code else "upstream_error",
                    message if isinstance(message, str) and message else "上游服务返回错误。",
                    param if isinstance(param, str) else None,
                )
                return
            yield from stream.chat_chunk(chunk)
        reason = stream.finish_reason
        if reason is None:
            yield from stream.fail("upstream_stream_interrupted", "上游数据流结束时缺少 finish_reason。")
        elif reason in ("length", "content_filter"):
            incomplete = "max_output_tokens" if reason == "length" else "content_filter"
            yield stream.event("response.incomplete", response=stream.response(
                "incomplete", stream.output("incomplete"), incomplete=incomplete,
            ))
        elif (reason == "tool_calls") != bool(stream.tools):
            raise ProtocolError("choices[0].finish_reason", "工具调用内容与结束原因不一致。")
        else:
            yield from stream.complete()
    except ProtocolError as error:
        yield from stream.fail("invalid_upstream_stream", str(error), error.param)
