import 'dart:ui' show SemanticsAction;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_sun_schedule.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';
import 'package:orionekox/features/appearance/widgets/theme_variant_miniature.dart';

const _screen = ValueKey('theme-miniature-screen');

Finder _tile(OxThemeVariant variant) => find.byWidgetPredicate(
  (widget) =>
      widget is Semantics && widget.properties.label == '预览主题 ${variant.label}',
);

Future<OxThemeController> _openCenter(
  WidgetTester tester, {
  required Size viewport,
  required OxBrightnessMode brightness,
  double textScale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = viewport;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final theme = OxThemeController()..setBrightnessMode(brightness);
  addTearDown(theme.dispose);
  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      home: RepaintBoundary(
        key: _screen,
        child: OxThemeHost(
          controller: theme,
          child: AppearanceCenterPage(themeController: theme),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return theme;
}

RenderParagraph _labelParagraph(WidgetTester tester, OxThemeVariant variant) {
  final text = find.descendant(
    of: _tile(variant),
    matching: find.text(variant.label),
  );
  final paragraph = find.descendant(of: text, matching: find.byType(RichText));
  return tester.renderObject<RenderParagraph>(paragraph);
}

Finder _miniature(OxThemeVariant variant) => find.descendant(
  of: _tile(variant),
  matching: find.byType(ThemeVariantMiniature),
);

CustomPainter _art(WidgetTester tester, OxThemeVariant variant) => tester
    .widget<CustomPaint>(
      find.descendant(
        of: _miniature(variant),
        matching: find.byType(CustomPaint),
      ),
    )
    .painter!;

void _expectSelected(WidgetTester tester, OxThemeVariant selected) {
  for (final variant in OxThemeVariant.values) {
    final tile = _tile(variant);
    final state = tester.widget<Semantics>(tile).properties;
    expect(state.selected, variant == selected);
    final node = tester.getSemantics(tile);
    expect(node.label, '预览主题 ${variant.label}');
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    final frame = tester.widget<AnimatedContainer>(
      find.descendant(of: tile, matching: find.byType(AnimatedContainer)),
    );
    final border = (frame.foregroundDecoration! as BoxDecoration).border!;
    expect(border.top.width, variant == selected ? 2 : 1);
  }
}

void main() {
  testWidgets('四款主题卡停稳时可见，记录常规浅色和大字窄屏深色', (tester) async {
    for (final (name, viewport, brightness, textScale) in [
      ('浅色-420dp', const Size(420, 870), OxBrightnessMode.light, 1.0),
      ('深色-320dp-大字', const Size(320, 760), OxBrightnessMode.dark, 1.8),
    ]) {
      await _openCenter(
        tester,
        viewport: viewport,
        brightness: brightness,
        textScale: textScale,
      );
      expect(tester.binding.transientCallbackCount, 0);
      final rows = <double>{};
      for (final variant in OxThemeVariant.values) {
        final tile = _tile(variant);
        expect(tile.hitTestable(), findsOneWidget);
        final rect = tester.getRect(tile);
        rows.add(rect.top);
        expect(rect.height, greaterThanOrEqualTo(44));
        expect(_miniature(variant), findsOneWidget);
        final label = _labelParagraph(tester, variant);
        expect(label.didExceedMaxLines, isFalse);
        debugPrint(
          '静止预设 $name ${variant.label} $rect 裁字=${label.didExceedMaxLines}',
        );
      }
      expect(rows, hasLength(viewport.width == 320 ? 2 : 1));
      _expectSelected(tester, OxThemeVariant.paperInk);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('点按与读屏选中同一套预览，外框更新时复用四幅缩略画', (tester) async {
    final dispatcher = tester.platformDispatcher;
    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    final theme = await _openCenter(
      tester,
      viewport: const Size(320, 760),
      brightness: OxBrightnessMode.light,
      textScale: 1.8,
    );
    final original = {
      for (final variant in OxThemeVariant.values)
        variant: _art(tester, variant),
    };
    _expectSelected(tester, OxThemeVariant.paperInk);

    final glass = _tile(OxThemeVariant.obsidianGlass).hitTestable();
    expect(glass, findsOneWidget);
    await tester.tap(glass);
    await tester.pumpAndSettle();
    _expectSelected(tester, OxThemeVariant.obsidianGlass);
    expect(find.text('未保存草稿'), findsOneWidget);
    for (final variant in OxThemeVariant.values) {
      expect(_art(tester, variant).shouldRepaint(original[variant]!), isFalse);
    }

    tester.semantics.performAction(
      find.semantics.byLabel('预览主题 ${OxThemeVariant.terminalMono.label}'),
      SemanticsAction.tap,
    );
    await tester.pumpAndSettle();
    _expectSelected(tester, OxThemeVariant.terminalMono);
    expect(theme.value, OxThemeVariant.paperInk);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
