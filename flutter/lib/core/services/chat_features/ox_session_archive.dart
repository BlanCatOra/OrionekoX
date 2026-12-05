import 'dart:async';

import 'ox_archive_store.dart';

/// 会话类别。语音助手与桌面绑定会话并不等同于普通对话，归档策略也不同。
enum OxSessionKind {
  standard('standard'),
  assistantEphemeral('assistantEphemeral'),
  harnessLinked('harnessLinked');

  const OxSessionKind(this.wire);

  final String wire;

  static OxSessionKind parse(Object? raw) {
    for (final kind in values) {
      if (kind.wire == raw) return kind;
    }
    return standard;
  }
}

/// 语音封存的门槛：把误唤醒、短指令和真正的对话区分开。
///
/// 只有过门槛的语音会话才排队做摘要、才允许进记忆库；其余只封存原文。
abstract final class OxVoiceGate {
  static final _noise = RegExp(r'[\s，。！？、,.!?~…—\-]+');

  /// 一次性口令，说这些基本等于没说话。
  static const _throwaway = <String>{
    '喂',
    '在吗',
    '嗯',
    '嗯嗯',
    '好',
    '好的',
    '可以',
    '行',
    '谢谢',
    '取消',
    '算了',
    '没事',
    '不用了',
    '收到',
    '知道了',
  };

  static bool isThrowaway(String spoken) {
    final text = spoken.replaceAll(_noise, '');
    if (text.isEmpty) return true;
    if (text.length < 8) return true;
    return _throwaway.contains(text);
  }
}

/// 一次归档动作的回执。`elapsed` 只统计同步部分，不含落库。
class OxArchiveReceipt {
  const OxArchiveReceipt({
    required this.sessionId,
    required this.archived,
    required this.messageCount,
    required this.archivedThroughSeq,
    required this.queued,
    required this.elapsed,
  });

  final String sessionId;
  final bool archived;
  final int messageCount;
  final int archivedThroughSeq;
  final bool queued;
  final Duration elapsed;
}

/// 归档摘要：抽第一条用户诉求与最后一条助手回复，压成一句可回看的提要。
///
/// 本地抽取，不调模型，所以归档后立刻可用；后续接归纳模型时替换这个函数即可。
String summarizeArchivedRows(
  List<Map<String, dynamic>> rows, {
  int limit = 120,
}) {
  String textOf(Map<String, dynamic> row) =>
      (row['text'] as String? ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();
  String cut(String text) =>
      text.length <= limit ? text : '${text.substring(0, limit)}…';
  final asks = <String>[];
  String lastReply = '';
  for (final row in rows) {
    final text = textOf(row);
    if (text.isEmpty) continue;
    if (row['isUser'] == true) {
      asks.add(text);
    } else {
      lastReply = text;
    }
  }
  if (asks.isEmpty && lastReply.isEmpty) return '';
  final head = asks.isEmpty ? '' : '开头问的是「${cut(asks.first)}」';
  final tail = lastReply.isEmpty ? '' : '最后说到「${cut(lastReply)}」';
  final parts = [if (head.isNotEmpty) head, if (tail.isNotEmpty) tail];
  return '共 ${rows.length} 条。${parts.join('；')}';
}

/// 归档状态机：把会话原文从主 JSON 摘到冷库，并能原样恢复。
///
/// 顺序刻意做成“先写元数据与排队落库，落库确认后才释放内存”，
/// 这样点击归档是同步完成的（`< 50ms`），而崩溃发生在落库之前时原文仍在内存里，
/// 不会出现“归档成功但原文丢了”的状态。
class OxSessionArchive {
  OxSessionArchive(this.store);

  static const messagesKey = 'chatMessages';
  static const sessionsKey = 'chatSessions';

  final OxArchiveStore store;
  final Map<String, Future<void>> _pending = <String, Future<void>>{};
  Object? _lastError;

  /// 后台落库最近一次失败，用于界面降级为“已归档（待重试）”。
  Object? get lastError => _lastError;

  bool isPending(String sessionId) => _pending.containsKey(sessionId);

  bool isArchived(Map<String, dynamic> state, String sessionId) =>
      _sessionRow(state, sessionId)?['archived'] == true;

  OxSessionKind kindOf(Map<String, dynamic> state, String sessionId) =>
      OxSessionKind.parse(_sessionRow(state, sessionId)?['sessionKind']);

  /// 同步归档：写会话元数据 + 排入落库队列，落库成功后释放内存热窗。
  OxArchiveReceipt archive(
    Map<String, dynamic> state,
    String sessionId, {
    OxSessionKind kind = OxSessionKind.standard,
    DateTime? at,
  }) {
    final watch = Stopwatch()..start();
    final rows = _liveRows(state, sessionId);
    final previous = store.sessionOf(sessionId);
    if (rows.isEmpty && previous == null) {
      watch.stop();
      return OxArchiveReceipt(
        sessionId: sessionId,
        archived: false,
        messageCount: 0,
        archivedThroughSeq: 0,
        queued: false,
        elapsed: watch.elapsed,
      );
    }
    final stamp = (at ?? DateTime.now()).toUtc().toIso8601String();
    final cursor = rows.isNotEmpty
        ? rows.length - 1
        : (previous?.archivedThroughSeq ?? 0);
    final row = _sessionRow(state, sessionId);
    if (row != null) {
      row['archived'] = true;
      row['archivedAt'] = stamp;
      row['archivedThroughSeq'] = cursor;
      row['sessionKind'] = kind.wire;
    }
    if (rows.isNotEmpty) {
      _pending[sessionId] = _persist(
        state,
        sessionId,
        rows,
        kind,
        cursor,
        stamp,
        (row?['agentId'] as String?) ?? previous?.agentId ?? '',
      );
    }
    watch.stop();
    return OxArchiveReceipt(
      sessionId: sessionId,
      archived: true,
      messageCount: rows.isNotEmpty ? rows.length : (previous?.messageCount ?? 0),
      archivedThroughSeq: cursor,
      queued: rows.isNotEmpty,
      elapsed: watch.elapsed,
    );
  }

  /// 等待全部落库完成。测试与退出前调用。
  Future<void> flush() async {
    while (_pending.isNotEmpty) {
      await Future.wait(_pending.values.toList(growable: false));
    }
  }

  /// 只读回看：分页取归档原文，不解档、不动内存。
  List<Map<String, dynamic>> page(
    String sessionId, {
    int? beforeSeq,
    int limit = 50,
  }) => store.page(sessionId: sessionId, beforeSeq: beforeSeq, limit: limit);

  /// 从 L0 恢复：整段读回内存并取消归档标记，游标保留以免重复归纳。
  bool restore(Map<String, dynamic> state, String sessionId) {
    final stored = store.readAll(sessionId);
    if (stored.isEmpty) return false;
    final live = _liveRows(state, sessionId);
    final merged = live.isEmpty ? stored : live;
    final messages = state[messagesKey];
    if (messages is Map) {
      messages[sessionId] = merged;
    } else {
      state[messagesKey] = <String, dynamic>{sessionId: merged};
    }
    final row = _sessionRow(state, sessionId);
    if (row != null) {
      row['archived'] = false;
      row['restoredAt'] = DateTime.now().toUtc().toIso8601String();
    }
    return true;
  }

  /// 备份导出用：把冷库原文并回 `chatMessages`，避免导出后历史缺段。
  Map<String, dynamic> rehydrateForExport(Map<String, dynamic> state) {
    final archived = store.sessions();
    if (archived.isEmpty) return state;
    final messages = Map<String, dynamic>.from(
      (state[messagesKey] as Map?) ?? const <String, dynamic>{},
    );
    for (final session in archived) {
      final live = messages[session.sessionId];
      if (live is List && live.isNotEmpty) continue;
      final rows = store.readAll(session.sessionId);
      if (rows.isNotEmpty) messages[session.sessionId] = rows;
    }
    return Map<String, dynamic>.from(state)..[messagesKey] = messages;
  }

  /// 会话彻底删除时清库；恢复不调用它。
  void forget(Map<String, dynamic> state, String sessionId) {
    store.drop(sessionId);
    final messages = state[messagesKey];
    if (messages is Map) messages.remove(sessionId);
  }

  Future<void> _persist(
    Map<String, dynamic> state,
    String sessionId,
    List<Map<String, dynamic>> rows,
    OxSessionKind kind,
    int cursor,
    String stamp,
    String agentId,
  ) async {
    await Future<void>.delayed(Duration.zero);
    try {
      store.archiveAll(
        sessionId: sessionId,
        rows: rows,
        agentId: agentId,
        kind: kind.wire,
        archivedThroughSeq: cursor,
        archivedAt: DateTime.parse(stamp),
      );
      _lastError = null;
      final row = _sessionRow(state, sessionId);
      final messages = state[messagesKey];
      if (row?['archived'] == true && messages is Map) {
        messages.remove(sessionId);
      }
    } catch (error) {
      _lastError = error;
    } finally {
      _pending.remove(sessionId);
    }
  }

  Map? _sessionRow(Map<String, dynamic> state, String sessionId) {
    final sessions = state[sessionsKey];
    if (sessions is! List) return null;
    for (final entry in sessions) {
      if (entry is Map && entry['id'] == sessionId) return entry;
    }
    return null;
  }

  List<Map<String, dynamic>> _liveRows(
    Map<String, dynamic> state,
    String sessionId,
  ) {
    final messages = state[messagesKey];
    if (messages is! Map) return const <Map<String, dynamic>>[];
    final rows = messages[sessionId];
    if (rows is! List) return const <Map<String, dynamic>>[];
    return [
      for (final row in rows)
        if (row is Map) Map<String, dynamic>.from(row),
    ];
  }
}