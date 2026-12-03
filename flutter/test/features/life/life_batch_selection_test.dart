import 'dart:async';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_sun_schedule.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/life/ox_life_store.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_card.dart';
import 'package:orionekox/features/life/life_hub_page.dart';

const _frame = ValueKey('life-selection-frame');
const _first = '河岸观测甲';
const _second = '河岸观测乙';
const _other = '山顶等高线';

Finder _count(int selected) => find.text('已选 $selected 项');

Finder _button(String label) =>
    find.byWidgetPredicate((widget) => widget is OxButton && widget.label == label);

Finder _card(Finder child) => find.ancestor(of: child, matching: find.byType(OxCard));

Future<OxLifeStore> _openLife(
  WidgetTester tester, {
  required double width,
  required double textScale,
  required OxBrightnessMode mode,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 760);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final providers = OxAppProviders();
  addTearDown(providers.dispose);
  providers.themeController.setBrightnessMode(mode);
  for (final (id, title) in const [('one', _first), ('two', _second), ('other', _other)]) {
    providers.lifeStore.upsert(
      OxLifeEntry(
        id: id,
        module: OxLifeModule.todos,
        title: title,
        detail: '整理观察笔记。',
        metaTag: '记录',
      ),
    );
  }
  await tester.pumpWidget(
    MaterialApp(
      home: RepaintBoundary(
        key: _frame,
        child: OxThemeHost(
          controller: providers.themeController,
          child: LifeHubPage(providers: providers),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final search = find.byType(EditableText);
  await tester.enterText(search, '河岸');
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
  expect(tester.widget<EditableText>(search).controller.text, '河岸');
  expect(find.text(_other), findsNothing);
  return providers.lifeStore;
}

Future<void> _press(WidgetTester tester, Finder finder, {bool long = false}) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  expect(finder.hitTestable(), findsOneWidget);
  if (long) {
    await tester.longPress(finder.hitTestable());
  } else {
    await tester.tap(finder.hitTestable());
  }
  await tester.pumpAndSettle();
}

RenderParagraph _paragraph(WidgetTester tester, Finder label) => tester
    .renderObject<RenderParagraph>(find.descendant(of: label, matching: find.byType(RichText)));

Future<void> _exposeSelection(WidgetTester tester, int selected) async {
  final label = _count(selected);
  expect(label, findsOneWidget);
  await tester.ensureVisible(label);
  await tester.pumpAndSettle();
  expect(label.hitTestable(), findsOneWidget);
}

void _expectActionArea(WidgetTester tester, String label, Rect card) {
  final action = _button(label);
  expect(action.hitTestable(), findsOneWidget);
  final area = tester.getRect(action);
  expect(area.height, greaterThanOrEqualTo(44));
  expect(area.width, greaterThanOrEqualTo(44));
  expect(area.left, greaterThanOrEqualTo(card.left));
  expect(area.right, lessThanOrEqualTo(card.right));
  expect(area.top, greaterThanOrEqualTo(card.top));
  expect(area.bottom, lessThanOrEqualTo(card.bottom));
  expect(
    _paragraph(tester, find.descendant(of: action, matching: find.text(label))).didExceedMaxLines,
    isFalse,
  );
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final (family, asset) in const [
      ('Noto Serif SC', 'assets/fonts/NotoSerifSC-Variable.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      final changed = Completer<void>();
      void fontChanged() {
        if (!changed.isCompleted) changed.complete();
      }

      binding.systemFonts.addListener(fontChanged);
      try {
        final loader = FontLoader(family)..addFont(rootBundle.load(asset));
        await loader.load();
        await changed.future.timeout(const Duration(seconds: 10));
      } finally {
        binding.systemFonts.removeListener(fontChanged);
      }
    }
  });

  testWidgets('生活中心窄屏大字下完整显示多选计数与操作', (tester) async {
    final store = await _openLife(tester, width: 320, textScale: 1.8, mode: OxBrightnessMode.light);
    final first = find.text(_first);
    final second = find.text(_second);
    await _press(tester, first, long: true);
    await _exposeSelection(tester, 1);
    final selectionCard = _card(_count(1));
    expect(tester.widget<OxCard>(selectionCard).highlighted, isTrue);
    final bounds = tester.getRect(selectionCard);
    _expectActionArea(tester, '删除所选', bounds);
    _expectActionArea(tester, '取消', bounds);
    final deleteArea = tester.getRect(_button('删除所选'));
    final cancelArea = tester.getRect(_button('取消'));
    expect(deleteArea.top, greaterThanOrEqualTo(tester.getRect(_count(1)).bottom));
    expect(cancelArea.center.dy, closeTo(deleteArea.center.dy, 1));
    expect(cancelArea.left, greaterThanOrEqualTo(deleteArea.right));
    final countTruncated = _paragraph(tester, _count(1)).didExceedMaxLines;
    expect(tester.widget<OxCard>(_card(first)).highlighted, isTrue);
    expect(tester.widget<OxCard>(_card(second)).highlighted, isFalse);

    await _press(tester, second);
    await _exposeSelection(tester, 2);
    expect(tester.getSemantics(_count(2)), matchesSemantics(label: '已选 2 项', isLiveRegion: true));
    expect(tester.widget<OxCard>(_card(second)).highlighted, isTrue);
    await _press(tester, _button('取消'));
    expect(_count(2), findsNothing);
    expect(_button('删除所选'), findsNothing);
    expect(store.entries.map((entry) => entry.id), ['one', 'two', 'other']);
    expect(tester.widget<OxCard>(_card(first)).highlighted, isFalse);
    expect(tester.widget<OxCard>(_card(second)).highlighted, isFalse);

    await _press(tester, first, long: true);
    await _exposeSelection(tester, 1);
    await _press(tester, first);
    await _exposeSelection(tester, 0);
    expect(tester.getSemantics(_count(0)), matchesSemantics(label: '已选 0 项', isLiveRegion: true));
    final deletion = _button('删除所选');
    expect(tester.widget<OxButton>(deletion).onPressed, isNull);
    await tester.tapAt(tester.getCenter(deletion));
    await tester.pumpAndSettle();
    expect(store.entries.map((entry) => entry.id), ['one', 'two', 'other']);
    await _press(tester, first);
    await _exposeSelection(tester, 1);
    await _press(tester, _button('删除所选'));
    expect(store.entries.map((entry) => entry.id), ['two', 'other']);
    expect(find.text(_first), findsNothing);
    expect(find.text(_second), findsOneWidget);
    expect(find.text(_other), findsNothing);
    expect(_button('删除所选'), findsNothing);
    expect(tester.widget<EditableText>(find.byType(EditableText)).controller.text, '河岸');
    expect(tester.takeException(), isNull);
    expect(countTruncated, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('生活中心宽窗中计数与批量操作保持在同一行', (tester) async {
    await _openLife(tester, width: 760, textScale: 1, mode: OxBrightnessMode.dark);
    await _press(tester, find.text(_first), long: true);
    await _exposeSelection(tester, 1);
    final count = _count(1);
    final countCenter = tester.getCenter(count);
    expect(_paragraph(tester, count).didExceedMaxLines, isFalse);
    for (final label in ['删除所选', '取消']) {
      final center = tester.getCenter(_button(label));
      expect(center.dy, closeTo(countCenter.dy, 1));
      expect(center.dx, greaterThan(countCenter.dx));
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
