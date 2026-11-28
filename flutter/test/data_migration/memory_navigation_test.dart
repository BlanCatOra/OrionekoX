import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/main.dart';

void main() {
  const short = OxMemoryRecord(
    id: 'shelf',
    agentId: 'library',
    layer: OxMemoryLayer.l1,
    content: '书架编号',
  );
  const target = OxMemoryRecord(
    id: 'shelf',
    agentId: 'library',
    layer: OxMemoryLayer.l2,
    content: 'cedar 书架上的蓝色画册',
    sourceSession: 'reading',
    sourceTurnId: 'page',
  );
  const other = OxMemoryRecord(
    id: 'shelf',
    agentId: 'garden',
    layer: OxMemoryLayer.l2,
    content: 'cedar 幼苗',
    sourceSession: 'planting',
    sourceTurnId: 'page',
  );

  Future<OxRouter> open(
    WidgetTester tester,
    String link, {
    int extraRows = 0,
  }) async {
    final directory = Directory.systemTemp.createTempSync('ox-memory-link-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final persistence = OxPersistenceService(
      filePath: '${directory.path}/state.json',
    );
    final library = OxMemoryStore();
    library.upsert(target.copyWith(content: '旧版书架笔记'));
    for (final record in [short, target, other]) {
      library.upsert(record);
    }
    persistence.saveSync({
      'onboardingCompleted': true,
      'agents': [
        for (final id in ['library', 'garden'])
          OxAgentSummary(id: id, name: id).toJson(),
      ],
      'agentId': 'library',
      'activeChatSessionId': 'reading',
      'chatSessions': [
        for (final (id, agent) in [
          ('reading', 'library'),
          ('planting', 'garden'),
        ])
          OxChatSessionMeta(
            id: id,
            title: id,
            agentId: agent,
            updatedAt: '',
          ).toJson(),
      ],
      'chatMessages': {
        for (final (id, text) in [('reading', '画册原文'), ('planting', '幼苗原文')])
          id: [
            OxChatMessage(
              id: 'page',
              isUser: true,
              text: text,
              timestampLabel: '',
            ).toJson(),
            if (id == 'reading')
              for (var i = 0; i < extraRows; i++)
                OxChatMessage(
                  id: 'row-$i',
                  isUser: i.isEven,
                  text: '阅读行 $i · ${'不同高度的段落。' * (i % 5 + 1)}',
                  timestampLabel: '',
                ).toJson(),
          ],
      },
      OxMemoryStore.backupKey: library.toJson(),
    });
    library.dispose();
    final router = OxRouter()..openDeepLink(link);
    addTearDown(router.dispose);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(412, 880);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(OxApp(persistence: persistence, router: router));
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets('搜索一条记忆后打开对应层级、版本及来源对话', (tester) async {
    final router = await open(tester, 'ox://search');
    await tester.tap(find.text('记忆').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'cedar');
    await tester.pumpAndSettle();
    final hit = find.textContaining('蓝色画册', findRichText: true);
    expect(hit, findsOneWidget);
    await tester.tap(hit);
    await tester.pumpAndSettle();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.memorySource);
    expect(router.activeSubEntry?.params, {'agent': 'library', 'layer': 'L2'});
    expect(find.text(target.content), findsOneWidget);
    expect(find.text(short.content), findsNothing);
    expect(find.text('画册原文'), findsOneWidget);
    expect(find.text('幼苗原文'), findsNothing);
    await tester.ensureVisible(find.text('查看版本'));
    await tester.tap(find.text('查看版本'));
    await tester.pumpAndSettle();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.memorySource);
    expect(find.text('记忆版本'), findsOneWidget);
    expect(find.text('旧版书架笔记'), findsOneWidget);
    expect(find.text(other.content), findsNothing);
    expect(find.text(target.content), findsWidgets);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    router.pop();
    await tester.pumpAndSettle();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.search);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'cedar',
    );
    await tester.tap(hit);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('定位来源消息'));
    await tester.tap(find.text('定位来源消息'));
    await tester.pumpAndSettle();
    expect(router.tab, OxMainTab.chat);
    expect(find.text('画册原文', findRichText: true), findsWidgets);
    expect(find.text('幼苗原文', findRichText: true), findsNothing);
  });

  testWidgets('来源页显示当前整理证据变更并保留已审核正文', (tester) async {
    final router = await open(tester, 'ox://chat');
    final page = tester.widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage));
    final runtime = page.runtime!;
    final store = page.providers.memoryStore;
    runtime.switchSession(target.sourceSession);
    const original = '画册原文';
    for (final turn in ['second-page', 'third-page']) {
      runtime.messages.add(OxChatMessage(id: turn, isUser: true, text: original));
    }
    final opened = store.recordsForLink(target.agentId, id: target.id, layer: 'L2').single;
    store.saveNote(
      opened.copyWith(
        dreaming: OxDreamingProvenance(oxDreamingDigest(original), [
          for (final turn in [target.sourceTurnId, 'second-page', 'third-page'])
            OxDreamingSource('', OxMemoryLayer.l0, target.sourceSession, turn),
        ]),
      ),
      replacing: opened,
    );
    router.pushSubRoute(
      OxSubRouteId.memorySource,
      targetId: target.id,
      params: {'agent': target.agentId, 'layer': target.layer.key},
    );
    await tester.pumpAndSettle();
    final summary = find.text('部分整理来源已变更或不可用，已停止自动召回。');
    expect(summary, findsNothing);
    final sources = find.text('核对 3 个整理来源');
    await tester.ensureVisible(sources);
    await tester.tap(sources);
    await tester.pumpAndSettle();
    runtime.editMessage('third-page', '原画册已换册。');
    await tester.pumpAndSettle();
    expect(summary, findsOneWidget);
    expect(find.text('原文已更改'), findsOneWidget);
    expect(find.text(target.content), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('从聊天内的记忆来源打开原文后回到同一来源，再返回原聊天草稿', (tester) async {
    final router = await open(tester, 'ox://chat');
    final runtime = tester
        .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
        .runtime!;
    runtime.createSession('旁注', agentId: 'library');
    final previous = runtime.activeSessionId;
    runtime.saveDraft('未完成的旁注');
    await tester.pumpAndSettle();
    router.pushSubRoute(OxSubRouteId.memoryWorkbench);
    router.pushSubRoute(
      OxSubRouteId.memorySource,
      targetId: target.id,
      params: {'agent': target.agentId, 'layer': target.layer.key},
    );
    await tester.pumpAndSettle();
    final source = router.activeSubEntry!;
    await tester.ensureVisible(find.text('定位来源消息'));
    await tester.tap(find.text('定位来源消息'));
    await tester.pumpAndSettle();
    expect(runtime.activeSessionId, 'reading');
    expect(runtime.highlightedMessageId, 'page');
    expect(find.bySemanticsLabel('返回记忆来源'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(router.activeSubEntry?.toUri(), source.toUri());
    expect(
      router.stackFor(OxMainTab.chat).first.subRoute,
      OxSubRouteId.memoryWorkbench,
    );
    expect(runtime.activeSessionId, previous);
    expect(runtime.currentDraft, '未完成的旁注');
    expect(find.text('定位来源消息'), findsOneWidget);
  });

  testWidgets('变高消息列表回到上次可见的同一行和坐标，Escape 优先关闭聊天操作面板', (tester) async {
    final router = await open(tester, 'ox://chat', extraRows: 70);
    final chat = find.byType(ChatWorkbenchPage);
    final list = find
        .descendant(of: chat, matching: find.byType(ListView))
        .first;
    final controller = tester.widget<ListView>(list).controller!;
    controller.jumpTo(controller.position.maxScrollExtent - 1260);
    await tester.pumpAndSettle();
    double? originalTop;
    late Finder original;
    for (var i = 0; i < 70; i++) {
      final row = find.textContaining('阅读行 $i ·', findRichText: true);
      if (row.evaluate().length != 1) continue;
      final top = tester.getTopLeft(row).dy;
      if (top > 160 && top < 540) {
        original = row;
        originalTop = top;
        break;
      }
    }
    expect(originalTop, isNotNull);
    router.pushSubRoute(
      OxSubRouteId.memorySource,
      targetId: target.id,
      params: {'agent': target.agentId, 'layer': target.layer.key},
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('定位来源消息'));
    await tester.tap(find.text('定位来源消息'));
    await tester.pumpAndSettle();
    await tester.longPress(find.text('画册原文', findRichText: true).last);
    await tester.pumpAndSettle();
    expect(find.text('存为记忆'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('存为记忆'), findsNothing);
    expect(router.memoryVisit, isNotNull);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.memorySource);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(original).dy, closeTo(originalTop!, 0.5));
  });

  for (final tab in [OxMainTab.settings, OxMainTab.life, OxMainTab.memory]) {
    testWidgets('来源回查保留 ${tab.name} 页签与已有聊天页，主动开始新会话清除返回动作', (tester) async {
      final router = await open(tester, 'ox://chat');
      final runtime = tester
          .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
          .runtime!;
      router.pushSubRoute(OxSubRouteId.chatSessions);
      router.switchTab(tab);
      router.pushSubRoute(
        OxSubRouteId.memorySource,
        targetId: target.id,
        params: {'agent': target.agentId, 'layer': target.layer.key},
      );
      await tester.pumpAndSettle();
      final entry = router.activeSubEntry;
      Future<void> viewOriginal() async {
        await tester.ensureVisible(find.text('定位来源消息'));
        await tester.tap(find.text('定位来源消息'));
        await tester.pumpAndSettle();
        expect(runtime.highlightedMessageId, 'page');
        expect(find.bySemanticsLabel('返回记忆来源'), findsOneWidget);
      }

      await viewOriginal();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(router.tab, tab);
      expect(router.activeSubEntry, same(entry));
      expect(
        router.stackFor(OxMainTab.chat).single.subRoute,
        OxSubRouteId.chatSessions,
      );
      await viewOriginal();
      runtime.createSession('新的话题', agentId: 'library');
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('返回记忆来源'), findsNothing);
      expect(runtime.activeSession.title, '新的话题');
      expect(router.activeSubEntry, isNull);
    });
  }

  testWidgets('从记忆查看原文期间切换 Agent 不会沿用旧来源或草稿', (tester) async {
    final router = await open(
      tester,
      'ox://memory/shelf?agent=library&layer=L2',
    );
    await tester.ensureVisible(find.text('定位来源消息'));
    await tester.tap(find.text('定位来源消息'));
    await tester.pumpAndSettle();
    final chat = tester.widget<ChatWorkbenchPage>(
      find.byType(ChatWorkbenchPage),
    );
    final runtime = chat.runtime!;
    runtime.saveDraft('画册的草稿');
    runtime.switchSession('planting');
    await tester.pumpAndSettle();
    expect(chat.providers.currentAgentId, 'garden');
    expect(runtime.currentDraft, isEmpty);
    expect(router.memoryVisit, isNull);
    expect(find.bySemanticsLabel('返回记忆来源'), findsNothing);
  });

  testWidgets('存为记忆后可搜索收拢的长原文，返回原记录并保留另一个会话草稿', (tester) async {
    final router = await open(tester, 'ox://chat', extraRows: 18);
    final chat = tester.widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage));
    final runtime = chat.runtime!;
    runtime.revealMessage('row-1');
    await tester.pumpAndSettle();
    await tester.longPress(find.textContaining('阅读行 1 ·', findRichText: true));
    await tester.pumpAndSettle();
    await tester.tap(find.text('存为记忆'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '春季藏书索引');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    final record = chat.providers.memoryStore.recordsOf('library')
        .singleWhere((r) => r.content == '春季藏书索引');
    expect(record.sourceSession, 'reading');
    expect(record.sourceTurnId, 'row-1');
    final text = '${'航线图。' * 1300}校对终点紫罗兰。';
    runtime.editMessage('row-1', text);
    expect(runtime.compactLocalSessionHistory(keepRecent: 2).ok, isTrue);
    final summary = runtime.messages.first;
    final ids = runtime.messages.map((m) => m.id).toList();
    expect(ids, hasLength(3));
    expect(
      runtime.locateMessageForReading(
        agentId: record.agentId,
        sessionId: record.sourceSession,
        messageId: record.sourceTurnId,
      )?.archived,
      isTrue,
    );
    expect(runtime.memorySourceAvailable(record), isTrue);
    runtime.createSession('春季目录', agentId: 'library');
    final otherId = runtime.activeSessionId;
    runtime.saveDraft('正在核对的馆藏');
    router.openDeepLink('ox://search');
    await tester.pumpAndSettle();
    await tester.tap(find.text('记忆').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '春季藏书索引');
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('春季藏书索引', findRichText: true).last);
    await tester.pumpAndSettle();
    final entry = router.activeSubEntry;
    expect(entry?.subRoute, OxSubRouteId.memorySource);
    expect(find.text('定位来源消息'), findsNothing);
    Future<void> openOriginal() async {
      final action = find.text('阅读压缩前原文');
      await tester.ensureVisible(action);
      await tester.pumpAndSettle();
      await tester.tap(action);
      await tester.pumpAndSettle();
    }
    await openOriginal();
    expect(find.text('压缩前的来源消息'), findsOneWidget);
    await tester.enterText(
      find.descendant(of: find.byType(OxExcerptReader), matching: find.byType(TextField)),
      '紫罗兰',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('校对终点紫罗兰', findRichText: true), findsOneWidget);
    expect(find.text('恢复原文'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.activeSubEntry, same(entry));
    expect(find.text('春季藏书索引'), findsOneWidget);
    expect(runtime.activeSessionId, otherId);
    expect(runtime.currentDraft, '正在核对的馆藏');
    expect(runtime.messagesOf('reading').map((r) => r.id), ids);
    expect(runtime.memorySourceAvailable(record), isTrue);

    await openOriginal();
    runtime.switchSession('reading');
    runtime.deleteMessage(summary.id);
    await tester.pumpAndSettle();
    expect(runtime.memorySourceAvailable(record), isFalse);
    expect(find.byType(OxExcerptReader), findsNothing);
    expect(find.text('此来源已变化，请返回记忆详情查看。'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('阅读压缩前原文'), findsNothing);
    expect(find.text('当前会话中找不到关联的消息。'), findsOneWidget);
  });

  testWidgets('旧引用、会话归属变化及重复标识无法解出压缩来源', (tester) async {
    await open(tester, 'ox://chat', extraRows: 8);
    final rt = tester.widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage)).runtime!;
    expect(rt.compactLocalSessionHistory(keepRecent: 2).ok, isTrue);
    OxChatReadingSource? locate(String agent, String session) =>
        rt.locateMessageForReading(agentId: agent, sessionId: session, messageId: 'page');
    expect(locate('library', 'reading')?.archived, isTrue);
    expect(locate('library', ''), isNull);
    expect(locate('garden', 'reading'), isNull);
    expect(locate('garden', 'planting')?.message.text, '幼苗原文');
    final repeated = OxChatMessage(id: 'page', isUser: true, text: '重复标识');
    rt.messages.add(repeated);
    expect(locate('library', 'reading'), isNull);
    rt.messages.remove(repeated);
    rt.updateActiveSessionBinding(agentId: 'garden');
    expect(locate('library', 'reading'), isNull);
    expect(locate('garden', ''), isNull);
  });

  testWidgets('旧链接遇到同名记录可选择，删除或其他 Agent 的链接显示空态', (tester) async {
    final router = await open(tester, 'ox://memory/shelf');
    expect(find.text(short.content), findsOneWidget);
    expect(find.text(target.content), findsOneWidget);
    expect(find.text(other.content), findsNothing);
    await tester.tap(find.text(target.content));
    await tester.pumpAndSettle();
    expect(find.text('画册原文'), findsOneWidget);
    for (final uri in [
      'ox://memory/removed',
      'ox://memory/shelf?agent=garden&layer=L2',
    ]) {
      router.openDeepLink(uri);
      await tester.pumpAndSettle();
      expect(find.textContaining('可能已被删除'), findsOneWidget);
      expect(find.text(short.content), findsNothing);
      expect(find.text(target.content), findsNothing);
      expect(find.text(other.content), findsNothing);
    }
  });
}
