import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class OxComponentGalleryPage extends StatefulWidget {
  const OxComponentGalleryPage({super.key});

  @override
  State<OxComponentGalleryPage> createState() => _OxComponentGalleryPageState();
}

class _OxComponentGalleryPageState extends State<OxComponentGalleryPage> {
  final OxThemeController _themeController = OxThemeController();
  final TextEditingController _inputController = TextEditingController(
    text: 'gemini-2.5-pro',
  );

  @override
  void dispose() {
    _themeController.dispose();
    _inputController.dispose();
    super.dispose();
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
                        _buildThemeSwitcher(t),
                        SizedBox(height: sp.sectionGap),
                        Text('按钮 OxButton', style: t.typography.sectionTitle),
                        SizedBox(height: sp.sm),
                        Wrap(
                          spacing: sp.sm,
                          runSpacing: sp.sm,
                          children: [
                            OxButton(
                              label: '主要操作',
                              icon: Icons.check,
                              onPressed: () {},
                            ),
                            OxButton(
                              label: '次要操作',
                              tone: OxButtonTone.secondary,
                              onPressed: () {},
                            ),
                            OxButton(
                              label: '轻量',
                              tone: OxButtonTone.ghost,
                              onPressed: () {},
                            ),
                            OxButton(
                              label: '危险',
                              tone: OxButtonTone.danger,
                              onPressed: () {},
                            ),
                          ],
                        ),
                        SizedBox(height: sp.sectionGap),
                        Text('徽章 OxBadge', style: t.typography.sectionTitle),
                        SizedBox(height: sp.sm),
                        const Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OxBadge(label: '默认', tone: OxBadgeTone.neutral),
                            OxBadge(label: '已启用', tone: OxBadgeTone.accent),
                            OxBadge(label: '正常', tone: OxBadgeTone.success),
                            OxBadge(label: '待确认', tone: OxBadgeTone.warning),
                            OxBadge(label: '失败', tone: OxBadgeTone.danger),
                          ],
                        ),
                        SizedBox(height: sp.sectionGap),
                        Text('卡片与列表行', style: t.typography.sectionTitle),
                        SizedBox(height: sp.sm),
                        OxCard(
                          padding: EdgeInsets.zero,
                          child: Column(
                            children: [
                              OxListTile(
                                title: '连接配置',
                                subtitle: 'API Key 直连 · 已验证',
                                leading: Icon(Icons.key, size: 18, color: c.accent),
                                trailing: const OxBadge(
                                  label: '在线',
                                  tone: OxBadgeTone.success,
                                ),
                                onTap: () {},
                              ),
                              Divider(color: c.border, height: 1),
                              OxListTile(
                                title: '权限策略',
                                subtitle: '允许读取授权 Workspace 上下文',
                                leading: Icon(Icons.shield_outlined, size: 18, color: c.inkMuted),
                                trailing: Icon(Icons.chevron_right, size: 18, color: c.inkMuted),
                                onTap: () {},
                              ),
                            ],
                          ),
                        ),
                        SizedBox(height: sp.sectionGap),
                        Text('输入框 OxTextField', style: t.typography.sectionTitle),
                        SizedBox(height: sp.sm),
                        OxCard(
                          child: OxTextField(
                            label: '默认模型标识',
                            hint: '输入模型名称',
                            controller: _inputController,
                            mono: true,
                          ),
                        ),
                        SizedBox(height: sp.sectionGap),
                        Text('对话框与弹层', style: t.typography.sectionTitle),
                        SizedBox(height: sp.sm),
                        Wrap(
                          spacing: sp.sm,
                          runSpacing: sp.sm,
                          children: [
                            OxButton(
                              label: '打开确认框',
                              tone: OxButtonTone.secondary,
                              onPressed: () {
                                OxDialog.confirm(
                                  themedContext,
                                  title: '清除本地缓存',
                                  message: '仅清除临时索引，不会删除对话记录与凭据。',
                                  destructive: true,
                                );
                              },
                            ),
                            OxButton(
                              label: '打开底部弹层',
                              tone: OxButtonTone.secondary,
                              onPressed: () {
                                OxSheet.show<void>(
                                  themedContext,
                                  title: '快捷操作',
                                  child: Text(
                                    '弹层圆角、背景与边框全部由当前主题令牌驱动。',
                                    style: t.typography.bodyMuted,
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                        SizedBox(height: sp.sectionGap),
                        Text('骨架屏 OxSkeletonCard', style: t.typography.sectionTitle),
                        SizedBox(height: sp.sm),
                        const OxSkeletonCard(),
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
                  '组件画廊',
                  style: t.typography.topBarTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  'theme: ${t.id}',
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

  Widget _buildThemeSwitcher(OxThemeTokens t) {
    return Wrap(
      spacing: t.spacing.sm,
      runSpacing: t.spacing.sm,
      children: OxThemeVariant.values.map((variant) {
        final selected = _themeController.value == variant;
        return OxButton(
          label: variant.name,
          tone: selected ? OxButtonTone.primary : OxButtonTone.secondary,
          onPressed: () => setState(() => _themeController.select(variant)),
        );
      }).toList(),
    );
  }
}
