import 'dart:convert';
import 'dart:isolate';

import 'harness_types.dart';

/// 电脑终端在同一原生会话中登记的一轮可见文字。
class OxHarnessContinuation {
  const OxHarnessContinuation._(
    this.seq,
    this.turnId,
    this.status,
    this.createdAtMs,
    this.finishedAtMs,
    this.userText,
    this.assistantText,
    this.liveView,
  );

  final int seq, createdAtMs;
  final int? finishedAtMs;
  final String turnId, status, userText, assistantText;
  final String? liveView;
  bool get isTerminal => status != 'running';
}

class OxHarnessContinuationPage {
  OxHarnessContinuationPage._(
    this._owner,
    this._binding,
    this._digests, {
    required this.bridge,
    required this.nativeSession,
    required this.after,
    required this.retainedAfter,
    required this.nextAfter,
    required this.hasMore,
    required this.supportsSync,
    this.supportsLiveView = false,
    required this.turns,
  });

  final String bridge, nativeSession;
  final int after, retainedAfter, nextAfter;
  final bool hasMore, supportsSync, supportsLiveView;
  final List<OxHarnessContinuation> turns;
  final String _owner, _binding;
  final Map<String, int> _digests;

  bool get hasGap => retainedAfter > after;
  bool belongsTo(String owner, String binding) =>
      owner == _owner && binding == _binding;

  /// 只接受本页已结束轮次实际留存的正文摘要。
  bool acceptsRows(Map<String, String> rows) {
    final remaining = Map.of(_digests);
    for (final entry in rows.entries) {
      final count = remaining[entry.value] ?? 0;
      if (entry.key.isEmpty || entry.key.length > 1024 || count == 0) {
        return false;
      }
      remaining[entry.value] = count - 1;
    }
    return true;
  }

  factory OxHarnessContinuationPage.unsupported({
    required String owner,
    required String binding,
    required String bridge,
    required String nativeSession,
    required int after,
  }) => OxHarnessContinuationPage._(
    owner,
    binding,
    const {},
    bridge: bridge,
    nativeSession: nativeSession,
    after: after,
    retainedAfter: 0,
    nextAfter: after,
    hasMore: false,
    supportsSync: false,
    turns: const [],
  );

  static const maxCursor = 9007199254740991;
  static const _maxUtcSeconds = 8640000000000;
  static final _turnId = RegExp(r'^[0-9a-f]{32}$');
  static const _statuses = {
    'running',
    'completed',
    'failed',
    'stopped',
    'interrupted',
    'overflow',
  };

  static Future<OxHarnessContinuationPage> decode(
    String raw, {
    required String owner,
    required String binding,
    required String bridge,
    required String nativeSession,
    required String harness,
    required int after,
  }) => Isolate.run(
    () => OxHarnessContinuationPage.fromJson(
      jsonDecode(raw),
      owner: owner,
      binding: binding,
      bridge: bridge,
      nativeSession: nativeSession,
      harness: harness,
      after: after,
    ),
  );

  factory OxHarnessContinuationPage.fromJson(
    Object? json, {
    required String owner,
    required String binding,
    required String bridge,
    required String nativeSession,
    required String harness,
    required int after,
    bool allowSequenceGaps = false,
  }) {
    if (json is! Map ||
        json['ok'] != true ||
        json['session_id'] != bridge ||
        json['harness'] != harness ||
        (json.containsKey('native_session') &&
            json['native_session'] != nativeSession) ||
        (json.containsKey('after') &&
            (json['after'] is! int || json['after'] != after))) {
      throw OxHarnessException('电脑接续记录的会话或后端不匹配。');
    }
    final retained = json['retained_after'], next = json['next_after'];
    final more = json['has_more'], list = json['continuations'];
    if (after < 0 ||
        after > maxCursor ||
        retained is! int ||
        retained < 0 ||
        retained > maxCursor ||
        next is! int ||
        next < 0 ||
        next > maxCursor ||
        more is! bool ||
        list is! List ||
        list.length > 8) {
      throw OxHarnessException('电脑接续记录的分页信息无效。');
    }
    var cursor = retained > after ? retained : after;
    final ids = <String>{};
    final turns = <OxHarnessContinuation>[];
    final digests = <String, int>{};
    void track(String role, String text) {
      if (text.trim().isEmpty) return;
      final digest = OxHarnessHistoryRow(
        id: '',
        role: role,
        content: text,
      ).digest;
      digests[digest] = (digests[digest] ?? 0) + 1;
    }

    for (final item in list) {
      if (item is! Map) throw OxHarnessException('电脑接续轮次格式无效。');
      final seq = item['seq'], id = item['turn_id'], status = item['status'];
      final created = item['created_at'], finished = item['finished_at'];
      final user = item['user_text'], assistant = item['assistant_text'];
      if (seq is! int ||
          seq <= cursor ||
          (!allowSequenceGaps && seq != cursor + 1) ||
          seq > maxCursor ||
          id is! String ||
          id.length != 32 ||
          !_turnId.hasMatch(id) ||
          !ids.add(id) ||
          status is! String ||
          !_statuses.contains(status) ||
          created is! int ||
          created < 0 ||
          created > _maxUtcSeconds ||
          !item.containsKey('finished_at') ||
          (status == 'running'
              ? finished != null || turns.length != list.length - 1 || more
              : finished is! int ||
                    finished < created ||
                    finished > _maxUtcSeconds) ||
          user is! String ||
          assistant is! String ||
          (status != 'completed' && assistant.isNotEmpty) ||
          !_fitsText(user) ||
          !_fitsText(assistant)) {
        throw OxHarnessException('电脑接续轮次的顺序、状态、时间或正文无效。');
      }
      final view = item['live_view'];
      final liveView = status == 'running' && json['supports_live_view'] == true &&
              view is String && view.length == 12 && RegExp(r'^[A-Z2-7]{12}$').hasMatch(view)
          ? view
          : null;
      final turn = OxHarnessContinuation._(
        seq,
        id,
        status,
        created * 1000,
        finished == null ? null : (finished as int) * 1000,
        user,
        assistant,
        liveView,
      );
      turns.add(turn);
      if (turn.isTerminal) {
        cursor = seq;
        track('user', user);
        track('assistant', assistant);
      }
    }
    if (next != cursor || (more && turns.isEmpty)) {
      throw OxHarnessException('电脑接续记录的下一页游标无效。');
    }
    return OxHarnessContinuationPage._(
      owner,
      binding,
      digests,
      bridge: bridge,
      nativeSession: nativeSession,
      after: after,
      retainedAfter: retained,
      nextAfter: next,
      hasMore: more,
      supportsSync: true,
      supportsLiveView: json['supports_live_view'] == true,
      turns: List.unmodifiable(turns),
    );
  }

  static bool _fitsText(String text) =>
      text.length <= 512 * 1024 &&
      utf8.encode(jsonEncode(text)).length <= 512 * 1024;
}
