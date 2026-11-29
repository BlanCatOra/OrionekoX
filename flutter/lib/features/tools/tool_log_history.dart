part of 'tool_execution_chain_page.dart';

typedef _ToolLogView = ({
  String session,
  String agent,
  int revision,
  String query,
  int count,
  double offset,
});

typedef _ToolLogMatch = ({bool found, String? args, String? output});

_ToolLogMatch _matchLog(OxToolCallTrace trace, RegExp pattern) {
  final args = pattern.firstMatch(trace.argsSummary);
  final output = pattern.firstMatch(trace.visibleOutput);
  final found =
      args != null ||
      output != null ||
      pattern.hasMatch(trace.toolName) ||
      pattern.hasMatch(OxToolPresentation.forTrace(trace).title);
  return (
    found: found,
    args: args == null ? null : OxSearchText.snippet(trace.argsSummary, args),
    output: output == null
        ? null
        : OxSearchText.snippet(trace.visibleOutput, output),
  );
}

extension on OxToolCallTrace {
  String get visibleOutput =>
      resolvedOutcome == OxToolCallOutcome.pending ? '' : outputSummary;
}

int _traceIndex(
  List<OxToolCallTrace> records,
  OxToolCallTrace opened,
  int index,
) {
  if (identical(records.elementAtOrNull(index), opened)) return index;
  final original = records.indexOf(opened);
  if (original >= 0) return original;
  final key = opened.id.isEmpty ? opened.callId : opened.id;
  if (key.isEmpty) return -1;
  bool matches(OxToolCallTrace trace) =>
      (opened.id.isEmpty ? trace.callId : trace.id) == key;
  final at = records.indexWhere(matches);
  return at >= 0 && records.indexWhere(matches, at + 1) < 0 ? at : -1;
}

/// 从当前会话的记录列表定位到某条回复里的单次调用。
class OxToolLogTarget {
  OxToolLogTarget(
    OxChatRuntimeController runtime,
    this.message,
    this.trace,
    this.index,
    this.query,
  ) : _runtime = runtime,
      session = runtime.activeSessionId,
      agent = runtime.activeSession.agentId,
      revision = runtime.sessionSelectionRevision;
  final OxChatRuntimeController _runtime;
  final String session, agent, message, query;
  final int index, revision;
  final OxToolCallTrace trace;

  OxChatMessage? findMessage(OxChatRuntimeController runtime) {
    if (!identical(runtime, _runtime) ||
        runtime.activeSessionId != session ||
        runtime.activeSession.agentId != agent ||
        runtime.sessionSelectionRevision != revision) {
      return null;
    }
    return runtime.messages
        .where((m) => !m.isUser && m.id == message)
        .firstOrNull;
  }
}

class MessageToolLogsPage extends StatefulWidget {
  const MessageToolLogsPage({
    super.key,
    required this.providers,
    required this.runtime,
    required this.agentId,
    required this.sessionId,
    required this.messageId,
    this.focusCall,
    this.onOpenMemory,
  });

  final OxAppProviders providers;
  final OxChatRuntimeController runtime;
  final String agentId, sessionId, messageId;
  final OxToolLogTarget? focusCall;
  final void Function(OxMemoryRecord, OxToolLogTarget)? onOpenMemory;

  @override
  State<MessageToolLogsPage> createState() => _MessageToolLogsPageState();
}

class _MessageToolLogsPageState extends State<MessageToolLogsPage> {
  bool _showAll = false;

  OxChatMessage? _reply() {
    final runtime = widget.runtime;
    if (widget.focusCall case final target?) return target.findMessage(runtime);
    final matches = runtime.sessions.any(
      (s) => s.id == widget.sessionId && s.agentId == widget.agentId,
    );
    if (!matches) return null;
    return runtime
        .messagesOf(widget.sessionId)
        .where((m) => m.id == widget.messageId && !m.isUser)
        .firstOrNull;
  }

  void _read(OxToolCallTrace opened, int index, bool result) {
    final runtime = widget.runtime;
    final revision = runtime.sessionSelectionRevision;
    final query = widget.focusCall?.query ?? '';
    final pattern = query.isEmpty ? null : OxSearchText.literal(query);
    final title = result ? '调用结果' : '调用输入';
    OxSheet.show<void>(
      context,
      title: title,
      bodyHandlesScroll: true,
      child: ListenableBuilder(
        listenable: runtime,
        builder: (context, _) {
          final reply = mounted && revision == runtime.sessionSelectionRevision
              ? _reply()
              : null;
          final traces = reply?.toolChain;
          final at = traces == null ? -1 : _traceIndex(traces, opened, index);
          if (at < 0) return const Text('这次调用已不可用');
          final live = traces![at];
          final text = result ? live.visibleOutput : live.argsSummary;
          if (text.isEmpty) return Text(result ? '当前没有可查看的结果' : '当前没有可查看的输入');
          return OxToolPayloadReader(
            label: title,
            rawContent: text,
            initialOffset: pattern?.firstMatch(text)?.start ?? 0,
          );
        },
      ),
    );
  }

  void _hooks(OxToolCallTrace opened, int index) {
    final runtime = widget.runtime;
    final revision = runtime.sessionSelectionRevision;
    OxSheet.show<void>(
      context,
      title: '工具调用回执',
      child: ListenableBuilder(
        listenable: runtime,
        builder: (context, _) {
          final traces = mounted && revision == runtime.sessionSelectionRevision
              ? _reply()?.toolChain
              : null;
          final at = traces == null ? -1 : _traceIndex(traces, opened, index);
          if (at < 0 || traces![at].callId != opened.callId) {
            return const Text('这次调用已不可用');
          }
          final receipts = traces[at].operitHooks;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (index, receipt) in receipts.indexed)
                OxListTile(
                  title: '${receipt.stage.label} · ${receipt.state.label}',
                  subtitle: '${receipt.packageId} · ${receipt.hookId}',
                  showDivider: index < receipts.length - 1,
                ),
            ],
          );
        },
      ),
    );
  }

  bool _ownsSources(OxToolCallTrace trace) {
    final runtime = widget.runtime;
    return (trace.toolName == 'memory_search' || trace.toolName == 'memory_add') &&
        trace.resolvedOutcome == OxToolCallOutcome.success &&
        trace.mcpLabel.isEmpty &&
        trace.memorySources?.agent == widget.agentId &&
        widget.providers.currentAgentId == widget.agentId &&
        widget.providers.activeAgentById(widget.agentId) != null &&
        runtime.activeSessionId == widget.sessionId &&
        runtime.activeSession.agentId == widget.agentId;
  }

  Future<void> _sources(OxToolCallTrace opened, int index) async {
    final runtime = widget.runtime;
    final providers = widget.providers;
    final sources = opened.memorySources!;
    final write = opened.toolName == 'memory_add';
    final unverified = write ? '保存时版本无法核对' : '调用时版本无法核对';
    final revision = runtime.sessionSelectionRevision;
    bool current() {
      if (!mounted ||
          revision != runtime.sessionSelectionRevision ||
          !_ownsSources(opened)) {
        return false;
      }
      final traces = _reply()?.toolChain;
      if (traces == null) return false;
      final at = _traceIndex(traces, opened, index);
      return at >= 0 &&
          identical(traces[at].memorySources, sources) &&
          _ownsSources(traces[at]);
    }

    List<OxMemoryRecord>? readRecords() {
      try {
        return providers.memoryStore.readCurrentRecords(sources.agent);
      } on OxMemoryStorageException {
        return null;
      }
    }

    ({OxMemoryRecord? record, OxMemoryVersion? version}) locate(
      OxMemoryToolRef ref,
      List<OxMemoryRecord> saved,
    ) {
      final direct = saved
          .where((row) => row.id == ref.id && row.layer.key == ref.layer)
          .singleOrNull;
      final summary = direct == null && ref.layer == 'L1'
          ? providers.memorySessionSummary(sources.agent, ref.id)
          : null;
      final match = sources.versionOf(ref)?.locateHistorical(
        sources.agent,
        summary == null ? saved : [summary],
      );
      return (record: match?.record ?? direct ?? summary, version: match?.version);
    }

    Widget sourceTile(
      BuildContext sheet,
      OxMemoryToolRef ref,
      List<OxMemoryRecord> saved,
    ) {
      final (:record, :version) = locate(ref, saved);
      final source = sources.versionOf(ref);
      final body = source == null ? record?.content : version?.content;
      final title = body != null
          ? body.trim().characters.take(48).join()
          : record == null
          ? '这条记忆已不在原层级'
          : unverified;
      final detail = source == null
          ? '调用时版本未记录'
          : version != null && record!.layer.key != ref.layer
          ? '第 ${source.version} 版 · 已移至 ${record.layer.key}'
          : version != null && version.number == record?.version
          ? '第 ${source.version} 版 · 查看当前记忆'
          : '第 ${source.version} 版 · ${write ? '保存时版本' : '调用时版本'}';
      return OxListTile(
        title: title,
        subtitle: '${ref.layer} · $detail',
        showChevron: body != null,
        onTap: body == null ? null : () => Navigator.of(sheet).pop(ref),
      );
    }

    final ref = await OxSheet.show<OxMemoryToolRef>(
      context,
      title: write ? '记忆保存回执' : '记忆来源',
      child: ListenableBuilder(
        listenable: Listenable.merge([runtime, providers]),
        builder: (context, _) {
          if (!current()) return const Text('这次调用已不可用');
          final saved = readRecords();
          if (saved == null) return const Text('无法读取记忆库');
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final ref in sources.records) sourceTile(context, ref, saved),
            ],
          );
        },
      ),
    );
    if (ref == null || !mounted || !current()) return;
    final saved = readRecords();
    if (saved == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('无法读取记忆库')));
      return;
    }
    final (:record, :version) = locate(ref, saved);
    if (record == null) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('这条记忆已不在原层级')));
      }
      return;
    }
    final source = sources.versionOf(ref);
    if (source != null) {
      if (version == null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(unverified)));
        return;
      }
      if (version.number != record.version || record.layer != source.layer) {
        await MemoryDiffPage.showRecord(
          context,
          providers,
          record,
          runtime: runtime,
          active: current,
          toolSource: source,
          savedByTool: write,
        );
        return;
      }
    }
    final open = widget.onOpenMemory;
    if (open != null) {
      open(
        record,
        OxToolLogTarget(
          runtime,
          widget.messageId,
          opened,
          index,
          widget.focusCall?.query ?? '',
        ),
      );
    } else if (mounted) {
      await Navigator.of(context).push(
        OxPageRoute<void>(
          builder: (_) => MemorySourcePage(
            providers: providers,
            runtime: runtime,
            agentId: record.agentId,
            layer: record.layer.key,
            memoryId: record.id,
          ),
        ),
      );
    }
  }

  Widget _card(OxToolCallTrace trace, int index, int count, RegExp? pattern) =>
      _ToolLogCard(
        log: trace,
        detailed: true,
        pattern: pattern,
        step: count > 1 ? index + 1 : null,
        onRead: (result) => _read(trace, index, result),
        onSources: _ownsSources(trace) ? () => _sources(trace, index) : null,
        onHooks: trace.operitHooks.isEmpty ? null : () => _hooks(trace, index),
      );

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final runtime = widget.runtime;
    return ListenableBuilder(
      listenable: Listenable.merge([runtime, widget.providers]),
      builder: (context, _) {
        final reply = _reply();
        final target = widget.focusCall;
        final session = runtime.sessions
            .where(
              (s) => s.id == widget.sessionId && s.agentId == widget.agentId,
            )
            .firstOrNull;
        final question = reply == null || reply.turnId.isEmpty
            ? null
            : runtime
                  .messagesOf(widget.sessionId)
                  .where((m) => m.isUser && m.id == reply.turnId)
                  .firstOrNull;
        final excerpt = (question?.text ?? reply?.text ?? '').trim();
        final owner =
            widget.providers.activeAgentById(widget.agentId)?.name ??
            widget.agentId;
        final chain = reply?.toolChain ?? const <OxToolCallTrace>[];
        final selected = target == null
            ? -1
            : _traceIndex(chain, target.trace, target.index);
        final query = target?.query ?? '';
        final pattern = query.isEmpty ? null : OxSearchText.literal(query);
        return OxPageScaffold(
          title: '工具调用记录',
          subtitle: reply == null || session == null
              ? null
              : '$owner · ${session.title}',
          showSubtitle: true,
          children: [
            if (reply == null)
              Text('找不到原消息', style: t.typography.bodyMuted)
            else if (target != null && selected < 0)
              Text('找不到这次调用', style: t.typography.bodyMuted)
            else ...[
              if (excerpt.isNotEmpty) ...[
                Text(
                  excerpt,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: t.typography.sectionTitle,
                ),
                SizedBox(height: t.spacing.md),
              ],
              if (chain.isEmpty)
                Text('这条消息暂无工具调用记录', style: t.typography.bodyMuted),
              for (final i
                  in (target == null || _showAll
                      ? Iterable<int>.generate(chain.length)
                      : [selected])) ...[
                _card(chain[i], i, chain.length, pattern),
                SizedBox(height: t.spacing.sm),
              ],
              if (target != null && chain.length > 1)
                OxButton(
                  label: _showAll ? '返回所选调用' : '查看本轮全部调用',
                  tone: OxButtonTone.secondary,
                  onPressed: () => setState(() => _showAll = !_showAll),
                ),
            ],
          ],
        );
      },
    );
  }
}
