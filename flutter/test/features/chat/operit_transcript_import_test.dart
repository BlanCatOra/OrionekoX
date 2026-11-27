import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/chat_features/ox_chat_transcript_import.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

void main() {
  test('读取 Operit 原生旧版 ChatHistory 列表并保留中文正文', () async {
    final folder = await Directory.systemTemp.createTemp('operit-transcript-');
    addTearDown(() => folder.delete(recursive: true));
    final file = File('${folder.path}/legacy.json');
    await file.writeAsString(
      jsonEncode([
        {
          'id': 'archive-chat-one',
          'title': '纸上校稿',
          'messages': [
            {'sender': 'ai', 'content': '  旧版正文\n第二行  ', 'roleName': '原作者'},
          ],
        },
      ]),
    );
    final entry = await OxImportedTranscript.readFile(file.path);
    expect(entry.title, '纸上校稿');
    expect(entry.rows.single.text, '  旧版正文\n第二行  ');
  });

  test('Operit 归档按显示版本和原次序迁移；本地重开、再导出与继续对话', () async {
    final folder = await Directory.systemTemp.createTemp('operit-transfer-');
    addTearDown(() => folder.delete(recursive: true));
    final file = File('${folder.path}/archive.json');
    const stamp = 1704164645123;
    const reference = '  青鸟图例 🪶\n[谱例](file:///missing/score.png)  ';
    Map<String, dynamic> archive(int time, List<Map<String, Object>> chats) => {
      'archiveType': 'operit_chat_archive',
      'formatVersion': 2,
      'exportedAt': time,
      'chats': chats,
    };
    final first = {
      'id': 'book-a',
      'title': '同名卷',
      'messages': [
        {
          'baseMessage': {'sender': 'user', 'content': '另一卷原稿'},
        },
      ],
    };
    final second = {
      'id': 'book-b',
      'title': '同名卷',
      'characterCardName': '原卡',
      'messages': [
        {
          'baseMessage': {
            'sender': 'user',
            'content': reference,
            'roleName': '原提问者',
            'timestamp': stamp,
          },
        },
        {
          'baseMessage': {
            'sender': 'ai',
            'content': '第一版',
            'roleName': '原作者',
            'selectedVariantIndex': 2,
            'timestamp': stamp - 1200,
            'modelName': '外部模型',
            'provider': '外部服务',
            'inputTokens': 8632,
          },
          'variants': [
            {'variantIndex': 2, 'content': '第二版保留。', 'roleName': ''},
            {'variantIndex': 1, 'content': '另一版', 'roleName': '另一作者'},
          ],
        },
        {
          'baseMessage': {
            'sender': 'summary',
            'content': '上游自动摘要',
            'timestamp': 0,
          },
        },
        {
          'baseMessage': {
            'sender': 'ai',
            'content': '',
            'attachments': [
              {'path': '/missing/score.png'},
            ],
          },
        },
      ],
    };
    await file.writeAsString(jsonEncode(archive(stamp, [first, second])));
    final docs = await OxImportedTranscript.readCollection(file.path);
    expect(docs.map((d) => d.title), ['同名卷', '同名卷']);
    expect(docs.map((d) => d.digest).toSet(), hasLength(2));
    final doc = docs[1];
    expect(doc.alternatives, 2);
    expect(doc.emptyMessages, 1);
    expect(doc.rows.map((r) => r.text), [reference, '第二版保留。', '上游自动摘要']);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <Map>[];
    server.listen((request) async {
      requests.add(jsonDecode(await utf8.decoder.bind(request).join()) as Map);
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      request.response.write(
        'data: {"choices":[{"delta":{"content":"本地续写"}}]}\n\ndata: [DONE]\n\n',
      );
      await request.response.close();
    });
    final store = OxPersistenceService(filePath: '${folder.path}/state.json');
    var app = OxAppProviders(persistence: store);
    app.upsertProvider(
      OxProviderConfig(
        id: 'loop',
        name: '本地校对',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['local-model'],
        selectedModel: 'local-model',
        isCustom: true,
      ),
    );
    app.upsertAgent(
      const OxAgentSummary(
        id: 'owner',
        name: '本机校对员',
        providerId: 'loop',
        model: 'local-model',
        toolPolicy: 'never',
      ),
    );
    var chat = OxChatRuntimeController(
      appProviders: app,
      persistence: store,
      seedInitialDemo: false,
      resumeHarness: false,
    );
    addTearDown(() {
      chat.dispose();
      app.dispose();
    });
    final oldId = chat.activeSessionId;
    final oldAgent = chat.activeSession.agentId;
    chat.saveDraft('旧会话草稿');
    final session = chat.importTranscript(
      doc,
      agentId: 'owner',
      title: '手动选的标题',
    );
    chat.switchSession(session.id);
    expect(chat.messages.map((m) => m.sourceAuthorLabel), [
      '原提问者',
      '原作者',
      '会话摘要',
    ]);
    expect(chat.messages.map((m) => m.createdAtMs), [stamp, stamp - 1200, 0]);
    final label = chat.messages.first.timestampLabel;
    expect(label, isNot(anyOf('刚刚', '导入记录')));
    expect(chat.messages.last.timestampLabel, '导入记录');
    expect(
      chat.messages.every(
        (m) =>
            m.model.isEmpty &&
            m.inputTokens == 0 &&
            m.outputTokens == 0 &&
            m.approvalStatus == null &&
            m.toolChain.isEmpty &&
            m.attachments.isEmpty,
      ),
      isTrue,
    );
    expect(await chat.regenerateMessage(chat.messages.last.id), isFalse);
    final oxFile = File('${folder.path}/ox.json');
    await oxFile.writeAsString(chat.exportMessages(OxExportFormat.json));
    final exported =
        jsonDecode(await oxFile.readAsString())['messages'] as List;
    expect(exported[0]['timestampMs'], stamp);
    expect(exported[1]['sourceAuthor'], '原作者');
    expect(exported[2]['role'], 'summary');
    expect(exported[2].containsKey('timestampMs'), isFalse);
    final ox = await OxImportedTranscript.readFile(oxFile.path);
    expect(ox.rows, doc.rows);
    chat.renameSession(session.id, '本地已校改');
    chat.editMessage(chat.messages[1].id, '本地手动修订');
    chat.saveDraft('这一卷的草稿');
    chat.flushDraftNow();
    chat.dispose();
    app.dispose();
    app = OxAppProviders(persistence: store)..restoreFromDisk();
    chat = OxChatRuntimeController(
      appProviders: app,
      persistence: store,
      seedInitialDemo: false,
      resumeHarness: false,
    );
    expect(chat.activeSession.title, '本地已校改');
    expect(chat.currentDraft, '这一卷的草稿');
    expect(chat.messages.first.timestampLabel, label);
    expect(chat.messages.last.isTranscriptSummary, isTrue);
    await file.writeAsString(
      jsonEncode(archive(stamp + 9000, [second, first])),
    );
    final again = (await OxImportedTranscript.readCollection(file.path)).first;
    expect(again.digest, doc.digest);
    expect(
      chat.importTranscript(again, agentId: 'owner', title: '覆盖尝试').id,
      session.id,
    );
    expect(chat.messages[1].text, '本地手动修订');
    chat.switchSession(oldId);
    expect(chat.currentDraft, '旧会话草稿');
    expect(
      chat.importTranscript(again, agentId: oldAgent, title: '另一份').id,
      isNot(session.id),
    );
    expect(requests, isEmpty);
    chat.switchSession(session.id);
    await chat.sendMessageWithActiveConfig('继续校对');
    expect(requests, hasLength(1));
    expect(requests.single['model'], 'local-model');
    await oxFile.writeAsString(chat.exportMessages(OxExportFormat.json));
    final continued = await OxImportedTranscript.readFile(oxFile.path);
    expect(continued.rows.last.timestampMs, chat.messages.last.createdAtMs);
    expect(continued.rows.last.timestampMs, greaterThan(0));
    expect(continued.rows.last.author, isNull);
    final history = (requests.single['messages'] as List).where(
      (m) => m['role'] != 'system',
    );
    expect(history.map((m) => m['content']), [reference, '本地手动修订', '继续校对']);
    expect(history.map((m) => m['role']), ['user', 'assistant', 'user']);
  });

  test('无效会话给出独立原因，未知版本、执行角色和超大批次不能当普通聊天导入', () async {
    final folder = await Directory.systemTemp.createTemp('operit-format-');
    addTearDown(() => folder.delete(recursive: true));
    final file = File('${folder.path}/many.json');
    Future<List<OxImportedTranscript>> parse(Object obj) async {
      await file.writeAsString(jsonEncode(obj));
      return OxImportedTranscript.readCollection(file.path);
    }

    final chat = {
      'id': 'same',
      'title': '旧卷',
      'characterCardName': '旧卡',
      'messages': [
        {'sender': 'model', 'content': '原答复', 'timestamp': 0},
      ],
    };
    final result = await parse({
      'chats': [
        chat,
        chat,
        {'title': '空', 'messages': []},
        {
          'title': '工具',
          'messages': [
            {'sender': 'tool', 'content': '结果'},
          ],
        },
        {
          'title': '无已选版本',
          'messages': [
            {
              'baseMessage': {
                'sender': 'ai',
                'content': '原文',
                'selectedVariantIndex': 1,
              },
              'variants': [],
            },
          ],
        },
        {
          'title': '时间越界',
          'messages': [
            {'sender': 'user', 'content': '正文', 'timestamp': 8640000000000001},
          ],
        },
      ],
    });
    expect(result[0].digest, isNot(result[1].digest));
    expect(result[0].rows.single.timestampMs, 0);
    expect(result[2].unavailable, contains('没有可导入的文字'));
    expect(result[3].unavailable, contains('tool'));
    expect(result[4].unavailable, contains('已选回复版本'));
    expect(result[5].unavailable, contains('时间'));
    final rt = OxChatRuntimeController(
      seedInitialDemo: false,
      resumeHarness: false,
    );
    addTearDown(rt.dispose);
    expect(
      () => rt.importTranscript(
        result[3],
        agentId: rt.activeSession.agentId,
        title: '工具',
      ),
      throwsFormatException,
    );
    for (final invalid in [
      {
        'archiveType': 'operit_chat_archive',
        'formatVersion': 3,
        'chats': [chat],
      },
      {
        'archiveType': 'other-backup',
        'chats': [chat],
      },
      {
        'chats': [
          {
            'title': '第三方格式',
            'messages': [
              {'role': 'admin', 'text': '说明'},
            ],
          },
        ],
      },
      {
        'chats': [
          for (var i = 0; i < 2; i++)
            {
              ...chat,
              'messages': List.filled(5001, {
                'sender': 'user',
                'content': '条目',
              }),
            },
        ],
      },
    ]) {
      await expectLater(parse(invalid), throwsFormatException);
    }
  });
}
