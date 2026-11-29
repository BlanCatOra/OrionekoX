import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import '../chat_features/ox_search_text.dart';
import '../ox_memory_fts_service.dart';
import 'ox_core_memory_receipt.dart';
import 'ox_local_lsa.dart';
import 'ox_bge_index.dart';
import 'ox_bge_package.dart';
import 'ox_memory_markdown_codec.dart';
import 'ox_memory_markdown_file.dart';
import 'ox_memory_record.dart';

const oxFullTextModel = 'sqlite-fts5';

enum OxMemoryRecallPurpose { interactive, modelTool }

class OxMemoryRecallJob {
  OxMemoryRecallJob({this.onProgress});
  final void Function(int completed, int total)? onProgress;
  bool _cancelled = false;
  void Function()? _cancel;
  void cancel() {
    _cancelled = true;
    _cancel?.call();
  }
}

class OxMemoryRecallResult {
  const OxMemoryRecallResult(
    this.hits,
    this.description,
    this.documents, {
    this.comparison,
    this.bgeProblem,
    this.hitSources = const {},
  });
  final List<OxMemoryFtsHit> hits;
  final String description;
  final int documents;
  final OxMemoryRecallComparison? comparison;
  final String? bgeProblem;
  final Map<(String, String), OxCoreMemorySource> hitSources;
}

class OxMemoryRecallComparison {
  const OxMemoryRecallComparison({
    required this.keywords,
    required this.bgeCandidates,
    required this.limit,
    this.model = OxBgePackage.model,
  });

  final List<OxMemoryFtsHit> keywords;
  final List<OxMemoryFtsHit> bgeCandidates;
  final int limit;
  final String model;
  double get minSimilarity => OxBgePackage.minSimilarityFor(model);
}

typedef _Row = ({
  String id,
  OxMemoryLayer layer,
  OxMemoryVersion version,
  bool recallPaused,
  bool canRecall,
  bool requiresSourceReview,
});
_Row _row(OxMemoryRecord r) => (
  id: r.id,
  layer: r.layer,
  version: r.currentVersion,
  recallPaused: r.recallPaused,
  canRecall: r.canRecall,
  requiresSourceReview: r.requiresSourceReview,
);

class _Request {
  const _Request(
    this.ticket,
    this.agent,
    this.model,
    this.query,
    this.limit,
    this.path,
    this.expectFile,
    this.fallback,
    this.sessionSummaries,
    this.rebuild,
    this.literalFallback,
    this.compareBge,
    this.purpose,
    this.recordDigests,
    this.verifiedVersions,
  );
  final int ticket;
  final String agent, model, query;
  final int limit;
  final String? path;
  final bool expectFile;
  final List<_Row> fallback;
  final List<_Row> sessionSummaries;
  final bool rebuild, literalFallback, compareBge;
  final OxMemoryRecallPurpose purpose;
  final Map<(String, String), String>? recordDigests;
  final Map<(String, String), OxMemoryVersion> verifiedVersions;
}

/// 一个记忆库使用一个后台 isolate，负责读取 Markdown、建立索引和查询。
class OxMemoryRecall {
  Isolate? _worker;
  ReceivePort? _events;
  Future<SendPort>? _starting;
  Completer<SendPort>? _ready;
  final _pending = <int, Completer<OxMemoryRecallResult>>{};
  final _jobs = <int, OxMemoryRecallJob>{};
  int _next = 0;
  bool _closed = false;

  Future<OxMemoryRecallResult> search({
    required String agent,
    required String model,
    required String query,
    required int limit,
    required String? path,
    required bool expectFile,
    required Iterable<OxMemoryRecord> fallback,
    Iterable<OxMemoryRecord> sessionSummaries = const [],
    bool rebuild = false,
    bool literalFallback = false,
    bool compareBge = false,
    OxMemoryRecallPurpose purpose = OxMemoryRecallPurpose.interactive,
    OxMemoryRecallJob? job,
    Map<(String, String), String>? recordDigests,
    Map<(String, String), OxMemoryVersion> verifiedVersions = const {},
  }) async {
    if (_closed) throw const OxMemoryStorageException('记忆库已关闭。');
    final port = await (_starting ??= _start());
    if (_closed) throw const OxMemoryStorageException('记忆库已关闭。');
    final ticket = ++_next;
    final answer = Completer<OxMemoryRecallResult>();
    _pending[ticket] = answer;
    if (job != null) {
      _jobs[ticket] = job;
      job._cancel = () => port.send(('cancel', ticket));
    }
    port.send(
      _Request(
        ticket,
        agent,
        model,
        query,
        limit,
        path,
        expectFile,
        expectFile ? const [] : fallback.map(_row).toList(),
        [
          for (final record in sessionSummaries)
            if (record.agentId == agent && record.layer == OxMemoryLayer.l1)
              _row(record),
        ],
        rebuild,
        literalFallback,
        compareBge,
        purpose,
        recordDigests,
        verifiedVersions,
      ),
    );
    if (job?._cancelled == true) job!.cancel();
    try {
      return await answer.future;
    } finally {
      _jobs.remove(ticket)?._cancel = null;
    }
  }

  Future<SendPort> _start() {
    final ready = _ready = Completer<SendPort>();
    final events = _events = ReceivePort();
    events.listen((event) {
      if (!identical(_events, events)) return;
      if (event is SendPort) {
        if (!ready.isCompleted) ready.complete(event);
      } else if (event case (int ticket, int completed, int total)) {
        _jobs[ticket]?.onProgress?.call(completed, total);
      } else if (event case (int ticket, OxMemoryRecallResult result)) {
        _pending.remove(ticket)?.complete(result);
      } else if (event case (int ticket, String message)) {
        _pending
            .remove(ticket)
            ?.completeError(OxMemoryStorageException(message));
      } else {
        _stop('记忆检索进程已退出，请重试。');
      }
    });
    Isolate.spawn(
      _serve,
      events.sendPort,
      debugName: 'ox-memory-recall',
      onExit: events.sendPort,
      onError: events.sendPort,
    ).then(
      (worker) {
        if (_closed || !identical(_events, events)) {
          worker.kill(priority: Isolate.immediate);
        } else {
          _worker = worker;
        }
      },
      onError: (Object _, StackTrace stack) {
        if (identical(_events, events)) _stop('无法启动记忆检索进程。');
      },
    );
    return ready.future;
  }

  void _stop(String message) {
    final failure = OxMemoryStorageException(message);
    _events?.close();
    _events = null;
    _worker?.kill(priority: Isolate.immediate);
    _worker = null;
    final ready = _ready;
    if (ready != null && !ready.isCompleted) ready.completeError(failure);
    _ready = null;
    _starting = null;
    for (final answer in _pending.values) {
      answer.completeError(failure);
    }
    _pending.clear();
  }

  void dispose() {
    _closed = true;
    _stop('记忆库已关闭。');
  }

  static void _serve(SendPort client) {
    final inbox = ReceivePort();
    final index = _RecallIndex();
    client.send(inbox.sendPort);
    final cancelled = <int>{};
    final outstanding = <int>{};
    var queue = Future<void>.value();
    inbox.listen((message) {
      if (message case ('cancel', int ticket)) {
        if (outstanding.contains(ticket)) cancelled.add(ticket);
        return;
      }
      final request = message as _Request;
      outstanding.add(request.ticket);
      queue = queue.then((_) async {
        try {
          final result = await index.run(request, () => cancelled.contains(request.ticket),
              (done, total) => client.send((request.ticket, done, total)));
          client.send((request.ticket, result));
        } on OxMemoryStorageException catch (e) {
          client.send((request.ticket, e.message));
        } on FileSystemException {
          client.send((request.ticket, '读取记忆文件失败。'));
        } on FormatException {
          client.send((request.ticket, '记忆文件格式不完整，无法读取。'));
        } catch (_) {
          client.send((request.ticket, '记忆索引查询失败，请重试。'));
        } finally {
          cancelled.remove(request.ticket);
          outstanding.remove(request.ticket);
        }
      });
    });
  }
}

class _RecallIndex {
  String? _markdown;
  Map<String, List<_Row>> _library = {};
  String? _agent;
  String? _model;
  List<_Row> _rows = const [];
  OxMemoryFtsService? _fts;
  OxLocalLsa? _space;
  final _neural = OxBgeIndex();

  List<_Row> _source(_Request r) {
    final saved = _savedRows(r);
    if (r.sessionSummaries.isEmpty) return saved;
    final keys = {for (final row in saved) (row.layer, row.id)};
    return [
      ...saved,
      for (final row in r.sessionSummaries)
        if (keys.add((row.layer, row.id))) row,
    ];
  }

  List<_Row> _savedRows(_Request r) {
    final path = r.path;
    if (path == null) return r.fallback;
    final file = File(path);
    if (FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound) {
      if (r.expectFile || _markdown != null) {
        throw const OxMemoryStorageException('找不到已保存的记忆文件。');
      }
      return r.fallback;
    }
    final text = file.readAsStringSync();
    if (text != _markdown) {
      final next = <String, List<_Row>>{};
      for (final record in OxMemoryMarkdownCodec.decodeLibrary(text, includeDreaming: false).records) {
        (next[record.agentId] ??= []).add(_row(record));
      }
      _library = next;
      _markdown = text;
    }
    return _library[r.agent] ?? const [];
  }

  static bool _same(List<_Row> a, List<_Row> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  Future<OxMemoryRecallResult> run(_Request r, bool Function() cancelled, void Function(int, int) progress) async {
    final allRows = _source(r);
    final forModel = r.purpose == OxMemoryRecallPurpose.modelTool;
    final recordDigests = r.recordDigests;
    bool eligible(_Row row) {
      final key = (row.id, row.layer.key);
      if (forModel &&
          (!row.canRecall ||
              (row.requiresSourceReview &&
                  r.verifiedVersions[key] != row.version))) {
        return false;
      }
      if (recordDigests == null) return true;
      final digest = recordDigests[key];
      return digest != null &&
          digest == OxCoreMemorySource.fingerprint(row.version.content);
    }

    final eligibleRows = forModel || recordDigests != null
        ? {for (final (index, row) in allRows.indexed) if (eligible(row)) index}
        : null;
    final rows = eligibleRows == null
        ? allRows
        : [for (final index in eligibleRows) allRows[index]];
    if (r.rebuild || _agent != r.agent || !_same(_rows, rows)) {
      final next = OxMemoryFtsService();
      try {
        next.replaceAgentRecords(r.agent, [
          for (final row in rows)
            OxMemoryRecord(
              id: row.id,
              agentId: r.agent,
              layer: row.layer,
              content: row.version.content,
              sourceSession: row.version.sourceSession,
              recallPaused: row.recallPaused,
            ),
        ]);
      } catch (_) {
        next.dispose();
        rethrow;
      }
      _fts?.dispose();
      _fts = next;
      _rows = rows;
      _agent = r.agent;
      _model = null;
      _space = null;
    }
    if (_model != r.model) {
      _space = r.model == OxLocalLsa.model
          ? OxLocalLsa.train(_rows.map((r) => r.version.content).toList())
          : null;
      _model = r.model;
    }
    final lexical = <OxMemoryFtsHit>[
      if (r.query.isNotEmpty && r.limit > 0)
        ..._fts!.query(r.query, agentId: r.agent, limit: r.limit),
    ];
    Iterable<OxMemoryFtsHit> literalMatches() sync* {
      if (r.query.isEmpty || r.limit <= 0) return;
      final pattern = OxSearchText.literal(r.query);
      for (final row in rows) {
        final content = row.version.content;
        final match = pattern.firstMatch(content);
        if (match == null) continue;
        yield OxMemoryFtsHit(
          id: row.id,
          layer: row.layer.key,
          sourceSession: row.version.sourceSession,
          snippet: OxSearchText.snippet(content, match),
          rank: 0,
          isLiteral: true,
          recallPaused: row.recallPaused,
        );
      }
    }

    List<OxMemoryFtsHit> keywordHits() {
      if (!r.literalFallback || lexical.length >= r.limit) return lexical;
      final hits = [...lexical];
      final keys = {for (final hit in hits) (hit.id, hit.layer)};
      for (final hit in literalMatches()) {
        if (keys.add((hit.id, hit.layer))) hits.add(hit);
        if (hits.length >= r.limit) break;
      }
      return hits;
    }

    late final keywords = keywordHits();
    final compareBge =
        r.compareBge &&
        !forModel &&
        OxBgePackage.isNeuralModel(r.model) &&
        r.query.isNotEmpty &&
        r.limit > 0;
    OxMemoryRecallResult finish(
      List<OxMemoryFtsHit> hits,
      String description, {
      List<OxMemoryFtsHit> bgeCandidates = const [],
      String? bgeProblem,
    }) {
      final keys = <(String, String)>{
        if (forModel)
          for (final hit in hits) (hit.id, hit.layer),
      };
      final sources = <(String, String), OxCoreMemorySource>{};
      for (final row in rows) {
        if (keys.isEmpty) break;
        final key = (row.id, row.layer.key);
        if (keys.remove(key)) {
          sources[key] = OxCoreMemorySource.captureVersion(
            row.id,
            row.layer,
            row.version,
          );
        }
      }
      return OxMemoryRecallResult(
        hits,
        description,
        rows.length,
        bgeProblem: bgeProblem,
        comparison: compareBge
            ? OxMemoryRecallComparison(
                keywords: keywords,
                bgeCandidates: bgeCandidates,
                limit: r.limit,
                model: r.model,
              )
            : null,
        hitSources: sources,
      );
    }

    if (OxBgePackage.isNeuralModel(r.model)) {
      final hits = <OxMemoryFtsHit>[];
      final keys = <(String, String)>{};
      void add(OxMemoryFtsHit hit) {
        if (hits.length < r.limit && keys.add((hit.id, hit.layer))) hits.add(hit);
      }
      for (final hit in literalMatches()) {
        add(hit);
        if (hits.length >= r.limit) break;
      }
      if (forModel && !OxBgePackage.supportsModelToolSemantics(r.model)) {
        for (final hit in lexical) { add(hit); }
        return finish(hits, 'SQLite 全文检索');
      }
      OxMemoryRecallResult fallback(String problem) =>
          finish(keywords, '全文检索 · $problem', bgeProblem: problem);
      final path = r.path;
      if (path == null) return fallback('所选向量模型不可用');
      final directory = File(path).parent.path;
      try {
        final package = OxBgePackage('$directory/recall', modelId: r.model);
        final modelName = r.model == OxBgePackage.model
            ? 'BGE 中文神经向量'
            : package.displayName;
        final ranked = await _neural.search(
          package: package,
          agent: r.agent,
          rows: [
            for (final row in allRows)
              (id: row.id, layer: row.layer.key, content: row.version.content),
          ],
          query: r.limit > 0 ? r.query : '',
          rebuild: r.rebuild,
          cancelled: cancelled,
          sourceIsCurrent: () => _same(allRows, _source(r)),
          progress: progress,
        );
        final matches = eligibleRows == null
            ? ranked
            : ranked.where((match) => eligibleRows.contains(match.row)).toList();
        Iterable<({int row, double similarity})> candidates = matches;
        if (forModel) {
          for (final hit in lexical) { add(hit); }
          final confident = hits.isEmpty &&
              matches.isNotEmpty &&
              matches.first.similarity >= OxBgePackage.toolMinSimilarity &&
              (matches.length == 1 ||
                  matches.first.similarity - matches[1].similarity >=
                      OxBgePackage.toolMinGap);
          candidates = confident ? matches.take(1) : const [];
        }
        OxMemoryFtsHit neuralHit(({int row, double similarity}) match) {
          final row = allRows[match.row];
          return OxMemoryFtsHit(
            id: row.id,
            layer: row.layer.key,
            sourceSession: row.version.sourceSession,
            snippet: String.fromCharCodes(row.version.content.runes.take(160)),
            rank: -match.similarity,
            similarity: match.similarity,
            recallPaused: row.recallPaused,
          );
        }

        for (final match in candidates) {
          if (hits.length >= r.limit ||
              match.similarity < package.embeddingMinSimilarity) {
            break;
          }
          add(neuralHit(match));
        }
        for (final hit in lexical) { add(hit); }
        return finish(
          hits,
          'SQLite 全文检索与 $modelName · CPU · ${package.embeddingDimension} 维',
          bgeCandidates: compareBge
              ? matches.take(r.limit).map(neuralHit).toList()
              : const [],
        );
      } on FormatException catch (e) {
        return fallback(e.message);
      } on OxMemoryStorageException {
        rethrow;
      } on Object {
        return fallback('ONNX 运行或索引读取失败，请校验模型并重建索引');
      }
    }
    final space = _space;
    if (space == null) {
      final description = switch (r.model) {
        oxFullTextModel => 'SQLite 全文检索',
        OxLocalLsa.model when rows.length < OxLocalLsa.minDocuments =>
          '全文检索 · 当前 ${rows.length} 条，训练本地 LSA 至少需要 ${OxLocalLsa.minDocuments} 条',
        OxLocalLsa.model => '全文检索 · 当前语料没有可训练的词项',
        _ => '全文检索 · 所选向量模型不可用',
      };
      return finish(keywords, description);
    }
    final description = '全文检索与本地 LSA · ${space.rank} 个有效维度';
    if (r.query.isEmpty || r.limit <= 0) {
      return finish(keywords, description);
    }
    final neighbors = space.nearest(r.query);
    if (neighbors == null) {
      return finish(keywords, '全文检索 · 查询词不在当前向量词表中');
    }
    final keys = {for (final hit in keywords) (hit.id, hit.layer)};
    final hits = [...keywords];
    for (final match in neighbors) {
      if (hits.length >= r.limit) break;
      final row = rows[match.row];
      if (!keys.add((row.id, row.layer.key))) continue;
      final end = row.version.content.runes.take(160);
      hits.add(
        OxMemoryFtsHit(
          id: row.id,
          layer: row.layer.key,
          snippet: String.fromCharCodes(end),
          sourceSession: row.version.sourceSession,
          rank: -match.similarity,
          similarity: match.similarity,
          recallPaused: row.recallPaused,
        ),
      );
    }
    return finish(hits, description);
  }
}
