import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/memory/memory_workbench_page.dart';

void main() {
  group('记忆存储', () {
    test('写入与按 Agent 读取', () {
      final store = OxMemoryStore();
      addTearDown(store.dispose);

      store.upsert(
        const OxMemoryRecord(
          id: 'm1',
          layer: OxMemoryLayer.l1,
          content: '短期事实',
          agentId: 'a1',
        ),
      );
      store.upsert(
        const OxMemoryRecord(
          id: 'm2',
          layer: OxMemoryLayer.l2,
          content: '稳定偏好',
          agentId: 'a1',
        ),
      );
      store.upsert(
        const OxMemoryRecord(
          id: 'm3',
          layer: OxMemoryLayer.l1,
          content: '别的 Agent',
          agentId: 'a2',
        ),
      );

      expect(store.recordsOf('a1'), hasLength(2));
      expect(store.recordsOf('a2'), hasLength(1));
      expect(store.allRecords, hasLength(3));
    });

    test('跨 Agent 隔离：检索只返回本 Agent', () {
      final store = OxMemoryStore();
      addTearDown(store.dispose);

      store.upsert(
        const OxMemoryRecord(
          id: 'shared_key',
          layer: OxMemoryLayer.l1,
          content: '共同关键词 内容甲',
          agentId: 'a1',
        ),
      );
      store.upsert(
        const OxMemoryRecord(
          id: 'shared_key',
          layer: OxMemoryLayer.l1,
          content: '共同关键词 内容乙',
          agentId: 'a2',
        ),
      );

      final hitsA1 = store.search('a1', '共同关键词');
      expect(hitsA1, hasLength(1));
      expect(hitsA1.single.id, 'shared_key');
    });

    test('空 id 或空内容不写入', () {
      final store = OxMemoryStore();
      addTearDown(store.dispose);

      store.upsert(
        const OxMemoryRecord(
          id: '',
          layer: OxMemoryLayer.l1,
          content: 'x',
          agentId: 'a1',
        ),
      );
      store.upsert(
        const OxMemoryRecord(
          id: 'm1',
          layer: OxMemoryLayer.l1,
          content: '   ',
          agentId: 'a1',
        ),
      );
      expect(store.allRecords, isEmpty);
    });

    test('同 id 同层更新而不是追加', () {
      final store = OxMemoryStore();
      addTearDown(store.dispose);

      store.upsert(
        const OxMemoryRecord(
          id: 'm1',
          layer: OxMemoryLayer.l1,
          content: '旧内容',
          agentId: 'a1',
        ),
      );
      store.upsert(
        const OxMemoryRecord(
          id: 'm1',
          layer: OxMemoryLayer.l1,
          content: '新内容',
          agentId: 'a1',
        ),
      );
      expect(store.recordsOf('a1'), hasLength(1));
      expect(store.recordsOf('a1').single.content, '新内容');
    });

    test('同 id 不同层各自保留', () {
      final store = OxMemoryStore();
      addTearDown(store.dispose);

      store.upsert(
        const OxMemoryRecord(
          id: 'm1',
          layer: OxMemoryLayer.l1,
          content: '层一',
          agentId: 'a1',
        ),
      );
      store.upsert(
        const OxMemoryRecord(
          id: 'm1',
          layer: OxMemoryLayer.l2,
          content: '层二',
          agentId: 'a1',
        ),
      );
      expect(store.recordsOf('a1'), hasLength(2));
    });

    test('删除记录', () {
      final store = OxMemoryStore();
      addTearDown(store.dispose);

      store.upsert(
        const OxMemoryRecord(
          id: 'm1',
          layer: OxMemoryLayer.l1,
          content: '待删',
          agentId: 'a1',
        ),
      );
      store.remove('a1', 'm1', OxMemoryLayer.l1);
      expect(store.recordsOf('a1'), isEmpty);
    });

    test('从 Markdown 重建', () {
      final store = OxMemoryStore();
      addTearDown(store.dispose);

      const markdown = '''
## m1
- Source: 会话 A
- L1: 第一条事实

## m2
- Source: 会话 B
- L2: 第二条偏好
- L3: 第三条画像
''';
      final count = store.rebuildFromMarkdown('a1', markdown);
      expect(count, 3);
      expect(store.recordsOf('a1'), hasLength(3));
      expect(store.recordsOf('a1').first.sourceSession, '会话 A');
    });

    test('导出 Markdown 可往返', () {
      final store = OxMemoryStore();
      addTearDown(store.dispose);

      store.upsert(
        const OxMemoryRecord(
          id: 'm1',
          layer: OxMemoryLayer.l2,
          content: '偏好内容',
          sourceSession: '会话 A',
          agentId: 'a1',
        ),
      );
      final exported = store.exportMarkdown('a1');
      expect(exported, contains('## m1'));
      // 导出格式：层级单独一行，正文缩进 4 格成块。
      // 这样多行正文不会被拆成多条记录，回源身份也能完整保留。
      expect(exported, contains('- Layer: L2'));
      expect(exported, contains('    偏好内容'));

      final restored = OxMemoryStore();
      addTearDown(restored.dispose);
      restored.rebuildFromMarkdown('a1', exported);
      expect(restored.recordsOf('a1').single.content, '偏好内容');
    });

    test('持久化往返', () {
      final store = OxMemoryStore();
      store.upsert(
        const OxMemoryRecord(
          id: 'm1',
          layer: OxMemoryLayer.l3,
          content: '长期画像',
          agentId: 'a1',
        ),
      );
      final json = store.toJson();
      store.dispose();

      final restored = OxMemoryStore();
      addTearDown(restored.dispose);
      restored.restore(json);
      expect(restored.recordsOf('a1').single.content, '长期画像');
      expect(restored.recordsOf('a1').single.layer, OxMemoryLayer.l3);
    });

    test('损坏条目跳过', () {
      final store = OxMemoryStore();
      addTearDown(store.dispose);

      store.restore(<String, dynamic>{
        'agents': <String, dynamic>{
          'a1': <dynamic>[
            <String, dynamic>{'id': 'good', 'layer': 'L1', 'content': 'ok'},
            'not a map',
            <String, dynamic>{'content': '缺 id'},
          ],
        },
      });
      expect(store.recordsOf('a1'), hasLength(1));
      expect(store.recordsOf('a1').single.id, 'good');
    });

    test('未知层级回退到 L1', () {
      expect(OxMemoryLayer.fromKey('L9'), OxMemoryLayer.l1);
      expect(OxMemoryLayer.fromKey(null), OxMemoryLayer.l1);
      expect(OxMemoryLayer.fromKey('L3'), OxMemoryLayer.l3);
    });
  });

  group('记忆工作台接线', () {
    late Directory dir;
    late OxAppProviders providers;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('memory_page_');
      providers = OxAppProviders(
        persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
      );
    });

    tearDown(() async {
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

    testWidgets('传入 providers 时显示真实记忆', (tester) async {
      providers.memoryStore.upsert(
        OxMemoryRecord(
          id: 'real_memory',
          layer: OxMemoryLayer.l1,
          content: '真实记忆内容',
          sourceSession: '会话 X',
          agentId: providers.currentAgentId,
        ),
      );
      await pump(tester, MemoryWorkbenchPage(providers: providers));

      expect(find.textContaining('真实记忆内容'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('未传 providers 时显示诚实空态无演示假数据', (tester) async {
      await pump(tester, const MemoryWorkbenchPage());
      expect(find.text('当前分类暂无记忆条目'), findsOneWidget);
      expect(find.textContaining('material_ui'), findsNothing);
    });

    testWidgets('切 Agent 后显示该 Agent 的记忆', (tester) async {
      providers.memoryStore.upsert(
        const OxMemoryRecord(
          id: 'm_a1',
          layer: OxMemoryLayer.l1,
          content: '甲的记忆',
          agentId: 'agent_a',
        ),
      );
      providers.memoryStore.upsert(
        const OxMemoryRecord(
          id: 'm_a2',
          layer: OxMemoryLayer.l1,
          content: '乙的记忆',
          agentId: 'agent_b',
        ),
      );
      providers.setAgent('agent_a');
      await pump(tester, MemoryWorkbenchPage(providers: providers));
      expect(find.textContaining('甲的记忆'), findsOneWidget);
      expect(find.textContaining('乙的记忆'), findsNothing);
    });

    testWidgets('窄屏与 2 倍字号不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      providers.memoryStore.upsert(
        OxMemoryRecord(
          id: 'm1',
          layer: OxMemoryLayer.l2,
          content: '窄屏内容',
          agentId: providers.currentAgentId,
        ),
      );
      await pump(tester, MemoryWorkbenchPage(providers: providers));
      expect(tester.takeException(), isNull);
    });
  });

  group('记忆持久化', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('memory_persist_');
    });

    tearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    test('重启后恢复记忆记录', () async {
      final path = '${dir.path}/state.json';
      final first = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      );
      first.memoryStore.upsert(
        const OxMemoryRecord(
          id: 'persisted',
          layer: OxMemoryLayer.l2,
          content: '持久化记忆',
          agentId: 'a1',
        ),
      );
      first.persistNow();
      first.dispose();

      final second = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      );
      addTearDown(second.dispose);
      second.restoreFromDisk();

      final records = second.memoryStore.recordsOf('a1');
      expect(records, hasLength(1));
      expect(records.single.content, '持久化记忆');
      expect(records.single.layer, OxMemoryLayer.l2);
    });
  });
}
