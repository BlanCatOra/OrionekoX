import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/terminal_features/ox_terminal_history_store.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class TerminalHistoryPage extends StatefulWidget {
  const TerminalHistoryPage({super.key, this.providers, this.onShareScreen});

  final void Function(OxTerminalHistoryEntry entry, String text)? onShareScreen;

  /// 全局状态容器；传入后显示真实终端历史。
  final OxAppProviders? providers;

  @override
  State<TerminalHistoryPage> createState() => _TerminalHistoryPageState();
}

class _TerminalHistoryPageState extends State<TerminalHistoryPage> {
  @override
  void initState() {
    super.initState();
    widget.providers?.addListener(_onChanged);
  }

  @override
  void didUpdateWidget(covariant TerminalHistoryPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.providers != widget.providers) {
      oldWidget.providers?.removeListener(_onChanged);
      widget.providers?.addListener(_onChanged);
    }
  }

  @override
  void dispose() {
    widget.providers?.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  /// 真实历史记录；没有 providers 时为空。
  List<OxTerminalHistoryEntry> get _entries =>
      widget.providers?.terminalHistory.entries ??
      const <OxTerminalHistoryEntry>[];

  Future<void> _remove(String id) async {
    try {
      await widget.providers?.removeTerminalHistory(id);
    } on Exception {
      if (mounted) OxToast.show(context, '删除失败，请重试', tone: OxToastTone.error);
    }
  }

  Future<void> _openEntry(OxTerminalHistoryEntry entry) async {
    final t = OxThemeScope.of(context);
    String? excerpt;
    final share = await OxSheet.show<String>(
      context,
      title: entry.isScreen ? '终端画面' : '输出回放',
      bodyHandlesScroll: true,
      child: StatefulBuilder(
        builder: (sheet, update) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              entry.screenTitle ?? '\$ ${entry.command}',
              style: t.typography.cardTitle,
            ),
            SizedBox(height: t.spacing.sm),
            Flexible(
              child: Container(
                padding: EdgeInsets.all(t.spacing.sm),
                decoration: BoxDecoration(
                  color: t.colors.surfaceMuted.withValues(alpha: 0.72),
                  borderRadius: t.radius.controlBorderRadius,
                ),
                child: entry.output.isEmpty
                    ? Text('（无输出）', style: t.typography.mono)
                    : OxExcerptReader(
                        text: entry.output,
                        style: t.typography.mono,
                        searchLabel: '查找终端输出',
                        onSelection: (text) {
                          if (sheet.mounted &&
                              entry.isScreen &&
                              excerpt != text)
                            update(() => excerpt = text);
                        },
                      ),
              ),
            ),
            SizedBox(height: t.spacing.md),
            if (entry.isScreen && widget.onShareScreen != null) ...[
              OxButton(
                label: excerpt == null ? '加入聊天草稿' : '将选区加入草稿',
                icon: Icons.chat_bubble_outline_rounded,
                expanded: true,
                onPressed: () =>
                    Navigator.of(sheet).pop(excerpt ?? entry.output),
              ),
              SizedBox(height: t.spacing.xs),
            ],
            OxButton(
              label: entry.isScreen
                  ? (excerpt == null ? '复制画面' : '复制选区')
                  : '复制命令',
              icon: Icons.copy_rounded,
              tone: OxButtonTone.secondary,
              expanded: true,
              onPressed: () async {
                try {
                  await Clipboard.setData(
                    ClipboardData(
                      text: entry.isScreen
                          ? excerpt ?? entry.output
                          : entry.command,
                    ),
                  );
                } on PlatformException {
                  if (sheet.mounted)
                    OxToast.show(sheet, '复制失败，请重试', tone: OxToastTone.error);
                  return;
                }
                if (sheet.mounted && ModalRoute.of(sheet)?.isCurrent == true)
                  Navigator.of(sheet).pop();
              },
            ),
          ],
        ),
      ),
    );
    if (mounted && share != null) widget.onShareScreen?.call(entry, share);
  }

  Widget _entryRow(OxTerminalHistoryEntry entry, bool divider) {
    final t = OxThemeScope.of(context);
    final time = entry.isScreen ? DateTime.tryParse(entry.at)?.toLocal() : null;
    final labels = MaterialLocalizations.of(context);
    final date = time == null
        ? entry.at
        : '${labels.formatCompactDate(time)} ${labels.formatTimeOfDay(TimeOfDay.fromDateTime(time), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))}';
    final knownExit = !entry.isScreen && entry.exitCode >= 0;
    return OxListTile(
      leading: Icon(
        Icons.terminal_rounded,
        size: 19,
        color: t.colors.contentSecondary,
      ),
      title: entry.screenTitle ?? entry.command,
      subtitle: knownExit ? '$date · 退出码 ${entry.exitCode}' : date,
      showDivider: divider,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          OxBadge(
            label: entry.isScreen
                ? '画面'
                : !knownExit
                ? '未知状态'
                : entry.ok
                ? '成功'
                : '失败',
            tone: !knownExit
                ? OxBadgeTone.neutral
                : entry.ok
                ? OxBadgeTone.success
                : OxBadgeTone.danger,
          ),
          IconButton(
            tooltip: '删除记录',
            onPressed: () => _remove(entry.id),
            icon: const Icon(Icons.close, size: 18),
          ),
        ],
      ),
      onTap: () => _openEntry(entry),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final providers = widget.providers;
    final entries = _entries;

    return OxPageScaffold(
      title: '终端会话历史',
      subtitle: providers == null ? '已关闭会话的输出归档' : '共 ${entries.length} 条记录',
      children: [
        if (providers == null) ...[
          Text(
            '历史执行归档',
            style: t.typography.label.copyWith(
              fontSize: t.typography.sp(12.5, max: 17.2),
              fontWeight: FontWeight.w600,
              color: c.contentSecondary,
            ),
          ),
          SizedBox(height: sp.xs),
          // 演示数据：仅在没有 providers 时使用。
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                OxListTile(
                  leading: Icon(
                    Icons.terminal_rounded,
                    size: 19,
                    color: c.contentSecondary,
                  ),
                  title: 'flutter analyze && flutter test',
                  subtitle: '今天 19:01 · 退出码 0',
                  trailing: const OxBadge(
                    label: '成功',
                    tone: OxBadgeTone.success,
                  ),
                  onTap: () => OxSheet.show<void>(
                    context,
                    title: '输出回放',
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: c.surfaceMuted.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        'No issues found! All 33 nodes verified.',
                        style: t.typography.mono,
                      ),
                    ),
                  ),
                ),
                OxListTile(
                  leading: Icon(
                    Icons.terminal_rounded,
                    size: 19,
                    color: c.contentSecondary,
                  ),
                  title: 'docker ps -a',
                  subtitle: '昨天 22:14 · 退出码 0',
                  showDivider: false,
                  trailing: const OxBadge(
                    label: '成功',
                    tone: OxBadgeTone.success,
                  ),
                  onTap: () {},
                ),
              ],
            ),
          ),
        ] else if (entries.isEmpty)
          OxEmptyState(
            icon: Icons.history_rounded,
            title: '暂无终端历史',
            actionHint: '在终端的更多操作中选择「保存当前画面」。',
            actionLabel: '返回',
            actionTone: OxButtonTone.secondary,
            onAction: () => OxTopBarBackAction.popContext(context),
          )
        else
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (index, entry) in entries.indexed)
                  _entryRow(entry, index + 1 < entries.length),
              ],
            ),
          ),
      ],
    );
  }
}
