part of 'chat_runtime_state.dart';

class _ChatFeedback {
  const _ChatFeedback({
    required this.agent,
    required this.message,
    required this.digest,
    required this.kind,
    required this.value,
    required this.at,
    this.segment,
  });

  final String agent, message, digest, kind, value;
  final int at;
  final int? segment;

  Map<String, Object> toJson() => {
    'agent': agent,
    'message': message,
    'digest': digest,
    'kind': kind,
    'value': value,
    'at': at,
    if (segment != null) 'segment': segment!,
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
        segment: switch (raw) { {'segment': int i} => i, _ => null },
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
    String value, {
    int? segment,
  }) {
    if (!_acceptsChatFeedback(session, message)) return false;
    session._pendingChatFeedback.removeWhere(
      (event) =>
          event.agent == session.agentId &&
          event.message == message.id &&
          event.kind == kind && event.segment == segment,
    );
    session._pendingChatFeedback.add(
      _ChatFeedback(
        agent: session.agentId,
        message: message.id,
        digest: OxHarnessDigest.sha256Hex(message.text),
        kind: kind,
        value: value,
        segment: segment,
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
      final part = event.segment;
      final now = DateTime.now().millisecondsSinceEpoch;
      if (part != null && (part < 0 || part >= target.replySegments.length ||
          target.replySegments[part].availableAt > now)) continue;
      final excerpt = part == null
          ? target.visibleTextAt(now)
          : target.replySegments[part].text;
      events.add(event);
      rows.add({
        'kind': event.kind,
        'target': target.isUser ? 'user' : 'agent',
        if (event.kind == 'reaction') 'emoji': event.value,
        if (part != null) 'part': part + 1,
        'excerpt': excerpt.characters.take(80).join(),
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
    bool Function()? gestureAllowed;
    final contact = providers.agentContact;
    if (contact != null && contact.available(agent.id, session.id)) {
      final gestures = [
        for (final e in _captureChatFeedback(session).events)
          if (e.kind == 'pat') e.value == 'agent' ? '拍了拍 Agent' : '拍了拍自己'
          else if (e.value.isNotEmpty) e.value,
      ];
      gestureAllowed = contact.feedback(agent.id,session.id,gestures);
      if (gestureAllowed == null) return;
    }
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
          gestureAllowed,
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
    bool Function()? gestureAllowed,
  ) async {
    bool ownsConversation() {
      if (gestureAllowed?.call() == false) return false;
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
      final rules = answer == skip
          ? null : providers.waifuStore.resolve(agent.id, providers.replyMode);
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
              replyRules: rules?.mode == 'off' ? null : rules,
            );
      if (reply != null) {
        _completeReplyBody(reply);
        rows.add(reply);
      }
      if (!_persistSafely()) {
        session._pendingChatFeedback = previous;
        if (reply != null) {
          rows.remove(reply);
          _uncommittedReplies.remove(reply);
        }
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

extension OxChatContactDecision on OxChatRuntimeController {
  void forgetPendingContactFeedback(String agent, String sessionId) {
    final target = sessions.where((s) => s.id == sessionId && s.agentId == agent).firstOrNull;
    if (target == null) return;
    if (activeSessionId == sessionId) _cancelChatFeedbackProbe();
    _finishChatFeedback(target, target._pendingChatFeedback.toList());
  }

  /// One tools-free request produces both the intention and the optional reply.
  Future<bool> considerContact(
    OxChatTaskRef task,
    String prompt,
    Map<String, dynamic> plan, {
    required bool Function() permitted,
    required void Function(void Function()) bindCancel,
    required void Function(
      String feeling, String topic, bool send, String pace, bool repeated,
      ({int minutes, String topic})? next,
    ) record,
  }) async {
    final session = sessions.firstWhere(
      (s) => s.id == task.session && s.agentId == task.agent,
    );
    final providers = _appProviders!;
    final agent = providers.activeAgentById(task.agent)!;
    final destination = _resolveConfiguredApiChatModel(
      providers,
      agent,
      session,
    );
    if (destination == null ||
        session.usesDesktopSettings ||
        harnessConfigForSession(session) != null)
      throw StateError('会话需要可用的 API 模型。');
    final (:provider, :model) = destination;
    final captured = _captureChatFeedback(session);
    if (plan['action'] == 'feedback' &&
        !captured.events.any((e) => e.value.isNotEmpty)) {
      record('', '', false, '', false, null);
      _finishChatFeedback(session, captured.events);
      return false;
    }
    void check() {
      if (_disposed ||
          !permitted() ||
          !sessions.contains(session) ||
          session.agentId != task.agent ||
          !identical(providers.activeAgentById(task.agent), agent) ||
          _resolveConfiguredApiChatModel(providers, agent, session) !=
              destination ||
          _inputBusyReason(session.id, independentContact: true) != null ||
          _captureChatFeedback(session).json != captured.json) {
        throw StateError('会话或授权已变更，停止主动联系。');
      }
    }

    check();
    final protocol = OxProviderRegistry.resolve(provider.protocol);
    final stream = OxChatStreamService();
    bindCancel(stream.stop);
    final replyText = StringBuffer();
    bool completed = false, invalid = false;
    final instructions = providers.composeModularSystemPrompt(
      agent,
      sourceAvailable: memorySourceAvailable,
    );
    final seed = jsonEncode({
      if (plan['action']=='plan') 'planned': {'feeling':plan['feeling'], 'topic':plan['topic']},
      'recent':plan['recent'],
      'unanswered':plan['sent'],
      'limit':plan['limit'],
      if (plan['idle_minutes'] != null) 'idle_minutes':plan['idle_minutes'],
      if (plan['next_topic'] != null) 'planned_topic':plan['next_topic'],
      if (plan['deferred'] == true) 'deferred':true,
    });
    final request = protocol.buildRequestBody(
      model: model,
      maxTokens: 1024,
      messages: [
        if (instructions.isNotEmpty)
          {'role': 'system', 'content': instructions},
        ..._recentFeedbackContext(session),
        {
          'role': 'user',
          'content': _withChatFeedback(
            '现在是 ${DateTime.now()}。近期互动按新到旧排列，minutes_ago 是距现在的分钟数。$seed'
            '根据经过的时间和后续互动，重新判断自己的感受。接上一个具体细节，有新话可说再联系。'
            '避免泛泛问候、催回复、复述旧话或推断用户的情绪和处境。没有依据或新话题可以不发。'
            '联系偏好：$prompt\n'
            '只输出 JSON 对象。想联系时输出 {"send":true,"feeling":"自己的感受","topic":"话题","message":"想说的话"}。'
            '可按当前语气给这次的 pace 填 brisk（轻快）或 gentle（舒缓）。'
            '暂不联系时输出 {"send":false,"feeling":"自己的感受"}。感受用一句话概括。'
            '想稍后继续聊，或现在不发而改天再判断，可附 next_minutes（1 至 43200 的整数）和 next_topic（具体话题）。'
            '每次可自行安排，遵守免打扰、最短间隔和未回复上限（limit 为 0 表示不限）。暂缓后继续判断需有具体话题和时间，并遵守空闲检查间隔 idle_minutes。',
            captured.json,
          ),
        },
      ],
    );
    try {
      await stream
          .streamWithProtocol(
            protocol: protocol,
            timeoutSec: 60,
            endpoint: protocol.resolveChatUri(
              baseUrl: provider.endpoint,
              model: model,
              apiKey: provider.apiKey,
              authTypeOverride: provider.authType,
            ),
            headers: protocol.buildAuthHeaders(
              apiKey: provider.apiKey,
              headerName: provider.authHeaderName,
              authTypeOverride: provider.authType,
              customHeaders: provider.customHeaders,
            ),
            sessionId: session.id,
            body: request,
            beforeRequestWrite: check,
            onProtocolEnd: (end) =>
                completed = end == OxStreamCompletion.completed,
            onDelta: (_, text) {
              if (replyText.length + text.length > 8192) {
                invalid = true;
                stream.stop();
              } else {
                replyText.write(text);
              }
            },
            onDone: (_) {},
            onToolCall: (_, _) => invalid = true,
            onError: (_, _) => invalid = true,
          )
          .timeout(const Duration(seconds: 60), onTimeout: stream.stop);
    } catch (_) {
      throw StateError('模型未完成主动联系判断。');
    } finally {
      stream.stop();
    }
    check();
    if (!completed || invalid) throw StateError('模型未完成主动联系判断。');
    const bad = FormatException('模型未返回有效的联系意愿。');
    Object? parsed;
    try {
      final content = replyText.toString().trim();
      final fence = RegExp(
        r'^```(?:json)?[ \t]*\r?\n(.+)\r?\n```$',
        caseSensitive: false,
        dotAll: true,
      ).firstMatch(content);
      parsed = jsonDecode(fence?.group(1) ?? content);
    } on FormatException {
      throw bad;
    }
    if (parsed is! Map || parsed['send'] is! bool) throw bad;
    String field(String key, int max) {
      final raw = (parsed as Map)[key];
      if (raw is! String || raw.trim().isEmpty || raw.length > max) throw bad;
      return raw.trim();
    }

    final feeling = field('feeling', 80);
    final minutes = parsed['next_minutes'];
    final proposed = parsed['next_topic'] ?? parsed['topic'];
    final nextTopic = proposed is String ? proposed.trim() : '';
    final next = minutes is int && minutes >= 1 && minutes <= 43200 &&
            nextTopic.length <= 320
        ? (minutes: minutes, topic: nextTopic)
        : null;
    if (parsed['send'] == false) {
      record(feeling, next?.topic ?? '', false, '', false, next);
      _finishChatFeedback(session, captured.events);
      return false;
    }
    final topic = field('topic', 320);
    final answer = field('message', 2048);
    String normalize(String text) => text.toLowerCase().replaceAll(
      RegExp(r'[\s,，。.!！?？…～~]+'), '',);
    final body = normalize(answer);
    final repeated = body.isEmpty || messagesOf(session.id).reversed
        .where((m) => !m.isUser && m.deliveryState == 'sent' && m.isModelHistory)
        .take(8).any((m) => normalize(m.text) == body);
    if (repeated) {
      record(feeling, topic, false, '', true, null);
      _finishChatFeedback(session, captured.events);
      return false;
    }
    final requested = parsed['pace'];
    final base = providers.waifuStore.resolve(agent.id, providers.replyMode);
    final rules = base.withPace(requested is String ? requested : '');
    final pace = identical(rules, base) ? '' : requested as String;
    final input = OxChatMessage(
      id: task.turn,
      isUser: true,
      text: prompt,
      rawMarkdown: prompt,
      model: model,
      inputSource: OxChatInputSource.workflow,
    );
    final reply = OxChatMessage(
      id: task.message,
      turnId: task.turn,
      isUser: false,
      text: answer,
      rawMarkdown: answer,
      model: model,
      replyRules: rules.mode == 'off' ? null : rules,
    );
    final rows = _sessionMessages.putIfAbsent(session.id, () => []);
    if (rows.any((r) => r.id == task.turn || r.id == task.message))
      throw StateError('这次联系已有会话记录。');
    reply._contactReply = true;
    record(feeling, topic, true, pace, false, next);
    _completeReplyBody(reply);
    final before = session.updatedAt;
    final feedback = session._pendingChatFeedback.toList();
    session.updatedAt = DateTime.now().toUtc().toIso8601String();
    session._pendingChatFeedback.removeWhere(captured.events.contains);
    rows.addAll([input, reply]);
    if (!_persistSafely()) {
      rows.remove(reply);
      rows.remove(input);
      _uncommittedReplies.remove(reply);
      session.updatedAt = before;
      session._pendingChatFeedback = feedback;
      throw StateError('主动联系未保存。');
    }
    _notifySafely();
    return true;
  }
}
