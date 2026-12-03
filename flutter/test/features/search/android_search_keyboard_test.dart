import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/design_tokens/ox_sun_schedule.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_search_highlight.dart';
import 'package:orionekox/core/widgets/ox_segmented_control.dart';
import 'package:orionekox/features/appearance/font_settings_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/search/search_page.dart';
import 'package:orionekox/main.dart';

final _android = TargetPlatformVariant.only(TargetPlatform.android);
final _page = find.byType(SearchPage);
final _input = find.descendant(of: _page, matching: find.byType(EditableText));
final _scopes = find.descendant(
  of: _page,
  matching: find.byType(OxChoiceChipGroup<SearchScope>),
);
final _selected = find.descendant(
  of: _page,
  matching: find.byWidgetPredicate(
    (widget) =>
        widget is Semantics &&
        widget.properties.selected == true &&
        widget.properties.liveRegion == true,
  ),
);

void _phone(WidgetTester tester, {double height = 760, double inset = 0}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(320, height);
  tester.view.viewInsets = FakeViewPadding(bottom: inset);
  tester.platformDispatcher.textScaleFactorTestValue = 1.8;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

class _SearchFixture {
  _SearchFixture({OxBrightnessMode brightness = OxBrightnessMode.light}) {
    providers.themeController.setBrightnessMode(brightness);
    chat = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    addTearDown(providers.dispose);
    addTearDown(chat.dispose);
  }

  final providers = OxAppProviders();
  late final OxChatRuntimeController chat;
  final opened = <SearchResultHit>[];

  Future<void> mount(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: SearchPage(
            providers: providers,
            runtime: chat,
            onNavigateHit: opened.add,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

EditableText _editable(WidgetTester tester) =>
    tester.widget<EditableText>(_input);

Finder _title(String value) => find.descendant(
  of: _page,
  matching: find.byWidgetPredicate(
    (widget) => widget is OxSearchHighlight && widget.text == value,
  ),
);

String _selectedTitle(WidgetTester tester) {
  expect(_selected, findsOneWidget);
  return tester
      .widget<OxSearchHighlight>(
        find
            .descendant(of: _selected, matching: find.byType(OxSearchHighlight))
            .first,
      )
      .text;
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  final hit = target.hitTestable();
  expect(hit, findsOneWidget);
  await tester.tap(hit);
  await tester.pumpAndSettle();
}

Future<void> _scope(WidgetTester tester, String label) async {
  final chip = find.descendant(of: _scopes, matching: find.text(label));
  await tester.ensureVisible(chip);
  await tester.pumpAndSettle();
  await _tap(tester, chip);
}

Future<void> _type(WidgetTester tester, String text) async {
  if (!_editable(tester).focusNode.hasPrimaryFocus) await _tap(tester, _input);
  tester.testTextInput.enterText(text);
  await tester.pumpAndSettle();
  expect(_editable(tester).focusNode.hasPrimaryFocus, isTrue);
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pumpAndSettle();
}

Future<void> _finish(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Android 全局搜索用方向键逐条选择，Enter 与 Tab 打开对应行', (tester) async {
    _phone(tester, height: 620, inset: 280);
    final room = _SearchFixture();
    const query = '北岸观测';
    final sessions = {
      for (var i = 1; i <= 12; i++)
        '$query ${i.toString().padLeft(2, '0')}': room.chat
            .createSession(
              '$query ${i.toString().padLeft(2, '0')}',
              select: false,
            )
            .id,
    };
    await room.mount(tester);
    await _scope(tester, '会话');
    await _type(tester, query);
    expect(find.text('共 12 条'), findsOneWidget);
    expect(_selected, findsNothing);

    final available =
        tester.view.physicalSize.height - tester.view.viewInsets.bottom;
    var previous = '';
    for (var i = 0; i < 7; i++) {
      await _key(tester, LogicalKeyboardKey.arrowDown);
      final next = _selectedTitle(tester);
      expect(next, isNot(previous));
      previous = next;
      expect(_editable(tester).focusNode.hasPrimaryFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
      expect(_selected.hitTestable(), findsOneWidget);
      final bounds = tester.getRect(_selected);
      expect(bounds.top, greaterThanOrEqualTo(tester.getBottomLeft(_input).dy));
      expect(bounds.bottom, lessThanOrEqualTo(available + 1));
    }
    final resultPosition = Scrollable.of(tester.element(_selected)).position;
    expect(resultPosition.pixels, greaterThan(100));
    await _key(tester, LogicalKeyboardKey.arrowUp);
    final title = _selectedTitle(tester);
    expect(title, isNot(previous));
    await _key(tester, LogicalKeyboardKey.numpadEnter);
    expect(room.opened.single.sessionId, sessions[title]);

    tester.view.viewInsets = FakeViewPadding.zero;
    await _type(tester, '$query 01');
    expect(_selected, findsNothing);
    for (var i = 0; i < 14 && _selected.evaluate().isEmpty; i++) {
      await _key(tester, LogicalKeyboardKey.tab);
    }
    expect(_selectedTitle(tester), '$query 01');
    await _key(tester, LogicalKeyboardKey.enter);
    expect(room.opened.map((hit) => hit.sessionId), [
      sessions[title],
      sessions['$query 01'],
    ]);
    await _finish(tester);
  }, variant: _android);

  testWidgets('Android 全局搜索确认软键盘提交，保留中文组词和结果选择', (tester) async {
    _phone(tester);
    final room = _SearchFixture();
    final northA = room.chat.createSession('北岸观测 甲', select: false);
    final northB = room.chat.createSession('北岸观测 乙', select: false);
    final south = room.chat.createSession('南岸观测', select: false);
    final north = {northA.title: northA.id, northB.title: northB.id};
    await room.mount(tester);
    await _scope(tester, '会话');
    await _type(tester, '北岸观测');
    await _key(tester, LogicalKeyboardKey.arrowDown);
    final selectedBefore = _selectedTitle(tester);
    const composing = TextRange(start: 2, end: 4);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '北岸观测',
        selection: TextSelection.collapsed(offset: 4),
        composing: composing,
      ),
    );
    await tester.pumpAndSettle();
    await _key(tester, LogicalKeyboardKey.arrowDown);
    await _key(tester, LogicalKeyboardKey.enter);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(room.opened, isEmpty);
    expect(_selectedTitle(tester), selectedBefore);
    expect(_editable(tester).controller.value.composing, composing);
    expect(_editable(tester).focusNode.hasPrimaryFocus, isTrue);

    tester.testTextInput.enterText('南岸观测');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(room.opened, isEmpty);
    expect(_selectedTitle(tester), south.title);
    expect(_editable(tester).focusNode.hasFocus, isFalse);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(FocusManager.instance.primaryFocus?.debugLabel, '搜索结果');
    await _key(tester, LogicalKeyboardKey.enter);
    expect(room.opened.single.sessionId, south.id);

    await _type(tester, '北岸观测');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(room.opened, hasLength(1));
    expect(FocusManager.instance.primaryFocus?.debugLabel, '搜索结果');
    expect(find.text('共 2 条'), findsOneWidget);
    final first = _selectedTitle(tester);
    await _key(tester, LogicalKeyboardKey.arrowDown);
    final second = _selectedTitle(tester);
    expect(second, isNot(first));
    await _key(tester, LogicalKeyboardKey.enter);
    expect(room.opened.last.sessionId, north[second]);
    await _tap(tester, _title(first));
    expect(room.opened.map((hit) => hit.sessionId), [
      south.id,
      north[second],
      north[first],
    ]);

    await _type(tester, '南岸观测');
    await _key(tester, LogicalKeyboardKey.enter);
    expect(_selectedTitle(tester), south.title);
    expect(FocusManager.instance.primaryFocus?.debugLabel, '搜索结果');
    expect(room.opened, hasLength(3));

    await _type(tester, '没有同名的观测');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(_selected, findsNothing);
    expect(_editable(tester).focusNode.hasFocus, isFalse);
    expect(room.opened, hasLength(3));
    await _finish(tester);
  }, variant: _android);

  testWidgets('Android 全局搜索打开消息与设置，返回保留查询、选择和草稿', (tester) async {
    _phone(tester);
    final directory = Directory.systemTemp.createTempSync(
      'ox-search-keyboard-',
    );
    addTearDown(() => directory.deleteSync(recursive: true));
    final storage = OxPersistenceService(
      filePath: '${directory.path}/state.json',
    );
    storage.saveSync({'onboardingCompleted': true});
    final providers = OxAppProviders(persistence: storage);
    final router = OxRouter();
    addTearDown(providers.dispose);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      OxApp(persistence: storage, providers: providers, router: router),
    );
    await tester.pumpAndSettle();
    final chat = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    final original = chat.activeSession;
    final targets = <String, (String, String)>{};
    for (final (title, messageId) in [
      ('观测计划', 'north-report'),
      ('观测记录', 'south-report'),
    ]) {
      final session = chat.createSession(title, agentId: original.agentId);
      chat.messages.add(
        OxChatMessage(id: messageId, isUser: true, text: '归档标记现已收录。'),
      );
      targets[title] = (session.id, messageId);
    }
    chat.switchSession(original.id);
    chat.saveDraft('保留原会话草稿');
    await tester.pumpAndSettle();

    await _tap(tester, find.bySemanticsLabel('全局搜索'));
    final entry = router.activeSubEntry;
    expect(entry?.subRoute, OxSubRouteId.search);
    await _scope(tester, '会话');
    await _type(tester, '归档标记');
    await _key(tester, LogicalKeyboardKey.arrowDown);
    await _key(tester, LogicalKeyboardKey.arrowDown);
    final target = _selectedTitle(tester);
    final (sessionId, message) = targets[target]!;
    await _key(tester, LogicalKeyboardKey.enter);
    expect(chat.activeSessionId, sessionId);
    expect(chat.highlightedMessageId, message);
    await _tap(tester, find.bySemanticsLabel('返回搜索结果'));
    expect(router.activeSubEntry, same(entry));
    expect(chat.activeSessionId, original.id);
    expect(chat.currentDraft, '保留原会话草稿');
    expect(_editable(tester).controller.text, '归档标记');
    expect(_selectedTitle(tester), target);
    expect(
      tester.widget<OxChoiceChipGroup<SearchScope>>(_scopes).selectedValue,
      SearchScope.session,
    );

    await _scope(tester, '设置');
    await _type(tester, '字体设置');
    await _key(tester, LogicalKeyboardKey.arrowDown);
    await _key(tester, LogicalKeyboardKey.enter);
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.appearanceFont);
    expect(find.byType(FontSettingsPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.activeSubEntry, same(entry));
    expect(_editable(tester).controller.text, '字体设置');
    expect(_selectedTitle(tester), '字体设置');
    expect(
      tester.widget<OxChoiceChipGroup<SearchScope>>(_scopes).selectedValue,
      SearchScope.settings,
    );
    expect(chat.savedDraftOf(original.id), '保留原会话草稿');

    final picture = find
        .descendant(of: _page, matching: find.byTooltip('图片检索'))
        .hitTestable();
    expect(picture, findsOneWidget);
    await tester.tap(picture);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 420));
    expect(find.text('图片检索'), findsOneWidget);
    await _tap(tester, find.bySemanticsLabel('关闭面板'));
    expect(router.activeSubEntry, same(entry));
    expect(_editable(tester).controller.text, '字体设置');
    expect(_selectedTitle(tester), '字体设置');
    await _finish(tester);
  }, variant: _android);
}
