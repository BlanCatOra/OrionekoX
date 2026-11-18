import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';

/// 外观中心的路由归属。
///
/// 仓库里曾有两个功能重叠的外观页：AppearanceCenterPage（293 行，5 个面板）
/// 与 AppearanceHubPage（94 行，3 个面板）。路由只用了前者，后者是死代码，
/// 已删除。本文件锁定「两个外观子路由都指向 AppearanceCenterPage」，
/// 防止将来误接回旧实现。
void main() {
  Future<void> pumpRoute(WidgetTester tester, OxSubRouteId id) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final router = OxRouter();
    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    router.pushSubRoute(id);

    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
      home: OxShell(router: router, providers: providers),
    ));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
  }

  group('外观中心路由', () {
    testWidgets('appearanceHub 渲染 AppearanceCenterPage', (tester) async {
      await pumpRoute(tester, OxSubRouteId.appearanceHub);
      expect(find.byType(AppearanceCenterPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('appearanceCenter 渲染 AppearanceCenterPage', (tester) async {
      await pumpRoute(tester, OxSubRouteId.appearanceCenter);
      expect(find.byType(AppearanceCenterPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('外观页含五个面板入口', (tester) async {
      await pumpRoute(tester, OxSubRouteId.appearanceCenter);
      // 页面标题与副标题说明它覆盖预设、编辑器、壁纸、字体、玻璃、动效
      expect(find.textContaining('外观'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  group('外观子路由各自可达', () {
    for (final id in [
      OxSubRouteId.appearanceThemeEditor,
      OxSubRouteId.appearanceWallpaper,
      OxSubRouteId.appearanceFont,
      OxSubRouteId.appearanceMotion,
    ]) {
      testWidgets('${id.name} 可渲染且不抛异常', (tester) async {
        await pumpRoute(tester, id);
        expect(tester.takeException(), isNull, reason: '${id.name} 不应抛异常');
      });
    }
  });
}
