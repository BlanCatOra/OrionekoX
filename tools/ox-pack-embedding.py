#!/usr/bin/env python3
"""打包与 BGE 中文模型兼容的 Ox 本地向量模型。"""

import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import re
import zipfile

import onnx
from google.protobuf.message import DecodeError
from onnx import TensorProto, helper

GRAPH = "model_quantized.onnx"
TOKENIZER = "tokenizer.json"
TOKENIZER_REVISION = "7999e1d3359715c523056ef9478215996d62a620"
TOKENIZER_SHA256 = "48cea5d44424912a6fd1ea647bf4fe50b55ab8b1e5879c3275f80e339e8fae26"
GRAPH_LIMIT = 25 * 1024 * 1024
ARCHIVE_LIMIT = 26 * 1024 * 1024
DIMENSION = 512
INPUTS = {"input_ids", "attention_mask", "token_type_ids"}
CONTROL = re.compile(r"[\u0000-\u001f\u007f-\u009f\u2028-\u202e\u2066-\u2069]")


def metadata(data):
    return {"bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()}


def tensors(message):
    if isinstance(message, TensorProto):
        yield message
        return
    for field, value in message.ListFields():
        if field.message_type is None:
            continue
        for nested in value if field.is_repeated else (value,):
            yield from tensors(nested)


def load_graph(source):
    if source.stat().st_size > GRAPH_LIMIT:
        raise ValueError("ONNX 图超过 25 MiB")
    model = onnx.load_model(source, load_external_data=False)

    # 按张量声明的范围读取同目录权重，在包内存为一个 ONNX 文件。
    folder = source.parent.resolve()
    total = source.stat().st_size
    for tensor in tensors(model):
        if tensor.data_location != TensorProto.EXTERNAL:
            continue
        info = onnx.external_data_helper.ExternalDataInfo(tensor)
        if (
            not info.location
            or Path(info.location).name != info.location
            or "\\" in info.location
            or info.location in {".", ".."}
        ):
            raise ValueError("外部权重需与 ONNX 图放在同一目录")
        weights = (folder / info.location).resolve(strict=True)
        if weights.parent != folder or not weights.is_file():
            raise ValueError("外部权重需与 ONNX 图放在同一目录")
        size = weights.stat().st_size
        offset = info.offset or 0
        length = size - offset if info.length is None else info.length
        total += length
        if offset < 0 or length <= 0 or offset + length > size or total > GRAPH_LIMIT:
            raise ValueError("外部权重范围无效或合并后超过 25 MiB")
        with weights.open("rb") as stream:
            stream.seek(offset)
            data = stream.read(length)
        if len(data) != length:
            raise ValueError("外部权重在读取时发生变化")
        tensor.raw_data = data
        tensor.ClearField("external_data")
        tensor.data_location = TensorProto.DEFAULT
    return model


def dimensions(value, dtype, rank):
    tensor = value.type.tensor_type
    shape = tensor.shape.dim
    if tensor.elem_type != dtype or len(shape) != rank:
        raise ValueError(f"ONNX 张量 {value.name} 的类型或形状无效")
    return [dim.dim_value or dim.dim_param or None for dim in shape]


def check_layout(model):
    graph = model.graph
    if {item.name for item in graph.input} != INPUTS:
        raise ValueError("ONNX 输入需包含 input_ids、attention_mask 和 token_type_ids")
    for item in graph.input:
        batch, tokens = dimensions(item, TensorProto.INT64, 2)
        if (isinstance(batch, int) and batch != 1) or isinstance(tokens, int):
            raise ValueError("ONNX 输入需支持单条文本与可变长度")
    if not any(tensor.data_type in (TensorProto.INT8, TensorProto.UINT8) for tensor in tensors(model)):
        raise ValueError("请先将模型量化为 INT8")


def add_sentence_output(model):
    graph = model.graph
    outputs = {item.name: item for item in graph.output}
    if embedding := outputs.get("sentence_embedding"):
        _, size = dimensions(embedding, TensorProto.FLOAT, 2)
        if size != DIMENSION:
            raise ValueError("sentence_embedding 需为 512 维")
        return

    hidden = outputs.get("last_hidden_state")
    if hidden is None:
        raise ValueError("ONNX 图需提供 last_hidden_state 或 sentence_embedding")
    batch, _, size = dimensions(hidden, TensorProto.FLOAT, 3)
    if size != DIMENSION:
        raise ValueError("last_hidden_state 需为 512 维")
    taken = {item.name for item in (*graph.input, *graph.initializer, *graph.output)}
    taken.update(name for node in graph.node for name in node.output)
    if taken.intersection({"ox_cls_index", "ox_cls_vector", "sentence_embedding"}):
        raise ValueError("ONNX 图含同名张量，无法添加句向量输出")
    graph.initializer.append(helper.make_tensor("ox_cls_index", TensorProto.INT64, [], [0]))
    graph.node.extend([
        helper.make_node("Gather", [hidden.name, "ox_cls_index"], ["ox_cls_vector"], axis=1),
        helper.make_node(
            "LpNormalization", ["ox_cls_vector"], ["sentence_embedding"], axis=-1, p=2
        ),
    ])
    graph.output.append(
        helper.make_tensor_value_info("sentence_embedding", TensorProto.FLOAT, [batch, DIMENSION])
    )


def pack(source, tokenizer_path, name):
    if not 1 <= len(name.encode("utf-16-le")) // 2 <= 80 or CONTROL.search(name):
        raise ValueError("模型名称需包含 1 到 80 个字符")
    if tokenizer_path.stat().st_size != 439125:
        raise ValueError("请选择官方 BGE 中文模型的 tokenizer.json")
    tokenizer = tokenizer_path.read_bytes()
    tokenizer_info = metadata(tokenizer)
    if tokenizer_info["sha256"] != TOKENIZER_SHA256:
        raise ValueError("请选择官方 BGE 中文模型的 tokenizer.json")

    model = load_graph(source)
    check_layout(model)
    add_sentence_output(model)
    onnx.checker.check_model(model)
    graph = model.SerializeToString()
    if len(graph) > GRAPH_LIMIT:
        raise ValueError("合并后的 ONNX 图超过 25 MiB")

    manifest = {
        "schema": 1,
        "name": name,
        "base": "bge-small-zh-v1.5",
        "tokenizerRevision": TOKENIZER_REVISION,
        "graphFormat": "onnx-int8",
        "dimension": DIMENSION,
        "maxTokens": 512,
        "pooling": "cls",
        "files": {GRAPH: metadata(graph), TOKENIZER: tokenizer_info},
    }
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w", zipfile.ZIP_DEFLATED) as archive:
        archive.writestr("manifest.json", json.dumps(manifest, ensure_ascii=False) + "\n")
        archive.writestr(GRAPH, graph)
        archive.writestr(TOKENIZER, tokenizer)
    if buffer.tell() > ARCHIVE_LIMIT:
        raise ValueError("模型 ZIP 超过 26 MiB")
    return buffer.getvalue()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", required=True, type=Path)
    parser.add_argument("--tokenizer", required=True, type=Path)
    parser.add_argument("--name", required=True)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    try:
        archive = pack(args.model, args.tokenizer, args.name.strip())
        output = args.output.open("xb")
        try:
            with output:
                output.write(archive)
                output.flush()
                os.fsync(output.fileno())
        except OSError:
            args.output.unlink()
            raise
    except (OSError, ValueError, DecodeError, onnx.checker.ValidationError) as error:
        parser.exit(1, f"{error}\n")
    print(args.output)


if __name__ == "__main__":
    main()
