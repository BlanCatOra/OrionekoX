part of 'chat_runtime_state.dart';

String _nativeHistoryDigest(Iterable<OxNativeMessage> rows) =>
    OxHarnessDigest.sha256Hex(
      jsonEncode([
        for (final row in rows) [row.isUser, row.text],
      ]),
    );

// Codex 与 AGY 的 Host 会把同一轮的可见分段合成一条流式回执。
// 只在核对已有本机回复时按相应的分隔符匹配，原生历史行的边界保持不变。
int _matchingNativeEnd(
  List<OxNativeMessage> remote,
  int start,
  OxChatMessage local, {
  String? assistantSeparator,
}) {
  if (start >= remote.length || remote[start].isUser != local.isUser) return -1;
  final first = remote[start].text;
  if (local.text == first) return start + 1;
  if (assistantSeparator == null || !local.text.startsWith(first)) return -1;
  var offset = first.length, end = start + 1;
  while (offset < local.text.length && end < remote.length) {
    final next = remote[end];
    if (next.isUser ||
        !local.text.startsWith(assistantSeparator, offset) ||
        !local.text.startsWith(next.text, offset + assistantSeparator.length)) {
      return -1;
    }
    offset += assistantSeparator.length + next.text.length;
    end++;
  }
  return offset == local.text.length ? end : -1;
}

OxChatMessage _nativeTranscriptMessage(
  String owner,
  String binding,
  String bridge,
  int index,
  OxNativeMessage msg,
) {
  final row = OxHarnessHistoryRow(
    id: '${owner}_cli_$index',
    role: msg.isUser ? 'user' : 'assistant',
    content: msg.text,
  );
  return OxChatMessage(
      id: row.id,
      isUser: msg.isUser,
      text: msg.text,
      fromTranscript: true,
      timestampLabel: '',
      createdAtMs: 0,
    )
    .._desktopSource = (
      owner: owner,
      binding: binding,
      bridge: bridge,
      digest: row.digest,
    );
}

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

  ({OxImportedTranscript document, Future<void> Function(OxHarnessCall) verify})
  prepareNativeTranscriptCopy(String agentId, OxNativeSessionPreview preview) {
    final config = _nativeConfig(agentId);
    if (preview.canAdopt || !preview.belongsTo(agentId, config)) {
      throw OxHarnessException('请选择当前连接的只读会话。');
    }
    final source = jsonEncode([
      config.harness,
      config.bindingEndpoint,
      preview.cwd,
      preview.entry.id,
    ]);
    OxImportedTranscript document(OxNativeSessionPreview value) =>
        OxImportedTranscript.fromPreview(
          source: source,
          revision: value.receipt,
          messages: value.messages,
          title: value.title.isEmpty
              ? '${oxBrowsableNativeClis[config.harness]} 对话'
              : value.title,
        );
    final chosen = document(preview);
    final revision = _sessionSelectionRevision;
    final selected = _appProviders?.currentAgentId;
    final agent = _appProviders?.activeAgentById(agentId);
    void requireSource(OxHarnessCall call) {
      call.throwIfCancelled();
      final current = _terminalConfig(agentId);
      if (_disposed ||
          revision != _sessionSelectionRevision ||
          current == null ||
          _appProviders?.currentAgentId != selected ||
          _appProviders?.activeAgentById(agentId) != agent ||
          !preview.belongsTo(agentId, current)) {
        throw OxHarnessException('来源会话或连接已更改，请重新预览。');
      }
    }

    return (
      document: chosen,
      verify: (call) async {
        requireSource(call);
        if (config.harness == 'pi') {
          // Pi 的预览直接读取 Host 已保存的分支。
          final fresh = await previewNativeConversation(
            agentId,
            preview.entry,
            cwd: preview.cwd,
            call: call,
          );
          requireSource(call);
          if (fresh.canAdopt || document(fresh).digest != chosen.digest) {
            throw OxHarnessException('电脑上的会话已更新，请重新预览。');
          }
        }
      },
    );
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
        final row = _nativeTranscriptMessage(
          owner,
          cfg.memoryBinding,
          info.sessionId,
          index,
          msg,
        );
        digests[row.id] = row._desktopSource!.digest;
        messages.add(row);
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
              title: title.isEmpty
                  ? '${oxBrowsableNativeClis[cfg.harness]} 会话'
                  : title,
              agentId: agentId,
              updatedAt: '刚刚',
            )
            .._nativeHistoryPrefix = (
              length: messages.length,
              digest: _nativeHistoryDigest(preview.messages),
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

  OxDesktopTarget? get nativeHistoryTarget {
    if (_disposed ||
        sessions.isEmpty ||
        activeSession._terminalLink?.nativeAdopted != true ||
        _appProviders?.currentAgentId != activeSession.agentId) {
      return null;
    }
    return _terminalTarget(activeSession);
  }

  bool get syncingNativeHistory => _nativeHistoryCall != null;

  Future<({int added, bool awaitingReply})> syncNativeHistory(
    OxDesktopTarget target, {
    required OxHarnessCall call,
  }) async {
    call.throwIfCancelled();
    if (syncingNativeHistory ||
        _activeOperationToken != null ||
        isCompacting ||
        _desktopSaving) {
      throw OxHarnessException('请在当前操作结束后同步电脑消息。');
    }
    if (nativeHistoryTarget != target) {
      throw OxHarnessException('当前对话或主机连接已改变。');
    }
    final session = activeSession, revision = _sessionSelectionRevision;
    final link = session._terminalLink!, providers = _appProviders!;
    void cancelIfChanged() {
      if (_sessionSelectionRevision != revision ||
          nativeHistoryTarget != target ||
          !identical(activeSession, session) ||
          _activeOperationToken != null ||
          isCompacting ||
          _desktopSaving) {
        call.cancel();
      }
    }

    _nativeHistoryCall = call;
    addListener(cancelIfChanged);
    providers.addListener(cancelIfChanged);
    _notifySafely();
    try {
      final result = await _harnessService.readBoundNativeHistory(
        _nativeConfig(target.agent),
        owner: target.owner,
        agentId: target.agent,
        bridge: link.bridge,
        native: link.native,
        cwd: link.cwd,
        call: call,
      );
      cancelIfChanged();
      call.throwIfCancelled();
      return _appendNativeHistory(
        session,
        link,
        result.record,
        result.preview.messages,
      );
    } on FileSystemException {
      call.throwIfCancelled();
      throw OxHarnessException('本机暂时无法读取原会话记录，请重试。');
    } finally {
      providers.removeListener(cancelIfChanged);
      removeListener(cancelIfChanged);
      _nativeHistoryCall = null;
      _notifySafely();
    }
  }

  ({int added, bool awaitingReply}) _appendNativeHistory(
    OxChatSessionMeta session,
    _TerminalLink link,
    OxHarnessConversation record,
    List<OxNativeMessage> remote,
  ) {
    final list = _sessionMessages[session.id]!;
    final local = list
        .where((m) => m.isModelHistory && m.text.trim().isNotEmpty)
        .toList();
    final conflict = OxHarnessException('本机和电脑的已有消息不同，请核对两边的原会话。');
    if (local.isEmpty ||
        local.length > remote.length ||
        list.any((m) => m.isModelHistory && m.deliveryState != 'sent')) {
      throw conflict;
    }
    final digests = <String, String>{};
    var matched = 0;
    for (final (i, row) in local.indexed) {
      if (row.nativeSession.isNotEmpty && row.nativeSession != link.native) {
        throw conflict;
      }
      final start = matched;
      final phoneReply =
          !row.fromTranscript &&
          !row.isUser &&
          row.backend == link.harness &&
          i > 0 &&
          local[i - 1].isUser &&
          row.turnId == local[i - 1].id;
      matched = _matchingNativeEnd(
        remote,
        start,
        row,
        assistantSeparator: phoneReply
            ? switch (link.harness) {
                'codex' => '\n\n',
                'agy' || 'opencode' => '',
                _ => null,
              }
            : null,
      );
      if (matched < 0) throw conflict;
      final digest = OxHarnessHistoryRow(
        id: row.id,
        role: row.isUser ? 'user' : 'assistant',
        content: row.text,
      ).digest;
      if (row.fromTranscript &&
          (row.id != '${session.id}_cli_$start' ||
              row._desktopSource !=
                  (
                    owner: session.id,
                    binding: link.binding,
                    bridge: link.bridge,
                    digest: digest,
                  ))) {
        throw conflict;
      }
      digests[row.id] = digest;
    }
    if (record.acknowledged.entries.any((e) => digests[e.key] != e.value)) {
      throw conflict;
    }
    if (record.pending case final pending?) {
      final staged = pending['rows'];
      if (staged is! Map ||
          staged.entries.any((e) => digests[e.key] != e.value) ||
          !local.any(
            (row) =>
                !row.isUser &&
                row.turnId == record.pendingUser &&
                digests[row.id] == pending['generated'],
          )) {
        throw conflict;
      }
    }
    final previous = session._nativeHistoryPrefix;
    if (previous != null &&
        (previous.length > matched ||
            _nativeHistoryDigest(remote.take(previous.length)) !=
                previous.digest)) {
      throw conflict;
    }

    // 原生预览只含可见文本，末尾尚未收到回复的问题留到下次读取。
    var through = remote.length;
    while (through > matched && remote[through - 1].isUser) {
      through--;
    }
    final awaitingReply = through < remote.length;
    final oldLength = list.length;
    final prefix = (
      length: through,
      digest: _nativeHistoryDigest(remote.take(through)),
    );
    if (through == matched && previous == prefix) {
      return (added: 0, awaitingReply: awaitingReply);
    }
    final ids = list.map((row) => row.id).toSet();
    final added = <OxChatMessage>[];
    for (var i = matched; i < through; i++) {
      final row = _nativeTranscriptMessage(
        session.id,
        link.binding,
        link.bridge,
        i,
        remote[i],
      );
      if (!ids.add(row.id)) throw conflict;
      added.add(row);
    }
    list.addAll(added);
    session._nativeHistoryPrefix = prefix;
    if (!_persistSafely()) {
      list.removeRange(oldLength, list.length);
      session._nativeHistoryPrefix = previous;
      throw OxHarnessException('本机暂时无法保存电脑消息，请重试。');
    }
    return (added: added.length, awaitingReply: awaitingReply);
  }
}
