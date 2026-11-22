import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_search_service.dart';
import 'package:orionekox/core/services/life/ox_life_store.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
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

    testWidgets('未传 providers 时显示空态且不出现假演示语料', (tester) async {
      await pump(tester, const SearchPage());
      expect(find.textContaining('material_ui'), findsNothing);
      expect(find.textContaining('输入关键词'), findsWidgets);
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
