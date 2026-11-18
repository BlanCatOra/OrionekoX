import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/terminal_features/ox_terminal_history_store.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class TerminalHistoryPage extends StatefulWidget {
  const TerminalHistoryPage({super.key, this.providers});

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

  /// 删除一条记录。
  void _remove(String id) {
    final providers = widget.providers;
    if (providers == null) return;
    providers.terminalHistory.remove(id);
    providers.persistNow();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final providers = widget.providers;

    return OxPageScaffold(
      title: '终端会话历史',
      subtitle: providers == null
          ? '已关闭会话的输出归档'
          : '共 ${_entries.length} 条记录',
      children: [
        if (providers == null)
          // 演示数据：仅在没有 providers 时使用。
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                OxListTile(
                  title: 'flutter analyze && flutter test',
                  subtitle: '今天 19:01 · 退出码 0',
                  trailing: const OxBadge(
                    label: '成功',
                    tone: OxBadgeTone.success,
                  ),
                  onTap: () => OxSheet.show<void>(
                    context,
                    title: '输出回放',
                    child: Text(
                      'No issues found! All 33 nodes verified.',
                      style: t.typography.mono,
                    ),
                  ),
                ),
                OxListTile(
                  title: 'docker ps -a',
                  subtitle: '昨天 22:14 · 退出码 0',
                  trailing: const OxBadge(
                    label: '成功',
                    tone: OxBadgeTone.success,
                  ),
                  onTap: () {},
                ),
              ],
            ),
          )
        else if (_entries.isEmpty)
          OxEmptyState(
            title: '暂无终端历史',
            actionHint: '关闭终端会话后，命令与输出会归档到这里。',
            actionLabel: '返回',
            onAction: () => Navigator.of(context).maybePop(),
          )
        else
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final entry in _entries)
                  OxListTile(
                    title: entry.command,
                    subtitle: '${entry.at} · 退出码 ${entry.exitCode}',
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        OxBadge(
                          label: entry.ok ? '成功' : '失败',
                          tone: entry.ok
                              ? OxBadgeTone.success
                              : OxBadgeTone.danger,
                        ),
                        SizedBox(width: sp.xs),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _remove(entry.id),
                          child: Padding(
                            padding: EdgeInsets.all(sp.xs),
                            child: Icon(
                              Icons.close,
                              size: 14,
                              color: t.colors.inkMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    onTap: () => OxSheet.show<void>(
                      context,
                      title: '输出回放',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            entry.command,
                            style: t.typography.mono.copyWith(
                              color: t.colors.accent,
                            ),
                          ),
                          SizedBox(height: sp.sm),
                          Text(
                            entry.output.isEmpty ? '（无输出）' : entry.output,
                            style: t.typography.mono,
                          ),
                          SizedBox(height: sp.md),
                          // 只复制到剪贴板，不在终端里执行：
                          // 历史显示与命令执行必须分开操作。
                          OxButton(
                            label: '复制命令',
                            tone: OxButtonTone.secondary,
                            expanded: true,
                            onPressed: () async {
                              await Clipboard.setData(
                                ClipboardData(text: entry.command),
                              );
                              if (!context.mounted) return;
                              Navigator.of(context).maybePop();
                            },
                          ),
                          SizedBox(height: sp.xs),
                          Text(
                            '只复制到剪贴板，不会自动执行。',
                            style: t.typography.bodyMuted,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
