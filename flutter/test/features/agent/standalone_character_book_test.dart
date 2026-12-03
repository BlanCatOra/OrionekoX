import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_character_card.dart';
import 'package:orionekox/core/services/agents/ox_character_card_png.dart';
import 'package:orionekox/core/services/agents/ox_standalone_character_book.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/agent/agent_detail_page.dart';

Map<String, dynamic> row(String key, String body) => {
  'keys': [key],
  'content': body,
  'enabled': true,
  'extensions': {},
  'insertion_order': 10,
};
Map<String, dynamic> rawBook() => {
  'name': '碑拓',
  'extensions': {},
  'entries': [
    row('桥柱', '左柱刻有水位线。'),
    {...row('', '固定书签。'), 'constant': true, 'position': 'after_char'},
  ],
};
OxStandaloneBookSource standalone(String name, Map<String, dynamic> value) =>
    OxStandaloneBookSource.read(name, jsonEncode(value));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('标准裸对象与 V3 封装读取同一组词条，未知资料保持原样', () {
    final plain = standalone('一.json', rawBook());
    final wrapper = standalone('二.json', {
      'spec': 'lorebook_v3',
      'data': rawBook(),
      'extra': {'future': 2},
    });
    for (final s in [plain, wrapper]) {
      expect(s.book!.name, '碑拓');
      expect(s.book!.match(['桥柱'], {}).hits.map((e) => e.text), [
        '左柱刻有水位线。',
        '固定书签。',
      ]);
    }
    final extended = standalone('有扩展.json', {
      'entries': [
        {
          ...row('甲', '保留在原指定深度'),
          'extensions': {'position': 4},
        },
        {
          ...row('甲', '指定概率'),
          'extensions': {'probability': 40, 'useProbability': true},
        },
        {
          ...row('甲', '不区分大小写'),
          'extensions': {
            'some_author': {'note': '目录笔记'},
          },
        },
      ],
    });
    expect(extended.book!.match(['甲'], {}).hits.map((h) => h.text), ['不区分大小写']);
    for (final bad in [
      '{}',
      '{"spec":"chara_card_v3","data":{"name":"卡"}}',
      '{"entries":{"wrong":{"key":[],"content":"bad"}}}',
      '{"entries":[{"content":"bad","keys":1}]}',
      '{oops',
    ]) {
      expect(
        () => OxStandaloneBookSource.read('a.json', bad),
        throwsFormatException,
      );
    }
    expect(
      () => OxStandaloneBookSource.read('../a.json', '{}'),
      throwsFormatException,
    );
    expect(
      () => OxStandaloneBookSource.read(
        'large.json',
        ' ' * (OxStandaloneBookSource.maxBytes + 1),
      ),
      throwsFormatException,
    );
  });

  test('World Info 对齐原生辅助词与位置，受额外条件限制的正文只保存在原文件', () {
    Map<String, dynamic> native(
      String text, [
      Map<String, dynamic> overrides = const {},
    ]) => {
      'key': ['Reed'],
      'keysecondary': [],
      'comment': '目录',
      'content': text,
      'selective': true,
      'disable': false,
      'order': 100,
      'position': 0,
      'useProbability': true,
      'probability': 100,
      ...overrides,
    };
    final input = {
      'entries': {
        '9': native('首段'),
        '12': native('辅段', {
          'keysecondary': ['谷'],
          'selectiveLogic': 0,
          'position': 1,
          'caseSensitive': true,
        }),
        '14': native('反向条件', {
          'keysecondary': ['谷'],
          'selectiveLogic': 2,
        }),
        '34': native('作者关闭', {'disable': true}),
        '35': native('指定深度', {'position': 4}),
        '37': native('概率正文', {'probability': 10}),
        '39': native('正则正文', {
          'key': ['/Reed/i'],
        }),
        '42': native('群组正文', {'group': '抽样'}),
        '55': native('只匹配全词', {'matchWholeWords': true}),
        '57': native('限定角色', {
          'characterFilter': {
            'names': ['甲'],
          },
        }),
        '64': native('固定正文', {'constant': true, 'key': [], 'order': 200}),
      },
      'future': {'keep': '原样'},
    };
    final source = standalone('溪岸.json', input);
    final book = source.book!;
    expect(source.format, 'SillyTavern World Info');
    expect(book.name, '溪岸');
    expect(book.entries.where((e) => e.inactiveReason == null), hasLength(4));
    expect(book.match(['Reed'], {}).hits.map((h) => h.text), [
      '首段',
      '反向条件',
      '固定正文',
    ]);
    expect(book.entries[1].afterCharacter, true);
    expect(book.match(['reed 谷'], {}).hits.map((e) => e.text), ['首段', '固定正文']);
    expect(book.match(['Reed 谷'], {}).hits.map((e) => e.text), [
      '首段',
      '辅段',
      '固定正文',
    ]);
    expect(book.entries[3].inactiveReason, '原书已停用');
    expect(jsonDecode(source.text), input);
  });

  test('独立书保留原卡与其开关，冷开、重复选择、替换和移除不混用来源', () async {
    final dir = await Directory.systemTemp.createTemp('local_book_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final svc = OxPersistenceService(filePath: '${dir.path}/state.json');
    var app = OxAppProviders(persistence: svc);
    addTearDown(() => app.dispose());
    final original = OxCharacterCard.read(
      utf8.encode(
        jsonEncode({
          'spec': 'chara_card_v2',
          'data': {
            'name': '桥工',
            'description': '只负责勘测。',
            'character_book': {
              'name': '原卡书',
              'entries': [row('桥柱', '原刻号。'), row('北码头', '作者题记。')],
            },
          },
        }),
      ),
    );
    expect(
      await OxCharacterCardFile(original)
          .install(app, original, useCharacterBook: true, pausedEntries: {0}),
      true,
    );
    final owner = app.activeAgentById(original.sourceId)!;
    app.upsertAgent(const OxAgentSummary(id: 'other', name: '荷工'));
    final raw = JsonEncoder.withIndent('  ')
        .convert({'spec': 'lorebook_v3', 'data': rawBook()})
        .replaceAll('\n', '\r\n');
    final external = OxStandaloneBookSource.read('碑拓.json', raw, bom: true);
    final before = app.captureTurnPrompt(
      owner,
      characterBookConversation: ['北码头'],
    );
    expect(await app.replaceStandaloneBook(owner, external), true);
    final installed = app.activeAgentById(owner.id)!;
    expect(installed.systemPrompt, owner.systemPrompt);
    expect(installed.characterCardJson, owner.characterCardJson);
    expect(installed.activeBookEnabled, true);
    expect(installed.pausedBookEntries, isEmpty);
    expect(before(installed, 'tool', []).characterBookSources, isEmpty);
    expect(await app.saveCharacterBookEntryUse(owner, 1, false), false);
    expect(await app.saveCharacterBookEntryUse(installed, 1, false), true);
    final paused = app.activeAgentById(owner.id)!;
    expect(await app.replaceStandaloneBook(paused, external), true);
    expect(app.activeAgentById(owner.id)!.pausedBookEntries, {1});
    app.dispose();
    app = OxAppProviders(persistence: svc)..restoreFromDisk();
    final cold = app.activeAgentById(owner.id)!;
    expect(cold.standaloneBook!.source.text, raw);
    expect(cold.standaloneBook!.source.bom, true);
    expect(cold.pausedBookEntries, {1});
    final sample = [
      {'role': 'user', 'content': '北码头桥柱'},
    ];
    final preview = app.previewSystemPrompt(cold, history: sample);
    expect(preview.text, contains('左柱刻有水位线。'));
    for (final old in ['原刻号。', '作者题记。', '固定书签。']) {
      expect(preview.text, isNot(contains(old)));
    }
    expect(OxCharacterCard.fromAgent(cold).book!.name, '碑拓');
    expect(
      jsonDecode(
        utf8.decode(
          OxCharacterCard.fromAgent(cold, useStandaloneBook: false).jsonBytes(),
        ),
      )['data']['character_book'],
      jsonDecode(original.sourceJson)['data']['character_book'],
    );
    expect(app.activeAgentById('other')!.characterBook, isNull);
    final substitute = standalone('替代.json', {
      'entries': [row('泽', '新书。')],
    });
    expect(await app.replaceStandaloneBook(cold, substitute), true);
    expect(await app.replaceStandaloneBook(cold, null), false);
    expect(app.activeAgentById(owner.id)!.pausedBookEntries, isEmpty);
    expect(
      await app.replaceStandaloneBook(app.activeAgentById(owner.id)!, null),
      true,
    );
    final restored = app.activeAgentById(owner.id)!;
    expect(restored.characterBook!.name, '原卡书');
    expect(restored.pausedBookEntries, {0});
    final after = app.previewSystemPrompt(restored, history: sample);
    expect(after.text, contains('作者题记。'));
    expect(after.text, isNot(contains('左柱刻有水位线。')));
  });

  testWidgets('没有卡的 Agent 从系统选择器预览，取消保留原状，确认后才启用', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(680, 980);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('book_picker_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final source = File('${dir.path}/溪岸.json')
      ..writeAsStringSync(
        jsonEncode({
          'entries': {
            '8': {
              'key': ['浅滩'],
              'content': '桩位在上游。',
              'disable': false,
              'position': 0,
              'keysecondary': [],
              'selective': true,
            },
          },
        }),
      );
    final app = OxAppProviders();
    addTearDown(app.dispose);
    app.upsertAgent(
      const OxAgentSummary(id: 'local', name: '勘测员', systemPrompt: '保留我的人设。'),
    );
    const channel = MethodChannel('orionekox/file_picker');
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var pick = false;
    m.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'pickFiles');
      expect(call.arguments, {
        'allowMultiple': false,
        'extensions': ['json'],
      });
      return pick ? [source.path] : null;
    });
    addTearDown(() => m.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      MaterialApp(
        builder: (c, child) =>
            OxThemeHost(controller: app.themeController, child: child!),
        home: AgentDetailPage(providers: app, agentId: 'local'),
      ),
    );
    Future<void> choose() async {
      final tile = find.text('角色书');
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      if (pick) {
        for (var i = 0; i < 50 && find.text('导入并启用').evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 15)),
          );
          await tester.pump(const Duration(milliseconds: 40));
        }
        await tester.pumpAndSettle();
      }
    }

    await choose();
    expect(app.activeAgentById('local')!.standaloneBook, isNull);
    pick = true;
    await choose();
    expect(find.textContaining('1 条可用于聊天，0 条仅保留。'), findsOneWidget);
    expect(find.textContaining('勘测员'), findsWidgets);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(app.activeAgentById('local')!.standaloneBook, isNull);
    await choose();
    await tester.tap(find.text('导入并启用'));
    await tester.pumpAndSettle();
    final owner = app.activeAgentById('local')!;
    expect(owner.characterBook!.name, '溪岸');
    expect(owner.activeBookEnabled, true);
    expect(owner.systemPrompt, '保留我的人设。');
    expect(tester.takeException(), isNull);
  });
}
