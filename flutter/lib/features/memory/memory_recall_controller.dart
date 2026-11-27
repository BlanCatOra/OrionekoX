import 'package:flutter/foundation.dart';
import 'package:orionekox/core/services/memory/ox_memory_recall.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';

/// 只展示当前页面最近一次查询的结果。
class MemoryRecallController extends ChangeNotifier {
  int _request = 0;
  int? _revision;
  String? _model;
  String query = '';
  bool loading = false;
  String? error;
  OxMemoryRecallResult? result;

  bool needsRefresh(OxMemoryStore? store, String model) =>
      query.isNotEmpty && (store?.revision != _revision || _model != model);

  void clear() {
    _request++;
    query = '';
    loading = false;
    error = null;
    result = null;
  }

  Future<void> search(
    OxMemoryStore? store,
    String agent,
    String model,
    String text,
  ) async {
    final request = ++_request;
    query = text.trim();
    _model = model;
    _revision = store?.revision;
    result = null;
    error = null;
    loading = store != null && query.isNotEmpty;
    notifyListeners();
    if (store == null || query.isEmpty) return;
    try {
      final response = await store.recall(agent, query, model: model);
      if (request != _request) return;
      result = response;
    } on OxMemoryStorageException catch (failure) {
      if (request != _request) return;
      error = failure.message;
    }
    _revision = store.revision;
    loading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _request++;
    super.dispose();
  }
}
