part of 'chat_runtime_state.dart';

class _ChatFeedback {
  const _ChatFeedback({
    required this.agent,
    required this.message,
    required this.digest,
    required this.kind,
    required this.value,
    required this.at,
  });

  final String agent, message, digest, kind, value;
  final int at;

  Map<String, Object> toJson() => {
    'agent': agent,
    'message': message,
    'digest': digest,
    'kind': kind,
    'value': value,
    'at': at,
  };

  static _ChatFeedback? fromJson(Object? raw) {
    if (raw
        case {
          'agent': final String agent,
          'message': final String message,
          'digest': final String digest,
          'kind': final String kind,
          'value': final String value,
          'at': final int at,
        }
        when agent.isNotEmpty &&
            message.isNotEmpty &&
            RegExp(r'^[0-9a-f]{64}$').hasMatch(digest) &&
            at > 0 &&
            (kind == 'pat' && const {'user', 'agent'}.contains(value) ||
                kind == 'reaction' &&
                    (value.isEmpty ||
                        oxChatReactionChoices.containsKey(value)))) {
      return _ChatFeedback(
        agent: agent,
        message: message,
        digest: digest,
        kind: kind,
        value: value,
        at: at,
      );
    }
    return null;
  }
}

String _withChatFeedback(String prompt, String feedback) => feedback.isEmpty
    ? prompt
    : '$prompt\n\n【本会话互动】最近的拍一拍和表情。可按对话语境选择是否回应。\n$feedback';

extension OxChatFeedback on OxChatRuntimeController {
  bool _acceptsChatFeedback(OxChatSessionMeta session, OxChatMessage message) =>
      !message.fromTranscript &&
      (_appProviders?.activeAgentById(session.agentId) != null) &&
      (message.cardGreeting == null ||
          message.cardGreeting!.agentId == session.agentId) &&
      session.desktopPetId.isEmpty &&
      identical(
        messagesOf(session.id)
            .where((row) => row.id == message.id)
            .singleOrNull,
        message,
      );

  void _stageChatFeedback(
    OxChatSessionMeta session,
    OxChatMessage message,
    String kind,
    String value,
  ) {
    if (!_acceptsChatFeedback(session, message)) return;
    session._pendingChatFeedback.removeWhere(
      (event) =>
          event.agent == session.agentId &&
          event.message == message.id &&
          event.kind == kind,
    );
    session._pendingChatFeedback.add(
      _ChatFeedback(
        agent: session.agentId,
        message: message.id,
        digest: OxHarnessDigest.sha256Hex(message.text),
        kind: kind,
        value: value,
        at: DateTime.now().microsecondsSinceEpoch,
      ),
    );
    if (session._pendingChatFeedback.length > 12)
      session._pendingChatFeedback.removeAt(0);
  }

  String? recordChatPat(OxChatMessage message) {
    final session = activeSession;
    if (!_acceptsChatFeedback(session, message)) return '当前会话没有可接收互动的 Agent';
    final previous = session._pendingChatFeedback.toList();
    _stageChatFeedback(
      session,
      message,
      'pat',
      message.isUser ? 'user' : 'agent',
    );
    if (_persistSafely()) return null;
    session._pendingChatFeedback = previous;
    return '拍一拍未保存，请重试';
  }

  ({List<_ChatFeedback> events, String json}) _captureChatFeedback(
    OxChatSessionMeta session,
  ) {
    if (session._pendingChatFeedback.isEmpty) return (events: const [], json: '');
    final messages = {for (final row in messagesOf(session.id)) row.id: row};
    final rows = <Map<String, Object>>[];
    final events = <_ChatFeedback>[];
    for (final event in session._pendingChatFeedback) {
      final target = messages[event.message];
      if (target == null ||
          event.agent != session.agentId ||
          event.digest != OxHarnessDigest.sha256Hex(target.text))
        continue;
      events.add(event);
      rows.add({
        'kind': event.kind,
        'target': target.isUser ? 'user' : 'agent',
        if (event.kind == 'reaction') 'emoji': event.value,
        'excerpt': target
            .visibleTextAt(DateTime.now().millisecondsSinceEpoch)
            .characters
            .take(80)
            .join(),
      });
    }
    return (events: events, json: rows.isEmpty ? '' : jsonEncode(rows));
  }

  void _finishChatFeedback(
    OxChatSessionMeta session,
    List<_ChatFeedback> events,
  ) {
    if (events.isEmpty || !sessions.contains(session)) return;
    final previous = session._pendingChatFeedback.toList();
    session._pendingChatFeedback.removeWhere(events.contains);
    if (!_persistSafely()) session._pendingChatFeedback = previous;
  }
}
