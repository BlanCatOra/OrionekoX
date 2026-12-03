import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_segmented_control.dart';

const _labels = [
  'Home',
  'Inbox',
  'Notes',
  'Tasks',
  'Files',
  'Drafts',
  'Archive',
  'Settings',
];

Widget _strip(
  ValueNotifier<int> selection, {
  TextDirection direction = TextDirection.ltr,
  bool compact = true,
  PageStorageBucket? bucket,
  bool show = true,
}) {
  final strip = SizedBox(
    width: 260,
    child: show
        ? ValueListenableBuilder<int>(
            valueListenable: selection,
            builder: (context, value, child) => OxChoiceChipGroup<int>(
              key: const PageStorageKey<String>('choices'),
              items: [
                for (final (index, label) in _labels.indexed)
                  OxSegmentItem(value: index, label: label),
              ],
              selectedValue: value,
              onChanged: (next) => selection.value = next,
              scrollable: true,
              compact: compact,
            ),
          )
        : null,
  );
  return MaterialApp(
    home: Directionality(
      textDirection: direction,
      child: OxThemeScope(
        tokens: OxThemes.paperInk,
        child: OxMotionScope(
          config: const OxMotionConfig(hapticsEnabled: false),
          child: Center(
            child: bucket == null
                ? strip
                : PageStorage(bucket: bucket, child: strip),
          ),
        ),
      ),
    ),
  );
}

Finder _chip(int index) => find.byWidgetPredicate(
  (widget) =>
      widget is Semantics &&
      widget.properties.button == true &&
      widget.properties.label == _labels[index],
  description: _labels[index],
);

final _viewport = find.byType(SingleChildScrollView);

ScrollPosition _position(WidgetTester tester) => tester
    .state<ScrollableState>(
      find.descendant(of: _viewport, matching: find.byType(Scrollable)),
    )
    .position;

void main() {
  testWidgets('触摸选中后胶囊离开渐隐区，大字显示完整', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final selection = ValueNotifier(0);
    addTearDown(selection.dispose);
    await tester.pumpWidget(_strip(selection));

    final chip = _chip(2);
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    final viewport = tester.getRect(_viewport);
    expect(tester.getRect(chip).left, closeTo(viewport.left, 0.01));

    await tester.tap(chip);
    await tester.pumpAndSettle();

    expect(selection.value, 2);
    expect(tester.widget<Semantics>(chip).properties.selected, isTrue);
    final bounds = tester.getRect(chip);
    expect(bounds.left, closeTo(viewport.left + 18, 0.01));
    expect(bounds.right, lessThanOrEqualTo(viewport.right - 18));
  });

  testWidgets('RTL 键盘激活保留焦点并响应系统减弱动效', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    final selection = ValueNotifier(0);
    addTearDown(selection.dispose);
    await tester.pumpWidget(_strip(selection, direction: TextDirection.rtl));

    final chip = _chip(2);
    await tester.ensureVisible(chip);
    final focus = Focus.of(tester.element(chip))..requestFocus();
    await tester.pumpAndSettle();
    final viewport = tester.getRect(_viewport);
    final offset = _position(tester).pixels;
    expect(tester.getRect(chip).right, closeTo(viewport.right, 0.01));

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    expect(selection.value, 2);
    expect(_position(tester).pixels, closeTo(offset - 18, 0.01));
    expect(_position(tester).isScrollingNotifier.value, isFalse);
    await tester.pump();
    expect(focus.hasPrimaryFocus, isTrue);
    expect(tester.getRect(chip).right, closeTo(viewport.right - 18, 0.01));
  });

  testWidgets('重新激活已选胶囊时补齐边缘间距', (tester) async {
    final selection = ValueNotifier(2);
    addTearDown(selection.dispose);
    await tester.pumpWidget(_strip(selection));
    final chip = _chip(2);
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    final viewport = tester.getRect(_viewport);
    expect(tester.getRect(chip).left, closeTo(viewport.left, 0.01));

    await tester.tap(chip);
    await tester.pumpAndSettle();

    expect(selection.value, 2);
    expect(tester.getRect(chip).left, closeTo(viewport.left + 18, 0.01));
  });

  testWidgets('首尾胶囊使用滚动尽头的实际间距', (tester) async {
    final selection = ValueNotifier(0);
    addTearDown(selection.dispose);
    await tester.pumpWidget(_strip(selection, compact: false));
    final viewport = tester.getRect(_viewport);
    final last = _labels.length - 1;

    selection.value = last;
    await tester.pumpAndSettle();
    final end = _position(tester);
    expect(end.pixels, closeTo(end.maxScrollExtent, 0.01));
    expect(
      tester.getRect(_chip(last)).right,
      closeTo(viewport.right - 2, 0.01),
    );

    selection.value = 0;
    await tester.pumpAndSettle();
    final start = _position(tester);
    expect(start.pixels, closeTo(start.minScrollExtent, 0.01));
    expect(tester.getRect(_chip(0)).left, closeTo(viewport.left + 2, 0.01));
  });

  testWidgets('手动横移、同选中项重建及恢复保留浏览位置', (tester) async {
    final selection = ValueNotifier(0);
    addTearDown(selection.dispose);
    final bucket = PageStorageBucket();
    await tester.pumpWidget(_strip(selection, bucket: bucket));
    await tester.drag(_viewport, const Offset(-240, 0));
    await tester.pumpAndSettle();
    final offset = _position(tester).pixels;
    expect(
      tester.getRect(_chip(0)).right,
      lessThan(tester.getRect(_viewport).left),
    );

    await tester.pumpWidget(_strip(selection, bucket: bucket));
    await tester.pumpAndSettle();
    expect(_position(tester).pixels, closeTo(offset, 0.01));

    await tester.pumpWidget(_strip(selection, bucket: bucket, show: false));
    expect(_viewport, findsNothing);
    await tester.pumpWidget(_strip(selection, bucket: bucket));
    await tester.pumpAndSettle();
    expect(_position(tester).pixels, closeTo(offset, 0.01));
    expect(tester.widget<Semantics>(_chip(0)).properties.selected, isTrue);
  });

  testWidgets('快速切换后滚动以最后选中的胶囊为准', (tester) async {
    final selection = ValueNotifier(0);
    addTearDown(selection.dispose);
    await tester.pumpWidget(_strip(selection));
    final offset = _position(tester).pixels;

    selection.value = _labels.length - 1;
    await tester.pump();
    expect(_position(tester).isScrollingNotifier.value, isTrue);
    selection.value = 0;
    await tester.pumpAndSettle();

    expect(_position(tester).pixels, closeTo(offset, 0.01));
  });
}
