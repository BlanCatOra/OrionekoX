import 'dart:io';
import 'dart:typed_data';

import 'package:ox_cpu_embedding/ox_cpu_embedding.dart';

/// 在后台 isolate 内串行运行已校验的 SigLIP 2 模型。
final class OxWorkspaceVisionEncoder {
  /// 使用已安装模型的目录，在首次调用时加载各自的模型会话。
  OxWorkspaceVisionEncoder.open(this._directory);

  static const dimension = OxCpuSiglip2Session.dimension;

  final String _directory;
  OxSiglip2Tokenizer? _tokenizer;
  OxCpuSiglip2Session? _text;
  OxCpuSiglip2Session? _image;
  bool _closed = false;

  Float32List embedText(String query) {
    _checkOpen();
    final tokenizer = _tokenizer ??= OxSiglip2Tokenizer.fromFile(
      File(_modelFile('tokenizer.model')),
    );
    final session = _text ??= OxCpuSiglip2Session.openText(
      _modelFile('text_model_quantized.onnx'),
    );
    return session.embedTokens(tokenizer.encode(query));
  }

  /// 接收 CHW 排列的 224 × 224 RGB 像素，值域为 [-1, 1]。
  Float32List embedImage(Float32List pixels) {
    _checkOpen();
    if (pixels.length != OxCpuSiglip2Session.pixelCount) {
      throw ArgumentError.value(
        pixels.length,
        'pixels.length',
        '需要 3 × 224 × 224 个像素值。',
      );
    }
    final session = _image ??= OxCpuSiglip2Session.openImage(
      _modelFile('vision_model_quantized.onnx'),
    );
    return session.embedPixels(pixels);
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _image?.close();
    _text?.close();
    _image = null;
    _text = null;
    _tokenizer = null;
  }

  void _checkOpen() {
    if (_closed) throw StateError('图片检索编码器已关闭。');
  }

  String _modelFile(String name) => '$_directory${Platform.pathSeparator}$name';
}
