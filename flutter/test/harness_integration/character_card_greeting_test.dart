import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ox_chat/ox_chat.dart' show OxEditorialMarkdown;
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_character_card.dart';
import 'package:orionekox/core/services/agents/ox_character_card_png.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';

class _Loopback extends HttpOverrides {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late OxPersistenceService store;
  late OxAppProviders app;
  late OxChatRuntimeController chat;
  late HttpServer server;
  final requests = <Map<String, dynamic>>[];
  Future<bool> send(String text) => HttpOverrides.runWithHttpOverrides(
    () => chat.sendMessageWithActiveConfig(text),
    _Loopback(),
  );
  Future<String> addCard(
    String name,
    String opening, [
    List<String> alternatives = const [],
  ]) async {
    final card = OxCharacterCard.read(
      utf8.encode(
        jsonEncode({
          'name': name,
          'description': '一本资料。',
          'first_mes': opening,
          'alternate_greetings': alternatives,
        }),
      ),
    );
    expect(await OxCharacterCardFile(card).install(app, card), true);
    final agent = app.activeAgentById(card.sourceId)!;
    app.upsertAgent(
      agent.copyWith(
        providerId: 'local',
        model: 'catalog',
        toolPolicy: 'never',
      ),
    );
    return card.sourceId;
  }

  setUp(() async {
    root = await Directory.systemTemp.createTemp('card_opening_');
    store = OxPersistenceService(filePath: '${root.path}/data.json');
    app = OxAppProviders(persistence: store);
    chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
      resumeHarness: false,
    );
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    requests.clear();
    server.listen((req) async {
      requests.add(
        jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, dynamic>,
      );
      req.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      req.response.write(
        'data: {"choices":[{"delta":{"content":"已校对。"},"finish_reason":"stop"}]}\n\ndata: [DONE]\n\n',
      );
      await req.response.close();
    });
    app.upsertProvider(
      OxProviderConfig(
        id: 'local',
        name: '本机目录',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['catalog'],
        selectedModel: 'catalog',
      ),
    );
  });
  tearDown(() async {
    chat.dispose();
    app.dispose();
    await server.close(force: true);
    if (await root.exists()) await root.delete(recursive: true);
  });
  test('不同 Agent 的新对话保存各自的一条卡片开场白，冷启与切换不补历史', () async {
    final a = await addCard('校勘员', '  请翻开第一册。\n留意书脊。  ');
    final b = await addCard('票务员', '最后一班车到了。');
    final blank = await addCard('图书员', '   ');
    final old = chat.activeSessionId;
    expect(chat.messages, isEmpty);
    chat.createSession('甲的新资料', agentId: a);
    final sessionA = chat.activeSessionId;
    final greeting = chat.messages.single;
    expect(greeting.text, '请翻开第一册。\n留意书脊。');
    expect(greeting.isUser, false);
    expect(greeting.toJson()['cardGreeting'], {'agentId': a, 'name': '校勘员'});
    expect(greeting.turnId, isEmpty);
    expect(
      chat.exportMessages(OxExportFormat.markdown),
      contains(greeting.text),
    );
    expect(chat.uniqueActivityOf(sessionA, {}), isEmpty);
    chat.createSession('乙的票务', agentId: b);
    final sessionB = chat.activeSessionId;
    expect(chat.messages.single.text, '最后一班车到了。');
    chat.createSession('空白卡片', agentId: blank);
    expect(chat.messages, isEmpty);
    chat.createSession('甲的另一本', agentId: a);
    expect(chat.messages.single.text, greeting.text);
    expect(chat.messages.single.id, isNot(greeting.id));
    chat.switchSession(old);
    expect(chat.messages, isEmpty);
    chat.dispose();
    app.dispose();
    app = OxAppProviders(persistence: store)..restoreFromDisk();
    chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
      resumeHarness: false,
    );
    expect(chat.activeSessionId, old);
    expect(chat.messages, isEmpty);
    chat.switchSession(sessionA);
    expect(chat.messages.single.id, greeting.id);
    chat.updateActiveSessionBinding(agentId: b);
    expect(chat.activeSession.agentId, b);
    expect(chat.messages.single.toJson()['cardGreeting'], {
      'agentId': a,
      'name': '校勘员',
    });
    expect(chat.exportMessages(OxExportFormat.markdown), contains('校勘员'));
    final exported = jsonDecode(chat.exportMessages(OxExportFormat.json));
    expect(exported['messages'].single['cardGreeting']['name'], '校勘员');
    chat.deleteMessage(greeting.id);
    chat.switchSession(sessionB);
    chat.switchSession(sessionA);
    expect(chat.messages, isEmpty);
    expect(requests, isEmpty);
  });
  test('只有 Agent 资料时，后台任务不创建开场白，第一次普通启动保存一次', () async {
    final a = await addCard('校勘员', '今日卷宗。');
    final firstStore = OxPersistenceService(
      filePath: '${root.path}/first.json',
    );
    await firstStore.saveConfirmed({
      'agents': [app.activeAgentById(a)!.toJson()],
      'agentId': a,
    });
    final fresh = OxAppProviders(persistence: firstStore)..restoreFromDisk();
    addTearDown(fresh.dispose);
    final headless = OxChatRuntimeController(
      appProviders: fresh,
      seedInitialDemo: false,
      seedCardGreeting: false,
      resumeHarness: false,
    );
    expect(headless.messages, isEmpty);
    headless.dispose();
    final foreground = OxChatRuntimeController(
      appProviders: fresh,
      seedInitialDemo: false,
      resumeHarness: false,
    );
    final greeting = foreground.messages.single;
    expect(greeting.text, '今日卷宗。');
    expect(
      firstStore.loadSync()['chatMessages']['s_main'].single['id'],
      greeting.id,
    );
    foreground.dispose();
    final cold = OxChatRuntimeController(
      appProviders: fresh,
      seedInitialDemo: false,
      resumeHarness: false,
    );
    expect(cold.messages.single.id, greeting.id);
    cold.dispose();
    app.upsertAgent(
      const OxAgentSummary(id: 'damaged', name: '残缺的卡', characterCardJson: '{'),
    );
    chat.createSession('继续聊天', agentId: 'damaged');
    expect(chat.messages, isEmpty);
    app.upsertAgent(app.activeAgentById(a)!.copyWith(archived: true));
    chat.createSession('已归档', agentId: a);
    expect(chat.messages, isEmpty);
  });
  test('只在未开始的本会话替换原作者的开场白，同步原文并持久化', () async {
    final a = await addCard('校勘员', '卷一', ['  卷二\n目录  ', ' ', '卷一', '卷二\n目录']);
    final b = await addCard('票务员', '', ['  站台  ', '检票']);
    chat.createSession('第一本', agentId: a);
    final first = chat.activeSessionId;
    final row = chat.messages.single;
    expect(chat.cardGreetingChoices(row), ['卷一', '卷二\n目录']);
    final created = row.createdAtMs;
    chat.createSession('第二本', agentId: a);
    final second = chat.activeSessionId;
    expect(
      chat.chooseCardGreeting(first, row, previous: '卷一', selected: '卷二\n目录'),
      false,
    );
    expect(chat.messages.single.text, '卷一');
    chat.switchSession(first);
    chat.updateActiveSessionBinding(agentId: b);
    expect(
      chat.chooseCardGreeting(first, row, previous: '卷一', selected: '站台'),
      false,
    );
    chat.saveDraft('还在输入');
    expect(chat.cardGreetingChoices(row), isEmpty);
    chat.saveDraft('');
    expect(
      chat.chooseCardGreeting(first, row, previous: '卷一', selected: '卷二\n目录'),
      true,
    );
    expect(
      chat.chooseCardGreeting(first, row, previous: '卷一', selected: '卷一'),
      false,
    );
    expect(row.rawMarkdown, '卷二\n目录');
    expect(row.createdAtMs, created);
    expect(row.cardGreeting?.agentId, a);
    expect(requests, isEmpty);
    chat.dispose();
    app.dispose();
    app = OxAppProviders(persistence: store)..restoreFromDisk();
    chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
      resumeHarness: false,
    );
    expect(chat.activeSessionId, first);
    expect(chat.activeSession.agentId, b);
    expect(chat.messages.single.id, row.id);
    expect(chat.messages.single.cardGreeting?.agentId, a);
    expect(chat.messages.single.text, '卷二\n目录');
    expect(chat.cardGreetingChoices(chat.messages.single), ['卷一', '卷二\n目录']);
    expect(await send('核对车站'), true);
    expect(requests, hasLength(1));
    expect(jsonEncode(requests.single['messages']), isNot(contains('卷二')));
    final original = chat.messages.first;
    expect(chat.cardGreetingChoices(original), isEmpty);
    for (final later in chat.messages.skip(1).toList()) {
      chat.deleteMessage(later.id);
    }
    expect(chat.messages.single, same(original));
    expect(
      chat.chooseCardGreeting(
        first,
        original,
        previous: original.text,
        selected: '卷一',
      ),
      false,
    );
    chat.switchSession(second);
    expect(chat.messages.single.text, '卷一');
    chat.createSession('夜班新会话', agentId: b);
    expect(chat.messages.single.text, '站台');
    expect(chat.cardGreetingChoices(chat.messages.single), ['站台', '检票']);
  });

  testWidgets('开场白内选候选，取消和草稿不改消息', (tester) async {
    tester.view.physicalSize = const Size(400, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final owner = await tester.runAsync(() => addCard('校勘员', '卷一', ['卷二\n目录']));
    chat.createSession('新卷', agentId: owner!);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            OxThemeHost(controller: app.themeController, child: child!),
        home: Scaffold(
          body: ChatWorkbenchPage(providers: app, runtime: chat),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final choose = find.text('更换开场白');
    await tester.tap(choose);
    await tester.pumpAndSettle();
    expect(find.text('卷二\n目录'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(chat.messages.single.text, '卷一');
    await tester.tap(choose);
    await tester.pumpAndSettle();
    await tester.tap(find.text('卷二\n目录'));
    await tester.pumpAndSettle();
    expect(chat.messages.single.text, '卷二\n目录');
    final rendered = tester.widget<OxEditorialMarkdown>(
      find.byType(OxEditorialMarkdown),
    );
    expect(rendered.text, '卷二\n目录');
    await tester.enterText(find.byType(EditableText).last, '我的草稿');
    await tester.pump();
    expect(choose, findsNothing);
    expect(chat.messages.single.text, '卷二\n目录');
    await tester.enterText(find.byType(EditableText).last, '');
    await tester.pump();
    expect(choose, findsOneWidget);
    expect(requests, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 400));
  });

  test('本地开场白不会触发请求、重生成或混入下一轮模型历史', () async {
    final owner = await addCard('票务员', 'LOCAL_CARD_GREETING');
    chat.createSession('北站', agentId: owner);
    expect(chat.messages.single.text, 'LOCAL_CARD_GREETING');
    expect(await chat.regenerateMessage(chat.messages.single.id), false);
    expect(requests, isEmpty);
    expect(await send('核对班次'), true);
    expect(requests, hasLength(1));
    final history = requests.single['messages'] as List;
    expect(jsonEncode(history), isNot(contains('LOCAL_CARD_GREETING')));
    expect(history.where((m) => m['role'] == 'user').single['content'], '核对班次');
    expect(chat.messages.map((m) => m.text), [
      'LOCAL_CARD_GREETING',
      '核对班次',
      '已校对。',
    ]);
    expect(chat.uniqueActivityOf(chat.activeSessionId, {}), hasLength(2));
    expect(await send('下一个站呢'), true);
    expect(requests, hasLength(2));
    expect(
      jsonEncode(requests.last['messages']),
      isNot(contains('LOCAL_CARD_GREETING')),
    );
    expect(
      (requests.last['messages'] as List)
          .where((m) => m['role'] == 'assistant')
          .single['content'],
      '已校对。',
    );
  });
}
