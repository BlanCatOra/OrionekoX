import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_parameter_slider.dart';
import 'package:orionekox/core/widgets/ox_search_field.dart';
import 'package:orionekox/core/widgets/ox_segmented_control.dart';
import 'package:orionekox/features/appearance/font_settings_page.dart';
import 'package:orionekox/features/search/search_page.dart';
import 'package:orionekox/main.dart';

const _compact = '紧凑 0.85x';
const _standard = '标准 1.00x';
const _comfortable = '舒适 1.15x';
const _large = '大字 1.30x';
const _presets = [_compact, _standard, _comfortable, _large];
final _android = TargetPlatformVariant.only(TargetPlatform.android);
final _page = find.byType(FontSettingsPage);
final _heading = find.text('实时排版样本');
final _metrics = find.text('14.0sp / LH 1.45');
final _scale = find.byWidgetPredicate(
  (widget) => widget is OxParameterSlider && widget.label == '字号缩放',
);

Finder _preset(String name) => find.descendant(
  of: _page,
  matching: find.byWidgetPredicate(
    (widget) => widget is Semantics && widget.properties.label == name,
  ),
);

Finder _presetLabel(String name) =>
    find.descendant(of: _preset(name), matching: find.text(name));

void _expectSelection(WidgetTester tester, String? selected) {
  for (final name in _presets) {
    final control = tester.widget<Semantics>(_preset(name)).properties;
    expect(control.selected, name == selected, reason: name);
    expect(control.onTap, isNotNull, reason: name);
  }
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  final control = target.hitTestable();
  expect(control, findsOneWidget);
  await tester.tap(control);
  await tester.pumpAndSettle();
}

Future<void> _mountFontPage(
  WidgetTester tester,
  OxAppProviders providers,
) async {
  await tester.pumpWidget(
    MaterialApp(
      builder: (_, child) => ListenableBuilder(
        listenable: providers,
        builder: (_, _) => OxMotionScope(
          config: const OxMotionConfig(reduceMotion: true),
          child: OxThemeHost(
            controller: providers.themeController,
            fontScale: providers.fontScale,
            child: child!,
          ),
        ),
      ),
      home: FontSettingsPage(providers: providers),
    ),
  );
  await tester.pumpAndSettle();
}

void _withinPage(WidgetTester tester, Finder label) {
  expect(label, findsOneWidget);
  final bounds = tester.getRect(_page);
  final rect = tester.getRect(label);
  expect(rect.left, greaterThanOrEqualTo(bounds.left));
  expect(rect.right, lessThanOrEqualTo(bounds.right));
  expect(rect.top, greaterThanOrEqualTo(bounds.top));
  expect(rect.bottom, lessThanOrEqualTo(bounds.bottom));
}

void main() {
  testWidgets('搜索打开窄屏大字号字体设置时样本换行，预设热区可用', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 760);
    final platform = tester.platformDispatcher;
    platform.textScaleFactorTestValue = 1.8;
    addTearDown(tester.view.reset);
    addTearDown(platform.clearTextScaleFactorTestValue);
    final providers = OxAppProviders();
    final router = OxRouter();
    addTearDown(providers.dispose);
    addTearDown(router.dispose);
    await tester.pumpWidget(OxApp(router: router, providers: providers));
    await tester.pumpAndSettle();

    await _tap(tester, find.bySemanticsLabel('全局搜索'));
    final searchEntry = router.activeSubEntry;
    expect(searchEntry?.subRoute, OxSubRouteId.search);
    final query = find.descendant(
      of: find.byType(OxSearchField),
      matching: find.byType(EditableText),
    );
    await tester.enterText(query, 'FONT');
    await tester.pumpAndSettle();
    final result = find.descendant(
      of: find.byType(SearchPage),
      matching: find.text('字体设置', findRichText: true),
    );
    expect(tester.takeException(), isNull);
    await _tap(tester, result);
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.appearanceFont);
    expect(
      MediaQuery.textScalerOf(tester.element(_page)).scale(10),
      closeTo(18, .1),
    );
    _withinPage(tester, _heading);
    _withinPage(tester, _metrics);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(280, 760);
    await tester.pumpAndSettle();
    _withinPage(tester, _heading);
    _withinPage(tester, _metrics);
    expect(
      tester.getRect(_metrics).top,
      greaterThanOrEqualTo(tester.getRect(_heading).bottom),
    );
    expect(tester.takeException(), isNull);

    for (final name in _presets) {
      final control = _preset(name);
      final label = _presetLabel(name);
      await tester.scrollUntilVisible(
        label,
        100,
        scrollable: find
            .descendant(of: _page, matching: find.byType(Scrollable))
            .first,
      );
      await Scrollable.ensureVisible(tester.element(label), alignment: .5);
      await tester.pumpAndSettle();
      expect(label.hitTestable(), findsOneWidget, reason: name);
      final size = tester.getSize(control);
      expect(size.width, greaterThanOrEqualTo(44), reason: name);
      expect(size.height, greaterThanOrEqualTo(44), reason: name);
    }
    await _tap(tester, _presetLabel(_large));
    expect(providers.fontScale, 1.3);
    _expectSelection(tester, _large);
    expect(tester.takeException(), isNull);

    tester.view.physicalSize = const Size(320, 760);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.activeSubEntry, same(searchEntry));
    expect(tester.widget<EditableText>(query).controller.text, 'FONT');
    expect(result, findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: _android);

  testWidgets('精细字号冷开保持自定义，点预设才显示选中并精确写入', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(440, 1100);
    addTearDown(tester.view.reset);
    final folder = Directory.systemTemp.createTempSync('ox-font-presets-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final path = '${folder.path}/state.json';
    final providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: path),
    );
    addTearDown(providers.dispose);
    await _mountFontPage(tester, providers);

    expect(
      tester.getRect(_metrics).center.dy,
      closeTo(tester.getRect(_heading).center.dy, .5),
    );
    _expectSelection(tester, _standard);
    Color? titleColor(String name) =>
        tester.widget<Text>(find.text(name)).style?.color;
    expect(titleColor(_standard), isNot(titleColor(_compact)));

    final slider = find.descendant(of: _scale, matching: find.byType(Slider));
    await tester.ensureVisible(slider);
    final track = tester.getRect(slider);
    await tester.tapAt(Offset(track.left + track.width * .45, track.center.dy));
    await tester.pumpAndSettle();
    final chosen = providers.fontScale;
    expect(chosen.toStringAsFixed(2), '1.05');
    expect(
      providers.persistence!.loadSync()['fontScale'],
      closeTo(chosen, 1e-9),
    );
    expect(tester.widget<OxParameterSlider>(_scale).valueLabel, '1.05x');
    final customStatus = find.text('自定义 1.05x');
    expect(customStatus, findsOneWidget);
    await Scrollable.ensureVisible(tester.element(customStatus), alignment: .5);
    await tester.pumpAndSettle();
    _withinPage(tester, customStatus);
    _expectSelection(tester, null);
    expect(titleColor(_standard), titleColor(_compact));
    expect(
      tester
          .widget<OxChoiceChipGroup<double?>>(
            find.byType(OxChoiceChipGroup<double?>),
          )
          .selectedValue,
      isNull,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    final cold = OxAppProviders(
      persistence: OxPersistenceService(filePath: path),
    )..restoreFromDisk();
    addTearDown(cold.dispose);
    await _mountFontPage(tester, cold);
    expect(cold.fontScale, closeTo(chosen, 1e-9));
    expect(tester.widget<OxParameterSlider>(_scale).valueLabel, '1.05x');
    expect(customStatus, findsOneWidget);
    _expectSelection(tester, null);

    await _tap(tester, _presetLabel(_large));
    expect(cold.fontScale, 1.30);
    expect(cold.persistence!.loadSync()['fontScale'], 1.30);
    expect(tester.widget<OxParameterSlider>(_scale).valueLabel, '1.30x');
    _expectSelection(tester, _large);
    expect(titleColor(_large), isNot(titleColor(_standard)));

    cold.updateFontScale(1.003);
    await tester.pumpAndSettle();
    _expectSelection(tester, null);
    await _tap(tester, _presetLabel(_standard));
    expect(cold.fontScale, 1.00);
    expect(cold.persistence!.loadSync()['fontScale'], 1.00);
    _expectSelection(tester, _standard);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: _android);
}
