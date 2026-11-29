import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:ox_glass/ox_glass.dart';

import 'memory_dreaming_source_review.dart';
import 'memory_editor_sheet.dart';
import 'memory_labels.dart';
import 'memory_message_source.dart';
import 'memory_passage.dart';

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

  OxChatReadingSource? _linkedMessage(
    OxMemoryRecord record,
    OxMemoryRecord? original,
  ) {
    final runtime = widget.runtime;
    final sessionId = record.sourceSession.isNotEmpty ? record.sourceSession : original?.sourceSession ?? '';
    final turn = record.sourceTurnId.isNotEmpty ? record.sourceTurnId : original?.sourceTurnId ?? '';
    if (runtime == null ||
        record.hasImportedSource ||
        record.sourceDeleted ||
        turn.isEmpty ||
        (record.sourceMessageDigest.isNotEmpty && sessionId.isEmpty) ||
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

  OxMemoryMessageSource? _completeMessage(OxChatReadingSource? source) {
    if (source == null) return null;
    final message = source.message;
    final text = message.text;
    if (message.deliveryState != 'sent' ||
        text.trim().isEmpty ||
        message.visibleTextAt(DateTime.now().millisecondsSinceEpoch) != text) {
      return null;
    }
    return (
      sessionId: source.session.id,
      messageId: message.id,
      title: source.session.title,
      content: text,
    );
  }

  Future<void> _editInvalidCorrection(
    OxMemoryRecord record, {
    OxMemoryMessageSource? replacement,
  }) async {
    final providers = widget.providers;
    final runtime = widget.runtime;
    final route = (widget.memoryId, widget.libraryAgentId, widget.layer ?? _chosenLayer);
    final owner = record.agentId;
    if (providers == null || ModalRoute.isCurrentOf(context) != true) return;
    final hadProfile = providers.activeAgentById(owner) != null;
    String? validate() {
      if (!mounted ||
          !identical(widget.providers, providers) ||
          !identical(widget.runtime, runtime) ||
          (widget.memoryId, widget.libraryAgentId, widget.layer ?? _chosenLayer) != route ||
          !_ownsRecord(owner) ||
          !providers.canEditAgentMemory(owner, requireProfile: hadProfile)) {
        return '记忆库已切换，请重新打开记忆。';
      }
      if (replacement != null &&
          _completeMessage(_linkedMessage(record, null))?.content !=
              replacement.content) {
        return '来源消息已变化。请重新核对。';
      }
      return null;
    }

    final issue = validate();
    if (issue != null) {
      OxToast.show(context, issue);
      return;
    }
    try {
      providers.memoryStore.verifyEditSnapshot(record);
    } on OxMemoryStorageException catch (error) {
      providers.notifyMemoryChanged();
      if (mounted) OxToast.show(context, error.message);
      return;
    }
    await showMemoryEditor(
      context,
      providers: providers,
      agentId: owner,
      existing: record,
      source: replacement,
      validate: validate,
      reviseFromMessage: replacement != null,
      useManualSource: replacement == null,
    );
  }

  OxMemoryRecord? _original(OxMemoryStore store, OxMemoryRecord record) {
    if (record.sourceDeleted || record.sourceMessageDigest.isNotEmpty) {
      return null;
    }
    final source = store.sourceOf(record.agentId, record);
    return source?.sourceDeleted == true || source?.hasImportedSource == true
        ? null
        : source;
  }

  OxChatReadingSource? _currentMessage(
    OxMemoryRecord record, {
    required bool projected,
  }) {
    if (!mounted || !_ownsRecord(record.agentId)) return null;
    final providers = widget.providers!;
    final store = providers.memoryStore;
    try {
      final matches = store
          .readCurrentRecords(record.agentId)
          .where((row) => row.id == record.id && row.layer == record.layer);
      final current = projected
          ? (matches.isEmpty
                ? providers.memorySessionSummary(record.agentId, record.id)
                : null)
          : matches.singleOrNull;
      if (current == null) return null;
      final source = _linkedMessage(current, _original(store, current));
      return matchesMemoryMessageSource(source, current.sourceMessageDigest)
          ? source
          : null;
    } on OxMemoryStorageException {
      return null;
    }
  }

  void _openSourceMessage(
    OxMemoryRecord record,
    OxChatReadingSource opened, {
    required bool projected,
    bool locate = false,
  }) {
    if (!mounted) return;
    final providers = widget.providers;
    final runtime = widget.runtime;
    if (providers == null || runtime == null) return;
    final reveal = locate ? widget.onOpenMessage : null;
    if (reveal != null) {
      final current = _currentMessage(record, projected: projected);
      if (current == null ||
          current.archived ||
          current.session.id != opened.session.id ||
          current.message.id != opened.message.id) {
        OxToast.show(context, memoryMessageUnavailable);
      } else {
        reveal(record.agentId, current.session.id, current.message.id);
      }
      return;
    }
    unawaited(
      showMemoryMessageSource(
        context,
        providers: providers,
        runtime: runtime,
        opened: opened,
        resolve: () =>
            mounted &&
                identical(widget.providers, providers) &&
                identical(widget.runtime, runtime)
            ? _currentMessage(record, projected: projected)
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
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
    final original = record == null || summary != null
        ? null
        : _original(store!, record);
    final linked = record == null ? null : _linkedMessage(record, original);
    final sourceDigest = record?.sourceMessageDigest ?? '';
    final hasMessageSource = sourceDigest.isNotEmpty;
    final chat = matchesMemoryMessageSource(linked, sourceDigest) ? linked : null;
    final needsCorrection =
        record != null &&
        record.isLongTerm &&
        !record.sourceDeleted &&
        hasMessageSource &&
        chat == null;
    final replacement = needsCorrection ? _completeMessage(linked) : null;
    final canLocate =
        chat != null &&
        !chat.archived &&
        (summary == null || chat.message.localOriginalCount == 0) &&
        record?.agentId == widget.providers?.currentAgentId &&
        widget.onOpenMessage != null;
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
    final excerpt =
        (identical(original, record) || hasMessageSource) &&
            sourceBody == record?.content
        ? null
        : sourceBody;

    return OxPageScaffold(
      title: '记忆来源追溯',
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
        ] else if (record == null)
          OxCard(
            child: Text(
              widget.providers == null
                  ? '记忆来源当前不可用。'
                  : widget.memoryId == null || widget.memoryId!.isEmpty
                  ? '当前 Agent 还没有记忆记录，无法追溯来源。'
                  : '找不到 id 为 ${widget.memoryId} 的记忆，可能已被删除。',
              style: t.typography.bodyMuted,
            ),
          )
        else ...[
          if (!record.sourceDeleted && summary == null)
            OxCard(
              padding: EdgeInsets.zero,
              child: OxListTile(
                title: record.recallPaused
                    ? (record.dreaming != null || needsCorrection ? '解除暂停' : '恢复召回')
                    : '暂停召回',
                subtitle: record.recallPaused && record.dreaming == null
                    ? memoryRecallPausedLabel
                    : null,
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
                  if (record.hasImportedSource && record.sourceTurnId.isNotEmpty)
                    '旧版轮次 · ${record.sourceTurnId}',
                  if (source.sourceDeleted)
                    memorySourceDeletedLabel
                  else if (record.hasImportedSource && record.sourceTurnId.isNotEmpty)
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
          if (record.dreaming != null)
            OxCard(
              child: MemoryDreamingSourceReview(
                providers: widget.providers!,
                record: record,
                runtime: widget.runtime,
                libraryScoped: widget.libraryAgentId == record.agentId,
                onOpenMessage: widget.onOpenMessage,
              ),
            )
          else
            OxCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    chat == null && excerpt != null
                        ? '来源记忆摘录'
                        : hasMessageSource
                        ? '关联消息'
                        : '对话来源',
                    style: t.typography.cardTitle,
                  ),
                  SizedBox(height: sp.xs),
                  if (excerpt != null)
                    OxMemoryPassage(
                      text: excerpt,
                      query: widget.query,
                      style: t.typography.body,
                    ),
                  if (chat != null)
                    OxListTile(
                      title: canLocate ? '定位来源消息' : memoryMessageAction(chat),
                      subtitle: summary != null && chat.message.localOriginalCount > 0
                          ? '${chat.session.title} · ${chat.message.localOriginalCount} 条'
                          : chat.session.title,
                      showDivider: false,
                      showChevron: true,
                      onTap: () => _openSourceMessage(
                        record,
                        chat,
                        projected: summary != null,
                        locate: canLocate,
                      ),
                    )
                  else
                    Text(
                      record.sourceDeleted
                          ? memorySourceDeletedLabel
                          : hasMessageSource && widget.runtime != null
                          ? '当前关联消息无法核对，记忆暂不参与召回。'
                          : record.sourceTurnId.isNotEmpty || original != null
                          ? '关联消息当前不可用。'
                          : '这条记忆没有关联到具体消息。',
                      style: t.typography.bodyMuted,
                    ),
                  if (needsCorrection) ...[
                    SizedBox(height: sp.xs),
                    if (replacement != null)
                      OxListTile(
                        title: '用当前消息重新校订',
                        subtitle: linked?.archived == true
                            ? '${replacement.title} · 压缩前原文'
                            : replacement.title,
                        showChevron: true,
                        onTap: () => _editInvalidCorrection(
                          record,
                          replacement: replacement,
                        ),
                      )
                    else if (widget.runtime != null)
                      Text(
                        '在聊天中长按另一条完整消息，可用「用消息校订记忆」重新关联。',
                        style: t.typography.bodyMuted,
                      ),
                    OxListTile(
                      title: '改用手动来源',
                      subtitle: '核对正文并填写来源标注，保存为新版本。',
                      showChevron: true,
                      showDivider: false,
                      onTap: () => _editInvalidCorrection(record),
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
        ],
      ],
    );
  }
}
