import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_providers.dart';

void main() {
  testWidgets('应用外壳可渲染', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
      home: OxShell(router: OxRouter(), providers: OxAppProviders()),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: '外壳不应抛异常');
    final n = tester.widgetList<Text>(find.byType(Text)).length;
    // ignore: avoid_print
    print('外壳: Text=$n');
    expect(n, greaterThan(8));
  });
}
