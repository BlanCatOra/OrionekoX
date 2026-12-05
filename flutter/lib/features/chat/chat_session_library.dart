part of 'chat_runtime_state.dart';

enum OxSessionAction {
  pin('置顶'),
  unpin('取消置顶'),
  archive('归档'),
  restore('恢复');

  const OxSessionAction(this.label);
  final String label;
}

extension OxSessionLibrary on OxChatRuntimeController {
  /// Archiving retains the session, its bindings, drafts and pin. A new
  /// trailing message restores it. Loading older history or renaming does not.
  void _refreshArchivedSessions() {
    for (final session in sessions) {
      final mark = session._archive;
      if (mark == null) continue;
      final rows = _sessionMessages[session.id];
      if (rows == null) continue;
      final tail = rows.lastOrNull?.id ?? '';
      if (tail != mark.tail &&
          (rows.length > mark.count || rows.any((r) => r.id == mark.tail))) {
        session._archive = null;
      } else if (rows.length != mark.count || tail != mark.tail) {
        session._archive = (tail: tail, count: rows.length);
      }
    }
  }

  /// 归档落库：先写冷库，成功后才释放内存热窗。
  ///
  /// 落库同步完成（不含 JSON 编码以外的等待），失败时回滚归档标记，
  /// 宁可体积不降，也不让原文在落库前离开内存。
  void _archiveToStore(
    OxChatSessionMeta session,
    List<OxChatMessage> rows, {
    OxSessionKind kind = OxSessionKind.standard,
    bool summarize = true,
  }) {
    final archive = _sessionArchive;
    if (archive == null) return;
    if (rows.isEmpty && archive.store.contains(session.id)) return;
    final stamp = DateTime.now().toUtc();
    try {
      archive.store.archiveAll(
        sessionId: session.id,
        rows: [for (final row in rows) _localMessageJson(row)],
        agentId: session.agentId,
        kind: kind.wire,
        archivedThroughSeq: rows.isEmpty ? 0 : rows.length - 1,
        archivedAt: stamp,
      );
      session._archivedAt = stamp.toIso8601String();
      session._archivedThroughSeq = rows.isEmpty ? 0 : rows.length - 1;
      session._sessionKind = kind.wire;
      _sessionMessages.remove(session.id);
      _archiveWindowLoaded.remove(session.id);
      if (summarize) _queueArchiveSummary(session);
    } catch (_) {
      session._archive = null;
      session._archivedAt = '';
      session._archivedThroughSeq = 0;
    }
  }

  /// 记忆候选：归档摘要把提要排进来，等用户确认或丢弃。
  List<({int id, String sessionId, String text, String status})>
  memoryCandidates({int limit = 50}) {
    final archive = _sessionArchive;
    if (archive == null) return const [];
    return archive.store.candidates(limit: limit);
  }

  void resolveMemoryCandidate(int id, String status) {
    final archive = _sessionArchive;
    if (archive == null) return;
    archive.store.resolveCandidate(id, status);
    if (!_disposed) _notifySafely();
  }

  /// 测试与退出前等待归档摘要落定。
  Future<void> settleArchiveSummaries() async {
    for (var i = 0; i < 400; i++) {
      final archive = _sessionArchive;
      if (archive == null) return;
      final pending = archive.store
          .sessions()
          .where((s) => s.summaryStatus == 'pending');
      if (pending.isEmpty) return;
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }

  /// 归档后异步归纳：摘要写回冷库与元数据，界面据此显示“正在整理 / 已入记忆库”。
  void _queueArchiveSummary(OxChatSessionMeta session) {
    final archive = _sessionArchive;
    if (archive == null || session._summaryStatus == 'indexed') return;
    session._summaryStatus = 'pending';
    try {
      archive.store.setSummary(session.id, '', status: 'pending');
    } catch (_) {
      return;
    }
    unawaited(_summarizeArchived(session.id));
  }

  Future<void> _summarizeArchived(String sessionId) async {
    final archive = _sessionArchive;
    if (archive == null) return;
    var status = 'local';
    var text = '';
    try {
      await Future<void>.delayed(Duration.zero);
      text = summarizeArchivedRows(archive.store.readAll(sessionId));
      archive.store.setSummary(sessionId, text, status: 'local');
      // 候选留在冷库里等用户确认；有记忆库时再写 L1 并刷新索引。
      archive.store.addCandidate(sessionId, text);
      if (await _publishArchiveSummary(sessionId, text)) {
        status = 'indexed';
        archive.store.setSummary(sessionId, text, status: status);
      }
    } catch (_) {
      status = 'failed';
      try {
        archive.store.setSummary(sessionId, '', status: status);
      } catch (_) {}
    }
    final session = sessions.where((s) => s.id == sessionId).firstOrNull;
    if (session != null) session._summaryStatus = status;
    if (_disposed) return;
    _persistSafely();
    _notifySafely();
  }

  /// 把归档提要写成该 Agent 的 L1 记忆，并刷新正文索引。
  ///
  /// 只有这一步行成功，列表才允许显示“已入记忆库”；失败就停在“已生成本地提要”。
  Future<bool> _publishArchiveSummary(String sessionId, String text) async {
    final providers = _appProviders;
    final archive = _sessionArchive;
    final body = text.trim();
    if (providers == null || archive == null || body.isEmpty) return false;
    final session = sessions.where((s) => s.id == sessionId).firstOrNull;
    final agentId = session?.agentId ?? activeSession.agentId;
    if (agentId.isEmpty) return false;
    final rows = archive.store.readAll(sessionId);
    final lastId = rows.isEmpty ? '' : (rows.last['id'] as String? ?? '');
    final seq = session?._archivedThroughSeq ?? 0;
    try {
      final store = providers.memoryStore;
      store.upsert(
        OxMemoryRecord(
          id: 'archive:$sessionId:$seq',
          layer: OxMemoryLayer.l1,
          content: body,
          agentId: agentId,
          sourceSession: sessionId,
          sourceTurnId: lastId,
        ),
      );
      store.rebuildIndex(agentId);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 助手语音浮窗关闭：整段原文进冷库，会话标成语音临时会话。
  ///
  /// 语音对话不进普通会话列表，归档页里单独折叠；转成普通会话只需恢复。
  bool archiveVoiceTranscript(String sessionId) {
    if (_disposed) return false;
    final session = sessions.where((s) => s.id == sessionId).firstOrNull;
    if (session == null) return false;
    final rows = messagesOf(sessionId);
    if (rows.isEmpty) return false;
    // 短指令、单轮工具问答、误唤醒：只封存原文，不调归纳、不进记忆候选。
    final spoken = rows
        .where((row) => row.isUser)
        .map((row) => row.text.trim())
        .join();
    final meaningful = spoken.length >= 40 && !OxVoiceGate.isThrowaway(spoken);
    session._archive ??= (tail: rows.lastOrNull?.id ?? '', count: rows.length);
    _archiveToStore(
      session,
      rows,
      kind: OxSessionKind.assistantEphemeral,
      summarize: meaningful,
    );
    if (!session.isArchived) return false;
    _persistSafely();
    return true;
  }

  /// 归档里的语音会话转成普通会话：解绑语音类别，其余按普通归档处理。
  bool convertVoiceToStandard(String sessionId) {
    final session = sessions.where((s) => s.id == sessionId).firstOrNull;
    if (session == null || !session.isArchived) return false;
    if (session._sessionKind == OxSessionKind.standard.wire) return false;
    session._sessionKind = OxSessionKind.standard.wire;
    final archive = _sessionArchive;
    try {
      archive?.store.setKind(sessionId, OxSessionKind.standard.wire);
    } catch (_) {}
    _persistSafely();
    _notifySafely();
    return true;
  }

  OxChatSessionMeta _libraryLanding(String agentId) {
    final recent = recentSessions
        .where((s) => s.agentId == agentId)
        .firstOrNull;
    if (recent != null) return recent;
    final next = OxChatSessionMeta(
      id: _allocateSessionId(),
      title: _deduplicateSessionTitle('新对话'),
      agentId: agentId,
      updatedAt: DateTime.now().toUtc().toIso8601String(),
    );
    sessions.insert(0, next);
    _sessionMessages[next.id] = _newChatMessages(next.id, agentId);
    return next;
  }

  /// A batch is committed as one local edit. Ignore stale UI snapshots.
  void organizeSessions(
    Iterable<OxChatSessionMeta> entries,
    OxSessionAction action,
  ) {
    final targets = entries.toSet();
    if (targets.isEmpty ||
        _disposed ||
        _groupDispatch != null ||
        !sessions.toSet().containsAll(targets)) {
      throw StateError('对话已变更，请重新选择。');
    }
    if (action == OxSessionAction.archive &&
        targets.any(
          (s) =>
              streamingSessionId == s.id ||
              s._parkedTerminalReplay != null ||
              hasPendingApproval(s.id),
        )) {
      throw StateError('请等正在进行的对话结束后再归档。');
    }
    final active = activeSession;
    final before = {for (final s in targets) s: (s._pinTime, s._archive)};
    final pinTime = DateTime.now().microsecondsSinceEpoch;
    for (final s in targets) {
      switch (action) {
        case OxSessionAction.pin:
          if (!s.isArchived && !s.isPinned) s._pinTime = pinTime;
        case OxSessionAction.unpin:
          if (!s.isArchived) s._pinTime = 0;
        case OxSessionAction.archive:
          final rows = messagesOf(s.id);
          s._archive ??= (tail: rows.lastOrNull?.id ?? '', count: rows.length);
          _archiveToStore(s, rows);
        case OxSessionAction.restore:
          // 先把冷库原文整段读回内存，恢复后主 JSON 才接得回这段历史。
          if (!restoreArchivedHistory(s.id)) messagesOf(s.id);
          s._archive = null;
      }
    }
    final move =
        action == OxSessionAction.archive &&
        active.isArchived &&
        targets.contains(active);
    final count = sessions.length;
    if (move) activeSessionId = _libraryLanding(active.agentId).id;
    if (!_persistSafely()) {
      if (move) {
        if (sessions.length > count) {
          sessions.remove(activeSession);
          _sessionMessages.remove(activeSessionId);
        }
        activeSessionId = active.id;
      }
      before.forEach((session, saved) {
        session._pinTime = saved.$1;
        session._archive = saved.$2;
      });
      throw StateError('会话整理未保存，请重试。');
    }
    if (move) {
      highlightedMessageId = null;
      _messageRevealQuery = null;
      multiSelect = false;
      selectedIds.clear();
      _syncSelectionToAppProviders();
      _checkPendingMcpConnection();
    }
    _notifySafely();
  }
}
