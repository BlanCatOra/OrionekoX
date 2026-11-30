part of 'chat_runtime_state.dart';

OxChatMessage _readLocalMessage(
  Map<String, dynamic> row,
  String session,
  String? agent,
) {
  final message = OxChatMessage.fromJson(row);
  if (agent != null && row.containsKey(OxLocalCompaction.key)) {
    message._localCompaction = OxLocalCompaction.read(
      row,
      session: session,
      agent: agent,
    );
  }
  return message;
}

/// 原文只附在本机持久化的摘要行上。复制消息到分支或导出对话仍使用普通消息字段。
Map<String, dynamic> _localMessageJson(OxChatMessage message) => {
  ...message.toJson(),
  if (message._localCompaction case final archive?)
    OxLocalCompaction.key: archive.toJson(),
};

typedef OxChatReadingSource = ({
  OxChatSessionMeta session,
  OxChatMessage message,
  bool archived,
});

typedef OxLocalCompactionResult = ({bool ok, String message, int removedCount});
typedef OxLocalCompactionPreview = ({
  int archivedRows,
  int historyTokens,
  int retainedTokens,
});
typedef _LocalCompactionPlan = ({
  int cut,
  List<OxChatMessage> recent,
  List<Map<String, dynamic>> originals,
  Set<String> replaced,
});

extension OxLocalChatCompaction on OxChatRuntimeController {
  /// 从会话及其本机归档读取原文和摘要，不向记忆 Markdown 重复写入。
  List<OxMemoryRecord> memoryConversationRecords(
    String agentId, {
    bool includeOriginals = true,
  }) => _memoryConversationRecords(
    agentId,
    sessions.where((session) => session.agentId == agentId),
    includeOriginals: includeOriginals,
  );

  List<OxMemoryRecord> _memoryConversationRecords(
    String agentId,
    Iterable<OxChatSessionMeta> owned, {
    bool includeOriginals = true,
  }) {
    if (_disposed || agentId.isEmpty) return const [];
    final records = <OxMemoryRecord>[];
    final seen = <(String, String)>{};
    void add(
      OxChatSessionMeta session,
      String id,
      String body,
      OxMemoryLayer layer,
      int time,
    ) {
      if (id.isEmpty || body.trim().isEmpty || !seen.add((session.id, id))) {
        return;
      }
      records.add(OxMemoryRecord(
        id: 'chat:${Uri.encodeComponent(session.id)}:${Uri.encodeComponent(id)}',
        layer: layer,
        content: body,
        agentId: agentId,
        sourceSession: session.id,
        sourceTurnId: id,
        updatedAt: time > 0
            ? DateTime.fromMillisecondsSinceEpoch(time).toIso8601String()
            : '',
      ));
    }

    for (final session in owned) {
      for (final message in messagesOf(session.id)) {
        final archive = message._localCompaction;
        if (archive != null &&
            archive.agentId == agentId &&
            archive.sessionId == session.id) {
          add(session, message.id, message.text, OxMemoryLayer.l1, message.createdAtMs);
          if (!includeOriginals) continue;
          for (final original in archive.messages) {
            if (original['activitySource'] != null ||
                original['cardGreeting'] != null ||
                original['transcriptSummary'] == true ||
                original['historicalOnly'] == true ||
                original['imageGeneration'] != null ||
                (original['deliveryState'] ?? 'sent') != 'sent' ||
                const ['workflow', 'desktopPet'].contains(original['inputSource'])) {
              continue;
            }
            final id = original['id'];
            final text = original['text'];
            final markdown = original['rawMarkdown'];
            if (id is String && text is String) {
              add(
                session,
                id,
                text.isNotEmpty ? text : (markdown is String ? markdown : ''),
                OxMemoryLayer.l0,
                switch (original['createdAtMs']) { int time => time, _ => 0 },
              );
            }
          }
        } else if (message.isLocalSummary && archive == null) {
          add(session, message.id, message.text, OxMemoryLayer.l1, message.createdAtMs);
        } else if (includeOriginals && message.isModelHistory && !message.isLocalSummary &&
            !message.inputSource.isBackground &&
            message._activitySource == null &&
            message.deliveryState == 'sent') {
          add(
            session,
            message.id,
            message.text.isEmpty ? message.rawMarkdown : message.text,
            OxMemoryLayer.l0,
            message.createdAtMs,
          );
        }
      }
    }
    return OxMemoryRecord.newestFirst(records);
  }

  void _mergeActiveLocalHistory(
    List<OxChatMessage> live,
    List incoming,
    OxChatSessionMeta session,
  ) {
    final byId = {for (final row in live) row.id: row};
    final activeIds = {
      for (final reply in [_streamingTarget, _harnessReply])
        if (reply != null && identical(byId[reply.id], reply)) ...[
          reply.id,
          reply.turnId,
        ],
    };
    final eligible = incoming.whereType<Map<String, dynamic>>().where((row) {
      if (!row.containsKey(OxLocalCompaction.key)) return true;
      final archive = OxLocalCompaction.read(
        row,
        session: session.id,
        agent: session.agentId,
      );
      return archive != null &&
          !archive.messages.any(
            (original) => activeIds.contains(original['id']),
          );
    }).toList();
    final merged = OxLocalCompaction.mergeSession(
      live.map(_localMessageJson).toList(),
      eligible,
      session.id,
      session.agentId,
    );
    // 保留流式回复和审批回调正在使用的消息对象。
    live
      ..clear()
      ..addAll(
        merged.whereType<Map<String, dynamic>>().map((row) {
          final existing = byId[row['id']];
          if (!row.containsKey(OxLocalCompaction.key) && existing != null) {
            return existing;
          }
          return _readLocalMessage(row, session.id, session.agentId);
        }),
      );
  }

  bool _commitLocalHistory(List<OxChatMessage> next) {
    final service = _persistence;
    if (service != null) {
      try {
        service.saveCompactedChatSync(
          _chatState(activeRows: next, clearReplay: true),
        );
      } catch (_) {
        return false;
      }
    }
    _sessionMessages[activeSessionId] = next;
    _discardInvalidQuotes();
    selectedIds.retainAll(next.map((m) => m.id));
    _releaseCommittedReplies();
    _notifySafely();
    return true;
  }

  (OxChatSessionMeta, List<OxChatMessage>, int) _localCompactionTarget(
    int? keepRecent,
  ) {
    if (_disposed) throw const FormatException('会话已关闭。');
    if (activeSession.usesDesktopSettings || activeAgentUsesHarness) {
      throw const FormatException('请在当前会话使用 Harness 压缩。');
    }
    if (_activeOperationToken != null || isCompacting || hasPendingApproval(activeSessionId)) {
      throw const FormatException('当前有生成任务进行中，请稍后再压缩。');
    }
    final rows = _sessionMessages[activeSessionId] ?? const <OxChatMessage>[];
    final keep = keepRecent == null
        ? rows.length - _previewLocalCompaction(rows).archivedRows
        : keepRecent.clamp(2, 30);
    if (rows.length <= keep) {
      throw const FormatException('当前没有可收拢的完整轮次。');
    }
    return (activeSession, rows, keep);
  }

  OxLocalCompactionPreview get localCompactionPreview =>
      _previewLocalCompaction(messages);

  static OxLocalCompactionPreview _previewLocalCompaction(
    List<OxChatMessage> rows,
  ) {
    final cumulative = <int>[0];
    final turnStarts = <int>[0];
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      if (i > 0 && row.isUser) turnStarts.add(i);
      cumulative.add(cumulative.last + 4 + OxCoreMemory.estimateTokens(row.text));
    }
    final total = cumulative.last;
    final budget = total ~/ 3;
    var cut = turnStarts.last;
    for (final start in turnStarts.reversed.skip(1)) {
      if (total - cumulative[start] > budget) break;
      cut = start;
    }
    if (cut == 1 && rows.first.isLocalSummary) cut = 0;
    return (
      archivedRows: cut,
      historyTokens: total,
      retainedTokens: total - cumulative[cut],
    );
  }

  bool get isGeneratingLocalSummary =>
      _activeCompactToken is OxOperitSummaryRun && _activeCompactOwner == activeSessionId;

  void cancelLocalSummary() {
    if (_activeCompactToken case OxOperitSummaryRun run) run.cancel();
  }

  /// 手动压缩使用当前 Agent 已授权的摘要回调，否则在本机提取摘要。
  Future<OxLocalCompactionResult> requestLocalSessionCompaction({int? keepRecent}) async {
    try {
      final (session, rows, keep) = _localCompactionTarget(keepRecent);
      final providers = _appProviders;
      final pipeline = providers?.operitPromptPipeline;
      final run = OxOperitSummaryRun.start(pipeline, session.agentId);
      if (run == null) return _compactRows(session, rows, keep);
      final plan = _prepareCompaction(session, rows, keep);
      final agent = providers!.activeAgentById(session.agentId);
      final provider = agent == null ? null : providers.resolveProviderForAgent(agent);
      final model = activeEffectiveModel;
      if (provider == null || !provider.isConfigured || model.isEmpty) {
        throw const FormatException('请在「模型与服务商」中配置用于生成摘要的模型。');
      }
      return await _runLocalSummary(
        run,
        pipeline!.grants,
        providers,
        agent!,
        provider,
        model,
        session,
        rows,
        plan,
      );
    } on FormatException catch (error) {
      return (ok: false, message: error.message, removedCount: 0);
    } on Exception {
      return (ok: false, message: '无法生成会话摘要，请重试。', removedCount: 0);
    }
  }

  Future<OxLocalCompactionResult> _runLocalSummary(
    OxOperitSummaryRun run,
    OxOperitPromptGrants grants,
    OxAppProviders providers,
    OxAgentSummary agent,
    OxProviderConfig provider,
    String model,
    OxChatSessionMeta session,
    List<OxChatMessage> rows,
    _LocalCompactionPlan plan,
  ) async {
    final protocol = OxProviderRegistry.resolve(provider.protocol);
    final Uri endpoint;
    try {
      endpoint = protocol.resolveChatUri(
        baseUrl: provider.endpoint,
        model: model,
        apiKey: provider.apiKey,
        authTypeOverride: provider.authType,
      );
    } on FormatException {
      throw const FormatException('摘要模型接口地址格式有误。');
    }
    final revision = sessionSelectionRevision;
    final snapshot = List<OxChatMessage>.of(rows);
    final older = snapshot.take(plan.cut).toList();
    final versions = older.map(_summarySourceVersion).toList();
    String? invalidated;
    var committing = false;
    void checkCurrent() {
      if (_disposed ||
          !identical(_activeCompactToken, run) ||
          revision != sessionSelectionRevision ||
          activeSessionId != session.id ||
          !sessions.contains(session) ||
          session.agentId != agent.id ||
          !identical(_appProviders, providers)) {
        throw const FormatException('会话已更改，摘要未保存。');
      }
      if (invalidated != null) throw FormatException(invalidated!);
      final currentAgent = providers.activeAgentById(agent.id);
      if (currentAgent == null ||
          providers.agentUsesHarness(currentAgent) ||
          !provider.hasSameChatDestination(providers.resolveProviderForAgent(currentAgent)) ||
          activeEffectiveModel != model) {
        throw const FormatException('会话模型已更改，摘要未保存。');
      }
      if (!listEquals(snapshot, _sessionMessages[session.id]) ||
          !listEquals(versions, older.map(_summarySourceVersion).toList())) {
        throw const FormatException('会话消息已更改，请重新压缩。');
      }
    }

    void onChange() {
      if (run.cancelled || committing) return;
      try {
        checkCurrent();
        run.checkAuthorization();
      } on FormatException catch (error) {
        invalidated = error.message;
        run.cancel();
      } on Exception {
        invalidated = '无法核对摘要回调授权，请重新压缩。';
        run.cancel();
      }
    }

    _activeCompactToken = run;
    _activeCompactOwner = session.id;
    addListener(onChange);
    providers.addListener(onChange);
    grants.addListener(onChange);
    _notifySafely();
    try {
      final previous = older.where((row) => row.isLocalSummary).map((row) => row.text).join('\n\n');
      final options = provider.toRequestOptions(agent: agent, model: model);
      final body = await run.generate(
        sessionId: session.id,
        model: model,
        systemPrompt: OxChatRuntimeController.structuredCompactionSystemPrompt,
        previousSummary: previous.isEmpty ? null : previous,
        chatHistory: [
          for (final row in older)
            if (row.isModelHistory &&
                !row.isLocalSummary &&
                row._activitySource == null &&
                row.deliveryState == 'sent' &&
                !row.inputSource.isBackground &&
                row.text.trim().isNotEmpty)
              {
                'kind': row.isUser ? 'USER' : 'ASSISTANT',
                'content': row.text,
                'toolName': null,
                'metadata': const {},
              },
        ],
        stream: _streamService,
        protocol: protocol,
        endpoint: endpoint,
        headers: protocol.buildAuthHeaders(
          apiKey: provider.apiKey,
          headerName: provider.authHeaderName,
          authTypeOverride: provider.authType,
          customHeaders: provider.customHeaders,
        ),
        options: OxProviderRequestOptions(
          temperature: options.temperature,
          topP: options.topP,
          topK: options.topK,
          maxTokens: options.maxTokens,
          presencePenalty: options.presencePenalty,
          frequencyPenalty: options.frequencyPenalty,
          seed: options.seed,
          stop: options.stop,
          reasoningEffort: options.reasoningEffort,
          reasoningBudget: options.reasoningBudget,
        ),
        timeoutSec: provider.timeoutSec,
        checkCurrent: checkCurrent,
      );
      checkCurrent();
      if (run.cancelled) throw const FormatException('已取消上下文压缩。');
      run.checkAuthorization();
      committing = true;
      return _saveCompaction(session, plan, body);
    } finally {
      removeListener(onChange);
      providers.removeListener(onChange);
      grants.removeListener(onChange);
      if (identical(_activeCompactToken, run)) {
        _activeCompactToken = null;
        _activeCompactOwner = null;
        _notifySafely();
      }
    }
  }

  static (String, String, String, OxLocalCompaction?) _summarySourceVersion(
    OxChatMessage row,
  ) => (row.text, row.rawMarkdown, row.deliveryState, row._localCompaction);

  _LocalCompactionPlan _prepareCompaction(
    OxChatSessionMeta session,
    List<OxChatMessage> list,
    int keep,
  ) {
    final cut = list.length - keep;
    if (cut == 1 && list.first.isLocalSummary) {
      throw const FormatException('最近保留的消息以外只有已有摘要。');
    }
    final originals = <Map<String, dynamic>>[];
    final replaced = <String>{};
    final recent = list.skip(cut).toList();
    final ids = {for (final row in recent) row.id};
    for (final row in list.take(cut)) {
      final archive = row._localCompaction;
      if (archive != null &&
          (archive.sessionId != session.id ||
              archive.agentId != session.agentId)) {
        throw const FormatException('摘要归属已更改，请重新打开会话。');
      }
      if (archive != null) replaced.addAll([row.id, ...archive.replaced]);
      for (final original in archive?.messages ?? [row.toJson()]) {
        if (!ids.add(original['id'] as String)) {
          throw const FormatException('会话里有重复的消息标识，请核对已有摘要。');
        }
        originals.add(original);
      }
    }
    return (cut: cut, recent: recent, originals: originals, replaced: replaced);
  }

  OxLocalCompactionResult _compactRows(
    OxChatSessionMeta session,
    List<OxChatMessage> list,
    int keep,
  ) {
    final plan = _prepareCompaction(session, list, keep);
    final List<OxChatMessage> unfolded;
    try {
      unfolded = plan.originals.map(OxChatMessage.fromJson).toList();
    } catch (_) {
      return (ok: false, message: '部分原文无法读取，已保留当前会话。', removedCount: 0);
    }
    final body = _buildStructuredCompactionSummary(unfolded);
    return _saveCompaction(session, plan, body);
  }

  OxLocalCompactionResult _saveCompaction(
    OxChatSessionMeta session,
    _LocalCompactionPlan plan,
    String body,
  ) {
    final summary =
        OxChatMessage(
            id: 'compact_${DateTime.now().microsecondsSinceEpoch}',
            isUser: false,
            text: body,
            rawMarkdown: body,
          )
          .._localCompaction = OxLocalCompaction.capture(
            sessionId: session.id,
            agentId: session.agentId,
            messages: plan.originals,
            replaced: plan.replaced,
          );
    if (!_commitLocalHistory([summary, ...plan.recent])) {
      return (ok: false, message: '压缩未保存，请检查存储后重试。', removedCount: 0);
    }
    return (
      ok: true,
      message: '已收拢 ${plan.originals.length} 条历史，保留最近 ${plan.recent.length} 条原文。',
      removedCount: plan.cut,
    );
  }

  /// 用户在记忆详情中查看原消息。归档消息只接受含会话标识的引用。
  OxChatReadingSource? locateMessageForReading({
    required String agentId,
    required String sessionId,
    required String messageId,
  }) {
    if (_disposed || agentId.isEmpty || messageId.isEmpty) return null;
    OxChatReadingSource? found;
    for (final session in sessions) {
      if (session.agentId != agentId ||
          (sessionId.isNotEmpty && session.id != sessionId)) {
        continue;
      }
      for (final row in messagesOf(session.id)) {
        if (row.id == messageId) {
          if (found != null) return null;
          found = (session: session, message: row, archived: false);
        }
        final archive = row._localCompaction;
        if (archive == null ||
            archive.agentId != agentId ||
            archive.sessionId != session.id) {
          continue;
        }
        for (final original in archive.messages) {
          if (original['id'] != messageId) continue;
          if (found != null || sessionId.isEmpty) return null;
          try {
            found = (
              session: session,
              message: OxChatMessage.fromJson(original),
              archived: true,
            );
          } catch (_) {
            return null;
          }
        }
      }
    }
    if (found != null) {
      final id = found.session.id;
      if (sessions.where((s) => s.id == id).singleOrNull == null) return null;
    }
    return found;
  }

  OxChatMessage? _ownedSummary(
    String sessionId,
    String agentId,
    String summaryId,
  ) {
    if (_disposed ||
        activeSessionId != sessionId ||
        activeSession.agentId != agentId) {
      return null;
    }
    return messages
        .where((row) => row.id == summaryId && row.isLocalSummary)
        .firstOrNull;
  }

  OxChatMessage? localOriginalAt({
    required String sessionId,
    required String agentId,
    required String summaryId,
    required int index,
    bool requireActiveSession = true,
  }) {
    final summary = requireActiveSession
        ? _ownedSummary(sessionId, agentId, summaryId)
        : locateMessageForReading(
            sessionId: sessionId,
            agentId: agentId,
            messageId: summaryId,
          )?.message;
    final archive = summary?._localCompaction;
    if (archive == null ||
        archive.sessionId != sessionId ||
        archive.agentId != agentId ||
        index < 0 ||
        index >= archive.messages.length) {
      return null;
    }
    try {
      return OxChatMessage.fromJson(archive.messages[index]);
    } catch (_) {
      return null;
    }
  }

  ({bool ok, String message}) restoreLocalCompaction({
    required String sessionId,
    required String agentId,
    required String summaryId,
  }) {
    final summary = _ownedSummary(sessionId, agentId, summaryId);
    final archive = summary?._localCompaction;
    if (summary == null ||
        archive == null ||
        archive.sessionId != sessionId ||
        archive.agentId != agentId) {
      return (ok: false, message: '当前会话没有可恢复的这份原文。');
    }
    if (activeSession.usesDesktopSettings ||
        activeAgentUsesHarness ||
        _activeOperationToken != null ||
        isCompacting ||
        hasPendingApproval(sessionId)) {
      return (ok: false, message: '请在本地 API 会话空闲时恢复原文。');
    }
    final current = messages;
    final position = current.indexOf(summary);
    final visibleIds = {for (final row in current) row.id};
    if (archive.messages.any((row) => visibleIds.contains(row['id']))) {
      return (ok: false, message: '原文中的消息已经存在，请先核对会话。');
    }
    final List<OxChatMessage> restored;
    try {
      restored = archive.messages.map(OxChatMessage.fromJson).toList();
    } catch (_) {
      return (ok: false, message: '部分原文无法读取，已保留摘要。');
    }
    if (!_commitLocalHistory([
      ...current.take(position),
      ...restored,
      ...current.skip(position + 1),
    ])) {
      return (ok: false, message: '恢复未保存，请检查存储后重试。');
    }
    return (ok: true, message: '已恢复 ${restored.length} 条原文。');
  }
}
