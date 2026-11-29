import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

import 'memory_labels.dart';
import 'memory_revision_targets.dart';

typedef OxMemoryMessageSource = ({
  String sessionId,
  String messageId,
  String title,
  String content,
});

enum _MemoryDeletion { selected, withRelated }

Future<void> showMessageMemoryRevision(
  BuildContext context, {
  required OxAppProviders providers,
  required String agentId,
  required OxMemoryMessageSource source,
  required String? Function() validate,
}) async {
  final List<OxMemoryRecord> targets;
  try {
    targets = OxMemoryRecord.newestFirst(
      providers.memoryStore
          .readCurrentRecords(agentId)
          .where((record) => record.isLongTerm && !record.sourceDeleted),
    );
  } on OxMemoryStorageException catch (error) {
    OxToast.show(context, error.message);
    return;
  }
  if (targets.isEmpty) {
    OxToast.show(context, '此 Agent 还没有可校订的长期记忆。');
    return;
  }
  var query = '';
  final target = await OxSheet.show<OxMemoryRecord>(
    context,
    title: '选择要校订的记忆',
    bodyHandlesScroll: true,
    child: StatefulBuilder(
      builder: (sheet, redraw) => MemoryRevisionTargets(
        targets: targets,
        query: query,
        onQuery: (value) => redraw(() => query = value),
        onSelect: (record) => Navigator.of(sheet).pop(record),
      ),
    ),
  );
  if (!context.mounted || target == null) return;
  final issue = validate();
  if (issue != null) {
    OxToast.show(context, issue);
    return;
  }
  await showMemoryEditor(
    context,
    providers: providers,
    agentId: agentId,
    existing: target,
    source: source,
    validate: validate,
    reviseFromMessage: true,
  );
}

/// 从记忆库或一条聊天消息打开编辑器。确认保存后更新原文与索引。
Future<bool> showMemoryEditor(
  BuildContext context, {
  required OxAppProviders? providers,
  required String agentId,
  OxMemoryRecord? existing,
  OxMemoryMessageSource? source,
  String? Function()? validate,
  bool reviseFromMessage = false,
  bool useManualSource = false,
}) async {
  assert(!reviseFromMessage || existing != null && source != null);
  assert(!useManualSource || existing != null && source == null);
  String? newId;
  if (source != null && providers != null && !reviseFromMessage) {
    final key =
        'msg:${Uri.encodeComponent(source.sessionId)}:${Uri.encodeComponent(source.messageId)}';
    final records = providers.memoryStore.recordsOf(agentId);
    existing = records
        .where(
          (r) =>
              (r.id == key || r.id.startsWith('$key:')) &&
              r.sourceSession == source.sessionId &&
              r.sourceTurnId == source.messageId,
        )
        .firstOrNull;
    if (existing == null) {
      newId = key;
      for (var suffix = 1; records.any((r) => r.id == newId); suffix++) {
        newId = '$key:$suffix';
      }
    }
  }
  return await OxSheet.show<bool>(
        context,
        title: reviseFromMessage
            ? '用消息校订记忆'
            : existing != null
            ? '编辑记忆'
            : source == null
            ? '新增记忆'
            : '存为记忆',
        bodyHandlesScroll: true,
        child: _MemoryEditor(
          providers: providers,
          agentId: agentId,
          ownerName: providers?.activeAgentById(agentId)?.name ?? agentId,
          existing: existing,
          newId: newId,
          source: source,
          reviseFromMessage: reviseFromMessage,
          useManualSource: useManualSource,
          validate: () =>
              context.mounted ? validate?.call() : '记忆库已切换，请重新打开记忆。',
        ),
      ) ??
      false;
}

class _MemoryEditor extends StatefulWidget {
  const _MemoryEditor({
    required this.providers,
    required this.agentId,
    required this.ownerName,
    required this.existing,
    required this.newId,
    required this.source,
    required this.reviseFromMessage,
    required this.useManualSource,
    required this.validate,
  });

  final OxAppProviders? providers;
  final String agentId;
  final String ownerName;
  final OxMemoryRecord? existing;
  final String? newId;
  final OxMemoryMessageSource? source;
  final bool reviseFromMessage;
  final bool useManualSource;
  final String? Function() validate;

  @override
  State<_MemoryEditor> createState() => _MemoryEditorState();
}

class _MemoryEditorState extends State<_MemoryEditor> {
  late OxMemoryRecord? _opened = widget.existing;
  late OxMemoryLayer _layer = _opened?.layer ?? OxMemoryLayer.l2;
  late OxMemorySection _section = _opened?.effectiveSection ?? OxMemorySection.general;
  late final _body = TextEditingController(
    text: widget.reviseFromMessage
        ? widget.source!.content
        : _opened?.content ?? widget.source?.content ?? '',
  );
  late final _source = TextEditingController(
    text: _initialSourceLabel(_opened),
  );
  bool _finished = false;
  bool _reviewingDeletion = false;
  bool _missingContent = false;
  String? _error;
  OxMemoryEditConflict? _conflict;

  String _initialSourceLabel(OxMemoryRecord? record) =>
      widget.useManualSource ? '手动录入' : record?.sourceSession ?? '手动录入';

  @override
  void dispose() {
    _body.dispose();
    _source.dispose();
    super.dispose();
  }

  void _guard(VoidCallback action) {
    if (_finished) return;
    final issue = widget.validate();
    if (issue != null) {
      setState(() => _error = issue);
      return;
    }
    try {
      action();
    } on OxMemoryEditConflict catch (error) {
      setState(() {
        if (widget.source == null || widget.reviseFromMessage) {
          _conflict = error;
          _error = null;
        } else {
          _error = error.message;
        }
      });
      widget.providers?.notifyMemoryChanged();
    } on OxMemoryStorageException catch (error) {
      setState(() => _error = error.message);
    }
  }

  void _finish(bool saved) {
    if (_finished) return;
    _finished = true;
    widget.providers?.notifyMemoryChanged();
    Navigator.of(context).pop(saved);
  }

  void _loadLatest(OxMemoryRecord latest) {
    _guard(() {
      widget.providers?.memoryStore.verifyEditSnapshot(latest);
      setState(() {
        _opened = latest;
        _layer = latest.layer;
        _section = latest.effectiveSection;
        if (!widget.reviseFromMessage) {
          _body.text = latest.content;
          _source.text = _initialSourceLabel(latest);
          _missingContent = false;
        }
        _error = null;
        _conflict = null;
      });
    });
  }

  bool get _detachCopySource =>
      _layer == OxMemoryLayer.l0 || _opened?.hasImportedSource == true;

  ({String session, String turn}) _draftSource({required bool copy}) {
    final message = widget.source;
    if (message != null) {
      return (session: message.sessionId, turn: message.messageId);
    }
    final opened = _opened;
    if (!widget.useManualSource &&
        opened != null &&
        _source.text == opened.sourceSession) {
      if (copy && _detachCopySource) return (session: '手动录入', turn: '');
      return (session: opened.sourceSession, turn: opened.sourceTurnId);
    }
    final label = _source.text.trim();
    return (session: label.isEmpty ? '手动录入' : label, turn: '');
  }

  void _save({bool copy = false}) {
    final opened = _opened;
    final revising = widget.reviseFromMessage;
    final text = _body.text;
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      setState(() => _missingContent = true);
      return;
    }
    final content = text == opened?.content ? text : trimmed;
    _guard(() {
      final (:session, :turn) = _draftSource(copy: copy);
      final sameSource =
          !widget.useManualSource &&
          opened?.sourceSession == session &&
          opened?.sourceTurnId == turn;
      final sourceMessageDigest = revising
          ? OxMemoryRecord.digestSourceMessage(widget.source!.content)
          : sameSource
          ? opened!.sourceMessageDigest
          : '';
      final dreaming = sameSource && !revising
          ? opened!.dreaming
          : null;
      final unchanged =
          !copy &&
          opened != null &&
          opened.layer == _layer &&
          opened.effectiveSection == _section &&
          opened.content == content &&
          sameSource &&
          opened.sourceMessageDigest == sourceMessageDigest &&
          opened.dreaming == dreaming;
      final now = DateTime.now();
      final existingId = copy ? null : opened?.id ?? widget.newId;
      final result = widget.providers?.memoryStore.saveNote(
        OxMemoryRecord(
          id: existingId ?? 'mem_${now.microsecondsSinceEpoch}',
          agentId: widget.agentId,
          layer: _layer,
          content: content,
          sourceSession: session,
          sourceTurnId: turn,
          sourceMessageDigest: sourceMessageDigest,
          dreaming: dreaming,
          recallPaused: opened?.recallPaused ?? false,
          section: _layer.index < OxMemoryLayer.l2.index
              ? null
              : opened?.effectiveSection == _section ? opened?.section : _section,
          updatedAt: unchanged
              ? opened.updatedAt
              : now.toIso8601String().substring(0, 16).replaceFirst('T', ' '),
        ),
        replacing: copy ? null : opened,
        createOnly: copy || opened == null,
      );
      if (result case (saved: final saved, movedToLongTerm: final moved)) {
        if (revising) {
          final version = saved.version;
          final budget =
              _layer == OxMemoryLayer.l3 && saved.layer == OxMemoryLayer.l2
              ? ' 此条超出常驻预算，已移至 L2。'
              : moved.isNotEmpty
              ? ' ${moved.length} 条常驻记忆已移至 L2。'
              : '';
          OxToast.show(
            context,
            '${unchanged ? '已核对' : '已保存'}第 $version 版。$budget',
          );
        } else if (_layer == OxMemoryLayer.l3 &&
            saved.layer == OxMemoryLayer.l2) {
          OxToast.show(context, '超出常驻预算，已保存为 L2。');
        } else if (moved.isNotEmpty) {
          OxToast.show(context, '已保存，${moved.length} 条记忆退回 L2。');
        }
      }
      _finish(true);
    });
  }

  Future<void> _chooseSection() async {
    final chosen = await OxSheet.show<OxMemorySection>(
      context,
      title: '记忆分类',
      child: Column(
        children: [
          for (final section in OxMemorySection.values)
            if (section != OxMemorySection.core || _section == section)
              Builder(
                builder: (context) => OxListTile(
                  title: section.label,
                  trailing: section == _section ? const Icon(Icons.check_rounded) : null,
                  showDivider: false,
                  onTap: () => Navigator.of(context).pop(section),
                ),
              ),
        ],
      ),
    );
    if (mounted && chosen != null) setState(() => _section = chosen);
  }

  void _toggleRecall(OxMemoryRecord opened) {
    final providers = widget.providers;
    if (providers == null || opened.agentId != widget.agentId) return;
    _guard(() {
      final current = providers.memoryStore.setRecallPaused(
        opened,
        paused: !opened.recallPaused,
      );
      setState(() {
        _opened = current;
        _error = null;
      });
      providers.notifyMemoryChanged();
    });
  }

  Future<void> _delete(OxMemoryRecord opened) async {
    final store = widget.providers?.memoryStore;
    if (_reviewingDeletion || store == null) return;
    OxMemoryDeletionPlan? reviewed;
    _guard(() => reviewed = store.previewDeletion(opened));
    final plan = reviewed;
    if (plan == null) return;

    _reviewingDeletion = true;
    FocusScope.of(context).unfocus();
    final choice = await OxSheet.show<_MemoryDeletion>(
      context,
      title: '确认删除记忆',
      child: Builder(builder: (context) => _deletionReview(context, plan)),
    );
    _reviewingDeletion = false;
    if (!mounted ||
        choice == null ||
        !identical(_opened, opened) ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    _guard(() {
      store.deleteReviewed(
        plan,
        includeRelated: choice == _MemoryDeletion.withRelated,
      );
      _finish(false);
    });
  }

  Widget _deletionReview(BuildContext context, OxMemoryDeletionPlan plan) {
    final t = OxThemeScope.of(context);
    final layer = plan.target.layer;
    final isL0 = layer == OxMemoryLayer.l0;
    final related = plan.related;
    final counts = <OxMemoryLayer, int>{};
    for (final record in related) {
      counts.update(record.layer, (count) => count + 1, ifAbsent: () => 1);
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Focus(
          autofocus: true,
          skipTraversal: true,
          child: Text(
            '「${widget.ownerName}」的 ${layer.key} · ${layer.label}',
            style: t.typography.label,
          ),
        ),
        SizedBox(height: t.spacing.xs),
        Text(
          plan.target.content,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: t.typography.body,
        ),
        if (isL0) ...[
          SizedBox(height: t.spacing.md),
          Text('同一轮次的关联记忆 ${related.length} 条', style: t.typography.label),
          if (related.isNotEmpty)
            Text(
              [
                for (final layer in OxMemoryLayer.values)
                  if (counts[layer] case final count?) '${layer.key} $count 条',
              ].join(' · '),
              style: t.typography.bodyMuted,
            ),
          Text('已有的聊天原文保存在对应会话中。', style: t.typography.bodyMuted),
          if (related.isNotEmpty)
            Text('保留的关联记忆按现有权限和来源参与召回。', style: t.typography.bodyMuted),
        ],
        SizedBox(height: t.spacing.md),
        Wrap(
          spacing: t.spacing.sm,
          runSpacing: t.spacing.sm,
          alignment: WrapAlignment.end,
          children: [
            OxButton(
              label: '取消',
              tone: OxButtonTone.secondary,
              onPressed: () => Navigator.of(context).pop(),
            ),
            OxButton(
              label: isL0 ? '仅删除 L0' : '确认删除',
              tone: OxButtonTone.danger,
              onPressed: () =>
                  Navigator.of(context).pop(_MemoryDeletion.selected),
            ),
            if (related.isNotEmpty)
              OxButton(
                label: '一并删除关联记忆',
                tone: OxButtonTone.danger,
                onPressed: () =>
                    Navigator.of(context).pop(_MemoryDeletion.withRelated),
              ),
          ],
        ),
      ],
    );
  }

  Widget _ownerHint() {
    final providers = widget.providers;
    if (providers == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: providers,
      builder: (ctx, _) => providers.currentAgentId == widget.agentId
          ? const SizedBox.shrink()
          : Text(
              '保存到「${widget.ownerName}」',
              textAlign: TextAlign.center,
              style: OxThemeScope.of(ctx).typography.bodyMuted,
            ),
    );
  }

  List<Widget> _conflictActions(OxMemoryEditConflict conflict) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final latest = conflict.current;
    final revising = widget.reviseFromMessage;
    final canLoadLatest =
        latest != null && (!revising || !latest.sourceDeleted);
    return [
      Semantics(
        liveRegion: true,
        child: Text(
          revising
              ? (canLoadLatest
                    ? '这条记忆已在别处更新。请核对最新版本，草稿会保留。'
                    : '所选记忆已删除、移动或无法校订。草稿仍可复制。')
              : latest == null
              ? '这条记忆已从 ${_opened!.layer.key} 移除。上方草稿仍可另存。'
              : '这条记忆已在别处更新。加载最新会替换上方草稿。',
          style: t.typography.label,
        ),
      ),
      if (latest != null) ...[
        SizedBox(height: sp.xs),
        Text(
          latest.isLongTerm ? '已保存的正文 · 第 ${latest.version} 版' : '已保存的正文',
          style: t.typography.bodyMuted,
        ),
        Text(
          latest.content,
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
          style: t.typography.body,
        ),
        if (latest.sourceSession != _opened!.sourceSession)
          Text(
            '来源标注 · ${latest.sourceSession.isEmpty ? "未填写" : latest.sourceSession}',
            style: t.typography.bodyMuted,
          ),
        if (latest.sourceTurnId != _opened!.sourceTurnId)
          Text('来源消息链接已更改。', style: t.typography.bodyMuted),
        if (latest.recallPaused != _opened!.recallPaused)
          Text(
            latest.recallPaused ? memoryRecallPausedLabel : '召回已恢复',
            style: t.typography.bodyMuted,
          ),
      ],
      if (_detachCopySource)
        Text('副本独立记录来源，可在上方填写新的来源标注。', style: t.typography.bodyMuted),
      SizedBox(height: sp.sm),
      _ownerHint(),
      Wrap(
        spacing: sp.sm,
        runSpacing: sp.xs,
        alignment: WrapAlignment.end,
        children: [
          OxButton(
            label: '取消编辑',
            size: OxButtonSize.compact,
            tone: OxButtonTone.ghost,
            onPressed: () => _finish(false),
          ),
          if (canLoadLatest)
            OxButton(
              label: revising ? '核对最新版本' : '加载最新',
              size: OxButtonSize.compact,
              onPressed: () => _loadLatest(latest),
            ),
          if (!revising)
            OxButton(
              label: '另存副本',
              size: OxButtonSize.compact,
              tone: OxButtonTone.primary,
              onPressed: () => _save(copy: true),
            ),
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final opened = _opened;
    final source = widget.source;
    final revising = widget.reviseFromMessage;
    final showL0 = opened?.layer == OxMemoryLayer.l0;
    final fields = <Widget>[
      if (revising) ...[
        Text(
          '已保存正文 · ${opened!.layer.key} · 第 ${opened.version} 版',
          style: t.typography.label,
        ),
        SizedBox(height: sp.xs),
        SelectableText(opened.content, style: t.typography.body),
        if (_layer == OxMemoryLayer.l3) ...[
          SizedBox(height: sp.sm),
          Text('超出常驻预算时，部分记忆会移至 L2。', style: t.typography.bodyMuted),
        ],
      ] else ...[
        Text('记忆层级', style: t.typography.label),
        SizedBox(height: sp.xs),
        OxSegmentedControl<OxMemoryLayer>(
          items: [
            if (showL0)
              const OxSegmentItem(value: OxMemoryLayer.l0, label: 'L0'),
            if (opened != null && (showL0 || opened.layer == OxMemoryLayer.l1))
              const OxSegmentItem(value: OxMemoryLayer.l1, label: 'L1'),
            const OxSegmentItem(value: OxMemoryLayer.l2, label: 'L2'),
            const OxSegmentItem(value: OxMemoryLayer.l3, label: 'L3'),
          ],
          selectedValue: _layer,
          onChanged: (next) => setState(() {
            _layer = next;
            _error = null;
          }),
        ),
        if (_layer == OxMemoryLayer.l3 && opened?.sourceDeleted != true) ...[
          SizedBox(height: sp.sm),
          Text('常驻核心 · 随此 Agent 的 API 对话发送', style: t.typography.bodyMuted),
        ],
        if (_layer.index >= OxMemoryLayer.l2.index)
          OxListTile(
            title: '分类',
            trailing: Text(_section.label, style: t.typography.bodyMuted),
            showDivider: false,
            showChevron: true,
            onTap: _chooseSection,
          ),
      ],
      SizedBox(height: sp.md),
      OxTextField(
        label: '记忆内容',
        hint: '输入要长期保存的事实、偏好或要点',
        controller: _body,
        maxLines: 4,
        errorText: _missingContent ? '请输入记忆内容。' : null,
        onChanged: (text) {
          if (_missingContent && text.trim().isNotEmpty) {
            setState(() => _missingContent = false);
          }
        },
      ),
      SizedBox(height: sp.sm),
      if (source == null)
        Row(
          children: [
            Expanded(
              child: OxTextField(label: '来源标注', controller: _source),
            ),
            if (opened != null &&
                widget.providers != null &&
                _conflict == null) ...[
              SizedBox(width: sp.sm),
              if (opened.sourceDeleted)
                const OxBadge(label: memorySourceDeletedLabel)
              else
                OxButton(
                  label: opened.recallPaused ? '恢复召回' : '暂停召回',
                  size: OxButtonSize.compact,
                  onPressed: () => _toggleRecall(opened),
                ),
            ],
          ],
        )
      else if (revising)
        OxListTile(
          title: '查看消息原文',
          subtitle: source.title,
          showDivider: false,
          showChevron: true,
          onTap: () => _guard(() {
            FocusScope.of(context).unfocus();
            OxSheet.show<void>(
              context,
              title: '校订来源消息',
              bodyHandlesScroll: true,
              child: OxExcerptReader(
                text: source.content,
                searchLabel: '查找来源原文',
                style: t.typography.body,
              ),
            );
          }),
        )
      else
        Text('来源会话 · ${source.title}', style: t.typography.bodyMuted),
      if (_conflict case final conflict?) ...[
        SizedBox(height: sp.md),
        ..._conflictActions(conflict),
      ],
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: fields,
            ),
          ),
        ),
        if (_error != null) ...[
          SizedBox(height: sp.sm),
          Semantics(
            liveRegion: true,
            child: Text(
              _error!,
              style: t.typography.body.copyWith(color: t.colors.statusError),
            ),
          ),
        ],
        if (_conflict == null) ...[
          SizedBox(height: sp.md),
          Row(
            children: [
              if (opened != null && source == null)
                OxButton(
                  label: '删除',
                  tone: OxButtonTone.danger,
                  size: OxButtonSize.compact,
                  onPressed: () => _delete(opened),
                ),
              Expanded(child: _ownerHint()),
              OxButton(
                label: revising ? '确认校订为新版本' : '保存',
                tone: OxButtonTone.primary,
                size: OxButtonSize.compact,
                onPressed: _save,
              ),
            ],
          ),
        ],
      ],
    );
  }
}
