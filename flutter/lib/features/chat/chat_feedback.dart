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
                        oxIsChatReaction(value)))) {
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

  bool _stageChatFeedback(
    OxChatSessionMeta session,
    OxChatMessage message,
    String kind,
    String value,
  ) {
    if (!_acceptsChatFeedback(session, message)) return false;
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
    if (session._pendingChatFeedback.length > 12) {
      session._pendingChatFeedback.removeAt(0);
    }
    return true;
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
    if (_persistSafely()) {
      _scheduleChatFeedback(session);
      return null;
    }
    session._pendingChatFeedback = previous;
    return '拍一拍未保存，请重试';
  }

  ({List<_ChatFeedback> events, String json}) _captureChatFeedback(
    OxChatSessionMeta session,
  ) {
    if (session._pendingChatFeedback.isEmpty)
      return (events: const [], json: '');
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

  void _cancelChatFeedbackProbe() {
    _chatFeedbackTimer?.cancel();
    _chatFeedbackTimer = null;
    final stream = _chatFeedbackProbe;
    _chatFeedbackProbe = null;
    stream?.stop();
  }

  void _scheduleChatFeedback(OxChatSessionMeta session) {
    final providers = _appProviders;
    final agent = providers?.activeAgentById(session.agentId);
    if (providers == null ||
        agent == null ||
        _groupDispatch != null ||
        session.usesDesktopSettings ||
        harnessConfigForSession(session) != null) {
      return;
    }
    final destination = _resolveConfiguredApiChatModel(providers, agent, session);
    if (destination == null) return;
    final (:provider, :model) = destination;
    _cancelChatFeedbackProbe();
    final revision = sessionSelectionRevision;
    _chatFeedbackTimer = Timer(const Duration(milliseconds: 750), () {
      _chatFeedbackTimer = null;
      unawaited(
        _replyToChatFeedback(
          session,
          revision,
          providers,
          agent,
          provider,
          model,
        ),
      );
    });
  }

  // Only visible conversation text belongs in an interaction request.
  List<Map<String, dynamic>> _recentFeedbackContext(OxChatSessionMeta session) {
    final rows = _sessionMessages[session.id];
    if (rows == null) return const [];
    final now = DateTime.now().millisecondsSinceEpoch;
    final selected = <int>{};
    bool eligible(OxChatMessage row) =>
        row.deliveryState == 'sent' && !row.fromTranscript &&
        !(row.isUser && row.inputSource.isBackground) &&
        !row.isHistoricalOnly && !row.isLocalSummary && !row.isCardGreeting &&
        !row.isImageGenerationReply && row.remoteOrigin.isEmpty &&
        row.backend.isEmpty && row.text.trim().isNotEmpty;
    if (session._pendingChatFeedback.lastOrNull case final event?) {
      final target = rows.lastIndexWhere((row) => row.id == event.message);
      if (target >= 0 && eligible(rows[target])) {
        selected.add(target);
        for (var i = target - 1; i >= 0; i--) {
          if (rows[i].isUser && eligible(rows[i])) {
            selected.add(i);
            break;
          }
        }
      }
    }
    for (var i = rows.length - 1; i >= 0 && selected.length < 6; i--) {
      if (eligible(rows[i])) selected.add(i);
    }
    final context = <Map<String, dynamic>>[];
    for (final i in selected.toList()..sort()) {
      final row = rows[i];
      final text = row.visibleTextAt(now).characters.take(400).join().trim();
      if (text.isEmpty) continue;
      context.add({'role': row.isUser ? 'user' : 'assistant', 'content': text});
    }
    return context;
  }

  Future<void> _replyToChatFeedback(
    OxChatSessionMeta session,
    int revision,
    OxAppProviders providers,
    OxAgentSummary agent,
    OxProviderConfig provider,
    String model,
  ) async {
    bool ownsConversation() {
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      final destination = _resolveConfiguredApiChatModel(providers, agent, session);
      return !_disposed &&
          (lifecycle == null || lifecycle == AppLifecycleState.resumed) &&
          identical(activeSession, session) &&
          sessionSelectionRevision == revision &&
          session.agentId == agent.id &&
          identical(providers.activeAgentById(agent.id), agent) &&
          identical(destination?.provider, provider) &&
          destination?.model == model &&
          inputBusyReason(session.id) == null;
    }

    if (!ownsConversation()) return;
    final captured = _captureChatFeedback(session);
    if (captured.events.isEmpty) return;
    final stream = OxChatStreamService();
    _chatFeedbackProbe = stream;
    bool ownsRequest() =>
        identical(_chatFeedbackProbe, stream) &&
        ownsConversation() &&
        captured.events.every(session._pendingChatFeedback.contains);

    const skip = '<skip/>';
    final response = StringBuffer();
    var completed = false;
    var requestedTool = false;
    try {
      final protocol = OxProviderRegistry.resolve(provider.protocol);
      final endpoint = protocol.resolveChatUri(
        baseUrl: provider.endpoint,
        model: model,
        apiKey: provider.apiKey,
        authTypeOverride: provider.authType,
      );
      final instructions = providers.composeModularSystemPrompt(
        agent,
        sourceAvailable: memorySourceAvailable,
      );
      final request = protocol.buildRequestBody(
        model: model,
        maxTokens: 512,
        messages: [
          if (instructions.isNotEmpty)
            {'role': 'system', 'content': instructions},
          ..._recentFeedbackContext(session),
          {
            'role': 'user',
            'content': _withChatFeedback(
              '用户刚与你互动。按对话语境选择回应。若无需发消息，只输出 $skip。',
              captured.json,
            ),
          },
        ],
      );
      await stream
          .streamWithProtocol(
            protocol: protocol,
            timeoutSec: 15,
            endpoint: endpoint,
            headers: protocol.buildAuthHeaders(
              apiKey: provider.apiKey,
              headerName: provider.authHeaderName,
              authTypeOverride: provider.authType,
              customHeaders: provider.customHeaders,
            ),
            body: request,
            sessionId: session.id,
            beforeRequestWrite: () {
              if (!ownsRequest()) throw const FormatException('互动已取消');
            },
            onProtocolEnd: (end) =>
                completed = end == OxStreamCompletion.completed,
            onDelta: (_, text) => response.write(text),
            onDone: (_) {},
            onToolCall: (_, _) => requestedTool = true,
            onError: (_, _) => completed = false,
          )
          .timeout(const Duration(seconds: 15), onTimeout: stream.stop);
      if (!completed || requestedTool || !ownsRequest()) return;
      final answer = response.toString().trim();
      if (answer.isEmpty) return;
      final rows = _sessionMessages[session.id];
      if (rows == null) return;
      final previous = session._pendingChatFeedback.toList();
      session._pendingChatFeedback.removeWhere(captured.events.contains);
      final reply = answer == skip
          ? null
          : OxChatMessage(
              id: 'interaction_${DateTime.now().microsecondsSinceEpoch}',
              isUser: false,
              text: answer,
              rawMarkdown: answer,
              model: model,
              inputSource: OxChatInputSource.interaction,
            );
      if (reply != null) rows.add(reply);
      if (!_persistSafely()) {
        session._pendingChatFeedback = previous;
        if (reply != null) rows.remove(reply);
      } else if (reply != null) {
        _notifySafely();
      }
    } catch (_) {
      // 保留互动，随用户下一轮发送。
    } finally {
      if (identical(_chatFeedbackProbe, stream)) _chatFeedbackProbe = null;
    }
  }
}
