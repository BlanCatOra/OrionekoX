import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ox_motion/ox_motion.dart';

void main() {
  const lines = ['新的会话', '新的消息'];
  Future<void> show(
    WidgetTester tester, {
    bool reduced = false,
    bool systemReduced = false,
    String id = 'first',
    List<String> titles = lines,
  }) => tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(disableAnimations: systemReduced),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: OxMotionScope(
          config: OxMotionConfig(reduceMotion: reduced),
          child: OxStaggeredTitleReveal(
            lines: titles,
            transitionKey: id,
            style: const TextStyle(fontSize: 18),
          ),
        ),
      ),
    ),
  );
  double opacityOf(WidgetTester tester, String text) {
    final opacity = find.ancestor(
      of: find.text(text),
      matching: find.byType(Opacity),
    );
    return opacity.evaluate().isEmpty
        ? 1
        : tester.widget<Opacity>(opacity.first).opacity;
  }

  testWidgets('减少动态时两行标题在第一帧就可读', (tester) async {
    for (final system in [false, true]) {
      await show(tester, reduced: !system, systemReduced: system);
      for (final line in lines) {
        expect(opacityOf(tester, line), 1);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('逐行出现时复用文字，切换动态偏好立即显示完整标题', (tester) async {
    await show(tester);
    final firstText = tester.widget<Text>(find.text(lines.first));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(opacityOf(tester, lines.first), inExclusiveRange(0, 1));
    expect(
      opacityOf(tester, lines.last),
      lessThan(opacityOf(tester, lines.first)),
    );
    expect(
      identical(firstText, tester.widget<Text>(find.text(lines.first))),
      isTrue,
    );
    await show(tester, systemReduced: true);
    for (final line in lines) {
      expect(opacityOf(tester, line), 1);
    }
    await show(tester);
    expect(opacityOf(tester, lines.first), 1);
    await show(tester, id: 'second', titles: ['另一段标题']);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(opacityOf(tester, '另一段标题'), inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(opacityOf(tester, '另一段标题'), 1);
  });
}
