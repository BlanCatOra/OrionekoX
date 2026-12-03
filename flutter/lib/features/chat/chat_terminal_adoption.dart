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
    this.fromUbuntu = false,
    this.reconnected = false,
  });

  final String agent, harness, binding, bridge, native, model, cwd;
  final bool nativeAdopted, fromUbuntu, reconnected;

  _TerminalLink reconnect(String connection) => _TerminalLink(
    agent: agent,
    harness: harness,
    binding: connection,
    bridge: bridge,
    native: native,
    model: model,
    cwd: cwd,
    nativeAdopted: nativeAdopted,
    fromUbuntu: fromUbuntu,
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
    if (fromUbuntu) 'fromUbuntu': true,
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
        fromUbuntu: raw['fromUbuntu'] == true,
        reconnected: raw['reconnected'] == true,
      );
    }
    return null;
  }
}

extension OxChatTerminalOrigin on OxChatSessionMeta {
  bool get usesUbuntuNativeSession => _terminalLink?.fromUbuntu == true;
}

typedef OxTerminalReconnectTarget = ({
  String owner,
  String agent,
  String endpoint,
  String binding,
  bool connectionChanged,
});

class OxParkedTerminalReply {
  const OxParkedTerminalReply._(
    this.session,
    this._reply,
    this._replay,
    this._selectionRevision,
  );

  final OxChatSessionMeta session;
  final OxChatMessage _reply;
  final OxHarnessReplay _replay;
  final int _selectionRevision;
}

extension OxChatTerminalAdoption on OxChatRuntimeController {
  bool get hasParkedTerminalReply => activeSession._parkedTerminalReplay != null;

  String? get terminalReplyRecoveryAttempt => _canResumeSavedHarnessTurn
      ? _routableTerminalReplay(automatic: true, temporaryOnly: true)?.attempt
      : null;

  /// 通过已核验的连接继续接收因临时断链而等待的原轮次。
  Future<void> resumeTerminalReplyOnForeground({
    bool Function()? canResume,
  }) async {
    if (!_canResumeSavedHarnessTurn) return;
    final replay = _routableTerminalReplay(automatic: true, temporaryOnly: true);
    if (replay == null) return;
    final session = sessions.firstWhere((row) => row.id == replay.owner);
    if (session._terminalTurnDrain case final drain?) await drain;
    if (!_canResumeSavedHarnessTurn ||
        canResume?.call() == false ||
        !identical(session._parkedTerminalReplay, replay)) {
      return;
    }
    _resumeSavedHarnessTurn(reconnected: replay);
    _notifySafely();
  }

  /// 以原轮次身份判断远程会话的接续状态，可读取非当前对话。
  bool terminalReplyNeedsResume(
    OxChatSessionMeta session,
    OxChatMessage message,
  ) => _parkedTerminalReplayFor(session, message) != null;

  OxHarnessReplay? _parkedTerminalReplayFor(
    OxChatSessionMeta session,
    OxChatMessage message,
  ) {
    final replay = session._parkedTerminalReplay;
    if (_disposed ||
        replay == null ||
        !session._ownsTerminalReplay(replay) ||
        !identical(_savedReplayReply(replay), message)) {
      return null;
    }
    return replay;
  }

  OxParkedTerminalReply? parkedTerminalReplyFor(OxChatMessage message) {
    final session = activeSession;
    final replay = _parkedTerminalReplayFor(session, message);
    if (replay == null) return null;
    return OxParkedTerminalReply._(
      session, message, replay, _sessionSelectionRevision,
    );
  }

  bool isParkedTerminalReplyCurrent(OxParkedTerminalReply pending) =>
      !_disposed &&
      _sessionSelectionRevision == pending._selectionRevision &&
      identical(activeSession, pending.session) &&
      identical(pending.session._parkedTerminalReplay, pending._replay) &&
      pending.session._ownsTerminalReplay(pending._replay) &&
      identical(_savedReplayReply(pending._replay), pending._reply);

  void _requireParkedTerminalReply(OxParkedTerminalReply pending) {
    if (!isParkedTerminalReplyCurrent(pending)) {
      throw const OxHarnessException('这条回复的等待状态已改变。');
    }
    if (pending.session._endingTerminalReplay) {
      throw const OxHarnessException('正在结束这条回复的本机等待。');
    }
  }

  Future<void> resumeParkedTerminalReply(
    OxParkedTerminalReply pending,
    OxTerminalReconnectTarget target, {
    required OxHarnessCall call,
  }) async {
    _requireParkedTerminalReply(pending);
    if (target.owner != pending.session.id ||
        terminalReconnectTarget(target.owner) != target) {
      throw const OxHarnessException('所选连接已改变，请重新核验。');
    }
    if (target.connectionChanged) {
      await confirmTerminalConnection(target, call: call, pending: pending);
      return;
    }
    if (_desktopSaving || _activeOperationToken != null ||
        isCompacting || syncingNativeHistory) {
      throw const OxHarnessException('请在当前操作结束后继续接收。');
    }

    final replay = pending._replay;
    _desktopSaving = true;
    try {
      if (pending.session._terminalTurnDrain case final drain?) await drain;
      call.throwIfCancelled();
      _requireParkedTerminalReply(pending);
      if (terminalReconnectTarget(target.owner) != target ||
          !_matchesReplayOwner(replay)) {
        throw const OxHarnessException('所选连接已改变，请重新核验。');
      }
    } finally {
      _desktopSaving = false;
    }
    _resumeSavedHarnessTurn(reconnected: replay);
    _notifySafely();
  }

  Future<void> endParkedTerminalReply(
    OxParkedTerminalReply pending, {
    required OxHarnessCall call,
  }) async {
    _requireParkedTerminalReply(pending);
    final session = pending.session;
    bool current() => !call.isCancelled && isParkedTerminalReplyCurrent(pending);
    session._endingTerminalReplay = true;
    try {
      if (session._terminalTurnDrain case final drain?) await drain;
      call.throwIfCancelled();
      if (!current()) throw const OxHarnessException('这条回复的等待状态已改变。');
      await _harnessService.sessions.retireTerminalReplay(
        pending._replay,
        stillCurrent: current,
        commit: () => _discardParkedTerminalReplay(session, endWaiting: true),
      );
    } finally {
      session._endingTerminalReplay = false;
      _notifySafely();
    }
  }

  OxHarnessConnectionConfig? _terminalConfig(
    String agentId, {
    bool allowManagedHost = false,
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
    if (config.usesManagedHost) {
      final supported = config.usesContainer
          ? allowManagedHost && defaultTargetPlatform == TargetPlatform.android
          : const {TargetPlatform.linux, TargetPlatform.windows}
              .contains(defaultTargetPlatform);
      return supported ? config : null;
    }
    if (!config.isConfigured ||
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
    final config = _terminalConfig(
      link.agent,
      allowManagedHost: link.nativeAdopted,
    );
    if (config == null ||
        config.usesContainer != link.fromUbuntu ||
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
      endpoint: config.usesContainer ? config.endpoint : config.normalizedEndpoint,
      harness: link.harness,
    );
  }

  OxTerminalReconnectTarget? terminalReconnectTarget(String owner) {
    final session = sessions.where((row) => row.id == owner).firstOrNull;
    return session == null ? null : _terminalReconnectTargetFor(session);
  }

  OxTerminalReconnectTarget? _terminalReconnectTargetFor(OxChatSessionMeta session) {
    final link = session._terminalLink;
    if (link == null || link.fromUbuntu || link.agent != session.agentId) {
      return null;
    }
    final config = _terminalConfig(link.agent);
    if (config == null || config.usesDesktop || config.harness != link.harness) {
      return null;
    }
    return (
      owner: session.id,
      agent: link.agent,
      endpoint: config.normalizedEndpoint,
      binding: config.memoryBinding,
      connectionChanged: config.memoryBinding != link.binding,
    );
  }

  bool _isTerminalReplayRouteTarget(OxTerminalReconnectTarget target) =>
      !target.connectionChanged && terminalReconnectTarget(target.owner) == target;

  OxHarnessConnectionConfig _terminalReplayRouteSource(OxTerminalReconnectTarget target) {
    if (!_isTerminalReplayRouteTarget(target)) {
      throw const OxHarnessException('原电脑会话绑定已改变。请先核验主连接。');
    }
    return _terminalConfig(target.agent)!;
  }

  Future<String?> terminalReplayRouteEndpoint(OxTerminalReconnectTarget target) async =>
      _harnessService.terminalReplayRouteEndpoint(
        _terminalReplayRouteSource(target), owner: target.owner, agentId: target.agent,
      );

  Future<({String id, String name, String token})> pairTerminalReplayRoute(
    OxTerminalReconnectTarget target, {
    required String endpoint,
    required String code,
    required String name,
    required OxHarnessCall call,
  }) async {
    final source = _terminalReplayRouteSource(target);
    final session = sessions.firstWhere((row) => row.id == target.owner);
    final link = session._terminalLink!;
    return _harnessService.pairTerminalReplayRoute(source,
      owner: session.id, agentId: target.agent, cwd: link.cwd, model: link.model,
      endpoint: endpoint, code: code, name: name, call: call,
      stillCurrent: () => identical(session._terminalLink, link) && _isTerminalReplayRouteTarget(target),
    );
  }

  Future<void> removeTerminalReplayRoute(
    OxTerminalReconnectTarget target, {required OxHarnessCall call}
  ) async {
    await _harnessService.removeTerminalReplayRoute(_terminalReplayRouteSource(target),
      owner: target.owner, agentId: target.agent,
      stillCurrent: () => !call.isCancelled && _isTerminalReplayRouteTarget(target),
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
    OxParkedTerminalReply? pending,
  }) async {
    if (terminalReconnectTarget(target.owner) != target) {
      throw OxHarnessException('所选连接已改变，请重新核验。');
    }
    final session = sessions.firstWhere((row) => row.id == target.owner);
    if (pending != null && (!identical(pending.session, session) ||
        !isParkedTerminalReplyCurrent(pending))) {
      throw const OxHarnessException('这条回复的等待状态已改变。');
    }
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
        !session._endingTerminalReplay &&
        (pending == null || isParkedTerminalReplyCurrent(pending)) &&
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
          _commitTerminalConnection(
            session, link, target, messages, rebound: rebound,
          );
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
    final sources = {
      for (final row in messages)
        if (row._desktopSource case final source? when source.owner == session.id &&
            source.binding == link.binding && source.bridge == link.bridge)
          row: source,
    };
    session._terminalLink = link.reconnect(target.binding);
    session._parkedTerminalReplay = rebound;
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
              updatedAt: DateTime.now().toUtc().toIso8601String(),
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
