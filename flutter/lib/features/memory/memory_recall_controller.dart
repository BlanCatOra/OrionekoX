import 'package:flutter/foundation.dart';
import 'package:orionekox/core/services/memory/ox_bge_package.dart';
import 'package:orionekox/core/services/memory/ox_memory_recall.dart';
import 'package:orionekox/core/services/ox_memory_fts_service.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

/// 只展示当前页面最近一次查询的结果。
class MemoryRecallController extends ChangeNotifier {
  OxMemoryRecallJob? _job;
  double returnOffset = 0;
  int? _revision;
  String? _model;
  List<OxMemoryRecord> _summaries = const [];
  String query = '';
  bool loading = false;
  String? error;
  OxMemoryRecallResult? result;

  bool needsRefresh(OxMemoryStore? store, String model) =>
      query.isNotEmpty && (store?.revision != _revision || _model != model);

  void clear() {
    _job?.cancel();
    _job = null;
    returnOffset = 0;
    query = '';
    loading = false;
    error = null;
    result = null;
    _summaries = const [];
  }

  void edit(String draft) {
    if (query.isEmpty || query == draft.trim()) return;
    clear();
    notifyListeners();
  }

  Future<void> search(
    OxMemoryStore? store,
    String agent,
    String model,
    String text, {
    OxChatRuntimeController? runtime,
  }) => _search(store, agent, model, text, _readSummaries(runtime, agent));

  Future<void> refreshSummaries(
    OxMemoryStore? store,
    String agent,
    String model,
    OxChatRuntimeController? runtime,
  ) async {
    if (query.isEmpty) return;
    final current = _readSummaries(runtime, agent);
    if (current.length == _summaries.length &&
        current.indexed.every((entry) {
          final (index, row) = entry;
          final previous = _summaries[index];
          return row.agentId == previous.agentId &&
              row.id == previous.id &&
              row.currentVersion == previous.currentVersion;
        })) {
      return;
    }
    await _search(store, agent, model, query, current);
  }

  OxMemoryRecord? sessionSummary(OxMemoryFtsHit hit) =>
      hit.layer != OxMemoryLayer.l1.key
      ? null
      : _summaries.where((row) => row.id == hit.id).singleOrNull;

  static List<OxMemoryRecord> _readSummaries(
    OxChatRuntimeController? runtime,
    String agent,
  ) =>
      runtime?.memoryConversationRecords(agent, includeOriginals: false) ??
      const [];

  Future<void> _search(
    OxMemoryStore? store,
    String agent,
    String model,
    String text,
    List<OxMemoryRecord> sessionSummaries,
  ) async {
    _job?.cancel();
    query = text.trim();
    _model = model;
    _revision = store?.revision;
    _summaries = sessionSummaries;
    result = null;
    error = null;
    final job = _job = store != null && query.isNotEmpty
        ? OxMemoryRecallJob()
        : null;
    loading = job != null;
    notifyListeners();
    if (store == null || job == null || _job != job) return;
    try {
      final response = await store.recall(
        agent,
        query,
        model: model,
        literalFallback: true,
        job: job,
        compareBge: OxBgePackage.isNeuralModel(model),
        sessionSummaries: sessionSummaries,
      );
      if (_job != job) return;
      result = response;
    } on OxMemoryStorageException catch (failure) {
      if (_job != job) return;
      error = failure.message;
    }
    _job = null;
    _revision = store.revision;
    loading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    clear();
    super.dispose();
  }
}

extension MemoryMatchLabel on OxMemoryFtsHit {
  String get matchLabel {
    if (isLiteral) return '原文匹配';
    return similarity == null ? '全文命中' : '语义命中';
  }

  String get scoreLabel {
    if (isLiteral) return matchLabel;
    final score = similarity;
    return score == null
        ? 'BM25 ${rank.toStringAsPrecision(3)}'
        : '余弦相似度 ${score.toStringAsFixed(2)}';
  }
}
