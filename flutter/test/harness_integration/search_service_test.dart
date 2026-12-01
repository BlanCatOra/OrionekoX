import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/chat_features/ox_search_service.dart';
import 'package:orionekox/core/services/life/ox_life_store.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/search/search_page.dart';

void main() {
  group('搜索服务', () {
    late OxMemoryStore memory;
    late OxToolRegistry tools;

    setUp(() {
      memory = OxMemoryStore();
      tools = OxToolRegistry();
    });

    tearDown(() {
      memory.dispose();
    });

    OxSearchService build({
      List<({String id, String title})> sessions = const [],
      Map<String, List<({String id, bool isUser, String text})>> messages =
          const {},
      String agentId = 'a1',
    }) {
      return OxSearchService(
        sessions: () => sessions,
        messagesOf: (id) => messages[id] ?? const [],
        memoryStore: memory,
        toolRegistry: tools,
        agentId: () => agentId,
      );
    }

    test('空查询返回空结果', () {
      final service = build();
      expect(service.search('', OxSearchScope.all), isEmpty);
      expect(service.search('   ', OxSearchScope.all), isEmpty);
    });

    test('命中会话标题', () {
      final service = build(
        sessions: <({String id, String title})>[
          (id: 's1', title: '迁移检查会话'),
          (id: 's2', title: '无关会话'),
        ],
      );
      final hits = service.search('迁移', OxSearchScope.session);
      expect(hits, hasLength(1));
      expect(hits.single.sessionId, 's1');
      expect(hits.single.scope, OxSearchScope.session);
    });

    test('命中消息正文并给出位置', () {
      final service = build(
        sessions: <({String id, String title})>[
          (id: 's1', title: '会话一'),
        ],
        messages: <String, List<({String id, bool isUser, String text})>>{
          's1': <({String id, bool isUser, String text})>[
            (id: 'm1', isUser: true, text: '第一条'),
            (id: 'm2', isUser: false, text: '这里提到 material_ui 迁移'),
          ],
        },
      );
      final hits = service.search('material_ui', OxSearchScope.session);
      expect(hits, hasLength(1));
      expect(hits.single.messageId, 'm2');
      expect(hits.single.locationPath, contains('第 2 条消息'));
    });

    test('命中记忆且按 Agent 隔离', () {
      memory.upsert(
        const OxMemoryRecord(
          id: 'mem1',
          layer: OxMemoryLayer.l2,
          content: '偏好使用 material_ui',
          agentId: 'a1',
        ),
      );
      memory.upsert(
        const OxMemoryRecord(
          id: 'mem2',
          layer: OxMemoryLayer.l2,
          content: '别的 Agent 也提 material_ui',
          agentId: 'a2',
        ),
      );
      final service = build(agentId: 'a1');
      final hits = service.search('material_ui', OxSearchScope.memory);
      expect(hits, hasLength(1));
      expect(hits.single.id, contains('mem1'));
    });

    test('命中工具名与说明', () {
      tools.upsert(
        const OxToolSpec(
          name: 'workspace_reader',
          description: '读取工作区文件',
          source: OxToolSource.builtin,
          permissions: <String>['读文件'],
        ),
      );
      final service = build();
      expect(service.search('workspace', OxSearchScope.tool), hasLength(1));
      expect(service.search('读文件', OxSearchScope.tool), hasLength(1));
      expect(service.search('不存在', OxSearchScope.tool), isEmpty);
    });

    test('全部范围合并三类结果并按分数排序', () {
      memory.upsert(
        const OxMemoryRecord(
          id: 'mem1',
          layer: OxMemoryLayer.l1,
          content: '共同关键词 记忆',
          agentId: 'a1',
        ),
      );
      tools.upsert(
        const OxToolSpec(
          name: '共同关键词工具',
          description: '共同关键词',
          source: OxToolSource.builtin,
        ),
      );
      final service = build(
        sessions: <({String id, String title})>[
          (id: 's1', title: '共同关键词会话'),
        ],
      );
      final hits = service.search('共同关键词', OxSearchScope.all);
      expect(hits.length, greaterThanOrEqualTo(3));
      // 分数降序。
      for (var i = 1; i < hits.length; i++) {
        expect(hits[i - 1].score, greaterThanOrEqualTo(hits[i].score));
      }
    });

    test('范围过滤只返回该范围', () {
      memory.upsert(
        const OxMemoryRecord(
          id: 'mem1',
          layer: OxMemoryLayer.l1,
          content: '关键词 记忆',
          agentId: 'a1',
        ),
      );
      tools.upsert(
        const OxToolSpec(
          name: '关键词工具',
          description: '关键词',
          source: OxToolSource.builtin,
        ),
      );
      final service = build(
        sessions: <({String id, String title})>[
          (id: 's1', title: '关键词会话'),
        ],
      );
      final memoryHits = service.search('关键词', OxSearchScope.memory);
      expect(memoryHits.every((h) => h.scope == OxSearchScope.memory), isTrue);
      final toolHits = service.search('关键词', OxSearchScope.tool);
      expect(toolHits.every((h) => h.scope == OxSearchScope.tool), isTrue);
    });

    test('片段截断保留命中词', () {
      final long = '${'填充' * 60}目标词${'尾巴' * 60}';
      final service = build(
        sessions: <({String id, String title})>[
          (id: 's1', title: '会话'),
        ],
        messages: <String, List<({String id, bool isUser, String text})>>{
          's1': <({String id, bool isUser, String text})>[
            (id: 'm1', isUser: false, text: long),
          ],
        },
      );
      final hits = service.search('目标词', OxSearchScope.session);
      expect(hits.single.snippet, contains('目标词'));
      expect(hits.single.snippet.length, lessThan(long.length));
    });
  });

  group('搜索页接线', () {
    late Directory dir;
    late OxAppProviders providers;
    late OxChatRuntimeController runtime;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('search_page_');
      providers = OxAppProviders(
        persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
      );
      runtime = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      );
    });

    tearDown(() async {
      runtime.dispose();
      providers.dispose();
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    Future<void> pump(WidgetTester tester, Widget page) async {
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: providers.themeController,
            child: Builder(builder: (context) => page),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 200));
    }

    Future<void> openSearch(
      WidgetTester tester,
      ValueChanged<SearchResultHit> onNavigate,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          builder: (_, child) =>
              OxThemeHost(controller: providers.themeController, child: child!),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (context) => SearchPage(
                      providers: providers,
                      runtime: runtime,
                      onNavigateHit: onNavigate,
                      onExit: () => Navigator.of(context).pop(),
                    ),
                  ),
                ),
                child: const Text('打开全局搜索'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开全局搜索'));
      await tester.pumpAndSettle();
    }

    final selected = find.byWidgetPredicate(
      (widget) =>
          widget is Semantics &&
          widget.properties.selected == true &&
          widget.properties.liveRegion == true,
    );
    Finder selectedTitle(String title) =>
        find.descendant(of: selected, matching: find.text(title));
    Finder filter(String label) => find.descendant(
      of: find.byType(OxChoiceChipGroup<SearchScope>),
      matching: find.text(label),
    );
    EditableText input(WidgetTester tester) =>
        tester.widget<EditableText>(find.byType(EditableText));
    const desktop = TargetPlatformVariant({TargetPlatform.linux});

    testWidgets('进入全局搜索获得焦点，方向键滚动到所选会话且回车只打开一次', (tester) async {
      tester.view.physicalSize = const Size(700, 400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final platform = tester.binding.platformDispatcher;
      platform.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
      addTearDown(platform.clearAccessibilityFeaturesTestValue);
      for (var i = 0; i < 16; i++) {
        runtime.createSession('架构核对 $i', agentId: providers.currentAgentId);
      }
      final opened = <SearchResultHit>[];
      await openSearch(tester, opened.add);
      expect(input(tester).focusNode.hasPrimaryFocus, isTrue);
      expect(selected, findsNothing);

      tester.testTextInput.enterText('架构核对');
      await tester.pumpAndSettle();
      expect(find.text('共 16 条'), findsOneWidget);
      final first = selected.evaluate().single.widget.key;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pump();
      expect(selected.evaluate().single.widget.key, first);
      for (var i = 0; i < 10; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(input(tester).focusNode.hasPrimaryFocus, isTrue);
      expect(selected.evaluate().single.widget.key, isNot(first));
      expect(
        tester.getSemantics(selected).flagsCollection.isSelected.toBoolOrNull(),
        isTrue,
      );
      final transition = find.descendant(
        of: selected,
        matching: find.byType(AnimatedContainer),
      ).first;
      expect(tester.widget<AnimatedContainer>(transition).duration, Duration.zero);
      final region = tester.getRect(find.byType(CustomScrollView));
      final toolbar = tester.getRect(find.descendant(
        of: find.byType(PinnedHeaderSliver),
        matching: find.byType(BackdropFilter),
      ));
      final row = tester.getRect(selected);
      expect(row.top, greaterThanOrEqualTo(toolbar.bottom - 1));
      expect(row.bottom, lessThanOrEqualTo(region.bottom + 1));
      final expected = runtime.sessions.singleWhere(
        (session) => selectedTitle(session.title).evaluate().isNotEmpty,
      );

      await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyRepeatEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
      expect(opened, hasLength(1));
      expect(opened.single.sessionId, expected.id);
      await tester.tap(selectedTitle(expected.title));
      expect(opened.map((hit) => hit.sessionId), [expected.id, expected.id]);
      expect(tester.takeException(), isNull);
    }, variant: desktop);

    testWidgets('异步文件重排时保留所选归属，筛选与新查询不会打开旧结果', (tester) async {
      const marker = '同步核对字样';
      const path = '归档.txt';
      providers.memoryStore.upsert(
        OxMemoryRecord(
          id: 'matching-memory',
          layer: OxMemoryLayer.l2,
          content: marker,
          agentId: providers.currentAgentId,
        ),
      );
      providers.workspaceStore.upsert(
        const OxWorkspaceFile(path: path, content: marker),
      );
      final opened = <SearchResultHit>[];
      await openSearch(tester, opened.add);
      tester.testTextInput.enterText(marker);
      await tester.pump();
      final memory = selected.evaluate().single.widget.key;
      expect(find.text('共 1 条'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 150));
      await tester.pump();
      expect(find.text('共 2 条'), findsOneWidget);
      expect(selected.evaluate().single.widget.key, memory);
      await tester.sendKeyEvent(LogicalKeyboardKey.numpadEnter);
      expect(opened.single.memory?.id, 'matching-memory');
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await tester.pumpAndSettle();
      expect(selectedTitle(path), findsOneWidget);
      await tester.tap(filter('便签与文件'));
      await tester.pumpAndSettle();
      expect(selectedTitle(path), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(opened.last.workspace?.file.path, path);

      providers.workspaceStore.remove(path);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(opened, hasLength(2));
      expect(selected, findsNothing);
      await tester.tap(filter('全部'));
      await tester.pumpAndSettle();
      expect(selected.evaluate().single.widget.key, memory);
      tester.testTextInput.enterText('没有命中的新查询');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(selected, findsNothing);
      expect(opened, hasLength(2));
      expect(input(tester).focusNode.hasPrimaryFocus, isTrue);
    }, variant: desktop);

    testWidgets('组合输入时保留输入法按键，结束组合后 Esc 返回原页面', (tester) async {
      runtime.createSession('关键字第一会话', agentId: providers.currentAgentId);
      runtime.createSession('关键字第二会话', agentId: providers.currentAgentId);
      final opened = <SearchResultHit>[];
      await openSearch(tester, opened.add);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '关键字',
          selection: TextSelection.collapsed(offset: 3),
          composing: TextRange(start: 0, end: 3),
        ),
      );
      await tester.pumpAndSettle();
      final first = selected.evaluate().single.widget.key;
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(SearchPage), findsOneWidget);
      expect(opened, isEmpty);
      expect(selected.evaluate().single.widget.key, first);

      tester.testTextInput.enterText('关键字');
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      expect(input(tester).focusNode.hasPrimaryFocus, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(SearchPage), findsNothing);
      expect(find.text('打开全局搜索'), findsOneWidget);
    }, variant: desktop);

    testWidgets('手机保留空态、点按结果和手动调起键盘', (tester) async {
      runtime.createSession('键盘前台会话', agentId: providers.currentAgentId);
      final opened = <SearchResultHit>[];
      await openSearch(tester, opened.add);
      expect(input(tester).focusNode.hasFocus, isFalse);
      expect(find.text('搜索本机内容与设置'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '前台');
      await tester.pumpAndSettle();
      expect(selected, findsNothing);
      await tester.tap(find.text('键盘前台会话').first);
      expect(opened.single.title, '键盘前台会话');
    }, variant: const TargetPlatformVariant({TargetPlatform.android}));

    testWidgets('未传 providers 时显示空态且不出现假演示语料', (tester) async {
      await pump(tester, const SearchPage());
      expect(find.textContaining('material_ui'), findsNothing);
      expect(find.text('搜索本机内容与设置'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('传入 providers 与 runtime 时检索真实会话', (tester) async {
      runtime.createSession('真实检索目标会话', agentId: 'ox');
      await pump(
        tester,
        SearchPage(providers: providers, runtime: runtime),
      );
      // 输入查询词。
      final field = find.byType(TextField).first;
      await tester.enterText(field, '检索目标');
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.textContaining('真实检索目标会话'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('真实检索无命中时不显示演示结果', (tester) async {
      await pump(
        tester,
        SearchPage(providers: providers, runtime: runtime),
      );
      final field = find.byType(TextField).first;
      await tester.enterText(field, '完全不存在的词');
      await tester.pump(const Duration(milliseconds: 200));

      // 演示语料不应出现。
      expect(find.textContaining('OxGlassSurface 真实接口参数'), findsNothing);
    });

    testWidgets('窄屏与 2 倍字号不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pump(
        tester,
        SearchPage(providers: providers, runtime: runtime),
      );
      final scopeRow = find.byType(OxChoiceChipGroup<SearchScope>);
      final first = find.descendant(of: scopeRow, matching: find.text('全部'));
      final last = find.descendant(of: scopeRow, matching: find.text('设置'));
      expect(tester.getCenter(last).dy, tester.getCenter(first).dy);
      final filters = find.descendant(
        of: scopeRow, matching: find.byType(SingleChildScrollView),
      );
      await tester.drag(filters, const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(last.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('搜索与生活存储共存', () {
    test('生活存储不影响搜索服务', () {
      final life = OxLifeStore();
      life.upsert(
        const OxLifeEntry(
          id: 't1',
          module: OxLifeModule.todos,
          title: '待办',
        ),
      );
      final memory = OxMemoryStore();
      addTearDown(memory.dispose);
      final service = OxSearchService(
        sessions: () => const [],
        messagesOf: (_) => const [],
        memoryStore: memory,
        toolRegistry: OxToolRegistry(),
        agentId: () => 'a1',
      );
      expect(service.search('待办', OxSearchScope.all), isEmpty);
    });
  });
}
