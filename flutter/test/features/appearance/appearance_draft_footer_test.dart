import 'dart:ui' show SemanticsAction;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_sun_schedule.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';
import 'package:orionekox/features/appearance/appearance_state.dart';
import 'package:orionekox/features/appearance/widgets/shader_backdrop_panel.dart';

const _corners = [
  Alignment(-0.9, -0.9),
  Alignment(0.9, -0.9),
  Alignment(-0.9, 0.9),
  Alignment(0.9, 0.9),
];

Finder _button(String label) => find.widgetWithText(OxButton, label);

Future<void> _tap(WidgetTester tester, Finder control) async {
  final hit = control.hitTestable();
  expect(hit, findsOneWidget);
  await tester.tap(hit);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('窄屏大字时能操作草稿底栏和滚动内容', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 760);
    final dispatcher = tester.platformDispatcher;
    dispatcher.textScaleFactorTestValue = 1.8;
    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(tester.view.reset);
    addTearDown(dispatcher.clearTextScaleFactorTestValue);
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    final theme = OxThemeController()
      ..setBrightnessMode(OxBrightnessMode.light);
    addTearDown(theme.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: theme,
          child: AppearanceCenterPage(themeController: theme),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final glass = find.text(OxThemeVariant.obsidianGlass.label);
    await _tap(tester, glass);
    expect(find.text('未保存草稿'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final restore = find.widgetWithText(InkWell, '恢复继承');
    final cancel = _button('取消');
    final save = _button('保存方案');
    for (final (label, semanticsLabel, control) in [
      ('恢复继承', '恢复默认外观', restore),
      ('取消', '取消', cancel),
      ('保存方案', '保存方案', save),
    ]) {
      final bounds = tester.getRect(control);
      expect(bounds.width, greaterThanOrEqualTo(48));
      expect(bounds.height, greaterThanOrEqualTo(48));
      for (final corner in _corners) {
        expect(control.hitTestable(at: corner), findsOneWidget);
      }
      final visibleLabel = find.descendant(
        of: control,
        matching: find.text(label),
      );
      final paragraph = find.descendant(
        of: visibleLabel,
        matching: find.byType(RichText),
      );
      expect(
        tester.renderObject<RenderParagraph>(paragraph).didExceedMaxLines,
        isFalse,
      );
      final semantics = find.semantics.byLabel(semanticsLabel);
      expect(semantics, findsOneWidget);
      final node = semantics.evaluate().single;
      expect(node.flagsCollection.isButton, isTrue);
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      debugPrint('草稿底栏 $label $bounds');
    }
    final restoreBounds = tester.getRect(restore);
    final cancelBounds = tester.getRect(cancel);
    final saveBounds = tester.getRect(save);
    expect(restoreBounds.bottom, lessThanOrEqualTo(cancelBounds.top));
    expect(cancelBounds.center.dy, closeTo(saveBounds.center.dy, 0.1));
    expect(cancelBounds.right, lessThanOrEqualTo(saveBounds.left));

    await tester.tapAt(_corners.first.withinRect(restoreBounds));
    await tester.pumpAndSettle();
    expect(find.text('恢复默认外观'), findsOneWidget);
    expect(find.textContaining('当前草稿也会清除'), findsOneWidget);
    await _tap(tester, cancel);
    expect(find.text('未保存草稿'), findsOneWidget);

    final scrollView = find.byType(CustomScrollView);
    final scrollable = find.descendant(
      of: scrollView,
      matching: find.byType(Scrollable),
    );
    final performance = find.byType(ShaderBackdropPanel);
    Finder mode(String label) =>
        find.descendant(of: performance, matching: find.text(label));
    await tester.scrollUntilVisible(mode('省电'), 240, scrollable: scrollable);
    await Scrollable.ensureVisible(tester.element(mode('省电')), alignment: 0.8);
    await tester.pumpAndSettle();
    final tier = tester
        .widget<ShaderBackdropPanel>(performance)
        .config
        .glassTier;
    final target = tier == OxGlassPerformanceTier.highLive
        ? mode('省电')
        : mode('实时');
    final targetBounds = tester.getRect(target);
    expect(targetBounds.bottom, lessThan(tester.getRect(scrollView).bottom));
    expect(tester.getRect(scrollView).bottom, lessThan(restoreBounds.top));
    await _tap(tester, target);
    expect(
      tester.widget<ShaderBackdropPanel>(performance).config.glassTier,
      isNot(tier),
    );
    debugPrint('滚动末尾性能选项 $targetBounds，恢复入口 $restoreBounds');

    await _tap(tester, cancel);
    expect(find.text('未保存草稿'), findsNothing);
    expect(theme.value, OxThemeVariant.paperInk);
    tester.state<ScrollableState>(scrollable).position.jumpTo(0);
    await tester.pumpAndSettle();

    await _tap(tester, glass);
    await _tap(tester, save);
    expect(theme.value, OxThemeVariant.obsidianGlass);
    expect(theme.hasCommittedSkin, isTrue);
    expect(find.text('已保存'), findsOneWidget);
    expect(find.text('外观方案已生效'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    tester.semantics.performAction(
      find.semantics.byLabel('恢复默认外观'),
      SemanticsAction.tap,
    );
    await tester.pumpAndSettle();
    await _tap(tester, _button('恢复默认'));
    expect(theme.value, OxThemeVariant.obsidianGlass);
    expect(theme.hasCommittedSkin, isFalse);
    expect(find.text('已恢复默认外观'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
