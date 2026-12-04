import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/network/ox_app_proxy_runtime.dart';
import 'package:orionekox/core/services/network/ox_network_proxy.dart';
import 'package:orionekox/features/settings/network_proxy_page.dart';

void main() {
  testWidgets('NetworkProxyPage shows no-VPN notice, modes, and Enable Exit Node', (
    tester,
  ) async {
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

    await tester.ensureVisible(find.text('仅 Tailscale'));
    await tester.tap(find.text('仅 Tailscale'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Enable Exit Node'), findsOneWidget);
    expect(providers.networkProxy.mode, OxProxyMode.tailscaleOnly);

    await tester.ensureVisible(find.text('Mihomo 代理'));
    await tester.tap(find.text('Mihomo 代理'));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('导入订阅 URL'), findsOneWidget);
    expect(find.text('导入 vless:// 链接'), findsOneWidget);
    await tester.pump();
  });
}
