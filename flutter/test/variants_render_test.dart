import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ox_glass/ox_glass.dart' show oxGlassEnabled;

import 'package:orionekox/features/home_shell/variants/paper_ink/home_page.dart';
import 'package:orionekox/features/home_shell/variants/instrument_terminal/home_page.dart';
import 'package:orionekox/features/home_shell/variants/liquid_glass/home_page.dart';
import 'package:orionekox/features/home_shell/variants/risograph_print/home_page.dart';

class _Host extends StatelessWidget {
  const _Host({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFD97757),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: Material(type: MaterialType.transparency, child: child),
    );
  }
}

void main() {
  final variants = <String, Widget>{
    '纸张与墨': const PaperInkHomePage(),
    '仪器与终端': const InstrumentTerminalHomePage(),
    '液态玻璃': const LiquidGlassHomePage(),
    '孔版印务': const RisographHomePage(),
  };

  variants.forEach((name, page) {
    testWidgets('$name 在手机尺寸可渲染且无异常', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_Host(child: page));
      await tester.pumpAndSettle();

      final exception = tester.takeException();
      expect(exception, isNull, reason: '$name 不应抛出异常');

      final texts = tester.widgetList<Text>(find.byType(Text)).length;
      final icons = tester.widgetList<Icon>(find.byType(Icon)).length;
      // ignore: avoid_print
      print('$name: Text=$texts Icon=$icons');
      expect(texts, greaterThan(5), reason: '$name 应渲染出足够文本');
    });
  });

  testWidgets('液态玻璃在关闭玻璃开关后仍可渲染（回退路径）', (tester) async {
    oxGlassEnabled = false;
    addTearDown(() => oxGlassEnabled = true);
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const _Host(child: LiquidGlassHomePage()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(Text), findsWidgets,
        reason: '玻璃失效时界面仍应可用');
  });
}
