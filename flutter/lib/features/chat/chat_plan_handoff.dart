part of 'chat_runtime_state.dart';

/// 确认操作绑定打开时的会话、回复和 API 目的地。
class OxChatPlanImplementation {
  OxChatPlanImplementation._(
    this._session,
    this._agent,
    this._revision,
    this._reply,
    this._provider,
    this._model,
    this._plan,
    this._markdown,
  ) : _source = _reply.text;

  final String _session, _agent, _model, _source, _markdown;
  final int _revision;
  final OxChatMessage _reply;
  final OxProviderConfig _provider;
  final OxOperitPlanSession _plan;

  bool isCurrent(OxChatRuntimeController chat) {
    if (!chat._isCurrentPlanReply(_reply) ||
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
        _provider.hasSameChatDestination(providers.resolveProviderForAgent(agent)) &&
        chat.activeEffectiveModel == _model;
  }
}

extension OxChatPlanHandoff on OxChatRuntimeController {
  bool _isCurrentPlanReply(OxChatMessage reply) =>
      !_disposed &&
      !multiSelect &&
      !activeSession.usesDesktopSettings &&
      !activeAgentUsesHarness &&
      identical(messages.lastOrNull, reply) &&
      reply._isApiReply &&
      reply.deliveryState == 'sent' &&
      !reply.awaitingSegmentCommit &&
      reply.firstOperitPrompt?.planModeFingerprint != null &&
      messages.any((row) => row.isUser && row.id == reply.turnId);

  OxChatPlanImplementation? planImplementationFor(
    OxChatMessage reply,
    String markdown,
  ) {
    if (!_isCurrentPlanReply(reply) ||
        markdown.trim().isEmpty ||
        !reply.text.contains(markdown) ||
        inputBusyReason(activeSessionId) != null) {
      return null;
    }
    final session = activeSession;
    final providers = appProviders;
    final agent = providers?.activeAgentById(session.agentId);
    if (providers == null || agent == null) return null;
    final provider = providers.resolveProviderForAgent(agent);
    final model = activeEffectiveModel;
    if (provider == null || !provider.isConfigured || model.isEmpty) return null;
    try {
      final plan = providers.operitPromptPipeline
          ?.captureAuthorization(agent.id, session.id)
          .plan;
      if (plan == null || !plan.ownsRequest(reply.firstOperitPrompt)) return null;
      return OxChatPlanImplementation._(
        session.id,
        agent.id,
        sessionSelectionRevision,
        reply,
        provider,
        model,
        plan,
        markdown,
      );
    } on Exception {
      return null;
    }
  }

  Future<bool> startPlanImplementation(OxChatPlanImplementation handoff) {
    if (!handoff.isCurrent(this)) return Future.value(false);
    final busy = inputBusyReason(handoff._session);
    if (busy != null) {
      _setSessionError(handoff._session, busy);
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
}
