part of 'chat_runtime_state.dart';

String _nativeHistoryDigest(Iterable<OxNativeMessage> rows) =>
    OxHarnessDigest.sha256Hex(
      jsonEncode([
        for (final row in rows) [row.isUser, row.text],
      ]),
    );

// Codex 与 AGY 的 Host 会把同一轮的可见分段合成一条流式回执。
// 只在核对已有本机回复时按相应的分隔符匹配，原生历史行的边界保持不变。
({int next, bool matches}) _matchNativeMessage(
  List<OxNativeMessage> remote,
  int start,
  OxChatMessage local, {
  String? assistantSeparator,
}) {
  if (start >= remote.length || remote[start].isUser != local.isUser)
    return (next: start, matches: false);
  final first = remote[start].text;
  if (local.text == first) return (next: start + 1, matches: true);
  if (assistantSeparator == null || !local.text.startsWith(first))
    return (next: start, matches: false);
  var offset = first.length, end = start + 1;
  while (offset < local.text.length && end < remote.length) {
    final next = remote[end];
    if (next.isUser ||
        !local.text.startsWith(assistantSeparator, offset) ||
        !local.text.startsWith(next.text, offset + assistantSeparator.length)) {
      return (next: end, matches: false);
    }
    offset += assistantSeparator.length + next.text.length;
    end++;
  }
  return (next: end, matches: offset == local.text.length);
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

class OxNativeHistoryDifference extends OxHarnessException {
  OxNativeHistoryDifference._(
    this.target,
    this._revision,
    this.local,
    this.localIndex,
    this.preview,
    this.remoteIndex,
  ) : super(
         target.endpoint == oxContainerHarnessEndpoint
             ? 'Ox 与 Ubuntu 终端的对话正文不同。'
             : '手机与电脑的对话正文不同。',
       );

  final OxDesktopTarget target;
  final int _revision;
  final List<OxNativeMessage> local;
  final int localIndex, remoteIndex;
  final OxNativeSessionPreview preview;
}

OxImportedTranscript _nativeCopyDocument(
  OxHarnessConnectionConfig config,
  OxNativeSessionPreview preview, {
  String? revision,
}) => OxImportedTranscript.fromPreview(
  source: jsonEncode([
    config.harness,
    config.bindingEndpoint,
    preview.cwd,
    preview.entry.id,
  ]),
  revision: revision,
  messages: preview.messages,
  title: preview.title.isEmpty
      ? '${oxBrowsableNativeClis[config.harness]} 对话'
      : preview.title,
);

extension OxChatNativeAdoption on OxChatRuntimeController {
  OxHarnessConnectionConfig? get localNativeHistoryConfig {
    if (_disposed ||
        sessions.isEmpty ||
        _appProviders?.currentAgentId != activeSession.agentId) {
      return null;
    }
    final config = _terminalConfig(
      activeSession.agentId,
      allowManagedHost: true,
    );
    return config != null &&
            config.usesManagedHost &&
            oxBrowsableNativeClis.containsKey(config.harness)
        ? config
        : null;
  }

  OxHarnessConnectionConfig _nativeConfig(String agentId) {
    final cfg = _terminalConfig(agentId, allowManagedHost: true);
    if (cfg == null || !oxBrowsableNativeClis.containsKey(cfg.harness)) {
      throw OxHarnessException('请选择已配置 CLI 的 Agent。');
    }
    return cfg;
  }

  Future<OxNativeSessionPage> listNativeConversations(
    String agentId, {
    String cursor = '',
    String? cwd,
    required OxHarnessCall call,
  }) async {
    final cfg = _nativeConfig(agentId);
    final page = await _harnessService.listNativeSessions(
      cfg,
      cursor: cursor,
      cwd: cwd,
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
    OxImportedTranscript document(OxNativeSessionPreview value) =>
        _nativeCopyDocument(config, value, revision: value.receipt);
    final chosen = document(preview);
    final revision = _sessionSelectionRevision;
    final selected = _appProviders?.currentAgentId;
    final agent = _appProviders?.activeAgentById(agentId);
    void requireSource(OxHarnessCall call) {
      call.throwIfCancelled();
      final current = _terminalConfig(agentId, allowManagedHost: true);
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
        if (oxReadOnlyNativeClis.contains(config.harness)) {
          final fresh = await previewNativeConversation(
            agentId,
            preview.entry,
            cwd: preview.cwd,
            call: call,
          );
          requireSource(call);
          if (fresh.canAdopt || document(fresh).digest != chosen.digest) {
            throw OxHarnessException(
              config.usesContainer
                  ? 'Ubuntu 终端中的会话已更新，请重新预览。'
                  : '电脑上的会话已更新，请重新预览。',
            );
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
      final now = _terminalConfig(agentId, allowManagedHost: true);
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
              fromUbuntu: cfg.usesContainer,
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
    if (activeSession._parkedTerminalReplay != null) {
      throw const OxHarnessException(OxChatRuntimeController._terminalReplayPendingMessage);
    }
    if (syncingNativeHistory ||
        _activeOperationToken != null ||
        isCompacting ||
        _desktopSaving) {
      throw OxHarnessException('请在当前操作结束后同步 CLI 消息。');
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
        result.preview,
        target,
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

  bool isNativeDifferenceCurrent(OxNativeHistoryDifference difference) =>
      nativeHistoryTarget == difference.target &&
      _sessionSelectionRevision == difference._revision &&
      !isCompacting &&
      _activeOperationToken == null &&
      !_desktopSaving;

  ({OxImportedTranscript document, Future<void> Function(OxHarnessCall) verify})
  prepareNativeDifferenceCopy(OxNativeHistoryDifference difference) {
    final target = difference.target;
    void requireCurrent() {
      if (!isNativeDifferenceCurrent(difference)) {
        throw OxHarnessException('当前对话或主机连接已改变，请重新同步。');
      }
      final rows = messagesOf(target.owner)
          .where((row) => row.isModelHistory && row.text.trim().isNotEmpty);
      if (!listEquals([
        for (final row in rows) (isUser: row.isUser, text: row.text),
      ], difference.local)) {
        throw OxHarnessException('Ox 对话已更新，请重新同步。');
      }
    }

    requireCurrent();
    final config = _nativeConfig(target.agent);
    final link = activeSession._terminalLink!;
    final chosen = _nativeCopyDocument(config, difference.preview);
    return (
      document: chosen,
      verify: (call) async {
        call.throwIfCancelled();
        requireCurrent();
        final fresh = await _harnessService.readBoundNativeHistory(
          config,
          owner: target.owner,
          agentId: target.agent,
          bridge: link.bridge,
          native: link.native,
          cwd: link.cwd,
          call: call,
        );
        call.throwIfCancelled();
        requireCurrent();
        if (_nativeCopyDocument(config, fresh.preview).digest !=
            chosen.digest) {
          throw OxHarnessException('CLI 对话已更新，请重新同步。');
        }
      },
    );
  }

  ({int added, bool awaitingReply}) _appendNativeHistory(
    OxChatSessionMeta session,
    _TerminalLink link,
    OxHarnessConversation record,
    OxNativeSessionPreview preview,
    OxDesktopTarget target,
  ) {
    final remote = preview.messages;
    final list = _sessionMessages[session.id]!;
    final local = list
        .where((m) => m.isModelHistory && m.text.trim().isNotEmpty)
        .toList();
    const conflict = OxHarnessException('Ox 与原 CLI 会话的已有消息不同，请核对原文。');
    final previous = session._nativeHistoryPrefix;
    Never differenceAt(int localIndex, int remoteIndex) =>
        throw OxNativeHistoryDifference._(
          target,
          _sessionSelectionRevision,
          List.unmodifiable(
            local.map((row) => (isUser: row.isUser, text: row.text)),
          ),
          localIndex,
          preview,
          remoteIndex,
        );
    if (list.any((m) => m.isModelHistory && m.deliveryState != 'sent') ||
        local.any(
          (m) => m.nativeSession.isNotEmpty && m.nativeSession != link.native,
        )) {
      throw conflict;
    }
    for (final row in local.where((r) => r.fromTranscript)) {
      final source = row._desktopSource;
      if (source == null ||
          source.owner != session.id ||
          source.binding != link.binding ||
          source.bridge != link.bridge) {
        throw conflict;
      }
    }
    if (local.isEmpty) {
      if (previous != null && previous.length > 0) differenceAt(0, 0);
      throw conflict;
    }
    final digests = <String, String>{};
    var matched = 0;
    for (final (i, row) in local.indexed) {
      final start = matched;
      final phoneReply =
          !row.fromTranscript &&
          !row.isUser &&
          row.backend == link.harness &&
          i > 0 &&
          local[i - 1].isUser &&
          row.turnId == local[i - 1].id;
      final match = _matchNativeMessage(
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
      if (!match.matches) {
        if (match.next < remote.length ||
            match.next < (previous?.length ?? 0)) {
          differenceAt(i, match.next);
        }
        throw conflict;
      }
      matched = match.next;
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
    if (previous != null &&
        previous.length > matched &&
        previous.length <= remote.length &&
        _nativeHistoryDigest(remote.take(previous.length)) == previous.digest) {
      differenceAt(local.length, matched);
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
      throw OxHarnessException('本机暂时无法保存同步的消息，请重试。');
    }
    return (added: added.length, awaitingReply: awaitingReply);
  }
}
