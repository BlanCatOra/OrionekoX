import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show TextSelection;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

const _screen = Size(1920, 864);
const _density = 2.1;
const _statusBar = FakeViewPadding(top: 61);
const _keyboard = FakeViewPadding(bottom: 548);
const _mediumKeyboard = FakeViewPadding(bottom: 310);
const _roomyKeyboard = FakeViewPadding(bottom: 200);
const _draft = '先整理步道记录。\n补充路口的位置。';
const _caret = TextSelection.collapsed(offset: 4);
final _android = TargetPlatformVariant.only(TargetPlatform.android);
final _composer = find.byKey(const ValueKey('chat_composer'));
final _input = find.descendant(
  of: _composer,
  matching: find.byType(EditableText),
);
final _navigation = find.byKey(const ValueKey('chat-navigation'));
final _inlineAttachments = find.descendant(
  of: _composer,
  matching: find.byWidgetPredicate(
    (widget) =>
        widget is SingleChildScrollView &&
        widget.scrollDirection == Axis.horizontal,
  ),
);

Finder _attachment(String name) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.label == '预览附件 $name',
);

Finder _fileName(String name) =>
    find.descendant(of: _attachment(name), matching: find.text(name));

EditableText _editor(WidgetTester tester) =>
    tester.widget<EditableText>(_input);

class _Fixture {
  _Fixture(this.runtime, this.disk, this.session, this.files, this.router);

  final OxChatRuntimeController runtime;
  final OxPersistenceService disk;
  final OxChatSessionMeta session;
  final List<OxChatAttachment> files;
  final OxRouter router;

  static Future<_Fixture> open(
    WidgetTester tester,
    List<String> names, {
    double textScale = 1,
    bool history = false,
  }) async {
    tester.view.devicePixelRatio = _density;
    tester.view.physicalSize = _screen;
    tester.view.viewPadding = _statusBar;
    tester.view.padding = _statusBar;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final root = Directory.systemTemp.createTempSync('ox-landscape-draft-');
    addTearDown(() => root.deleteSync(recursive: true));
    final disk = OxPersistenceService(filePath: '${root.path}/state.json');
    disk.saveSync({'onboardingCompleted': true});
    final providers = OxAppProviders(persistence: disk)..restoreFromDisk();
    addTearDown(providers.dispose);
    final router = OxRouter();
    addTearDown(router.dispose);
    await tester.pumpWidget(
      OxApp(providers: providers, persistence: disk, router: router),
    );
    await tester.pumpAndSettle();
    final runtime = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    final session = runtime.createSession('沿河步道');
    runtime.messages.clear();
    if (history) {
      runtime.messages.add(
        OxChatMessage(id: 'trail-history', isUser: true, text: '上午沿河巡查。'),
      );
    }
    final documents = [
      for (final name in names)
        File('${root.path}/$name')..writeAsStringSync(_document(name)),
    ];
    final files = [
      for (final (index, document) in documents.indexed)
        OxChatAttachment.local(
          id: 'trail-notes-$index',
          name: names[index],
          path: document.path,
          bytes: document.lengthSync(),
        ),
    ];
    expect(runtime.addPendingAttachments(files, session: session), isTrue);
    await tester.pumpAndSettle();
    return _Fixture(runtime, disk, session, files, router);
  }

  void expectDraftOnDisk() {
    final saved = OxPersistenceService(filePath: disk.filePath).loadSync();
    expect(saved['chatDrafts'][session.id], _draft);
    final persisted = saved['chatPendingAttachments'][session.id] as List;
    expect(persisted.map((row) => row['path']), files.map((file) => file.path));
  }
}

String _document(String fileName) => '这是$fileName里的附件原文。';

Future<void> _editWithKeyboard(
  WidgetTester tester,
  FakeViewPadding keyboard,
) async {
  await tester.enterText(_input, _draft);
  tester.view.viewInsets = keyboard;
  await tester.pumpAndSettle();
  _editor(tester).controller.selection = _caret;
  expect(_editor(tester).focusNode.hasPrimaryFocus, isTrue);
  expect(tester.testTextInput.isVisible, isTrue);
}

void _expectInsideClearArea(
  WidgetTester tester,
  Finder target,
  FakeViewPadding keyboard,
) {
  final bounds = tester.getRect(target);
  final toolbarBottom =
      _statusBar.top / _density + ChatWorkbenchPage.navigationHeight;
  expect(bounds.top, greaterThanOrEqualTo(toolbarBottom - 0.5));
  expect(
    bounds.bottom,
    lessThanOrEqualTo((_screen.height - keyboard.bottom) / _density + 0.5),
  );
}

Future<void> _finish(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox.shrink());
}

void main() {
  testWidgets('高键盘下可横划待发文件并预览，顶栏空白不触发附件', (tester) async {
    const names = ['东岸步道巡查记录一.txt', '北段护栏巡查记录二.txt', '木栈道巡查记录三.txt'];
    final fixture = await _Fixture.open(tester, names);
    expect(_inlineAttachments, findsNothing);
    expect(_fileName(names.first).hitTestable(), findsOneWidget);
    await _editWithKeyboard(tester, _keyboard);
    expect(_navigation, findsOneWidget);
    expect(_inlineAttachments, findsOneWidget);
    expect(_fileName(names.first).hitTestable(), findsOneWidget);
    _expectInsideClearArea(tester, _attachment(names.first), _keyboard);
    _expectInsideClearArea(tester, _input, _keyboard);
    expect(
      tester.getRect(_attachment(names.first)).height,
      greaterThanOrEqualTo(44),
    );

    await tester.tapAt(const Offset(415 / _density, 122 / _density));
    await tester.pumpAndSettle();
    expect(find.textContaining('附件预览 · '), findsNothing);
    expect(fixture.router.activeSubEntry, isNull);
    expect(_inlineAttachments, findsOneWidget);
    expect(_editor(tester).focusNode.hasPrimaryFocus, isTrue);
    expect(_fileName(names.last).hitTestable(), findsNothing);
    await tester.drag(_inlineAttachments, const Offset(-510, 0));
    await tester.pumpAndSettle();
    expect(_fileName(names.last).hitTestable(), findsOneWidget);
    _expectInsideClearArea(tester, _attachment(names.last), _keyboard);
    expect(_editor(tester).focusNode.hasPrimaryFocus, isTrue);
    expect(tester.testTextInput.isVisible, isTrue);

    await tester.tap(_fileName(names.last));
    tester.view.resetViewInsets();
    await tester.pump();
    final title = find.text('附件预览 · ${names.last}');
    expect(title, findsOneWidget);
    final body = find.text(_document(names.last));
    for (var attempt = 0; attempt < 40 && body.evaluate().isEmpty; attempt++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(body, findsOneWidget);
    expect(tester.testTextInput.isVisible, isFalse);
    tester.testTextInput.log.clear();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(title, findsNothing);
    expect(_editor(tester).focusNode.hasPrimaryFocus, isTrue);
    expect(_editor(tester).controller.text, _draft);
    expect(_editor(tester).controller.selection, _caret);
    expect(
      tester.testTextInput.log.map((event) => event.method),
      contains('TextInput.show'),
    );
    tester.view.viewInsets = _keyboard;
    await tester.pumpAndSettle();
    expect(_inlineAttachments, findsOneWidget);
    _expectInsideClearArea(tester, _input, _keyboard);
    expect(fixture.runtime.pendingAttachments, fixture.files);
    fixture.runtime.flushDraftNow();
    fixture.expectDraftOnDisk();
    await _finish(tester);
  }, variant: _android);

  testWidgets('大字号短窗展示完整文件名，空间充足时回到独立附件行', (tester) async {
    const name = '现场.txt';
    final fixture = await _Fixture.open(
      tester,
      [name],
      textScale: 1.8,
      history: true,
    );
    await _editWithKeyboard(tester, _roomyKeyboard);
    expect(_inlineAttachments, findsNothing);
    expect(_fileName(name).hitTestable(), findsOneWidget);
    _expectInsideClearArea(tester, _attachment(name), _roomyKeyboard);
    tester.view.viewInsets = _mediumKeyboard;
    await tester.pumpAndSettle();
    expect(_inlineAttachments, findsOneWidget);
    expect(_fileName(name).hitTestable(), findsOneWidget);
    _expectInsideClearArea(tester, _attachment(name), _mediumKeyboard);
    tester.view.viewInsets = _keyboard;
    await tester.pumpAndSettle();
    expect(_inlineAttachments, findsOneWidget);
    expect(_fileName(name).hitTestable(), findsOneWidget);
    _expectInsideClearArea(tester, _attachment(name), _keyboard);
    final label = tester.renderObject<RenderParagraph>(_fileName(name));
    expect(label.didExceedMaxLines, isFalse);
    final title = find.descendant(
      of: _navigation,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label?.startsWith('会话标题：沿河步道') == true,
      ),
    );
    expect(title, findsOneWidget);
    expect(
      tester.getRect(title).bottom,
      lessThanOrEqualTo(
        _statusBar.top / _density + ChatWorkbenchPage.navigationHeight,
      ),
    );
    expect(_editor(tester).focusNode.hasPrimaryFocus, isTrue);
    expect(_editor(tester).controller.text, _draft);

    tester.testTextInput.hide();
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(_inlineAttachments, findsNothing);
    expect(_fileName(name).hitTestable(), findsOneWidget);
    fixture.runtime.flushDraftNow();
    fixture.expectDraftOnDisk();
    await _finish(tester);
  }, variant: _android);
}
