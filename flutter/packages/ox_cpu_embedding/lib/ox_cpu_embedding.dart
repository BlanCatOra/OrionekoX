@DefaultAsset('package:ox_cpu_embedding/ox_cpu_embedding.dart')
library;

import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'src/ox_siglip2_tokenizer.dart';

export 'src/ox_siglip2_tokenizer.dart' show OxSiglip2Tokenizer;

@Native<Int64 Function(Pointer<Utf8>)>(symbol: 'ox_embedding_free_space')
external int _freeSpace(Pointer<Utf8> path);
@Native<Int Function(Pointer<Utf8>)>(symbol: 'ox_embedding_sync_path')
external int _syncPath(Pointer<Utf8> path);
@Native<Pointer<Utf8> Function()>(symbol: 'ox_embedding_runtime')
external Pointer<Utf8> _runtime();
@Native<Pointer<Void> Function(Pointer<Utf8>, Pointer<Uint8>, Size)>(
  symbol: 'ox_embedding_open',
)
external Pointer<Void> _open(
  Pointer<Utf8> path,
  Pointer<Uint8> error,
  int size,
);
@Native<Pointer<Void> Function(Pointer<Utf8>, Pointer<Uint8>, Size)>(
  symbol: 'ox_embedding_open_granite',
)
external Pointer<Void> _openGranite(
  Pointer<Utf8> path,
  Pointer<Uint8> error,
  int size,
);
@Native<Pointer<Void> Function(Pointer<Uint8>, Size, Pointer<Uint8>, Size)>(
  symbol: 'ox_embedding_open_bytes',
)
external Pointer<Void> _openBytes(
  Pointer<Uint8> bytes,
  int length,
  Pointer<Uint8> error,
  int size,
);
@Native<
  Int Function(
    Pointer<Void>,
    Pointer<Int64>,
    Size,
    Pointer<Float>,
    Pointer<Uint8>,
    Size,
  )
>(symbol: 'ox_embedding_run')
external int _run(
  Pointer<Void> model,
  Pointer<Int64> tokens,
  int length,
  Pointer<Float> result,
  Pointer<Uint8> error,
  int size,
);
@Native<Void Function(Pointer<Void>)>(symbol: 'ox_embedding_close')
external void _close(Pointer<Void> model);

@Native<Pointer<Void> Function(Pointer<Utf8>, Int, Pointer<Uint8>, Size)>(
  symbol: 'ox_embedding_open_siglip2',
)
external Pointer<Void> _openSiglip2(
  Pointer<Utf8> path,
  int image,
  Pointer<Uint8> error,
  int size,
);
@Native<
  Int Function(
    Pointer<Void>,
    Pointer<Void>,
    Size,
    Pointer<Float>,
    Pointer<Uint8>,
    Size,
  )
>(symbol: 'ox_embedding_run_siglip2')
external int _runSiglip2(
  Pointer<Void> model,
  Pointer<Void> input,
  int length,
  Pointer<Float> result,
  Pointer<Uint8> error,
  int size,
);

final _cleanup = NativeFinalizer(
  Native.addressOf<NativeFunction<Void Function(Pointer<Void>)>>(_close),
);

final class OxCpuEmbeddingSession implements Finalizable {
  OxCpuEmbeddingSession._(this._pointer, this.outputDimension) {
    _cleanup.attach(this, _pointer, detach: this);
  }
  static const dimension = 512;
  static const graniteDimension = 384;
  static const maxTokens = 512;
  final int outputDimension;
  Pointer<Void> _pointer;

  static int? freeSpace(String path) {
    if (!Platform.isAndroid && !Platform.isLinux) return null;
    try {
      final bytes = using(
        (arena) => _freeSpace(path.toNativeUtf8(allocator: arena)),
      );
      return bytes >= 0 ? bytes : null;
    } on ArgumentError {
      return null;
    }
  }

  static void syncPath(String path) {
    final error = using(
      (arena) => _syncPath(path.toNativeUtf8(allocator: arena)),
    );
    if (error != 0) {
      throw FileSystemException('模型文件未能同步', path, OSError('', error));
    }
  }

  static String? get runtimeVersion {
    if (!Platform.isAndroid && !Platform.isLinux) return null;
    try {
      final version = _runtime();
      return version == nullptr ? null : version.toDartString();
    } on ArgumentError {
      return null;
    }
  }

  factory OxCpuEmbeddingSession.open(String modelPath) => using((arena) {
    final error = arena<Uint8>(512);
    final handle = _open(modelPath.toNativeUtf8(allocator: arena), error, 512);
    if (handle == nullptr) throw StateError(error.cast<Utf8>().toDartString());
    return OxCpuEmbeddingSession._(handle, dimension);
  });

  factory OxCpuEmbeddingSession.openGranite(String modelPath) => using((arena) {
    final error = arena<Uint8>(512);
    final handle = _openGranite(
      modelPath.toNativeUtf8(allocator: arena),
      error,
      512,
    );
    if (handle == nullptr) throw StateError(error.cast<Utf8>().toDartString());
    return OxCpuEmbeddingSession._(handle, graniteDimension);
  });

  factory OxCpuEmbeddingSession.openBytes(Uint8List graph) => using((arena) {
    final input = arena<Uint8>(graph.length);
    input.asTypedList(graph.length).setAll(0, graph);
    final error = arena<Uint8>(512);
    final handle = _openBytes(input, graph.length, error, 512);
    if (handle == nullptr) throw StateError(error.cast<Utf8>().toDartString());
    return OxCpuEmbeddingSession._(handle, dimension);
  });

  Float32List embed(List<int> tokens) {
    if (_pointer == nullptr) throw StateError('模型会话已关闭。');
    if (tokens.isEmpty || tokens.length > maxTokens) {
      throw RangeError.range(tokens.length, 1, maxTokens);
    }
    return using((arena) {
      final ids = arena<Int64>(tokens.length);
      ids.asTypedList(tokens.length).setAll(0, tokens);
      final values = arena<Float>(outputDimension);
      final error = arena<Uint8>(512);
      if (_run(_pointer, ids, tokens.length, values, error, 512) == 0) {
        throw StateError(error.cast<Utf8>().toDartString());
      }
      return Float32List.fromList(values.asTypedList(outputDimension));
    });
  }

  void close() {
    if (_pointer == nullptr) return;
    _cleanup.detach(this);
    _close(_pointer);
    _pointer = nullptr;
  }
}

/// SigLIP 2 Base Patch16 224 的单个 CPU 模型会话。
final class OxCpuSiglip2Session implements Finalizable {
  OxCpuSiglip2Session._(this._pointer, this._image) {
    _cleanup.attach(this, _pointer, detach: this);
  }

  factory OxCpuSiglip2Session.openText(String modelPath) =>
      _openModel(modelPath, image: false);

  factory OxCpuSiglip2Session.openImage(String modelPath) =>
      _openModel(modelPath, image: true);

  static const dimension = 768;
  static const imageSize = 224;
  static const pixelCount = 3 * imageSize * imageSize;
  static const _errorSize = 512;

  final bool _image;
  Pointer<Void> _pointer;

  static OxCpuSiglip2Session _openModel(
    String modelPath, {
    required bool image,
  }) => using((arena) {
    final error = arena<Uint8>(_errorSize);
    final handle = _openSiglip2(
      modelPath.toNativeUtf8(allocator: arena),
      image ? 1 : 0,
      error,
      _errorSize,
    );
    if (handle == nullptr) throw StateError(error.cast<Utf8>().toDartString());
    return OxCpuSiglip2Session._(handle, image);
  });

  Float32List embedTokens(Int64List tokens) {
    if (_image) throw StateError('图像模型需要像素输入。');
    RangeError.checkValueInInterval(
      tokens.length,
      OxSiglip2Tokenizer.tokenCount,
      OxSiglip2Tokenizer.tokenCount,
      'tokens.length',
    );
    return using((arena) {
      final ids = arena<Int64>(tokens.length);
      ids.asTypedList(tokens.length).setAll(0, tokens);
      return _embed(ids.cast(), tokens.length, arena);
    });
  }

  Float32List embedPixels(Float32List pixels) {
    if (!_image) throw StateError('文本模型需要 token 输入。');
    RangeError.checkValueInInterval(
      pixels.length,
      pixelCount,
      pixelCount,
      'pixels.length',
    );
    return using((arena) {
      final values = arena<Float>(pixels.length);
      values.asTypedList(pixels.length).setAll(0, pixels);
      return _embed(values.cast(), pixels.length, arena);
    });
  }

  Float32List _embed(Pointer<Void> input, int length, Arena arena) {
    if (_pointer == nullptr) throw StateError('模型会话已关闭。');
    final values = arena<Float>(dimension);
    final error = arena<Uint8>(_errorSize);
    if (_runSiglip2(_pointer, input, length, values, error, _errorSize) == 0) {
      throw StateError(error.cast<Utf8>().toDartString());
    }
    return Float32List.fromList(values.asTypedList(dimension));
  }

  void close() {
    if (_pointer == nullptr) return;
    _cleanup.detach(this);
    _close(_pointer);
    _pointer = nullptr;
  }
}
