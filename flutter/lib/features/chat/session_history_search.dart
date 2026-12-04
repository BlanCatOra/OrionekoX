part of 'session_list_page.dart';

/// 历史检索的目标。仅标题或智能体匹配时，消息标识为空。
typedef OxSessionHistoryTarget = ({
  String agentId,
  String sessionId,
  String messageId,
  String query,
});

extension OxSessionHistoryLocation on OxSessionHistoryTarget {
  bool matches(OxChatRuntimeController runtime, OxAppProviders? providers) {
    final session = runtime.sessions
        .where((s) => s.id == sessionId && s.agentId == agentId)
        .firstOrNull;
    if (session == null || query.isEmpty) return false;
    final pattern = OxSearchText.literal(query);
    if (messageId.isEmpty) {
      return pattern.hasMatch(session.title) ||
          pattern.hasMatch(sessionHistoryAgentName(runtime, providers, agentId));
    }
    final row = runtime
        .searchMessagesOf(sessionId)
        .where((m) => m.id == messageId)
        .firstOrNull;
    return row != null &&
        pattern.hasMatch(
          row.visibleTextAt(DateTime.now().millisecondsSinceEpoch),
        );
  }
}

String sessionHistoryAgentName(
  OxChatRuntimeController runtime,
  OxAppProviders? providers,
  String id,
) => providers == null
    ? runtime.agentLabelOf(id)
    : providers.agentById(id)?.name ?? id;

typedef _HistoryLine = ({
  String agentId,
  String sessionId,
  String id,
  int ordinal,
  String author,
  String time,
  String text,
});

Map<String, List<_HistoryLine>> _findHistory(
  ({String query, List<_HistoryLine> lines}) input,
) {
  final pattern = OxSearchText.literal(input.query);
  final hits = <String, List<_HistoryLine>>{};
  for (final line in input.lines) {
    final match = pattern.firstMatch(line.text);
    if (match == null) continue;
    (hits[line.sessionId] ??= []).add((
      sessionId: line.sessionId,
      agentId: line.agentId,
      id: line.id,
      ordinal: line.ordinal,
      author: line.author,
      time: line.time,
      text: OxSearchText.snippet(
        line.text,
        match,
      ).replaceAll(RegExp(r'\s+'), ' ').trim(),
    ));
  }
  return hits;
}
