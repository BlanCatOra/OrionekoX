import 'dart:async';

import 'package:flutter/foundation.dart';

import '../chat_features/ox_search_text.dart';
import 'ox_workspace_document_index.dart';
import 'ox_workspace_documents.dart';
import 'ox_workspace_store.dart';
import 'ox_workspace_video_frame_index.dart';
import 'ox_workspace_vision_index.dart';

typedef OxWorkspaceSearchDocument = ({
  String name,
  String keyName,
  String? text,
});
typedef OxWorkspaceSearchRow = ({
  int index,
  String snippet,
  bool readable,
  int? start,
  int? end,
});
typedef OxWorkspaceSearchRunner = Future<List<OxWorkspaceSearchRow>> Function(
  String query,
  List<OxWorkspaceSearchDocument> documents,
);
typedef _Input = ({String query, List<OxWorkspaceSearchDocument> documents});

class OxWorkspaceSearchHit {
  const OxWorkspaceSearchHit(
    this.file,
    this.title,
    this.location,
    this.snippet,
    this.readable,
    this.start,
    this.end, {
    this.query = '',
    this.documentSection,
    this.documentPage,
    this.audioStartMs,
    this.subtitleTrackId,
    this.imageSimilarity,
    this.videoFrame = false,
  });
  final OxWorkspaceFile file;
  final String title, location, snippet;
  final bool readable;
  final int? start, end;
  final String query;
  final int? documentSection, documentPage, audioStartMs, subtitleTrackId;
  final double? imageSimilarity;
  final bool videoFrame;
}

List<OxWorkspaceSearchRow> _find(_Input input) {
  final pattern = OxSearchText.literal(input.query);
  final hits = <OxWorkspaceSearchRow>[];
  for (var i = 0; i < input.documents.length; i++) {
    final doc = input.documents[i];
    if (doc.name.isEmpty) continue;
    final nameMatches =
        pattern.hasMatch(doc.name) ||
        (doc.name != doc.keyName && pattern.hasMatch(doc.keyName));
    final text = doc.text;
    final match = text == null ? null : pattern.firstMatch(text);
    if (!nameMatches && match == null) continue;
    final readable =
        text != null &&
        OxWorkspaceDocuments.isTextContent(text) &&
        OxWorkspaceDocuments.canEncodeUtf8(text);
    if (!nameMatches && !readable) continue;
    hits.add((
      index: i,
      snippet: readable ? OxSearchText.snippet(text, match) : '',
      readable: readable,
      start: readable ? match?.start : null,
      end: readable ? match?.end : null,
    ));
  }
  return hits;
}

/// 检索文件名和当前可读文本。
Future<List<OxWorkspaceSearchRow>> searchWorkspaceText(
  String query,
  List<OxWorkspaceSearchDocument> docs,
) async {
  final input = (query: query, documents: docs);
  var units = 0;
  for (final doc in docs) {
    units += doc.name.length + doc.keyName.length + (doc.text?.length ?? 0);
    if (units > 64 * 1024) {
      return compute(_find, input, debugLabel: 'workspace-search');
    }
  }
  return _find(input);
}

/// 只订阅工作区和查询变化。连续输入最多保留一项正在执行的扫描和最新查询。
class OxWorkspaceSearch extends ChangeNotifier {
  OxWorkspaceSearch({OxWorkspaceSearchRunner run = searchWorkspaceText})
    : _runSearch = run;
  final OxWorkspaceSearchRunner _runSearch;
  OxWorkspaceStore? _store;
  OxWorkspaceDocumentIndex? _documentIndex;
  OxWorkspaceVisionIndex? _vision;
  OxWorkspaceVideoFrameIndex? _frames;
  Float32List? _referenceImage;
  String _query = '';
  String _ownerId = '';
  int _generation = 0;
  Timer? _debounce;
  bool _running = false, _disposed = false;
  List<OxWorkspaceSearchHit> _literalHits = const [], _imageHits = const [];
  int _visionVersion = -1, _frameVersion = -1;
  bool _pending = false, _visionRunning = false, _visionDirty = false;
  bool get pending => _pending || _visionRunning;
  List<OxWorkspaceSearchHit> get hits {
    if (_imageHits.isEmpty) return _literalHits;
    final literalPaths = {
      for (final hit in _literalHits) (hit.file.ownerId, hit.file.path),
    };
    final literalFrames = {
      for (final hit in _literalHits)
        if (hit.videoFrame) (hit.file.ownerId, hit.file.path, hit.audioStartMs),
    };
    return [
      ..._literalHits,
      for (final hit in _imageHits)
        if (hit.videoFrame
            ? !literalFrames.contains((
                hit.file.ownerId,
                hit.file.path,
                hit.audioStartMs,
              ))
            : !literalPaths.contains((hit.file.ownerId, hit.file.path)))
          hit,
    ];
  }

  String? error;

  void update(
    OxWorkspaceStore? store,
    String query, {
    String ownerId = '',
    OxWorkspaceDocumentIndex? documentIndex,
    OxWorkspaceVisionIndex? vision,
    OxWorkspaceVideoFrameIndex? frames,
    Float32List? referenceImage,
  }) {
    query = query.trim();
    if (identical(store, _store) &&
        identical(documentIndex, _documentIndex) &&
        identical(vision, _vision) &&
        identical(frames, _frames) &&
        identical(referenceImage, _referenceImage) &&
        query == _query &&
        ownerId == _ownerId) {
      return;
    }
    _store?.removeListener(_queue);
    _documentIndex?.removeListener(_queue);
    _vision?.removeListener(_visionChanged);
    _frames?.removeListener(_framesChanged);
    if (!identical(vision, _vision)) _vision?.showScope(null);
    _store = store;
    _documentIndex = documentIndex;
    _query = query;
    _ownerId = ownerId;
    _vision = vision;
    _frames = frames;
    _referenceImage = referenceImage;
    _vision?.showScope(store == null ? null : ownerId);
    _vision?.addListener(_visionChanged);
    _frames?.addListener(_framesChanged);
    if (query.isNotEmpty || referenceImage != null) {
      _store?.addListener(_queue);
      if (referenceImage == null) _documentIndex?.addListener(_queue);
    }
    _queue();
  }

  void _queue() {
    _generation++;
    _debounce?.cancel();
    _literalHits = _imageHits = const [];
    error = null;
    _visionVersion = _vision?.resultsVersion ?? -1;
    _frameVersion = _frames?.revision ?? -1;
    _visionDirty =
        _store != null &&
        _vision?.ready == true &&
        (_referenceImage != null || _query.isNotEmpty);
    _pending =
        _referenceImage == null &&
        _query.isNotEmpty &&
        (_store?.hasFiles == true ||
            (_ownerId.isNotEmpty &&
                _store?.filesForOwner(_ownerId).isNotEmpty == true));
    if (_pending || _visionDirty) {
      _debounce = Timer(const Duration(milliseconds: 120), () {
        unawaited(_scan());
        unawaited(_scanVision());
      });
    }
    notifyListeners();
  }

  Future<void> _scan() async {
    if (_running || _disposed || !_pending) return;
    _running = true;
    final generation = _generation;
    final query = _query;
    final index = _documentIndex;
    final files = _files;
    final docs = <OxWorkspaceSearchDocument>[];
    final counts = <(String, String), int>{};
    final ordinals = <int>[];
    for (final file in files) {
      final keyName = OxWorkspaceDocuments.basename(file.path) ?? '';
      final name = OxWorkspaceDocuments.displayName(file) ?? keyName;
      docs.add((
        name: name,
        keyName: keyName,
        text:
            file.status.usable &&
                file.displayKind.isText &&
                file.original == null
            ? file.content
            : null,
      ));
      final key = (name, keyName);
      ordinals.add(counts[key] = (counts[key] ?? 0) + 1);
    }
    try {
      final rows = await _runSearch(query, docs);
      if (_disposed || generation != _generation) return;
      _literalHits = [
        for (final row in rows)
          OxWorkspaceSearchHit(
            files[row.index],
            docs[row.index].name,
            _location(
              docs[row.index],
              ordinals[row.index],
              counts[(docs[row.index].name, docs[row.index].keyName)]!,
            ),
            row.snippet,
            row.readable,
            row.start,
            row.end,
            query: query,
          ),
      ];
      if (index != null && files.any(OxWorkspaceDocumentIndex.supports)) {
        if (_literalHits.isNotEmpty) notifyListeners();
        final documentHits = await index.search(files, query);
        if (_disposed || generation != _generation) return;
        final positions = {for (final (i, file) in files.indexed) file: i};
        _literalHits = [
          ..._literalHits,
          for (final hit in documentHits)
            if (positions[hit.file] case final i?)
              OxWorkspaceSearchHit(
                hit.file,
                docs[i].name,
                '${_location(docs[i], ordinals[i], counts[(docs[i].name, docs[i].keyName)]!)} · ${hit.location}',
                hit.snippet,
                true,
                null,
                null,
                query: query,
                documentSection: hit.section,
                documentPage: hit.page,
                audioStartMs: hit.audioStartMs,
                subtitleTrackId: hit.subtitleTrackId,
              ),
        ];
      }
      if (_frames case final index?) {
        final visualText = await index.search(
          files: files,
          ownerId: _ownerId,
          query: query,
        );
        if (_disposed || generation != _generation) return;
        _literalHits = [
          ..._literalHits,
          for (final hit in visualText) _frameHit(hit, query: query),
        ];
      }
    } catch (_) {
      if (!_disposed && generation == _generation) {
        error = '工作区文件搜索未完成，请重新输入关键词。';
      }
    } finally {
      _running = false;
      if (!_disposed) {
        if (generation == _generation) {
          _pending = false;
          notifyListeners();
        } else if (_pending && _debounce?.isActive != true) {
          unawaited(_scan());
        }
      }
    }
  }

  List<OxWorkspaceFile> get _files {
    final store = _store;
    return store == null
        ? []
        : [
            ...store.files,
            if (_ownerId.isNotEmpty) ...store.filesForOwner(_ownerId),
          ];
  }

  void _visionChanged() {
    final vision = _vision;
    if (_disposed ||
        vision == null ||
        vision.resultsVersion == _visionVersion) {
      return;
    }
    _visionVersion = vision.resultsVersion;
    if (!vision.ready) {
      _imageHits = const [];
      _visionDirty = false;
      notifyListeners();
    } else if (_store != null &&
        (_referenceImage != null || _query.isNotEmpty)) {
      _visionDirty = true;
      if (_debounce?.isActive != true) unawaited(_scanVision());
    }
  }

  void _framesChanged() {
    if (_store != null &&
        (_referenceImage != null || _query.isNotEmpty) &&
        _frames?.revision != _frameVersion) {
      _queue();
    }
  }

  Future<void> _scanVision() async {
    final vision = _vision;
    if (_disposed || _visionRunning || !_visionDirty || vision?.ready != true) {
      return;
    }
    final generation = _generation;
    _visionRunning = true;
    _visionDirty = false;
    notifyListeners();
    try {
      final matches = await vision!.search(
        files: _files,
        text: _query,
        reference: _referenceImage,
      );
      if (_disposed || generation != _generation || !vision.ready) return;
      final video = await _frames?.search(
        files: _files,
        ownerId: _ownerId,
        query: _query,
        visual: true,
        reference: _referenceImage,
      );
      if (_disposed || generation != _generation || !vision.ready) return;
      _imageHits = [
        for (final match in matches)
          OxWorkspaceSearchHit(
            match.file,
            OxWorkspaceDocuments.displayName(match.file) ?? match.file.path,
            _referenceImage == null ? '图片内容' : '相似图片',
            '',
            true,
            null,
            null,
            imageSimilarity: match.similarity,
          ),
        for (final hit in video ?? const <OxWorkspaceVideoFrameHit>[])
          _frameHit(hit, reference: _referenceImage != null),
      ];
    } on Exception {
      if (!_disposed && generation == _generation && _referenceImage != null) {
        _imageHits = const [];
        error = '图片匹配未完成，请重新选择参考图。';
      }
    } finally {
      _visionRunning = false;
      if (!_disposed) {
        notifyListeners();
        if (_visionDirty && _debounce?.isActive != true) {
          unawaited(_scanVision());
        }
      }
    }
  }

  static OxWorkspaceSearchHit _frameHit(
    OxWorkspaceVideoFrameHit match, {
    String query = '',
    bool reference = false,
  }) {
    final label = match.similarity == null
        ? '画面文字'
        : reference
        ? '相似画面'
        : '画面内容';
    return OxWorkspaceSearchHit(
      match.file,
      OxWorkspaceDocuments.displayName(match.file) ?? match.file.path,
      '${formatWorkspaceAudioTime(match.timeMs)} · $label',
      match.snippet,
      true,
      null,
      null,
      query: query,
      audioStartMs: match.timeMs,
      imageSimilarity: match.similarity,
      videoFrame: true,
    );
  }

  static String _location(
    OxWorkspaceSearchDocument doc,
    int ordinal,
    int count,
  ) => [
    '文件工作区',
    if (doc.keyName.isNotEmpty && doc.name != doc.keyName) doc.keyName,
    if (count > 1) '同名文件 $ordinal/$count',
  ].join(' · ');

  @override
  void dispose() {
    _disposed = true;
    _debounce?.cancel();
    _store?.removeListener(_queue);
    _documentIndex?.removeListener(_queue);
    _vision?.removeListener(_visionChanged);
    _frames?.removeListener(_framesChanged);
    _vision?.showScope(null);
    super.dispose();
  }
}
