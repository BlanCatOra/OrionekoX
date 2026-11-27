part of 'chat_runtime_state.dart';

typedef OxDesktopTarget = ({
  String owner,
  String agent,
  String binding,
  String native,
  String endpoint,
  String harness,
});

String _desktopKey(OxDesktopTarget target) => OxHarnessDigest.sha256Hex(
  jsonEncode([target.owner, target.agent, target.binding, target.native]),
);

String _desktopHistoryBridge(OxChatMessage row, String owner, String binding) {
  final source = row._desktopSource;
  return source != null &&
          source.owner == owner &&
          source.binding == binding &&
          row._activitySource == null
      ? source.bridge
      : '';
}

class OxDesktopHandoff {
  const OxDesktopHandoff._(this.target, this.page);
  final OxDesktopTarget target;
  final OxHarnessContinuationPage page;

  String get command => terminalCommand();

  String terminalCommand({bool live = false}) {
    if (target.endpoint == oxDesktopHarnessEndpoint) return '';
    final endpoint = Uri.parse(target.endpoint)
        .toString()
        .replaceAll("'", '%27');
    final sync = live && page.supportsLiveView ? ' --live-sync' : (page.supportsSync ? ' --sync' : '');
    return "python3 tools/ox-harness-bridge.py --chat '$endpoint' --resume ${page.bridge}$sync";
  }
}

extension OxChatDesktopContinuation on OxChatRuntimeController {
  OxDesktopTarget? get autoReceiveDesktopTarget {
    if (!desktopAutoReceiveConfigured) return null;
    final target = localDesktopTarget ?? desktopTarget;
    return target != null && desktopSyncEnabled(target) ? target : null;
  }

  OxDesktopTarget? get desktopTarget {
    final pv = _appProviders;
    if (_disposed || pv == null || sessions.isEmpty) return null;
    final session = activeSession;
    if (pv.currentAgentId != session.agentId) return null;
    if (session.usesDesktopSettings) {
      if (session._terminalLink?.nativeAdopted == true) return null;
      return _terminalTarget(session);
    }
    final agent = pv.activeAgentById(session.agentId);
    if (agent == null ||
        !pv.agentUsesHarness(agent) ||
        agent.harness == 'fake') {
      return null;
    }
    final config = pv.resolveHarnessConfig(agent);
    final origin = OxAppProviders.harnessEndpointOrigin(config.endpoint);
    if (config.usesManagedHost || origin == null) return null;
    return _completedDesktopTarget(session, config, origin);
  }

  /// 本机项目中的原 GUI 对话。远程与接入的终端对话使用各自入口。
  OxDesktopTarget? get localDesktopTarget {
    final pv = _appProviders;
    if (_disposed || pv == null || sessions.isEmpty) return null;
    final session = activeSession;
    if (pv.currentAgentId != session.agentId || session.usesDesktopSettings) {
      return null;
    }
    final config = _terminalConfig(session.agentId, allowDesktop: true);
    if (config == null || !config.usesDesktop) return null;
    return _completedDesktopTarget(session, config, '');
  }

  OxDesktopTarget? _completedDesktopTarget(
    OxChatSessionMeta session,
    OxHarnessConnectionConfig config,
    String origin,
  ) {
    final reply = messagesOf(session.id).reversed
        .where(
          (m) =>
              !m.isUser &&
              m._activitySource == null &&
              !m.fromTranscript &&
              m.deliveryState == 'sent' &&
              m.backend == config.harness &&
              m.nativeSession.isNotEmpty &&
              m.turnId.isNotEmpty &&
              m.remoteOrigin == origin,
        )
        .firstOrNull;
    if (reply == null) return null;
    return (
      owner: session.id,
      agent: session.agentId,
      binding: config.memoryBinding,
      native: reply.nativeSession,
      endpoint: config.usesDesktop
          ? oxDesktopHarnessEndpoint
          : config.normalizedEndpoint,
      harness: config.harness,
    );
  }

  OxHarnessConnectionConfig _desktopConfig(
    OxDesktopTarget target, {
    bool allowLocal = false,
  }) {
    final current = allowLocal && target.endpoint == oxDesktopHarnessEndpoint
        ? localDesktopTarget
        : desktopTarget;
    if (current != target) throw OxHarnessException('当前对话或主机连接已切换。');
    final pv = _appProviders!;
    return pv.resolveHarnessConfig(pv.activeAgentById(target.agent)!);
  }

  Future<OxGuiShare?> shareLocalDesktopConversation(
    OxDesktopTarget target, {
    required String? title,
    required OxHarnessCall call,
    bool includeRecent = false,
  }) {
    if (target.endpoint != oxDesktopHarnessEndpoint) {
      throw const OxHarnessException('请选择本机项目中的对话。');
    }
    return _harnessService.shareGuiConversation(
      _desktopConfig(target, allowLocal: true),
      target.owner,
      expectedNative: target.native,
      title: title,
      call: call,
      recentMessages: title != null && includeRecent
          ? _recentDesktopMessages(target)
          : const [],
    );
  }

  List<OxGuiRecentMessage> _recentDesktopMessages(OxDesktopTarget target) {
    bool eligible(OxChatMessage row) =>
        row.deliveryState == 'sent' &&
        row._activitySource == null &&
        !row.fromTranscript &&
        row.isModelHistory &&
        !row.isLocalSummary &&
        !row.inputSource.isBackground;

    final rows = messagesOf(target.owner);
    final questions = {
      for (final row in rows)
        if (row.isUser && eligible(row) && row._suppliedAttachmentCaption != false)
          row.id: row,
    };
    final seen = <String>{};
    final time = DateTime.now().millisecondsSinceEpoch;
    var recent = <OxGuiRecentMessage>[];
    for (final row in rows.reversed) {
      if (row.isUser ||
          !eligible(row) ||
          row.backend != target.harness ||
          row.nativeSession != target.native ||
          row.remoteOrigin.isNotEmpty ||
          row.awaitingSegmentCommit ||
          (row.replySegments.isNotEmpty && row.replySegments.last.availableAt > time)) {
        continue;
      }
      final question = questions[row.turnId];
      if (question == null || !seen.add(question.id)) continue;
      final userText = question.visibleTextAt(time);
      final replyText = row.visibleTextAt(time);
      if (userText.length + replyText.length > oxGuiRecentMessageBytes ||
          userText.trim().isEmpty ||
          replyText.trim().isEmpty) {
        continue;
      }
      final candidate = <OxGuiRecentMessage>[
        (role: 'user', text: userText),
        (role: 'assistant', text: replyText),
        ...recent,
      ];
      if (oxGuiRecentWireBytes(candidate) > oxGuiRecentMessageBytes) continue;
      recent = candidate;
      if (recent.length >= oxGuiRecentMessageLimit) break;
    }
    return recent;
  }

  Future<OxGuiShareStatus?> readLocalGuiShareStatus(
    OxDesktopTarget target, {required OxHarnessCall call}
  ) async {
    if (localDesktopTarget != target) {
      throw const OxHarnessException('当前对话或项目已切换。');
    }
    final config = _desktopConfig(target, allowLocal: true);
    final status = await _harnessService.readGuiShareStatus(
      config, target.owner, expectedNative: target.native, call: call,
    );
    call.throwIfCancelled();
    _desktopConfig(target, allowLocal: true);
    return status;
  }

  Future<OxDesktopHandoff> readDesktopContinuation(
    OxDesktopTarget target, {
    OxHarnessCall? call,
  }) async {
    final page = await _harnessService.readContinuations(
      _desktopConfig(target, allowLocal: true),
      target.owner,
      expectedNative: target.native,
      call: call,
    );
    call?.throwIfCancelled();
    _desktopConfig(target, allowLocal: true);
    if (!RegExp(r'^oxs_[0-9a-f]{16}$').hasMatch(page.bridge) ||
        page.nativeSession != target.native) {
      throw OxHarnessException('主机会话标识已变更。');
    }
    return OxDesktopHandoff._(target, page);
  }

  Future<void> readLocalHandoffReply(
    OxDesktopHandoff handoff, {
    required int after,
    required OxHarnessCall call,
    required void Function() onConnected,
    required void Function(OxWatchEvent) onEvent,
  }) async {
    final target = handoff.target;
    if (localDesktopTarget != target || !desktopSyncMatches(handoff)) {
      throw const OxWatchException('当前对话或项目已切换。');
    }
    await _harnessService.readLocalHandoffReply(
      _desktopConfig(target, allowLocal: true), target.owner, handoff.page,
      after: after, call: call, onConnected: onConnected, onEvent: onEvent,
    );
  }

  bool get desktopAutoReceiveConfigured =>
      !_disposed &&
      sessions.isNotEmpty &&
      activeSession._desktopSync.isNotEmpty;

  bool desktopSyncEnabled(OxDesktopTarget target) =>
      (target.endpoint == oxDesktopHarnessEndpoint ? localDesktopTarget : desktopTarget) == target &&
      activeSession._desktopSync.startsWith('${_desktopKey(target)}/');

  bool desktopSyncMatches(OxDesktopHandoff handoff) =>
      desktopSyncEnabled(handoff.target) &&
      activeSession._desktopSync ==
          '${_desktopKey(handoff.target)}/${handoff.page.bridge}';

  void setDesktopSync(OxDesktopTarget target, {OxDesktopHandoff? enable}) {
    _desktopConfig(target, allowLocal: true);
    if (enable != null &&
        (enable.target != target || !enable.page.supportsSync)) {
      throw OxHarnessException('当前主机无法接收接续记录。');
    }
    final session = activeSession;
    final previous = session._desktopSync;
    session._desktopSync = enable == null
        ? ''
        : '${_desktopKey(target)}/${enable.page.bridge}';
    if (!_persistSafely()) {
      session._desktopSync = previous;
      throw OxHarnessException('无法保存此对话的同步设置。');
    }
    _notifySafely();
  }

  Future<int> importDesktopContinuation(
    OxDesktopHandoff handoff, {
    bool acceptGap = false,
    bool automatic = false,
  }) async {
    final target = handoff.target;
    final config = _desktopConfig(target, allowLocal: true);
    final page = handoff.page;
    final key = '${_desktopKey(target)}/${page.bridge}';
    final session = activeSession;
    if (automatic && session._desktopSync != key) return 0;
    if (!page.supportsSync || page.nextAfter <= page.after) return 0;
    if (page.hasGap && !acceptGap) {
      throw OxHarnessException('主机已清理部分旧轮次，请确认接收剩余记录。');
    }
    if (_activeOperationToken != null || isCompacting || _desktopSaving) {
      throw OxHarnessException('请在当前操作结束后同步。');
    }
    _desktopSaving = true;
    try {
      return await _writeDesktopPage(
        target,
        config,
        page,
        session,
        automatic: automatic,
      );
    } finally {
      _desktopSaving = false;
      _notifySafely();
    }
  }

  Future<String?> _desktopContinuationProject(
    OxHarnessConnectionConfig config,
    OxHarnessContinuationPage page,
  ) async {
    final reported = page.localProjectDirectory;
    if (reported == null || reported.isEmpty) return null;
    try {
      final project = await _appProviders?.desktopHarnessHost?.projectDirectory(
        config.cwd,
      );
      return project == reported ? project : null;
    } on FileSystemException {
      return null;
    } on OxHarnessException {
      return null;
    }
  }

  Future<String> _desktopContinuationAttachmentPath(
    String project,
    String relative,
    OxHarnessContinuationAttachment attachment,
  ) async {
    final file = File.fromUri(Directory(project).uri.resolve(relative));
    try {
      if (await file.resolveSymbolicLinks() != file.path) return '';
      final digest = await readAttachmentDigest(
        path: file.path,
        expectedBytes: attachment.bytes,
        checkSize: (size) {
          if (size > OxFilePickerService.maxAttachmentBytes) {
            throw const FormatException('本机附件超过 16 MiB。');
          }
        },
      );
      if (digest == attachment.sha256 &&
          await file.resolveSymbolicLinks() == file.path) {
        return file.path;
      }
    } on FileSystemException {
      return '';
    } on FormatException {
      return '';
    }
    return '';
  }

  Future<int> _writeDesktopPage(
    OxDesktopTarget target,
    OxHarnessConnectionConfig config,
    OxHarnessContinuationPage page,
    OxChatSessionMeta session, {
    bool automatic = false,
  }) async {
    final key = '${_desktopKey(target)}/${page.bridge}';
    final list = _sessionMessages[target.owner]!;
    final previousKey = session._desktopReceipt;
    final previousSeq = session._desktopThrough;
    final seenThrough = previousKey == key ? previousSeq : 0;
    if (seenThrough > page.nextAfter) return 0;
    final selectionRevision = _sessionSelectionRevision;
    final ids = {for (final row in list) row.id};
    final added = <OxChatMessage>[];
    final digests = <String, String>{};
    final fromPhone = config.usesDesktop;
    final project =
        fromPhone &&
            page.turns.any(
              (turn) =>
                  turn.seq > seenThrough &&
                  turn.status == 'completed' &&
                  turn.attachment?.localFile != null,
            )
        ? await _desktopContinuationProject(config, page)
        : null;
    final origin = fromPhone
        ? ''
        : OxAppProviders.harnessEndpointOrigin(target.endpoint)!;
    int count = 0;
    for (final turn in page.turns) {
      if (turn.status != 'completed' || turn.seq > page.nextAfter) continue;
      final prefix =
          'desktop_${OxHarnessDigest.sha256Hex(jsonEncode([key, turn.turnId]))}';
      var addedTurn = false;
      for (final user in [true, false]) {
        final text = user ? turn.userText : turn.assistantText;
        if (text.trim().isEmpty) continue;
        final role = user ? 'user' : 'assistant';
        final id = '${prefix}_$role';
        final digest = OxHarnessHistoryRow(
          id: id,
          role: role,
          content: text,
        ).digest;
        digests[id] = digest;
        if (ids.contains(id) || turn.seq <= seenThrough) continue;
        final attachment = user && fromPhone ? turn.attachment : null;
        final relative = attachment?.localFile;
        final path = project != null && relative != null
            ? await _desktopContinuationAttachmentPath(
                project,
                relative,
                attachment!,
              )
            : '';
        final at = user ? turn.createdAtMs : turn.finishedAtMs!;
        final date = DateTime.fromMillisecondsSinceEpoch(at);
        final label =
            '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
        final message =
            OxChatMessage(
                id: id,
                isUser: user,
                text: text,
                rawMarkdown: text,
                createdAtMs: at,
                timestampLabel: label,
                turnId: '${prefix}_user',
                backend: target.harness,
                nativeSession: target.native,
                remoteOrigin: origin,
                fromTranscript: true,
                attachments: [
                  if (attachment != null)
                    OxChatAttachment.local(
                      id: attachment.id,
                      name: attachment.name,
                      path: path,
                      bytes: attachment.bytes,
                      kind: attachment.kind == 'image'
                          ? OxAttachmentKind.image
                          : OxAttachmentKind.file,
                      mime: attachment.mime,
                      sha256: attachment.sha256,
                    ),
                ],
                transcriptAuthor: fromPhone ? '手机续聊' : (user ? '电脑终端' : null),
              )
              .._desktopSource = (
                owner: target.owner,
                binding: target.binding,
                bridge: page.bridge,
                digest: digest,
              );
        added.add(message);
        ids.add(id);
        addedTurn = true;
      }
      if (addedTurn) count++;
    }
    if (fromPhone) {
      _desktopConfig(target, allowLocal: true);
      if (_sessionSelectionRevision != selectionRevision ||
          !identical(_sessionMessages[target.owner], list)) {
        throw OxHarnessException('当前对话或主机连接已切换。');
      }
      if (automatic && session._desktopSync != key) return 0;
    }
    for (final row in added) {
      final later = list.indexWhere(
        (old) => old.createdAtMs ~/ 1000 > row.createdAtMs ~/ 1000,
      );
      list.insert(later < 0 ? list.length : later, row);
    }
    session._desktopReceipt = key;
    session._desktopThrough = page.nextAfter > seenThrough
        ? page.nextAfter
        : seenThrough;
    if (!_persistSafely()) {
      list.removeWhere(added.toSet().contains);
      session._desktopReceipt = previousKey;
      session._desktopThrough = previousSeq;
      throw OxHarnessException('无法保存${fromPhone ? '手机' : '电脑'}消息，请重试。');
    }
    await _harnessService.acknowledgeContinuations(
      config,
      target.owner,
      page: page,
      rows: digests,
    );
    return count;
  }
}
