import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/agents/ox_character_book.dart';
import 'package:orionekox/core/services/agents/ox_character_card.dart';
import 'package:orionekox/core/services/agents/ox_character_card_png.dart';
import 'package:orionekox/core/services/agents/ox_prompt_profiles.dart';
import 'package:orionekox/core/services/harness/harness_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class _Loopback extends HttpOverrides {}

Map<String, dynamic> entry(
  String key,
  String body, {
  Map<String, dynamic> fields = const {},
}) => {
  'keys': [key],
  'content': body,
  'enabled': true,
  'insertion_order': 10,
  'extensions': {},
  ...fields,
};

OxCharacterCard card(String name, {int version = 2}) => OxCharacterCard.read(
  utf8.encode(
    jsonEncode({
      'spec': 'chara_card_v$version',
      'spec_version': '$version.0',
      'data': {
        'name': name,
        'description': '$name 校对旧地图。',
        'first_mes': '青汐桥欢迎你。',
        'character_book': {
          'name': '$name 地名录',
          'scan_depth': 2,
          'recursive_scanning': true,
          'entries': [
            entry(
              '青汐桥',
              '桥铭：云起七十六。',
              fields: {'name': '桥铭原件', 'comment': '内部目录标签'},
            ),
            entry(
              '',
              '常驻款：$name。',
              fields: {'constant': true, 'position': 'after_char'},
            ),
            entry(
              '南塘',
              '南塘别称：绘云巷。',
              fields: {
                'selective': true,
                'secondary_keys': ['雨水'],
              },
            ),
            entry('云起七十六', '递归触发的条目。'),
            entry('青汐桥', '停用设定。', fields: {'enabled': false}),
            entry('A.+', '正则设定。', fields: {'use_regex': true}),
            entry('青汐桥', '@@depth 5\n装饰设定。'),
            entry('青汐桥', '稀有扩展原文。', fields: {'position': 'custom-location'}),
          ],
          'extensions': {'catalog_hint': '目录手记'},
        },
      },
    }),
  ),
);

String systemOf(Map<String, dynamic> body) => (body['messages'] as List)
    .where((m) => m['role'] == 'system')
    .map((m) => m['content'])
    .join('\n');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('按字面、辅助词和大小写匹配，并按优先级预算保留完整正文', () {
    final book = OxCharacterBook.read({
      'scan_depth': 2,
      'token_budget': 4,
      'entries': [
        entry(
          'abc',
          'a',
          fields: {'priority': 2, 'insertion_order': 9, 'name': 'A'},
        ),
        entry(
          'ABC',
          'b',
          fields: {'priority': 2, 'insertion_order': 2, 'case_sensitive': true},
        ),
        entry('abc', '长长长长的正文', fields: {'priority': 0}),
        entry('', '低位常驻', fields: {'constant': true, 'priority': -1}),
      ],
    })!;
    final result = book.match(['ABC', '其他'], {});
    expect(result.hits.map((h) => h.text), ['b', 'a']);
    expect(result.omitted, 2);
    expect(book.match(['abc'], {}).hits.map((h) => h.text), ['a']);
    expect(
      book.match(['无', '无', 'ABC'], {}).hits.any((h) => h.text == 'a'),
      false,
    );
    final preview = OxCharacterBook.previewConversation([
      {'role': 'system', 'content': '系统词'},
      {'role': 'tool', 'content': '工具词'},
      {
        'role': 'assistant',
        'content': [
          {'type': 'thinking', 'text': '思考词'},
          {'type': 'image', 'text': '附件词'},
          {'type': 'text', 'text': '正文'},
        ],
      },
    ]);
    expect(preview, ['正文']);
    final b = card('校勘').book!;
    expect(b.match(['南塘'], {}).hits.map((h) => h.text), ['常驻款：校勘。']);
    expect(b.match(['雨水', '南塘'], {}).sources.join(), contains('辅助词「雨水」'));
    final m = b.match(['青汐桥'], {});
    expect(m.hits.map((h) => h.text), ['桥铭：云起七十六。', '常驻款：校勘。']);
    expect(b.entries.where((e) => e.inactiveReason != null), hasLength(4));
  });

  test('暂停按原卡数组位置区分同名词条，给其余命中保留预算', () {
    final row = {'name': '同名', 'id': 4, 'priority': 3};
    final book = OxCharacterBook.read({
      'token_budget': 1,
      'entries': [
        null,
        entry('索引', 'A', fields: row),
        entry('索引', 'B', fields: row),
      ],
    })!;
    final both = book.match(['索引'], {});
    expect(both.hits.single.text, 'A');
    expect(both.omitted, 1);
    final one = book.match(['索引'], {}, pausedEntries: {1});
    expect(one.hits.single.text, 'B');
    expect(one.sources.single, contains('条目 3 · 同名'));
    expect(one.omitted, 0);
  });

  test('两张导入卡冷开后在真实 Provider 请求里按本轮原文匹配，来源只留本机', () async {
    final root = await Directory.systemTemp.createTemp('book_wire_');
    addTearDown(() => root.deleteSync(recursive: true));
    final store = OxPersistenceService(filePath: '${root.path}/state.json');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <Map<String, dynamic>>[];
    server.listen((req) async {
      requests.add(
        jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>,
      );
      final answer = requests.length == 1 ? '今日南塘。' : '已校对。';
      req.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      req.response.write(
        'data: ${jsonEncode({
          'choices': [
            {
              'delta': {'content': answer},
              'finish_reason': 'stop',
            },
          ],
        })}\n\ndata: [DONE]\n\n',
      );
      await req.response.close();
    });
    var app = OxAppProviders(persistence: store);
    OxChatRuntimeController start() => OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
      resumeHarness: false,
    );
    var chat = start();
    addTearDown(() {
      chat.dispose();
      app.dispose();
    });
    final a = card('校史员'), b = card('站务员', version: 3);
    expect(
      await OxCharacterCardFile(a).install(app, a, useCharacterBook: true),
      true,
    );
    expect(await OxCharacterCardFile(b).install(app, b), true);
    app.upsertProvider(
      OxProviderConfig(
        id: 'local',
        name: '回环',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['book'],
        selectedModel: 'book',
      ),
    );
    for (final c in [a, b]) {
      app.upsertAgent(
        app
            .activeAgentById(c.sourceId)!
            .copyWith(providerId: 'local', model: 'book', toolPolicy: 'never'),
      );
    }
    Future<void> send(String text) async {
      final before = requests.length;
      expect(
        await HttpOverrides.runWithHttpOverrides(
          () => chat.sendMessageWithActiveConfig(text),
          _Loopback(),
        ),
        true,
      );
      expect(requests, hasLength(before + 1));
    }

    chat.createSession('甲', agentId: a.sourceId);
    final session = chat.activeSessionId;
    await send('请看青汐桥');
    String loreOf(Map<String, dynamic> body) => (body['messages'] as List)
        .where((row) => row['role'] == 'user')
        .map((row) => row['content'])
        .whereType<String>()
        .where((text) => text.startsWith('## 本轮角色书'))
        .join('\n');
    final system = systemOf(requests.last);
    expect(system, isNot(contains('桥铭：')));
    expect(loreOf(requests.last), contains('本轮角色书 · 人设前\n桥铭：云起七十六。'));
    expect((requests.last['messages'] as List).last['content'], '请看青汐桥');
    expect(system.indexOf('常驻款：'), greaterThan(system.indexOf('校史员 校对旧地图。')));
    for (final hidden in [
      '目录手记',
      '桥铭原件',
      '内部目录标签',
      '停用设定',
      '正则设定',
      '装饰设定',
      '稀有扩展原文',
      '递归触发',
    ]) {
      expect(
        '$system\n${loreOf(requests.last)}',
        isNot(contains(hidden)),
        reason: hidden,
      );
    }
    expect(
      chat.messages.last.characterBookSources,
      contains(contains('桥铭原件 · 关键词「青汐桥」')),
    );
    final firstReply = chat.messages.last.id;
    await send('到了雨水时节');
    expect(systemOf(requests.last), system);
    expect(loreOf(requests.last), contains('南塘别称：绘云巷。'));
    expect(loreOf(requests.last), isNot(contains('桥铭：')));
    final original = app.activeAgentById(a.sourceId)!;
    final started = app.captureTurnPrompt(
      original,
      characterBookConversation: ['青汐桥 · 雨水南塘'],
    );
    expect(
      await Future.wait([
        app.saveCharacterBookEntryUse(original, 0, false),
        app.saveCharacterBookEntryUse(original, 2, false),
      ]),
      [true, true],
    );
    expect(await app.saveCharacterBookEntryUse(original, 4, true), false);
    expect(await app.saveCharacterBookEntryUse(original, 5, true), false);
    expect(await app.saveCharacterBookEntryUse(original, 9, false), false);
    final wrongCard = OxAgentSummary(
      id: a.sourceId,
      name: original.name,
      characterCardJson: b.sourceJson,
    );
    expect(await app.saveCharacterBookEntryUse(wrongCard, 1, false), false);
    final onToolFollowUp = started(
      app.activeAgentById(a.sourceId)!,
      'tool',
      [],
    );
    expect(onToolFollowUp.characterBookSources, [contains('常驻')]);
    expect(onToolFollowUp.hostText, isNot(contains('桥铭：')));
    chat.dispose();
    app.dispose();
    app = OxAppProviders(persistence: store)..restoreFromDisk();
    chat = start();
    expect(chat.activeSessionId, session);
    expect(
      chat.messages.firstWhere((m) => m.id == firstReply).characterBookSources,
      hasLength(2),
    );
    expect(app.activeAgentById(a.sourceId)!.characterBookEnabled, true);
    expect(app.activeAgentById(b.sourceId)!.characterBookEnabled, false);
    expect(app.activeAgentById(a.sourceId)!.pausedCharacterBookEntries, {0, 2});
    await send('普通问题');
    expect(systemOf(requests.last), contains('常驻款：校史员。'));
    expect(loreOf(requests.last), isEmpty);
    chat.createSession('甲的另一册', agentId: a.sourceId);
    final attachment = File('${root.path}/notes.txt')..writeAsStringSync('青汐桥');
    chat.addPendingAttachment(
      OxChatAttachment(
        id: 'text',
        name: 'notes.txt',
        kind: OxAttachmentKind.file,
        sizeLabel: '9 B',
        path: attachment.path,
      ),
    );
    await send('请看附件');
    expect(
      (requests.last['messages'] as List).last['content'],
      contains('青汐桥'),
    );
    expect(loreOf(requests.last), isEmpty);
    const query = '青汐桥到了雨水时节，再查南塘';
    final sampleHistory = [
      {'role': 'user', 'content': query},
    ];
    final ownerA = app.activeAgentById(a.sourceId)!;
    final pausedPreview = app.previewSystemPrompt(
      ownerA,
      history: sampleHistory,
    );
    await send(query);
    expect(systemOf(requests.last), pausedPreview.text);
    expect(pausedPreview.text, contains('常驻款：校史员。'));
    expect(pausedPreview.text, isNot(contains('桥铭：')));
    expect(pausedPreview.text, isNot(contains('南塘别称：')));
    expect(chat.messages.last.characterBookSources, [contains('常驻')]);
    chat.createSession('乙', agentId: b.sourceId);
    await send('青汐桥');
    expect(systemOf(requests.last), isNot(contains('常驻款')));
    expect(chat.messages.last.characterBookSources, isEmpty);
    final ownerB = app.activeAgentById(b.sourceId)!;
    final profiles = OxPromptProfiles.fromJson({
      'enabled': true,
      'profiles': [
        {
          'id': 'atlas',
          'name': '索引',
          'blocks': [
            {
              'key': 'world',
              'content': '沿用档案架的馆藏号。',
              'position': 'after_system',
            },
          ],
        },
      ],
      'rules': [
        {
          'profile_id': 'atlas',
          'provider': 'local',
          'model_pattern': 'book',
          'source': 'chat',
        },
      ],
    });
    app.upsertAgent(ownerB.copyWith(promptProfiles: profiles));
    expect(await app.saveCharacterBookUse(ownerB, true), true);
    await send('再查青汐桥');
    expect(systemOf(requests.last), contains('常驻款：站务员。'));
    expect(systemOf(requests.last), contains('沿用档案架的馆藏号。'));
    final preview = app.previewSystemPrompt(
      app.activeAgentById(b.sourceId)!,
      history: [
        {'role': 'user', 'content': '青汐桥'},
      ],
    );
    expect(
      app.activeAgentById(b.sourceId)!.pausedCharacterBookEntries,
      isEmpty,
    );
    expect(loreOf(requests.last), contains('桥铭：云起七十六。'));
    expect(preview.notes, contains(contains('桥铭原件')));
    expect(preview.text, isNot(contains('桥铭原件')));
    expect(systemOf(requests.last), isNot(contains('常驻款：校史员。')));
    final old = app.activeAgentById(a.sourceId)!;
    final prepared = app.captureTurnPrompt(old);
    app.upsertAgent(old.copyWith(name: '校史资料员'));
    expect(await app.saveCharacterBookUse(old, false), true);
    final updated = app.activeAgentById(a.sourceId)!;
    expect(updated.name, '校史资料员');
    expect(
      prepared(updated, 'tool', [
        {'role': 'user', 'content': '青汐桥'},
      ]).characterBookSources,
      isEmpty,
    );
    chat.switchSession(session);
    await send('青汐桥');
    expect(loreOf(requests.last), isEmpty);
    final exported = jsonDecode(
      utf8.decode(OxCharacterCard.fromAgent(updated).jsonBytes()),
    );
    expect(
      exported['data']['character_book'],
      jsonDecode(a.sourceJson)['data']['character_book'],
    );
    expect(exported.toString(), isNot(contains('characterBookEnabled')));
    expect(
      await OxCharacterCardFile(a).install(app, a, useCharacterBook: true),
      false,
    );
    expect(app.activeAgentById(a.sourceId)!.characterBookEnabled, false);
    expect(app.activeAgentById(a.sourceId)!.pausedCharacterBookEntries, {0, 2});
    expect(await app.saveCharacterBookUse(updated, true), true);
    final stillPaused = app.activeAgentById(a.sourceId)!;
    final inFlight = app.captureTurnPrompt(
      stillPaused,
      characterBookConversation: [query],
    );
    expect(await app.saveCharacterBookEntryUse(stillPaused, 0, true), true);
    final resumed = app.activeAgentById(a.sourceId)!;
    expect(resumed.pausedCharacterBookEntries, {2});
    expect(inFlight(resumed, 'tool', []).characterBookSources, [
      contains('常驻'),
    ]);
    final restoredPreview = app.previewSystemPrompt(
      resumed,
      history: sampleHistory,
    );
    await send(query);
    expect(
      '${systemOf(requests.last)}\n\n${loreOf(requests.last)}',
      restoredPreview.text,
    );
    expect(restoredPreview.text, contains('桥铭：云起七十六。'));
    expect(restoredPreview.text, isNot(contains('南塘别称：')));
    expect(chat.messages.last.characterBookSources, hasLength(2));
    final fresh = card('塔楼员');
    expect(
      await OxCharacterCardFile(fresh)
          .install(app, fresh, useCharacterBook: true),
      true,
    );
    expect(
      app.activeAgentById(fresh.sourceId)!.pausedCharacterBookEntries,
      isEmpty,
    );
    expect(exported.toString(), isNot(contains('pausedCharacterBookEntries')));
  });
  test('普通 Harness 会话将角色书编入现有宿主上下文，正文和来源分别保存', () async {
    final dir = Directory.systemTemp.createTempSync('book_harness_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final creates = <Map<String, dynamic>>[], turns = <Map<String, dynamic>>[];
    server.listen((req) async {
      final raw = await utf8.decoder.bind(req).join();
      if (req.uri.path == '/v1/sessions') {
        creates.add(jsonDecode(raw) as Map<String, dynamic>);
        req.response.statusCode = 201;
        req.response.headers.contentType = ContentType.json;
        req.response.write(
          jsonEncode({
            'ok': true,
            'session': {
              'session_id': 'oxs_${creates.length.toString().padLeft(16, '0')}',
            },
          }),
        );
      } else if (req.uri.path.endsWith('/turns')) {
        turns.add(jsonDecode(raw) as Map<String, dynamic>);
        req.response.headers.contentType = ContentType(
          'application',
          'x-ndjson',
          charset: 'utf-8',
        );
        req.response.writeln('{"type":"text","text":"已校对"}');
        req.response.writeln('{"type":"done","text":"已校对"}');
      } else {
        req.response.statusCode = 404;
      }
      await req.response.close();
    });
    final app = OxAppProviders(harnessService: OxHarnessService.withRoot(dir));
    addTearDown(app.dispose);
    final c = card('档案室', version: 3);
    expect(
      await OxCharacterCardFile(c).install(app, c, useCharacterBook: true),
      true,
    );
    app.upsertAgent(
      app
          .activeAgentById(c.sourceId)!
          .copyWith(
            harness: 'generic',
            harnessEndpoint: 'http://127.0.0.1:${server.port}',
            harnessAuthType: 'none',
          ),
    );
    final chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
      resumeHarness: false,
    );
    addTearDown(chat.dispose);
    chat.createSession('校对', agentId: c.sourceId);
    Future<void> send(String input) async {
      final done = Completer<void>();
      final before = turns.length;
      void onChange() {
        if (!done.isCompleted &&
            before < turns.length &&
            chat.messages.lastOrNull?.text == '已校对' &&
            chat.messages.last.deliveryState == 'sent') {
          done.complete();
        }
      }

      chat.addListener(onChange);
      try {
        await HttpOverrides.runWithHttpOverrides(() async {
          expect(await chat.sendMessageWithActiveConfig(input), true);
          await done.future.timeout(const Duration(seconds: 5));
        }, _Loopback());
      } finally {
        chat.removeListener(onChange);
      }
    }

    await send('查青汐桥');
    expect(creates.single['system'], contains('桥铭：云起七十六。'));
    expect(creates.single['system'], isNot(contains('桥铭原件')));
    expect(turns.single['text'], contains('查青汐桥'));
    expect(chat.messages.last.characterBookSources, contains(contains('桥铭原件')));
    await send('查阅普通目录');
    expect(creates, hasLength(2));
    expect(creates.last['system'], contains('常驻款：档案室。'));
    expect(creates.last['system'], isNot(contains('桥铭：')));
    expect(turns, hasLength(2));
    expect(chat.messages.last.characterBookSources, hasLength(1));
  });
}
