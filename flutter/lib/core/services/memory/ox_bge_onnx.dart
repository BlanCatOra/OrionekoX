import 'dart:convert';
import 'dart:typed_data';

/// 检查交给 ONNX Runtime 的自定义图只含内置推理算子和包内权重。
void verifyBgeOnnx(Uint8List bytes) {
  final model = _Fields(bytes, 0, bytes.length);
  var hasGraph = false;
  while (model.next()) {
    switch (model.number) {
      case 7: // ModelProto.graph
        if (hasGraph) throw _invalidGraph;
        _verifyGraph(model.message());
        hasGraph = true;
      case 20 || 25: // ModelProto.training_info, functions
        throw const FormatException('模型需要导出为普通 ONNX 推理图。');
    }
  }
  if (!hasGraph) throw _invalidGraph;
}

void _verifyGraph(_Fields graph) {
  var hasQuantizedWeights = false;
  while (graph.next()) {
    switch (graph.number) {
      case 1: // GraphProto.node
        hasQuantizedWeights =
            _verifyNode(graph.message()) || hasQuantizedWeights;
      case 5: // GraphProto.initializer
        hasQuantizedWeights =
            _verifyTensor(graph.message()) || hasQuantizedWeights;
      case 15: // GraphProto.sparse_initializer
        throw const FormatException('此模型格式仅支持普通张量。');
    }
  }
  if (!hasQuantizedWeights) {
    throw const FormatException('ONNX 图中缺少内嵌的 8 位量化权重。');
  }
}

const _bertContribOps = {
  'Attention',
  'BiasGelu',
  'BiasSoftmax',
  'DynamicQuantizeMatMul',
  'EmbedLayerNormalization',
  'FastGelu',
  'FusedMatMul',
  'Gelu',
  'MatMulIntegerToFloat',
  'MultiHeadAttention',
  'QAttention',
  'QGemm',
  'QuickGelu',
  'SkipLayerNormalization',
};

bool _verifyNode(_Fields node) {
  var domain = '', op = '';
  var hasQuantizedWeights = false;
  while (node.next()) {
    switch (node.number) {
      case 4: // NodeProto.op_type
        op = node.string();
      case 5: // NodeProto.attribute
        hasQuantizedWeights =
            _verifyAttribute(node.message()) || hasQuantizedWeights;
      case 7: // NodeProto.domain
        domain = node.string();
    }
  }
  if (domain.isEmpty || domain == 'ai.onnx') return hasQuantizedWeights;
  if (domain == 'com.microsoft' && _bertContribOps.contains(op)) {
    return hasQuantizedWeights;
  }
  throw const FormatException('ONNX 图包含此模型格式不支持的算子。');
}

bool _verifyAttribute(_Fields attribute) {
  var hasQuantizedWeights = false;
  while (attribute.next()) {
    switch (attribute.number) {
      case 5 || 10: // AttributeProto.t, tensors
        hasQuantizedWeights =
            _verifyTensor(attribute.message()) || hasQuantizedWeights;
      case 6 || 11 || 22 || 23: // g, graphs, sparse_tensor, sparse_tensors
        throw const FormatException('此模型格式仅支持单个推理图和普通张量。');
    }
  }
  return hasQuantizedWeights;
}

bool _verifyTensor(_Fields tensor) {
  var dataType = 0;
  var dataLength = 0;
  while (tensor.next()) {
    switch (tensor.number) {
      case 2: // TensorProto.data_type
        dataType = tensor.integer();
      case 5: // TensorProto.int32_data，支持打包和逐项编码。
        dataLength += tensor.wire == 0 ? 1 : tensor.length;
      case 9: // TensorProto.raw_data
        dataLength += tensor.length;
      case 13: // TensorProto.external_data
        throw _externalWeights;
      case 14: // TensorProto.data_location
        if (tensor.integer() != 0) throw _externalWeights;
    }
  }
  return (dataType == 2 || dataType == 3) && dataLength > 1;
}

const _invalidGraph = FormatException('ONNX 图格式无效。');
const _externalWeights = FormatException('请将 ONNX 的权重写入图文件，再重新打包。');

/// 遍历 Protobuf 字段，直接跳过张量的数据区。
class _Fields {
  _Fields(this._bytes, this._offset, this._end);

  final Uint8List _bytes;
  final int _end;
  int _offset;
  int number = 0, wire = 0;
  int _start = 0, _size = 0, _value = 0;

  bool next() {
    if (_offset == _end) return false;
    final tag = _varint();
    if (tag < 8 || tag > 0xffffffff) throw _invalidGraph;
    number = tag >> 3;
    wire = tag & 7;
    _size = switch (wire) {
      0 => 0,
      1 => 8,
      2 => _varint(),
      5 => 4,
      _ => throw _invalidGraph,
    };
    if (_size < 0 || _size > _end - _offset) throw _invalidGraph;
    _start = _offset;
    _offset += _size;
    if (wire == 0) _value = _varint();
    return true;
  }

  int _varint() {
    var value = 0;
    for (var shift = 0; shift < 64 && _offset < _end; shift += 7) {
      final byte = _bytes[_offset++];
      if (shift == 63 && byte > 1) throw _invalidGraph;
      value |= (byte & 127) << shift;
      if (byte < 128) return value;
    }
    throw _invalidGraph;
  }

  int integer() => wire == 0 ? _value : throw _invalidGraph;
  int get length => wire == 2 ? _size : throw _invalidGraph;
  String string() =>
      utf8.decode(Uint8List.sublistView(_bytes, _start, _start + length));
  _Fields message() => _Fields(_bytes, _start, _start + length);
}
