import 'dart:convert';
import 'dart:io';

import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/design_tokens/ox_appearance_types.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/ox_terminal_service.dart';
import 'package:orionekox/core/services/settings/ox_theme_skin_service.dart';
import 'package:orionekox/core/widgets/ox_parameter_slider.dart';
import 'package:orionekox/core/widgets/ox_search_field.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';
import 'package:orionekox/features/appearance/font_settings_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/search/search_page.dart';
import 'package:orionekox/features/terminal/ox_terminal_canvas.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';
import 'package:orionekox/main.dart';

const _theme = '跟随主题';
const _compact = '紧凑 0.85x';
const _standard = '标准 1.00x';
const _presets = {_theme, _compact, _standard, '舒适 1.15x', '大字 1.30x'};
const _scaleKey = ValueKey<String>('ox_slider_font_scale');
const _lineHeightKey = ValueKey<String>('ox_slider_body_line_height');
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
    find.text('${(16 * scale).toStringAsFixed(1)}sp · 行高 1.65'),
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

final _readingFixture = ('Ordinary words fill a line. ' * 12).trimRight();
const _nextParagraph = 'Neighboring paragraph';
const _titleFixture = 'Layout control';
const _codeFixture = 'printf first\nprintf second';

Finder _richText(String text) => find.byWidgetPredicate(
  (widget) => widget is RichText && widget.text.toPlainText() == text,
);

Future<void> _showReadingFixture(WidgetTester tester) async {
  final chat = tester
      .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
      .runtime!;
  final text =
      '## $_titleFixture\n\n$_readingFixture\n\n$_nextParagraph\n\n'
      'Run `printf inline` here.\n\n~~~sh\n$_codeFixture\n~~~';
  const id = 'line-height-reading';
  chat.messages.add(OxChatMessage(id: id, text: text, isUser: false));
  chat.highlightMessage(id);
  await tester.pumpAndSettle();
}

({double advance, int lines}) _lineGeometry(
  WidgetTester tester,
  Finder target,
) {
  final paragraph = tester.renderObject<RenderParagraph>(target);
  final lines =
      paragraph
          .getBoxesForSelection(
            TextSelection(
              baseOffset: 0,
              extentOffset: paragraph.text.toPlainText().length,
            ),
          )
          .map((box) => box.top)
          .toSet()
          .toList()
        ..sort();
  expect(lines.length, greaterThanOrEqualTo(2));
  return (advance: lines[1] - lines[0], lines: lines.length);
}

class _GridProbe extends OxTerminalController {
  _GridProbe()
    : super(
        bridge: MethodChannelOxTerminalBridge(platformSupportedOverride: false),
      );

  final grids = <({int rows, int columns})>[];
  final _session = OxPtySessionEntry(
    id: 'line-height-fixture',
    name: '终端',
    shell: 'sh',
    cwd: '/',
    pid: 12,
    alive: true,
  );

  @override
  OxPtySessionEntry get activeSession => _session;

  @override
  Future<void> updateViewportGrid(int rows, int columns) async {
    grids.add((rows: rows, columns: columns));
  }

  @override
  Future<void> scrollToBottom() async {}
}

void main() {
  testWidgets('正文行高滑动预览、无障碍步进和冷开真实影响 Markdown 行距', (tester) async {
    _viewport(tester);
    final profile = _Profile(savedTheme: 1.2, savedScale: 1.0);
    final initial = await profile.mount(tester);
    await _showReadingFixture(tester);
    final body = _richText(_readingFixture);
    final next = _richText(_nextParagraph);
    final heading = _richText(_titleFixture);
    final code = _richText(_codeFixture);
    final inlineCode = _richText('printf inline');
    double groupGap() =>
        tester.getTopLeft(next).dy - tester.getBottomLeft(body).dy;
    TextStyle? style(Finder target) {
      final text = tester.widget<RichText>(target).text as TextSpan;
      return text.children?.singleOrNull?.style ?? text.style;
    }

    final before = _lineGeometry(tester, body);
    final initialHeight = style(body)!.height;
    final bodySize = style(body)!.fontSize;
    final initialGap = groupGap();
    final oldHeading = style(heading);
    final oldCode = _lineGeometry(tester, code);
    final oldCodeStyle = style(code);
    final oldInline = tester.getSize(inlineCode);

    await _openFontFromSearch(tester, initial.router);
    final slider = find.byKey(_lineHeightKey);
    await Scrollable.ensureVisible(tester.element(slider), alignment: .5);
    await tester.pumpAndSettle();
    expect(tester.widget<Slider>(slider).value, initialHeight);
    final track = tester.getRect(slider);
    final drag = await tester.startGesture(
      Offset(track.left + track.width * .62, track.center.dy),
    );
    await drag.moveTo(Offset(track.left + track.width * .88, track.center.dy));
    await tester.pump();
    final preview = tester.widget<Slider>(slider).value;
    expect(preview, greaterThan(1.8));
    expect(initial.providers.bodyLineHeightOverride, isNull);
    expect(profile.coldState()['bodyLineHeightOverride'], isNull);
    expect(
      find.text(
        '${bodySize!.toStringAsFixed(1)}sp · 行高 ${preview.toStringAsFixed(2)}',
      ),
      findsOneWidget,
    );
    await drag.up();
    await tester.pumpAndSettle();
    expect(initial.providers.bodyLineHeightOverride, closeTo(preview, .001));

    final semanticSlider = find.semantics.byLabel('行高倍率');
    expect(
      semanticSlider.evaluate().single.getSemanticsData().hasAction(
        SemanticsAction.increase,
      ),
      isTrue,
    );
    tester.semantics.increase(semanticSlider);
    await tester.pumpAndSettle();
    final applied = initial.providers.bodyLineHeightOverride!;
    expect(applied, closeTo(preview + .01, .001));
    expect(profile.coldState()['bodyLineHeightOverride'], applied);
    final archived = jsonDecode(
      initial.providers.backupService.exportJson(OxBackupScope.settingsOnly),
    ) as Map;
    expect((archived['data'] as Map)['bodyLineHeightOverride'], applied);
    expect(initial.providers.fontScaleOverride, isNull);

    initial.router.pop();
    initial.router.pop();
    await tester.pumpAndSettle();
    final after = _lineGeometry(tester, body);
    expect(after.lines, before.lines);
    expect(after.advance, greaterThan(before.advance + 2));
    expect(style(body)!.height, applied);
    expect(style(body)!.fontSize, bodySize);
    expect(groupGap(), closeTo(initialGap, .01));
    expect(style(heading), oldHeading);
    expect(_lineGeometry(tester, code), oldCode);
    expect(style(code), oldCodeStyle);
    expect(tester.getSize(inlineCode), oldInline);
    print(
      '正文行距 ${before.advance} → ${after.advance}，代码行距 ${oldCode.advance}，段间距 $initialGap',
    );

    final cold = await profile.mount(tester);
    await _showReadingFixture(tester);
    expect(cold.providers.bodyLineHeightOverride, applied);
    expect(_lineGeometry(tester, body), after);
    await _openFontFromSearch(tester, cold.router);
    expect(tester.widget<Slider>(slider).value, applied);
    await _tap(tester, find.text(_standard));
    expect(cold.providers.fontScaleOverride, 1);
    expect(cold.providers.bodyLineHeightOverride, applied);
    final follow = find.text('跟随主题行高');
    await tester.ensureVisible(follow);
    await tester.pumpAndSettle();
    await _tap(tester, follow);
    expect(cold.providers.bodyLineHeightOverride, isNull);
    expect(tester.widget<Slider>(slider).value, initialHeight);
    expect(profile.coldState()['bodyLineHeightOverride'], isNull);
    expect(profile.coldState()['fontScaleFollowsTheme'], isFalse);

    final inherited = await profile.mount(
      tester,
      initialPage: OxSubRouteId.appearanceFont,
    );
    expect(inherited.providers.bodyLineHeightOverride, isNull);
    expect(inherited.providers.fontScale, 1);
    _expectRendering(tester, 1, selected: _standard);
    await _finish(tester);
  }, variant: _android);

  testWidgets('独立正文行高保持终端画布的单元高度和已请求网格', (tester) async {
    _viewport(tester);
    final providers = OxAppProviders();
    final terminal = _GridProbe();
    addTearDown(providers.dispose);
    addTearDown(terminal.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListenableBuilder(
            listenable: providers,
            builder: (context, _) => OxThemeHost(
              controller: providers.themeController,
              bodyLineHeight: providers.bodyLineHeightOverride,
              child: SizedBox(
                width: 460,
                height: 380,
                child: OxTerminalCanvas(controller: terminal),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final input = find.descendant(
      of: find.byType(OxTerminalCanvas),
      matching: find.byWidgetPredicate((widget) => widget is EditableText),
    );
    expect(input, findsOneWidget);
    final originalTextStyle = tester.widget<EditableText>(input).style;
    final cellHeight = tester.getSize(input).height;
    final initialGrid = List.of(terminal.grids);
    expect(initialGrid, hasLength(1));
    expect(providers.updateBodyLineHeight(2.1), isTrue);
    await tester.pumpAndSettle();
    expect(OxThemeScope.of(tester.element(input)).typography.body.height, 2.1);
    expect(tester.widget<EditableText>(input).style, originalTextStyle);
    expect(tester.getSize(input).height, cellHeight);
    expect(terminal.grids, initialGrid);
    print('终端单元高 $cellHeight，初始网格 ${initialGrid.single}，正文行高调整后网格相同');
    await _finish(tester);
  }, variant: _android);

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
