import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_core_memory.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/memory/memory_workbench_page.dart';
import 'package:orionekox/features/memory/recall_test_page.dart';

import '../features/memory/pump_memory_recall.dart';
import '../features/memory/memory_editor_finders.dart';

void main() {
  group('记忆存储', () {
    test('常驻记忆保留原层级，发送预算只选择完整条目', () {
      final folder = Directory.systemTemp.createTempSync('core-notes-');
      addTearDown(() => folder.deleteSync(recursive: true));
      final path = '${folder.path}/state.json';
      final store = OxMemoryStore.withStateFile(path, () => {});
      addTearDown(store.dispose);
      final early = OxMemoryRecord(
        id: 'weak',
        agentId: 'a',
        layer: OxMemoryLayer.l3,
        content: '旧玄武岩登记',
        section: OxMemorySection.current,
        updatedAt: '2025-01-02',
        javaSource: OxJavaMemorySource('a', 'memory.md', {
          'id': 'weak', 'confidence': 0.35,
        }),
      );
      store.upsert(early);
      store.saveNote(early.copyWith(content: '玄武岩样本位于北柜'), replacing: early);
      for (var i = 1; i < 20; i++) {
        store.saveNote(OxMemoryRecord(
          id: 'stable-$i',
          agentId: 'a',
          layer: OxMemoryLayer.l3,
          content: '保留档案 $i',
          updatedAt: '2025-01-01',
        ));
      }
      const note = OxMemoryRecord(
        id: 'direction',
        agentId: 'a',
        layer: OxMemoryLayer.l2,
        content: '用北门进入档案室',
        section: OxMemorySection.aboutUser,
      );
      store.saveNote(note, createOnly: true);
      final moved = store.saveNote(
        note.copyWith(layer: OxMemoryLayer.l3),
        replacing: note,
      );
      expect(moved.saved.layer, OxMemoryLayer.l3);
      expect(moved.movedToLongTerm, isEmpty);
      final weak = store.recordsForLink('a', id: 'weak', layer: 'L3').single;
      expect(weak.version, 2);
      expect(weak.history.single.content, early.content);
      expect(weak.effectiveSection, OxMemorySection.current);
      expect(store.search('a', '玄武岩').single.layer, 'L3');
      final large = store.saveNote(note.copyWith(
        id: 'large', layer: OxMemoryLayer.l3, content: '大' * 2100,
      ));
      expect(large.saved.layer, OxMemoryLayer.l3);
      expect(large.movedToLongTerm, isEmpty);
      final restored = OxMemoryStore.withStateFile(path, () => {});
      addTearDown(restored.dispose);
      final rows = restored.recordsOf('a');
      expect(rows.where((row) => row.layer == OxMemoryLayer.l3), hasLength(22));
      expect(OxCoreMemory.select('a', rows, sourceAvailable: (_) => true).records, hasLength(22));
      final limited = OxCoreMemory.select('a', rows, tokenBudget: 12, sourceAvailable: (_) => true);
      expect(limited.tokens, lessThanOrEqualTo(12));
      expect(limited.records, everyElement(isIn(rows)));
      expect(rows.singleWhere((row) => row.id == 'direction').section, OxMemorySection.aboutUser);
      expect(rows.singleWhere((row) => row.id == 'weak').sourceSession, early.sourceSession);
      expect(rows.singleWhere((row) => row.id == 'large').content, '大' * 2100);
    });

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
      expect(hitsA1.single.snippet, contains('内容甲'));
      expect(store.search('a1', '内容乙'), isEmpty);
      expect(store.search('a2', '共同关键词').single.snippet, contains('内容乙'));
    });

    test('召回限额与相关度只使用当前 Agent 的索引', () {
      final store = OxMemoryStore();
      addTearDown(store.dispose);
      store.upsert(
        const OxMemoryRecord(
          id: 'one',
          layer: OxMemoryLayer.l1,
          content: 'beacon near the river',
          agentId: 'a1',
        ),
      );
      final initial = store.search('a1', 'beacon').single;

      for (var i = 0; i < 3; i++) {
        store.upsert(
          OxMemoryRecord(
            id: 'other_$i',
            layer: OxMemoryLayer.l1,
            content: 'beacon beacon beacon',
            agentId: 'a2',
          ),
        );
      }

      final hit = store.search('a1', 'beacon', limit: 1).single;
      expect(hit.id, initial.id);
      expect(hit.rank, initial.rank);
    });

    test('追加原文、删除与重建只更新指定 Agent 的索引', () {
      final store = OxMemoryStore();
      addTearDown(store.dispose);
      const otherAgent = "a2/乙' quote";
      store.upsert(
        const OxMemoryRecord(
          id: 'other',
          layer: OxMemoryLayer.l2,
          content: 'private orchard',
          agentId: otherAgent,
        ),
      );
      store.rebuildFromMarkdown('a1', '## mine\n- L1: morning trail\n');
      expect(store.search(otherAgent, 'orchard').single.id, 'other');

      store.appendL0(
        agentId: 'a1',
        turnId: 't1',
        content: 'first line\nsecond line of the trail',
      );
      expect(store.search('a1', 'second').single.id, 'l0_t1');
      expect(store.search(otherAgent, 'orchard').single.id, 'other');

      store.remove('a1', 'mine', OxMemoryLayer.l1);
      expect(store.search('a1', 'morning'), isEmpty);
      expect(store.search(otherAgent, 'orchard').single.id, 'other');
    });

    test('恢复重建每个 Agent 的完整正文并清除已移除的索引', () {
      final store = OxMemoryStore();
      addTearDown(store.dispose);
      store.upsert(
        const OxMemoryRecord(
          id: 'old',
          layer: OxMemoryLayer.l1,
          content: 'legacy entry',
          agentId: 'removed',
        ),
      );
      store.restore({
        'agents': {
          'a1': [
            {'id': 'shared', 'layer': 'L2', 'content': 'first line\norchard'},
          ],
          'a2': [
            {
              'id': 'shared',
              'layer': 'L2',
              'agentId': 'a1',
              'content': 'first line\nmountain',
            },
          ],
        },
      });
      expect(store.search('a1', 'orchard').single.id, 'shared');
      expect(store.search('a2', 'mountain').single.id, 'shared');
      expect(store.search('a1', 'mountain'), isEmpty);
      expect(store.search('removed', 'legacy'), isEmpty);
      expect(store.recordsOf('a1').single.agentId, 'a1');
      expect(store.recordsOf('a2').single.agentId, 'a2');

      store.restore(const {});
      expect(store.search('a2', 'mountain'), isEmpty);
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

    test('记忆更新或删除后提交旧编辑稿会保留最新状态', () {
      final store = OxMemoryStore();
      addTearDown(store.dispose);
      const original = OxMemoryRecord(
        id: 'note',
        agentId: 'a1',
        layer: OxMemoryLayer.l1,
        content: 'orchard',
      );
      final draft = original.copyWith(
        layer: OxMemoryLayer.l3,
        content: 'ridge',
      );
      store.upsert(original);
      store.upsert(original.copyWith(content: 'harbor'));
      expect(
        () => store.upsert(draft, replacing: original),
        throwsA(isA<OxMemoryStorageException>()),
      );
      expect(store.recordsOf('a1').single.content, 'harbor');
      store.remove('a1', original.id, original.layer);
      expect(
        () => store.upsert(draft, replacing: original),
        throwsA(isA<OxMemoryStorageException>()),
      );
      expect(store.recordsOf('a1'), isEmpty);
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

    test('存在重复 L0 来源时不会把旁边的记忆算入删除范围', () {
      final store = OxMemoryStore();
      addTearDown(store.dispose);
      final first = store.appendL0(
        agentId: 'a',
        sourceSession: 's_room',
        turnId: 'turn',
        content: 'First source',
      );
      final duplicate = first.copyWith(
        id: 'duplicate',
        content: 'Imported source',
      );
      final note = first.copyWith(
        id: 'note',
        layer: OxMemoryLayer.l2,
        content: 'Independent recall',
      );
      store.upsert(duplicate);
      store.upsert(note);
      final reviewed = store.previewDeletion(first);
      expect(reviewed.related, isEmpty);
      store.deleteReviewed(reviewed, includeRelated: true);
      expect(store.recordsOf('a').map((r) => r.id), ['duplicate', 'note']);
      expect(store.search('a', 'Independent').single.id, note.id);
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

    test('Markdown 往返保留正文中的标题、字段和首尾换行', () {
      final store = OxMemoryStore();
      final restored = OxMemoryStore();
      addTearDown(store.dispose);
      addTearDown(restored.dispose);
      const record = OxMemoryRecord(
        id: 'note with spaces',
        layer: OxMemoryLayer.l2,
        content:
            '\n  开头\n\n## 正文标题\n- Source: 原文\n'
            '- Layer: L3\n- L2: 正文中的字段\nfinal marker  \n',
        sourceSession: ' "会话 A"\n第二行',
        sourceTurnId: 'round 1',
        updatedAt: '2026-11-27 10:00',
        agentId: 'a1',
      );
      store.upsert(record);

      final exported = store.exportMarkdown('a1');
      expect(restored.rebuildFromMarkdown('a1', exported), 1);
      expect(restored.recordsOf('a1').single.toJson(), record.toJson());
      expect(restored.exportMarkdown('a1'), exported);
      expect(restored.search('a1', 'final marker').single.id, record.id);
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

    for (final standalone in [false, true]) {
      testWidgets('切换 Agent 后清除旧召回（独立页面 $standalone）', (tester) async {
        providers.setAgent('a1');
        providers.memoryStore.upsert(
          const OxMemoryRecord(
            id: 'shared',
            layer: OxMemoryLayer.l2,
            content: 'beacon orchard',
            agentId: 'a1',
          ),
        );
        providers.memoryStore.upsert(
          const OxMemoryRecord(
            id: 'shared',
            layer: OxMemoryLayer.l2,
            content: 'beacon mountain',
            agentId: 'a2',
          ),
        );
        await pump(
          tester,
          standalone
              ? RecallTestPage(providers: providers)
              : MemoryWorkbenchPage(providers: providers),
        );
        if (!standalone) {
          await tester.tap(find.text('召回测试'));
          await tester.pumpAndSettle();
        }

        Future<void> recall() async {
          await tester.enterText(find.byType(TextField).first, 'beacon');
          await tester.pump();
          await pumpMemoryRecall(tester);
        }

        await recall();
        expect(find.textContaining('orchard'), findsOneWidget);
        providers.setAgent('a2');
        await tester.pumpAndSettle();
        expect(find.textContaining('orchard'), findsNothing);
        await recall();
        expect(find.textContaining('mountain'), findsOneWidget);
        expect(find.textContaining('orchard'), findsNothing);
      });
    }

    testWidgets('编辑打开时所属 Agent 的记录并保留原文标识', (tester) async {
      providers.setAgent('a1');
      providers.memoryStore.upsert(
        const OxMemoryRecord(
          id: 'shared',
          layer: OxMemoryLayer.l2,
          content: 'original orchard',
          sourceSession: 'session-a',
          sourceTurnId: 'turn-a',
          agentId: 'a1',
        ),
      );
      providers.memoryStore.upsert(
        const OxMemoryRecord(
          id: 'shared',
          layer: OxMemoryLayer.l2,
          content: 'original mountain',
          agentId: 'a2',
        ),
      );
      await pump(tester, MemoryWorkbenchPage(providers: providers));
      await tester.tap(find.text('original orchard'));
      await tester.pumpAndSettle();
      providers.setAgent('a2');
      await tester.pumpAndSettle();
      await tester.enterText(memoryEditorBody, 'updated orchard');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      final updated = providers.memoryStore.recordsOf('a1').single;
      expect(updated.content, 'updated orchard');
      expect(updated.sourceTurnId, 'turn-a');
      expect(
        providers.memoryStore.recordsOf('a2').single.content,
        'original mountain',
      );
    });

    testWidgets('改层遇到同 ID 记录时保留两条原文和编辑稿', (tester) async {
      final store = providers.memoryStore;
      final original = OxMemoryRecord(
        id: 'trail',
        agentId: providers.currentAgentId,
        layer: OxMemoryLayer.l2,
        content: 'orchard path',
      );
      store.upsert(original);
      await pump(tester, MemoryWorkbenchPage(providers: providers));
      await tester.tap(find.text(original.content));
      await tester.pumpAndSettle();
      await tester.tap(find.text('L3'));
      await tester.enterText(memoryEditorBody, 'ridge path');

      final other = OxMemoryStore.withStateFile(
        '${dir.path}/state.json',
        () => {},
      );
      addTearDown(other.dispose);
      other.upsert(
        original.copyWith(layer: OxMemoryLayer.l3, content: 'harbor path'),
      );
      final markdown = File(store.markdownPath!);
      final saved = markdown.readAsStringSync();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.text('编辑记忆'), findsOneWidget);
      expect(find.text('ridge path'), findsOneWidget);
      expect(find.textContaining('同一标识'), findsOneWidget);
      expect(markdown.readAsStringSync(), saved);
      expect(store.search(original.agentId, 'orchard').single.layer, 'L2');
      expect(store.search(original.agentId, 'harbor').single.layer, 'L3');

      await tester.tap(find.text('L2'));
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(other.search(original.agentId, 'ridge').single.layer, 'L2');
      expect(other.search(original.agentId, 'orchard'), isEmpty);
      expect(other.search(original.agentId, 'harbor').single.layer, 'L3');
    });

    testWidgets('改层写入失败后保留原文和编辑稿，恢复存储后可重试', (tester) async {
      final original = OxMemoryRecord(
        id: 'trail',
        agentId: providers.currentAgentId,
        layer: OxMemoryLayer.l2,
        content: 'orchard path',
      );
      final state = File('${dir.path}/state.json');
      state.writeAsStringSync(
        jsonEncode({
          'memoryStore': {
            'agents': {
              original.agentId: [original.toJson()],
            },
          },
        }),
      );
      final blocker = File('${state.path}.memory')
        ..writeAsStringSync('occupied');
      providers.restoreFromDisk();
      final store = providers.memoryStore;
      await pump(tester, MemoryWorkbenchPage(providers: providers));
      await tester.tap(find.text(original.content));
      await tester.pumpAndSettle();
      await tester.tap(find.text('L3'));
      await tester.enterText(memoryEditorBody, 'ridge path');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.text('编辑记忆'), findsOneWidget);
      expect(find.text('ridge path'), findsOneWidget);
      expect(
        store.recordsOf(original.agentId).single.toJson(),
        original.toJson(),
      );
      expect(store.search(original.agentId, 'ridge'), isEmpty);

      blocker.deleteSync();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.text('编辑记忆'), findsNothing);
      expect(store.search(original.agentId, 'orchard'), isEmpty);
      expect(store.search(original.agentId, 'ridge').single.layer, 'L3');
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

    test('内置记忆检索在重启后只返回当前 Agent 的正文', () async {
      final path = '${dir.path}/state.json';
      final first = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      );
      first.memoryStore.upsert(
        const OxMemoryRecord(
          id: 'shared',
          layer: OxMemoryLayer.l1,
          content: 'agent one\nbeacon orchard',
          agentId: 'a1',
        ),
      );
      first.memoryStore.upsert(
        const OxMemoryRecord(
          id: 'shared',
          layer: OxMemoryLayer.l1,
          content: 'agent two\nbeacon mountain',
          agentId: 'a2',
        ),
      );
      first.persistNow();
      first.dispose();

      final second = OxAppProviders(
        persistence: OxPersistenceService(filePath: path),
      )..restoreFromDisk();
      addTearDown(second.dispose);
      second.ensureBuiltinTools();
      second.setAgent('a1');
      final result = await second.toolExecutor.execute(
        callId: 'recall-1',
        toolName: 'memory_search',
        arguments: const {'query': 'beacon', 'limit': 1},
      );
      expect(result.ok, isTrue, reason: result.error);
      final hits = jsonDecode(result.output) as List;
      expect(hits.single['snippet'], contains('orchard'));
      expect(result.output, isNot(contains('mountain')));
    });
  });
}
