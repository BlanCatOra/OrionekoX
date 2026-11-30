import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:sqlite3/sqlite3.dart';

import '../chat_features/ox_search_text.dart';
import 'ox_workspace_ocr.dart';
import 'ox_workspace_original_files.dart';
import 'ox_workspace_store.dart';
import 'ox_workspace_video_frames.dart';
import 'ox_workspace_vision_cache.dart' show OxVisionStamp, visionStamp;
import 'ox_workspace_vision_index.dart';

part 'ox_workspace_video_frame_cache.dart';

typedef OxWorkspaceVideoFrameProgress = ({int textMs, int visualMs});
typedef OxWorkspaceVideoFrameHit = ({
  OxWorkspaceFile file,
  int timeMs,
  String snippet,
  double? similarity,
});
typedef _Source = ({String digest, File file, OxVisionStamp stamp});
typedef _IndexedFrame = ({int timeMs, String? text, Float32List? vector});

final class _FrameJob {
  _FrameJob(this.file);
  final OxWorkspaceFile file;
  final done = Completer<void>();
  bool cancelled = false;
}

/// 独立收录视频画面的派生文字、向量和时间。原图仅在本轮处理时存在。
final class OxWorkspaceVideoFrameIndex extends ChangeNotifier {
  OxWorkspaceVideoFrameIndex(this._store, this._originals, this._vision)
    : _cache = _FrameCache(
        '${File(_originals.statePath).parent.path}/workspace-video-frames.sqlite',
      );

  final OxWorkspaceStore _store;
  final OxWorkspaceOriginalFiles _originals;
  final OxWorkspaceVisionIndex _vision;
  final _FrameCache _cache;
  _FrameJob? _job;
  bool _disposed = false;
  int _revision = 0;

  static const empty = (textMs: 0, visualMs: 0);
  static bool supports(OxWorkspaceFile file) =>
      file.status.usable &&
      file.original?.imported == true &&
      file.displayKind == OxWorkspaceFileKind.video;

  int get revision => _revision;
  bool get modelReady => _vision.ready;
  bool indexing(OxWorkspaceFile file) => identical(_job?.file, file);
  bool pausing(OxWorkspaceFile file) => indexing(file) && _job!.cancelled;

  Future<void> loadModel() => _vision.check();

  Future<OxWorkspaceVideoFrameProgress> progress(OxWorkspaceFile file) async {
    final source = await _source(file);
    return source == null ? empty : _cache.progress(source);
  }

  Future<void> index(OxWorkspaceFile file, int durationMs) async {
    if (_disposed || !_current(file) || !supports(file) || durationMs <= 0) {
      throw const FormatException('无法打开此视频原件。');
    }
    if (_job != null) throw const FormatException('已有视频正在识别画面。');
    final job = _job = _FrameJob(file);
    _notify();
    try {
      final source = await _source(file, verify: true);
      if (source == null) throw const FormatException('无法读取视频原件。');
      await _vision.check();
      var includeText = true;
      var includeVisual = _vision.ready;
      Exception? recognitionError;
      var processed = await _cache.progress(source);
      while (_working(job)) {
        final start = math.min(
          includeText ? processed.textMs : durationMs,
          includeVisual ? processed.visualMs : durationMs,
        );
        if (start >= durationMs) break;
        final end = math.min(start + 12000, durationMs);
        final result = await OxWorkspaceVideoFrames.read(
          file: source.file,
          digest: source.digest,
          byteCount: file.original!.byteCount,
          startMs: start,
          endMs: end,
          limit: 6,
        );
        final indexed = <_IndexedFrame>[];
        for (final frame in result) {
          if (!_working(job)) break;
          String? text;
          Float32List? vector;
          if (includeText && frame.timeMs >= processed.textMs) {
            try {
              final recognized = await OxWorkspaceOcr.readVideoJpeg(frame.jpeg);
              text = recognized.pages
                  .map((page) => page.text)
                  .join('\n')
                  .trim();
            } on Exception catch (failure) {
              includeText = false;
              recognitionError ??= failure;
            }
          }
          if (_working(job) &&
              includeVisual &&
              frame.timeMs >= processed.visualMs) {
            try {
              vector = await _vision.encodeVideoJpeg(frame.jpeg);
            } on Exception catch (failure) {
              includeVisual = false;
              recognitionError ??= failure;
            }
          }
          indexed.add((timeMs: frame.timeMs, text: text, vector: vector));
        }
        if (!_working(job)) break;
        if (visionStamp(await source.file.stat()) != source.stamp ||
            !_current(file)) {
          throw const FormatException('视频原件已改变，请重新导入。');
        }
        processed = (
          textMs: includeText
              ? math.max(processed.textMs, end)
              : processed.textMs,
          visualMs: includeVisual
              ? math.max(processed.visualMs, end)
              : processed.visualMs,
        );
        if (!_working(job)) break;
        await _cache.save(source, processed, indexed);
        _notify(changed: true);
      }
      if (!job.cancelled && recognitionError != null) throw recognitionError;
    } on Exception {
      if (!job.cancelled) rethrow;
    } finally {
      _job = null;
      job.done.complete();
      _notify();
    }
  }

  void pause(OxWorkspaceFile file) {
    if (indexing(file)) {
      _job!.cancelled = true;
      _notify();
    }
  }

  Future<void> forget(OxWorkspaceOriginal original) async {
    final digest = original.sha256;
    if (!original.imported || digest == null) return;
    if (_job case final job? when job.file.original?.sha256 == digest) {
      pause(job.file);
      await job.done.future;
    }
    await _cache.forget(digest);
    _notify(changed: true);
  }

  Future<void> clearVisual() async {
    if (_job case final job?) {
      pause(job.file);
      await job.done.future;
    }
    await _cache.clearVisual();
    _notify(changed: true);
  }

  Future<List<OxWorkspaceVideoFrameHit>> search({
    required List<OxWorkspaceFile> files,
    required String ownerId,
    required String query,
    bool visual = false,
    Float32List? reference,
  }) async {
    final term = query.trim();
    if (_disposed ||
        (!visual &&
            (term.isEmpty || term.length > 512 || term.contains('\u0000')))) {
      return [];
    }
    final eligible = <String, List<OxWorkspaceFile>>{};
    for (final file in files.where(supports)) {
      if (_current(file) && (file.ownerId.isEmpty || file.ownerId == ownerId)) {
        (eligible[file.original!.sha256!] ??= []).add(file);
      }
    }
    if (eligible.isEmpty || !await _cache.exists()) return [];
    final keys = eligible.keys.toList(growable: false);
    final List<_FrameMatch> found;
    if (visual) {
      if (!_vision.ready || !await _cache.hasVisual(keys)) return [];
      final vector = await _vision.searchVector(term, reference: reference);
      if (vector == null) return [];
      found = await _cache.visual(keys, vector, image: reference != null);
    } else {
      found = await _cache.text(keys, term);
    }
    final result = <OxWorkspaceVideoFrameHit>[];
    final stamps = <String, OxVisionStamp?>{};
    for (final item in found) {
      if (_disposed || (visual && !_vision.ready)) return [];
      final originals = eligible[item.digest]!.where(_current).toList();
      if (originals.isEmpty) continue;
      if (!stamps.containsKey(item.digest)) {
        stamps[item.digest] = (await _source(
          originals.first,
          verify: false,
        ))?.stamp;
      }
      if (stamps[item.digest] != item.stamp) continue;
      for (final file in originals.where(_current)) {
        result.add((
          file: file,
          timeMs: item.timeMs,
          snippet: item.snippet,
          similarity: item.similarity,
        ));
      }
    }
    return _disposed || (visual && !_vision.ready)
        ? []
        : result.where((hit) => _current(hit.file)).toList(growable: false);
  }

  Future<_Source?> _source(OxWorkspaceFile file, {bool verify = false}) async {
    if (!supports(file) || !_current(file)) return null;
    final original = file.original!;
    final path = await _originals.resolve(original, verify: verify);
    if (path == null || !_current(file)) return null;
    return (
      digest: original.sha256!,
      file: path,
      stamp: visionStamp(await path.stat()),
    );
  }

  bool _current(OxWorkspaceFile file) =>
      !_disposed &&
      identical(_store.byPath(file.path, ownerId: file.ownerId), file);
  bool _working(_FrameJob job) => !job.cancelled && _current(job.file);

  void _notify({bool changed = false}) {
    if (_disposed) return;
    if (changed) _revision++;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _job?.cancelled = true;
    super.dispose();
  }
}
