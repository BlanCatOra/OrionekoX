import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ox_glass/ox_glass.dart' show oxGlassEnabled;

import 'package:orionekox/features/settings/variants/paper_ink/settings_page.dart'
    as pi;
import 'package:orionekox/features/settings/variants/instrument_terminal/settings_page.dart'
    as it;
import 'package:orionekox/features/settings/variants/liquid_glass/settings_page.dart'
    as lg;

void main() {
  final variants = <String, Widget Function()>{
    '纸张与墨': () => const pi.PaperInkSettingsPage(),
    '仪器与终端': () => const it.InstrumentTerminalSettingsPage(),
    '液态玻璃': () => const lg.LiquidGlassSettingsPage(),
  };

  variants.forEach((name, build) {
    testWidgets('$name 设置页可渲染', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFFD97757),
            brightness: Brightness.dark,
          ),
          useMaterial3: true,
        ),
        home: Material(type: MaterialType.transparency, child: build()),
      ));
      await tester.pumpAndSettle();

      final ex = tester.takeException();
      expect(ex, isNull, reason: '$name 不应抛出异常');
      final texts = tester.widgetList<Text>(find.byType(Text)).length;
      // ignore: avoid_print
      print('$name: Text=$texts');
      expect(texts, greaterThan(15), reason: '$name 应渲染出设置项');
    });
  });
}
