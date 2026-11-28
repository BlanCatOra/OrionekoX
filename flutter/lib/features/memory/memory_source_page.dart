import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/context_governance/context_compaction_originals.dart';
import 'package:ox_glass/ox_glass.dart';

import 'memory_labels.dart';
import 'memory_passage.dart';
import 'memory_dreaming_revision_sheet.dart';

/// 记忆来源追溯。
///
/// 展示指定记忆的记录内容、所属层、来源会话与更新时间。
/// 未传 providers 或找不到该 id 时显示空态，不编造来源。
class MemorySourcePage extends StatefulWidget {
  const MemorySourcePage({
    super.key,
    this.providers,
    this.runtime,
    this.memoryId,
    this.agentId,
    this.libraryAgentId,
    this.layer,
    this.query = '',
    this.onOpenMessage,
    this.onOpenVersions,
  });

  final OxChatRuntimeController? runtime;
  final String? agentId;
  final String? libraryAgentId;
  final String? layer;
  final String query;
  final void Function(String agent, String session, String message)? onOpenMessage;
  final ValueChanged<OxMemoryRecord>? onOpenVersions;

  /// 共享状态；传入后按 id 查真实记忆。
  final OxAppProviders? providers;

  /// 要追溯的记忆 id；为空时取当前 Agent 的第一条。
  final String? memoryId;

  @override
  State<MemorySourcePage> createState() => _MemorySourcePageState();
}

class _MemorySourcePageState extends State<MemorySourcePage> {
  String? _owner;
  String? _chosenLayer;
  bool _finding = false;
  String _query = '';
  Timer? _debounce;

  void _closeFind() {
    _debounce?.cancel();
    _finding = false;
    _query = widget.query;
  }

  void _find(String query, {bool immediately = false}) {
    _debounce?.cancel();
    void update() {
      if (_finding && mounted && _query != query) setState(() => _query = query);
    }
    if (immediately) {
      update();
    } else {
      _debounce = Timer(const Duration(milliseconds: 180), update);
    }
  }

  @override
  void initState() {
    super.initState();
    _bindOwner();
    widget.providers?.addListener(_onChanged);
    widget.runtime?.addListener(_onChanged);
  }

  void _bindOwner() {
    _owner = widget.agentId ?? widget.providers?.currentAgentId;
    _chosenLayer = null;
    _closeFind();
  }

  @override
  void didUpdateWidget(MemorySourcePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.providers != oldWidget.providers) {
      oldWidget.providers?.removeListener(_onChanged);
      widget.providers?.addListener(_onChanged);
    }
    if (widget.runtime != oldWidget.runtime) {
      oldWidget.runtime?.removeListener(_onChanged);
      widget.runtime?.addListener(_onChanged);
    }
    if (widget.providers != oldWidget.providers || widget.agentId != oldWidget.agentId ||
        widget.memoryId != oldWidget.memoryId || widget.layer != oldWidget.layer ||
        widget.query != oldWidget.query) {
      _bindOwner();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    widget.providers?.removeListener(_onChanged);
    widget.runtime?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() => setState(() {});

  bool _ownsRecord(String agent) {
    final providers = widget.providers;
    if (providers == null || _owner != agent) return false;
    if (widget.libraryAgentId == agent) return providers.activeAgentById(agent) != null;
    return providers.currentAgentId == agent;
  }

  void _toggleRecall(OxMemoryRecord opened) {
    final providers = widget.providers;
    if (providers == null || !_ownsRecord(opened.agentId)) return;
    try {
      providers.memoryStore.setRecallPaused(
        opened,
        paused: !opened.recallPaused,
      );
      providers.notifyMemoryChanged();
    } on OxMemoryStorageException catch (error) {
      providers.notifyMemoryChanged();
      OxToast.show(context, error.message);
    }
  }

  OxChatReadingSource? _findMessage(
    OxMemoryRecord record,
    OxMemoryRecord? original,
  ) {
    final runtime = widget.runtime;
    final sessionId = record.sourceSession.isNotEmpty ? record.sourceSession : original?.sourceSession ?? '';
    final turn = record.sourceTurnId.isNotEmpty ? record.sourceTurnId : original?.sourceTurnId ?? '';
    if (runtime == null ||
        record.hasImportedSource ||
        turn.isEmpty ||
        widget.providers?.activeAgentById(record.agentId) == null) {
      return null;
    }
    final source = runtime.locateMessageForReading(
      agentId: record.agentId,
      sessionId: sessionId,
      messageId: turn,
    );
    if (source?.archived == true &&
        (record.sourceSession.isEmpty || record.sourceTurnId.isEmpty)) {
      return null;
    }
    return source;
  }

  void _readSourceMessage(OxMemoryRecord record, OxChatReadingSource opened) {
    final providers = widget.providers!;
    final runtime = widget.runtime!;
    final sessionId = opened.session.id;
    final messageId = opened.message.id;
    OxSheet.show<void>(
      context,
      title: opened.archived ? '压缩前的来源消息' : '来源消息',
      bodyHandlesScroll: true,
      child: ListenableBuilder(
        listenable: Listenable.merge([providers, runtime]),
        builder: (context, _) {
          final store = providers.memoryStore;
          final sameOwner = mounted &&
              identical(widget.providers, providers) &&
              identical(widget.runtime, runtime) &&
              _ownsRecord(record.agentId);
          final current = sameOwner
              ? store.recordsForLink(
                  record.agentId,
                  id: record.id,
                  layer: record.layer.key,
                ).singleOrNull
              : null;
          final source = current == null
              ? null
              : _findMessage(current, store.sourceOf(current.agentId, current));
          if (source == null ||
              source.session.id != sessionId ||
              source.message.id != messageId) {
            return const Text('此来源已变化，请返回记忆详情查看。');
          }
          final text = source.message.visibleTextAt(
            DateTime.now().millisecondsSinceEpoch,
          );
          if (text.isEmpty) return const Text('这条来源消息没有可阅读的正文。');
          return OxExcerptReader(
            text: text,
            searchLabel: '查找来源原文',
            style: OxThemeScope.of(context).typography.body,
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final hasLive = widget.providers != null;
    final owner = _owner;
    final store = widget.providers?.memoryStore;
    final records = store != null && owner != null && _ownsRecord(owner)
        ? store.recordsForLink(owner, id: widget.memoryId, layer: widget.layer ?? _chosenLayer).toList()
        : const <OxMemoryRecord>[];
    final summary = records.isEmpty && owner != null && _ownsRecord(owner) &&
            widget.layer == 'L1' && widget.memoryId != null
        ? widget.providers?.memorySessionSummary(owner, widget.memoryId!)
        : null;
    final record = records.singleOrNull ?? summary;
    final original = record == null || summary != null ? null : store!.sourceOf(record.agentId, record);
    late final evidence = OxDreamingEvidence(
      store!.recordsOf(record!.agentId),
      widget.runtime?.dreamingChatSource(record.agentId),
    );
    final chat = record == null ? null : _findMessage(record, original);
    final sessionKey = record != null && record.sourceSession.isNotEmpty
        ? record.sourceSession
        : original?.sourceSession ?? '';
    final importedLabel = record?.hasImportedSource == true
        ? record?.javaSource?.file
        : null;
    final sourceLabel =
        chat?.session.title ??
        importedLabel ??
        widget.runtime?.memoryChatTitles(owner ?? '')[sessionKey] ??
        sessionKey;
    final sourceBody = chat != null && !chat.archived && summary == null
        ? chat.message.visibleTextAt(DateTime.now().millisecondsSinceEpoch)
        : original?.content;
    final excerpt = identical(original, record) && sourceBody == record?.content
        ? null
        : sourceBody;

    return OxPageScaffold(
      title: '记忆来源追溯',
      subtitle: !hasLive
          ? 'm1 → 示例会话 · 项目资料'
          : (record == null ? '未找到该记忆' : '${record.layer.label} · ${record.id}'),
      children: [
        if (records.length > 1) ...[
          Text('请选择要查看的记忆层级。', style: t.typography.bodyMuted),
          SizedBox(height: sp.sm),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final candidate in records)
                  OxListTile(
                    title: candidate.content,
                    subtitle: '${candidate.layer.key} · ${candidate.layer.label}',
                    showChevron: true,
                    onTap: () => setState(() => _chosenLayer = candidate.layer.key),
                  ),
              ],
            ),
          ),
        ] else if (hasLive && record == null)
          OxCard(
            child: Text(
              widget.memoryId == null || widget.memoryId!.isEmpty
                  ? '当前 Agent 还没有记忆记录，无法追溯来源。'
                  : '找不到 id 为 ${widget.memoryId} 的记忆，可能已被删除。',
              style: t.typography.bodyMuted,
            ),
          )
        else if (record != null) ...[
          if (!record.sourceDeleted && summary == null)
            OxCard(
              padding: EdgeInsets.zero,
              child: OxListTile(
                title: record.recallPaused ? '恢复召回' : '暂停召回',
                subtitle: record.recallPaused ? memoryRecallPausedLabel : null,
                onTap: () => _toggleRecall(record),
                showDivider: false,
              ),
            ),
          if (record.javaSource case final source?)
            OxCard(
              child: Text(
                [
                  '旧版来源 · ${source.agent}/${source.file}',
                  '原标识 · ${source.publicId}',
                  '来源通道 · ${source.channel.isEmpty ? '未知' : source.channel}',
                  if (record.sourceTurnId.isNotEmpty)
                    '旧版轮次 · ${record.sourceTurnId}',
                  if (source.sourceDeleted)
                    memorySourceDeletedLabel
                  else if (record.sourceTurnId.isNotEmpty)
                    '旧版对话原文未随记忆导入',
                  if (source.metadata['version'] == null) '旧版没有记录版本号',
                ].join('\n'),
                style: t.typography.body,
              ),
            ),
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    OxBadge(
                      label: record.layer.label,
                      tone: OxBadgeTone.accent,
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: _finding ? '关闭正文查找' : '在正文中查找',
                      icon: Icon(_finding ? Icons.close_rounded : Icons.search_rounded,
                          size: 19, color: t.colors.contentSecondary),
                      onPressed: () => setState(() {
                        if (_finding) {
                          _closeFind();
                        } else {
                          _finding = true;
                        }
                      }),
                    ),
                    OxCopyFeedbackButton.clipboard(
                      textToCopy: record.content,
                      copiedLabel: '已复制摘录',
                      badgeBackgroundColor: t.colors.contentPrimary,
                      badgeTextColor: t.colors.surface,
                      idleIcon: Icon(
                        Icons.copy_rounded,
                        size: 16,
                        color: t.colors.contentSecondary,
                      ),
                      copiedIcon: Icon(
                        Icons.check_rounded,
                        size: 16,
                        color: t.colors.statusSuccess,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: sp.sm),
                if (_finding) ...[
                  OxTextField(
                    hint: '查找正文',
                    semanticLabel: '查找正文',
                    initialValue: _query,
                    autofocus: true,
                    showClearButton: true,
                    textInputAction: TextInputAction.search,
                    onChanged: _find,
                    onSubmitted: (value) => _find(value, immediately: true),
                  ),
                  SizedBox(height: sp.sm),
                ],
                OxMaterialBevelFrame(
                  backgroundColor: t.colors.surfaceSubtle,
                  borderRadius: 10,
                  isDark: t.brightness == Brightness.dark,
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: Container(
                    width: double.infinity,
                    padding: EdgeInsets.only(left: sp.sm),
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(
                          color: t.colors.accentInk.withValues(alpha: 0.72),
                          width: 2.5,
                        ),
                      ),
                    ),
                    child: OxMemoryPassage(
                      key: ValueKey((record.agentId, record.id, record.layer)),
                      text: record.content, query: _query, finding: _finding,
                      style: (t.typography.bodyReading ?? t.typography.body)
                          .copyWith(height: 1.55),
                    ),
                  ),
                ),
                SizedBox(height: sp.sm),
                Row(
                  children: [
                    Icon(
                      Icons.auto_stories_outlined,
                      size: 14,
                      color: t.colors.inkMuted,
                    ),
                    SizedBox(width: sp.xs),
                    Expanded(
                      child: Text(
                        '来源：${sourceLabel.isEmpty ? '未记录' : sourceLabel}'
                        ' · ${record.updatedAt.isEmpty ? '时间未知' : record.updatedAt}',
                        style: t.typography.topBarSubtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          SizedBox(height: sp.sm),
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  chat == null && excerpt != null ? '来源记忆摘录' : '对话来源',
                  style: t.typography.cardTitle,
                ),
                SizedBox(height: sp.xs),
                if (excerpt != null)
                  OxMemoryPassage(
                    text: excerpt, query: widget.query, style: t.typography.body,
                  ),
                if (summary != null && chat != null && chat.message.localOriginalCount > 0)
                  OxListTile(
                    title: '查看压缩前原文',
                    subtitle: '${chat.session.title} · ${chat.message.localOriginalCount} 条',
                    showDivider: false,
                    showChevron: true,
                    onTap: () => showCompactionOriginals(context, widget.runtime!, chat.session, chat.message),
                  )
                else if (chat != null && (chat.archived || record.agentId != widget.providers?.currentAgentId))
                  OxListTile(
                    title: chat.archived ? '阅读压缩前原文' : '阅读来源消息',
                    subtitle: chat.session.title,
                    showDivider: false,
                    showChevron: true,
                    onTap: () => _readSourceMessage(record, chat),
                  )
                else if (chat != null)
                  OxListTile(
                    title: '定位来源消息',
                    subtitle: chat.session.title,
                    showDivider: false,
                    showChevron: widget.onOpenMessage != null,
                    onTap: widget.onOpenMessage == null ? null : () => widget.onOpenMessage!(
                      record.agentId, chat.session.id, chat.message.id,
                    ),
                  )
                else
                  Text(
                    record.sourceTurnId.isNotEmpty || original != null
                        ? '当前会话中找不到关联的消息。'
                        : '这条记忆没有关联到具体消息。',
                    style: t.typography.bodyMuted,
                  ),
                if (record.dreaming case final provenance?)
                  ...[
                    if (!evidence.verifiesRecord(record))
                      Text(
                        '部分整理来源已变更或不可用，已停止自动召回。',
                        style: t.typography.bodyMuted,
                      ),
                    MemoryDreamingReferences(
                      sources: provenance.sources,
                      sourceStatus: (ref) {
                        final matched = evidence.sourceFor(ref, owner: record.agentId);
                        if (matched == null) return '来源当前不可用';
                        if (oxDreamingDigest(matched.text) != provenance.digest) {
                          return '原文已更改';
                        }
                        return null;
                      },
                    ),
                  ],
              ],
            ),
          ),
          if (widget.onOpenVersions != null && summary == null) ...[
            SizedBox(height: sp.sm),
            OxListTile(
              title: '查看版本',
              showDivider: false,
              showChevron: true,
              onTap: () => widget.onOpenVersions!(record),
            ),
          ],
        ] else
          OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const OxBadge(label: '原话摘录', tone: OxBadgeTone.accent),
                    const Spacer(),
                    OxCopyFeedbackButton.clipboard(
                      textToCopy: '“不要用 package:material_ui/material_ui.dart，Flutter 3.50 已废弃。”',
                      copiedLabel: '已复制摘录',
                      badgeBackgroundColor: t.colors.contentPrimary,
                      badgeTextColor: t.colors.surface,
                      idleIcon: Icon(
                        Icons.copy_rounded,
                        size: 16,
                        color: t.colors.contentSecondary,
                      ),
                      copiedIcon: Icon(
                        Icons.check_rounded,
                        size: 16,
                        color: t.colors.statusSuccess,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: sp.sm),
                OxMaterialBevelFrame(
                  backgroundColor: t.colors.surfaceSubtle,
                  borderRadius: 10,
                  isDark: t.brightness == Brightness.dark,
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: Container(
                    width: double.infinity,
                    padding: EdgeInsets.only(left: sp.sm),
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(
                          color: t.colors.accentInk.withValues(alpha: 0.72),
                          width: 2.5,
                        ),
                      ),
                    ),
                    child: Text(
                      '“不要用 package:material_ui/material_ui.dart，'
                      'Flutter 3.50 已废弃。”',
                      style: (t.typography.bodyReading ?? t.typography.body)
                          .copyWith(height: 1.55),
                    ),
                  ),
                ),
                SizedBox(height: sp.sm),
                Row(
                  children: [
                    Icon(
                      Icons.auto_stories_outlined,
                      size: 14,
                      color: t.colors.inkMuted,
                    ),
                    SizedBox(width: sp.xs),
                    Expanded(
                      child: Text(
                        '来源文件：项目资料.md · 2026-11-14 17:26',
                        style: t.typography.topBarSubtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}
