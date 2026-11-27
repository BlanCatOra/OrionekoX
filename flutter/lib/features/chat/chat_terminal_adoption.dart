part of 'chat_runtime_state.dart';

class _TerminalLink {
  const _TerminalLink({
    required this.agent,
    required this.harness,
    required this.binding,
    required this.bridge,
    required this.native,
    required this.model,
    required this.cwd,
    this.nativeAdopted = false,
  });

  final String agent, harness, binding, bridge, native, model, cwd;
  final bool nativeAdopted;

  Map<String, dynamic> toJson() => {
    'agent': agent,
    'harness': harness,
    'binding': binding,
    'bridge': bridge,
    'native': native,
    'model': model,
    'cwd': cwd,
    if (nativeAdopted) 'nativeAdopted': true,
  };

  static _TerminalLink? read(Object? raw) {
    if (raw
        case {
          'agent': final String agent,
          'harness': final String harness,
          'binding': final String binding,
          'bridge': final String bridge,
          'native': final String native,
          'model': final String model,
          'cwd': final String cwd,
        }
        when agent.isNotEmpty &&
            harness.isNotEmpty &&
            native.isNotEmpty &&
            RegExp(r'^oxs_[0-9a-f]{16}$').hasMatch(bridge) &&
            RegExp(r'^[0-9a-f]{64}$').hasMatch(binding)) {
      return _TerminalLink(
        agent: agent,
        harness: harness,
        binding: binding,
        bridge: bridge,
        native: native,
        model: model,
        cwd: cwd,
        nativeAdopted: raw['nativeAdopted'] == true,
      );
    }
    return null;
  }
}

extension OxChatTerminalAdoption on OxChatRuntimeController {
  OxHarnessConnectionConfig? _terminalConfig(
    String agentId, {
    bool allowDesktop = false,
  }) {
    final providers = _appProviders;
    final agent = providers?.activeAgentById(agentId);
    if (_disposed ||
        providers == null ||
        agent == null ||
        !providers.agentUsesHarness(agent) ||
        agent.harness == 'fake') {
      return null;
    }
    final config = providers.resolveHarnessConfig(agent);
    if (config.usesDesktop) {
      return allowDesktop && defaultTargetPlatform == TargetPlatform.linux
          ? config
          : null;
    }
    if (!config.isConfigured ||
        config.usesContainer ||
        OxAppProviders.harnessEndpointOrigin(config.endpoint) == null) {
      return null;
    }
    return config;
  }

  OxDesktopTarget? _terminalTarget(OxChatSessionMeta session) {
    final link = session._terminalLink;
    if (!session.usesDesktopSettings ||
        link == null ||
        link.agent != session.agentId) {
      return null;
    }
    final config = _terminalConfig(link.agent, allowDesktop: link.nativeAdopted);
    if (config == null ||
        config.memoryBinding != link.binding ||
        config.harness != link.harness ||
        OxHarnessTerminalPreview.ownerFor(config, link.bridge) != session.id) {
      return null;
    }
    return (
      owner: session.id,
      agent: link.agent,
      binding: link.binding,
      native: link.native,
      endpoint: config.normalizedEndpoint,
      harness: link.harness,
    );
  }

  Future<OxHarnessTerminalPreview> previewTerminalConversation(
    String agentId,
    String bridge, {
    OxHarnessCall? call,
  }) async {
    final config = _terminalConfig(agentId);
    if (config == null) throw OxHarnessException('请选择已连接电脑 Host 的 Agent。');
    final preview = await _harnessService.previewTerminalSession(
      config,
      bridge.trim(),
      agentId: agentId,
      call: call,
    );
    call?.throwIfCancelled();
    final current = _terminalConfig(agentId);
    if (current == null || !preview.belongsTo(agentId, current)) {
      throw OxHarnessException('连接已更改，请重新预览。');
    }
    if (_hasTerminalOwner(preview.suggestedOwner)) {
      throw OxHarnessTerminalConflict(preview.suggestedOwner);
    }
    return preview;
  }

  bool _hasTerminalOwner(String owner) {
    if (sessions.any((s) => s.id == owner) ||
        _sessionMessages.containsKey(owner) ||
        _pendingAttachments.containsKey(owner) ||
        _drafts.containsKey(owner)) {
      return true;
    }
    final disk = _persistence?.loadSync();
    final records = disk?['chatSessions'];
    if (records is List &&
        records.whereType<Map>().any((s) => s['id'] == owner)) {
      return true;
    }
    for (final key in [
      'chatMessages',
      'chatPendingAttachments',
      'chatDrafts',
    ]) {
      final values = disk?[key];
      if (values is Map && values.containsKey(owner)) return true;
    }
    return false;
  }

  Future<String> acceptTerminalConversation(
    String agentId,
    OxHarnessTerminalPreview preview, {
    OxHarnessCall? call,
  }) async {
    final owner = preview.suggestedOwner;
    final selectionRevision = _sessionSelectionRevision;
    final originalSelection = _appProviders?.currentAgentId;
    final config = _terminalConfig(agentId);
    if (config == null || !preview.belongsTo(agentId, config)) {
      throw OxHarnessException('连接已更改，请重新预览。');
    }
    if (!preview.page.turns.any(
      (turn) =>
          turn.status == 'completed' &&
          (turn.userText.trim().isNotEmpty ||
              turn.assistantText.trim().isNotEmpty),
    )) {
      throw OxHarnessException('电脑会话暂无可接入的已完成消息。');
    }
    if (_desktopSaving || _activeOperationToken != null || isCompacting) {
      throw OxHarnessException('请在当前操作结束后接入电脑会话。');
    }
    bool available() {
      call?.throwIfCancelled();
      final current = _terminalConfig(agentId);
      if (_disposed ||
          _sessionSelectionRevision != selectionRevision ||
          _appProviders?.currentAgentId != originalSelection ||
          current == null ||
          !preview.belongsTo(agentId, current)) {
        return false;
      }
      if (_hasTerminalOwner(owner)) throw OxHarnessTerminalConflict(owner);
      return true;
    }

    _desktopSaving = true;
    try {
      if (!available()) throw OxHarnessException('当前对话已切换，请重新预览。');
      final page = await _harnessService.bindTerminalSession(
        config,
        owner: owner,
        agentId: agentId,
        preview: preview,
        isTargetEmptyAndCurrent: available,
        call: call,
      );
      if (!available()) throw OxHarnessException('当前对话已切换，请重新预览。');
      final first = page.turns
          .where((t) => t.status == 'completed')
          .firstOrNull;
      if (first == null) throw OxHarnessException('电脑会话暂无可接入的已完成消息。');
      final title = OxChatRuntimeController.suggestSessionTitle(first.userText);
      final session =
          OxChatSessionMeta(
              id: owner,
              title: title.isEmpty ? '电脑会话' : title,
              agentId: agentId,
              updatedAt: '刚刚',
            )
            .._terminalLink = _TerminalLink(
              agent: agentId,
              harness: config.harness,
              binding: config.memoryBinding,
              bridge: page.bridge,
              native: page.nativeSession,
              model: preview.model,
              cwd: preview.cwd,
            );
      final target = _terminalTarget(session)!;
      session._desktopSync = '${_desktopKey(target)}/${page.bridge}';
      sessions.insert(0, session);
      _sessionMessages[owner] = [];
      try {
        await _writeDesktopPage(target, config, page, session);
      } catch (_) {
        if (session._desktopReceipt.isEmpty) {
          sessions.remove(session);
          _sessionMessages.remove(owner);
        }
        rethrow;
      }
      return owner;
    } finally {
      _desktopSaving = false;
      _notifySafely();
    }
  }
}
