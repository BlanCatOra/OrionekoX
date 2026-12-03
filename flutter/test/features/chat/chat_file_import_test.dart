import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/chat_features/ox_chat_transcript.dart';
import 'package:orionekox/core/services/chat_features/ox_chat_transcript_import.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/session_list_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  late File file;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('transcript-import-');
    file = File('${folder.path}/chat.json');
  });
  tearDown(() => folder.delete(recursive: true));

  test('Android 系统文档选择使用私有临时副本，取消、解析失败和选中后均保留源文件', () async {
    final platform = debugDefaultTargetPlatformOverride;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = platform);
    const channel = MethodChannel('orionekox/file_picker');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    File? staged;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'openTranscript');
      return staged?.path;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    expect(await OxImportedTranscript.open(), isNull);
    await file.writeAsString('不完整');
    staged = await file.copy('${folder.path}/picker-copy.json');
    await expectLater(OxImportedTranscript.open(), throwsFormatException);
    expect(await staged.exists(), isFalse);
    await file.writeAsString(
      jsonEncode([
        {
          'id': 'chat-a',
          'title': '图志',
          'messages': [
            {'sender': 'user', 'content': '图例'},
          ],
        },
      ]),
    );
    staged = await file.copy(staged.path);
    final docs = await OxImportedTranscript.open();
    expect(docs!.single.title, '图志');
    expect(await staged.exists(), isFalse);
    expect(await file.exists(), isTrue);
  });

  testWidgets('会话历史的系统文件选择器取消后保留当前会话与草稿', (tester) async {
    final chat = OxChatRuntimeController(
      seedInitialDemo: false,
      resumeHarness: false,
    );
    addTearDown(chat.dispose);
    final origin = chat.activeSessionId;
    chat.saveDraft('尚未发送');
    final calls = <MethodCall>[];
    const picker = MethodChannel('orionekox/file_picker');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(picker, (call) async {
      calls.add(call);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(picker, null));
    await tester.pumpWidget(
      OxThemeScope(
        tokens: OxThemes.paperInk,
        child: MaterialApp(home: SessionListPage(runtime: chat)),
      ),
    );
    await tester.tap(find.byTooltip('导入对话'));
    await tester.pumpAndSettle();
    expect(calls.single.method, 'pickFiles');
    expect(calls.single.arguments, {
      if (defaultTargetPlatform != TargetPlatform.linux)
        'extensions': ['json', 'jsonl', 'zip', 'sqlite', 'md'],
      'allowMultiple': false,
    });
    expect(chat.sessions, hasLength(1));
    expect(chat.activeSessionId, origin);
    expect(chat.currentDraft, '尚未发送');
    chat.flushDraftNow();
  }, variant: const TargetPlatformVariant({TargetPlatform.linux}));

  testWidgets('预览只在确认后写入，重复文件可直接打开已改名的会话', (tester) async {
    await tester.runAsync(
      () => file.writeAsString(
        '{"session":"卷一","messages":[{"role":"assistant","text":"原文"}]}',
      ),
    );
    final chat = OxChatRuntimeController(
      seedInitialDemo: false,
      resumeHarness: false,
    );
    addTearDown(chat.dispose);
    const picker = MethodChannel('orionekox/file_picker');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(picker, (_) async => [file.path]);
    addTearDown(() => messenger.setMockMethodCallHandler(picker, null));
    await tester.pumpWidget(
      OxThemeScope(
        tokens: OxThemes.paperInk,
        child: MaterialApp(home: SessionListPage(runtime: chat)),
      ),
    );
    Future<void> awaitImportIdle() async {
      final action = find.descendant(
        of: find.byTooltip('导入对话'),
        matching: find.byType(OxButton),
      );
      for (var i = 0; i < 80; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 20));
        if (tester.widget<OxButton>(action).onPressed != null) return;
      }
      fail('文件选择器未返回会话历史');
    }

    Future<void> openPreview(String button) async {
      await tester.runAsync(() => tester.tap(find.byTooltip('导入对话')));
      for (var i = 0; i < 100 && find.text(button).evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pumpAndSettle();
      expect(find.text(button), findsOneWidget);
    }

    await openPreview('导入并打开');
    expect(find.text('文件中有 1 条消息'), findsOneWidget);
    expect(
      find.text('归属 Agent · ${chat.activeSession.agentId}'),
      findsOneWidget,
    );
    expect(chat.sessions, hasLength(1));
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    await awaitImportIdle();
    expect(chat.sessions, hasLength(1));

    await openPreview('导入并打开');
    await tester.enterText(find.byType(EditableText).last, '本地卷一');
    await tester.tap(find.text('导入并打开'));
    await tester.pumpAndSettle();
    await awaitImportIdle();
    expect(chat.activeSession.title, '本地卷一');
    chat.renameSession(chat.activeSessionId, '校订本');
    chat.saveDraft('校订批注');
    await tester.runAsync(
      () => file.writeAsString(
        '{\n  "messages": [{"text":"原文", "role":"assistant"}],\n  "session":"卷一"\n}',
      ),
    );
    await openPreview('打开已有会话');
    expect(find.text('此文件已导入到「校订本」。'), findsOneWidget);
    await tester.tap(find.text('打开已有会话'));
    await tester.pumpAndSettle();
    await awaitImportIdle();
    expect(chat.sessions, hasLength(2));
    expect(chat.currentDraft, '校订批注');
    chat.flushDraftNow();
  }, variant: const TargetPlatformVariant({TargetPlatform.linux}));

  test('带 BOM 与大量转义符号的长正文按文本读取', () async {
    final text = '青鸟🪶 "[{},]\\\n' * 40000;
    final data = jsonEncode({
      'session': '图录',
      'messages': [
        {'role': 'assistant', 'text': text},
      ],
    });
    await file.writeAsBytes([0xef, 0xbb, 0xbf, ...utf8.encode(data)]);
    final document = await OxImportedTranscript.readFile(file.path);
    expect(document.rows.single.text, text);
    expect(document.digest, hasLength(64));
    expect(
      document.legacyDigests,
      contains(sha256.convert(await file.readAsBytes()).toString()),
    );
  });

  test('旧版 Ox 导出会话重排后冷读查重，来源署名变化仍可单独导入', () async {
    final transcript = OxChatTranscript('旧图册', [
      (
        id: 'hello', user: false, summary: false, authorId: 'artist',
        author: '开场者', timestamp: '旧图册', timestampMs: 1741264070123,
        sourceAuthor: null, tokens: 0, text: '翻开第一页', markdown: '',
      ),
      (
        id: 'summary', user: false, summary: true, authorId: '', author: '',
        timestamp: '旧图册', timestampMs: 1741264070150,
        sourceAuthor: '编目员', tokens: 3, text: '旧摘要', markdown: '',
      ),
    ]);
    final exported = transcript.chunks(OxExportFormat.json).join();
    await file.writeAsString(exported);
    final first = await OxImportedTranscript.readFile(file.path);
    final store = OxPersistenceService(filePath: '${folder.path}/legacy.json');
    OxChatRuntimeController open() => OxChatRuntimeController(
      persistence: store, seedInitialDemo: false, resumeHarness: false,
    );
    var chat = open();
    addTearDown(() => chat.dispose());
    final owner = chat.activeSession.agentId;
    final original = chat.importTranscript(first, agentId: owner, title: first.title);
    chat.switchSession(original.id);
    chat.renameSession(original.id, '校订图册');
    chat.editMessage(chat.messages.last.id, '本地评注');
    chat.saveDraft('本地草稿');
    chat.flushDraftNow();
    chat.dispose();
    final legacy = store.loadSync();
    final session = (legacy['chatSessions'] as List).whereType<Map>()
        .singleWhere((row) => row['id'] == original.id);
    session['transcriptDigest'] = sha256.convert(utf8.encode(exported)).toString();
    store.saveSync(legacy);

    final data = jsonDecode(exported) as Map<String, dynamic>;
    Object? reorder(Object? value) => switch (value) {
      Map<String, dynamic> map => {
        for (final key in map.keys.toList().reversed) key: reorder(map[key]),
      },
      List<dynamic> list => list.map(reorder).toList(),
      _ => value,
    };
    await file.writeAsString(const JsonEncoder.withIndent('  ').convert(reorder(data)));
    final same = await OxImportedTranscript.readFile(file.path);
    expect(same.digest, first.digest);
    expect(same.rows, first.rows);
    chat = open();
    final before = File(store.filePath).readAsBytesSync();
    expect(chat.importTranscript(same, agentId: owner, title: same.title).id, original.id);
    expect(File(store.filePath).readAsBytesSync(), before);
    expect(chat.activeSession.title, '校订图册');
    expect(chat.messages.last.text, '本地评注');
    expect(chat.currentDraft, '本地草稿');

    (data['messages'] as List).last['sourceAuthor'] = '另一署名';
    await file.writeAsString(jsonEncode(data));
    final revised = await OxImportedTranscript.readFile(file.path);
    expect(revised.digest, isNot(first.digest));
    final copy = chat.importTranscript(revised, agentId: owner, title: revised.title);
    expect(copy.id, isNot(original.id));
    expect(chat.messagesOf(copy.id).last.transcriptAuthor, '另一署名');
  });

  test('旧 JSON 与带署名的导出均保留完整正文，忽略外部执行状态、身份及用量', () async {
    final store = OxPersistenceService(filePath: '${folder.path}/state.json');
    final app = OxAppProviders(persistence: store);
    addTearDown(app.dispose);
    var chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
      resumeHarness: false,
    );
    addTearDown(() => chat.dispose());
    final origin = chat.activeSessionId;
    final owner = chat.activeSession.agentId;
    final other = OxAgentSummary(id: 'second', name: '第二位');
    app.upsertAgent(other);
    final localName = app.activeAgentById(owner)!.name;
    chat.saveDraft('原会话私有草稿');
    final longText = '  正文🪶\n```dart\nprint(1);\n```\n${'尾页' * 1200}  ';
    await file.writeAsString(
      jsonEncode({
        'session': '来源标题',
        'agentId': other.id,
        'modelOverride': 'external',
        'messages': [
          {
            'id': 'source-id',
            'role': 'assistant',
            'text': '调阅开始',
            'cardGreeting': {'agentId': owner, 'name': '卡片原署名'},
          },
          {'id': 'source-id', 'role': 'user', 'text': longText},
          {
            'id': 'source-id',
            'role': 'assistant',
            'text': '  **原答复**  ',
            'tokens': 8192,
            'approvalStatus': 'pending',
            'toolChain': [
              {'name': 'foreign'},
            ],
            'attachments': [
              {'localPath': '/foreign'},
            ],
            'model': 'external',
            'backend': 'remote',
            'nativeSession': 'resume',
            'turnId': 'foreign',
            'harnessEvents': [
              {'type': 'approval'},
            ],
          },
        ],
      }),
    );
    final document = await OxImportedTranscript.readFile(file.path);
    final imported = chat.importTranscript(
      document,
      agentId: owner,
      title: '本地标题',
    );
    expect(chat.activeSessionId, origin);
    expect(chat.currentDraft, '原会话私有草稿');
    expect(imported.modelOverride, isEmpty);
    chat.switchSession(imported.id);
    expect(chat.currentDraft, isEmpty);
    final rows = chat.messages;
    expect(rows.map((m) => m.text), ['调阅开始', longText, '  **原答复**  ']);
    expect(rows.map((m) => m.id).toSet(), hasLength(3));
    expect(rows.any((m) => m.id == 'source-id'), isFalse);
    expect(rows.first.cardGreeting, (agentId: owner, name: '卡片原署名'));
    expect(rows.first.cardGreeting!.name, isNot(localName));
    expect(
      rows.every(
        (m) =>
            m.fromTranscript &&
            m.createdAtMs == 0 &&
            !m.hasInputUsage &&
            !m.hasOutputUsage &&
            !m.hasLatency,
      ),
      isTrue,
    );
    expect(chat.uniqueActivityOf(imported.id, {}), isEmpty);
    final reply = rows.last;
    expect(reply.approvalStatus, isNull);
    expect([
      ...reply.toolChain,
      ...reply.attachments,
      ...reply.harnessEvents,
      ...reply.replayContentBlocks,
    ], isEmpty);
    expect([
      reply.backend,
      reply.turnId,
      reply.model,
      reply.nativeSession,
    ], everyElement(isEmpty));
    expect(chat.cardGreetingChoices(rows.first), isEmpty);

    chat.editMessage(reply.id, '本地修订');
    chat.renameSession(imported.id, '重新命名');
    chat.saveDraft('新会话的私有草稿');
    chat.flushDraftNow();
    chat.dispose();
    chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
      resumeHarness: false,
    );
    expect(chat.currentDraft, '新会话的私有草稿');
    final again = chat.importTranscript(
      await OxImportedTranscript.readFile(file.path),
      agentId: owner,
      title: '请勿覆盖',
    );
    expect(again.id, imported.id);
    expect(again.title, '重新命名');
    expect(chat.messages.last.text, '本地修订');
    expect(chat.messages.first.cardGreeting, (agentId: owner, name: '卡片原署名'));
    expect(chat.uniqueActivityOf(again.id, {}), isEmpty);
    final copy = chat.importTranscript(
      document,
      agentId: other.id,
      title: '另存',
    );
    expect(copy.id, isNot(again.id));
    expect(chat.messagesOf(copy.id).last.text, '  **原答复**  ');
    expect(chat.activeSessionId, again.id);
    expect(chat.currentDraft, '新会话的私有草稿');
    chat.switchSession(origin);
    expect(chat.currentDraft, '原会话私有草稿');
    expect(chat.sessions, hasLength(3));
    expect(
      () => chat.importTranscript(document, agentId: 'absent', title: '失效'),
      throwsFormatException,
    );
  });

  test('损坏、越界、非对话、未知角色和无效署名不能写入；存储失败保留原会话', () async {
    for (final body in [
      'not JSON',
      '{"session":"x","messages":${'[' * 80}0${']' * 80}}',
      '{"session":"x","messages":[],"unused":[${'0,' * 120001}0]}',
      '{}',
      '{"session":"x","messages":[]}',
      '{"session":"x","messages":[{"role":"system","text":"指令"}]}',
      '{"session":"x","messages":[{"role":"user","text":"原文","cardGreeting":{"name":"姓名"}}]}',
      jsonEncode({
        'session': 'x',
        'messages': List.filled(OxImportedTranscript.maxRows + 1, {
          'role': 'user',
          'text': 'a',
        }),
      }),
    ]) {
      await file.writeAsString(body);
      await expectLater(
        OxImportedTranscript.readFile(file.path),
        throwsFormatException,
      );
    }
    await file.writeAsBytes([0xff]);
    await expectLater(
      OxImportedTranscript.readFile(file.path),
      throwsFormatException,
    );
    final handle = await file.open(mode: FileMode.write);
    await handle.truncate(OxImportedTranscript.maxBytes + 1);
    await handle.close();
    await expectLater(
      OxImportedTranscript.readFile(file.path),
      throwsFormatException,
    );

    await file.writeAsString(
      '{"session":"旧格式","messages":[{"id":"m1","role":"user","tokens":0,"text":"旧文本"}]}',
    );
    final document = await OxImportedTranscript.readFile(file.path);
    final store = _FailingStore(filePath: '${folder.path}/local.json');
    final chat = OxChatRuntimeController(
      persistence: store,
      seedInitialDemo: false,
      resumeHarness: false,
    );
    addTearDown(chat.dispose);
    chat.saveDraft('请保留');
    chat.flushDraftNow();
    final before = File(store.filePath).readAsBytesSync();
    store.fail = true;
    expect(
      () => chat.importTranscript(
        document,
        agentId: chat.activeSession.agentId,
        title: '失败',
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(chat.sessions, hasLength(1));
    expect(chat.currentDraft, '请保留');
    expect(File(store.filePath).readAsBytesSync(), before);
    store.fail = false;
    expect(
      chat
          .importTranscript(
            document,
            agentId: chat.activeSession.agentId,
            title: '重试',
          )
          .title,
      '重试',
    );
  });
}

class _FailingStore extends OxPersistenceService {
  _FailingStore({required super.filePath});
  bool fail = false;
  @override
  void saveSync(Map<String, dynamic> state) {
    if (fail) throw const FileSystemException('写入失败');
    super.saveSync(state);
  }
}
