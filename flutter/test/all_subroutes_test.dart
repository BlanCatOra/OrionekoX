import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_shell.dart';

void main() {
  for (final id in OxSubRouteId.values) {
    testWidgets('子路由 ${id.name} 可渲染', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final router = OxRouter();
      final providers = OxAppProviders();
      router.pushSubRoute(id);

      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
        home: OxShell(router: router, providers: providers),
      ));
      // 画廊页含无限循环动画，pumpAndSettle 不会收敛，改用定量 pump。
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      expect(tester.takeException(), isNull, reason: '${id.name} 不应抛异常');
      final n = tester.widgetList<Text>(find.byType(Text)).length;
      // ignore: avoid_print
      print('${id.name}: Text=$n');
      expect(n, greaterThan(0), reason: '${id.name} 应有可见文本');
    });
  }
}
