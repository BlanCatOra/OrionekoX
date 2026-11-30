import 'dart:ffi';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

const _libraryName = 'liboxworkspacearchive.so';
const _maxFileBytes = 128 * 1024 * 1024;
const _maxExpandedBytes = 32 * 1024 * 1024;
const _maxTimeoutMs = 30000;
const _maxNameBytes = 2048;
const _maxEntries = 8192;
const _chunkBytes = 64 * 1024;

enum OxNativeArchiveFormat {
  sevenZip(1),
  rar(2);

  const OxNativeArchiveFormat(this._native);

  final int _native;
}

enum OxNativeArchiveEntryKind { regular, directory, other }

enum OxNativeArchiveError {
  arguments('归档读取参数无效。'),
  format('文件内容与所选的 7z 或 RAR 归档格式不符。'),
  changed('本机文件已更改，请重新选择附件。'),
  limit('归档大小、成员数量或读取时间超过上限。'),
  encrypted('归档已加密，请解密后重新导入。'),
  split('检测到分卷归档，请重新打包为单卷文件。'),
  unsupported('当前版本无法读取归档使用的压缩方式。'),
  corrupt('归档已损坏，请检查文件。'),
  name('归档成员名称编码无效或长度超出上限。'),
  incomplete('归档内容不完整，请重新获取文件。'),
  unavailable('当前版本没有可用的 7z/RAR 读取组件。'),
  closed('归档读取器已关闭。'),
  noCurrentFile('请先定位可读取的普通归档成员。');

  const OxNativeArchiveError(this.message);

  final String message;

  static OxNativeArchiveError _fromStatus(int status) => switch (status) {
    -1 => arguments,
    -2 => format,
    -3 => changed,
    -4 => limit,
    -5 => encrypted,
    -6 => split,
    -7 => unsupported,
    -9 => name,
    -10 => incomplete,
    _ => corrupt,
  };
}

final class OxNativeArchiveException extends FormatException {
  OxNativeArchiveException(this.code) : super(code.message);

  final OxNativeArchiveError code;
}

final class OxNativeArchiveEntry {
  const OxNativeArchiveEntry._({
    required this.ordinal,
    required this.kind,
    required this.size,
    required this.name,
  });

  final int ordinal;
  final OxNativeArchiveEntryKind kind;
  final int size;
  final String name;
}

/// 在同一 isolate 内顺序读取原件。调用方在 finally 中关闭读取器。
final class OxNativeArchive {
  OxNativeArchive._(this._api, this._handle, this._input, this._byteBudget);

  final _ArchiveBindings _api;
  Pointer<_NativeArchive> _handle;
  final Pointer<Uint8> _input;
  final int _byteBudget;
  OxNativeArchiveEntry? _current;
  int _declaredBytes = 0;
  int _nextOrdinal = 0;
  bool _eof = false;

  /// [path] 由调用方确认为受管原件的绝对规范路径。
  /// [libraryPath] 为测试提供可信共享库的绝对路径。
  static OxNativeArchive openPath(
    String path, {
    required int expectedBytes,
    required OxNativeArchiveFormat format,
    required int byteBudget,
    required int timeoutMs,
    String? libraryPath,
  }) {
    _checkBounds(expectedBytes, _maxFileBytes, byteBudget, timeoutMs);
    if (!path.startsWith('/') ||
        path.length >= 4096 ||
        path.contains('\u0000')) {
      throw OxNativeArchiveException(OxNativeArchiveError.arguments);
    }
    final api = _ArchiveBindings.load(libraryPath);
    return using((arena) {
      final nativePath = path.toNativeUtf8(allocator: arena);
      return _open(
        api,
        byteBudget,
        nullptr,
        (out) => api.openPath(
          nativePath,
          expectedBytes,
          format._native,
          byteBudget,
          timeoutMs,
          out,
        ),
      );
    });
  }

  /// 将归档成员复制到原生缓冲区，让 C 读取器在关闭前借用它。
  static OxNativeArchive openBytes(
    Uint8List bytes, {
    required OxNativeArchiveFormat format,
    required int byteBudget,
    required int timeoutMs,
    String? libraryPath,
  }) {
    _checkBounds(bytes.length, _maxExpandedBytes, byteBudget, timeoutMs);
    final api = _ArchiveBindings.load(libraryPath);
    final input = malloc<Uint8>(bytes.length);
    try {
      input.asTypedList(bytes.length).setAll(0, bytes);
      return _open(
        api,
        byteBudget,
        input,
        (out) => api.openBytes(
          input,
          bytes.length,
          format._native,
          byteBudget,
          timeoutMs,
          out,
        ),
      );
    } catch (_) {
      malloc.free(input);
      rethrow;
    }
  }

  static void _checkBounds(int length, int limit, int budget, int timeoutMs) {
    if (length <= 0 || budget <= 0 || timeoutMs <= 0) {
      throw OxNativeArchiveException(OxNativeArchiveError.arguments);
    }
    if (length > limit ||
        budget > _maxExpandedBytes ||
        timeoutMs > _maxTimeoutMs) {
      throw OxNativeArchiveException(OxNativeArchiveError.limit);
    }
  }

  static OxNativeArchive _open(
    _ArchiveBindings api,
    int byteBudget,
    Pointer<Uint8> input,
    int Function(Pointer<Pointer<_NativeArchive>>) call,
  ) => using((arena) {
    final out = arena<Pointer<_NativeArchive>>();
    var transferred = false;
    try {
      _checkStatus(call(out));
      if (out.value == nullptr) {
        throw OxNativeArchiveException(OxNativeArchiveError.corrupt);
      }
      final reader = OxNativeArchive._(api, out.value, input, byteBudget);
      transferred = true;
      return reader;
    } finally {
      if (!transferred && out.value != nullptr) api.close(out.value);
    }
  });

  Pointer<_NativeArchive> get _openHandle {
    if (_handle == nullptr) {
      throw OxNativeArchiveException(OxNativeArchiveError.closed);
    }
    return _handle;
  }

  /// 返回成员元数据的独立副本。原生读取器在首次到达 EOF 时核对原件。
  OxNativeArchiveEntry? next() {
    final handle = _openHandle;
    _current = null;
    if (_eof) return null;
    final found = using((arena) {
      final out = arena<_NativeEntry>();
      final status = _api.next(handle, out);
      if (status == 1) return null;
      _checkStatus(status);
      final entry = out.ref;
      if (entry.ordinal != _nextOrdinal ||
          entry.ordinal >= _maxEntries ||
          entry.size < 0 ||
          entry.size > _byteBudget - _declaredBytes) {
        throw OxNativeArchiveException(OxNativeArchiveError.corrupt);
      }
      final kind = switch (entry.kind) {
        1 => OxNativeArchiveEntryKind.regular,
        2 => OxNativeArchiveEntryKind.directory,
        3 => OxNativeArchiveEntryKind.other,
        _ => throw OxNativeArchiveException(OxNativeArchiveError.corrupt),
      };
      if (entry.path == nullptr ||
          entry.pathBytes == 0 ||
          entry.pathBytes > _maxNameBytes) {
        throw OxNativeArchiveException(OxNativeArchiveError.name);
      }
      final String name;
      try {
        name = entry.path.toDartString(length: entry.pathBytes);
      } on FormatException {
        throw OxNativeArchiveException(OxNativeArchiveError.name);
      }
      if (name.isEmpty || name.contains('\u0000')) {
        throw OxNativeArchiveException(OxNativeArchiveError.name);
      }
      return OxNativeArchiveEntry._(
        ordinal: entry.ordinal,
        kind: kind,
        size: entry.size,
        name: name,
      );
    });
    if (found == null) {
      _eof = true;
      return null;
    }
    _nextOrdinal++;
    _declaredBytes += found.size;
    return _current = found;
  }

  /// 读取当前普通成员一次。分配正文前核对调用方额度，读取后核对成员结束。
  Uint8List readCurrent({int? byteBudget}) {
    final handle = _openHandle;
    final entry = _current;
    if (entry == null || entry.kind != OxNativeArchiveEntryKind.regular) {
      throw OxNativeArchiveException(OxNativeArchiveError.noCurrentFile);
    }
    final budget = byteBudget ?? _byteBudget;
    if (budget < 0) {
      throw OxNativeArchiveException(OxNativeArchiveError.arguments);
    }
    if (entry.size > budget) {
      throw OxNativeArchiveException(OxNativeArchiveError.limit);
    }
    _current = null;
    final capacity = entry.size.clamp(1, _chunkBytes);
    final bytes = Uint8List(entry.size);
    return using((arena) {
      final chunk = arena<Uint8>(capacity);
      final count = arena<Uint32>();
      var offset = 0;
      while (offset < bytes.length) {
        final wanted = math.min(capacity, bytes.length - offset);
        _checkStatus(_api.read(handle, chunk, wanted, count));
        final length = count.value;
        if (length == 0 || length > wanted) {
          throw OxNativeArchiveException(OxNativeArchiveError.corrupt);
        }
        bytes.setRange(offset, offset + length, chunk.asTypedList(length));
        offset += length;
      }
      _checkStatus(_api.read(handle, chunk, 1, count));
      if (count.value != 0) {
        throw OxNativeArchiveException(OxNativeArchiveError.corrupt);
      }
      return bytes;
    });
  }

  /// 核对提前结束的扫描。原生读取失败后仍可重新核对原件身份。
  void verifySource() => _checkStatus(_api.checkSource(_openHandle));

  void close() {
    final handle = _handle;
    if (handle == nullptr) return;
    _handle = nullptr;
    _current = null;
    try {
      _api.close(handle);
    } finally {
      if (_input != nullptr) malloc.free(_input);
    }
  }
}

void _checkStatus(int status) {
  if (status != 0) {
    throw OxNativeArchiveException(OxNativeArchiveError._fromStatus(status));
  }
}

final class _NativeArchive extends Opaque {}

final class _NativeEntry extends Struct {
  @Uint32()
  external int ordinal;

  @Uint32()
  external int kind;

  @Uint64()
  external int size;

  external Pointer<Utf8> path;

  @Uint32()
  external int pathBytes;
}

typedef _OpenPathNative = Int32 Function(
  Pointer<Utf8>,
  Uint64,
  Uint32,
  Uint64,
  Uint32,
  Pointer<Pointer<_NativeArchive>>,
);
typedef _OpenPath = int Function(
  Pointer<Utf8>,
  int,
  int,
  int,
  int,
  Pointer<Pointer<_NativeArchive>>,
);
typedef _OpenBytesNative = Int32 Function(
  Pointer<Uint8>,
  Uint64,
  Uint32,
  Uint64,
  Uint32,
  Pointer<Pointer<_NativeArchive>>,
);
typedef _OpenBytes = int Function(
  Pointer<Uint8>,
  int,
  int,
  int,
  int,
  Pointer<Pointer<_NativeArchive>>,
);
typedef _NextNative = Int32 Function(
  Pointer<_NativeArchive>,
  Pointer<_NativeEntry>,
);
typedef _Next = int Function(Pointer<_NativeArchive>, Pointer<_NativeEntry>);
typedef _ReadNative = Int32 Function(
  Pointer<_NativeArchive>,
  Pointer<Uint8>,
  Uint32,
  Pointer<Uint32>,
);
typedef _Read = int Function(
  Pointer<_NativeArchive>,
  Pointer<Uint8>,
  int,
  Pointer<Uint32>,
);
typedef _CheckSourceNative = Int32 Function(Pointer<_NativeArchive>);
typedef _CheckSource = int Function(Pointer<_NativeArchive>);
typedef _CloseNative = Void Function(Pointer<_NativeArchive>);
typedef _Close = void Function(Pointer<_NativeArchive>);

final class _ArchiveBindings {
  _ArchiveBindings(DynamicLibrary library)
    : openPath = library.lookupFunction<_OpenPathNative, _OpenPath>(
        'ox_ar_open_path',
      ),
      openBytes = library.lookupFunction<_OpenBytesNative, _OpenBytes>(
        'ox_ar_open_bytes',
      ),
      next = library.lookupFunction<_NextNative, _Next>('ox_ar_next'),
      read = library.lookupFunction<_ReadNative, _Read>('ox_ar_read'),
      checkSource = library.lookupFunction<_CheckSourceNative, _CheckSource>(
        'ox_ar_check_source',
      ),
      close = library.lookupFunction<_CloseNative, _Close>('ox_ar_close');

  final _OpenPath openPath;
  final _OpenBytes openBytes;
  final _Next next;
  final _Read read;
  final _CheckSource checkSource;
  final _Close close;

  static final _cache = <String, _ArchiveBindings>{};

  static _ArchiveBindings load(String? libraryPath) {
    if (!Platform.isAndroid && !Platform.isLinux) {
      throw OxNativeArchiveException(OxNativeArchiveError.unavailable);
    }
    if (libraryPath != null &&
        (!libraryPath.startsWith('/') || libraryPath.contains('\u0000'))) {
      throw OxNativeArchiveException(OxNativeArchiveError.arguments);
    }
    final path =
        libraryPath ??
        (Platform.isAndroid
            ? _libraryName
            : '${File(Platform.resolvedExecutable).parent.path}/lib/$_libraryName');
    return _cache.putIfAbsent(path, () {
      DynamicLibrary? library;
      try {
        library = DynamicLibrary.open(path);
        return _ArchiveBindings(library);
      } on ArgumentError {
        library?.close();
        throw OxNativeArchiveException(OxNativeArchiveError.unavailable);
      }
    });
  }
}
