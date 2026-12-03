import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_contrast_audit.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/features/appearance/theme_presets_page.dart';

Finder _row(OxThemeVariant v) => find.byKey(ValueKey('preset-row-${v.name}'));
Finder _within(Finder parent, Finder child) =>
    find.descendant(of: parent, matching: child);

Future<OxThemeController> _open(
  WidgetTester tester,
  Size size,
  double scale,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final controller = OxThemeController();
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: OxThemeHost(
        controller: controller,
        child: ThemePresetsPage(controller: controller),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return controller;
}

Future<void> _reveal(WidgetTester tester, Finder row) async {
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('窄屏放大后每种预设的完整信息与应用入口均可读可点', (tester) async {
    final controller = await _open(tester, const Size(320, 660), 1.7);
    expect(find.text(OxThemeVariant.paperInk.name), findsNothing);
    final parameters = find.text('主题参数');
    await _reveal(tester, parameters);
    await tester.tap(parameters);
    await tester.pumpAndSettle();
    for (final v in OxThemeVariant.values) {
      final row = _row(v);
      await _reveal(tester, row);
      final title = _within(row, find.text(v.label));
      final action = _within(
        row,
        find.text(controller.value == v ? '当前' : '应用'),
      );
      expect(action.hitTestable(), findsOneWidget);
      expect(
        tester.getRect(action).left,
        greaterThan(tester.getRect(title).right),
      );
      final colors = OxThemes.of(v, dark: false).colors;
      final ratio = OxContrastAudit.contrastRatio(
        colors.contentPrimary,
        colors.surface,
      );
      final ratioText = _within(
        row,
        find.text('正文对比度 ${ratio.toStringAsFixed(1)}:1'),
      );
      expect(ratioText, findsOneWidget);
      for (final paragraph in tester.renderObjectList<RenderParagraph>(
        _within(row, find.byType(RichText)),
      )) {
        expect(paragraph.didExceedMaxLines, isFalse);
        final box = paragraph.localToGlobal(Offset.zero) & paragraph.size;
        expect(tester.getRect(row).inflate(.5).contains(box.topLeft), isTrue);
        expect(
          tester.getRect(row).inflate(.5).contains(box.bottomRight),
          isTrue,
        );
      }
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(controller.value, v);
      expect(_within(row, find.text('当前')), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('宽窗预设保留紧凑行与键盘选择', (tester) async {
    final controller = await _open(tester, const Size(800, 750), 1);
    final row = _row(OxThemeVariant.terminalMono);
    await _reveal(tester, row);
    final title = _within(row, find.text(OxThemeVariant.terminalMono.label));
    final action = _within(row, find.text('应用'));
    expect(
      tester.getRect(action).left,
      greaterThan(tester.getRect(title).right),
    );
    expect(tester.getRect(row).height, lessThan(100));
    final node = Focus.of(tester.element(title));
    node.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(controller.value, OxThemeVariant.terminalMono);
    expect(_within(row, find.text('当前')), findsOneWidget);
    expect(find.text('3 / 4'), findsOneWidget);
    final strip = find.byType(PageView);
    await _reveal(tester, strip);
    await tester.drag(strip, const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(find.text('4 / 4'), findsOneWidget);
    expect(controller.value, OxThemeVariant.terminalMono);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
