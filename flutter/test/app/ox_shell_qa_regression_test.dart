import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/providers/ox_provider_probe.dart';
import 'package:orionekox/core/services/providers/ox_provider_protocol.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/providers/providers_page.dart';
import 'package:orionekox/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('OxShell QA 回归契约', () {
    testWidgets('ProvidersPage 可从对话空态入口到达并返回', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final router = OxRouter();
      final providers = OxAppProviders();
      await tester.pumpWidget(
        OxApp(router: router, providers: providers),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('模型服务商与 API 密钥'));
      await tester.pumpAndSettle();

      expect(find.byType(ProvidersPage), findsOneWidget);
      expect(find.text('Provider'), findsOneWidget);
      expect(find.byType(OxTopBarBackAction), findsOneWidget);

      await tester.tap(find.byType(OxTopBarBackAction));
      await tester.pumpAndSettle();

      expect(find.byType(ProvidersPage), findsNothing);
      expect(find.text('OrionekoX'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      providers.dispose();
    });

    testWidgets('深色主题向 OxSheet 与 OxDialog 正确传递作用域', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final router = OxRouter();
      final providers = OxAppProviders();
      providers.themeController.select(OxThemeVariant.obsidianGlass);

      await tester.pumpWidget(
        OxApp(router: router, providers: providers),
      );
      await tester.pumpAndSettle();

      final shellContext = tester.element(find.byType(OxShell));
      expect(Theme.of(shellContext).brightness, Brightness.dark);
      expect(OxThemeScope.of(shellContext).id, 'obsidian_glass');

      Brightness? sheetBrightness;
      String? sheetThemeId;
      OxSheet.show<void>(
        shellContext,
        title: '深色弹层校验',
        child: Builder(
          builder: (ctx) {
            sheetBrightness = Theme.of(ctx).brightness;
            sheetThemeId = OxThemeScope.of(ctx).id;
            return const Text('dark_sheet_ok');
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(sheetBrightness, Brightness.dark);
      expect(sheetThemeId, 'obsidian_glass');

      Navigator.of(shellContext).pop();
      await tester.pumpAndSettle();

      Brightness? dialogBrightness;
      String? dialogThemeId;
      OxDialog.confirm(
        shellContext,
        title: '深色确认框',
        message: '验证对话框延续深色主题作用域',
      );
      await tester.pumpAndSettle();

      final dialogCtx = tester.element(find.text('深色确认框'));
      dialogBrightness = Theme.of(dialogCtx).brightness;
      dialogThemeId = OxThemeScope.of(dialogCtx).id;
      expect(dialogBrightness, Brightness.dark);
      expect(dialogThemeId, 'obsidian_glass');

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      providers.dispose();
    });

    testWidgets('关闭会话切换 Sheet 退出动画期间不发生控制器提前释放异常', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final router = OxRouter();
      final providers = OxAppProviders();
      providers.upsertProvider(
        providers.providers.first.copyWith(apiKey: 'sk-test-key'),
      );
      await tester.pumpWidget(
        OxApp(router: router, providers: providers),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('新对话').first);
      await tester.pumpAndSettle();
      expect(find.text('会话设置'), findsOneWidget);

      await tester.tap(find.text('保存'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      providers.dispose();
    });

    testWidgets('记忆系统二级页单顶栏渲染且焦点隔离后可返回对话页', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final router = OxRouter();
      final providers = OxAppProviders();

      await tester.pumpWidget(
        OxApp(router: router, providers: providers),
      );
      await tester.pumpAndSettle();

      router.pushSubRoute(OxSubRouteId.memoryWorkbench);
      await tester.pumpAndSettle();

      expect(find.text('记忆系统'), findsOneWidget);
      final focusGuards =
          tester.widgetList<ExcludeFocus>(find.byType(ExcludeFocus)).toList();
      expect(focusGuards, isNotEmpty);
      expect(focusGuards.every((w) => !w.excluding), isTrue);

      final backFinder = find.descendant(
        of: find.byType(OxTopBarBackAction),
        matching: find.byType(InkWell),
      );
      await tester.tap(backFinder.first);
      await tester.pumpAndSettle();

      expect(find.text('OrionekoX'), findsOneWidget);
      expect(find.text('记忆系统'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      router.dispose();
      providers.dispose();
    });

    test('非法 Endpoint 地址被规范化拦截而非崩溃', () async {
      expect(
        () => OxProviderProtocol.parseHttpUri('http://:bad', 'http://:bad'),
        throwsFormatException,
      );
      final res = await probeOxProvider(
        protocolId: 'openai',
        endpoint: 'http://:bad',
        apiKey: '',
        authType: 'bearer',
        authHeaderName: 'Authorization',
        customHeaders: const <String, String>{},
        timeout: const Duration(seconds: 2),
      );
      expect(res.ok, isFalse);
      expect(res.detail, contains('无效'));
    });
  });
}
