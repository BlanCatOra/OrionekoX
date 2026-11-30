import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:ox_cpu_embedding/ox_cpu_embedding.dart';

import 'ox_workspace_original_files.dart';
import 'ox_workspace_store.dart';
import 'ox_workspace_vision_cache.dart';
import 'ox_workspace_vision_package.dart';
import 'ox_workspace_vision_pixels.dart';
import 'ox_workspace_vision_worker.dart';

typedef OxWorkspaceVisionHit = ({OxWorkspaceFile file, double similarity});

/// 图片向量是原件的派生数据。仅索引共享工作区与当前打开的专属工作区。
final class OxWorkspaceVisionIndex extends ChangeNotifier {
  OxWorkspaceVisionIndex(this._store, this._originals, {this.onRemoveModel})
    : _package = OxWorkspaceVisionPackage(
        File(_originals.statePath).parent.path,
      ),
      _cache = OxWorkspaceVisionCache(
        '${File(_originals.statePath).parent.path}/workspace-vision.sqlite',
      ) {
    _store.addListener(_schedule);
  }

  static const downloadBytes = OxWorkspaceVisionPackage.downloadBytes;
  static const modelRevision = OxWorkspaceVisionPackage.revision;
  final OxWorkspaceStore _store;
  final OxWorkspaceOriginalFiles _originals;
  final Future<void> Function()? onRemoveModel;
  final OxWorkspaceVisionPackage _package;
  final OxWorkspaceVisionCache _cache;
  final _queries = <String, Future<Float32List>>{};
  String? _owner, _directory;
  bool _disposed = false, _needsPass = false, _checked = false;
  bool _cancelledInstall = false;
  Future<void>? _checking, _indexing;
  OxWorkspaceVisionWorker? _worker;
  OxWorkspaceVisionInstallCancellation? _download;
  int _scopeVersion = 0, _resultsVersion = 0;
  int _indexed = 0, _total = 0, _skipped = 0, _received = 0;
  bool _removing = false;
  String? _error;

  static bool get supported => Platform.isAndroid || Platform.isLinux;
  Future<void> forget(OxWorkspaceOriginal original) =>
      original.imported && original.sha256 != null
      ? _cache.forget(original.sha256!)
      : Future.value();

  bool get ready => _directory != null;
  bool get checking => _checking != null;
  bool get installing => _download != null;
  bool get removing => _removing;
  bool get indexing => _indexing != null && ready;
  int get resultsVersion => _resultsVersion;
  int get indexed => _indexed;
  int get total => _total;
  int get skipped => _skipped;
  int get receivedBytes => _received;
  String? get error => _error;

  void showScope(String? owner) {
    if (_disposed || _owner == owner) return;
    _owner = owner;
    _scopeVersion++;
    if (owner != null && !_checked) unawaited(check());
    _schedule();
  }

  Future<void> check() {
    if (_disposed || !supported || installing || removing) {
      return Future.value();
    }
    if (_checking case final check?) return check;
    _checked = true;
    _error = null;
    final task = _load().whenComplete(() {
      _checking = null;
      _publish(changed: true);
      _schedule();
    });
    _checking = task;
    _publish();
    return task;
  }

  Future<void> _load() async {
    try {
      final directory = await _package.readyDirectory();
      if (_disposed) return;
      if (directory != null && OxCpuEmbeddingSession.runtimeVersion == null) {
        _error = '请安装 ONNX Runtime CPU 后重试。';
        return;
      }
      if (directory != _directory) _resetModel(directory);
    } on Exception {
      _resetModel(null);
      _error = '图片模型校验未完成，请重试。';
    }
  }

  Future<void> install() async {
    if (_disposed ||
        !supported ||
        checking ||
        installing ||
        removing ||
        ready) {
      return;
    }
    if (OxCpuEmbeddingSession.runtimeVersion == null) {
      _error = '请安装 ONNX Runtime CPU 后重试。';
      _publish();
      return;
    }
    final cancellation = OxWorkspaceVisionInstallCancellation();
    _cancelledInstall = false;
    _download = cancellation;
    _received = 0;
    _error = null;
    _publish();
    try {
      final directory = await _package.install(
        cancellation: cancellation,
        onProgress: (bytes, _) {
          _received = bytes;
          _publish();
        },
      );
      if (!_disposed) _resetModel(directory);
    } on FormatException catch (failure) {
      if (!_cancelledInstall) _error = failure.message;
    } on Exception {
      if (!_cancelledInstall) _error = '模型下载未完成，请重试。';
    } finally {
      _download = null;
      _publish(changed: true);
      _schedule();
    }
  }

  void cancelInstall() {
    _cancelledInstall = true;
    _download?.cancel();
  }

  Future<void> remove() async {
    if (_disposed || installing || removing || checking) return;
    _removing = true;
    _resetModel(null);
    _indexed = _total = _skipped = 0;
    _error = null;
    _publish(changed: true);
    try {
      await _indexing;
      await _cache.clear();
      await onRemoveModel?.call();
      await _package.remove();
    } on Exception {
      _error = '模型移除未完成，请重试。';
    } finally {
      _removing = false;
      _publish();
    }
  }

  Future<Float32List> encodeReference(String path) async {
    final directory = _directory;
    if (directory == null || _disposed) {
      throw const FormatException('请先安装图片检索模型。');
    }
    final pixels = await prepareWorkspaceVisionPixels(File(path));
    if (_disposed || _directory != directory) {
      throw const FormatException('图片模型已更改，请重新选择参考图。');
    }
    return _encode(directory, pixels);
  }

  Future<Float32List> encodeVideoJpeg(Uint8List jpeg) async {
    final directory = _directory;
    if (directory == null) throw const FormatException('请安装图片检索模型。');
    final pixels = await prepareWorkspaceVisionFramePixels(jpeg);
    if (_disposed || _directory != directory) {
      throw const FormatException('图片模型已更改。');
    }
    return _encode(directory, pixels);
  }

  Future<Float32List?> searchVector(
    String text, {
    Float32List? reference,
  }) async {
    final directory = _directory;
    final query = text.trim();
    if (_disposed ||
        directory == null ||
        (reference == null && (query.runes.length < 2 || query.length > 512))) {
      return null;
    }
    return reference ?? await _encodeQuery(directory, query);
  }

  Future<List<OxWorkspaceVisionHit>> search({
    required List<OxWorkspaceFile> files,
    required String text,
    Float32List? reference,
  }) async {
    final directory = _directory;
    final owner = _owner;
    if (_disposed || directory == null || owner == null) {
      return [];
    }
    final eligible = <String, List<OxWorkspaceFile>>{};
    for (final file in files.where(_canIndex)) {
      if (_isCurrent(file) && (file.ownerId.isEmpty || file.ownerId == owner)) {
        (eligible[file.original!.sha256!] ??= []).add(file);
      }
    }
    if (eligible.isEmpty || _indexed == 0) return [];
    final version = _scopeVersion;
    final vector = await searchVector(text, reference: reference);
    if (vector == null || !_active(directory, version)) return [];
    final ranked = await _cache.search(
      eligible.keys.toSet(),
      vector,
      image: reference != null,
    );
    final matches = <OxWorkspaceVisionHit>[];
    for (final match in ranked) {
      if (!_active(directory, version)) return [];
      for (final file in eligible[match.digest]!.where(_isCurrent)) {
        final source = await _originals.resolve(file.original!);
        if (source == null ||
            visionStamp(await source.stat()) != match.stamp ||
            !_isCurrent(file)) {
          continue;
        }
        matches.add((file: file, similarity: match.similarity));
      }
      if (matches.length >= 24) break;
    }
    return _active(directory, version)
        ? matches.where((result) => _isCurrent(result.file)).take(24).toList()
        : [];
  }

  static bool _canIndex(OxWorkspaceFile file) =>
      file.displayKind == OxWorkspaceFileKind.image &&
      file.status.usable &&
      file.original?.imported == true &&
      file.original?.sha256 != null;

  bool _isCurrent(OxWorkspaceFile file) =>
      identical(_store.byPath(file.path, ownerId: file.ownerId), file);

  bool _active(String directory, int version) =>
      !_disposed && _directory == directory && _scopeVersion == version;

  void _schedule() {
    if (_disposed || !ready) return;
    _needsPass = true;
    if (_indexing != null) return;
    _indexing = _index().whenComplete(() {
      _indexing = null;
      _publish();
      if (_needsPass && ready) _schedule();
    });
  }

  Future<void> _index() async {
    while (_needsPass && !_disposed && ready) {
      _needsPass = false;
      final directory = _directory!;
      final version = _scopeVersion;
      final images = _store.allFiles.where(_canIndex).toList();
      final scope = _owner;
      final sources = <String, OxWorkspaceFile>{
        if (scope != null)
          for (final file in images)
            if (file.ownerId.isEmpty || file.ownerId == scope)
              file.original!.sha256!: file,
      };
      _indexed = _skipped = 0;
      _total = sources.length;
      _publish();
      try {
        final versions = await _cache.reconcile({
          for (final file in images) file.original!.sha256!,
        });
        for (final entry in sources.entries) {
          if (!_active(directory, version) || _needsPass) break;
          try {
            if (await _indexFile(
              directory,
              version,
              entry.value,
              versions[entry.key],
            )) {
              _indexed++;
              _publish(changed: true);
            }
          } on Exception {
            if (_active(directory, version)) {
              _skipped++;
              _publish();
            }
          }
        }
      } on Exception {
        _error = '图片索引未完成，请重新校验。';
        _publish();
      }
    }
  }

  Future<bool> _indexFile(
    String directory,
    int version,
    OxWorkspaceFile file,
    OxVisionStamp? indexed,
  ) async {
    final original = file.original!;
    final source = await _originals.resolve(original);
    if (source == null) throw const FormatException('图片原件不可用。');
    final stamp = visionStamp(await source.stat());
    if (indexed == stamp) return _isCurrent(file);
    if (await _originals.resolve(original, verify: true) == null) return false;
    final pixels = await prepareWorkspaceVisionPixels(source);
    if (!_active(directory, version) || !_isCurrent(file)) return false;
    final vector = await _encode(directory, pixels);
    if (visionStamp(await source.stat()) != stamp ||
        !_active(directory, version) ||
        !_isCurrent(file)) {
      return false;
    }
    await _cache.save(original.sha256!, stamp, vector);
    return _active(directory, version) && _isCurrent(file);
  }

  Future<Float32List> _encodeQuery(String directory, String text) async {
    if (_queries[text] case final pending?) return pending;
    if (_queries.length >= 8) _queries.remove(_queries.keys.first);
    final pending = _queries[text] = _encode(directory, text);
    try {
      return await pending;
    } catch (_) {
      if (identical(_queries[text], pending)) _queries.remove(text);
      rethrow;
    }
  }

  Future<Float32List> _encode(String directory, Object input) async {
    final verified = await _package.readyDirectory();
    if (_disposed || _directory != directory) {
      throw const FormatException('图片模型已更改。');
    }
    if (verified != directory) {
      _resetModel(null);
      _error = '图片模型校验失败，请重新下载。';
      _publish(changed: true);
      throw FormatException(_error!);
    }
    if (_worker == null || _worker!.closed) {
      _worker = OxWorkspaceVisionWorker(directory);
    }
    return _worker!.encode(input);
  }

  void _resetModel(String? directory) {
    _directory = directory;
    _scopeVersion++;
    _queries.clear();
    _worker?.close();
    _worker = null;
  }

  void _publish({bool changed = false}) {
    if (_disposed) return;
    if (changed) _resultsVersion++;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _store.removeListener(_schedule);
    cancelInstall();
    _resetModel(null);
    super.dispose();
  }
}
