import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_segmented_control.dart';

const _labels = ['Day', 'Auto', 'Night'];

Widget _control({
  required bool tabs,
  required int index,
  required double width,
  TextDirection direction = TextDirection.ltr,
  bool reduceMotion = false,
}) {
  return MaterialApp(
    home: Directionality(
      textDirection: direction,
      child: OxThemeScope(
        tokens: OxThemes.paperInk,
        child: OxMotionScope(
          config: OxMotionConfig(reduceMotion: reduceMotion),
          child: Center(
            child: SizedBox(
              width: width,
              child: tabs
                  ? OxLiquidTabBar(
                      items: [
                        for (final label in _labels)
                          OxLiquidTabItem(label: label, icon: Icons.circle),
                      ],
                      selectedIndex: index,
                      onSelected: (_) {},
                      backgroundColor: Colors.black,
                      borderColor: Colors.grey,
                      indicatorColor: Colors.white,
                      indicatorBorderColor: Colors.blue,
                      activeColor: Colors.red,
                      inactiveColor: Colors.grey,
                    )
                  : OxSegmentedControl<int>(
                      items: [
                        for (var i = 0; i < _labels.length; i++)
                          OxSegmentItem(value: i, label: _labels[i]),
                      ],
                      selectedValue: index,
                      onChanged: (_) {},
                    ),
            ),
          ),
        ),
      ),
    ),
  );
}

Rect _track(WidgetTester tester) => tester.getRect(
  find.descendant(
    of: find.byType(OxLiquidIndicator),
    matching: find.byType(DecoratedBox),
  ),
);

double _labelX(WidgetTester tester, int i) =>
    tester.getCenter(find.text(_labels[i])).dx;

void main() {
  for (final tabs in [false, true]) {
    final name = tabs ? '导航' : '分段选择';
    testWidgets('$name在双向布局中始终指向选中项', (tester) async {
      for (final direction in [TextDirection.rtl, TextDirection.ltr]) {
        await tester.pumpWidget(
          _control(tabs: tabs, index: 0, width: 360, direction: direction),
        );
        await tester.pumpAndSettle();
        expect(_track(tester).center.dx, closeTo(_labelX(tester, 0), 1));
        final start = _track(tester);
        await tester.pumpWidget(
          _control(tabs: tabs, index: 2, width: 360, direction: direction),
        );
        await tester.pump(const Duration(milliseconds: 64));
        final moving = _track(tester);
        final target = _labelX(tester, 2);
        expect(
          (moving.center.dx - start.center.dx) / (target - start.center.dx),
          inExclusiveRange(0, 1),
        );
        expect(moving.width, greaterThan(start.width));
        await tester.pumpAndSettle();
        expect(_track(tester).center.dx, closeTo(target, 1));
        await tester.pumpWidget(
          _control(
            tabs: tabs,
            index: 1,
            width: 360,
            direction: direction,
            reduceMotion: true,
          ),
        );
        expect(_track(tester).center.dx, closeTo(_labelX(tester, 1), 1));
      }
    });

    testWidgets('$name调整窗口宽度时选中标记与选项同步', (tester) async {
      await tester.pumpWidget(_control(tabs: tabs, index: 2, width: 300));
      for (final width in [560.0, 450.0, 310.0]) {
        await tester.pumpWidget(_control(tabs: tabs, index: 2, width: width));
        expect(_track(tester).center.dx, closeTo(_labelX(tester, 2), 1));
        await tester.pump(const Duration(milliseconds: 16));
        expect(_track(tester).center.dx, closeTo(_labelX(tester, 2), 1));
      }
      await tester.pumpWidget(_control(tabs: tabs, index: 0, width: 310));
      await tester.pump(const Duration(milliseconds: 48));
      double progress() =>
          (_track(tester).center.dx - _labelX(tester, 2)) /
          (_labelX(tester, 0) - _labelX(tester, 2));
      final before = progress();
      expect(before, inExclusiveRange(0, 1));
      await tester.pumpWidget(_control(tabs: tabs, index: 0, width: 520));
      expect(progress(), closeTo(before, .01));
      await tester.pumpAndSettle();
      expect(_track(tester).center.dx, closeTo(_labelX(tester, 0), 1));
    });
  }
}
