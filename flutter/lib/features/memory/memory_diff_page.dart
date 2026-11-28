import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:ox_chat/ox_chat.dart';

import 'memory_dreaming_source_review.dart';

/// 记忆版本对比。
class MemoryDiffPage extends StatefulWidget {
  const MemoryDiffPage({
    super.key,
    this.providers,
    this.runtime,
    this.memoryId,
    this.agentId,
    this.layer,
    this.onOpenMessage,
  });

  final String? agentId;
  final String? layer;

  /// 共享状态；传入后读真实记忆。
  final OxAppProviders? providers;
  final OxChatRuntimeController? runtime;
  final void Function(String agent, String session, String message)? onOpenMessage;

  /// 要查看的记忆 id；为空时取当前 Agent 的第一条。
  final String? memoryId;

  static Future<void> showRecord(
    BuildContext context,
    OxAppProviders providers,
    OxMemoryRecord record, {
    String? libraryAgentId,
    OxChatRuntimeController? runtime,
    void Function(String agent, String session, String message)? onOpenMessage,
  }) async {
    await OxSheet.show<void>(
      context,
      title: '记忆版本',
      child: ListenableBuilder(
        listenable: Listenable.merge([providers, runtime]),
        builder: (sheet, _) {
          final scoped = libraryAgentId == record.agentId;
          final ownsRecord = scoped
              ? providers.activeAgentById(record.agentId) != null
              : providers.currentAgentId == record.agentId;
          final current = ownsRecord
              ? providers.memoryStore
                    .recordsForLink(
                      record.agentId,
                      id: record.id,
                      layer: record.layer.key,
                    )
                    .singleOrNull
              : null;
          return current == null
              ? const Text('这条记忆当前不可用。')
              : _MemoryVersions(
                  providers: providers,
                  runtime: runtime,
                  record: current,
                  libraryScoped: scoped,
                  onOpenMessage: onOpenMessage == null ? null : (agent, session, message) {
                    if (!context.mounted || ModalRoute.isCurrentOf(sheet) != true) return;
                    Navigator.of(sheet).pop();
                    onOpenMessage(agent, session, message);
                  },
                );
        },
      ),
    );
  }

  @override
  State<MemoryDiffPage> createState() => _MemoryDiffPageState();
}

class _MemoryDiffPageState extends State<MemoryDiffPage> {
  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onChanged);
    widget.runtime?.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(MemoryDiffPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.providers != oldWidget.providers) {
      oldWidget.providers?.removeListener(_onChanged);
      widget.providers?.addListener(_onChanged);
    }
    if (widget.runtime != oldWidget.runtime) {
      oldWidget.runtime?.removeListener(_onChanged);
      widget.runtime?.addListener(_onChanged);
    }
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    widget.runtime?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  /// 目标记忆；找不到时为 null。
  OxMemoryRecord? get _record {
    final providers = widget.providers;
    if (providers == null) return null;
    final owner = widget.agentId ?? providers.currentAgentId;
    if (owner != providers.currentAgentId) return null;
    return providers.memoryStore
        .recordsForLink(owner, id: widget.memoryId, layer: widget.layer)
        .singleOrNull;
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final record = _record;

    return OxPageScaffold(
      title: '记忆版本对比',
      children: [
        if (record == null)
          OxCard(
            child: Text(
              widget.providers == null
                  ? '记忆版本当前不可用。'
                  : widget.memoryId == null
                  ? '当前 Agent 还没有记忆记录，无法对比版本。'
                  : '这条记忆当前不可用，无法对比版本。',
              style: t.typography.bodyMuted,
            ),
          )
        else ...[
          OxCard(
            child: _MemoryVersions(
              providers: widget.providers!,
              runtime: widget.runtime,
              record: record,
              onOpenMessage: widget.onOpenMessage,
            ),
          ),
        ],
      ],
    );
  }
}

class _MemoryVersions extends StatefulWidget {
  _MemoryVersions({
    required this.providers,
    required this.record,
    this.runtime,
    this.libraryScoped = false,
    this.onOpenMessage,
  })
    : super(key: ValueKey((record.agentId, record.layer, record.id)));

  final OxAppProviders providers;
  final OxChatRuntimeController? runtime;
  final OxMemoryRecord record;
  final bool libraryScoped;
  final void Function(String agent, String session, String message)? onOpenMessage;

  @override
  State<_MemoryVersions> createState() => _MemoryVersionsState();
}

class _MemoryVersionsState extends State<_MemoryVersions> {
  int? _selected;
  String? _error;
  bool _showChanges = false;
  String? _oldBody, _newBody, _difference;

  String? _compare(String previous, String current) {
    if (!identical(_oldBody, previous) || !identical(_newBody, current)) {
      _oldBody = previous;
      _newBody = current;
      _difference = oxUnifiedTextDiff(previous, current);
    }
    return _difference;
  }

  Future<void> _restore(OxMemoryVersion version) async {
    final opened = widget.record;
    final providers = widget.providers;
    final hadProfile = providers.activeAgentById(opened.agentId) != null;
    final confirmed = await OxDialog.confirm(
      context,
      title: '恢复第 ${version.number} 版？',
      message: '恢复后，当前正文仍可从历史版本找回。',
      confirmLabel: '恢复',
    );
    if (!confirmed || !mounted || !identical(providers, widget.providers)) {
      return;
    }
    if (!widget.libraryScoped && providers.currentAgentId != opened.agentId) return;
    if (!providers.canEditAgentMemory(opened.agentId, requireProfile: hadProfile || widget.libraryScoped)) {
      setState(() => _error = '此 Agent 已不可用。');
      return;
    }
    try {
      providers.memoryStore.restoreVersion(opened, version.number);
    } on OxMemoryStorageException catch (error) {
      setState(() => _error = error.message);
      providers.notifyMemoryChanged();
      return;
    }
    setState(() {
      _selected = null;
      _showChanges = false;
      _error = null;
    });
    providers.notifyMemoryChanged();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final record = widget.record;
    final versions = record.history;
    final selected =
        versions.where((v) => v.number == _selected).firstOrNull ??
        versions.lastOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _CurrentMemoryVersion(record: record),
        SizedBox(height: t.spacing.md),
        if (record.dreaming != null)
          MemoryDreamingSourceReview(
            providers: widget.providers,
            runtime: widget.runtime,
            record: record,
            libraryScoped: widget.libraryScoped,
            showVersion: false,
            onOpenMessage: widget.onOpenMessage,
          ),
        if (!record.isLongTerm || selected == null)
          Text('无历史版本', style: t.typography.bodyMuted)
        else ...[
          Text('历史版本', style: t.typography.cardTitle),
          DropdownButton<int>(
            isExpanded: true,
            value: selected.number,
            style: t.typography.body,
            items: [
              for (final version in versions.reversed)
                DropdownMenuItem(
                  value: version.number,
                  child: Text(
                    '第 ${version.number} 版 · ${version.updatedAt.isEmpty ? '时间未知' : version.updatedAt}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (value) => setState(() {
              _selected = value;
              _error = null;
            }),
          ),
          if (_showChanges) ...[
            if (_compare(selected.content, record.content) case final difference?)
              if (difference.isNotEmpty)
                OxCodeDiffView.fromUnified(
                  difference,
                  fileLabel: '第 ${selected.number} 版 → 第 ${record.version} 版',
                  palette: OxCodeDiffPalette.resolve(themeId: t.id, brightness: t.brightness),
                )
              else
                Text('两个版本的正文相同。', style: t.typography.bodyMuted)
            else ...[
              Text('变更较多，可在两个版本的原文中查找。', style: t.typography.bodyMuted),
              _VersionText(text: selected.content, label: '查找历史版本'),
            ],
          ] else
            _VersionText(text: selected.content, label: '查找历史版本'),
          if (record.javaSource?.versionDetails(selected.number)
              case final detail?)
            Text(
              [
                if (detail['provenance'] is String &&
                    (detail['provenance'] as String).isNotEmpty)
                  '旧版来源 · ${detail['provenance']}',
                if (detail['origin'] is String &&
                    (detail['origin'] as String).isNotEmpty)
                  '撰写者 · ${detail['origin']}',
              ].join('  '),
              style: t.typography.bodyMuted,
            ),

          if (selected.sourceSession.isNotEmpty ||
              selected.sourceTurnId.isNotEmpty)
            Text(
              [
                if (selected.sourceSession.isNotEmpty)
                  '来源 · ${selected.sourceSession}',
                if (selected.sourceTurnId.isNotEmpty)
                  '轮次 · ${selected.sourceTurnId}',
              ].join('  '),
              style: t.typography.bodyMuted,
            ),
          if (selected.dreaming != null)
            MemoryDreamingSourceReview(
              providers: widget.providers,
              runtime: widget.runtime,
              record: record,
              history: selected,
              libraryScoped: widget.libraryScoped,
              onOpenMessage: widget.onOpenMessage,
            ),
          SizedBox(height: t.spacing.sm),
          Wrap(
            spacing: t.spacing.sm,
            runSpacing: t.spacing.xs,
            children: [
              OxButton(
                label: _showChanges ? '查看原文' : '查看差异',
                tone: OxButtonTone.secondary,
                size: OxButtonSize.compact,
                onPressed: () => setState(() => _showChanges = !_showChanges),
              ),
              OxButton(
                label: '恢复此版本',
                tone: OxButtonTone.ghost,
                size: OxButtonSize.compact,
                onPressed:
                    selected.content == record.content &&
                        selected.dreaming == record.dreaming
                    ? null
                    : () => _restore(selected),
              ),
            ],
          ),
          if (_error != null)
            Semantics(
              liveRegion: true,
              child: Text(
                _error!,
                style: t.typography.body.copyWith(color: t.colors.statusError),
              ),
            ),
        ],
      ],
    );
  }
}

class _CurrentMemoryVersion extends StatelessWidget {
  const _CurrentMemoryVersion({required this.record});
  final OxMemoryRecord record;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: OxBadge(
                  label:
                      '${record.isLongTerm && record.history.isNotEmpty ? '当前 · 第 ${record.version} 版' : '当前'} · ${record.updatedAt.isEmpty ? '时间未知' : record.updatedAt}',
                  tone: OxBadgeTone.success,
                ),
              ),
            ),
            OxCopyFeedbackButton.clipboard(
              textToCopy: record.content,
              copiedLabel: '已复制当前记忆',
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
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: t.colors.surfaceSubtle,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: t.colors.borderDefault),
          ),
          child: _VersionText(text: record.content, label: '查找当前版本'),
        ),
      ],
    );
  }
}

class _VersionText extends StatelessWidget {
  const _VersionText({required this.text, required this.label});

  final String text, label;

  @override
  Widget build(BuildContext context) {
    final style = OxThemeScope.of(context).typography.body;
    if (text.length <= OxTextPassage.pageLength) {
      return SelectableText(text, style: style);
    }
    return SizedBox(
      height: (MediaQuery.sizeOf(context).height * .35).clamp(180.0, 360.0),
      child: OxExcerptReader(text: text, style: style, searchLabel: label),
    );
  }
}
