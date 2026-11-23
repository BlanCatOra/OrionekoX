import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/main.dart';

void main() {
  testWidgets('真实启动路径进入 OxShell', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const OxApp());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: '启动不应抛异常');
    final n = tester.widgetList<Text>(find.byType(Text)).length;
    // ignore: avoid_print
    print('启动后 Text=$n');
    expect(n, greaterThanOrEqualTo(6));
  });
}
