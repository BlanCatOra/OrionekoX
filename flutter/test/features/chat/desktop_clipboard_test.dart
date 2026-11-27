import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('orionekox/incoming_share');
  final linux = TargetPlatformVariant.only(TargetPlatform.linux);
  final pending = <Completer<Map>>[];
  late Directory root;
  late OxPersistenceService storage;
  late OxAppProviders providers;
  late OxChatRuntimeController chat;
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a9b4AAAAASUVORK5CYII=',
  );

  setUp(() {
    root = Directory.systemTemp.createTempSync('chat-clipboard-');
    storage = OxPersistenceService(filePath: '${root.path}/state.json');
    providers = OxAppProviders(persistence: storage);
    chat = OxChatRuntimeController(
      persistence: storage,
      appProviders: providers,
      seedInitialDemo: false,
    );
    messenger.setMockMethodCallHandler(channel, (call) {
      expect(call.method, 'readChatClipboard');
      expect(call.arguments, OxFilePickerService.maxAttachmentBytes);
      final response = Completer<Map>();
      pending.add(response);
      return response.future;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    pending.clear();
    chat.dispose();
    providers.dispose();
    root.deleteSync(recursive: true);
  });

  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(
      OxThemeScope(
        tokens: OxThemes.paperInk,
        child: MaterialApp(
          home: Scaffold(
            body: ChatWorkbenchPage(providers: providers, runtime: chat),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    expect(pending, isEmpty);
  }

  Future<void> press(WidgetTester tester) async {
    final count = pending.length;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(pending.length, count + 1);
  }

  Future<void> waitFor(WidgetTester tester, bool Function() matches) async {
    for (var i = 0; !matches() && i < 100; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(matches(), isTrue);
  }

  testWidgets('Ctrl+V 按选区插入纯文字，文件管理器粘贴保留正文并去重', (tester) async {
    await show(tester);
    await tester.enterText(find.byType(TextField), '左中右');
    final field = tester.state<EditableTextState>(find.byType(EditableText));
    field.widget.controller.selection = const TextSelection(
      baseOffset: 2,
      extentOffset: 1,
    );
    await press(tester);
    pending.last.complete({'text': 'ab'});
    await tester.pump();
    expect(field.textEditingValue.text, '左ab右');
    expect(
      field.textEditingValue.selection,
      const TextSelection.collapsed(offset: 3),
    );
    final a = File('${root.path}/有 空格.md')..writeAsStringSync('原件');
    await press(tester);
    pending.last.complete({
      'paths': [a.path, a.path],
    });
    await waitFor(tester, () => chat.pendingAttachments.length == 1);
    expect(chat.pendingAttachments.single.path, a.path);
    expect(chat.currentDraft, '左ab右');
    expect(chat.messages, isEmpty);
    expect(a.readAsStringSync(), '原件');
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: linux);

  testWidgets('截图写入私有目录，重复粘贴只有一份，重启后可读取', (tester) async {
    await show(tester);
    final before = chat.activeSessionId;
    await press(tester);
    pending.last.complete({'png': png});
    await waitFor(tester, () => chat.pendingAttachments.isNotEmpty);
    final image = chat.pendingAttachments.single;
    expect(image.kind, OxAttachmentKind.image);
    expect(File(image.path).readAsBytesSync(), png);
    expect(File(image.path).parent.statSync().mode & 0x3f, 0);
    await press(tester);
    pending.last.complete({'png': png});
    await waitFor(tester, () => pending.length == 2);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    expect(Directory('${storage.filePath}.clipboard').listSync(), hasLength(1));
    final restored = OxChatRuntimeController(persistence: storage);
    expect(restored.activeSessionId, before);
    expect(restored.pendingAttachments.single.path, image.path);
    expect(restored.messages, isEmpty);
    restored.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: linux);

  testWidgets('迟到的截图在会话切换并返回后取消，取消菜单保留草稿', (tester) async {
    await show(tester);
    await tester.enterText(find.byType(TextField), '保留');
    await press(tester);
    final origin = chat.activeSessionId;
    chat.createSession('另一会话');
    final other = chat.activeSessionId;
    await tester.pump();
    chat.switchSession(origin);
    await tester.pump();
    pending.last.complete({'png': png});
    await tester.pumpAndSettle();
    expect(chat.draftAttachmentCount(origin), 0);
    expect(chat.draftAttachmentCount(other), 0);
    expect(chat.currentDraft, '保留');
    expect(Directory('${storage.filePath}.clipboard').existsSync(), isFalse);
    final field = tester.state<EditableTextState>(find.byType(EditableText));
    field.showToolbar();
    await tester.pumpAndSettle();
    field.hideToolbar();
    await tester.pumpAndSettle();
    expect(pending, hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: linux);

  testWidgets('不可读文件或超限截图不影响现有文字和附件', (tester) async {
    await show(tester);
    await tester.enterText(find.byType(TextField), '现有文字');
    await press(tester);
    pending.last.complete({
      'paths': ['${root.path}/失效.md'],
    });
    await waitFor(
      tester,
      () => find.textContaining('无法读取「失效.md」').evaluate().isNotEmpty,
    );
    await press(tester);
    pending.last.completeError(
      PlatformException(code: 'clipboard', message: '剪贴板图片超过附件大小上限。'),
    );
    await tester.pump();
    expect(find.text('剪贴板图片超过附件大小上限。'), findsOneWidget);
    expect(chat.pendingAttachments, isEmpty);
    expect(chat.currentDraft, '现有文字');
    expect(chat.messages, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  }, variant: linux);
}
