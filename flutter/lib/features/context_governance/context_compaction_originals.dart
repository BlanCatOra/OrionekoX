import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

Future<void> showCompactionOriginals(
  BuildContext context,
  OxChatRuntimeController runtime,
  OxChatSessionMeta session,
  OxChatMessage summary, {
  bool allowRestore = false,
  Listenable? accessChanges,
  bool Function()? canRead,
}) => OxSheet.show<void>(
  context,
  title: '压缩前原文',
  bodyHandlesScroll: true,
  child: _OriginalsSheet(
    runtime: runtime,
    sessionId: session.id,
    agentId: session.agentId,
    summary: summary,
    count: summary.localOriginalCount,
    allowRestore: allowRestore,
    accessChanges: accessChanges,
    canRead: canRead,
  ),
);

class OxCompactionOriginalsTile extends StatelessWidget {
  const OxCompactionOriginalsTile({
    super.key,
    required this.runtime,
    required this.summary,
  });

  final OxChatRuntimeController runtime;
  final OxChatMessage summary;

  @override
  Widget build(BuildContext context) {
    final count = summary.localOriginalCount;
    final theme = OxThemeScope.of(context);
    return Padding(
      padding: EdgeInsets.only(top: theme.spacing.md),
      child: OxCard(
        padding: EdgeInsets.zero,
        child: OxListTile(
          title: count > 0 ? '查看压缩前原文' : '旧版压缩摘要',
          subtitle: count > 0 ? '已收拢 $count 条消息' : '这份摘要没有保存原文。',
          showDivider: false,
          showChevron: count > 0,
          onTap: count == 0
              ? null
              : () => showCompactionOriginals(
                  context, runtime, runtime.activeSession, summary,
                  allowRestore: true,
                ),
        ),
      ),
    );
  }
}

class _OriginalsSheet extends StatefulWidget {
  const _OriginalsSheet({
    required this.runtime,
    required this.sessionId,
    required this.agentId,
    required this.summary,
    required this.count,
    required this.allowRestore,
    this.accessChanges,
    this.canRead,
  });

  final OxChatRuntimeController runtime;
  final String sessionId, agentId;
  final OxChatMessage summary;
  final int count;
  final bool allowRestore;
  final Listenable? accessChanges;
  final bool Function()? canRead;

  @override
  State<_OriginalsSheet> createState() => _OriginalsSheetState();
}

class _OriginalsSheetState extends State<_OriginalsSheet> {
  int _index = 0;
  String? _error;

  void _restore() {
    if (!widget.runtime.messages.contains(widget.summary)) {
      setState(() => _error = '这份摘要已更新，请重新查看。');
      return;
    }
    final result = widget.runtime.restoreLocalCompaction(
      sessionId: widget.sessionId,
      agentId: widget.agentId,
      summaryId: widget.summary.id,
    );
    if (!result.ok) {
      setState(() => _error = result.message);
      return;
    }
    OxToast.show(context, result.message);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = OxThemeScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([widget.runtime, widget.accessChanges]),
      builder: (context, _) {
        if (widget.canRead?.call() == false) {
          return const Align(
            alignment: Alignment.topLeft,
            child: Text('这份归档当前不可用。'),
          );
        }
        final row = widget.allowRestore && !widget.runtime.messages.contains(widget.summary)
            ? null
            : widget.runtime.localOriginalAt(
                sessionId: widget.sessionId,
                agentId: widget.agentId,
                summaryId: widget.summary.id,
                index: _index,
                requireActiveSession: widget.allowRestore,
              );
        if (row == null) {
          return const Align(
            alignment: Alignment.topLeft,
            child: Text('此归档已更新，请重新打开摘要。'),
          );
        }
        final author =
            row.cardGreeting?.name ??
            row.sourceAuthorLabel ??
            (row.isUser ? '用户' : '助手');
        final body = row.text.isEmpty ? row.rawMarkdown : row.text;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '$author · ${_index + 1} / ${widget.count}',
              style: theme.typography.cardTitle,
            ),
            SizedBox(height: theme.spacing.sm),
            Expanded(
              child: SingleChildScrollView(
                key: ValueKey(row.id),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (body.isNotEmpty)
                      SelectableText(body, style: theme.typography.body),
                    for (final file in row.attachments)
                      Text(
                        '附件 · ${file.name}',
                        style: theme.typography.bodyMuted,
                      ),
                    for (final tool in row.toolChain)
                      Text(
                        '${tool.toolName} · ${tool.resolvedOutcome.label}',
                        style: theme.typography.bodyMuted,
                      ),
                    if (body.isEmpty &&
                        row.attachments.isEmpty &&
                        row.toolChain.isEmpty)
                      Text('这条消息没有正文。', style: theme.typography.bodyMuted),
                  ],
                ),
              ),
            ),
            Wrap(
              spacing: theme.spacing.xs,
              runSpacing: theme.spacing.xs,
              children: [
                OxButton(
                  label: '上一条',
                  tone: OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: _index == 0
                      ? null
                      : () => setState(() => _index--),
                ),
                OxButton(
                  label: '下一条',
                  tone: OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: _index + 1 == widget.count
                      ? null
                      : () => setState(() => _index++),
                ),
              ],
            ),
            if (widget.allowRestore) ...[
              SizedBox(height: theme.spacing.sm),
              Text(
                _error ?? '恢复后，原文会替换这份摘要。后续消息和草稿会保留。',
                style: theme.typography.bodyMuted,
              ),
              SizedBox(height: theme.spacing.xs),
              OxButton(
                label: '恢复 ${widget.count} 条原文',
                expanded: true,
                onPressed: _restore,
              ),
            ],
          ],
        );
      },
    );
  }
}
