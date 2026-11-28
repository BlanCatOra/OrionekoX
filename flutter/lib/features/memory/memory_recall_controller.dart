import 'package:flutter/foundation.dart';
import 'package:orionekox/core/services/memory/ox_bge_package.dart';
import 'package:orionekox/core/services/memory/ox_memory_recall.dart';
import 'package:orionekox/core/services/ox_memory_fts_service.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';

/// 只展示当前页面最近一次查询的结果。
class MemoryRecallController extends ChangeNotifier {
  OxMemoryRecallJob? _job;
  double returnOffset = 0;
  int? _revision;
  String? _model;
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
    Iterable<OxMemoryRecord> sessionSummaries = const [],
  }) async {
    _job?.cancel();
    query = text.trim();
    _model = model;
    _revision = store?.revision;
    result = null;
    error = null;
    final job = _job = store != null && query.isNotEmpty ? OxMemoryRecallJob() : null;
    loading = job != null;
    notifyListeners();
    if (store == null || job == null || _job != job) return;
    try {
      final response = await store.recall(
        agent, query, model: model, literalFallback: true, job: job,
        compareBge: model == OxBgePackage.model,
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
