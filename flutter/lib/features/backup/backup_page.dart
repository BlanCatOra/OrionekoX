import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_glass/ox_glass.dart';

enum ExportScope { all, selectedAgent, settingsOnly }

class BackupPage extends StatefulWidget {
  const BackupPage({super.key});

  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  ExportScope _scope = ExportScope.all;
  bool _importing = false;
  bool _importDone = false;

  String _scopeLabel(ExportScope s) {
    switch (s) {
      case ExportScope.all:
        return '全部数据';
      case ExportScope.selectedAgent:
        return '指定 Agent';
      case ExportScope.settingsOnly:
        return '仅设置';
    }
  }

  Future<void> _confirmAndImport() async {
    final ok = await OxDialog.confirm(
      context,
      title: '确认执行导入',
      message: '将覆盖 2 个冲突配置，保留本地 14 条新记忆，跳过 1 个缺失原件。',
      confirmLabel: '开始导入',
      destructive: true,
    );
    if (!ok || !mounted) return;
    setState(() {
      _importing = true;
      _importDone = false;
    });
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (!mounted) return;
    setState(() {
      _importing = false;
      _importDone = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;

    return Scaffold(
      backgroundColor: c.canvas,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(t),
            Expanded(
              child: ListView(
                padding: EdgeInsets.all(sp.pageHorizontal),
                children: [
                  OxCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('导出配置与归档', style: t.typography.sectionTitle),
                        SizedBox(height: sp.sm),
                        Wrap(
                          spacing: sp.sm,
                          runSpacing: sp.sm,
                          children: ExportScope.values.map((s) {
                            return OxButton(
                              label: _scopeLabel(s),
                              tone: _scope == s
                                  ? OxButtonTone.primary
                                  : OxButtonTone.secondary,
                              onPressed: () => setState(() => _scope = s),
                            );
                          }).toList(),
                        ),
                        SizedBox(height: sp.md),
                        OxButton(
                          label: '导出为 .oxbak',
                          expanded: true,
                          onPressed: () {},
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: sp.sectionGap),
                  OxCard(
                    highlighted: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('导入前预检报告', style: t.typography.sectionTitle),
                        SizedBox(height: sp.sm),
                        const Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OxBadge(label: '格式 .oxbak v2', tone: OxBadgeTone.success),
                            OxBadge(label: '冲突 2 项', tone: OxBadgeTone.warning),
                            OxBadge(label: '缺失原件 1 项', tone: OxBadgeTone.danger),
                          ],
                        ),
                        SizedBox(height: sp.sm),
                        Text(
                          '• 将覆盖：默认模型超时、快捷键映射\n• 将保留：本地 14 条未同步记忆\n• 缺失项：docs/old_draft.pdf（仅导入索引）',
                          style: t.typography.bodyMuted,
                        ),
                        SizedBox(height: sp.md),
                        if (_importing)
                          const OxLoadingState(
                            title: '正在导入归档',
                            progress: 0.85,
                          )
                        else if (_importDone)
                          const OxBadge(
                            label: '导入完成：已合并 12 项，覆盖 2 项',
                            tone: OxBadgeTone.success,
                          )
                        else
                          OxButton(
                            label: '按预检方案导入',
                            expanded: true,
                            onPressed: _confirmAndImport,
                          ),
                      ],
                    ),
                  ),
                  SizedBox(height: sp.sectionGap),
                  Text('历史备份', style: t.typography.sectionTitle),
                  SizedBox(height: sp.sm),
                  OxCard(
                    padding: EdgeInsets.zero,
                    child: OxListTile(
                      title: 'orionekox_20261113.oxbak',
                      subtitle: '全部数据 · 4.2 MB',
                      trailing: const OxBadge(label: '可恢复'),
                      onTap: _confirmAndImport,
                    ),
                  ),
                  SizedBox(height: sp.xl),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final inner = SizedBox(
      height: sp.topBarHeight,
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '备份与导入导出',
                  style: t.typography.topBarTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '导入前显式预检冲突与覆盖范围',
                  style: t.typography.topBarSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );

    if (t.glass.blurSigma > 0) {
      return OxGlassSurface(
        blurSigma: t.glass.blurSigma,
        saturation: t.glass.saturation,
        borderRadius: BorderRadius.zero,
        tintColor: c.glassTint,
        fallbackColor: c.glassFallback,
        borderColor: c.glassBorder,
        borderWidth: t.glass.borderWidth,
        innerHighlightColor: c.glassHighlight,
        tier: OxGlassBlurTier.live,
        padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
        child: inner,
      );
    }

    return Container(
      padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: inner,
    );
  }
}
