part of 'workflow_runtime.dart';

class _WorkflowPublications {
  _WorkflowPublications(this.runtime);

  final OxWorkflowRuntime runtime;
  OxWorkspaceStore? _workspace;
  final _observed = <String>{};
  Timer? _retry;
  String? error;

  void attach() {
    final app = runtime.chat.appProviders;
    if (app?.persistence == null) return;
    _workspace = app!.workspaceStore;
    _workspace!.addListener(collect);
    collect();
  }

  void close() {
    _workspace?.removeListener(collect);
    _workspace = null;
    _retry?.cancel();
  }

  Iterable<OxWorkflowPublicationEvent> get existing =>
      (_workspace?.files ?? const <OxWorkspaceFile>[]).map(_event).nonNulls;

  static OxWorkflowPublicationEvent? _event(OxWorkspaceFile file) {
    final stamp = file.publication;
    final source = file.artifactSource;
    if (!file.isArtifact ||
        !file.status.usable ||
        stamp == null ||
        source == null ||
        stamp.publishedAtMs <= 0) {
      return null;
    }
    final name = OxWorkspaceDocuments.basename(file.path);
    if (name == null) return null;
    return OxWorkflowPublicationEvent(
      id: stamp.id,
      publishedAtMs: stamp.publishedAtMs,
      versionDigest: stamp.versionDigest,
      name: String.fromCharCodes(name.runes.take(255)),
      agent: source.agentId,
      session: source.sessionId,
      messageId: source.messageId,
    );
  }

  Map<String, dynamic> readState() =>
      runtime.chat.appProviders?.persistence?.loadSync() ?? const {};

  Iterable<OxWorkspaceFile> _savedFiles(Map<String, dynamic> state) {
    final workspace = state['workspaceStore'];
    if (workspace is Map && workspace['files'] is List) {
      return (workspace['files'] as List).whereType<Map<String, dynamic>>().map(
        OxWorkspaceFile.fromJson,
      );
    }
    return const [];
  }

  void collect() {
    if (_workspace == null || runtime._closed) return;
    final previousError = error;
    var changed = false;
    try {
      final targets = runtime.store.publicationTargets();
      if (targets.isNotEmpty) {
        final live = {
          for (final event in existing)
            if (!_observed.contains(event.id) &&
                targets.contains((agent: event.agent, session: event.session)))
              event.id: event,
        };
        if (live.isNotEmpty) {
          final committed = _savedFiles(readState())
              .map(_event)
              .nonNulls
              .where((event) => _same(event, live[event.id]))
              .toList();
          if (committed.isNotEmpty) {
            changed = runtime.store.collectPublications(committed);
            _observed.addAll(committed.map((event) => event.id));
          }
        }
      }
      _retry?.cancel();
      _retry = null;
      error = null;
    } catch (failure) {
      error = '无法读取作品发布事件：$failure';
      _retry ??= Timer(const Duration(seconds: 1), () {
        _retry = null;
        collect();
      });
    }
    if (changed || runtime._waiting) runtime._wake();
    if (changed || error != previousError) runtime._scheduleChanged();
  }

  bool _same(OxWorkflowPublicationEvent? a, OxWorkflowPublicationEvent? b) =>
      a != null &&
      b != null &&
      a.id == b.id &&
      a.publishedAtMs == b.publishedAtMs &&
      a.versionDigest == b.versionDigest &&
      a.agent == b.agent &&
      a.session == b.session &&
      a.messageId == b.messageId;

  OxChatMessage? _source(OxWorkflowPublicationEvent event) => runtime.chat
      .messagesOf(event.session)
      .where((row) => !row.isUser && row.id == event.messageId)
      .firstOrNull;

  bool waitingForSource(OxWorkflowRun run) {
    final event = run.publication;
    if (event == null) return false;
    final source = _source(event);
    return source?.deliveryState == 'streaming' ||
        source?.approvalStatus == OxApprovalStatus.pending;
  }

  // 作品、来源回复及目标归属都按当前会话和已保存状态核对。
  String? rejection(OxWorkflowRun run, Map<String, dynamic> Function() state) {
    final event = run.publication!;
    final chat = runtime.chat;
    if (chat.appProviders?.activeAgentById(event.agent) == null ||
        !chat.sessions.any(
          (s) => s.id == event.session && s.agentId == event.agent,
        )) {
      return '作品所属 Agent 或会话已不可用。';
    }
    final source = _source(event);
    if (source == null ||
        source.fromTranscript ||
        source.turnId.isEmpty ||
        source.deliveryState != 'sent' ||
        source.approvalStatus == OxApprovalStatus.timeout) {
      return '作品来源回复未完成。';
    }
    final disk = state();
    final rows = _savedChat(disk, event.agent, event.session);
    final sent = _savedReply(rows, event.messageId, source.turnId);
    if (sent == null) return '未找到作品来源回复的已发送回执。';
    final traces = sent['toolChain'];
    if (traces is! List ||
        !traces.whereType<Map<String, dynamic>>().any(
          (trace) =>
              OxToolCallTrace.fromJson(trace).workspaceArtifact?.id == event.id,
        )) {
      return '未找到对应的作品发布工具回执。';
    }
    final question = rows
        .where((row) => row['isUser'] == true && row['id'] == source.turnId)
        .firstOrNull;
    if (question == null) return '未找到作品来源轮次。';
    if (source.inputSource.isBackground ||
        _automaticTurn.hasMatch(source.turnId) ||
        OxChatInputSource.values.any(
          (type) => type.isBackground && type.name == question['inputSource'],
        )) {
      return '作品来源为自动轮次。';
    }
    for (final files in [
      _workspace?.files ?? const <OxWorkspaceFile>[],
      _savedFiles(disk),
    ]) {
      final matches = files
          .where((f) => f.publication?.id == event.id)
          .take(2)
          .toList();
      if (matches.length != 1 || !_same(_event(matches.single), event)) {
        return '作品已移除或不可用。';
      }
      final file = matches.single;
      if (file.utf8Bom ||
          OxHarnessDigest.sha256Hex(file.content) != event.versionDigest) {
        return '作品正文已更新。';
      }
    }
    return null;
  }

  static final _automaticTurn = RegExp(r'^wf_[0-9a-f]{32}_user$');

  Iterable<Map> _savedChat(
    Map<String, dynamic> state,
    String agent,
    String session,
  ) {
    final sessions = state['chatSessions'];
    final all = state['chatMessages'];
    if (sessions is! List ||
        all is! Map ||
        !sessions.whereType<Map>().any(
          (row) => row['id'] == session && (row['agentId'] ?? 'ox') == agent,
        )) {
      return const [];
    }
    final messages = all[session];
    return messages is List ? messages.whereType<Map>() : const [];
  }

  Map? _savedReply(Iterable<Map> rows, String id, String turn) => rows
      .where(
        (row) =>
            row['isUser'] == false &&
            row['id'] == id &&
            (row['turnId'] ?? '') == turn &&
            row['fromTranscript'] != true &&
            row['deliveryState'] == 'sent' &&
            row['approvalStatus'] != OxApprovalStatus.pending.name &&
            row['approvalStatus'] != OxApprovalStatus.timeout.name,
      )
      .firstOrNull;

  bool hasSentReceipt(OxWorkflowRun run, OxChatMessage reply) {
    final rows = _savedChat(readState(), run.agent, run.session!);
    final saved = _savedReply(rows, run.replyId, run.questionId);
    return saved != null &&
        saved['text'] == reply.text &&
        (saved['rawMarkdown'] ?? '') == reply.rawMarkdown &&
        rows.any(
          (row) =>
              row['isUser'] == true &&
              row['id'] == run.questionId &&
              row['inputSource'] == OxChatInputSource.workflow.name &&
              row['text'] == run.message,
        );
  }
}
