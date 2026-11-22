import 'package:material_ui/material_ui.dart';
import 'package:ox_chat/ox_chat.dart';
import 'package:ox_glass/ox_glass.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

/// Ox 设计系统组件与八类物理动效交互画廊。
///
/// 覆盖语义色彩令牌、核心交互控件与全部八种物理动效原语的实时验证。
class OxComponentGalleryPage extends StatefulWidget {
  const OxComponentGalleryPage({super.key});

  @override
  State<OxComponentGalleryPage> createState() => _OxComponentGalleryPageState();
}

class _OxComponentGalleryPageState extends State<OxComponentGalleryPage> {
  final OxThemeController _themeController = OxThemeController();
  final TextEditingController _inputController = TextEditingController(
    text: 'gemini-4-neon',
  );
  int _liquidTabIdx = 0;
  String _segmentValue = 'standard';
  double _sliderValue = 0.35;
  bool _switchValue = true;
  int? _snappedAnchor;
  int _focusedCardIndex = 1;
  int _counterDemo = 128;
  double _progressDemo = 0.62;
  double _waveDemo = 0.48;
  bool _thinkingExpanded = false;
  String _glassTrackMode = 'static';
  int _detentDemo = 2;
  bool _accordionDemoExpanded = false;
  int _stepperDemo = 4096;

  @override
  void dispose() {
    _themeController.dispose();
    _inputController.dispose();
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
                        _buildThemeSwitcher(t),
                        SizedBox(height: sp.sectionGap),
                        Text('语义色彩令牌', style: t.typography.sectionTitle),
                        SizedBox(height: sp.sm),
                        _buildSemanticTokenSwatches(t),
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
                              onPressed: () => OxToast.show(
                                themedContext,
                                '已触发主要操作',
                                tone: OxToastTone.success,
                              ),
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
                              onPressed: () => OxToast.show(
                                themedContext,
                                '已移除项目',
                                tone: OxToastTone.warning,
                                actionLabel: '撤销',
                                onAction: () {},
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: sp.sectionGap),
                        Text('徽章与状态横幅', style: t.typography.sectionTitle),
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
                        SizedBox(height: sp.sm),
                        const OxStatusBanner(
                          title: '状态可见性示例',
                          message: '所有状态色、表面色与边线均由语义令牌驱动，切换主题即时同步。',
                          tone: OxStatusTone.info,
                        ),
                        SizedBox(height: sp.sectionGap),
                        Text('分段控件、开关与参数滑块', style: t.typography.sectionTitle),
                        SizedBox(height: sp.sm),
                        OxCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              OxSegmentedControl<String>(
                                items: const <OxSegmentItem<String>>[
                                  OxSegmentItem(value: 'compact', label: '紧凑'),
                                  OxSegmentItem(value: 'standard', label: '标准'),
                                  OxSegmentItem(value: 'relaxed', label: '舒展'),
                                ],
                                selectedValue: _segmentValue,
                                onChanged: (v) =>
                                    setState(() => _segmentValue = v),
                              ),
                              SizedBox(height: sp.md),
                              OxParameterSlider(
                                label: '采样温度',
                                value: _sliderValue,
                                min: 0.0,
                                max: 1.0,
                                defaultValue: 0.35,
                                valueLabel: _sliderValue.toStringAsFixed(2),
                                description: '附带说明与一键恢复默认的参数滑块，不暴露裸露数字',
                                lowHint: '严谨 0.0',
                                highHint: '创意 1.0',
                                onChanged: (v) =>
                                    setState(() => _sliderValue = v),
                              ),
                              OxListTile(
                                title: '弹簧胶囊开关',
                                subtitle: _switchValue ? '已开启' : '已关闭',
                                showDivider: false,
                                trailing: OxSwitch(
                                  value: _switchValue,
                                  semanticLabel: '弹簧胶囊开关',
                                  onChanged: (v) =>
                                      setState(() => _switchValue = v),
                                ),
                              ),
                            ],
                          ),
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
                                leading: Icon(
                                  Icons.key,
                                  size: 18,
                                  color: c.brandPrimary,
                                ),
                                trailing: const OxBadge(
                                  label: '在线',
                                  tone: OxBadgeTone.success,
                                ),
                                onTap: () {},
                              ),
                              OxListTile(
                                title: '权限策略',
                                subtitle: '允许读取授权 Workspace 上下文',
                                leading: Icon(
                                  Icons.shield_outlined,
                                  size: 18,
                                  color: c.inkMuted,
                                ),
                                showChevron: true,
                                showDivider: false,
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
                        Text('物理动效套件（8 项）', style: t.typography.sectionTitle),
                        SizedBox(height: sp.sm),
                        _buildPhysicsShowcase(themedContext, t),
                        SizedBox(height: sp.sectionGap),
                        Text('ox_* v0.9 扩展组件库',
                            style: t.typography.sectionTitle),
                        SizedBox(height: sp.sm),
                        _buildLibraryV04Showcase(themedContext, t),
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

  Widget _buildSemanticTokenSwatches(OxThemeTokens t) {
    final c = t.colors;
    final entries = <({String name, Color color})>[
      (name: 'surface.default', color: c.surfaceDefault),
      (name: 'surface.elevated', color: c.surfaceElevated),
      (name: 'surface.tinted', color: c.surfaceTinted),
      (name: 'brand.primary', color: c.brandPrimary),
      (name: 'status.success', color: c.statusSuccess),
      (name: 'status.warning', color: c.statusWarning),
      (name: 'status.error', color: c.statusError),
      (name: 'status.info', color: c.statusInfo),
    ];

    return OxCard(
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: entries.map((e) {
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: c.surfaceMuted,
              borderRadius: t.radius.chipBorderRadius,
              border: Border.all(color: c.borderSubtle),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: e.color,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: c.borderStrong),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  e.name,
                  style: t.typography.mono.copyWith(fontSize: 11),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildPhysicsShowcase(BuildContext context, OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 5. 液态导航指示器
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('液态导航指示器 OxLiquidTabBar', style: t.typography.cardTitle),
              SizedBox(height: sp.xs),
              Text('切换时沿运动方向拉伸 40% 并带约 8% 弹簧回弹。', style: t.typography.bodyMuted),
              SizedBox(height: sp.sm),
              OxLiquidTabBar(
                items: const <OxLiquidTabItem>[
                  OxLiquidTabItem(label: '对话', icon: Icons.chat_bubble_outline),
                  OxLiquidTabItem(label: '终端', icon: Icons.terminal),
                  OxLiquidTabItem(label: '应用', icon: Icons.widgets_outlined),
                  OxLiquidTabItem(label: '设置', icon: Icons.tune),
                ],
                selectedIndex: _liquidTabIdx,
                onSelected: (i) => setState(() => _liquidTabIdx = i),
                backgroundColor: c.surfaceMuted,
                borderColor: c.borderDefault,
                indicatorColor: c.surfaceElevated,
                indicatorBorderColor: c.brandPrimary.withValues(alpha: 0.30),
                activeColor: c.brandPrimary,
                inactiveColor: c.inkMuted,
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),

        // 1. 磁吸吸附 + 2. 速度形变
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('磁吸吸附 & 速度形变', style: t.typography.cardTitle),
              SizedBox(height: sp.xs),
              Text(
                _snappedAnchor == null
                    ? '拖动方块靠近三个圆点自动磁吸；拖动下方卡片体验速度拉伸。'
                    : '已磁吸至锚点 #${_snappedAnchor! + 1}',
                style: t.typography.bodyMuted,
              ),
              SizedBox(height: sp.sm),
              Container(
                width: double.infinity,
                height: 86,
                decoration: BoxDecoration(
                  color: c.surfaceMuted,
                  borderRadius: t.radius.controlBorderRadius,
                  border: Border.all(color: c.borderSubtle),
                ),
                child: Stack(
                  children: [
                    for (final pt in const <Offset>[
                      Offset(36, 22),
                      Offset(132, 22),
                      Offset(228, 22),
                    ])
                      Positioned(
                        left: pt.dx + 14,
                        top: pt.dy + 14,
                        child: Container(
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: c.brandPrimary.withValues(alpha: 0.55),
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                    OxMagneticSnap(
                      anchors: const <Offset>[
                        Offset(36, 22),
                        Offset(132, 22),
                        Offset(228, 22),
                      ],
                      initialOffset: const Offset(36, 22),
                      bounds: const Rect.fromLTWH(4, 4, 260, 44),
                      onSnapped: (idx) => setState(() => _snappedAnchor = idx),
                      child: Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: c.brandPrimary,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.drag_indicator,
                          size: 18,
                          color: c.accentOn,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(height: sp.sm),
              OxVelocityDeform(
                child: Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(sp.md),
                  decoration: BoxDecoration(
                    color: c.surfaceTinted,
                    borderRadius: t.radius.controlBorderRadius,
                    border: Border.all(
                      color: c.brandPrimary.withValues(alpha: 0.30),
                    ),
                  ),
                  child: Text(
                    '按住并快速拖滑：随速度产生方向拉伸（上限 20%），松手弹簧回原',
                    style: t.typography.body.copyWith(
                      fontSize: 13,
                      color: c.accentInk,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),

        // 3. 分层视差 + 6. 原位展开 + 7. 跟手转场
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('分层视差 · 原位展开 · 跟手转场', style: t.typography.cardTitle),
              SizedBox(height: sp.sm),
              OxLayeredParallax(
                backLayer: Container(
                  height: 92,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: <Color>[c.surfaceMuted, c.surfaceTinted],
                    ),
                  ),
                ),
                midLayer: SizedBox(
                  height: 92,
                  width: double.infinity,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 22),
                      child: Icon(
                        Icons.layers_outlined,
                        size: 46,
                        color: c.brandPrimary.withValues(alpha: 0.22),
                      ),
                    ),
                  ),
                ),
                frontLayer: Container(
                  height: 92,
                  padding: EdgeInsets.all(sp.md),
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '在卡片上滑动手指：后层 0.3x / 中层 0.6x / 前层 1.0x 实时视差',
                    style: t.typography.body.copyWith(fontSize: 13),
                  ),
                ),
              ),
              SizedBox(height: sp.md),
              Row(
                children: [
                  const OxExpandableImage(
                    title: '原位展开样例',
                    subtitle: '点击自原位铺满全屏，关闭缩回原位',
                    width: 126,
                    height: 76,
                  ),
                  SizedBox(width: sp.md),
                  Expanded(
                    child: OxButton(
                      label: '测试跟手转场路由',
                      tone: OxButtonTone.tintedCapsule,
                      onPressed: () {
                        Navigator.of(context).push(
                          OxSwipeBackRoute<void>(
                            builder: (_) => const _SwipeBackDemoPage(),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),

        // 4. 滚动聚焦缩放
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '滚动聚焦缩放（当前聚焦 #${_focusedCardIndex + 1}）',
                style: t.typography.cardTitle,
              ),
              SizedBox(height: sp.sm),
              OxScrollFocusStrip(
                itemCount: 4,
                initialIndex: _focusedCardIndex,
                height: 96,
                onSelectedChanged: (i) =>
                    setState(() => _focusedCardIndex = i),
                itemBuilder: (ctx, index, focus) {
                  return Container(
                    width: double.infinity,
                    margin: const EdgeInsets.symmetric(horizontal: 6),
                    padding: EdgeInsets.all(sp.md),
                    decoration: BoxDecoration(
                      color: focus > 0.6 ? c.surfaceTinted : c.surfaceMuted,
                      borderRadius: t.radius.cardBorderRadius,
                      border: Border.all(
                        color: focus > 0.6
                            ? c.brandPrimary.withValues(alpha: 0.45)
                            : c.borderDefault,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('方案卡片 ${index + 1}', style: t.typography.cardTitle),
                        Text(
                          '缩放 ${(0.85 + 0.15 * focus).toStringAsFixed(2)}x',
                          style: t.typography.mono.copyWith(fontSize: 11.5),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),

        // 8. 物理碰撞画布
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('物理碰撞气泡画布 OxCollisionCanvas', style: t.typography.cardTitle),
              SizedBox(height: sp.xs),
              Text(
                '拖动大气泡撞击小气泡：不可穿透、按尺寸质量比推挤，停稳后保持新位置。',
                style: t.typography.bodyMuted,
              ),
              SizedBox(height: sp.sm),
              Container(
                decoration: BoxDecoration(
                  color: c.surfaceMuted,
                  borderRadius: t.radius.controlBorderRadius,
                  border: Border.all(color: c.borderSubtle),
                ),
                child: OxCollisionCanvas(
                  height: 156,
                  initialNodes: <OxCollisionNode>[
                    OxCollisionNode(
                      id: 'heavy',
                      label: '大',
                      radius: 30,
                      position: const Offset(72, 78),
                    ),
                    OxCollisionNode(
                      id: 'mid',
                      label: '中',
                      radius: 22,
                      position: const Offset(152, 64),
                    ),
                    OxCollisionNode(
                      id: 'light',
                      label: '小',
                      radius: 17,
                      position: const Offset(214, 92),
                    ),
                  ],
                  nodeBuilder: (ctx, node, dragging) {
                    return DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: dragging ? c.brandPrimary : c.surfaceElevated,
                        border: Border.all(
                          color: c.brandPrimary.withValues(alpha: 0.55),
                          width: dragging ? 1.8 : 1.0,
                        ),
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: c.shadowColor,
                            blurRadius: dragging ? 14 : 6,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Center(
                        child: Text(
                          node.label,
                          style: t.typography.label.copyWith(
                            color: dragging ? c.accentOn : c.contentPrimary,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLibraryV04Showcase(BuildContext context, OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    const sampleDiff = '''
@@ -4,3 +4,3 @@
 final tier = OxGlassBlurTier.staticBlur;
-final opacity = 0.45;
+final opacity = 0.88;''';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // ox_glass: OxSpotlightSurface + OxGlassPill + OxAdaptiveCardShell + OxGlassHeaderBar
        OxSpotlightSurface(
          glowColor: t.brightness == Brightness.dark
              ? c.accentInk.withValues(alpha: 0.16)
              : c.brandPrimary.withValues(alpha: 0.08),
          borderRadius: t.radius.cardBorderRadius,
          enabled: OxMotionScope.of(context).physicsEnabled,
          child: OxAdaptiveCardShell(
            backgroundColor: c.surface,
            borderColor: c.borderDefault,
            rimHighlightColor: c.rimHighlight,
            shadowColor: c.shadowColor,
            outerRadius: t.radius.cardBorderRadius.topLeft.x,
            paperNoiseOpacity: t.brightness == Brightness.light ? 0.035 : 0.0,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('ox_glass · 聚光表面、悬浮胶囊与毛玻璃顶栏', style: t.typography.cardTitle),
                SizedBox(height: sp.xs),
                Text(
                  '手指滑过卡片投射低饱和径向光晕；内置同心圆角推导与安全模糊回退。',
                  style: t.typography.bodyMuted,
                ),
                SizedBox(height: sp.sm),
                ClipRRect(
                  borderRadius: t.radius.controlBorderRadius,
                  child: OxGlassHeaderBar(
                    title: '毛玻璃顶栏预览',
                    subtitle: 'OxGlassHeaderBar · staticBlur',
                    height: 48,
                    horizontalPadding: 12,
                    tintColor: c.actionSurface,
                    fallbackColor: c.surfaceSubtle,
                    borderColor: c.borderDefault,
                    titleStyle: t.typography.cardTitle.copyWith(fontSize: 14),
                    subtitleStyle: t.typography.topBarSubtitle,
                    trailing: const OxBadge(label: 'v0.9', tone: OxBadgeTone.accent),
                  ),
                ),
                SizedBox(height: sp.sm),
                OxGlassSegmentedTrack<String>(
                  options: const <OxGlassSegmentOption<String>>[
                    OxGlassSegmentOption(
                      value: 'static',
                      label: '静态磨砂',
                      icon: Icons.layers_outlined,
                    ),
                    OxGlassSegmentOption(
                      value: 'live',
                      label: '实时流光',
                      icon: Icons.blur_on_rounded,
                    ),
                    OxGlassSegmentOption(
                      value: 'matte',
                      label: '棉纸哑光',
                      icon: Icons.auto_stories_outlined,
                    ),
                  ],
                  selectedValue: _glassTrackMode,
                  trackTint: c.surfaceSubtle,
                  trackFallbackColor: c.surfaceSubtle,
                  trackBorderColor: c.borderDefault,
                  activePillColor: c.surfaceElevated,
                  activePillBorderColor: c.borderDefault,
                  activeTextColor: c.contentPrimary,
                  inactiveTextColor: c.contentSecondary,
                  reduceMotion: OxMotionScope.of(context).isReduced,
                  onChanged: (next) => setState(() => _glassTrackMode = next),
                ),
                SizedBox(height: sp.sm),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    OxGlassPill(
                      label: 'Ox 助手 · gpt-6.2-sol',
                      dotColor: c.statusSuccess,
                      trailingIcon: Icons.keyboard_arrow_down_rounded,
                      tintColor: c.glassTint,
                      fallbackColor: c.glassFallback,
                      borderColor: c.glassBorder,
                      highlightColor: c.glassHighlight,
                      foregroundColor: c.contentPrimary,
                      labelStyle: t.typography.label,
                      onTap: () => OxToast.show(context, '已点击毛玻璃状态胶囊'),
                    ),
                    OxGlassPill(
                      label: '本地 PTY 就绪',
                      leadingIcon: Icons.terminal_rounded,
                      tintColor: c.surfaceSubtle,
                      fallbackColor: c.surfaceSubtle,
                      borderColor: c.borderDefault,
                      highlightColor: c.rimHighlight,
                      foregroundColor: c.contentPrimary,
                      labelStyle: t.typography.label,
                    ),
                  ],
                ),
                SizedBox(height: sp.sm),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: OxGlassMetricTile(
                        eyebrow: 'CONTRAST',
                        value: '16.4:1',
                        caption: 'WCAG AAA 达标',
                        leadingIcon: Icons.verified_outlined,
                        backgroundColor: c.surfaceSubtle,
                        foregroundColor: c.contentPrimary,
                        mutedColor: c.contentSecondary,
                        accentColor: c.brandPrimary,
                        eyebrowStyle: t.typography.mono.copyWith(fontSize: 10),
                        isDark: t.brightness == Brightness.dark,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OxGlassMetricTile(
                        eyebrow: 'LIBRARIES',
                        value: 'v0.9.0',
                        caption: '三库全量就绪',
                        leadingIcon: Icons.widgets_outlined,
                        backgroundColor: c.surfaceSubtle,
                        foregroundColor: c.contentPrimary,
                        mutedColor: c.contentSecondary,
                        accentColor: c.brandPrimary,
                        eyebrowStyle: t.typography.mono.copyWith(fontSize: 10),
                        isDark: t.brightness == Brightness.dark,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: sp.md),

        // ox_motion: OxInteractivePhysicsCard + OxSpringCounter + OxSpringProgressBar + OxWaveformScrubBar
        OxInteractivePhysicsCard(
          onTap: () => setState(() {
            _counterDemo += 12;
            _progressDemo = _progressDemo >= 0.92 ? 0.24 : _progressDemo + 0.18;
          }),
          child: OxCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        'ox_motion · 触感与弹簧',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.typography.cardTitle,
                      ),
                    ),
                    OxSpringBadge(
                      label: '${(_counterDemo - 128) ~/ 12} 次脉冲',
                      dotColor: c.statusSuccess,
                      backgroundColor: c.surfaceSubtle,
                      foregroundColor: c.contentPrimary,
                      borderColor: c.borderDefault,
                      textStyle: t.typography.mono.copyWith(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 6),
                    OxSpringCounter(
                      value: _counterDemo.toDouble(),
                      formatter: (v) => '${v.round()} tok',
                      style: t.typography.mono.copyWith(
                        fontWeight: FontWeight.w700,
                        color: c.accentInk,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: sp.xs),
                Text(
                  '轻点卡片体验三维倾角按压、弹簧数字递增与 6 段刻度进度条。',
                  style: t.typography.bodyMuted,
                ),
                SizedBox(height: sp.sm),
                OxSpringProgressBar(
                  value: _progressDemo,
                  trackColor: c.surfaceMuted,
                  fillColor: c.brandPrimary,
                  segments: 6,
                ),
                SizedBox(height: sp.md),
                OxWaveformScrubBar(
                  amplitudes: const <double>[
                    0.32, 0.78, 0.54, 0.92, 0.44, 0.68,
                    0.36, 0.85, 0.62, 0.74, 0.48, 0.82,
                  ],
                  progress: _waveDemo,
                  activeColor: c.contentPrimary,
                  inactiveColor: c.contentSecondary.withValues(alpha: 0.32),
                  groupCount: 3,
                  onChanged: (v) => setState(() => _waveDemo = v),
                ),
                SizedBox(height: sp.md),
                OxTactileDetentBar(
                  steps: const <String>['0.5x', '0.8x', '1.0x', '1.2x', '1.5x'],
                  selectedIndex: _detentDemo,
                  activeColor: c.brandPrimary,
                  trackColor: c.surfaceMuted,
                  tickColor: c.contentSecondary.withValues(alpha: 0.65),
                  thumbColor: c.brandPrimary,
                  semanticLabel: '棘轮动效倍率演示',
                  onChanged: (idx) => setState(() => _detentDemo = idx),
                ),
                SizedBox(height: sp.sm),
                OxMaterialBevelFrame(
                  backgroundColor: c.surfaceSubtle,
                  borderRadius: 11,
                  isDark: t.brightness == Brightness.dark,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '弹簧步进器',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.typography.label.copyWith(
                                fontSize: 12.8,
                                fontWeight: FontWeight.w600,
                                color: c.contentPrimary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '倒角光学框 · ±1024',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.typography.bodyMuted.copyWith(
                                fontSize: 11.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      OxSpringStepper(
                        value: _stepperDemo,
                        min: 1024,
                        max: 8192,
                        step: 1024,
                        formatValue: (v) => '$v tok',
                        surfaceColor: c.surfaceMuted,
                        buttonColor: c.surfaceElevated,
                        borderColor: c.borderDefault,
                        foregroundColor: c.contentPrimary,
                        accentColor: c.brandPrimary,
                        disabledColor: c.contentSecondary.withValues(alpha: 0.35),
                        valueStyle: t.typography.mono.copyWith(
                          fontSize: 11.8,
                          fontWeight: FontWeight.w600,
                        ),
                        minValueWidth: 70,
                        onChanged: (v) => setState(() => _stepperDemo = v),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: sp.xs),
                Container(
                  decoration: BoxDecoration(
                    color: c.surfaceSubtle,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: c.borderDefault, width: 0.8),
                  ),
                  child: OxElasticAccordion(
                    title: '弹性折叠面板 OxElasticAccordion',
                    expanded: _accordionDemoExpanded,
                    onToggle: () => setState(
                      () => _accordionDemoExpanded = !_accordionDemoExpanded,
                    ),
                    titleStyle: t.typography.label.copyWith(
                      fontSize: 13.0,
                      fontWeight: FontWeight.w600,
                      color: c.contentPrimary,
                    ),
                    chevronColor: c.contentSecondary,
                    dividerColor: c.borderSubtle,
                    body: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        '基于 OxAnimatedSize 安全过渡与旋转箭头，减弱动效模式零异常。',
                        style: t.typography.bodyMuted,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        SizedBox(height: sp.md),

        // ox_chat: OxThinkingAccordion + OxToolCallBadge + OxCitationStrip + OxCodeDiffView + OxMessageActionBar
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text('ox_chat · 工具时间轴、差异与排版',
                  style: t.typography.cardTitle),
              SizedBox(height: sp.sm),
              OxStreamingStatusPill(
                statusLabel: '正在推理与检索',
                metricLabel: '1.2s · 46 tok/s',
                backgroundColor: c.surfaceSubtle,
                borderColor: c.borderDefault,
                accentColor: c.brandPrimary,
                textColor: c.contentPrimary,
                mutedColor: c.contentSecondary,
                labelStyle: t.typography.label,
                monoStyle: t.typography.mono,
                onStop: () => OxToast.show(context, '已请求暂停流式输出'),
              ),
              SizedBox(height: sp.sm),
              OxToolTimeline(
                steps: const <OxToolTimelineStep>[
                  OxToolTimelineStep(
                    id: 'demo_1',
                    toolName: 'sqlite_fts_query',
                    status: OxToolTimelineStatus.success,
                    summary: '检索本地 FTS5 记忆索引',
                    detail: 'hits=4 · rank=0.94 · local-only',
                    durationMs: 18,
                  ),
                  OxToolTimelineStep(
                    id: 'demo_2',
                    toolName: 'workspace_reader',
                    status: OxToolTimelineStatus.running,
                    summary: '核对四套主题对比度令牌',
                  ),
                ],
                surfaceColor: c.surfaceSubtle,
                borderColor: c.borderDefault,
                textColor: c.contentPrimary,
                mutedColor: c.contentSecondary,
                accentColor: c.brandPrimary,
                successColor: c.statusSuccess,
                errorColor: c.statusError,
                warningColor: c.statusWarning,
                titleStyle: t.typography.label,
                monoStyle: t.typography.mono,
              ),
              SizedBox(height: sp.sm),
              OxThinkingAccordion(
                content: '1. 检索本地 SQLite FTS5 记忆索引\n2. 核对 4 套主题 WCAG AA 对比度令牌',
                expanded: _thinkingExpanded,
                durationLabel: '1.2s',
                onToggle: () =>
                    setState(() => _thinkingExpanded = !_thinkingExpanded),
                surfaceColor: c.surfaceSubtle,
                borderColor: c.borderDefault,
                accentColor: c.brandPrimary,
                headerTextStyle: t.typography.label,
                bodyTextStyle: t.typography.bodyMuted,
              ),
              SizedBox(height: sp.sm),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  OxToolCallBadge(
                    name: 'workspace_reader',
                    state: OxToolCallState.success,
                    durationMs: 42,
                    backgroundColor: c.surfaceSubtle,
                    borderColor: c.borderDefault,
                    foregroundColor: c.contentPrimary,
                    accentColor: c.brandPrimary,
                    successColor: c.statusSuccess,
                    errorColor: c.statusError,
                    mutedColor: c.contentSecondary,
                    labelStyle: t.typography.label,
                    monoStyle: t.typography.mono,
                  ),
                  OxToolCallBadge(
                    name: 'sqlite_fts_query',
                    state: OxToolCallState.running,
                    backgroundColor: c.surfaceSubtle,
                    borderColor: c.borderDefault,
                    foregroundColor: c.contentPrimary,
                    accentColor: c.brandPrimary,
                    successColor: c.statusSuccess,
                    errorColor: c.statusError,
                    mutedColor: c.contentSecondary,
                    labelStyle: t.typography.label,
                    monoStyle: t.typography.mono,
                  ),
                ],
              ),
              SizedBox(height: sp.sm),
              OxCitationStrip(
                heading: '引用事实源',
                items: const <OxCitationItem>[
                  OxCitationItem(
                    index: 1,
                    title: 'material_ui 导入规范',
                    confidence: 0.98,
                  ),
                  OxCitationItem(
                    index: 2,
                    title: '旧版模糊草稿',
                    confidence: 0.45,
                    stale: true,
                  ),
                ],
                backgroundColor: c.surfaceSubtle,
                borderColor: c.borderDefault,
                indexBgColor: c.accentSoft,
                indexFgColor: c.accentInk,
                textColor: c.contentPrimary,
                mutedColor: c.contentSecondary,
                warningColor: c.statusWarning,
                labelStyle: t.typography.label,
                monoStyle: t.typography.mono,
              ),
              SizedBox(height: sp.sm),
              OxCodeDiffView.fromUnified(
                sampleDiff,
                fileLabel: 'ox_glass_surface.dart',
                palette: OxCodeDiffPalette.resolve(
                  themeId: t.id,
                  brightness: t.brightness,
                ),
              ),
              SizedBox(height: sp.sm),
              OxCodeBlockCard(
                code:
                    '{\n  "library": "ox_v0.9.0",\n  "bevelRim": true,\n  "step": $_stepperDemo\n}',
                language: 'json',
                title: 'instrument_config.json',
                surfaceColor: c.surfaceSubtle,
                headerColor: c.surfaceMuted,
                borderColor: c.borderDefault,
                mutedColor: c.contentSecondary,
                copyBadgeBg: c.contentPrimary,
                copyBadgeFg: c.surface,
                successColor: c.statusSuccess,
                monoStyle: t.typography.mono,
                labelStyle: t.typography.label,
                palette: OxSyntaxPalette.resolve(
                  brightness: t.brightness,
                  themeId: t.id,
                ),
              ),
              SizedBox(height: sp.sm),
              OxQuoteBanner(
                author: 'Ox 助手 · 引用条',
                metaLabel: 'v0.9.0',
                excerpt: '所有核心交互与四套主题已通过窄屏大字零溢出与对比度校验。',
                surfaceColor: c.surfaceSubtle,
                borderColor: c.borderDefault,
                accentColor: c.brandPrimary,
                textColor: c.contentPrimary,
                mutedColor: c.contentSecondary,
                labelStyle: t.typography.label,
                bodyStyle: t.typography.body.copyWith(fontSize: 13.0),
              ),
              SizedBox(height: sp.sm),
              OxMessageActionBar(
                textToCopy: 'ox_chat v0.9.0 组件验证通过。',
                timestampLabel: '07:45',
                metaLabel: 'gpt-6.2-sol',
                foregroundColor: c.contentSecondary,
                successColor: c.statusSuccess,
                badgeBackgroundColor: c.contentPrimary,
                badgeTextColor: c.surface,
                labelStyle: t.typography.label,
                monoStyle: t.typography.mono,
                actions: <OxMessageQuickAction>[
                  OxMessageQuickAction(
                    icon: Icons.format_quote_rounded,
                    label: '引用',
                    onTap: () => OxToast.show(context, '已插入引用片段'),
                  ),
                ],
              ),
              SizedBox(height: sp.md),
              OxEditorialMarkdown(
                text: '''### 书刊排版与语法高亮

> [!TIP]
> 本地优先存储，四套主题自动切换配色板。

| 组件库 | 版本 | 状态 |
| --- | --- | --- |
| ox_motion | 0.9.0 | 已验证 |
| ox_glass | 0.9.0 | 已验证 |
| ox_chat | 0.9.0 | 已验证 |

```dart
final tier = OxGlassBlurTier.staticBlur;
final ratio = 16.4; // WCAG AAA
```''',
                theme: OxEditorialMarkdownTheme(
                  bodyStyle: (t.typography.bodyReading ?? t.typography.body)
                      .copyWith(fontSize: 14.5),
                  monoStyle: t.typography.mono,
                  codeBg: c.surfaceSubtle,
                  codeFg: c.contentPrimary,
                  borderColor: c.borderDefault,
                  mutedColor: c.contentSecondary,
                  accentColor: c.brandPrimary,
                  copyBadgeBg: c.contentPrimary,
                  copyBadgeFg: c.surface,
                  successColor: c.statusSuccess,
                  syntaxPalette: OxSyntaxPalette.resolve(
                    brightness: t.brightness,
                    themeId: t.id,
                  ),
                ),
              ),
              SizedBox(height: sp.md),
              OxComposerCapsule(
                tier: OxGlassBlurTier.staticBlur,
                tintColor: c.glassTint,
                fallbackColor: c.surfaceSubtle,
                borderColor: c.glassBorder,
                dividerColor: c.borderDefault,
                innerHighlightColor: c.glassHighlight,
                leading: Icon(
                  Icons.add_rounded,
                  size: 18,
                  color: c.contentPrimary,
                ),
                modeChip: Text(
                  '对话 ▾',
                  style: t.typography.label.copyWith(
                    color: c.contentPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                input: Text(
                  '悬浮毛玻璃输入胶囊 OxComposerCapsule…',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.typography.bodyMuted.copyWith(fontSize: 13),
                ),
                trailing: Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: c.brandPrimary,
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.arrow_upward_rounded,
                    size: 16,
                    color: c.accentOn,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTopBar(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    return Container(
      height: sp.topBarHeight,
      padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
      decoration: BoxDecoration(
        color: c.actionSurface,
        border: Border(bottom: BorderSide(color: c.borderDefault)),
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
    return OxSegmentedControl<OxThemeVariant>(
      items: OxThemeVariant.values
          .map(
            (variant) => OxSegmentItem<OxThemeVariant>(
              value: variant,
              label: _variantLabel(variant),
            ),
          )
          .toList(),
      selectedValue: _themeController.value,
      onChanged: (variant) => setState(() => _themeController.select(variant)),
    );
  }
}

class _SwipeBackDemoPage extends StatelessWidget {
  const _SwipeBackDemoPage();

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return Scaffold(
      backgroundColor: t.colors.canvas,
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.all(t.spacing.pageHorizontal),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const OxTopBarBackAction(),
                  Text('跟手转场演示页', style: t.typography.topBarTitle),
                ],
              ),
              SizedBox(height: t.spacing.lg),
              const OxStatusBanner(
                title: '从屏幕左边缘向右滑动',
                message: '位移严格 1:1 跟随手指；松手超过 50% 宽度或速度超过 500 dp/s 即返回，否则以阻尼 0.7 弹簧弹回原位。',
                tone: OxStatusTone.info,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
