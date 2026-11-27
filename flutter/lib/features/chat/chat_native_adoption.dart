part of 'chat_runtime_state.dart';

extension OxChatNativeAdoption on OxChatRuntimeController {
  OxHarnessConnectionConfig _nativeConfig(String agentId) {
    final cfg = _terminalConfig(agentId);
    if (cfg == null || !oxBrowsableNativeClis.containsKey(cfg.harness)) {
      throw OxHarnessException('请选择已连接电脑 CLI 的 Agent。');
    }
    return cfg;
  }

  Future<OxNativeSessionPage> listNativeConversations(
    String agentId, {
    String cursor = '',
    required OxHarnessCall call,
  }) async {
    final cfg = _nativeConfig(agentId);
    final page = await _harnessService.listNativeSessions(
      cfg,
      cursor: cursor,
      call: call,
    );
    call.throwIfCancelled();
    if (_nativeConfig(agentId).memoryBinding != cfg.memoryBinding) {
      throw OxHarnessException('连接已改变，请重新选择。');
    }
    return page;
  }

  Future<OxNativeSessionPreview> previewNativeConversation(
    String agentId,
    OxNativeSessionEntry entry, {
    required String cwd,
    required OxHarnessCall call,
  }) async {
    final preview = await _harnessService.previewNativeSession(
      _nativeConfig(agentId),
      entry,
      cwd: cwd,
      agentId: agentId,
      call: call,
    );
    call.throwIfCancelled();
    if (!preview.belongsTo(agentId, _nativeConfig(agentId))) {
      throw OxHarnessException('连接已改变，请重新选择。');
    }
    return preview;
  }

  Future<String> acceptNativeConversation(
    String agentId,
    OxNativeSessionPreview preview, {
    required OxHarnessCall call,
  }) async {
    final cfg = _nativeConfig(agentId), revision = _sessionSelectionRevision;
    final selected = _appProviders?.currentAgentId;
    bool current() {
      call.throwIfCancelled();
      final now = _terminalConfig(agentId);
      return !_disposed &&
          _sessionSelectionRevision == revision &&
          _appProviders?.currentAgentId == selected &&
          now != null &&
          preview.belongsTo(agentId, now);
    }

    if (!current()) throw OxHarnessException('当前对话已切换，请重新预览。');
    if (_desktopSaving || _activeOperationToken != null || isCompacting) {
      throw OxHarnessException('请在当前操作结束后接入 CLI 会话。');
    }
    _desktopSaving = true;
    try {
      final settings = await _harnessService.adoptNativeSession(
        cfg,
        preview,
        agentId: agentId,
        call: call,
      );
      if (!current()) throw OxHarnessException('当前对话已切换，请重新预览。');
      final info = settings.info,
          owner = OxHarnessTerminalPreview.ownerFor(
            cfg,
            settings.info.sessionId,
          );
      final existing = sessions
          .where((session) => session.id == owner)
          .firstOrNull;
      if (existing != null) {
        final target = _terminalTarget(existing);
        if (existing._terminalLink?.nativeAdopted == true &&
            target?.agent == agentId &&
            target?.native == info.nativeSession &&
            target?.binding == cfg.memoryBinding) {
          return owner;
        }
        throw OxHarnessException('该 CLI 会话已关联本机的另一个 Agent。');
      }
      bool available() => current() && !_hasTerminalOwner(owner);
      final messages = <OxChatMessage>[], digests = <String, String>{};
      for (final (index, msg) in preview.messages.indexed) {
        final id = '${owner}_cli_$index';
        final row = OxHarnessHistoryRow(
          id: id,
          role: msg.isUser ? 'user' : 'assistant',
          content: msg.text,
        );
        digests[id] = row.digest;
        messages.add(
          OxChatMessage(
              id: id,
              isUser: msg.isUser,
              text: msg.text,
              fromTranscript: true,
              timestampLabel: '',
              createdAtMs: 0,
            )
            .._desktopSource = (
              owner: owner,
              binding: cfg.memoryBinding,
              bridge: info.sessionId,
              digest: row.digest,
            ),
        );
      }
      await _harnessService.sessions.bindDesktopSource(
        cfg,
        agentId: agentId,
        settings: settings,
        rows: digests,
        stillEmpty: available,
      );
      if (!available()) throw OxHarnessException('当前对话已改变，请重新预览。');
      final first = preview.messages.where((msg) => msg.isUser).firstOrNull;
      final title = preview.title.trim().isEmpty
          ? OxChatRuntimeController.suggestSessionTitle(first?.text ?? '')
          : preview.title.trim();
      final session =
          OxChatSessionMeta(
              id: owner,
              title: title.isEmpty ? '${oxBrowsableNativeClis[cfg.harness]} 会话' : title,
              agentId: agentId,
              updatedAt: '刚刚',
            )
            .._terminalLink = _TerminalLink(
              agent: agentId,
              harness: cfg.harness,
              binding: cfg.memoryBinding,
              bridge: info.sessionId,
              native: info.nativeSession,
              cwd: info.cwd,
              model: info.model,
              nativeAdopted: true,
            );
      sessions.insert(0, session);
      _sessionMessages[owner] = messages;
      try {
        _persistNow();
      } catch (_) {
        sessions.remove(session);
        _sessionMessages.remove(owner);
        throw OxHarnessException('本机暂时无法保存 CLI 会话，请重试。');
      }
      return owner;
    } finally {
      _desktopSaving = false;
      _notifySafely();
    }
  }
}
