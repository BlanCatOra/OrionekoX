import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show LogicalKeyboardKey, TextSelection;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

const _fileName = '步道记录.txt';
const _document = '路口向左，再沿河岸走。';
const _draft = '先整理这一份步道记录。';
const _otherDraft = '另一条会话的备注。';
const _selection = TextSelection.collapsed(offset: 3);
const _keyboard = FakeViewPadding(bottom: 280);
final _android = TargetPlatformVariant.only(TargetPlatform.android);
final _input = find.descendant(
  of: find.byType(ChatWorkbenchPage),
  matching: find.byType(EditableText),
);
final _preview = find.text('附件预览 · $_fileName');

enum _Dismiss { button, backdrop, systemBack }

class _Fixture {
  _Fixture(this.runtime, this.disk, this.attachment, this.origin, this.other);

  final OxChatRuntimeController runtime;
  final OxPersistenceService disk;
  final OxChatAttachment attachment;
  final OxChatSessionMeta origin;
  final OxChatSessionMeta other;

  static Future<_Fixture> open(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 900);
    addTearDown(tester.view.reset);
    final directory = Directory.systemTemp.createTempSync('ox-preview-input-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/$_fileName')
      ..writeAsStringSync(_document);
    final disk = OxPersistenceService(filePath: '${directory.path}/state.json');
    disk.saveSync({'onboardingCompleted': true});
    final providers = OxAppProviders(persistence: disk)..restoreFromDisk();
    addTearDown(providers.dispose);
    await tester.pumpWidget(OxApp(providers: providers, persistence: disk));
    await tester.pumpAndSettle();
    final runtime = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    final other = runtime.createSession('另一段步道');
    runtime.saveDraft(_otherDraft);
    runtime.flushDraftNow();
    final origin = runtime.createSession('沿河步道');
    runtime.saveDraft(_draft);
    runtime.flushDraftNow();
    final attachment = OxChatAttachment.local(
      id: 'walking-notes',
      name: _fileName,
      path: file.path,
      bytes: file.lengthSync(),
    );
    expect(
      runtime.addPendingAttachments([attachment], session: origin),
      isTrue,
    );
    runtime.switchSession(other.id);
    runtime.switchSession(origin.id);
    await tester.pumpAndSettle();
    expect(_editor(tester).controller.text, _draft);
    return _Fixture(runtime, disk, attachment, origin, other);
  }

  void expectOriginalDraft() {
    final saved = OxPersistenceService(filePath: disk.filePath).loadSync();
    expect(saved['chatDrafts'][origin.id], _draft);
    expect(saved['chatDrafts'][other.id], _otherDraft);
    final files = saved['chatPendingAttachments'][origin.id] as List;
    expect(files, hasLength(1));
    expect(files.single['path'], attachment.path);
  }
}

EditableText _editor(WidgetTester tester) =>
    tester.widget<EditableText>(_input);

int _keyboardShows(WidgetTester tester) => tester.testTextInput.log
    .where((call) => call.method == 'TextInput.show')
    .length;

Future<void> _startEditing(WidgetTester tester) async {
  await tester.enterText(_input, _draft);
  tester.view.viewInsets = _keyboard;
  await tester.pumpAndSettle();
  _editor(tester).controller.selection = _selection;
  await tester.pumpAndSettle();
  expect(_editor(tester).focusNode.hasPrimaryFocus, isTrue);
  expect(tester.testTextInput.isVisible, isTrue);
}

Future<void> _openPreview(WidgetTester tester) async {
  final attachment = find.byWidgetPredicate(
    (widget) =>
        widget is Semantics && widget.properties.label == '预览附件 $_fileName',
  );
  expect(attachment, findsOneWidget);
  final fileName = find.descendant(
    of: attachment,
    matching: find.text(_fileName),
  );
  expect(fileName.hitTestable(), findsOneWidget);
  await tester.tap(fileName);
  tester.view.resetViewInsets();
  await tester.pump();
  expect(_preview, findsOneWidget);
  final text = find.text(_document);
  for (var attempt = 0; attempt < 40 && text.evaluate().isEmpty; attempt++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(text, findsOneWidget);
  await tester.pumpAndSettle();
  expect(tester.testTextInput.isVisible, isFalse);
  tester.testTextInput.log.clear();
}

Future<void> _dismiss(WidgetTester tester, _Dismiss method) async {
  switch (method) {
    case _Dismiss.button:
      await tester.tap(find.bySemanticsLabel('关闭面板'));
    case _Dismiss.backdrop:
      final barrier = find.byType(ModalBarrier).last;
      final bounds = tester.getRect(barrier);
      await tester.tapAt(Offset(bounds.center.dx, bounds.top + 24));
    case _Dismiss.systemBack:
      await tester.binding.handlePopRoute();
  }
  await tester.pumpAndSettle();
  expect(_preview, findsNothing);
}

Future<void> _finish(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox.shrink());
}

Finder _chip(String name) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.label == '预览附件 $name',
);

String _paintedName(WidgetTester tester, String name) {
  final spans = find.descendant(
    of: _chip(name),
    matching: find.byType(RichText),
  );
  final painted = StringBuffer();
  for (final element in spans.evaluate()) {
    final paragraph = element.renderObject! as RenderParagraph;
    final text = paragraph.text.toPlainText();
    if (text.isEmpty || !name.contains(text)) continue;
    for (var i = 0; i < text.length; i++) {
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: i, extentOffset: i + 1),
      );
      if (boxes.any(
        (box) =>
            box.right > box.left &&
            box.left >= -0.5 &&
            box.right <= paragraph.size.width + 0.5,
      ))
        painted.write(text[i]);
    }
  }
  return painted.toString();
}

void main() {
  testWidgets('窄屏大字号可以从待发附件标签区分两个版本的文件', (tester) async {
    final fixture = await _Fixture.open(tester);
    tester.view.physicalSize = const Size(360, 900);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    fixture.runtime.removePendingAttachment(fixture.attachment.id);
    for (final suffix in ['v03.pdf', 'v04.pdf']) {
      final name = 'Riverside-project-design-review-$suffix';
      fixture.runtime.addPendingAttachments([
        OxChatAttachment.local(
          id: suffix,
          path: '/tmp/$name',
          name: name,
          bytes: 8,
        ),
      ], session: fixture.origin);
    }
    await tester.pumpAndSettle();
    for (final suffix in ['v03.pdf', 'v04.pdf']) {
      final name = 'Riverside-project-design-review-$suffix';
      await tester.ensureVisible(_chip(name));
      await tester.pumpAndSettle();
      final visible = _paintedName(tester, name);
      expect(visible, contains(suffix), reason: '标签绘出的字符为 $visible');
    }
    await _finish(tester);
  }, variant: _android);

  testWidgets('键盘从待发附件预览移到移除并保留会话草稿', (tester) async {
    final fixture = await _Fixture.open(tester);
    final name = fixture.attachment.name;
    final preview = find.descendant(of: _chip(name), matching: find.text(name));
    final target = find.byWidgetPredicate(
      (widget) =>
          widget is Semantics && widget.properties.label == '移除附件 $name',
    );
    // 先从键盘进入文件预览的焦点，再前进到同一行的移除操作。
    Focus.of(tester.element(preview)).requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    final focus = FocusManager.instance.primaryFocus!.context! as Element;
    expect(
      target.evaluate().single == focus ||
          find
              .ancestor(
                of: find.byElementPredicate(
                  (element) => identical(element, focus),
                ),
                matching: target,
              )
              .evaluate()
              .isNotEmpty,
      isTrue,
      reason: 'Tab 应聚焦此附件的移除按钮',
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(fixture.runtime.pendingAttachments, isEmpty);
    expect(_preview, findsNothing);
    expect(_editor(tester).controller.text, _draft);
    await _finish(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('离开会话后旧附件按钮不能移除另一个会话的同 ID 文件', (tester) async {
    final fixture = await _Fixture.open(tester);
    final target = find.byWidgetPredicate(
      (widget) =>
          widget is Semantics &&
          widget.properties.label == '移除附件 ${fixture.attachment.name}',
    );
    final remove = tester.widget<Semantics>(target).properties.onTap!;
    fixture.runtime.switchSession(fixture.other.id);
    final next = OxChatAttachment.local(
      id: fixture.attachment.id,
      name: '另一份.txt',
      path: fixture.attachment.path,
      bytes: fixture.attachment.bytes,
    );
    fixture.runtime.addPendingAttachments([next], session: fixture.other);
    remove();
    await tester.pumpAndSettle();
    expect(fixture.runtime.pendingAttachments.single, same(next));
    expect(_editor(tester).controller.text, _otherDraft);
    await _finish(tester);
  }, variant: _android);

  for (final (method, label) in [
    (_Dismiss.button, '关闭按钮'),
    (_Dismiss.backdrop, '遮罩点击'),
    (_Dismiss.systemBack, '系统返回'),
  ]) {
    testWidgets('$label关闭待发附件预览后恢复原输入焦点和光标', (tester) async {
      final fixture = await _Fixture.open(tester);
      await _startEditing(tester);
      await _openPreview(tester);
      await _dismiss(tester, method);
      final editor = _editor(tester);
      expect(fixture.runtime.activeSession, same(fixture.origin));
      expect(editor.focusNode.hasPrimaryFocus, isTrue);
      expect(editor.controller.text, _draft);
      expect(editor.controller.selection, _selection);
      expect(tester.testTextInput.isVisible, isTrue);
      expect(_keyboardShows(tester), greaterThan(0));
      expect(
        tester.testTextInput.editingState?['selectionBase'],
        _selection.baseOffset,
      );
      expect(
        tester.testTextInput.editingState?['selectionExtent'],
        _selection.extentOffset,
      );

      tester.view.viewInsets = _keyboard;
      await tester.pumpAndSettle();
      expect(
        tester.getRect(_input).bottom,
        lessThanOrEqualTo(900 - _keyboard.bottom),
      );
      expect(
        fixture.runtime.pendingAttachments.single,
        same(fixture.attachment),
      );
      fixture.expectOriginalDraft();
      await _finish(tester);
    }, variant: _android);
  }

  for (final (previouslyEdited, label) in [
    (false, '原本未编辑'),
    (true, '主动收起键盘后'),
  ]) {
    testWidgets('$label预览待发附件，关闭后不唤起输入法', (tester) async {
      final fixture = await _Fixture.open(tester);
      if (previouslyEdited) {
        await _startEditing(tester);
        tester.testTextInput.hide();
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        expect(_editor(tester).focusNode.hasPrimaryFocus, isTrue);
      } else {
        expect(_editor(tester).focusNode.hasPrimaryFocus, isFalse);
      }
      await _openPreview(tester);
      await _dismiss(tester, _Dismiss.systemBack);
      expect(_editor(tester).focusNode.hasPrimaryFocus, isFalse);
      expect(_keyboardShows(tester), 0);
      expect(tester.testTextInput.isVisible, isFalse);
      expect(_editor(tester).controller.text, _draft);
      fixture.expectOriginalDraft();
      await _finish(tester);
    }, variant: _android);
  }

  testWidgets('预览期间切换会话，关闭后不接管另一会话的输入', (tester) async {
    final fixture = await _Fixture.open(tester);
    await _startEditing(tester);
    await _openPreview(tester);
    fixture.runtime.switchSession(fixture.other.id);
    await tester.pumpAndSettle();
    expect(find.text('已离开原会话。'), findsOneWidget);
    await _dismiss(tester, _Dismiss.button);
    expect(_editor(tester).controller.text, _otherDraft);
    expect(_editor(tester).focusNode.hasPrimaryFocus, isFalse);
    expect(_keyboardShows(tester), 0);
    fixture.expectOriginalDraft();
    await _finish(tester);
  }, variant: _android);
}
