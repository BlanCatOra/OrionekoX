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
      saveSession: binding != null && targetId == null,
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
    if (request?.reply case final reply?) {
      chat._cancelBoundReply(request!.session.id, reply);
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
      case 'send':
        final args = call.arguments;
        if (args is! Map ||
            args['id'] is! String ||
            args['text'] is! String ||
            _request != null ||
            chat._disposed) {
          return false;
        }
        final id = args['id'] as String;
        final prompt = (args['text'] as String).trim();
        if (id.isEmpty ||
            prompt.isEmpty ||
            prompt.length > OxChatRuntimeController.maxDraftChars) {
          return false;
        }
        unawaited(_send(id, prompt));
        return true;
      case 'cancel':
        final request = _request;
        if (request == null || request.id != call.arguments) return false;
        _request = null;
        if (request.reply case final reply?) {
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

  Future<void> _send(String id, String prompt) async {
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

  void _error(String id, String message) {
    unawaited(
      _publish('update', {
        'id': id,
        'state': 'failed',
        'message': message,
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
    if (_request?.reply != null) {
      _paint ??= Timer(const Duration(milliseconds: 45), _update);
    }
  }

  void _update() {
    _paint?.cancel();
    _paint = null;
    final request = _request;
    final reply = request?.reply;
    if (request == null || reply == null) return;
    final approval = _approval(request);
    final needsChat = [
      chat._pendingUserQuestion?._reply,
      chat._pendingMcpConnection?._reply,
      chat._pendingMcpElicitation?._reply,
      chat._pendingCredentialRequest?._reply,
    ].any((row) => identical(row, reply));
    final terminal =
        approval == null &&
        !needsChat &&
        reply.deliveryState != 'streaming' &&
        !reply.awaitingSegmentCommit;
    final state = approval != null
        ? 'approval'
        : needsChat
        ? 'continueInChat'
        : terminal
        ? reply.deliveryState
        : 'streaming';
    final text = reply.holdsStreamingText ? '' : reply.text;
    const previewLimit = 3200;
    final short = text.length <= previewLimit
        ? text
        : '${String.fromCharCodes(text.runes.take(previewLimit))}…';
    final snapshot = (
      state: state,
      text: short,
      id: approval?.id,
      submitting: approval?.submitting == true,
    );
    if (!terminal && request.previous == snapshot) return;
    request.previous = snapshot;
    if (terminal) _request = null;
    unawaited(
      _publish('update', {
        'id': request.id,
        'sessionId': request.session.id,
        'state': state,
        'text': short,
        if (terminal && state != 'sent')
          'message': ?chat.errorForSession(request.session.id),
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
}

class _AssistantRequest {
  _AssistantRequest(this.id, this.session);

  final String id;
  final OxChatSessionMeta session;
  OxChatMessage? reply;
  ({String state, String text, String? id, bool submitting})? previous;
}
