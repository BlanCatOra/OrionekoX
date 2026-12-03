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
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('orionekox/file_picker');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final requests = <({MethodCall call, Completer<List<String>?> result})>[];
  late Directory directory;
  late OxPersistenceService persistence;
  late OxAppProviders providers;
  late OxChatRuntimeController runtime;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('chat_picker_');
    persistence = OxPersistenceService(
      filePath: '${directory.path}/state.json',
    );
    providers = OxAppProviders();
    runtime = OxChatRuntimeController(
      persistence: persistence,
      appProviders: providers,
      seedInitialDemo: false,
    );
    messenger.setMockMethodCallHandler(channel, (call) {
      final result = Completer<List<String>?>();
      requests.add((call: call, result: result));
      return result.future;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    for (final request in requests) {
      if (!request.result.isCompleted) request.result.complete(null);
    }
    requests.clear();
    runtime.dispose();
    providers.dispose();
    directory.deleteSync(recursive: true);
  });

  Future<void> waitForFiles(WidgetTester tester, String owner, int count) async {
    for (int i = 0; i < 100 && runtime.draftAttachmentCount(owner) != count; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 8)));
      await tester.pump();
    }
    expect(runtime.draftAttachmentCount(owner), count);
    await tester.pumpAndSettle();
  }

  Future<void> showChat(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      OxMotionScope(
        config: const OxMotionConfig(reduceMotion: true),
        child: OxThemeScope(
          tokens: OxThemes.paperInk,
          child: MaterialApp(
            home: Scaffold(
              resizeToAvoidBottomInset: false,
              body: ChatWorkbenchPage(
                providers: providers,
                runtime: runtime,
                filePicker: OxFilePickerService(useDesktopPicker: false, chatAttachment: true),
                showTopBar: false,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openTray(WidgetTester tester) async {
    if (find.text('文件').evaluate().isNotEmpty) return;
    await tester.tap(find.bySemanticsLabel('添加附件'));
    await tester.pumpAndSettle();
  }

  Future<void> pick(WidgetTester tester, String label) async {
    await openTray(tester);
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  for (final image in [false, true]) {
    final label = image ? '相册图片' : '文件';
    testWidgets('$label 多选后切回发起会话可见附件，当前会话保留自己的面板和草稿', (tester) async {
      await showChat(tester);
      final origin = runtime.activeSessionId;
      await pick(tester, label);
      expect(requests.single.call.method, image ? 'pickImages' : 'pickFiles');
      expect(requests.single.call.arguments, {
        'allowMultiple': true,
        'chatAttachment': true,
        if (!image) 'includeMime': true,
      });

      runtime.createSession('另一个会话');
      runtime.saveDraft('继续编辑');
      const existing = OxChatAttachment(
        id: 'existing',
        name: 'existing.txt',
        path: 'existing.txt',
        kind: OxAttachmentKind.file,
        sizeLabel: '3 B',
      );
      runtime.addPendingAttachment(existing);
      await tester.pumpAndSettle();
      await openTray(tester);
      await tester.tap(find.text(image ? '文件' : '相册图片'));
      await tester.pumpAndSettle();
      expect(requests, hasLength(1));
      final names = image ? ['scan.png', 'photo'] : ['note.txt', 'clip.ogg'];
      final bytes = image
          ? base64Decode(
              'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
            )
          : [1, 2, 3];
      final paths = [
        for (final name in names)
          (File('${directory.path}/$name')..writeAsBytesSync(bytes)).path,
      ];
      requests.single.result.complete(paths);
      await waitForFiles(tester, origin, paths.length);
      expect(runtime.pendingAttachments, [same(existing)]);
      expect(runtime.currentDraft, '继续编辑');
      expect(find.text('相册图片'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);

      runtime.switchSession(origin);
      await tester.pumpAndSettle();
      final pending = runtime.pendingAttachments;
      expect(pending.map((a) => a.path), paths);
      expect(pending.map((a) => a.bytes), [bytes.length, bytes.length]);
      expect(pending.every((a) => a.sha256.length == 64), isTrue);
      expect(
        pending.map((a) => a.kind),
        image
            ? [OxAttachmentKind.image, OxAttachmentKind.image]
            : [OxAttachmentKind.file, OxAttachmentKind.audio],
      );
      for (final name in names) {
        expect(find.text(name), findsOneWidget);
      }
      final restored = OxChatRuntimeController(persistence: persistence);
      addTearDown(restored.dispose);
      expect(restored.pendingAttachments.map((a) => a.path), paths);
    });
  }

  testWidgets('同名文件从待发卡片预览自己的正文，移除其中一份保留另一份', (tester) async {
    await showChat(tester);
    final paths = <String>[];
    for (final label in ['东线', '西线']) {
      final dir = Directory('${directory.path}/$label')..createSync();
      paths.add((File('${dir.path}/路线.txt')..writeAsStringSync(label)).path);
    }
    await pick(tester, '文件');
    requests.single.result.complete(paths);
    await waitForFiles(tester, runtime.activeSessionId, paths.length);
    for (final (i, expected) in ['东线', '西线'].indexed) {
      await tester.tap(find.text('路线.txt').at(i));
      for (var attempt = 0; attempt < 20 && find.text(expected).evaluate().isEmpty; attempt++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 80));
      }
      expect(find.text(expected), findsOneWidget);
      expect(find.text(i == 0 ? '西线' : '东线'), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    await tester.tap(find.bySemanticsLabel('移除附件 路线.txt').first);
    await tester.pumpAndSettle();
    expect(runtime.pendingAttachments.single.path, paths.last);
    expect(tester.takeException(), isNull);
  });

  for (final clearAll in [false, true]) {
    testWidgets('${clearAll ? '清空全部会话' : '删除发起会话'}后丢弃返回的附件', (tester) async {
      await showChat(tester);
      final origin = runtime.activeSession;
      await pick(tester, '文件');
      if (clearAll) {
        runtime.clearAllSessions();
        expect(runtime.activeSessionId, origin.id);
        expect(runtime.activeSession, isNot(same(origin)));
      } else {
        runtime.createSession('保留的会话');
        runtime.deleteSession(origin.id);
      }
      requests.single.result.complete(['${directory.path}/note.txt']);
      await tester.pumpAndSettle();
      expect(runtime.pendingAttachments, isEmpty);
      expect(persistence.loadSync()['chatPendingAttachments'], isEmpty);
      expect(find.byType(SnackBar), findsNothing);
    });
  }

  testWidgets('相册和文件共用一次系统选择，取消后可以重新选择文件', (tester) async {
    await showChat(tester);
    await pick(tester, '相册图片');
    await tester.tap(find.text('相册图片'));
    await tester.tap(find.text('文件'));
    await tester.pumpAndSettle();
    expect(requests.map((r) => r.call.method), ['pickImages']);
    expect(find.text('文件'), findsOneWidget);
    requests.single.result.complete(null);
    await tester.pumpAndSettle();
    expect(runtime.pendingAttachments, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('文件'), findsOneWidget);

    await pick(tester, '文件');
    expect(requests.map((r) => r.call.method), ['pickImages', 'pickFiles']);
    expect(find.text('文件'), findsOneWidget);
    final file = File('${directory.path}/note.txt')..writeAsStringSync('selection');
    requests.last.result.complete([file.path]);
    await waitForFiles(tester, runtime.activeSessionId, 1);
    expect(find.text('文件'), findsNothing);
    expect(find.text('note.txt').hitTestable(), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(runtime.pendingAttachments.single.name, 'note.txt');
  });

  testWidgets('取消系统选择后回到原输入状态，草稿保持原样', (tester) async {
    await showChat(tester);
    final input = find.byType(EditableText);
    await tester.enterText(input, '附件备注');

    for (final (label, method) in [
      ('文件', 'pickFiles'),
      ('相册图片', 'pickImages'),
      ('拍照', 'capturePhoto'),
    ]) {
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('添加附件'));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await pick(tester, label);
      expect(requests.last.call.method, method);
      requests.last.result.complete(null);
      await tester.pumpAndSettle();

      final editor = tester.widget<EditableText>(input);
      expect(editor.focusNode.hasFocus, isTrue);
      expect(editor.controller.text, '附件备注');
      expect(runtime.pendingAttachments, isEmpty);
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      expect(find.text('文件'), findsNothing);
    }
  });

  testWidgets('从键盘打开文件选择后回到原草稿并恢复输入焦点', (tester) async {
    await showChat(tester);
    final input = find.byType(EditableText);
    await tester.enterText(input, '这份文件的备注');
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('添加附件'));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(input).focusNode.hasFocus, isFalse);

    await pick(tester, '文件');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    final file = File('${directory.path}/note.txt')..writeAsStringSync('note');
    requests.single.result.complete([file.path]);
    await waitForFiles(tester, runtime.activeSessionId, 1);
    expect(tester.widget<EditableText>(input).focusNode.hasFocus, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    final editor = tester.widget<EditableText>(input);
    expect(editor.focusNode.hasFocus, isTrue);
    expect(editor.controller.text, '这份文件的备注');
    expect(runtime.pendingAttachments.single.name, 'note.txt');
    expect(tester.takeException(), isNull);
  });

  testWidgets('文件错误和待发附件只在发起会话显示', (tester) async {
    await showChat(tester);
    final origin = runtime.activeSessionId;
    await pick(tester, '相册图片');
    runtime.createSession('另一个会话');
    requests.single.result.completeError(MissingPluginException());
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    expect(runtime.pendingAttachments, isEmpty);

    runtime.switchSession(origin);
    await tester.pumpAndSettle();
    await pick(tester, '相册图片');
    requests.last.result.completeError(MissingPluginException());
    await tester.pumpAndSettle();
    expect(find.text('系统文件选择器无法打开。'), findsOneWidget);
    expect(find.text('相册图片'), findsOneWidget);

    await pick(tester, '相册图片');
    final file = File('${directory.path}/scan.png')..writeAsStringSync('selection');
    requests.last.result.complete([file.path]);
    await waitForFiles(tester, runtime.activeSessionId, 1);
    expect(find.text('scan.png').hitTestable(), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('相册图片'), findsNothing);
    expect(runtime.pendingAttachments.single.kind, OxAttachmentKind.image);
  });
}
