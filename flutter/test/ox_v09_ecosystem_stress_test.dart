import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ox_chat/ox_chat.dart';
import 'package:ox_glass/ox_glass.dart';
import 'package:ox_motion/ox_motion.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/features/agent/agent_detail_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/memory/memory_page.dart';
import 'package:orionekox/features/tools/tools_page.dart';

/// ox_* v0.9.0 三库联调与四主题窄屏大字压力测试。
///
/// 覆盖：
/// 1. ox_motion (OxSpringReveal / OxSpringStepper) +
///    ox_glass (OxGlassMetricTile / OxMaterialBevelFrame) +
///    ox_chat (OxQuoteBanner / OxCodeBlockCard) 在四套主题下 360dp + 1.35x + 减弱动效零溢出；
/// 2. AgentDetailPage 与 ToolsPage 接入 v0.9.0 倒角计量卡与真实 MCP 服务器列表零虚假数据泄露。
void main() {
  late Directory dir;
  late OxAppProviders providers;
  late OxChatRuntimeController runtime;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ox_v09_eco_');
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    );
    runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
  });

  tearDown(() async {
    runtime.dispose();
    providers.dispose();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<void> pumpStress(
    WidgetTester tester, {
    required OxThemeVariant variant,
    required Widget child,
  }) async {
    final controller = OxThemeController(variant);
    addTearDown(controller.dispose);
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(360, 640),
          textScaler: TextScaler.linear(1.35),
          disableAnimations: true,
        ),
        child: MaterialApp(
          home: OxThemeHost(
            controller: controller,
            child: Builder(builder: (context) => child),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 240));
  }

  for (final variant in OxThemeVariant.values) {
    testWidgets(
      'ox_* v0.9.0 三库复合工作台在 ${variant.name} 窄屏 1.35x 减弱动效零异常',
      (tester) async {
        await pumpStress(
          tester,
          variant: variant,
          child: Builder(
            builder: (context) {
              final t = OxThemeScope.of(context);
              final c = t.colors;
              final isDark = t.brightness == Brightness.dark;
              return Scaffold(
                backgroundColor: c.canvas,
                body: ListView(
                  padding: const EdgeInsets.all(14),
                  children: <Widget>[
                    OxSpringReveal(
                      delay: const Duration(milliseconds: 60),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: OxGlassMetricTile(
                              eyebrow: 'CONTRAST',
                              value: '16.4:1',
                              caption: 'WCAG AAA 达标',
                              leadingIcon: Icons.verified_outlined,
                              backgroundColor: c.surfaceElevated,
                              foregroundColor: c.contentPrimary,
                              mutedColor: c.contentSecondary,
                              accentColor: c.brandPrimary,
                              isDark: isDark,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OxGlassMetricTile(
                              eyebrow: 'VERSION',
                              value: 'v0.9.0',
                              caption: '三库联合校验',
                              leadingIcon: Icons.widgets_outlined,
                              backgroundColor: c.surfaceElevated,
                              foregroundColor: c.contentPrimary,
                              mutedColor: c.contentSecondary,
                              accentColor: c.statusSuccess,
                              isDark: isDark,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    OxMaterialBevelFrame(
                      backgroundColor: c.surfaceElevated,
                      isDark: isDark,
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          OxSpringStepper(
                            value: 4096,
                            min: 1024,
                            max: 16384,
                            step: 1024,
                            formatValue: (v) => '${v ~/ 1024}K',
                            onChanged: (_) {},
                            surfaceColor: c.surfaceMuted,
                            borderColor: c.borderDefault,
                            buttonColor: c.surfaceElevated,
                            foregroundColor: c.contentPrimary,
                            accentColor: c.brandPrimary,
                            disabledColor:
                                c.contentSecondary.withValues(alpha: 0.35),
                          ),
                          const SizedBox(height: 10),
                          OxQuoteBanner(
                            author: 'Ox 助手 · 引用条',
                            excerpt: '在 360dp 与 1.35x 字体缩放下保持零截断与零溢出。',
                            metaLabel: 'v0.9.0',
                            surfaceColor: c.surfaceSubtle,
                            borderColor: c.borderDefault,
                            accentColor: c.brandPrimary,
                            textColor: c.contentPrimary,
                            mutedColor: c.contentSecondary,
                          ),
                          const SizedBox(height: 10),
                          OxCodeBlockCard(
                            code: 'final v = "0.9.0";\nassert(v.isNotEmpty);',
                            language: 'dart',
                            title: 'ox_ecosystem.dart',
                            palette: OxSyntaxPalette.resolve(
                              brightness: t.brightness,
                              themeId: t.id,
                            ),
                            surfaceColor: c.surfaceSubtle,
                            headerColor: c.surfaceMuted,
                            borderColor: c.borderDefault,
                            mutedColor: c.contentSecondary,
                            copyBadgeBg: c.contentPrimary,
                            copyBadgeFg: c.surface,
                            successColor: c.statusSuccess,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );

        expect(find.byType(OxGlassMetricTile), findsNWidgets(2));
        expect(find.byType(OxQuoteBanner), findsOneWidget);
        expect(find.byType(OxCodeBlockCard), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('ToolsPage 实时模式下展示真实 MCP 配置且空表不泄露演示服务器', (tester) async {
    await pumpStress(
      tester,
      variant: OxThemeVariant.paperInk,
      child: ToolsPage(providers: providers),
    );
    expect(find.byType(OxGlassMetricTile), findsNWidgets(2));
    await tester.drag(find.byType(ListView), const Offset(0, -420));
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('尚未配置 MCP 服务器'), findsOneWidget);
    expect(find.textContaining('fetch-server'), findsNothing);
    expect(tester.takeException(), isNull);

    providers.upsertMcpServer(
      const OxMcpServerConfig(
        id: 'local-fs',
        name: 'workspace-fs',
        command: 'npx',
        arguments: <String>['-y', '@mcp/fs'],
      ),
    );
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('workspace-fs'), findsOneWidget);
    expect(find.text('尚未配置 MCP 服务器'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('AgentDetailPage 窄屏大字展示倒角计量卡与真实计数零异常', (tester) async {
    providers.upsertAgent(
      const OxAgentSummary(
        id: 'ox-v09',
        name: '架构审校助手',
        model: 'gpt-4.1',
        systemPrompt: '专注代码与视觉一致性审计。',
      ),
    );
    providers.setAgent('ox-v09');
    runtime.createSession('审校会话');

    await pumpStress(
      tester,
      variant: OxThemeVariant.obsidianGlass,
      child: AgentDetailPage(
        providers: providers,
        agentId: 'ox-v09',
        runtime: runtime,
      ),
    );
    expect(find.text('gpt-4.1'), findsOneWidget);
    expect(find.bySemanticsLabel('会话 1'), findsOneWidget);
    expect(find.bySemanticsLabel('长期记忆 0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ToolsPage 与 MemoryPage 入栈后提供统一 OxTopBarBackAction 并可正常返回', (
    tester,
  ) async {
    final controller = OxThemeController(OxThemeVariant.paperInk);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: controller,
          child: Builder(
            builder: (context) => Scaffold(
              body: Column(
                children: <Widget>[
                  TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ToolsPage(providers: providers),
                      ),
                    ),
                    child: const Text('打开工具'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => MemoryPage(providers: providers),
                      ),
                    ),
                    child: const Text('打开记忆'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开工具'));
    await tester.pumpAndSettle();
    expect(find.byType(OxTopBarBackAction), findsOneWidget);
    await tester.tap(find.byType(OxTopBarBackAction));
    await tester.pumpAndSettle();
    expect(find.text('打开记忆'), findsOneWidget);

    await tester.tap(find.text('打开记忆'));
    await tester.pumpAndSettle();
    expect(find.byType(OxTopBarBackAction), findsOneWidget);
    await tester.tap(find.byType(OxTopBarBackAction));
    await tester.pumpAndSettle();
    expect(find.text('打开工具'), findsOneWidget);
  });
}
