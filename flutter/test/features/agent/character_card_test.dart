import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart' show getCrc32;
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_character_card.dart';
import 'package:orionekox/core/services/agents/ox_character_card_documents.dart';
import 'package:orionekox/core/services/agents/ox_character_card_png.dart';
import 'package:orionekox/core/services/agents/ox_standalone_character_book.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/agent/agent_detail_page.dart';
import 'package:orionekox/features/agent/agent_workspace_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

Uint8List encoded(Map<String, Object?> value) => utf8.encode(jsonEncode(value));
Map<String, dynamic> data(OxCharacterCard card) =>
    jsonDecode(utf8.decode(card.jsonBytes()))['data'] as Map<String, dynamic>;
Map<String, Object?> sample() => {
  'name': '提灯员',
  'description': '  整理时刻表。\n',
  'personality': '耐心。',
  'scenario': '黄昏的车站',
  'first_mes': '欢迎来到东站。',
  'system_prompt': '辨认灯光。',
  'mes_example': '{{user}}：几点？',
  'post_history_instructions': '校对。',
  'creator': '车站档案',
  'creator_notes': '草案',
  'character_version': '1.2',
  'tags': ['历史', '灯'],
  'alternate_greetings': ['下一班车。'],
  'character_book': {
    'name': '车站',
    'entries': [
      {
        'keys': ['雨灯'],
        'content': '第七站。',
        'enabled': true,
        'extensions': {},
      },
    ],
  },
  'extensions': {
    'archive': {
      'note': '路线原文 {{user}}',
      'style': {'weight': 2},
      'token': 'private',
      'harnessToken': 'private',
      'chatHistory': ['private'],
      'profileUrl': 'https://example.invalid/profile?access_token=private',
      'credentialsUrl': 'https://user:private@example.invalid/',
      'myAuthToken': 'private',
      'localPath': '/data/user/station',
      'resource': 'file:///private',
      'permissions': ['shell'],
    },
    'harness': {'token': 'private'},
  },
};
OxCharacterCard readCard(Map<String, Object?> d, {bool v3 = false}) =>
    OxCharacterCard.read(
      encoded({'spec': v3 ? 'chara_card_v3' : 'chara_card_v2', 'data': d}),
    );
Future<Uint8List> picture(int width, int height) async {
  final record = ui.PictureRecorder();
  final canvas = ui.Canvas(record);
  canvas.drawColor(const ui.Color(0xffaabbcc), ui.BlendMode.src);
  canvas.drawRect(
    ui.Rect.fromLTWH(0, 0, width.toDouble(), height / 3),
    ui.Paint()..color = const ui.Color(0xff112233),
  );
  final graph = record.endRecording();
  try {
    final image = await graph.toImage(width, height);
    try {
      return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer
          .asUint8List();
    } finally {
      image.dispose();
    }
  } finally {
    graph.dispose();
  }
}

Uint8List chunk(Uint8List png, String type, List<int> content) {
  final bytes =
      (BytesBuilder()
            ..add(ascii.encode(type))
            ..add(content))
          .takeBytes();
  return (BytesBuilder()
        ..add(png.sublist(0, 33))
        ..add((ByteData(4)..setUint32(0, content.length)).buffer.asUint8List())
        ..add(bytes)
        ..add((ByteData(4)..setUint32(0, getCrc32(bytes))).buffer.asUint8List())
        ..add(png.sublist(33)))
      .takeBytes();
}

class FailingCardStorage extends OxPersistenceService {
  FailingCardStorage(String path) : super(filePath: path);

  @override
  Future<void> saveConfirmed(
    Map<String, dynamic> state, {
    Set<String> deletedSlots = const {},
  }) => throw const FileSystemException('存储暂时不可写');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('标准字段和惰性资料能往返，导入不能提供凭据、文件或工具权限', () async {
    final dir = await Directory.systemTemp.createTemp('card_state_');
    addTearDown(() => dir.delete(recursive: true));
    final svc = OxPersistenceService(filePath: '${dir.path}/state.json');
    final app = OxAppProviders(persistence: svc);
    addTearDown(app.dispose);
    final card = readCard(sample());
    final file = OxCharacterCardFile(card);
    final sourceInputs = sample();
    final first = file.install(
      app,
      card.edited({'name': '夜班提灯员', 'first_mes': '今晚好。'}),
    );
    final second = file.install(app, card.edited({'name': '覆盖名字'}));
    expect(await Future.wait([first, second]), [true, false]);
    final a = app.activeAgentById(card.sourceId)!;
    expect(a.name, '夜班提灯员');
    expect(a.systemPrompt, contains('## Example dialogue'));
    expect(a.systemPrompt, isNot(contains('今晚好。')));
    expect(a.systemPrompt, isNot(contains('路线原文')));
    expect(a.harnessToken, isEmpty);
    expect(a.disabledTools, isEmpty);
    final cold = OxAppProviders(persistence: svc)..restoreFromDisk();
    addTearDown(cold.dispose);
    final reopened = cold.activeAgentById(card.sourceId)!;
    final saved = OxCharacterCard.fromAgent(reopened);
    final round = data(saved);
    for (final k in sourceInputs.keys.where(
      (k) => !['name', 'first_mes', 'extensions'].contains(k),
    )) {
      expect(round[k], sourceInputs[k], reason: k);
    }
    expect(round['extensions'], {
      'archive': {
        'note': '路线原文 {{user}}',
        'style': {'weight': 2},
      },
    });
    expect(round['name'], '夜班提灯员');
    expect(round['first_mes'], '今晚好。');
    expect(await file.install(cold, card), false);
    expect(cold.activeAgentById(card.sourceId)!.name, '夜班提灯员');
    final changed = reopened.copyWith(systemPrompt: '新的人设资料。');
    expect(data(OxCharacterCard.fromAgent(changed))['first_mes'], '今晚好。');
    expect(data(OxCharacterCard.fromAgent(changed))['description'], '新的人设资料。');
  });
  test('场景编辑后保留代码块、原文换行和真实开场白', () async {
    final app = OxAppProviders();
    addTearDown(app.dispose);
    for (final fence in ['```', '~~~~']) {
      final description =
          '车站范例\r\n${fence}md\r\n## 开场白示例\r\n仅用于演示\r\n$fence\r\n';
      final card = readCard({
        ...sample(),
        'description': description,
      }, v3: true);
      expect(await OxCharacterCardFile(card).install(app, card), isTrue);
      final before = app.activeAgentById(card.sourceId)!;
      expect(
        await app.saveAgentPersonaText(
          card.sourceId,
          before.systemPrompt.replaceFirst('黄昏的车站', '清晨的车站'),
          previous: before.systemPrompt,
        ),
        isTrue,
      );
      final out = OxCharacterCard.fromAgent(
        app.activeAgentById(card.sourceId)!,
      );
      final returned = await OxCharacterCardFile.read(out.jsonBytes());
      expect(data(returned.card), {...data(card), 'scenario': '清晨的车站'});
      expect(returned.card.v3, isTrue);
      expect(await returned.install(app, returned.card), isTrue);
      final agent = app.activeAgentById(returned.card.sourceId)!;
      final chat = OxChatRuntimeController(
        appProviders: app,
        seedInitialDemo: false,
      );
      final session = chat.createSession('初次交谈', agentId: agent.id);
      expect(chat.messagesOf(session.id).first.text, '欢迎来到东站。');
      expect(OxCharacterCard.openingsFor(agent), ['欢迎来到东站。', '下一班车。']);
      chat.dispose();
    }
  });

  test('挂载独立书后角色卡默认携带当前书，其他 Agent 和原卡不变', () async {
    final app = OxAppProviders();
    addTearDown(app.dispose);
    final first = readCard(sample());
    final second = readCard({...sample(), 'name': '另一站'});
    for (final card in [first, second]) {
      expect(await OxCharacterCardFile(card).install(app, card), isTrue);
    }
    final book = {
      'name': '支线',
      'entries': [
        {
          'keys': ['支线'],
          'content': '通往码头',
          'enabled': true,
          'custom': [7],
        },
      ],
      'extensions': {'display': '沿河走'},
    };
    final source = OxStandaloneBookSource.read(
      '支线.json',
      jsonEncode({'spec': 'lorebook_v3', 'data': book}),
      bom: true,
    );
    expect(source.disabledOnExport, 0);
    for (final id in [first.sourceId, 'ox']) {
      expect(
        await app.replaceStandaloneBook(app.activeAgentById(id)!, source),
        isTrue,
      );
      final owner = app.activeAgentById(id)!;
      final exported = OxCharacterCard.fromAgent(owner);
      final returned = await OxCharacterCardFile.read(exported.jsonBytes());
      expect(data(returned.card)['character_book'], book);
      expect(
        await returned.install(app, returned.card, useCharacterBook: true),
        isTrue,
      );
      final copy = app.activeAgentById(returned.card.sourceId)!;
      expect(copy.characterBook!.entries.single.body, '通往码头');
      expect(copy.activeBookEnabled, isTrue);
    }
    final untouched = OxCharacterCard.fromAgent(
      app.activeAgentById(second.sourceId)!,
    );
    expect(data(untouched)['character_book'], data(second)['character_book']);
    expect(
      app.activeAgentById(first.sourceId)!.characterCardJson,
      first.sourceJson,
    );
  });

  testWidgets('资料页选择随卡角色书，编辑场景后可重新导入或单独保存原书', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('station-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final app = OxAppProviders();
    addTearDown(app.dispose);
    const description = '示例\n```md\n## 开场白示例\n请勿代入\n```';
    final card = readCard({...sample(), 'description': description});
    final saved = File('${dir.path}/station.json')
      ..writeAsBytesSync(card.jsonBytes());
    const picker = MethodChannel('orionekox/file_picker');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(picker, (call) async {
      switch (call.method) {
        case 'pickFiles':
          return [saved.path];
        case 'saveFile':
          return saved.path;
        case 'commitPreparedFile':
          File(call.arguments['stagedPath'] as String).renameSync(saved.path);
          return null;
        default:
          throw UnsupportedError(call.method);
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(picker, null));
    final imported = (await tester.runAsync(OxCharacterCardDocuments.open))!;
    expect(await imported.install(app, imported.card), isTrue);
    final raw = const JsonEncoder.withIndent('  ')
        .convert({
          'entries': {
            '8': {
              'key': ['码头'],
              'content': '支线位置',
              'custom': '批注',
            },
            '9': {
              'key': ['船班'],
              'content': '受限班次',
              'probability': 5,
            },
            '10': {
              'key': ['潮汐'],
              'keysecondary': ['退潮'],
              'selectiveLogic': 2,
              'content': '只可在涨潮时通行',
            },
            '11': {
              'key': ['旧船班'],
              'content': '已取消',
              'probability': 5,
              'disable': true,
            },
          },
        })
        .replaceAll('\n', '\r\n');
    final source = OxStandaloneBookSource.read('潮汐.json', raw, bom: true);
    final id = imported.card.sourceId;
    await app.replaceStandaloneBook(app.activeAgentById(id)!, source);
    await tester.pumpWidget(
      MaterialApp(
        builder: (c, child) =>
            OxThemeHost(controller: app.themeController, child: child!),
        home: AgentDetailPage(providers: app, agentId: id),
      ),
    );
    Future<void> press(String text) async {
      final found = find.text(text).last;
      await tester.ensureVisible(found);
      await tester.pumpAndSettle();
      await tester.runAsync(() => tester.tap(found));
      await tester.pumpAndSettle();
    }

    Future<void> save(String label) async {
      saved.deleteSync();
      await press(label);
      for (var i = 0; i < 100 && !saved.existsSync(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(saved.existsSync(), isTrue);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    }

    await press('人设与资料');
    await press('人物设定');
    await tester.enterText(
      find.byType(EditableText).last,
      card.localPrompt.replaceFirst('黄昏的车站', '清晨的车站'),
    );
    await press('保存');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await press('导出角色卡');
    expect(find.text('《潮汐》 · 随卡停用 2 条'), findsOneWidget);
    expect(find.text('《车站》'), findsOneWidget);
    await save('JSON 文本');
    final result = (await tester.runAsync(OxCharacterCardDocuments.open))!;
    expect(result.card.field('scenario'), '清晨的车站');
    expect(result.card.field('description'), description);
    expect(result.card.field('first_mes'), '欢迎来到东站。');
    expect(result.card.book!.entries.first.body, '支线位置');
    expect(result.card.book!.entries.map((e) => e.enabled), [
      true,
      false,
      false,
      false,
    ]);
    expect(data(result.card)['character_book']['entries'][0]['custom'], '批注');
    final empty = OxAppProviders();
    addTearDown(empty.dispose);
    expect(
      await result.install(empty, result.card, useCharacterBook: true),
      isTrue,
    );
    expect(
      empty.activeAgentById(result.card.sourceId)!.characterBook!.name,
      '潮汐',
    );
    await press('导出角色卡');
    await press('原卡内书');
    await save('JSON 文本');
    final original = OxCharacterCard.read(saved.readAsBytesSync());
    expect(original.field('scenario'), '清晨的车站');
    expect(data(original)['character_book'], data(card)['character_book']);
    await press('导出角色卡');
    await save('导出独立角色书');
    expect(saved.readAsBytesSync(), [0xef, 0xbb, 0xbf, ...utf8.encode(raw)]);
    expect(app.activeAgentById(id)!.characterBook!.name, '潮汐');
    final local = OxStandaloneBookSource.read(
      '船票.json',
      jsonEncode({
        'entries': [
          {
            'keys': ['船票'],
            'content': '检票',
            'enabled': true,
          },
        ],
      }),
    );
    expect(
      await app.replaceStandaloneBook(app.activeAgentById(id)!, local),
      isTrue,
    );
    expect(
      await app.saveCharacterBookUse(app.activeAgentById(id)!, false),
      isTrue,
    );
    await tester.pumpAndSettle();
    await press('导出角色卡');
    expect(find.text('《船票》 · 本机已停用'), findsOneWidget);
    expect(find.textContaining('随卡停用'), findsNothing);
    await save('JSON 文本');
    expect(OxCharacterCard.read(saved.readAsBytesSync()).book!.name, '船票');
    expect(app.activeAgentById(id)!.activeBookEnabled, isFalse);
  });

  test('本机导出只采用当前 Agent 的资料与启用的人设模块', () {
    const agent = OxAgentSummary(
      id: 'local',
      name: '星图',
      avatar: 'image:/private/files/profile.png',
      systemPrompt: '自己的设定。',
      providerId: 'other-provider',
      harnessToken: 'secret',
      toolPolicy: 'always',
      disabledTools: {'local_permission'},
      promptModules: [
        OxPromptModule(id: 'one', title: '口吻', category: '人设', content: '播报。'),
        OxPromptModule(
          id: 'two',
          title: '暂存',
          category: '人设',
          content: 'not-for-export',
          enabled: false,
        ),
      ],
    );
    final bytes = OxCharacterCard.fromAgent(agent).jsonBytes();
    final text = utf8.decode(bytes);
    final source = jsonDecode(text);
    expect(source['spec'], 'chara_card_v2');
    expect(source['data']['description'], '自己的设定。');
    expect(source['data']['personality'], contains('播报。'));
    for (final sentinel in [
      'other-provider',
      'secret',
      'local_permission',
      'not-for-export',
      '/private/',
    ]) {
      expect(text, isNot(contains(sentinel)));
    }
  });
  test('V1 别名和 V3 的文本与默认封面分开处理，PNG 中 ccv3 优先', () async {
    final old = OxCharacterCard.read(
      encoded({
        'char_name': '旧站',
        'char_persona': '历史。',
        'world_scenario': '路口',
        'char_greeting': '上午好。',
      }),
    );
    expect(old.field('scenario'), '路口');
    expect(data(old)['first_mes'], '上午好。');
    final v3 = readCard({
      ...sample(),
      'nickname': '票员',
      'group_only_greetings': ['各位好。'],
      'creator_notes_multilingual': {'zh': '说明'},
      'creation_date': 111,
      'assets': [
        {'type': 'icon', 'name': 'main', 'uri': 'ccdefault:', 'ext': 'png'},
      ],
    }, v3: true);
    final clean = await picture(36, 72);
    final pv2 = chunk(
      clean,
      'tEXt',
      latin1.encode('chara\x00${base64.encode(old.jsonBytes())}'),
    );
    final both = chunk(pv2, 'iTXt', [
      ...ascii.encode('ccv3'),
      0,
      0,
      0,
      0,
      0,
      ...ascii.encode(base64.encode(v3.jsonBytes())),
    ]);
    final read = await OxCharacterCardFile.read(both);
    expect(read.card.v3, true);
    expect(read.card.field('name'), '提灯员');
    expect(read.avatar, isNotNull);
    expect(read.cover, isNotNull);
    expect(data(read.card)['nickname'], '票员');
    final dir = await Directory.systemTemp.createTemp('card_png_');
    addTearDown(() => dir.delete(recursive: true));
    final svc = OxPersistenceService(filePath: '${dir.path}/state.json');
    final app = OxAppProviders(persistence: svc);
    addTearDown(app.dispose);
    expect(
      await read.install(
        app,
        read.card,
        useCharacterBook: true,
        pausedEntries: {0, 8},
      ),
      true,
    );
    final agent = app.activeAgentById(read.card.sourceId)!;
    expect(agent.pausedCharacterBookEntries, {0});
    final exported = await OxCharacterCardFile.exportPng(
      OxCharacterCard.fromAgent(agent),
      agent,
      svc.filePath,
    );
    final png = ByteData.sublistView(exported);
    expect((png.getUint32(16), png.getUint32(20)), (36, 72));
    final copy = await OxCharacterCardFile.read(exported);
    expect(data(copy.card), data(read.card));
    expect(copy.card.v3, true);
    expect(
      () => readCard({
        ...sample(),
        'assets': [
          {'type': 'icon', 'uri': 'file:///other.png'},
        ],
      }, v3: true),
      throwsFormatException,
    );
    final unrelated = File('${dir.path}/other.png')..writeAsBytesSync(clean);
    await expectLater(
      OxCharacterCardFile.exportPng(
        old,
        agent.copyWith(avatar: 'image:${unrelated.path}'),
        svc.filePath,
      ),
      throwsFormatException,
    );
    expect(unrelated.readAsBytesSync(), clean);
  });
  test('普通 JSON、损坏或超大 PNG 不能导入，来源不创建 Agent', () async {
    expect(
      () =>
          OxCharacterCard.read(encoded({'name': '设置', 'harnessToken': 'test'})),
      throwsFormatException,
    );
    await expectLater(
      OxCharacterCardFile.read(await picture(16, 16)),
      throwsFormatException,
    );
    final tagged = chunk(
      await picture(16, 16),
      'tEXt',
      utf8.encode('chara\x00${base64.encode(readCard(sample()).jsonBytes())}'),
    );
    tagged[37] ^= 1;
    await expectLater(OxCharacterCardFile.read(tagged), throwsFormatException);
    final big = Uint8List(OxCharacterCardFile.maxBytes + 1);
    await expectLater(OxCharacterCardFile.read(big), throwsFormatException);
  });
  test('并发导入只留下一个头像，写入失败和已归档角色保留原资料', () async {
    final dir = await Directory.systemTemp.createTemp('card_failure_');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/state.json';
    final root = Directory('$path.avatars');
    final card = readCard(sample());
    final file = OxCharacterCardFile(
      card,
      avatar: await picture(12, 12),
      cover: await picture(12, 24),
    );
    final failed = OxAppProviders(persistence: FailingCardStorage(path));
    addTearDown(failed.dispose);
    expect(await file.install(failed, card), false);
    expect(failed.activeAgentById(card.sourceId), isNull);
    expect(root.listSync(), isEmpty);
    final good = OxAppProviders(
      persistence: OxPersistenceService(filePath: path),
    );
    addTearDown(good.dispose);
    final first = file.install(good, card.edited({'name': '晚班'}));
    final second = file.install(good, card.edited({'name': '早班'}));
    final outcomes = await Future.wait([first, second]);
    expect(outcomes.where((value) => value), hasLength(1));
    final agent = good.activeAgentById(card.sourceId)!;
    final bytes = File(agent.avatar.substring(6)).readAsBytesSync();
    expect(root.listSync(), hasLength(1));
    good.upsertAgent(agent.copyWith(archived: true));
    expect(good.activeAgentById(card.sourceId), isNull);
    expect(await file.install(good, card), false);
    expect(root.listSync(), hasLength(1));
    expect(File(agent.avatar.substring(6)).readAsBytesSync(), bytes);
  });
  testWidgets('窄屏大字从新建资料选择角色卡，取消选择或放弃预览可继续原草稿', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('card_picker_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final app = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    );
    addTearDown(app.dispose);
    final doc = File('${dir.path}/station.json')
      ..writeAsBytesSync(readCard(sample()).jsonBytes());
    String? path;
    const picker = MethodChannel('orionekox/file_picker');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(picker, (call) async {
      expect(call.method, 'pickFiles');
      expect(call.arguments, {
        'allowMultiple': false,
        'extensions': ['json', 'png'],
      });
      return path == null ? null : [path];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(picker, null));
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => OxThemeHost(
          controller: app.themeController,
          child: MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
        ),
        home: AgentWorkspacePage(providers: app),
      ),
    );
    await tester.tap(find.text('新建'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).first, '创建页草稿');
    await tester.tap(find.text('从角色卡导入'));
    await tester.pumpAndSettle();
    expect(find.text('创建页草稿'), findsOneWidget);
    path = doc.path;
    await tester.tap(find.text('从角色卡导入'));
    for (var i = 0; i < 30 && find.text('角色卡预览').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(find.text('角色卡预览'), findsOneWidget);
    final alternatives = find.text('候选开场白');
    await tester.ensureVisible(alternatives);
    await tester.pumpAndSettle();
    expect(find.text('下一班车。'), findsOneWidget);
    await tester.tap(alternatives);
    await tester.pumpAndSettle();
    expect(find.text('下一班车。').hitTestable(), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('角色书'));
    await tester.tap(find.text('角色书'));
    await tester.pumpAndSettle();
    expect(find.text('关键词 · 雨灯'), findsOneWidget);
    await tester.tap(find.text('条目 1'));
    await tester.pumpAndSettle();
    expect(find.text('第七站。').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    final entry = find.bySemanticsLabel('此 Agent 使用条目 1');
    await tester.tap(entry);
    await tester.pumpAndSettle();
    expect(find.text('已为此 Agent 暂停 · 关键词 · 雨灯'), findsOneWidget);
    expect(find.text('第七站。').hitTestable(), findsOneWidget);
    final control = find.bySemanticsLabel(RegExp('此 Agent 启用角色书'));
    await tester.ensureVisible(control);
    await tester.tap(control);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('车站 · 1 条 · 已启用'), findsOneWidget);
    await tester.ensureVisible(find.byType(EditableText).first);
    await tester.enterText(find.byType(EditableText).first, '无需保存');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('创建页草稿'), findsOneWidget);
    expect(app.activeAgentById(readCard(sample()).sourceId), isNull);
    expect(tester.takeException(), isNull);
  });
  testWidgets('Agent 资料中可单独暂停和恢复同名可用词条，原卡停用项仅可查阅', (tester) async {
    tester.view.physicalSize = const Size(680, 980);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final app = OxAppProviders();
    addTearDown(app.dispose);
    final card = readCard({
      ...sample(),
      'character_book': {
        'name': '两站时刻',
        'entries': [
          for (final name in ['首班', '末班', '停用'])
            {
              'name': '线路',
              'keys': ['发车'],
              'content': name,
              'enabled': name != '停用',
            },
        ],
      },
    });
    expect(
      await OxCharacterCardFile(card)
          .install(app, card, useCharacterBook: true),
      true,
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            OxThemeHost(controller: app.themeController, child: child!),
        home: AgentDetailPage(providers: app, agentId: card.sourceId),
      ),
    );
    Future<void> open() async {
      await tester.pumpAndSettle();
      final book = find.text('角色书');
      await tester.ensureVisible(book);
      await tester.pumpAndSettle();
      await tester.tap(book);
      await tester.pumpAndSettle();
    }

    await open();
    final first = find.bySemanticsLabel('此 Agent 使用条目 1，线路');
    final second = find.bySemanticsLabel('此 Agent 使用条目 2，线路');
    expect(first, findsOneWidget);
    expect(second, findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('此 Agent 使用条目 3')), findsNothing);
    expect(find.text('原卡已停用'), findsOneWidget);
    await tester.tap(second);
    await tester.pumpAndSettle();
    expect(app.activeAgentById(card.sourceId)!.pausedCharacterBookEntries, {1});
    expect(find.text('已为此 Agent 暂停 · 关键词 · 发车'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await open();
    expect(find.text('已为此 Agent 暂停 · 关键词 · 发车'), findsOneWidget);
    await tester.tap(second);
    await tester.pumpAndSettle();
    expect(
      app.activeAgentById(card.sourceId)!.pausedCharacterBookEntries,
      isEmpty,
    );
    expect(find.text('已为此 Agent 暂停 · 关键词 · 发车'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('保存选择器收到完整字形且系统可创建的文件名，取消不写文件', () async {
    const glyph = '👩🏽‍🚀';
    final name = List.filled(100, glyph).join();
    const picker = MethodChannel('orionekox/file_picker');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    String? received;
    messenger.setMockMethodCallHandler(picker, (call) async {
      expect(call.method, 'saveFile');
      received = call.arguments['suggestedName'] as String;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(picker, null));
    expect(
      await OxCharacterCardDocuments.save(name, Uint8List(1), png: false),
      false,
    );
    final stem = received!.substring(0, received!.length - '.json'.length);
    expect(stem, isNotEmpty);
    expect(stem.replaceAll(glyph, ''), isEmpty);
    expect(utf8.encode(received!).length, lessThanOrEqualTo(255));
  });
}
