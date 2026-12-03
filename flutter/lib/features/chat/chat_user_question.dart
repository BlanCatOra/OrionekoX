part of 'chat_runtime_state.dart';

/// 同一待答请求中尚未提交的答题状态。
class OxUserQuestionDraft {
  OxUserQuestionDraft({
    required this.questionIndex,
    required Map<String, OxUserQuestionAnswer> answers,
    required Map<String, String> inputText,
  }) : answers = Map.unmodifiable(answers),
       inputText = Map.unmodifiable(inputText);

  final int questionIndex;
  final Map<String, OxUserQuestionAnswer> answers;
  final Map<String, String> inputText;
}

/// 当前 API 工具调用正在等待的答复。对象身份绑定这一次显示的表单。
class OxPendingUserQuestion {
  OxPendingUserQuestion._(
    this._owner,
    this._reply,
    this._checkCurrent, {
    required this.questions,
    required this.callId,
  });

  final OxUserQuestionnaire questions;
  final String callId;
  final OxToolContext _owner;
  final OxChatMessage _reply;
  final void Function() _checkCurrent;
  final _completion = Completer<OxUserQuestionnaireResponse>();
  OxUserQuestionDraft? _draft;

  String get sessionId => _owner.sessionId;
  String get agentId => _owner.agentId;
  String get replyId => _reply.id;
  OxUserQuestionDraft? get draft => _draft;

  void saveDraft(OxUserQuestionDraft draft) {
    if (!_completion.isCompleted) _draft = draft;
  }
}

typedef _UserQuestionAuthorization = ({
  OxToolRegistration registration,
  bool confirmed,
});

extension OxChatUserQuestion on OxChatRuntimeController {
  OxPendingUserQuestion? get pendingUserQuestion {
    final pending = _pendingUserQuestion;
    return pending != null &&
            activeSessionId == pending.sessionId &&
            activeSession.agentId == pending.agentId
        ? pending
        : null;
  }

  bool answerUserQuestion(
    OxPendingUserQuestion request,
    Map<String, OxUserQuestionAnswer> answers, {
    required int selectionRevision,
  }) {
    if (!_canResolveUserQuestion(request, selectionRevision)) return false;
    final validated = request.questions.validateAnswers(answers);
    if (validated == null) return false;
    _resolveUserQuestion(
      request,
      OxUserQuestionnaireResponse.answered(validated),
    );
    return true;
  }

  bool cancelUserQuestion(
    OxPendingUserQuestion request, {
    required int selectionRevision,
  }) {
    if (!_canResolveUserQuestion(request, selectionRevision)) return false;
    _resolveUserQuestion(
      request,
      const OxUserQuestionnaireResponse.cancelled(),
    );
    return true;
  }

  bool _canResolveUserQuestion(OxPendingUserQuestion request, int revision) {
    if (_disposed ||
        multiSelect ||
        sessionSelectionRevision != revision ||
        !identical(pendingUserQuestion, request)) {
      return false;
    }
    return _checkPendingUserQuestion();
  }

  bool _checkPendingUserQuestion() {
    final pending = _pendingUserQuestion;
    if (pending == null) return false;
    try {
      pending._checkCurrent();
      return true;
    } on Exception {
      _resolveUserQuestion(
        pending,
        const OxUserQuestionnaireResponse.cancelled(),
      );
      return false;
    }
  }

  Future<OxUserQuestionnaireResponse> _requestUserQuestion({
    required OxUserQuestionnaire questions,
    required String callId,
    required OxToolContext owner,
    required OxChatMessage reply,
    required OxProviderConfig recipient,
    required String? model,
    required void Function() checkCurrent,
  }) async {
    void check() {
      checkCurrent();
      _checkUserQuestionRecipient(
        providers: _appProviders!,
        owner: owner,
        recipient: recipient,
        model: model,
      );
    }

    check();
    if (_pendingUserQuestion != null) {
      throw const OxToolExecutionError('上一组问题仍在等待答复。');
    }
    final pending = OxPendingUserQuestion._(
      owner,
      reply,
      check,
      questions: questions,
      callId: callId,
    );
    _pendingUserQuestion = pending;
    _notifySafely();
    final response = await pending._completion.future;
    check();
    return response;
  }

  void _resolveUserQuestion(
    OxPendingUserQuestion request,
    OxUserQuestionnaireResponse response, {
    bool notify = true,
  }) {
    if (!identical(_pendingUserQuestion, request)) return;
    _pendingUserQuestion = null;
    request._draft = null;
    request._completion.complete(response);
    if (notify) _notifySafely();
  }

  void _clearUserQuestion({OxChatMessage? onlyReply}) {
    final pending = _pendingUserQuestion;
    if (pending == null ||
        (onlyReply != null && !identical(pending._reply, onlyReply))) {
      return;
    }
    _resolveUserQuestion(
      pending,
      const OxUserQuestionnaireResponse.cancelled(),
      notify: false,
    );
  }

  void _checkUserQuestionRecipient({
    required OxAppProviders providers,
    required OxToolContext owner,
    required OxProviderConfig recipient,
    required String? model,
  }) {
    final agent = providers.activeAgentById(owner.agentId);
    final session = sessions
        .where(
          (row) => row.id == owner.sessionId && row.agentId == owner.agentId,
        )
        .firstOrNull;
    if (agent == null ||
        session == null ||
        harnessConfigForSession(session) != null) {
      throw const FormatException('答复对应的会话、Agent 或模型设置已更改。');
    }
    final destination = _resolveConfiguredApiChatModel(providers, agent, session);
    if (!recipient.hasSameChatDestination(destination?.provider) || destination?.model != model) {
      throw const FormatException('答复对应的会话、Agent 或模型设置已更改。');
    }
  }

  void _checkUserQuestionResults({
    required OxAppProviders providers,
    required OxToolContext owner,
    required _SseConversation conversation,
    required String? model,
  }) {
    _checkUserQuestionRecipient(
      providers: providers,
      owner: owner,
      recipient: conversation.imageRecipient!,
      model: model,
    );
    final registry = providers.toolRegistry;
    for (final entry in conversation.userQuestionResults) {
      final name = entry.registration.name;
      final spec = registry.byName(name);
      if (spec == null || spec.registration != entry.registration ||
          registry.denyReason(name) != null ||
          providers.toolExecutor.agentDenyReason?.call(name, owner) != null ||
          (!entry.confirmed && providers.toolNeedsConfirmation(owner.agentId, name, sessionId: owner.sessionId))) {
        throw const FormatException('结构化答复的工具授权已更改。');
      }
      final catalog = conversation.mcpElicitationCatalogs[entry.registration];
      if (catalog != null &&
          (!identical(providers.mcpChatTools.catalog(spec.server), catalog) ||
              !providers.mcpChatTools.available(spec, owner.agentId))) {
        throw const FormatException('补问对应的 MCP 连接已更改。');
      }
    }
  }
}
