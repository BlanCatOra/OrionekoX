part of 'chat_runtime_state.dart';

extension OxAssistantDestination on OxChatRuntimeController {
  ({String agent, OxChatSessionMeta? session, bool saveSession})?
  systemAssistantDestination({String? sessionId}) {
    final providers = _appProviders;
    if (providers == null) return null;
    final binding = providers.systemAssistantBinding;
    final current = activeSession;
    final requested = sessionId == null
        ? null
        : sessions.where((row) => row.id == sessionId).firstOrNull;
    if (sessionId != null && requested == null) return null;
    final agent = requested?.agentId ?? binding?.agent ?? current.agentId;
    final targetId =
        sessionId ?? (binding == null ? current.id : binding.session);
    if (providers.activeAgentById(agent) == null) return null;
    final allowed = sessions.where(
      (row) => row.agentId == agent && !row.usesDesktopSettings,
    );
    final target = targetId == null
        ? (allowed.contains(current) ? current : allowed.firstOrNull)
        : allowed.where((row) => row.id == targetId).firstOrNull;
    if (targetId != null && target == null) return null;
    return (
      agent: agent,
      session: target,
      saveSession: binding?.agent == agent && binding?.session == null,
    );
  }
}

class _OxAssistantReply {
  _OxAssistantReply(this.chat);

  final OxChatRuntimeController chat;
  static const _channel = OxSystemAssistant.replyChannel;
  _AssistantRequest? _request;
  Timer? _paint;

  void attach() {
    _channel.setMethodCallHandler(_handle);
    chat.addListener(_schedule);
    unawaited(_publish('ready', true));
  }

  void dispose() {
    _channel.setMethodCallHandler(null);
    chat.removeListener(_schedule);
    _paint?.cancel();
    final request = _request;
    _request = null;
    if (request != null) {
      final voice = _detachVoice(request);
      if (voice != null) {
        voice.dispose();
      } else if (request.reply case final reply?) {
        chat._cancelBoundReply(request.session.id, reply);
      }
    }
  }

  Future<void> _publish(String method, Object body) async {
    try {
      await _channel.invokeMethod<void>(method, body);
    } on MissingPluginException {
      // 当前宿主已关闭助手面板。
    } on PlatformException {
      // 宿主关闭时仍保留已提交的会话消息。
    }
  }

  Future<Object?> _handle(MethodCall call) async {
    switch (call.method) {
      case 'destination':
        return _destination();
      case 'send':
      case 'speak':
        final args = call.arguments;
        if (args is! Map ||
            args['id'] is! String ||
            _request != null ||
            chat._disposed) {
          return false;
        }
        final id = args['id'] as String;
        final prompt = call.method == 'speak'
            ? null
            : (args['text'] is String ? (args['text'] as String).trim() : '');
        if (id.isEmpty ||
            prompt?.isEmpty == true ||
            (prompt?.length ?? 0) > OxChatRuntimeController.maxDraftChars) {
          return false;
        }
        final expected = args['destination'];
        final current = _destination();
        if (current == null ||
            expected is! Map ||
            current.entries.any((row) => expected[row.key] != row.value)) {
          _error(
            id,
            current == null ? '请选择可用的助手会话。' : '助手会话已变化，请核对后重试。',
            refreshTarget: true,
          );
          return true;
        }
        unawaited(_send(id, prompt));
        return true;
      case 'finishVoice':
        final request = _request;
        final voice = request?.voice;
        if (request?.id != call.arguments || voice == null) return false;
        unawaited(voice.finish());
        return true;
      case 'handoffVoice':
        final request = _request;
        if (request == null || request.id != call.arguments) return false;
        final voice = _detachVoice(request);
        if (voice == null) return false;
        request.reply ??= voice.boundReply;
        await voice.handoff();
        voice.dispose();
        if (!identical(_request, request)) return true;
        if (request.reply == null) {
          _request = null;
          await _publish('update', {
            'id': request.id,
            'state': 'interrupted',
            'terminal': true,
          });
        } else {
          _update();
        }
        return true;
      case 'cancel':
        final request = _request;
        if (request == null || request.id != call.arguments) return false;
        _request = null;
        final voice = _detachVoice(request);
        if (voice != null) {
          await voice.cancel();
          voice.dispose();
        } else if (request.reply case final reply?) {
          chat._cancelBoundReply(request.session.id, reply);
        }
        return true;
      case 'decide':
        final request = _request;
        final args = call.arguments;
        if (request == null ||
            args is! Map ||
            request.id != args['id'] ||
            args['approved'] is! bool ||
            request.reply == null) {
          return false;
        }
        final approval = _approval(request);
        if (approval == null ||
            approval.id != args['approval'] ||
            approval.submitting) {
          return false;
        }
        approval.decide(
          args['approved'] == true
              ? OxApprovalStatus.approved
              : OxApprovalStatus.rejected,
        );
        return true;
      default:
        throw MissingPluginException();
    }
  }

  Map<String, String?>? _destination() {
    final target = chat.systemAssistantDestination();
    if (target == null) return null;
    return {
      'agentId': target.agent,
      'agentName': chat._appProviders!.activeAgentById(target.agent)!.name,
      'sessionId': target.session?.id,
      'sessionTitle': target.session?.title,
    };
  }

  Future<void> _send(String id, String? prompt) async {
    final destination = chat.systemAssistantDestination();
    final providers = chat._appProviders;
    if (destination == null || providers == null) {
      _error(id, '请选择可用的助手会话。');
      return;
    }
    if (chat.inputBusyReason(destination.session?.id ?? chat.activeSessionId)
        case final error?) {
      _error(id, error);
      return;
    }
    final OxChatSessionMeta session;
    try {
      session =
          destination.session ??
          chat.createSession('助手对话', agentId: destination.agent, select: false);
      if (destination.saveSession) {
        providers.setSystemAssistantBinding((
          agent: destination.agent,
          session: session.id,
        ));
      }
    } on Exception {
      _error(id, '无法保存助手会话。');
      return;
    }
    final request = _AssistantRequest(id, session);
    _request = request;
    if (prompt == null) {
      await _startVoice(request, providers);
      return;
    }
    bool ownsInput() =>
        identical(_request, request) &&
        !chat._disposed &&
        chat.sessions.contains(session) &&
        session.agentId == destination.agent &&
        providers.activeAgentById(destination.agent) != null;
    try {
      final accepted = await chat._sendConfiguredMessage(
        prompt,
        target: session,
        assistantRequestId: id,
        onReplyBound: (reply, _) => request.reply = reply,
        inputIsCurrent: ownsInput,
      );
      if (!identical(_request, request)) return;
      if (request.reply == null) {
        _request = null;
        _error(
          id,
          chat.errorForSession(session.id) ??
              (accepted ? '无法读取助手回复。' : '未发送。请检查会话和模型。'),
        );
      } else {
        _update();
      }
    } on Exception {
      if (!identical(_request, request)) return;
      _request = null;
      if (request.reply case final reply?) {
        chat._cancelBoundReply(session.id, reply);
      }
      _error(id, '助手回复中断。请重试。');
    }
  }

  Future<void> _startVoice(
    _AssistantRequest request,
    OxAppProviders providers,
  ) async {
    final voice = OxVoiceConversation(
      chat,
      providers,
      target: request.session,
      assistantRequestId: request.id,
      audio: OxAndroidVoiceAudio(assistant: true),
    );
    request.voice = voice;
    voice.addListener(_schedule);
    voice.meter.addListener(_schedule);
    try {
      final settings = OxSpeechSettings.forAgent(providers, voice.agent);
      await voice.start(settings);
      if (identical(_request, request)) _update();
    } on Exception {
      if (!identical(_request, request)) return;
      _request = null;
      _detachVoice(request)?.dispose();
      _error(request.id, '无法开始语音，请检查 Agent 的语音档案。');
    }
  }

  OxVoiceConversation? _detachVoice(_AssistantRequest request) {
    final voice = request.voice;
    voice?.removeListener(_schedule);
    voice?.meter.removeListener(_schedule);
    request.voice = null;
    return voice;
  }

  void _error(String id, String message, {bool refreshTarget = false}) {
    unawaited(
      _publish('update', {
        'id': id,
        'state': 'failed',
        'message': message,
        if (refreshTarget) 'destination': _destination(),
        'terminal': true,
      }),
    );
  }

  ({
    String id,
    String title,
    String detail,
    bool submitting,
    bool phoneSystem,
    void Function(OxApprovalStatus) decide,
  })?
  _approval(_AssistantRequest request) {
    final reply = request.reply;
    if (reply == null) return null;
    final decision = chat.approvalFor(reply.id, sessionId: request.session.id);
    if (decision == null) return null;
    final tool = decision.tool;
    final harness = chat.harnessApprovalFor(
      reply.id,
      sessionId: request.session.id,
    );
    final id = tool?.id ?? harness?.id;
    if (id == null) return null;
    return (
      id: id,
      title: tool?.toolName ?? harness!.title,
      detail: tool?.argsSummary ?? harness!.detail,
      submitting: harness?.submitting == true,
      phoneSystem:
          tool?.toolName == OxPhoneSystemTool.name &&
          tool?.mcpLabel.isEmpty == true,
      decide: decision.decide,
    );
  }

  void _schedule() {
    final request = _request;
    if (request == null) return;
    request.reply ??= request.voice?.boundReply;
    if (request.reply != null || request.voice != null) {
      _paint ??= Timer(const Duration(milliseconds: 45), _update);
    }
  }

  void _update() {
    _paint?.cancel();
    _paint = null;
    final request = _request;
    if (request == null) return;
    final voice = request.voice;
    final reply = request.reply ??= voice?.boundReply;
    if (reply == null && voice == null) return;
    final approval = _approval(request);
    final needsChat =
        reply != null &&
        [
          chat._pendingUserQuestion?._reply,
          chat._pendingMcpConnection?._reply,
          chat._pendingMcpElicitation?._reply,
          chat._pendingCredentialRequest?._reply,
        ].any((row) => identical(row, reply));
    final terminal = voice != null
        ? !voice.active
        : approval == null &&
              !needsChat &&
              reply!.deliveryState != 'streaming' &&
              !reply.awaitingSegmentCommit;
    final state = terminal && voice != null
        ? switch (voice.phase) {
            OxVoicePhase.interrupted => 'interrupted',
            _ => voice.notice.isEmpty ? 'sent' : 'failed',
          }
        : approval != null
        ? 'approval'
        : needsChat
        ? 'continueInChat'
        : terminal
        ? reply!.deliveryState
        : switch (voice?.phase) {
            OxVoicePhase.idle => 'voiceStarting',
            OxVoicePhase.recording => 'listening',
            OxVoicePhase.recognizing => 'transcribing',
            OxVoicePhase.segmenting ||
            OxVoicePhase.synthesizing => 'synthesizing',
            OxVoicePhase.playing => 'speaking',
            _ => 'streaming',
          };
    final preview = _preview(
      reply?.holdsStreamingText == true
          ? reply!.visibleTextAt(DateTime.now().millisecondsSinceEpoch)
          : reply?.text ?? voice?.replyText ?? '',
    );
    final heard = _preview(voice?.heard ?? '');
    final meter = state == 'listening' ? voice?.meter.value : null;
    final snapshot = (
      state: state,
      text: preview,
      heard: heard,
      recordedMs: meter?.$1 ?? 0,
      id: approval?.id,
      submitting: approval?.submitting == true,
    );
    if (!terminal && request.previous == snapshot) return;
    request.previous = snapshot;
    if (terminal) {
      _request = null;
      _detachVoice(request)?.dispose();
    }
    unawaited(
      _publish('update', {
        'id': request.id,
        'sessionId': request.session.id,
        'sessionTitle': request.session.title,
        'state': state,
        'text': preview,
        if (voice != null) 'heard': heard,
        if (meter != null) 'levels': meter.$2,
        if (terminal && state != 'sent')
          'message':
              ?(voice?.notice ?? chat.errorForSession(request.session.id)),
        if (approval != null) ...{
          'approval': approval.id,
          'title': approval.title,
          'detail': approval.detail,
          'submitting': approval.submitting,
          if (approval.phoneSystem) 'phoneSystem': true,
        },
        'terminal': terminal,
      }),
    );
  }

  String _preview(String text) {
    const limit = 3200;
    return text.length <= limit
        ? text
        : '${String.fromCharCodes(text.runes.take(limit))}…';
  }
}

class _AssistantRequest {
  _AssistantRequest(this.id, this.session);

  final String id;
  final OxChatSessionMeta session;
  OxChatMessage? reply;
  OxVoiceConversation? voice;
  ({
    String state,
    String text,
    String heard,
    int recordedMs,
    String? id,
    bool submitting,
  })?
  previous;
}
