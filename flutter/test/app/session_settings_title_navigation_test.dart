import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart' show TextSelection;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/agent/waifu_rules_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/session_settings_page.dart';
import 'package:orionekox/features/providers/providers_page.dart';
import 'package:orionekox/main.dart';

const _originalTitle = '河岸观测';
const _otherTitle = '馆藏目录';
const _draft = '河岸观测笔记';
const _saved = '河岸观测记录';
const _caret = TextSelection(baseOffset: 1, extentOffset: 3);

final _settings = find.byType(SessionSettingsPage);
final _nameField = find.descendant(
  of: _settings,
  matching: find.byType(EditableText),
);

class _Fixture {
  _Fixture(this.router, this.runtime, this.disk, this.session, this.other);

  final OxRouter router;
  final OxChatRuntimeController runtime;
  final OxPersistenceService disk;
  final OxChatSessionMeta session;
  final OxChatSessionMeta other;

  static Future<_Fixture> open(WidgetTester tester) async {
    final isAndroid = defaultTargetPlatform == TargetPlatform.android;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = isAndroid
        ? const Size(412, 880)
        : const Size(954, 720);
    addTearDown(tester.view.reset);
    final folder = Directory.systemTemp.createTempSync('ox-session-settings-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final disk = OxPersistenceService(filePath: '${folder.path}/state.json');
    disk.saveSync({'onboardingCompleted': true});
    final providers = OxAppProviders(persistence: disk)..restoreFromDisk();
    final router = OxRouter();
    addTearDown(providers.dispose);
    addTearDown(router.dispose);
    await tester.pumpWidget(
      OxApp(router: router, providers: providers, persistence: disk),
    );
    await tester.pumpAndSettle();

    final runtime = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    final other = runtime.createSession(_otherTitle, select: false);
    final session = runtime.createSession(_originalTitle);
    runtime.messages.addAll([
      OxChatMessage(id: 'question', isUser: true, text: '记下两项观测。'),
      OxChatMessage(
        id: 'reply',
        isUser: false,
        text: '东方有云。河水平稳。',
        turnId: 'question',
        replySegments: const [
          OxReplySegment('东方有云。', 1),
          OxReplySegment('河水平稳。', 2),
        ],
      ),
    ]);
    runtime.flushDraftNow();
    runtime.notifyListeners();
    await tester.pumpAndSettle();
    return _Fixture(router, runtime, disk, session, other);
  }

  Map<String, dynamic> coldRead() =>
      OxPersistenceService(filePath: disk.filePath).loadSync();

  Map titles() => {
    for (final row in (coldRead()['chatSessions'] as List).cast<Map>())
      row['id']: row['title'],
  };

  Future<void> openSettings(WidgetTester tester) async {
    await _tap(tester, find.bySemanticsLabel('更多操作'));
    await _tap(tester, find.text('会话设置'));
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.chatSessionSettings);
    expect(_settings, findsOneWidget);
  }

  Future<void> openProviders(WidgetTester tester) async {
    await _tap(tester, find.text('推理参数'));
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.providers);
    expect(find.byType(ProvidersPage), findsOneWidget);
    expect(_settings, findsNothing);
  }
}

EditableText _editor(WidgetTester tester) =>
    tester.widget<EditableText>(_nameField);

Future<void> _tap(WidgetTester tester, Finder target) async {
  final control = target.hitTestable();
  expect(control, findsOneWidget);
  await tester.tap(control);
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) =>
    _tap(tester, find.bySemanticsLabel('返回'));

Future<void> _editName(WidgetTester tester, String text) async {
  await tester.enterText(_nameField, text);
  _editor(tester).focusNode.unfocus();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    '推理参数页往返保留未保存会话名称，和切句返回一致',
    (tester) async {
      final fixture = await _Fixture.open(tester);
      final originalMessages = fixture.coldRead()['chatMessages'] as Map;
      expect(
        (originalMessages[fixture.session.id] as List).last['replySegments'],
        hasLength(2),
      );
      await fixture.openSettings(tester);
      final settingsEntry = fixture.router.activeSubEntry;
      final initial = _editor(tester).controller;
      await _editName(tester, _draft);
      initial.selection = _caret;
      await tester.pump();

      await fixture.openProviders(tester);
      await _back(tester);
      expect(fixture.router.activeSubEntry, same(settingsEntry));
      expect(_editor(tester).controller, isNot(same(initial)));
      expect(_editor(tester).controller.text, _draft);
      expect(_editor(tester).controller.selection, _caret);
      expect(_editor(tester).focusNode.hasFocus, isFalse);
      expect(fixture.titles()[fixture.session.id], _originalTitle);

      final beforeRules = _editor(tester).controller;
      await _tap(tester, find.text('切句'));
      expect(find.byType(WaifuRulesPage), findsOneWidget);
      await _back(tester);
      expect(_editor(tester).controller, same(beforeRules));
      expect(_editor(tester).controller.text, _draft);

      await fixture.openProviders(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(fixture.router.activeSubEntry, same(settingsEntry));
      expect(_editor(tester).controller.text, _draft);
      expect(fixture.titles()[fixture.session.id], _originalTitle);

      await _editName(tester, _saved);
      await _tap(tester, find.text('保存'));
      expect(find.text('已保存会话名称'), findsOneWidget);
      await fixture.openProviders(tester);
      await _back(tester);
      expect(_editor(tester).controller.text, _saved);
      expect(fixture.titles()[fixture.session.id], _saved);
      expect(fixture.titles()[fixture.other.id], _otherTitle);
      expect(fixture.coldRead()['chatMessages'], equals(originalMessages));

      await _back(tester);
      expect(fixture.router.activeSubEntry, isNull);
      expect(fixture.runtime.activeSession.id, fixture.session.id);
      expect(
        find.descendant(
          of: find.byType(ChatWorkbenchPage),
          matching: find.text(_saved),
        ),
        findsWidgets,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.linux,
    }),
  );

  testWidgets('设置页草稿归属原会话，关闭设置后重新进入读取正式标题', (tester) async {
    final fixture = await _Fixture.open(tester);
    await fixture.openSettings(tester);
    await _editName(tester, _draft);
    await fixture.openProviders(tester);
    fixture.runtime.switchSession(fixture.other.id);
    await tester.pumpAndSettle();
    await _back(tester);
    expect(_editor(tester).controller.text, _draft);
    await _tap(tester, find.text('保存'));
    expect(fixture.runtime.activeSession.id, fixture.other.id);
    expect(fixture.titles()[fixture.session.id], _draft);
    expect(fixture.titles()[fixture.other.id], _otherTitle);

    await _editName(tester, '本次放弃的名称');
    await fixture.openProviders(tester);
    await _back(tester);
    expect(_editor(tester).controller.text, '本次放弃的名称');
    await _back(tester);
    await fixture.openSettings(tester);
    expect(_editor(tester).controller.text, _otherTitle);

    await _back(tester);
    fixture.runtime.switchSession(fixture.session.id);
    await tester.pumpAndSettle();
    await fixture.openSettings(tester);
    expect(_editor(tester).controller.text, _draft);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
