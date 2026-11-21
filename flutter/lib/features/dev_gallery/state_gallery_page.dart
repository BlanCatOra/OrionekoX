import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class OxStateGalleryPage extends StatefulWidget {
  const OxStateGalleryPage({super.key});

  @override
  State<OxStateGalleryPage> createState() => _OxStateGalleryPageState();
}

class _OxStateGalleryPageState extends State<OxStateGalleryPage> {
  final OxThemeController _themeController = OxThemeController();

  @override
  void dispose() {
    _themeController.dispose();
    super.dispose();
  }

  String _variantLabel(OxThemeVariant v) {
    return switch (v) {
      OxThemeVariant.paperInk => '浅色纸墨',
      OxThemeVariant.obsidianGlass => '深色玻璃',
      OxThemeVariant.terminalMono => '深色终端',
      OxThemeVariant.orreryAstral => '星仪素纸',
    };
  }

  @override
  Widget build(BuildContext context) {
    return OxThemeHost(
      controller: _themeController,
      child: Builder(
        builder: (themedContext) {
          final t = OxThemeScope.of(themedContext);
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
                        OxSegmentedControl<OxThemeVariant>(
                          items: OxThemeVariant.values
                              .map(
                                (variant) => OxSegmentItem<OxThemeVariant>(
                                  value: variant,
                                  label: _variantLabel(variant),
                                ),
                              )
                              .toList(),
                          selectedValue: _themeController.value,
                          onChanged: (variant) =>
                              setState(() => _themeController.select(variant)),
                        ),
                        SizedBox(height: sp.sectionGap),
                        Text('空态（行动邀请）', style: t.typography.sectionTitle),
                        SizedBox(height: sp.sm),
                        OxEmptyState(
                          icon: Icons.smart_toy_outlined,
                          title: '还没有任何 Agent',
                          actionHint: '创建一个带明确指令与工具边界的 Agent 开始第一轮对话。',
                          actionLabel: '新建 Agent',
                          onAction: () {},
                        ),
                        SizedBox(height: sp.sectionGap),
                        Text('错误态（事实与修复路径）', style: t.typography.sectionTitle),
                        SizedBox(height: sp.sm),
                        OxErrorState(
                          whatHappened: '无法连接到局域网推理节点（10.0.2.2:8080）',
                          howToFix: '确认设备处于同一局域网且服务进程正在监听 8080 端口，或在设置中改用 API Key 直连。',
                          retryLabel: '重新检测',
                          onRetry: () {},
                          secondaryLabel: '切换接入方式',
                          onSecondary: () {},
                        ),
                        SizedBox(height: sp.sectionGap),
                        Text('加载态（可测百分比 / 不可测阶段）', style: t.typography.sectionTitle),
                        SizedBox(height: sp.sm),
                        const OxLoadingState(
                          leadingIcon: Icons.archive_outlined,
                          title: '导入本地会话归档',
                          progress: 0.64,
                        ),
                        SizedBox(height: sp.sm),
                        const OxLoadingState(
                          leadingIcon: Icons.sync_rounded,
                          title: '建立容器沙箱连接',
                          stage: '阶段 2/3 · 校验运行时套接字',
                        ),
                        SizedBox(height: sp.xl),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildTopBar(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    return Container(
      height: sp.topBarHeight,
      padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          const OxTopBarBackAction(),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '状态画廊',
                  style: t.typography.topBarTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  'Empty / Error / Loading · ${t.id}',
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
  }
}
