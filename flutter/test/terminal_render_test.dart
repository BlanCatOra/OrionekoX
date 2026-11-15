import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:orionekox/features/terminal/variants/paper_ink/paper_ink_terminal_view.dart';
import 'package:orionekox/features/terminal/variants/instrument_terminal/instrument_terminal_view.dart';
import 'package:orionekox/features/terminal/variants/liquid_glass/liquid_glass_terminal_view.dart';

void main() {
  final variants = <String, Widget Function()>{
    '纸张与墨': () => const PaperInkTerminalView(),
    '仪器与终端': () => const InstrumentTerminalView(),
    '液态玻璃': () => const LiquidGlassTerminalView(),
  };

  variants.forEach((name, build) {
    testWidgets('$name 终端页可渲染', (tester) async {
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
      expect(texts, greaterThan(8));
    });
  });
}
