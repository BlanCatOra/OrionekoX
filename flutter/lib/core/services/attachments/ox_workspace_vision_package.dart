import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show listEquals, visibleForTesting;

typedef OxWorkspaceVisionAsset = ({
  String name,
  int bytes,
  String hash,
  String url,
});

typedef _FileStamp = ({int size, DateTime modified, DateTime changed});

final class OxWorkspaceVisionPackage {
  OxWorkspaceVisionPackage(String root) : this._(root, _officialAssets);

  @visibleForTesting
  OxWorkspaceVisionPackage.forTesting(
    String root,
    List<OxWorkspaceVisionAsset> assets,
  ) : this._(root, assets);

  OxWorkspaceVisionPackage._(String root, List<OxWorkspaceVisionAsset> assets)
    : _base = Directory('$root/models/workspace-vision').absolute,
      _assets = List.unmodifiable(assets),
      _total = assets.fold(0, (sum, asset) => sum + asset.bytes);

  static const modelId = 'siglip2-base-patch16-224';
  static const revision = 'ba1f3b0843f24bc5417d38e19c37b287d719b2f4';
  static const _visionBytes = 94553333;
  static const _textBytes = 283438275;
  static const _tokenizerBytes = 4241003;
  static const downloadBytes = _visionBytes + _textBytes + _tokenizerBytes;
  static const _source =
      'https://huggingface.co/onnx-community/$modelId-ONNX/resolve/$revision';
  static const _officialAssets = <OxWorkspaceVisionAsset>[
    (
      name: 'vision_model_quantized.onnx',
      bytes: _visionBytes,
      hash: '5f2b401c1a4fc095702a5d45348e17ad46c4f87064085365b43c6e8eaa5c0070',
      url: '$_source/onnx/vision_model_quantized.onnx?download=true',
    ),
    (
      name: 'text_model_quantized.onnx',
      bytes: _textBytes,
      hash: '3a0603d3a00c05a80a6ded4743c16aaac7b1e62cdcc7e362e7ce418659b96400',
      url: '$_source/onnx/text_model_quantized.onnx?download=true',
    ),
    (
      name: 'tokenizer.model',
      bytes: _tokenizerBytes,
      hash: '61a7b147390c64585d6c3543dd6fc636906c9af3865a5548f27f31aee1d4c8e2',
      url: '$_source/tokenizer.model?download=true',
    ),
  ];
  static const _timeout = Duration(seconds: 45);
  static final _mutations = <String, Future<void>>{};

  final Directory _base;
  final List<OxWorkspaceVisionAsset> _assets;
  final int _total;
  List<_FileStamp>? _verified;
  Future<String?>? _checking;

  Directory get _installed => Directory('${_base.path}/$revision');
  Directory get _staging => Directory('${_base.path}/$revision.partial');
  Directory get _removed => Directory('${_base.path}/$revision.removed');

  /// 首次打开及文件属性改变时读取 SHA-256，后续使用同一份校验结果。
  Future<String?> readyDirectory() =>
      _checking ??= _checkReady().whenComplete(() {
        _checking = null;
      });

  Future<String?> _checkReady() async {
    try {
      final dir = _installed;
      final stamps = await _directoryStamps(dir);
      if (stamps != null &&
          (listEquals(stamps, _verified) ||
              (await _matchesAssets(dir.path, _assets) &&
                  listEquals(stamps, await _directoryStamps(dir))))) {
        _verified = stamps;
        return dir.path;
      }
    } on FileSystemException {
      // 文件可能在校验期间移除。
    }
    _verified = null;
    return null;
  }

  Future<List<_FileStamp>?> _directoryStamps(Directory dir) async {
    if (await _entryType(dir.path) != FileSystemEntityType.directory) {
      return null;
    }
    final marker = File('${dir.path}/verified');
    if (await _stamp(marker, revision.length) == null ||
        await marker.readAsString() != revision) {
      return null;
    }
    final stamps = <_FileStamp>[];
    for (final asset in _assets) {
      final stamp = await _stamp(
        File('${dir.path}/${asset.name}'),
        asset.bytes,
      );
      if (stamp == null) return null;
      stamps.add(stamp);
    }
    return stamps;
  }

  /// 保留传输中断时写入的字节，校验全部文件后以一次重命名完成安装。
  Future<String> install({
    void Function(int receivedBytes, int totalBytes)? onProgress,
    OxWorkspaceVisionInstallCancellation? cancellation,
  }) => _mutate(() async {
    final installed = await readyDirectory();
    cancellation?._check();
    if (installed != null) {
      onProgress?.call(_total, _total);
      cancellation?._check();
      return installed;
    }

    await _retireInstalled();
    final stage = _staging;
    if (await _entryType(stage.path) != FileSystemEntityType.directory) {
      await _delete(stage.path);
      await stage.create();
    }

    final stamps = <_FileStamp>[];
    var done = 0;
    var lastReported = -1;
    void report(int received) {
      if (received != lastReported) onProgress?.call(received, _total);
      lastReported = received;
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20)
      ..autoUncompress = false;
    void interrupt() => client.close(force: true);
    cancellation?._interrupts.add(interrupt);
    try {
      report(0);
      for (final asset in _assets) {
        cancellation?._check();
        final file = File('${stage.path}/${asset.name}');
        stamps.add(
          await _stageAsset(
            client,
            file,
            asset,
            (received) => report(done + received),
            cancellation,
          ),
        );
        done += asset.bytes;
        report(done);
      }

      final marker = File('${stage.path}/verified');
      await _delete(marker.path);
      await marker.writeAsString(revision, flush: true);
      if (!listEquals(stamps, await _directoryStamps(stage))) {
        throw const FormatException('安装期间模型文件发生变化，请重新安装。');
      }
      cancellation?._check();
      final published = stage.renameSync(_installed.path);
      _verified = stamps;
      return published.path;
    } catch (_) {
      cancellation?._check();
      rethrow;
    } finally {
      cancellation?._interrupts.remove(interrupt);
      client.close(force: true);
    }
  }, cancellation);

  Future<_FileStamp> _stageAsset(
    HttpClient client,
    File file,
    OxWorkspaceVisionAsset asset,
    void Function(int) progress,
    OxWorkspaceVisionInstallCancellation? cancellation,
  ) async {
    var offset = 0;
    final type = await _entryType(file.path);
    if (type == FileSystemEntityType.file) {
      offset = await file.length();
      if (offset == asset.bytes) {
        final stamp = await _verifyAsset(file, asset);
        if (stamp != null) return stamp;
      }
    }
    if (offset >= asset.bytes ||
        type == FileSystemEntityType.link ||
        type == FileSystemEntityType.directory) {
      await _delete(file.path);
      offset = 0;
    }
    cancellation?._check();
    await _download(client, file, asset, offset, progress, cancellation);
    cancellation?._check();
    final stamp = await _verifyAsset(file, asset);
    if (stamp != null) return stamp;
    await _delete(file.path);
    throw FormatException('${asset.name} 的大小或 SHA-256 与发布版本不符。');
  }

  Future<void> _download(
    HttpClient client,
    File file,
    OxWorkspaceVisionAsset asset,
    int offset,
    void Function(int) progress,
    OxWorkspaceVisionInstallCancellation? cancellation,
  ) async {
    final request = await client.getUrl(Uri.parse(asset.url)).timeout(_timeout);
    request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    if (offset > 0) {
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=$offset-');
    }
    final response = await request.close().timeout(_timeout);
    var received = offset;
    if (response.statusCode == HttpStatus.ok) {
      received = 0;
    } else if (offset > 0 && response.statusCode == HttpStatus.partialContent) {
      final range = response.headers.value(HttpHeaders.contentRangeHeader);
      if (range != 'bytes $offset-${asset.bytes - 1}/${asset.bytes}') {
        await _delete(file.path);
        throw FormatException('${asset.name} 的续传范围有误，请重试。');
      }
    } else {
      if (offset > 0 &&
          response.statusCode == HttpStatus.requestedRangeNotSatisfiable) {
        await _delete(file.path);
      }
      throw FormatException(
        '下载 ${asset.name} 失败（HTTP ${response.statusCode}）。',
      );
    }
    final length = response.contentLength;
    final encoding = response.headers.value(HttpHeaders.contentEncodingHeader);
    if ((length >= 0 && length != asset.bytes - received) ||
        (encoding != null && encoding.toLowerCase() != 'identity')) {
      throw FormatException('${asset.name} 的响应长度或编码与模型文件不符。');
    }

    cancellation?._check();
    final output = await file.open(
      mode: received == 0 ? FileMode.writeOnly : FileMode.writeOnlyAppend,
    );
    try {
      progress(received);
      await for (final chunk in response.timeout(_timeout)) {
        cancellation?._check();
        if (chunk.length > asset.bytes - received) {
          throw FormatException('${asset.name} 超过发布版本的大小。');
        }
        await output.writeFrom(chunk);
        received += chunk.length;
        progress(received);
      }
    } finally {
      try {
        await output.flush();
      } finally {
        await output.close();
      }
    }
    if (received != asset.bytes) {
      throw FormatException('${asset.name} 下载不完整，请继续安装。');
    }
  }

  /// 先移出可用目录，再清理完整安装和未完成的下载。
  Future<void> remove() => _mutate(() async {
    _verified = null;
    await _retireInstalled();
    await _delete(_staging.path);
  });

  Future<void> _retireInstalled() async {
    final installed = _installed;
    final removed = _removed;
    await _delete(removed.path);
    final type = await _entryType(installed.path);
    if (type == FileSystemEntityType.directory) {
      await installed.rename(removed.path);
      await _delete(removed.path);
    } else {
      await _delete(installed.path);
    }
  }

  Future<T> _mutate<T>(
    Future<T> Function() action, [
    OxWorkspaceVisionInstallCancellation? cancellation,
  ]) async {
    cancellation?._check();
    await _base.create(recursive: true);
    final key = await _base.resolveSymbolicLinks();
    final previous = _mutations[key];
    final complete = Completer<void>();
    _mutations[key] = complete.future;
    try {
      await previous;
      cancellation?._check();
      // 同一模型目录的安装与移除共享锁，锁文件随模型目录保留。
      final lock = await File('$key/.install.lock').open(mode: FileMode.append);
      try {
        await lock.lock(FileLock.blockingExclusive);
        cancellation?._check();
        return await action();
      } finally {
        await lock.close();
      }
    } finally {
      complete.complete();
      if (identical(_mutations[key], complete.future)) _mutations.remove(key);
    }
  }
}

final class OxWorkspaceVisionInstallCancellation {
  final _interrupts = <void Function()>{};
  bool _cancelled = false;
  bool get cancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final interrupt in _interrupts) {
      interrupt();
    }
  }

  void _check() {
    if (_cancelled) throw const FormatException('已取消图片语义模型安装。');
  }
}

Future<FileSystemEntityType> _entryType(String path) =>
    FileSystemEntity.type(path, followLinks: false);

Future<void> _delete(String path) async {
  if (await _entryType(path) != FileSystemEntityType.notFound) {
    await Directory(path).delete(recursive: true);
  }
}

Future<_FileStamp?> _stamp(File file, int expectedSize) async {
  if (await _entryType(file.path) != FileSystemEntityType.file) return null;
  final stat = await file.stat();
  if (stat.size != expectedSize) return null;
  return (size: stat.size, modified: stat.modified, changed: stat.changed);
}

Future<_FileStamp?> _verifyAsset(
  File file,
  OxWorkspaceVisionAsset asset,
) async {
  final stamp = await _stamp(file, asset.bytes);
  final path = file.path;
  return stamp != null &&
          await Isolate.run(() => _matchesFile(path, asset)) &&
          stamp == await _stamp(file, asset.bytes)
      ? stamp
      : null;
}

Future<bool> _matchesAssets(String path, List<OxWorkspaceVisionAsset> assets) =>
    Isolate.run(() async {
      for (final asset in assets) {
        if (!await _matchesFile('$path/${asset.name}', asset)) return false;
      }
      return true;
    });

Future<bool> _matchesFile(String path, OxWorkspaceVisionAsset asset) async {
  final hash = await sha256.bind(File(path).openRead(0, asset.bytes)).first;
  return hash.toString() == asset.hash;
}
