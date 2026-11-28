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
    this.reconnected = false,
  });

  final String agent, harness, binding, bridge, native, model, cwd;
  final bool nativeAdopted, reconnected;

  _TerminalLink reconnect(String connection) => _TerminalLink(
    agent: agent,
    harness: harness,
    binding: connection,
    bridge: bridge,
    native: native,
    model: model,
    cwd: cwd,
    nativeAdopted: nativeAdopted,
    reconnected: true,
  );

  Map<String, dynamic> toJson() => {
    'agent': agent,
    'harness': harness,
    'binding': binding,
    'bridge': bridge,
    'native': native,
    'model': model,
    'cwd': cwd,
    if (nativeAdopted) 'nativeAdopted': true,
    if (reconnected) 'reconnected': true,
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
        reconnected: raw['reconnected'] == true,
      );
    }
    return null;
  }
}

typedef OxTerminalReconnectTarget = ({
  String owner,
  String agent,
  String endpoint,
  String binding,
  bool connectionChanged,
});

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
        (link.reconnected
            ? config.pairedDeviceToken == null
            : OxHarnessTerminalPreview.ownerFor(config, link.bridge) != session.id)) {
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

  OxTerminalReconnectTarget? terminalReconnectTarget(String owner) {
    final session = sessions.where((row) => row.id == owner).firstOrNull;
    final link = session?._terminalLink;
    if (session == null || link == null || link.agent != session.agentId) return null;
    final config = _terminalConfig(link.agent);
    if (config == null || config.harness != link.harness) return null;
    return (
      owner: owner,
      agent: link.agent,
      endpoint: config.normalizedEndpoint,
      binding: config.memoryBinding,
      connectionChanged: config.memoryBinding != link.binding,
    );
  }

  Future<void> verifyTerminalEndpoint(
    OxTerminalReconnectTarget target,
    OxHarnessConnectionConfig candidate, {
    required OxHarnessCall call,
  }) async {
    if (target.connectionChanged || terminalReconnectTarget(target.owner) != target) {
      throw OxHarnessException('原电脑连接已改变，请重新打开设置。');
    }
    await _harnessService.verifyTerminalEndpoint(
      _terminalConfig(target.agent)!, candidate,
      owner: target.owner, agentId: target.agent, call: call,
    );
    if (terminalReconnectTarget(target.owner) != target) {
      throw OxHarnessException('原电脑连接已改变，请重新打开设置。');
    }
  }

  Future<void> confirmTerminalConnection(
    OxTerminalReconnectTarget target, {
    required OxHarnessCall call,
  }) async {
    if (terminalReconnectTarget(target.owner) != target) {
      throw OxHarnessException('所选连接已改变，请重新核验。');
    }
    final session = sessions.firstWhere((row) => row.id == target.owner);
    final link = session._terminalLink!;
    final config = _terminalConfig(target.agent)!;
    final messages = _sessionMessages[target.owner];
    if (messages == null) throw OxHarnessException('本机未找到这条电脑会话的记录。');
    bool sourceCurrent() => !_disposed &&
        sessions.contains(session) &&
        identical(session._terminalLink, link) &&
        identical(_sessionMessages[target.owner], messages) &&
        terminalReconnectTarget(target.owner) == target;
    if (!target.connectionChanged) {
      call.throwIfCancelled();
      await _harnessService.rememberTerminalHost(config,
        owner: target.owner, agentId: target.agent, call: call,
      );
      call.throwIfCancelled();
      if (!sourceCurrent()) {
        throw OxHarnessException('所选连接已改变，请重新核验。');
      }
      return;
    }
    if (_desktopSaving || _activeOperationToken != null || isCompacting || syncingNativeHistory) {
      throw OxHarnessException('请在当前操作结束后核验电脑连接。');
    }
    final parked = session._parkedTerminalReplay;
    final pendingReply = parked == null ? null : _savedReplayReply(parked);
    final pendingUser = parked == null ? null : messages
        .where((row) => row.isUser && row.id == parked.user)
        .firstOrNull;
    if (parked != null && (pendingReply == null || pendingUser == null)) {
      throw OxHarnessException('本机保存的原轮次与电脑会话不匹配。');
    }
    bool current() => sourceCurrent() &&
        identical(session._parkedTerminalReplay, parked) &&
        (parked == null || identical(_savedReplayReply(parked), pendingReply));
    OxHarnessReplay? resumed;
    _desktopSaving = true;
    try {
      if (session._terminalTurnDrain case final drain?) await drain;
      call.throwIfCancelled();
      if (!current()) throw OxHarnessException('所选连接已改变，请重新核验。');
      await _harnessService.reconnectTerminalSession(config,
        owner: target.owner,
        agentId: target.agent,
        oldConnection: link.binding,
        bridge: link.bridge,
        native: link.native,
        cwd: link.cwd,
        model: link.model,
        nativeAdopted: link.nativeAdopted,
        historyRows: [
          if (pendingUser != null)
            OxHarnessHistoryRow(id: pendingUser.id, role: 'user', content: pendingUser.text),
          for (final row in messages)
            if (!row.isUser && row.deliveryState == 'sent' && row.isModelHistory && row.text.trim().isNotEmpty)
              OxHarnessHistoryRow(id: row.id, role: 'assistant', content: row.text, turn: row.turnId, finalRow: true),
        ],
        replay: parked,
        stillCurrent: current,
        commit: (rebound) {
          _commitTerminalConnection(session, link, target, messages,
              rebound: rebound, pendingReply: pendingReply);
          resumed = rebound;
        },
        call: call,
      );
    } finally {
      _desktopSaving = false;
      if (resumed case final replay? when !call.isCancelled && !_disposed) {
        _resumeSavedHarnessTurn(reconnected: replay);
      }
      _notifySafely();
    }
  }

  void _commitTerminalConnection(
    OxChatSessionMeta session,
    _TerminalLink link,
    OxTerminalReconnectTarget target,
    List<OxChatMessage> messages, {
    required OxHarnessReplay? rebound,
    required OxChatMessage? pendingReply,
  }) {
    String desktopKey(String binding) => '${_desktopKey((
      owner: session.id,
      agent: link.agent,
      binding: binding,
      native: link.native,
      endpoint: target.endpoint,
      harness: link.harness,
    ))}/${link.bridge}';
    final oldKey = desktopKey(link.binding), newKey = desktopKey(target.binding);
    final oldSync = session._desktopSync, oldReceipt = session._desktopReceipt;
    final parked = session._parkedTerminalReplay;
    final oldOrigin = pendingReply?.remoteOrigin;
    final sources = {
      for (final row in messages)
        if (row._desktopSource case final source? when source.owner == session.id &&
            source.binding == link.binding && source.bridge == link.bridge)
          row: source,
    };
    session._terminalLink = link.reconnect(target.binding);
    session._parkedTerminalReplay = rebound;
    if (pendingReply != null) {
      pendingReply.remoteOrigin = OxAppProviders.harnessEndpointOrigin(target.endpoint)!;
    }
    if (oldSync == oldKey) session._desktopSync = newKey;
    if (oldReceipt == oldKey) session._desktopReceipt = newKey;
    for (final entry in sources.entries) {
      final source = entry.value;
      entry.key._desktopSource = (
        owner: source.owner,
        binding: target.binding,
        bridge: source.bridge,
        digest: source.digest,
      );
    }
    if (!_persistDesktopChat()) {
      session._terminalLink = link;
      session._parkedTerminalReplay = parked;
      if (pendingReply != null) pendingReply.remoteOrigin = oldOrigin!;
      session._desktopSync = oldSync;
      session._desktopReceipt = oldReceipt;
      for (final entry in sources.entries) {
        entry.key._desktopSource = entry.value;
      }
      throw OxHarnessException('无法保存电脑连接，请重试。');
    }
    _sessionErrors.remove(session.id);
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
