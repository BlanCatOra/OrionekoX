part of 'chat_runtime_state.dart';

extension on OxPetBinding {
  bool _ownsSession(OxChatSessionMeta session) =>
      active && session.desktopPetId == appId && session.agentId == agentId;
}

extension OxDesktopPetChat on OxChatRuntimeController {
  void _checkPetAgents() {
    final providers = _appProviders;
    providers?.homeAppsStore.revokeUnavailablePetBindings(
      (id) => providers.activeAgentById(id) != null,
    );
  }

  OxChatSessionMeta? desktopPetSession(String appId, String agentId) => sessions
      .where(
        (s) =>
            s.desktopPetId == appId && s.agentId == agentId && appId.isNotEmpty,
      )
      .firstOrNull;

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

    if (providers.activeAgentById(binding.agentId) == null) {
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
    final name = app.title.trim().isEmpty ? '桌宠' : app.title.trim();
    final session =
        existing ??
        OxChatSessionMeta(
          id: _allocateSessionId(),
          title: _deduplicateSessionTitle('桌宠 · $name'),
          agentId: binding.agentId,
          desktopPetId: app.id,
          updatedAt: '刚刚',
        );
    if (existing == null) sessions.insert(0, session);
    final OxChatTaskRef task = (
      agent: binding.agentId,
      session: session.id,
      turn: 'pet_${event.eventId}',
      message: 'pet_reply_${event.eventId}',
    );
    void revoke() => _cancelBackgroundTurn(task, OxChatInputSource.desktopPet);
    binding.onRevoked = revoke;
    try {
      providers.persistNow();
      final accepted = await _sendConfiguredMessage(
        '桌宠「$name」 · ${event.action}',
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
          if (event.type == OxPetEventType.dragEnd) ...{
            'from': [event.fromX, event.fromY],
            'to': [event.toX, event.toY],
          },
        }),
      );
      final reply = messagesOf(session.id)
          .where((row) => row.id == task.message && row.turnId == task.turn)
          .firstOrNull;
      if (accepted && reply?.deliveryState == 'sent') {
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
