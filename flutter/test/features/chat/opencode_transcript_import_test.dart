import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/chat_features/ox_chat_transcript_import.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/session_list_page.dart';

Map<String, Object?> session(
  List<Object?> messages, {
  String id = 'ses_catalog',
  String? title = '木版图录',
  Map<String, Object?> info = const {},
}) => {
  'info': {'id': id, 'title': ?title, ...info},
  'messages': messages,
};

Map<String, Object?> user(String id, String text) => {
  'id': id,
  'type': 'user',
  'text': text,
};

Map<String, Object?> assistant(String id, List<Object?> content) => {
  'id': id,
  'type': 'assistant',
  'content': content,
  'agent': '木版编目员',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory folder;
  late File file;
  setUp(() async {
    folder = await Directory.systemTemp.createTemp('opencode-history-');
    file = File('${folder.path}/session.json');
  });
  tearDown(() => folder.delete(recursive: true));

  Future<OxImportedTranscript> read(Object value) async {
    await file.writeAsString(jsonEncode(value));
    return OxImportedTranscript.readFile(file.path);
  }

  test('原次序读取用户正文和助手文字块，只保留来源作者与创建时间', () async {
    const prompt = '  对照两版纹样。\n\n<file name="图注.txt">梨木</file>  ';
    const stamp = 1741264070123;
    final document = await read(
      session(
        [
          {
            ...user('msg_01', prompt),
            'time': {'created': stamp + 4},
            'agents': [
              {'name': '引用的其他 Agent'},
            ],
            'files': [
              {'data': '独立附件数据', 'name': '附件名称'},
            ],
            'skills': [
              {'text': '技能内容'},
            ],
          },
          {'id': 'msg_02', 'type': 'synthetic', 'text': '模型用合成文字'},
          {'id': 'msg_03', 'type': 'system', 'text': '系统配置'},
          {
            'id': 'msg_04',
            'type': 'shell',
            'command': '历史命令',
            'output': {'output': '历史输出'},
          },
          {'id': 'msg_05', 'type': 'compaction', 'summary': '内部摘要'},
          {'id': 'msg_06', 'type': 'skill', 'text': '技能说明'},
          {
            ...assistant('msg_07', [
              {'type': 'reasoning', 'text': '内部思考'},
              {
                'type': 'text',
                'text': '第一版。',
                'native': {'signature': '回放资料'},
              },
              {
                'type': 'tool',
                'name': 'read',
                'state': {
                  'input': {'path': '源文件'},
                  'content': [
                    {'type': 'text', 'text': '独立工具输出'},
                  ],
                },
              },
              {'type': 'text', 'text': '  第二版。\n'},
            ]),
            'time': {'created': stamp, 'completed': stamp + 100},
            'model': {'providerID': '旧服务商'},
          },
          assistant('msg_08', [
            {
              'type': 'tool',
              'state': {'output': '另一段输出'},
            },
          ]),
          user('msg_09', ' \n '),
          {'id': 'msg_10', 'type': 'idle', 'outcome': 'succeeded'},
          user('msg_11', '再比一次'),
        ],
        info: {
          'permissions': [
            {'action': 'allow'},
          ],
          'location': {'directory': '/catalog-source'},
          'metadata': {'private': '外部配置'},
        },
      ),
    );
    expect(document.title, '木版图录');
    expect(document.rows.map((r) => r.text), [
      prompt,
      '第一版。\n\n  第二版。\n',
      '再比一次',
    ]);
    expect(document.rows.map((r) => r.user), [true, false, true]);
    expect(document.rows.map((r) => r.author), ['', '木版编目员', '']);
    expect(document.rows.map((r) => r.timestampMs), [stamp + 4, stamp, 0]);
    expect(
      document.rows.every((r) => r.greeting == null && !r.summary),
      isTrue,
    );
    expect(document.previewNote, contains('内嵌'));
    final chat = OxChatRuntimeController(
      seedInitialDemo: false,
      resumeHarness: false,
    );
    addTearDown(chat.dispose);
    final imported = chat.importTranscript(
      document,
      agentId: chat.activeSession.agentId,
      title: document.title,
    );
    chat.switchSession(imported.id);
    expect(chat.messages.map((m) => m.sourceAuthorLabel), [
      '用户',
      '木版编目员',
      '用户',
    ]);
    expect(
      chat.messages.every(
        (m) =>
            m.fromTranscript &&
            m.attachments.isEmpty &&
            m.toolChain.isEmpty &&
            m.model.isEmpty &&
            m.approvalStatus == null,
      ),
      isTrue,
    );
    final exported = chat.exportMessages(OxExportFormat.json);
    for (final text in [
      '独立附件数据',
      '附件名称',
      '技能内容',
      '模型用合成文字',
      '系统配置',
      '历史命令',
      '历史输出',
      '内部摘要',
      '技能说明',
      '内部思考',
      '回放资料',
      '源文件',
      '独立工具输出',
      '旧服务商',
      'catalog-source',
      '外部配置',
    ]) {
      expect(exported, isNot(contains(text)));
    }
    expect((await read(jsonDecode(exported))).rows, document.rows);
  });

  test('已撤回的消息边界、无正文的导出与不能辨认的历史格式', () async {
    const revert = {
      'messageID': 'msg_04',
      'files': [
        {'patch': '撤回差异'},
      ],
    };
    final document = await read(
      session(
        [
          user('msg_01', '可见问题'),
          assistant('msg_02', [
            {'type': 'text', 'text': '可见回答'},
          ]),
          user('msg_04', '已撤回的问题'),
          assistant('msg_05', [
            {'type': 'text', 'text': '已撤回的回复'},
          ]),
        ],
        title: null,
        info: {'revert': revert},
      ),
    );
    expect(document.title, 'OpenCode 会话');
    expect(document.rows.map((r) => r.text), ['可见问题', '可见回答']);
    for (final malformed in [
      session([
        {'id': 'msg_a', 'type': 'synthetic', 'text': '只有系统消息'},
      ]),
      session(
        [user('msg_a', '正文')],
        info: {
          'revert': {'messageID': 7},
        },
      ),
      session([user('bad', '正文')]),
      session([
        user('msg_01', '正文'),
        {
          'type': 'assistant',
          'id': 'msg_02',
          'content': [
            {'type': 'text', 'text': 93},
          ],
        },
      ]),
      session([
        {
          'info': {'role': 'assistant'},
          'parts': [
            {'type': 'text', 'text': '未知结构'},
          ],
        },
      ]),
      session([
        {
          ...user('msg_a', '正文'),
          'time': {'created': '昨天'},
        },
      ]),
      session(List.filled(OxImportedTranscript.maxRows + 1, {'type': 'idle'})),
    ]) {
      await expectLater(read(malformed), throwsFormatException);
    }
  });

  test('原生脱敏普通与无标题会话不能占用来源键，用户手输占位文字可以保留', () async {
    const directoryMarker = '/[redacted:session-directory:ses_catalog]';
    const titleMarker = '[redacted:session-title:ses_catalog]';
    const literal = '[redacted:text:msg_01]';
    final messages = [
      user('msg_01', literal),
      assistant('msg_02', [
        {'type': 'text', 'text': '[redacted:text:msg_02]'},
        {'type': 'text', 'text': '[redacted:text:msg_02]'},
      ]),
    ];
    final chat = OxChatRuntimeController(
      seedInitialDemo: false,
      resumeHarness: false,
    );
    addTearDown(chat.dispose);
    for (final title in [null, titleMarker]) {
      await file.writeAsString(
        jsonEncode(
          session(
            messages,
            title: title,
            info: {
              'location': {'directory': directoryMarker},
            },
          ),
        ),
      );
      final blocked = (await OxImportedTranscript.readCollection(file.path))
          .single;
      expect(blocked.unavailable, contains('opencode session export'));
      expect(blocked.rows, isEmpty);
      expect(
        () => chat.importTranscript(
          blocked,
          agentId: chat.activeSession.agentId,
          title: '归档',
        ),
        throwsFormatException,
      );
      expect(
        chat.importedTranscriptSession(
          chat.activeSession.agentId,
          blocked.digest,
        ),
        isNull,
      );
    }
    final document = await read(
      session(
        messages,
        title: titleMarker,
        info: {
          'location': {'directory': '/catalog'},
        },
      ),
    );
    expect(document.rows.first.text, literal);
    expect(
      document.rows.last.text,
      '[redacted:text:msg_02]\n\n[redacted:text:msg_02]',
    );
    final typed = await read(
      session(
        [user('msg_01', '写道 $literal')],
        info: {
          'location': {'directory': directoryMarker},
        },
      ),
    );
    expect(typed.rows.single.text, '写道 $literal');
  });

  test('来源会话按目标 Agent 查重，冷开重导保留标题、正文与草稿', () async {
    final store = OxPersistenceService(filePath: '${folder.path}/store.json');
    var app = OxAppProviders(persistence: store);
    app.upsertAgent(const OxAgentSummary(id: 'catalog', name: '编目'));
    OxChatRuntimeController newChat() => OxChatRuntimeController(
      appProviders: app,
      persistence: store,
      seedInitialDemo: false,
      resumeHarness: false,
    );
    var chat = newChat();
    addTearDown(() {
      chat.dispose();
      app.dispose();
    });
    final originalAgent = chat.activeSession.agentId;
    final first = await read(session([user('msg_01', '原稿')]));
    final original = chat.importTranscript(
      first,
      agentId: 'catalog',
      title: first.title,
    );
    chat.switchSession(original.id);
    chat.renameSession(original.id, '编目批注');
    chat.editMessage(chat.messages.first.id, '本地校改');
    chat.saveDraft('待补图版');
    chat.flushDraftNow();
    chat.dispose();
    app.dispose();
    app = OxAppProviders(persistence: store)..restoreFromDisk();
    chat = newChat();
    final changed = await read(
      session([
        user('msg_01', '原稿'),
        user('msg_02', '外部新增'),
      ], title: '另存文件时的标题'),
    );
    expect(changed.digest, first.digest);
    expect(changed.revision, isNot(first.revision));
    final match = chat.transcriptImportMatch('catalog', changed)!;
    expect(match.session.id, original.id);
    expect(match.canSaveVersion, isTrue);
    expect(match.previousSourceCount, 1);
    expect(
      chat
          .importTranscript(changed, agentId: 'catalog', title: changed.title)
          .id,
      original.id,
    );
    expect(chat.activeSession.title, '编目批注');
    expect(chat.messages.single.text, '本地校改');
    expect(chat.currentDraft, '待补图版');
    final revised = chat.importTranscript(
      changed, agentId: 'catalog', title: changed.title, saveNewVersion: true,
    );
    expect(revised.id, isNot(original.id));
    expect(chat.messagesOf(revised.id).map((m) => m.text), ['原稿', '外部新增']);
    chat.dispose();
    chat = newChat();
    expect(chat.transcriptImportMatch('catalog', first)?.session.id, original.id);
    expect(chat.transcriptImportMatch('catalog', changed)?.session.id, revised.id);
    expect(chat.transcriptImportMatch('catalog', changed)?.canSaveVersion, isFalse);
    expect(chat.activeSessionId, original.id);
    expect(chat.currentDraft, '待补图版');
    expect(chat.messages.single.text, '本地校改');
    final other = chat.importTranscript(
      changed,
      agentId: originalAgent,
      title: changed.title,
    );
    expect(other.id, isNot(original.id));
    expect(chat.messagesOf(other.id).map((m) => m.text), ['原稿', '外部新增']);
    final distinct = await read(
      session([user('msg_01', '原稿')], id: 'ses_birch'),
    );
    expect(distinct.digest, isNot(first.digest));
  });

  testWidgets('从会话历史预览可见消息数和附件提示，确认前保留原草稿', (tester) async {
    final chat = OxChatRuntimeController(
      seedInitialDemo: false,
      resumeHarness: false,
    );
    addTearDown(chat.dispose);
    final currentId = chat.activeSessionId;
    chat.saveDraft('尚未校对');
    await tester.runAsync(
      () => file.writeAsString(
        jsonEncode(
          session([
            user('msg_01', '整理版画'),
            {'type': 'idle', 'id': 'msg_02'},
          ]),
        ),
      ),
    );
    const channel = MethodChannel('orionekox/file_picker');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'pickFiles');
      return [file.path];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      OxThemeScope(
        tokens: OxThemes.paperInk,
        child: MaterialApp(home: SessionListPage(runtime: chat)),
      ),
    );
    await tester.runAsync(() => tester.tap(find.byTooltip('导入对话')));
    final button = find.text('导入并打开');
    Future<void> waitFor(bool Function() ready) async {
      for (var i = 0; i < 100 && !ready(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      await tester.pumpAndSettle();
    }

    await waitFor(() => button.evaluate().isNotEmpty);
    expect(find.text('文件中有 1 条消息'), findsOneWidget);
    expect(find.textContaining('OpenCode 正文中内嵌'), findsOneWidget);
    expect(chat.activeSessionId, currentId);
    expect(chat.currentDraft, '尚未校对');
    await tester.tap(button);
    await waitFor(() => chat.activeSessionId != currentId);
    expect(chat.activeSession.title, '木版图录');
    expect(chat.messages.single.text, '整理版画');
    final imported = chat.activeSessionId;
    chat.saveDraft('补充注释');
    chat.flushDraftNow();
    await tester.runAsync(
      () => file.writeAsString(jsonEncode(session([
        user('msg_01', '整理版画'),
        assistant('msg_02', [{'type': 'text', 'text': '新增版画'}]),
      ]))),
    );
    await tester.runAsync(() => tester.tap(find.byTooltip('导入对话')));
    final saveCopy = find.text('另存为新会话');
    await waitFor(() => saveCopy.evaluate().isNotEmpty);
    expect(find.textContaining('导入时有 1 条'), findsOneWidget);
    expect(find.text('文件中有 2 条消息'), findsOneWidget);
    expect(find.text('打开已有会话'), findsOneWidget);
    expect(chat.activeSessionId, imported);
    await tester.ensureVisible(saveCopy);
    await tester.tap(saveCopy);
    await waitFor(() => chat.activeSessionId != imported);
    expect(chat.messages.map((row) => row.text), ['整理版画', '新增版画']);
    chat.switchSession(imported);
    expect(chat.messages.single.text, '整理版画');
    expect(chat.currentDraft, '补充注释');
    chat.switchSession(currentId);
    expect(chat.currentDraft, '尚未校对');
    chat.flushDraftNow();
  }, variant: const TargetPlatformVariant({TargetPlatform.linux}));
}
