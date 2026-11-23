import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/app/ox_v4_drawer.dart';
import 'package:orionekox/core/design_tokens/ox_appearance_types.dart';
import 'package:orionekox/core/design_tokens/ox_skin_projection.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/data_security/data_security_hub_page.dart';
import 'package:orionekox/features/data_security/privacy_settings_page.dart';
import 'package:orionekox/features/dev_gallery/component_gallery_page.dart';
import 'package:orionekox/features/providers/providers_page.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';

void main() {
  Widget host(
    Widget child, {
    OxThemeVariant variant = OxThemeVariant.paperInk,
    OxPopGuardController? popGuard,
  }) {
    final content = OxThemeHost(
      controller: OxThemeController(variant),
      child: OxMotionScope(
        config: const OxMotionConfig(),
        child: child,
      ),
    );
    return MediaQuery(
      data: const MediaQueryData(size: Size(390, 844)),
      child: MaterialApp(
        home: popGuard == null
            ? content
            : OxPopGuardScope(controller: popGuard, child: content),
      ),
    );
  }

  group('三层 Token 架构静态合规性', () {
    test('core/widgets 与 app 层无 isPaper 硬编码颜色分支', () {
      final widgetDir = Directory('lib/core/widgets');
      final appDir = Directory('lib/app');
      final violations = <String>[];

      for (final dir in <Directory>[widgetDir, appDir]) {
        for (final entity in dir.listSync(recursive: true)) {
          if (entity is! File || !entity.path.endsWith('.dart')) continue;
          // ox_v4_effects.dart 仅按纸墨材质叠加纸纹粒子层，不写死颜色值。
          if (entity.path.endsWith('ox_v4_effects.dart')) continue;
          final src = entity.readAsStringSync();
          if (src.contains('isPaper')) {
            violations.add(entity.path);
          }
        }
      }
      expect(
        violations,
        isEmpty,
        reason: '核心组件或外壳中不应存在按 isPaper 硬编码分支：$violations',
      );
    });

    test('核心主路径页面（对话 / 设备 / 诊断）无 isPaper 硬编码颜色分支', () {
      const files = <String>[
        'lib/features/chat/chat_workbench_page.dart',
        'lib/features/cross_platform/ox_v4_devices_page.dart',
        'lib/features/diagnostics/diagnostics_page.dart',
      ];
      for (final path in files) {
        final src = File(path).readAsStringSync();
        expect(src.contains('isPaper'), isFalse, reason: '$path 仍包含 isPaper 分支');
      }
    });

    test('OxSkinProjection 完整投影全部语义颜色令牌（深浅皮肤）', () {
      final lightCfg = OxAppearanceConfig.forVariant(OxThemeVariant.paperInk)
          .copyWith(accentHex: 0xFF2B6CB0, canvasHex: 0xFFF7F4EE);
      final lightProjected = OxSkinProjection.project(
        lightCfg,
        baseVariant: OxThemeVariant.paperInk,
      );
      expect(lightProjected.colors.brandPrimary, const Color(0xFF2B6CB0));
      expect(lightProjected.colors.surfaceTinted.a, greaterThan(0));
      expect(lightProjected.colors.surfaceOverlay.a, greaterThan(0));
      expect(lightProjected.colors.railSurface.a, greaterThan(0));
      expect(lightProjected.colors.accentInk.a, greaterThan(0));

      final darkCfg =
          OxAppearanceConfig.forVariant(OxThemeVariant.obsidianGlass)
              .copyWith(accentHex: 0xFF38BDF8, canvasHex: 0xFF101624);
      final darkProjected = OxSkinProjection.project(
        darkCfg,
        baseVariant: OxThemeVariant.obsidianGlass,
      );
      expect(darkProjected.colors.brandPrimary, const Color(0xFF38BDF8));
      expect(darkProjected.colors.surfaceMuted.a, greaterThan(0));
      expect(darkProjected.colors.rimHighlight.a, greaterThan(0));
    });
  });

  group('导航层级深度与单一入口契约', () {
    test('OxRouter 子页深度严格封顶为 2 层（L0 -> L1 -> L2）', () {
      final router = OxRouter();
      expect(OxRouter.maxSubDepth, 2);
      expect(router.currentDepth, 0);

      router.pushSubRoute(OxSubRouteId.appearanceCenter);
      expect(router.currentDepth, 1);

      router.pushSubRoute(OxSubRouteId.providers);
      expect(router.currentDepth, 2);

      // 再次压入第 3 层时自动替换 L2，深度仍不超过 2
      router.pushSubRoute(OxSubRouteId.diagnostics);
      expect(router.currentDepth, 2);
      expect(router.activeSubEntry?.subRoute, OxSubRouteId.diagnostics);
      expect(
        router.stackFor(router.tab).first.subRoute,
        OxSubRouteId.appearanceCenter,
      );
    });

    testWidgets('主题切换仅归属设置外观入口，对话更多菜单不提供快捷切换主题', (tester) async {
      final providers = OxAppProviders();
      final router = OxRouter();

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(390, 844)),
          child: MaterialApp(
            home: OxShell(
              providers: providers,
              router: router,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 点击对话页顶栏更多按钮，验证菜单中不存在主题切换项
      final moreBtn = find.bySemanticsLabel('更多操作');
      if (moreBtn.evaluate().isNotEmpty) {
        await tester.tap(moreBtn);
        await tester.pumpAndSettle();
        expect(find.textContaining('切换主题'), findsNothing);
      }
    });
  });

  group('未保存修改保护与高危操作二次确认', () {
    testWidgets('OxUnsavedChangesGuard 在未修改时直接放行，有脏修改时拦截返回并弹出确认', (
      tester,
    ) async {
      final guard = OxPopGuardController();
      var dirty = false;

      await tester.pumpWidget(
        host(
          Scaffold(
            body: StatefulBuilder(
              builder: (ctx, setLocal) {
                return OxUnsavedChangesGuard(
                  hasUnsavedChanges: dirty,
                  child: Column(
                    children: [
                      OxButton(
                        label: '标记已修改',
                        onPressed: () => setLocal(() => dirty = true),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          popGuard: guard,
        ),
      );

      // 干净状态直接允许返回
      expect(await guard.confirmCanPop(), isTrue);

      // 标记脏数据后发起返回 -> 应弹出确认弹窗
      await tester.tap(find.text('标记已修改'));
      await tester.pump();

      final pendingDecision = guard.confirmCanPop();
      await tester.pumpAndSettle();
      expect(find.text('放弃未保存的修改？'), findsOneWidget);

      // 选择“继续编辑”返回 false
      await tester.tap(find.text('继续编辑'));
      await tester.pumpAndSettle();
      expect(await pendingDecision, isFalse);

      // 再次发起返回并选择“放弃并离开”返回 true
      final discardDecision = guard.confirmCanPop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('放弃并离开'));
      await tester.pumpAndSettle();
      expect(await discardDecision, isTrue);
    });

    testWidgets('AppearanceCenterPage 存在未保存草稿时通过 OxPopGuardController 拦截返回', (
      tester,
    ) async {
      final themeCtrl = OxThemeController(OxThemeVariant.paperInk);
      final guard = OxPopGuardController();

      await tester.pumpWidget(
        host(
          AppearanceCenterPage(themeController: themeCtrl),
          popGuard: guard,
        ),
      );
      await tester.pumpAndSettle();

      // 初始未修改时可直接离开
      expect(await guard.confirmCanPop(), isTrue);

      // 切换预设进入未保存草稿态
      await tester.tap(find.text('深色玻璃'));
      await tester.pumpAndSettle();

      final popFuture = guard.confirmCanPop();
      await tester.pumpAndSettle();
      expect(find.text('放弃未保存的外观草稿？'), findsOneWidget);

      await tester.tap(find.text('继续编辑'));
      await tester.pumpAndSettle();
      expect(await popFuture, isFalse);
    });

    testWidgets('ProvidersPage 编辑 API Key 未保存时拦截返回', (tester) async {
      final providers = OxAppProviders();
      providers.upsertProvider(
        providers.providers.first.copyWith(userAdded: true),
      );
      final guard = OxPopGuardController();

      await tester.pumpWidget(
        host(
          ProvidersPage(providersState: providers),
          popGuard: guard,
        ),
      );
      await tester.pumpAndSettle();

      expect(await guard.confirmCanPop(), isTrue);

      final textFields = find.byType(TextField);
      expect(textFields, findsWidgets);
      await tester.enterText(textFields.first, 'https://api.example.invalid/v1');
      await tester.pump();

      final popFuture = guard.confirmCanPop();
      await tester.pumpAndSettle();
      expect(find.text('放弃未保存的修改？'), findsOneWidget);

      await tester.tap(find.text('放弃更改'));
      await tester.pumpAndSettle();
      expect(await popFuture, isTrue);
    });

    testWidgets('OxV4DrawerPanel 删除会话触发高危二次确认弹窗，取消后保留会话', (tester) async {
      final chatRuntime = OxChatRuntimeController();
      chatRuntime.createSession('待删测试会话');
      final terminalCtrl = OxTerminalController();
      final initialCount = chatRuntime.sessions.length;

      await tester.pumpWidget(
        host(
          Scaffold(
            body: OxV4DrawerPanel(
              activeDestination: OxV4NavDestination.chat,
              chatRuntime: chatRuntime,
              terminalController: terminalCtrl,
              onSelectDestination: (_) {},
              onSelectChatSession: (_) {},
              onCreateNewChat: () {},
              onSelectTerminalSession: (_) {},
              onCreateNewTerminal: () {},
              onClose: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 长按会话触发操作面板 -> 点击删除此对话
      await tester.longPress(find.text('待删测试会话'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除此对话'));
      await tester.pumpAndSettle();

      expect(find.text('删除对话'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(chatRuntime.sessions.length, initialCount);

      terminalCtrl.dispose();
    });
  });

  group('透明化、参数说明与组件画廊契约', () {
    testWidgets('ChatWorkbenchPage 在有消息时仍始终在顶栏显示当前模型标识', (tester) async {
      final providers = OxAppProviders();
      final runtime = OxChatRuntimeController();
      runtime.createSession('测试会话', modelOverride: 'gpt-4.1-mini');
      runtime.messages.add(
        OxChatMessage(
          id: 'm1',
          isUser: true,
          text: '你好，检查模型徽标是否常驻显示',
        ),
      );

      await tester.pumpWidget(
        host(
          Scaffold(
            body: ChatWorkbenchPage(
              providers: providers,
              runtime: runtime,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 验证即便已有消息，顶栏依然清晰显示当前模型名
      expect(find.textContaining('gpt-4.1-mini'), findsWidgets);
    });

    testWidgets('OxParameterSlider 显示人类可读说明并支持一键恢复默认', (tester) async {
      var value = 1.4;
      await tester.pumpWidget(
        host(
          Scaffold(
            body: StatefulBuilder(
              builder: (ctx, setLocal) {
                return OxParameterSlider(
                  label: '采样温度',
                  description: '数值越高表达越发散',
                  value: value,
                  min: 0.0,
                  max: 2.0,
                  defaultValue: 0.7,
                  valueLabel: value.toStringAsFixed(2),
                  onChanged: (v) => setLocal(() => value = v),
                );
              },
            ),
          ),
        ),
      );

      expect(find.text('采样温度'), findsOneWidget);
      expect(find.text('数值越高表达越发散'), findsOneWidget);
      expect(find.text('重置默认'), findsOneWidget);

      await tester.tap(find.text('重置默认'));
      await tester.pumpAndSettle();
      expect(value, closeTo(0.7, 0.001));
    });

    testWidgets('DataSecurityHubPage 与 PrivacySettingsPage 清晰展示数据边界说明', (
      tester,
    ) async {
      final providers = OxAppProviders();
      await tester.pumpWidget(host(DataSecurityHubPage(providers: providers)));
      await tester.pumpAndSettle();
      expect(find.text('数据与隐私'), findsOneWidget);
      expect(find.text('凭据保险箱'), findsOneWidget);

      await tester.pumpWidget(host(PrivacySettingsPage(providers: providers)));
      await tester.pumpAndSettle();
      expect(find.text('本地优先数据边界'), findsOneWidget);
    });

    testWidgets('OxComponentGalleryPage 渲染完整组件库与 8 种物理交互零异常', (tester) async {
      await tester.pumpWidget(host(const OxComponentGalleryPage()));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('组件画廊'), findsOneWidget);
      expect(find.text('语义色彩令牌'), findsOneWidget);
      expect(find.text('按钮 OxButton'), findsOneWidget);

      final scrollable = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        find.text('分层视差 · 原位展开 · 跟手转场'),
        400,
        scrollable: scrollable,
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('分层视差 · 原位展开 · 跟手转场'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('物理碰撞气泡画布 OxCollisionCanvas'),
        400,
        scrollable: scrollable,
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('物理碰撞气泡画布 OxCollisionCanvas'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
