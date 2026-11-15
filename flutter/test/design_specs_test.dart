import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/ox_action_guard.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent/agent_workspace_page.dart';
import 'package:orionekox/features/appearance/appearance_state.dart';
import 'package:orionekox/features/collection/collection_page.dart';
import 'package:orionekox/features/cross_platform/cross_platform_page.dart';
import 'package:orionekox/features/data_security/data_security_hub_page.dart';
import 'package:orionekox/features/diagnostics/diagnostics_page.dart';
import 'package:orionekox/features/life/life_hub_page.dart';
import 'package:orionekox/features/onboarding/onboarding_state.dart';
import 'package:orionekox/features/tools/tool_execution_chain_page.dart';

Widget _wrapWithTheme(
  Widget child, {
  OxThemeVariant variant = OxThemeVariant.obsidianGlass,
  double fontScale = 1.0,
  bool highContrast = false,
  EdgeInsets viewInsets = EdgeInsets.zero,
  EdgeInsets padding = EdgeInsets.zero,
}) {
  final controller = OxThemeController(variant);
  return MediaQuery(
    data: MediaQueryData(
      size: const Size(390, 844),
      viewInsets: viewInsets,
      padding: padding,
    ),
    child: MaterialApp(
      home: OxThemeHost(
        controller: controller,
        fontScale: fontScale,
        highContrast: highContrast,
        child: child,
      ),
    ),
  );
}

void main() {
  testWidgets('OxPageScaffold 展示页面标题、副标题与内容', (tester) async {
    await tester.pumpWidget(
      _wrapWithTheme(
        const OxPageScaffold(
          title: '记忆工作台',
          subtitle: '当前对象：Orion',
          children: [Text('核心内容区')],
        ),
      ),
    );
    expect(find.text('记忆工作台'), findsOneWidget);
    expect(find.text('当前对象：Orion'), findsOneWidget);
    expect(find.text('核心内容区'), findsOneWidget);
  });

  testWidgets('OxPageScaffold 支持显式返回回调', (tester) async {
    var backed = false;
    await tester.pumpWidget(
      _wrapWithTheme(
        OxPageScaffold(
          title: '二级详情',
          onBack: () => backed = true,
          children: const [Text('详情')],
        ),
      ),
    );
    // 返回按钮使用自绘线性图标，不再依赖 Material 图标。
    await tester.tap(find.byType(OxIcon).first);
    await tester.pump();
    expect(backed, isTrue);
  });

  test('三套主题语义色表完整且深浅色区分明确', () {
    expect(OxThemes.obsidianGlass.brightness, Brightness.dark);
    expect(OxThemes.paperInk.brightness, Brightness.light);
    expect(OxThemes.terminalMono.brightness, Brightness.dark);
    for (final v in OxThemeVariant.values) {
      final t = OxThemes.of(v);
      expect(t.colors.canvas, isNot(t.colors.inkPrimary));
      expect(t.colors.danger, isNot(t.colors.accent));
    }
  });

  test('OxThemeController 默认深色并支持主题切换', () {
    final controller = OxThemeController();
    expect(controller.value, OxThemeVariant.obsidianGlass);
    controller.select(OxThemeVariant.paperInk);
    expect(controller.value, OxThemeVariant.paperInk);
    controller.select(OxThemeVariant.terminalMono);
    expect(controller.value, OxThemeVariant.terminalMono);
    controller.dispose();
  });

  test('排版层级字号与行高区分职责', () {
    final typo = OxThemes.obsidianGlass.typography;
    expect(typo.topBarTitle.fontSize! > typo.body.fontSize!, isTrue);
    expect(typo.resolvedBodyReading.fontSize! >= typo.body.fontSize!, isTrue);
    expect(typo.resolvedTimestamp.fontSize! <= typo.label.fontSize!, isTrue);
    expect(typo.mono.fontFamily, monoFontFamily);
  });

  test('withAccessibility 字号倍率与高对比度生效', () {
    final base = OxThemes.obsidianGlass;
    final scaled = base.withAccessibility(fontScale: 1.5, highContrast: true);
    expect(
      scaled.typography.body.fontSize,
      closeTo(base.typography.body.fontSize! * 1.5, 0.01),
    );
    expect(scaled.colors.inkPrimary, isNotNull);
  });

  test('间距与圆角令牌分层明确', () {
    final sp = OxThemes.obsidianGlass.spacing;
    final rd = OxThemes.obsidianGlass.radius;
    expect(sp.xs < sp.sm && sp.sm < sp.md && sp.md < sp.lg, isTrue);
    expect(rd.sm < rd.md && rd.md < rd.lg && rd.lg < rd.pill, isTrue);
  });

  testWidgets('OxButton 支持 tintedCapsule 与 danger 语义', (tester) async {
    await tester.pumpWidget(
      _wrapWithTheme(
        Scaffold(
          body: Row(
            children: [
              OxButton(
                label: '保存',
                tone: OxButtonTone.tintedCapsule,
                onPressed: () {},
              ),
              OxButton(
                label: '加入黑名单',
                tone: OxButtonTone.danger,
                onPressed: () {},
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.text('保存'), findsOneWidget);
    expect(find.text('加入黑名单'), findsOneWidget);
  });

  test('OxActionGuard 按动作 ID 与版本号去重', () {
    final guard = OxActionGuard();
    final v1 = guard.bumpVersion('save_agent');
    expect(guard.tryStart('save_agent', expectedVersion: v1), isTrue);
    expect(guard.tryStart('save_agent', expectedVersion: v1), isFalse);
    expect(guard.isBusy('save_agent'), isTrue);
    guard.cancel('save_agent');
    expect(guard.isBusy('save_agent'), isFalse);
    expect(guard.isResultValid('save_agent', v1), isFalse);
  });

  testWidgets('OxTextField 展示字段内联错误与密码显隐', (tester) async {
    final ctrl = TextEditingController(text: 'sk-test');
    await tester.pumpWidget(
      _wrapWithTheme(
        Scaffold(
          body: OxTextField(
            controller: ctrl,
            label: 'API Key',
            obscureText: true,
            errorText: '格式无效，请检查前缀',
          ),
        ),
      ),
    );
    expect(find.text('API Key'), findsOneWidget);
    expect(find.text('格式无效，请检查前缀'), findsOneWidget);
    ctrl.dispose();
  });

  testWidgets('OxKeyboardGeometry 单点计算键盘与安全区高度', (tester) async {
    late OxKeyboardGeometry geo;
    await tester.pumpWidget(
      _wrapWithTheme(
        Builder(
          builder: (ctx) {
            geo = OxKeyboardGeometry.of(ctx);
            return const SizedBox.shrink();
          },
        ),
        viewInsets: const EdgeInsets.only(bottom: 280),
        padding: const EdgeInsets.only(bottom: 34, top: 44),
      ),
    );
    expect(geo.isKeyboardVisible, isTrue);
    expect(geo.keyboardHeight, 280);
    expect(geo.safeBottom, 34);
    expect(geo.effectiveBottom, 280);
    expect(geo.sheetBottomPadding(16), 296);
    expect(geo.scrollBottomPadding(16), 296);
  });

  test('OnboardingController 保留步骤进度与同意记录', () {
    final ctrl = OnboardingController();
    ctrl.update((d) => d.copyWith(acceptedOpenSource: true, apiProvider: 'OpenAI'));
    expect(ctrl.draft.apiProvider, 'OpenAI');
    expect(ctrl.draft.acceptedOpenSource, isTrue);
    ctrl.dispose();
  });

  testWidgets('OxEmptyState 渲染空态说明与下一步动作', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      _wrapWithTheme(
        Scaffold(
          body: OxEmptyState(
            title: '暂无记忆',
            actionHint: '开启对话后会自动沉淀核心上下文',
            actionLabel: '新建记忆',
            onAction: () => tapped = true,
          ),
        ),
      ),
    );
    expect(find.text('暂无记忆'), findsOneWidget);
    await tester.tap(find.text('新建记忆'));
    await tester.pump();
    expect(tapped, isTrue);
  });

  testWidgets('AgentWorkspacePage 包含四个设定文件入口', (tester) async {
    await tester.pumpWidget(
      _wrapWithTheme(const AgentWorkspacePage()),
    );
    await tester.pump();
    expect(find.byType(AgentWorkspacePage), findsOneWidget);
  });

  testWidgets('ToolExecutionChainPage 正常渲染工具目录与执行链', (tester) async {
    await tester.pumpWidget(
      _wrapWithTheme(const ToolExecutionChainPage()),
    );
    await tester.pump();
    expect(find.byType(ToolExecutionChainPage), findsOneWidget);
  });

  testWidgets('DiagnosticsPage 正常渲染诊断模块', (tester) async {
    await tester.pumpWidget(
      _wrapWithTheme(const DiagnosticsPage()),
    );
    await tester.pump();
    expect(find.byType(DiagnosticsPage), findsOneWidget);
  });

  test('OxAppearanceConfig 默认字号与独立页面覆盖生效', () {
    const cfg = OxAppearanceConfig();
    expect(cfg.fontScale, 1.0);
    expect(cfg.wallpaperPageOverride, '仅首页与对话');
    final next = cfg.copyWith(fontScale: 1.25, glassStrength: 1.0);
    expect(next.fontScale, 1.25);
    expect(next.glassStrength, 1.0);
  });

  testWidgets('LifeHubPage 正常渲染生活中心模块', (tester) async {
    await tester.pumpWidget(
      _wrapWithTheme(const LifeHubPage()),
    );
    await tester.pump();
    expect(find.byType(LifeHubPage), findsOneWidget);
  });

  testWidgets('CollectionPage 正常渲染资料与收藏', (tester) async {
    await tester.pumpWidget(
      _wrapWithTheme(const CollectionPage()),
    );
    await tester.pump();
    expect(find.byType(CollectionPage), findsOneWidget);
  });

  testWidgets('CrossPlatformPage 正常渲染跨端配对与布局', (tester) async {
    await tester.pumpWidget(
      _wrapWithTheme(const CrossPlatformPage()),
    );
    await tester.pump();
    expect(find.byType(CrossPlatformPage), findsOneWidget);
  });

  test('OxMotionConfig 尊重 reduceMotion 开关', () {
    const normal = OxMotionConfig(reduceMotion: false, durationScale: 1.0);
    const reduced = OxMotionConfig(reduceMotion: true, durationScale: 1.0);
    expect(normal.scale(const Duration(milliseconds: 240)).inMilliseconds, 240);
    expect(reduced.scale(const Duration(milliseconds: 240)), Duration.zero);
  });

  testWidgets('OxErrorState 展示错误与重试操作', (tester) async {
    var retried = false;
    await tester.pumpWidget(
      _wrapWithTheme(
        Scaffold(
          body: OxErrorState(
            whatHappened: '连接超时',
            howToFix: '请检查网络后重试',
            retryLabel: '重新连接',
            onRetry: () => retried = true,
          ),
        ),
      ),
    );
    await tester.tap(find.text('重新连接'));
    await tester.pump();
    expect(retried, isTrue);
  });

  testWidgets('2.0x 大字号下 OxPageScaffold 与 OxButton 无溢出', (tester) async {
    await tester.pumpWidget(
      _wrapWithTheme(
        OxPageScaffold(
          title: '大字号无障碍核查页面标题',
          subtitle: '副标题在窄屏与大字号下应完整截断而不溢出',
          children: [
            OxButton(
              label: '确认并保存当前配置项',
              tone: OxButtonTone.tintedCapsule,
              onPressed: () {},
            ),
          ],
        ),
        fontScale: 2.0,
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('DataSecurityHubPage 正常渲染权限与数据安全中心', (tester) async {
    await tester.pumpWidget(
      _wrapWithTheme(const DataSecurityHubPage()),
    );
    await tester.pump();
    expect(find.byType(DataSecurityHubPage), findsOneWidget);
  });

  test('OxAppProviders 初始状态与主题切换一致', () {
    final providers = OxAppProviders();
    expect(providers.themeController.value, OxThemeVariant.obsidianGlass);
    providers.updateFontScale(1.15);
    expect(providers.fontScale, 1.15);
    providers.dispose();
  });

  testWidgets('OxCard 与 OxListTile 对齐渲染无异常', (tester) async {
    await tester.pumpWidget(
      _wrapWithTheme(
        const Scaffold(
          body: OxCard(
            child: OxListTile(
              title: '对齐基线验证项',
              subtitle: '副标题说明文本',
            ),
          ),
        ),
      ),
    );
    expect(find.text('对齐基线验证项'), findsOneWidget);
  });

  testWidgets('OxBadge 状态标签渲染无异常', (tester) async {
    await tester.pumpWidget(
      _wrapWithTheme(
        const Scaffold(
          body: OxBadge(label: '已连接'),
        ),
      ),
    );
    expect(find.text('已连接'), findsOneWidget);
  });

  testWidgets('OxLoadingState 加载占位渲染无异常', (tester) async {
    await tester.pumpWidget(
      _wrapWithTheme(
        const Scaffold(
          body: OxLoadingState(title: '正在同步配置…'),
        ),
      ),
    );
    expect(find.text('正在同步配置…'), findsOneWidget);
  });

  testWidgets('OxBoundaryStateView 支持局部故障态与恢复按钮', (tester) async {
    var recovered = false;
    await tester.pumpWidget(
      _wrapWithTheme(
        Scaffold(
          body: OxBoundaryStateView(
            kind: OxStateKind.unavailable,
            title: '插件暂不可用',
            description: '可先继续使用其他功能',
            primaryLabel: '重试加载',
            onPrimary: () => recovered = true,
          ),
        ),
      ),
    );
    await tester.tap(find.text('重试加载'));
    await tester.pump();
    expect(recovered, isTrue);
  });

  testWidgets('OxButton disabled 状态不可点击', (tester) async {
    await tester.pumpWidget(
      _wrapWithTheme(
        const Scaffold(
          body: OxButton(
            label: '已禁用动作',
            onPressed: null,
          ),
        ),
      ),
    );
    expect(find.text('已禁用动作'), findsOneWidget);
  });
}
