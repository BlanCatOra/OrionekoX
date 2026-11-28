part of 'chat_runtime_state.dart';

/// 确认操作绑定打开时的会话、回复和 API 目的地。
class _PlanReplyTarget {
  _PlanReplyTarget(
    this._session,
    this._agent,
    this._revision,
    this._reply,
    this._provider,
    this._model,
    this._plan,
  ) : _source = _reply.text;

  final String _session, _agent, _model, _source;
  final int _revision;
  final OxChatMessage _reply;
  final OxProviderConfig _provider;
  final OxOperitPlanSession _plan;

  bool ownsReply(OxChatRuntimeController chat) {
    if (!chat._isPlanReply(_reply) ||
        chat.activeSessionId != _session ||
        chat.sessionSelectionRevision != _revision ||
        chat.activeSession.agentId != _agent ||
        _reply.text != _source) {
      return false;
    }
    final providers = chat.appProviders;
    final agent = providers?.activeAgentById(_agent);
    return providers != null &&
        agent != null &&
        _provider.hasSameChatDestination(
          providers.resolveProviderForAgent(agent),
        ) &&
        chat.activeEffectiveModel == _model;
  }
}

class OxChatPlanImplementation {
  const OxChatPlanImplementation._(this._target, this._markdown);

  final _PlanReplyTarget _target;
  final String _markdown;

  bool isCurrent(OxChatRuntimeController chat) =>
      identical(chat.messages.lastOrNull, _target._reply) &&
      _target.ownsReply(chat);
}

class OxChatPlanClarification {
  const OxChatPlanClarification._(this._target, this._questions);

  final _PlanReplyTarget _target;
  final OxPlanQuestionnaire _questions;

  bool isCurrent(OxChatRuntimeController chat) =>
      identical(chat.messages.lastOrNull, _target._reply) &&
      _ownsCurrentPlan(chat);

  bool _ownsCurrentPlan(OxChatRuntimeController chat) {
    if (!_target.ownsReply(chat) ||
        !_target._plan.ownsRequest(_target._reply.firstOperitPrompt)) {
      return false;
    }
    try {
      _target._plan.checkCurrent();
      return true;
    } on Exception {
      return false;
    }
  }
}

class OxChatPlanClarificationSubmission {
  OxChatPlanClarificationSubmission._(this._handoff, this._payload);

  final OxChatPlanClarification _handoff;
  final String _payload;
  final _result = Completer<bool>();
  bool _written = false;

  void _markWritten() {
    _written = true;
    _result.complete(true);
  }

  void _checkCurrent(
    OxChatRuntimeController chat,
    OxChatMessage user,
    OxChatMessage reply,
  ) {
    final rows = chat.messagesOf(_handoff._target._session);
    if (rows.length < 3 ||
        !identical(rows.last, reply) ||
        !identical(rows[rows.length - 2], user) ||
        !identical(rows[rows.length - 3], _handoff._target._reply) ||
        user.text != _payload ||
        !_handoff._ownsCurrentPlan(chat)) {
      throw const FormatException('会话或计划已更改，答复未发送。');
    }
  }

  void _checkPrompt(OxOperitPromptReceipt? receipt) {
    if (!_handoff._target._plan.ownsRequest(receipt)) {
      throw const FormatException('本轮计划提示未生效，答复未发送。');
    }
  }
}

extension OxChatPlanHandoff on OxChatRuntimeController {
  bool _isPlanReply(OxChatMessage reply) =>
      !_disposed &&
      !multiSelect &&
      !activeSession.usesDesktopSettings &&
      !activeAgentUsesHarness &&
      reply._isApiReply &&
      reply.deliveryState == 'sent' &&
      !reply.awaitingSegmentCommit &&
      reply.firstOperitPrompt?.planModeFingerprint != null &&
      messages.any((row) => row.isUser && row.id == reply.turnId);

  _PlanReplyTarget? _capturePlanReply(OxChatMessage reply) {
    if (!identical(messages.lastOrNull, reply) ||
        !_isPlanReply(reply) ||
        inputBusyReason(activeSessionId) != null) {
      return null;
    }
    final session = activeSession;
    final providers = appProviders;
    final agent = providers?.activeAgentById(session.agentId);
    if (providers == null || agent == null) return null;
    final provider = providers.resolveProviderForAgent(agent);
    final model = activeEffectiveModel;
    if (provider == null || !provider.isConfigured || model.isEmpty)
      return null;
    try {
      final plan = providers.operitPromptPipeline
          ?.captureAuthorization(agent.id, session.id)
          .plan;
      if (plan == null || !plan.ownsRequest(reply.firstOperitPrompt))
        return null;
      return _PlanReplyTarget(
        session.id,
        agent.id,
        sessionSelectionRevision,
        reply,
        provider,
        model,
        plan,
      );
    } on Exception {
      return null;
    }
  }

  OxChatPlanImplementation? planImplementationFor(
    OxChatMessage reply,
    String markdown,
  ) {
    if (markdown.trim().isEmpty || !reply.text.contains(markdown)) return null;
    final target = _capturePlanReply(reply);
    return target == null ? null : OxChatPlanImplementation._(target, markdown);
  }

  Future<bool> startPlanImplementation(OxChatPlanImplementation handoff) {
    if (!handoff.isCurrent(this)) return Future.value(false);
    final session = handoff._target._session;
    final busy = inputBusyReason(session);
    if (busy != null) {
      _setSessionError(session, busy);
      _notifySafely();
      return Future.value(false);
    }
    final markdown = handoff._markdown.replaceFirst(RegExp(r'^\r?\n'), '');
    return _sendConfiguredMessage(
      '请开始实施下面的计划。\n\n$markdown',
      source: OxChatInputSource.planImplementation,
      planImplementation: handoff,
    );
  }

  OxChatPlanClarification? planClarificationFor(
    OxChatMessage reply,
    OxPlanQuestionnaire questions,
  ) {
    final target = _capturePlanReply(reply);
    if (target == null ||
        !OxEditorialMarkdown.hasSinglePlanQuestionnaire(
          reply.text,
          questions.source,
        )) {
      return null;
    }
    return OxChatPlanClarification._(target, questions);
  }

  Future<bool> submitPlanClarification(
    OxChatPlanClarification handoff,
    Map<String, String> answers,
  ) {
    if (!handoff.isCurrent(this)) return Future.value(false);
    final payload = handoff._questions.answerMessage(answers);
    if (payload == null) return Future.value(false);
    final send = OxChatPlanClarificationSubmission._(handoff, payload);
    unawaited(
      _sendConfiguredMessage(
        payload,
        source: OxChatInputSource.planClarification,
        planClarification: send,
      ).then<void>(
        (_) {
          if (!send._result.isCompleted) send._result.complete(false);
        },
        onError: (Object error, StackTrace stack) {
          if (!send._result.isCompleted) send._result.complete(false);
          FlutterError.reportError(
            FlutterErrorDetails(exception: error, stack: stack),
          );
        },
      ),
    );
    return send._result.future;
  }
}
