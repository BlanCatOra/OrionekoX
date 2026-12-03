import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

final _linux = TargetPlatformVariant.only(TargetPlatform.linux);
final _chat = find.byType(ChatWorkbenchPage);
final _composer = find.descendant(
  of: find.byKey(const ValueKey('chat_composer')),
  matching: find.byType(EditableText),
);
final _attachmentOptions = find.text('文件');

Finder _label(String label) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.label == label,
);

Future<({OxRouter router, OxPersistenceService disk})> _mount(
  WidgetTester tester,
) async {
  final directory = Directory.systemTemp.createTempSync(
    'ox-attachment-escape-',
  );
  addTearDown(() => directory.deleteSync(recursive: true));
  final disk = OxPersistenceService(filePath: '${directory.path}/state.json');
  disk.saveSync({'onboardingCompleted': true});
  final router = OxRouter();
  addTearDown(router.dispose);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(1440, 900);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(OxApp(persistence: disk, router: router));
  await tester.pumpAndSettle();
  return (router: router, disk: disk);
}

Future<void> _openTray(WidgetTester tester) async {
  await tester.tap(_label('添加附件'), kind: PointerDeviceKind.mouse);
  await tester.pumpAndSettle();
  expect(_attachmentOptions.hitTestable(), findsOneWidget);
}

Future<void> _pressEscape(WidgetTester tester) async {
  await tester.sendKeyEvent(LogicalKeyboardKey.escape);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('桌面 Esc 收起附件盘并恢复打开前的输入焦点和草稿', (tester) async {
    final (:router, :disk) = await _mount(tester);
    final runtime = tester.widget<ChatWorkbenchPage>(_chat).runtime!;
    final session = runtime.activeSession;
    const draft = '整理河岸观测记录';
    const selection = TextSelection(baseOffset: 1, extentOffset: 3);
    const filename = '河岸记录.txt';
    final file = File('${File(disk.filePath).parent.path}/$filename')
      ..writeAsStringSync('水位记录');
    final attachment = OxChatAttachment.local(
      id: 'river-notes',
      name: filename,
      path: file.path,
      bytes: file.lengthSync(),
    );
    runtime.addPendingAttachment(attachment);
    await tester.pumpAndSettle();
    final editor = tester.widget<EditableText>(_composer);

    await _openTray(tester);
    await _pressEscape(tester);
    expect(_attachmentOptions.hitTestable(), findsNothing);
    expect(editor.focusNode.hasFocus, isFalse);

    await tester.enterText(_composer, draft);
    editor.controller.selection = selection;
    await tester.pumpAndSettle();
    expect(editor.focusNode.hasPrimaryFocus, isTrue);
    await _openTray(tester);
    expect(editor.focusNode.hasFocus, isFalse);
    await _pressEscape(tester);

    expect(_attachmentOptions.hitTestable(), findsNothing);
    expect(_label('添加附件'), findsOneWidget);
    expect(editor.focusNode.hasPrimaryFocus, isTrue);
    expect(editor.controller.text, draft);
    expect(editor.controller.selection, selection);
    expect(router.tab, OxMainTab.chat);
    expect(router.activeSubEntry, isNull);
    expect(runtime.activeSession, same(session));
    expect(runtime.currentDraft, draft);
    expect(runtime.pendingAttachments.single, same(attachment));
    runtime.flushDraftNow();
    final saved = disk.loadSync();
    expect(saved['chatDrafts'][session.id], draft);
    expect(
      saved['chatPendingAttachments'][session.id].single['path'],
      file.path,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: _linux);

  testWidgets('附件盘上方菜单和弹窗优先收到 Esc', (tester) async {
    await _mount(tester);
    await _openTray(tester);

    await tester.tap(_label('更多操作'));
    await tester.pumpAndSettle();
    final menu = find.text('语音对话');
    expect(menu.hitTestable(), findsOneWidget);
    await _pressEscape(tester);
    expect(menu.hitTestable(), findsNothing);
    expect(_attachmentOptions.hitTestable(), findsOneWidget);

    await tester.tap(find.text('一起听').hitTestable());
    await tester.pumpAndSettle();
    final dialog = find.text('网易云一起听');
    expect(dialog, findsOneWidget);
    await _pressEscape(tester);
    expect(dialog, findsNothing);
    expect(_attachmentOptions.hitTestable(), findsOneWidget);

    await _pressEscape(tester);
    expect(_attachmentOptions.hitTestable(), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: _linux);

  testWidgets('输入法占位或组合文字期间 Esc 留给输入法', (tester) async {
    await _mount(tester);
    await _openTray(tester);
    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    await tester.pumpAndSettle();
    await _pressEscape(tester);
    expect(_label('收起附件面板'), findsOneWidget);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();

    final focus = FocusNode();
    final controller = TextEditingController();
    addTearDown(focus.dispose);
    addTearDown(controller.dispose);
    final entry = OverlayEntry(
      builder: (_) => Positioned(
        top: 80,
        left: 100,
        width: 240,
        child: Material(
          child: Focus(
            canRequestFocus: false,
            onKeyEvent: (_, event) =>
                event.logicalKey == LogicalKeyboardKey.escape
                ? KeyEventResult.skipRemainingHandlers
                : KeyEventResult.ignored,
            child: TextField(
              key: const ValueKey('inline-editor'),
              focusNode: focus,
              controller: controller,
            ),
          ),
        ),
      ),
    );
    Overlay.of(tester.element(_chat)).insert(entry);
    try {
      await tester.pumpAndSettle();
      await tester.showKeyboard(find.byKey(const ValueKey('inline-editor')));
      const composing = TextEditingValue(
        text: 'hai',
        selection: TextSelection.collapsed(offset: 3),
        composing: TextRange(start: 0, end: 3),
      );
      tester.testTextInput.updateEditingValue(composing);
      await tester.pumpAndSettle();
      expect(focus.hasPrimaryFocus, isTrue);
      expect(controller.value, composing);
      await _pressEscape(tester);
      expect(_attachmentOptions.hitTestable(), findsOneWidget);
      expect(controller.value, composing);
      expect(focus.hasPrimaryFocus, isTrue);

      tester.testTextInput.updateEditingValue(
        composing.copyWith(composing: TextRange.empty),
      );
      await tester.pumpAndSettle();
      await _pressEscape(tester);
      expect(_attachmentOptions.hitTestable(), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      entry.remove();
      await tester.pumpAndSettle();
      entry.dispose();
    }
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: _linux);
}
