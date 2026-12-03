import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

void main() {
  testWidgets('action surface fills its assigned width', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: OxThemeScope(
        tokens: OxThemes.paperInk,
        child: Center(
          child: SizedBox(
            width: 292,
            child: OxButton(label: '保存', onPressed: () {}),
          ),
        ),
      ),
    ));
    final surface = find.descendant(
      of: find.byType(OxButton), matching: find.byType(AnimatedContainer),
    );
    expect(tester.getSize(surface).width, 292);
  });

  testWidgets('action rows stack when labels need more space', (tester) async {
    for (final width in [240.0, 480.0]) {
      await tester.pumpWidget(MaterialApp(
        home: OxThemeScope(
          tokens: OxThemes.paperInk,
          child: Center(
            child: SizedBox(
              width: width,
              child: const OxActionBar(children: [
                OxButton(label: '从相册选择图片'),
                OxButton(label: '恢复默认'),
              ]),
            ),
          ),
        ),
      ));
      final a = tester.getRect(find.byType(OxButton).first);
      final b = tester.getRect(find.byType(OxButton).last);
      expect(a.width, b.width);
      if (width < 300) {
        expect(a.width, width);
        expect(a.bottom, lessThanOrEqualTo(b.top));
      } else {
        expect(a.right, lessThanOrEqualTo(b.left));
        expect(b.right - a.left, width);
      }
    }
  });

  Widget button({
    required VoidCallback? action,
    bool busy = false,
    double speed = 1,
  }) => MaterialApp(
    home: OxThemeScope(
      tokens: OxThemes.paperInk,
      child: OxMotionScope(
        config: OxMotionConfig(durationScale: speed),
        child: Center(
          child: OxButton(label: '保存', busy: busy, onPressed: action),
        ),
      ),
    ),
  );
  final label = find.text('保存');
  final ink = find.descendant(
    of: find.byType(OxButton),
    matching: find.byType(AnimatedContainer),
  );
  Future<TestGesture> hold(WidgetTester tester) async {
    final pointer = await tester.startGesture(tester.getCenter(label));
    await tester.pump(const Duration(milliseconds: 110));
    await tester.pump(const Duration(milliseconds: 65));
    return pointer;
  }

  testWidgets('按下与回弹沿用原按钮且保持同一个点击区域', (tester) async {
    var count = 0;
    await tester.pumpWidget(button(action: () => count++));
    final element = tester.element(ink);
    final hitZone = tester.getRect(find.byType(OxButton));
    final rest = tester.getRect(label);
    final pointer = await hold(tester);
    expect(tester.getRect(label).width, lessThan(rest.width));
    expect(tester.element(ink), same(element));
    expect(tester.getRect(find.byType(OxButton)), hitZone);
    await pointer.up();
    await tester.pumpAndSettle();
    expect(tester.element(ink), same(element));
    expect(tester.getRect(label).width, closeTo(rest.width, 0.03));
    expect(count, 1);
  });

  testWidgets('手指仍按住时切换到忙碌或禁用，按钮恢复尺寸且不会提交', (tester) async {
    var count = 0;
    void action() => count++;
    for (final busy in [true, false]) {
      await tester.pumpWidget(button(action: action));
      final width = tester.getRect(label).width;
      final pointer = await hold(tester);
      await tester.pumpWidget(button(action: busy ? action : null, busy: busy));
      expect(tester.getRect(label).width, closeTo(width, .03));
      await pointer.up();
      await tester.pumpWidget(button(action: action));
      await tester.pumpAndSettle();
      expect(tester.getRect(label).width, closeTo(width, .03));
      expect(count, 0);
    }
  });

  testWidgets('零时长按压不启动缩放回弹', (tester) async {
    var count = 0;
    await tester.pumpWidget(button(action: () => count++, speed: 0));
    final rect = tester.getRect(label);
    final pointer = await hold(tester);
    expect(tester.getRect(label), rect);
    await pointer.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.getRect(label), rect);
    expect(count, 1);
  });
}
