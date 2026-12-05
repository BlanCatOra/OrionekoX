import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/network/ox_app_proxy_runtime.dart';
import 'package:orionekox/core/services/network/ox_network_proxy.dart';
import 'package:orionekox/features/settings/network_proxy_page.dart';

void main() {
  testWidgets(
    'NetworkProxyPage supports mode switching, sheets, and progressive disclosure',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final providers = OxAppProviders();
      addTearDown(() {
        providers.dispose();
        OxAppProxyRuntime.instance.resetForTest();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
          home: OxThemeScope(
            tokens: OxThemes.paperInk,
            child: Scaffold(
              body: NetworkProxyPage(providers: providers),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.textContaining('不占用系统 VPN 槽位'), findsOneWidget);
      expect(find.text('Mihomo 代理'), findsOneWidget);
      expect(find.text('仅 Tailscale'), findsOneWidget);
      expect(find.text('Tailscale + Mihomo'), findsOneWidget);
      expect(find.text('手动代理'), findsOneWidget);

      // Switch to Tailscale only -> shows Tailscale workspace & sheets
      await tester.ensureVisible(find.text('仅 Tailscale'));
      await tester.tap(find.text('仅 Tailscale'));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Enable Exit Node'), findsOneWidget);
      expect(find.text('节点与服务器设置'), findsOneWidget);
      expect(providers.networkProxy.mode, OxProxyMode.tailscaleOnly);

      await tester.ensureVisible(find.text('节点与服务器设置'));
      await tester.tap(find.text('节点与服务器设置'));
      await tester.pumpAndSettle();
      expect(find.text('节点主机名 (Hostname)'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      // Switch to Mihomo -> shows empty guidance without red error
      await tester.ensureVisible(find.text('Mihomo 代理'));
      await tester.tap(find.text('Mihomo 代理'));
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('导入订阅 URL'), findsOneWidget);
      expect(find.text('导入 vless:// 链接'), findsOneWidget);
      expect(find.textContaining('还没有配置文件'), findsOneWidget);

      // Open NO_PROXY sheet
      await tester.ensureVisible(find.text('绕过地址 (NO_PROXY)'));
      await tester.tap(find.text('绕过地址 (NO_PROXY)'));
      await tester.pumpAndSettle();
      expect(find.text('保存绕过列表'), findsOneWidget);
      Navigator.of(tester.element(find.text('保存绕过列表'))).pop();
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'NetworkProxyPage uses Ox widgets cleanly at 360dp and 1.3x scale across modes',
    (tester) async {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final providers = OxAppProviders();
      addTearDown(() {
        providers.dispose();
        OxAppProxyRuntime.instance.resetForTest();
      });

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 760),
              textScaler: TextScaler.linear(1.3),
            ),
            child: OxThemeScope(
              tokens: OxThemes.paperInk,
              child: Scaffold(
                body: NetworkProxyPage(providers: providers),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      for (final modeLabel in const [
        'Mihomo 代理',
        '仅 Tailscale',
        'Tailscale + Mihomo',
        '手动代理',
      ]) {
        await tester.ensureVisible(find.text(modeLabel));
        await tester.tap(find.text(modeLabel));
        await tester.pump(const Duration(milliseconds: 80));
        expect(find.byType(ChoiceChip), findsNothing);
        expect(find.byType(Switch), findsNothing);
        expect(find.byType(ListTile), findsNothing);
        expect(tester.takeException(), isNull);
      }
    },
  );
}
