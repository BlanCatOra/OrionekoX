part of 'chat_runtime_state.dart';

extension on OxPetBinding {
  bool _ownsSession(OxChatSessionMeta session) =>
      active && session.desktopPetId == appId && session.agentId == agentId;
}

extension OxDesktopPetChat on OxChatRuntimeController {
  void _checkPetAgents() {
    final providers = _appProviders;
    providers?.homeAppsStore.revokeUnavailablePetBindings(
      (id, appId) {
        final agent = providers.activeAgentById(id);
        final app = providers.homeAppsStore.apps.where((a) => a.id == appId).firstOrNull;
        final provider = agent == null ? null : providers.companionProvider(agent);
        return app != null && provider != null &&
          (app.petProvider.isEmpty || app.petProvider == providers.companionRecipient(provider));
      },
    );
  }

  OxChatSessionMeta? desktopPetSession(String appId, String agentId) => sessions
      .where(
        (s) =>
            s.desktopPetId == appId && s.agentId == agentId && appId.isNotEmpty,
      )
      .firstOrNull;

  void _updatePetApproval(_PendingToolApproval pending, OxPetDeliveryStatus status, [String note = '']) {
    final binding = pending.conversation.pet;
    if (binding == null) return;
    final store = _appProviders?.homeAppsStore;
    final event = store?.eventsFor(binding.appId).where((e) =>
      e.agentId == binding.agentId && 'pet_reply_${e.eventId}' == pending.reply.id).firstOrNull;
    if (event != null) store!.finishPetDelivery(event, status, note);
  }

  /// 只接收刚刚生成的一次手势。会话按桌宠和 Agent 归属，发送期间保留当前聊天。
  Future<void> sendDesktopPetEvent(OxPetEvent event) async {
    final providers = _appProviders;
    if (providers == null || _disposed) return;
    final store = providers.homeAppsStore;
    final binding = store.beginPetDelivery(event);
    if (binding == null) return;
    void finish(OxPetDeliveryStatus status, [String note = '']) {
      if (_disposed) return;
      store.finishPetDelivery(event, status, note);
      providers.persistNow();
    }

    final agent = providers.activeAgentById(binding.agentId);
    if (agent == null) {
      finish(OxPetDeliveryStatus.failed, '绑定的 Agent 已不可用');
      return;
    }
    final existing = desktopPetSession(binding.appId, binding.agentId);
    if (_activeOperationToken != null ||
        _activeCompactToken != null ||
        (existing != null && hasPendingApproval(existing.id))) {
      finish(OxPetDeliveryStatus.recorded, '聊天正忙');
      return;
    }
    final app = store.apps.firstWhere((a) => a.id == binding.appId);
    final provider = providers.companionProvider(agent);
    if (provider == null || (app.petProvider.isNotEmpty &&
        app.petProvider != providers.companionRecipient(provider))) {
      finish(OxPetDeliveryStatus.failed, '请在陪伴设置中确认 API 服务商');
      return;
    }
    final name = app.displayTitle;
    final session =
        existing ??
        OxChatSessionMeta(
          id: _allocateSessionId(),
          title: _deduplicateSessionTitle(name == '陪伴' ? name : '陪伴 · $name'),
          agentId: binding.agentId,
          desktopPetId: app.id,
          updatedAt: DateTime.now().toUtc().toIso8601String(),
        );
    if (existing == null) sessions.insert(0, session);
    final OxChatTaskRef task = (
      agent: binding.agentId,
      session: session.id,
      turn: 'pet_${event.eventId}',
      message: 'pet_reply_${event.eventId}',
    );
    void revoke() {
      _cancelBackgroundTurn(task, OxChatInputSource.desktopPet);
      finish(OxPetDeliveryStatus.unconfirmed, '互动同步已撤回');
    }
    binding.onRevoked = revoke;
    try {
      providers.persistNow();
      final accepted = await _sendConfiguredMessage(
        '陪伴「$name」 · ${event.action}',
        source: OxChatInputSource.desktopPet,
        target: session,
        backgroundTask: task,
        pet: binding,
        petPayload: jsonEncode({
          'event': 'desktop_pet',
          'appId': app.id,
          'name': name,
          'type': event.type.wireName,
          'part': event.part.wireName,
          if (event.region.isNotEmpty) 'region': event.region,
          if (event.relative) 'coordinateSpace': 'artwork_1000',
          if (event.relative || event.type == OxPetEventType.dragEnd) ...{
            'from': [event.fromX, event.fromY],
            'to': [event.toX, event.toY],
          },
        }),
      );
      final reply = messagesOf(session.id)
          .where((row) => row.id == task.message && row.turnId == task.turn)
          .firstOrNull;
      if (_pendingApprovals.containsKey(task.message)) {
        finish(OxPetDeliveryStatus.awaitingApproval);
      } else if (accepted && reply?.deliveryState == 'sent') {
        finish(OxPetDeliveryStatus.delivered);
      } else if (!binding.active || reply?.deliveryState == 'interrupted') {
        finish(
          OxPetDeliveryStatus.unconfirmed,
          binding.active ? '回复已中断' : '互动同步已撤回',
        );
      } else {
        finish(
          OxPetDeliveryStatus.failed,
          errorForSession(session.id) ?? '未收到完整回复',
        );
      }
    } catch (_) {
      finish(OxPetDeliveryStatus.failed, '本次互动未完成');
    } finally {
      if (existing == null &&
          activeSessionId != session.id &&
          messagesOf(session.id).isEmpty) {
        sessions.remove(session);
      }
      if (!_pendingApprovals.containsKey(task.message) &&
          identical(binding.onRevoked, revoke)) {
        binding.onRevoked = null;
      }
    }
  }
}
