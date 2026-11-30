import 'dart:async';

import 'package:flutter/foundation.dart';

import '../chat_features/ox_search_text.dart';
import 'ox_workspace_document_index.dart';
import 'ox_workspace_documents.dart';
import 'ox_workspace_store.dart';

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
  });
  final OxWorkspaceFile file;
  final String title, location, snippet;
  final bool readable;
  final int? start, end;
  final String query;
  final int? documentSection, documentPage, audioStartMs, subtitleTrackId;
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

Future<List<OxWorkspaceSearchRow>> _run(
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
  OxWorkspaceSearch({OxWorkspaceSearchRunner run = _run}) : _runSearch = run;
  final OxWorkspaceSearchRunner _runSearch;
  OxWorkspaceStore? _store;
  OxWorkspaceDocumentIndex? _documentIndex;
  String _query = '';
  String _ownerId = '';
  int _generation = 0;
  Timer? _debounce;
  bool _running = false, _disposed = false;
  List<OxWorkspaceSearchHit> hits = const [];
  bool pending = false;
  String? error;

  void update(
    OxWorkspaceStore? store,
    String query, {
    String ownerId = '',
    OxWorkspaceDocumentIndex? documentIndex,
  }) {
    query = query.trim();
    if (identical(store, _store) &&
        identical(documentIndex, _documentIndex) &&
        query == _query &&
        ownerId == _ownerId) {
      return;
    }
    _store?.removeListener(_queue);
    _documentIndex?.removeListener(_queue);
    _store = store;
    _documentIndex = documentIndex;
    _query = query;
    _ownerId = ownerId;
    if (query.isNotEmpty) {
      _store?.addListener(_queue);
      _documentIndex?.addListener(_queue);
    }
    _queue();
  }

  void _queue() {
    _generation++;
    _debounce?.cancel();
    hits = const [];
    error = null;
    pending =
        _query.isNotEmpty &&
        (_store?.hasFiles == true ||
            (_ownerId.isNotEmpty &&
                _store?.filesForOwner(_ownerId).isNotEmpty == true));
    if (pending) {
      _debounce = Timer(const Duration(milliseconds: 120), _scan);
    }
    notifyListeners();
  }

  Future<void> _scan() async {
    if (_running || _disposed || !pending) return;
    _running = true;
    final generation = _generation;
    final query = _query;
    final index = _documentIndex;
    final files = [
      ..._store!.files,
      if (_ownerId.isNotEmpty) ..._store!.filesForOwner(_ownerId),
    ];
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
      hits = [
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
        if (hits.isNotEmpty) notifyListeners();
        final documentHits = await index.search(files, query);
        if (_disposed || generation != _generation) return;
        final positions = {for (final (i, file) in files.indexed) file: i};
        hits = [
          ...hits,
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
    } catch (_) {
      if (!_disposed && generation == _generation) {
        error = '工作区文件搜索未完成，请重新输入关键词。';
      }
    } finally {
      _running = false;
      if (!_disposed) {
        if (generation == _generation) {
          pending = false;
          notifyListeners();
        } else if (pending && _debounce?.isActive != true) {
          unawaited(_scan());
        }
      }
    }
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
    super.dispose();
  }
}
