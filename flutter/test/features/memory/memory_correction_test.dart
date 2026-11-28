import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/memory/memory_source_page.dart';
import 'package:orionekox/features/memory/memory_workbench_page.dart';

import 'memory_editor_finders.dart';

void main() {
  late OxAppProviders app;
  late OxMemoryStore store;

  setUp(() {
    app = OxAppProviders();
    store = app.memoryStore;
  });
  tearDown(() => app.dispose());

  Future<void> tap(WidgetTester tester, String text) async {
    final target = find.text(text);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('大字记忆编辑器保留空草稿，明确保存或删除后才回到列表', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 720);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    const record = OxMemoryRecord(
      id: 'office',
      agentId: 'ox',
      layer: OxMemoryLayer.l2,
      content: '请到西馆还书。',
    );
    store.upsert(record);
    await tester.pumpWidget(
      MaterialApp(home: MemoryWorkbenchPage(providers: app)),
    );
    await tester.pumpAndSettle();
    await tap(tester, record.content);
    await tester.enterText(memoryEditorBody, '    ');
    await tap(tester, '保存');
    expect(find.text('编辑记忆'), findsOneWidget);
    expect(find.text('请输入记忆内容。'), findsOneWidget);
    expect(store.recordsOf('ox').single.content, record.content);
    await tester.enterText(memoryEditorBody, '现在去东馆还书。');
    await tester.pumpAndSettle();
    expect(find.text('请输入记忆内容。'), findsNothing);
    await tap(tester, '保存');
    expect(find.text('编辑记忆'), findsNothing);
    expect(store.recordsOf('ox').single.history.single.content, record.content);
    await tap(tester, '现在去东馆还书。');
    await tap(tester, '删除');
    await tap(tester, '确认删除');
    expect(find.text('当前分类暂无记忆条目'), findsOneWidget);
    expect(store.recordsOf('ox'), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('编辑页可暂停召回，库内搜索能找到并从来源页恢复', (tester) async {
    const record = OxMemoryRecord(
      id: 'shelf',
      agentId: 'ox',
      layer: OxMemoryLayer.l2,
      content: '北廊标签保存在第三册。',
      sourceSession: '样本目录',
    );
    store.upsert(record);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => MemoryWorkbenchPage(
            providers: app,
            onOpenSource: (opened) => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => MemorySourcePage(
                  providers: app,
                  agentId: opened.agentId,
                  memoryId: opened.id,
                  layer: opened.layer.key,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, record.content);
    await tap(tester, '暂停召回');
    expect(store.recordsOf('ox').single.recallPaused, isTrue);
    await tap(tester, '保存');
    final search = find.byType(EditableText).first;
    await tester.ensureVisible(search);
    await tester.enterText(search, '北廊标签');
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pumpAndSettle();
    expect(find.textContaining('已暂停召回'), findsOneWidget);
    final source = find.byTooltip('查看来源');
    await tester.ensureVisible(source);
    await tester.tap(source);
    await tester.pumpAndSettle();
    expect(find.text('记忆来源追溯'), findsOneWidget);
    expect(find.text('已暂停召回'), findsOneWidget);
    expect(find.textContaining('样本目录'), findsOneWidget);
    await tap(tester, '恢复召回');
    expect(find.text('暂停召回'), findsOneWidget);
    expect(store.recordsOf('ox').single.toJson(), record.toJson());
    expect(tester.takeException(), isNull);
  });

  testWidgets('来源已删除的旧版记忆保留正文和编辑入口', (tester) async {
    final record = OxMemoryRecord(
      id: 'archive',
      agentId: 'ox',
      layer: OxMemoryLayer.l2,
      content: '北廊的旧记录。',
      javaSource: OxJavaMemorySource('legacy', 'memory.md', {
        'id': 'archive',
        'source_deleted': true,
      }),
    );
    store.upsert(record);
    await tester.pumpWidget(
      MaterialApp(home: MemoryWorkbenchPage(providers: app)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('来源已删除'), findsOneWidget);
    await tap(tester, record.content);
    expect(find.text('来源已删除'), findsOneWidget);
    expect(find.text('恢复召回'), findsNothing);
    expect(find.text('暂停召回'), findsNothing);
    await tester.enterText(memoryEditorBody, '北廊的校订记录。');
    await tap(tester, '保存');
    expect(find.text('北廊的校订记录。'), findsOneWidget);
    expect(store.recordsOf('ox').single.sourceDeleted, isTrue);
  });

  testWidgets('L0 在记忆库纠正后，来源显示聊天原话，定位仍指向原消息', (tester) async {
    final chat = OxChatRuntimeController(
      appProviders: app,
      seedInitialDemo: false,
    );
    addTearDown(chat.dispose);
    chat.createSession('预约', agentId: 'ox');
    final session = chat.activeSessionId;
    const original = '原聊天约在星期五。';
    const corrected = '轮次记忆纠正为星期六。';
    const current = '按最新日历，约在星期日。';
    chat.messages.add(
      OxChatMessage(id: 'meeting', isUser: true, text: original),
    );
    final source = store.appendL0(
      agentId: 'ox',
      sourceSession: session,
      turnId: 'meeting',
      content: original,
    );
    store.upsert(source.copyWith(content: corrected), replacing: source);
    final derived = source.copyWith(
      id: 'note',
      layer: OxMemoryLayer.l2,
      content: current,
    );
    store.upsert(derived);
    (String, String, String)? opened;
    Future<void> show(OxMemoryRecord record) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MemorySourcePage(
            providers: app,
            runtime: chat,
            memoryId: record.id,
            layer: record.layer.key,
            onOpenMessage: (a, s, m) => opened = (a, s, m),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(derived);
    expect(find.text(current), findsOneWidget);
    expect(find.text(original), findsOneWidget);
    expect(find.text(corrected), findsNothing);
    await tap(tester, '定位来源消息');
    expect(opened, ('ox', session, 'meeting'));
    await show(source);
    expect(find.text(corrected), findsOneWidget);
    expect(find.text(original), findsOneWidget);
    chat.messages.clear();
    await show(derived);
    expect(find.text('来源记忆摘录'), findsOneWidget);
    expect(find.text(corrected), findsOneWidget);
    expect(find.text(original), findsNothing);
    expect(find.text('定位来源消息'), findsNothing);
  });

  test('撤销整理只移除原 L2，其他层级的同标识记录继续保留', () async {
    for (var i = 0; i < 3; i++) {
      store.appendL0(
        agentId: 'ox',
        sourceSession: 'agenda',
        turnId: 'turn-$i',
        content: '预约展厅。',
      );
    }
    final scanning = store.startDreaming('ox', store.dreamingReview('ox'));
    await store.scanDreaming('ox', scanning, active: () => true);
    final reviewed = store.dreamingReview('ox');
    final digest = reviewed.pending.single.digest;
    store.decideDreaming('ox', reviewed, digest, accept: true);
    final confirmed = store.recordsOf('ox').singleWhere((r) => r.isLongTerm);
    final standing = confirmed.copyWith(
      layer: OxMemoryLayer.l3,
      content: '另存的常驻规则。',
    );
    store.upsert(standing);
    store.undoDreaming('ox', store.dreamingReview('ox'), digest);
    expect(
      store.recordsOf('ox').where((r) => r.id == confirmed.id).single.content,
      standing.content,
    );
  });

  testWidgets('普通记忆库修改、删除已确认的记忆后，整理保留出处并收起失效的撤销', (tester) async {
    const original = '会议安排在西馆。';
    const corrected = '会议改在东馆。';
    for (var i = 0; i < 3; i++) {
      store.appendL0(
        agentId: 'ox',
        sourceSession: 'agenda',
        turnId: 'turn-$i',
        content: original,
      );
    }
    await tester.runAsync(() async {
      final scanning = store.startDreaming('ox', store.dreamingReview('ox'));
      await store.scanDreaming('ox', scanning, active: () => true);
      final found = store.dreamingReview('ox');
      store.decideDreaming(
        'ox',
        found,
        found.pending.single.digest,
        accept: true,
      );
    });
    await tester.pumpWidget(
      MaterialApp(home: MemoryWorkbenchPage(providers: app)),
    );
    await tester.pumpAndSettle();
    await tap(tester, '整理');
    expect(find.text('撤销此次保存'), findsOneWidget);
    await tap(tester, '记忆库');
    await tap(tester, 'L2 (1)');
    await tap(tester, original);
    await tester.enterText(memoryEditorBody, corrected);
    await tap(tester, '保存');
    await tap(tester, '整理');
    expect(find.text(corrected), findsOneWidget);
    expect(find.text('撤销此次保存'), findsNothing);
    await tap(tester, '查看 3 个来源');
    expect(find.text('来源 2 · L0'), findsOneWidget);
    await tap(tester, '记忆库');
    await tap(tester, corrected);
    await tap(tester, '删除');
    await tap(tester, '确认删除');
    await tap(tester, '整理');
    expect(find.text('原记忆已移动或删除'), findsOneWidget);
    expect(find.text('撤销此次保存'), findsNothing);
    expect(store.dreamingReview('ox').confirmed.single.sources, hasLength(3));
    expect(tester.takeException(), isNull);
  });
}
