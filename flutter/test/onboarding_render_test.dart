import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:orionekox/features/onboarding/variants/paper_ink/onboarding_page.dart';
import 'package:orionekox/features/onboarding/variants/terminal_mono/onboarding_page.dart';
import 'package:orionekox/features/onboarding/variants/obsidian_glass/onboarding_page.dart';

void main() {
  final variants = <String, Widget Function()>{
    '纸张与墨': () => const PaperInkOnboardingPage(),
    '终端等宽': () => const TerminalMonoOnboardingPage(),
    '黑曜玻璃': () => const ObsidianGlassOnboardingPage(),
  };
  variants.forEach((name, build) {
    testWidgets('$name 引导页可渲染', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        theme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
        home: build(),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$name 不应抛异常');
      final n = tester.widgetList<Text>(find.byType(Text)).length;
      // ignore: avoid_print
      print('$name: Text=$n');
      expect(n, greaterThan(5));
    });
  });
}
