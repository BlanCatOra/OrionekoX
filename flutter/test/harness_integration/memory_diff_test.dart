import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ox_chat/ox_chat.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/memory/memory_diff_page.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('memdiff_');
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

  OxMemoryRecord makeRecord({
    required String id,
    String content = '内容',
    String updatedAt = '2026-11-16T10:00:00',
  }) {
    return OxMemoryRecord(
      id: id,
      layer: OxMemoryLayer.l2,
      content: content,
      agentId: providers.currentAgentId,
      updatedAt: updatedAt,
    );
  }

  testWidgets('无记忆时说明无法对比', (tester) async {
    await pump(tester, MemoryDiffPage(providers: providers));
    expect(find.textContaining('无法对比版本'), findsOneWidget);
    // 演示的 v1/v2 差异不能出现。
    expect(find.textContaining('OxGlassSurface'), findsNothing);
  });

  testWidgets('显示真实记忆内容与时间', (tester) async {
    providers.memoryStore.upsert(
      makeRecord(id: 'm1', content: '真实记忆内容', updatedAt: '2026-11-16T15:20:00'),
    );
    await pump(tester, MemoryDiffPage(providers: providers, memoryId: 'm1'));
    expect(find.text('真实记忆内容'), findsOneWidget);
    expect(find.textContaining('2026-11-16T15:20:00'), findsOneWidget);
  });

  testWidgets('编辑后可查看旧正文并恢复，再次恢复能找回被替换的正文', (tester) async {
    providers.memoryStore.upsert(makeRecord(id: 'm1', content: '第一稿'));
    providers.memoryStore.upsert(makeRecord(id: 'm1', content: '修订稿'));
    await pump(tester, MemoryDiffPage(providers: providers, memoryId: 'm1'));
    expect(find.text('历史版本'), findsOneWidget);
    expect(find.text('修订稿'), findsOneWidget);
    expect(find.text('第一稿'), findsOneWidget);
    for (final expected in ['第一稿', '修订稿']) {
      await tester.ensureVisible(find.text('恢复此版本'));
      await tester.tap(find.text('恢复此版本'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('恢复'));
      await tester.pumpAndSettle();
      expect(
        providers.memoryStore
            .recordsOf(providers.currentAgentId)
            .single
            .content,
        expected,
      );
    }
    expect(
      providers.memoryStore.recordsOf(providers.currentAgentId).single.version,
      4,
    );
  });

  testWidgets('对比选定历史版与当前记忆，切换版本会更新差异并保留原文', (tester) async {
    final original = makeRecord(id: 'note', content: '站点\n红桥\n东站\n');
    providers.memoryStore.upsert(original);
    providers.memoryStore.upsert(original.copyWith(content: '站点\n白桥\n东站\n'));
    providers.memoryStore.upsert(original.copyWith(content: '站点\n白桥\n西站\n'));
    await pump(tester, MemoryDiffPage(providers: providers, memoryId: original.id));
    Future<void> press(Finder target) async {
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }
    await press(find.text('查看差异'));
    OxCodeDiffView view() => tester.widget<OxCodeDiffView>(find.byType(OxCodeDiffView));
    expect(view().removedCount, 1);
    expect(view().lines.where((l) => l.kind == OxDiffLineKind.removed).single.text, '东站');
    await press(find.byType(DropdownButton<int>));
    await press(find.textContaining('第 1 版 ·').last);
    expect(view().removedCount, 2);
    expect(view().addedCount, 2);
    await press(find.text('查看原文'));
    expect(find.byType(OxCodeDiffView), findsNothing);
    expect(find.text(original.content), findsOneWidget);
    expect(providers.memoryStore.recordsOf(original.agentId).single.version, 3);
  });

  testWidgets('历史版本阅读原消息，重新绑定来源会话后收起正文', (tester) async {
    const agent = OxAgentSummary(id: 'catalog', name: '目录员');
    const other = OxAgentSummary(id: 'gallery', name: '展厅管理员');
    providers.upsertAgent(agent);
    providers.upsertAgent(other);
    final runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    addTearDown(runtime.dispose);
    const turn = 'collection-index';
    const originalBody = '请核对第一册目录签章。';
    const newBody = '请核对第二册目录签章。';
    runtime.createSession('第一册目录', agentId: agent.id);
    final oldSession = runtime.activeSessionId;
    runtime.messages.add(
      OxChatMessage(id: turn, isUser: true, text: originalBody),
    );
    runtime.createSession('第二册目录', agentId: agent.id);
    final newSession = runtime.activeSessionId;
    runtime.messages.add(OxChatMessage(id: turn, isUser: true, text: newBody));
    final note = makeRecord(
      id: 'stamps',
      content: '第一册签章待复核。',
    ).copyWith(sourceSession: oldSession, sourceTurnId: turn);
    final store = providers.memoryStore;
    store.upsert(note);
    store.saveNote(
      note.copyWith(content: '第二册签章待复核。', sourceSession: newSession),
      replacing: note,
    );
    await pump(
      tester,
      MemoryDiffPage(providers: providers, runtime: runtime, memoryId: note.id),
    );
    final action = find.text('阅读来源消息');
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
    final reader = find.byType(OxExcerptReader);
    expect(
      find.descendant(of: reader, matching: find.text(originalBody)),
      findsOneWidget,
    );
    expect(find.text(newBody), findsNothing);
    expect(runtime.activeSessionId, newSession);

    runtime.switchSession(oldSession);
    runtime.updateActiveSessionBinding(agentId: other.id);
    runtime.switchSession(newSession);
    await tester.pumpAndSettle();
    expect(reader, findsNothing);
    expect(find.text('这条来源当前不可用。'), findsWidgets);
    expect(find.text(originalBody), findsNothing);
    expect(find.text(newBody), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('恢复确认期间被另一编辑器更新，保留新正文并提示重开', (tester) async {
    final initial = makeRecord(id: 'shared', content: '最初版本');
    providers.memoryStore.upsert(initial);
    providers.memoryStore.upsert(initial.copyWith(content: '确认前的正文'));
    await pump(
      tester,
      MemoryDiffPage(providers: providers, memoryId: 'shared'),
    );
    await tester.ensureVisible(find.text('恢复此版本'));
    await tester.tap(find.text('恢复此版本'));
    await tester.pumpAndSettle();
    final other = OxMemoryStore.withStateFile(
      providers.persistence!.filePath,
      () => {},
    );
    addTearDown(other.dispose);
    other.upsert(initial.copyWith(content: '另一个窗口写入'));
    await tester.tap(find.text('恢复'));
    await tester.pumpAndSettle();
    expect(find.textContaining('原记忆已更改或删除'), findsOneWidget);
    expect(find.text('另一个窗口写入'), findsOneWidget);
    final committed = providers.memoryStore
        .recordsOf(providers.currentAgentId)
        .single;
    expect(committed.content, '另一个窗口写入');
    expect(committed.version, 3);
  });

  testWidgets('确认恢复时 Agent 已归档，保留当前正文', (tester) async {
    const owner = OxAgentSummary(id: 'shelves', name: '书库');
    providers.upsertAgent(owner);
    providers.setAgent(owner.id);
    final note = makeRecord(id: 'shelf', content: '以前的书柜');
    providers.memoryStore.upsert(note);
    providers.memoryStore.upsert(note.copyWith(content: '当前的书柜'));
    await pump(tester, MemoryDiffPage(providers: providers, memoryId: note.id));
    await tester.ensureVisible(find.text('恢复此版本'));
    await tester.tap(find.text('恢复此版本'));
    await tester.pumpAndSettle();
    providers.upsertAgent(owner.copyWith(archived: true));
    await tester.tap(find.text('恢复'));
    await tester.pumpAndSettle();
    expect(providers.memoryStore.recordsOf(owner.id).single.content, '当前的书柜');
  });

  testWidgets('时间未知时如实标注', (tester) async {
    providers.memoryStore.upsert(makeRecord(id: 'm1', updatedAt: ''));
    await pump(tester, MemoryDiffPage(providers: providers, memoryId: 'm1'));
    expect(find.textContaining('时间未知'), findsOneWidget);
  });

  testWidgets('缺少记忆数据时显示不可用状态', (tester) async {
    await pump(tester, const MemoryDiffPage());
    expect(find.text('记忆版本当前不可用。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
