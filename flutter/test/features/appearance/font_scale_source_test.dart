import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/design_tokens/ox_appearance_types.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/settings/ox_theme_skin_service.dart';
import 'package:orionekox/core/widgets/ox_parameter_slider.dart';
import 'package:orionekox/core/widgets/ox_search_field.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';
import 'package:orionekox/features/appearance/font_settings_page.dart';
import 'package:orionekox/features/search/search_page.dart';
import 'package:orionekox/main.dart';

const _theme = '跟随主题';
const _compact = '紧凑 0.85x';
const _standard = '标准 1.00x';
const _presets = {_theme, _compact, _standard, '舒适 1.15x', '大字 1.30x'};
const _scaleKey = ValueKey<String>('ox_slider_font_scale');
final _android = TargetPlatformVariant.only(TargetPlatform.android);
final _fontPage = find.byType(FontSettingsPage);
final _appearance = find.byType(AppearanceCenterPage);

class _Profile {
  _Profile({required double savedTheme, required double savedScale}) {
    final folder = Directory.systemTemp.createTempSync('ox-font-scale-source-');
    addTearDown(() => folder.deleteSync(recursive: true));
    disk = OxPersistenceService(filePath: '${folder.path}/state.json');
    disk.saveSync({'onboardingCompleted': true, 'fontScale': savedScale});
    skin = OxFileSkinStore(Directory('${folder.path}/oxskin'));
    const variant = OxThemeVariant.paperInk;
    final legacy = OxAppearanceConfig.forVariant(variant).toJson()
      ..['fontScale'] = savedTheme;
    expect(
      skin.saveCurrent({
        'format': 'oxskin.envelope/1',
        'revision': 1,
        'baseVariant': variant.name,
        'config': legacy,
      }),
      isTrue,
    );
  }

  late final OxPersistenceService disk;
  late final OxFileSkinStore skin;

  Map<String, dynamic> coldState() =>
      OxPersistenceService(filePath: disk.filePath).loadSync();

  Future<({OxAppProviders providers, OxRouter router})> mount(
    WidgetTester tester, {
    OxSubRouteId? initialPage,
  }) async {
    await tester.pumpWidget(const SizedBox.shrink());
    final store = OxPersistenceService(filePath: disk.filePath);
    final providers = OxAppProviders(persistence: store)..restoreFromDisk();
    final router = OxRouter();
    if (initialPage != null) router.pushSubRoute(initialPage);
    addTearDown(router.dispose);
    addTearDown(providers.dispose);
    await tester.pumpWidget(
      OxApp(providers: providers, persistence: store, router: router),
    );
    await tester.pumpAndSettle();
    return (providers: providers, router: router);
  }
}

void _viewport(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(760, 930);
  addTearDown(tester.view.reset);
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  final control = target.hitTestable();
  expect(control, findsOneWidget);
  await tester.tap(control);
  await tester.pumpAndSettle();
}

Future<void> _openFontFromSearch(WidgetTester tester, OxRouter router) async {
  await _tap(tester, find.bySemanticsLabel('全局搜索'));
  final query = find.descendant(
    of: find.byType(OxSearchField),
    matching: find.byType(EditableText),
  );
  await tester.enterText(query, 'FONT');
  await tester.pumpAndSettle();
  await _tap(
    tester,
    find.descendant(
      of: find.byType(SearchPage),
      matching: find.text('字体设置', findRichText: true),
    ),
  );
  expect(router.activeSubEntry?.subRoute, OxSubRouteId.appearanceFont);
}

void _expectRendering(
  WidgetTester tester,
  double scale, {
  required String selected,
}) {
  final tokens = OxThemeScope.of(tester.element(_fontPage));
  expect(tokens.typography.body.fontSize, closeTo(15 * scale, .001));
  final slider = tester.widget<OxParameterSlider>(
    find.descendant(
      of: _fontPage,
      matching: find.byWidgetPredicate(
        (widget) => widget is OxParameterSlider && widget.label == '字号缩放',
      ),
    ),
  );
  expect(slider.value, scale);
  expect(slider.max, OxAppearanceConfig.maxFontScale);
  expect(slider.min, OxAppearanceConfig.minFontScale);
  expect(slider.valueLabel, '${scale.toStringAsFixed(2)}x');
  expect(
    find.text('${(14 * scale).toStringAsFixed(1)}sp / LH 1.45'),
    findsOneWidget,
  );
  final selection = find.descendant(
    of: _fontPage,
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is Semantics &&
          _presets.contains(widget.properties.label) &&
          widget.properties.selected == true,
    ),
  );
  expect(tester.widget<Semantics>(selection).properties.label, selected);
  expect(tester.takeException(), isNull);
}

Future<void> _finish(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox.shrink());
}

void main() {
  testWidgets('自定义主题下标准字号与跟随主题分别生效并可冷读', (tester) async {
    _viewport(tester);
    final profile = _Profile(savedTheme: 1.2, savedScale: 1.0);
    final first = await profile.mount(tester);
    expect(first.providers.fontScaleOverride, isNull);
    await _openFontFromSearch(tester, first.router);
    _expectRendering(tester, 1.2, selected: _theme);

    await _tap(tester, find.text(_compact));
    _expectRendering(tester, .85, selected: _compact);
    await _tap(tester, find.text(_standard));
    _expectRendering(tester, 1.0, selected: _standard);
    expect(profile.coldState()['fontScale'], 1.0);
    expect(profile.coldState()['fontScaleFollowsTheme'], isFalse);
    expect(first.providers.themeController.committedConfig?.fontScale, 1.2);

    final coldStandard = await profile.mount(
      tester,
      initialPage: OxSubRouteId.appearanceFont,
    );
    expect(coldStandard.providers.fontScaleOverride, 1.0);
    _expectRendering(tester, 1.0, selected: _standard);
    await _tap(tester, find.text(_theme));
    _expectRendering(tester, 1.2, selected: _theme);
    expect(profile.coldState()['fontScale'], 1.2);
    expect(profile.coldState()['fontScaleFollowsTheme'], isTrue);

    final coldTheme = await profile.mount(
      tester,
      initialPage: OxSubRouteId.appearanceFont,
    );
    expect(coldTheme.providers.fontScaleOverride, isNull);
    expect(coldTheme.providers.themeController.committedConfig?.fontScale, 1.2);
    _expectRendering(tester, 1.2, selected: _theme);
    await _finish(tester);
  }, variant: _android);

  testWidgets('方案字号上限、独立滑块与冷开使用相同值', (tester) async {
    const max = OxAppearanceConfig.maxFontScale;
    const min = OxAppearanceConfig.minFontScale;
    _viewport(tester);
    final profile = _Profile(savedTheme: 1.5, savedScale: 1.35);
    final first = await profile.mount(
      tester,
      initialPage: OxSubRouteId.appearanceCenter,
    );
    expect(first.providers.themeFontScale, max);
    expect(first.providers.fontScaleOverride, isNull);
    final slider = find.byKey(_scaleKey);
    final scrollable = find
        .descendant(of: _appearance, matching: find.byType(Scrollable))
        .first;
    await tester.scrollUntilVisible(slider, 240, scrollable: scrollable);
    await Scrollable.ensureVisible(tester.element(slider), alignment: .45);
    await tester.pumpAndSettle();
    final initial = tester.widget<Slider>(slider);
    expect(initial.min, min);
    expect(initial.max, max);
    expect(initial.value, max);

    await tester.drag(slider, const Offset(-700, 0));
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(slider).value, min);
    await tester.drag(slider, const Offset(700, 0));
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(slider).value, max);
    expect(first.providers.fontScale, max);
    await _tap(tester, find.text('保存方案'));
    expect(find.text('外观方案已生效'), findsOneWidget);
    final saved = profile.skin.loadCurrent().data!;
    expect(saved['config']['fontScale'], max);
    expect(saved['document']['tokens']['type']['body']['scale'], max);
    expect(profile.coldState()['fontScale'], max);
    expect(profile.coldState()['fontScaleFollowsTheme'], isTrue);

    first.router.pop();
    first.router.pushSubRoute(OxSubRouteId.appearanceFont);
    await tester.pumpAndSettle();
    _expectRendering(tester, max, selected: _theme);
    final cold = await profile.mount(
      tester,
      initialPage: OxSubRouteId.appearanceFont,
    );
    expect(cold.providers.fontScaleOverride, isNull);
    expect(cold.providers.themeController.committedConfig?.fontScale, max);
    _expectRendering(tester, max, selected: _theme);
    await _finish(tester);
  }, variant: _android);
}
