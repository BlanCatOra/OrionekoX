import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_core_memory_receipt.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:ox_chat/ox_chat.dart';

import 'memory_dreaming_source_review.dart';
import 'memory_labels.dart';
import 'memory_message_source.dart';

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
    OxDreamingSuggestion? dreamingUpdate,
    bool Function()? active,
    OxDreamingChatSource? Function()? chatSource,
    OxCoreMemorySource? toolSource,
    bool savedByTool = false,
  }) async {
    await OxSheet.show<void>(
      context,
      title: toolSource == null
          ? '记忆版本'
          : savedByTool
          ? '保存时的记忆正文'
          : '调用时原文',
      child: ListenableBuilder(
        listenable: Listenable.merge([providers, runtime]),
        builder: (sheet, _) {
          final scoped = libraryAgentId == record.agentId;
          final ownsRecord = scoped
              ? providers.activeAgentById(record.agentId) != null
              : providers.currentAgentId == record.agentId;
          if (!ownsRecord || active?.call() == false) {
            return const Text('这条记忆当前不可用。');
          }
          final store = providers.memoryStore;
          final OxDreamingUpdateReview? update;
          final OxMemoryRecord? current;
          final OxMemoryVersion? toolVersion;
          try {
            update = dreamingUpdate == null
                ? null
                : store.reviewDreamingUpdate(record.agentId, dreamingUpdate);
            if (toolSource != null) {
              final verified = toolSource.locateHistorical(
                record.agentId,
                store.readCurrentRecords(record.agentId),
              );
              if (verified == null) {
                return Text(
                  savedByTool ? '保存时版本无法核对。' : '调用时版本无法核对。',
                );
              }
              current = verified.record;
              toolVersion = verified.version;
            } else {
              toolVersion = null;
              current = dreamingUpdate != null
                  ? update?.record
                  : store
                        .recordsForLink(
                          record.agentId,
                          id: record.id,
                          layer: record.layer.key,
                        )
                        .singleOrNull;
            }
          } on OxMemoryStorageException catch (error) {
            return Text(error.message);
          }
          if (current == null) return const Text('这条记忆当前不可用。');
          return _MemoryVersions(
            providers: providers,
            runtime: runtime,
            record: current,
            toolSource: toolSource,
            toolVersion: toolVersion,
            savedByTool: savedByTool,
            libraryScoped: scoped,
            dreamingUpdate: update,
            active: active,
            chatSource: chatSource,
            onOpenMessage: onOpenMessage == null
                ? null
                : (agent, session, message) {
                    if (!context.mounted ||
                        ModalRoute.isCurrentOf(sheet) != true) {
                      return;
                    }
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
    this.dreamingUpdate,
    this.active,
    this.chatSource,
    this.toolSource,
    this.toolVersion,
    this.savedByTool = false,
  }) : super(key: ValueKey((record.agentId, record.layer, record.id)));

  final OxAppProviders providers;
  final OxChatRuntimeController? runtime;
  final OxMemoryRecord record;
  final bool libraryScoped;
  final void Function(String agent, String session, String message)?
  onOpenMessage;
  final OxDreamingUpdateReview? dreamingUpdate;
  final bool Function()? active;
  final OxDreamingChatSource? Function()? chatSource;
  final OxCoreMemorySource? toolSource;
  final OxMemoryVersion? toolVersion;
  final bool savedByTool;

  @override
  State<_MemoryVersions> createState() => _MemoryVersionsState();
}

class _MemoryVersionsState extends State<_MemoryVersions> {
  int? _selected;
  String? _error;
  bool _showChanges = false;
  String? _oldBody, _newBody, _difference;

  OxDreamingChatSource? _chatSource() =>
      widget.chatSource?.call() ??
      widget.runtime?.dreamingChatSource(widget.record.agentId);

  String? _compare(String previous, String current) {
    if (!identical(_oldBody, previous) || !identical(_newBody, current)) {
      _oldBody = previous;
      _newBody = current;
      _difference = oxUnifiedTextDiff(previous, current);
    }
    return _difference;
  }

  Widget _historicalSource(OxMemoryVersion version) {
    final style = OxThemeScope.of(context).typography.bodyMuted;
    final opened = widget.record;
    if (opened.sourceDeleted) {
      return Text(memorySourceDeletedLabel, style: style);
    }
    final providers = widget.providers;
    final runtime = widget.runtime;
    final owner = opened.agentId;
    OxChatReadingSource? locate() => locateMemoryMessageSource(
      providers,
      runtime,
      agent: owner,
      session: version.sourceSession,
      turn: version.sourceTurnId,
      digest: version.sourceMessageDigest,
    );

    if ((opened.javaSource == null || version.sourceMessageDigest.isNotEmpty) &&
        runtime != null &&
        version.sourceTurnId.isNotEmpty) {
      final source = locate();
      if (source == null) return Text(memoryMessageUnavailable, style: style);
      final libraryScoped = widget.libraryScoped;
      return OxListTile(
        title: memoryMessageAction(source),
        subtitle: source.session.title,
        horizontalPadding: 0,
        showDivider: false,
        showChevron: true,
        onTap: () => unawaited(
          showMemoryMessageSource(
            context,
            providers: providers,
            runtime: runtime,
            opened: source,
            resolve: () {
              if (!mounted ||
                  !identical(widget.providers, providers) ||
                  !identical(widget.runtime, runtime) ||
                  widget.libraryScoped != libraryScoped ||
                  (!libraryScoped && providers.currentAgentId != owner) ||
                  widget.active?.call() == false) {
                return null;
              }
              try {
                final rows = providers.memoryStore.readCurrentRecords(owner);
                final tool = widget.toolSource;
                final match = tool?.locateHistorical(owner, rows);
                final record = tool != null
                    ? match?.record
                    : rows
                          .where(
                            (row) =>
                                row.id == opened.id && row.layer == opened.layer,
                          )
                          .singleOrNull;
                if (record == null ||
                    (tool != null && match?.version != version) ||
                    record.sourceDeleted ||
                    (record.javaSource != null &&
                        version.sourceMessageDigest.isEmpty) ||
                    (record.currentVersion != version &&
                        !record.history.contains(version))) {
                  return null;
                }
                return locate();
              } on OxMemoryStorageException {
                return null;
              }
            },
          ),
        ),
      );
    }

    return Text(
      [
        if (version.sourceSession.isNotEmpty) '来源 · ${version.sourceSession}',
        if (version.sourceTurnId.isNotEmpty) '轮次 · ${version.sourceTurnId}',
      ].join('  '),
      style: style,
    );
  }

  Future<void> _restore(OxMemoryVersion version) async {
    final opened = widget.record;
    final update = widget.dreamingUpdate;
    final providers = widget.providers;
    final hadProfile = providers.activeAgentById(opened.agentId) != null;
    final restoreSource =
        opened.requiresSourceReview ||
        version.dreaming != null ||
        version.sourceMessageDigest.isNotEmpty;
    final confirmed = await OxDialog.confirm(
      context,
      title: update == null ? '恢复第 ${version.number} 版？' : '回退此次更新？',
      message: update == null
          ? (restoreSource
                ? '所选版本的正文和来源将保存为新版本。'
                : '恢复后，当前正文仍可从历史版本找回。')
          : '第 ${version.number} 版的正文和来源将保存为新版本，当前正文仍可从历史版本找回。',
      confirmLabel: update == null ? '恢复' : '确认回退',
    );
    if (!confirmed || !mounted || !identical(providers, widget.providers)) {
      return;
    }
    if (widget.active?.call() == false) return;
    if (!widget.libraryScoped && providers.currentAgentId != opened.agentId) {
      return;
    }
    if (!providers.canEditAgentMemory(
      opened.agentId,
      requireProfile: hadProfile || widget.libraryScoped,
    )) {
      setState(() => _error = '此 Agent 已不可用。');
      return;
    }
    try {
      final store = providers.memoryStore;
      if (update == null) {
        store.restoreVersion(opened, version.number);
      } else {
        final result = store.revertDreamingUpdate(
          update,
          chatSource: _chatSource(),
        );
        final moved = result.movedToLongTerm.length;
        OxToast.show(
          context,
          moved == 0
              ? '已保存为第 ${result.saved.version} 版。'
              : '已保存为第 ${result.saved.version} 版，$moved 条常驻记忆已移至 L2。',
        );
      }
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
    if (widget.toolVersion case final version?) {
      final layer = widget.toolSource?.layer ?? record.layer;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '${layer.key} · 第 ${version.number} 版',
            style: t.typography.cardTitle,
          ),
          SizedBox(height: t.spacing.sm),
          _VersionText(
            text: version.content,
            label: widget.savedByTool ? '查找保存时的记忆正文' : '查找调用时原文',
          ),
          if (version.dreaming != null)
            MemoryDreamingSourceReview(
              providers: widget.providers,
              runtime: widget.runtime,
              record: record,
              history: version.number == record.version ? null : version,
              showVersion: false,
              allowRevision: false,
            )
          else if (version.sourceSession.isNotEmpty ||
              version.sourceTurnId.isNotEmpty)
            _historicalSource(version),
        ],
      );
    }
    final versions = record.history;
    final update = widget.dreamingUpdate;
    final selected =
        versions.where((v) => v.number == _selected).firstOrNull ??
        update?.previous ??
        versions.lastOrNull;
    final revertBlocker = update?.revertBlocker(
      OxDreamingEvidence(
        widget.providers.memoryStore.recordsOf(record.agentId),
        _chatSource(),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        _CurrentMemoryVersion(record: record, showLayer: update != null),
        SizedBox(height: t.spacing.md),
        if (record.dreaming != null)
          MemoryDreamingSourceReview(
            providers: widget.providers,
            runtime: widget.runtime,
            record: record,
            libraryScoped: widget.libraryScoped,
            showVersion: false,
            onOpenMessage: widget.onOpenMessage,
            chatSource: widget.chatSource,
            allowRevision: update == null,
          ),
        if (!record.isLongTerm || selected == null)
          Text('无历史版本', style: t.typography.bodyMuted)
        else ...[
          Text(
            selected.number == update?.previous?.number ? '更新前的版本' : '历史版本',
            style: t.typography.cardTitle,
          ),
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

          if (selected.dreaming != null)
            MemoryDreamingSourceReview(
              providers: widget.providers,
              runtime: widget.runtime,
              record: record,
              history: selected,
              libraryScoped: widget.libraryScoped,
              onOpenMessage: widget.onOpenMessage,
              chatSource: widget.chatSource,
            )
          else if (selected.sourceSession.isNotEmpty ||
              selected.sourceTurnId.isNotEmpty)
            _historicalSource(selected),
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
              if (update == null)
                OxButton(
                  label: '恢复此版本',
                  tone: OxButtonTone.ghost,
                  size: OxButtonSize.compact,
                  onPressed:
                      selected.sameBodyAndReviewedSource(record.currentVersion)
                      ? null
                      : () => _restore(selected),
                )
              else if (revertBlocker == null && selected == update.previous)
                OxButton(
                  label: '回退此更新',
                  tone: OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: () => _restore(selected),
                ),
            ],
          ),
        ],
        if (_error ?? revertBlocker case final message?)
          Semantics(
            liveRegion: _error != null,
            child: Text(
              message,
              style: _error == null
                  ? t.typography.bodyMuted
                  : t.typography.body.copyWith(color: t.colors.statusError),
            ),
          ),
      ],
    );
  }
}

class _CurrentMemoryVersion extends StatelessWidget {
  const _CurrentMemoryVersion({required this.record, this.showLayer = false});
  final OxMemoryRecord record;
  final bool showLayer;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final label = [
      if (showLayer) record.layer.key,
      '当前',
      if (record.isLongTerm && (showLayer || record.history.isNotEmpty))
        '第 ${record.version} 版',
      record.updatedAt.isEmpty ? '时间未知' : record.updatedAt,
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: OxBadge(
                  label: label,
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
