import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/features/memory/memory_workbench_page.dart';
import 'package:orionekox/main.dart';

import '../features/memory/memory_editor_finders.dart';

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

  testWidgets('来源页复核变更证据，明确确认修订后保留旧版和原出处', (tester) async {
    final router = await open(tester, 'ox://chat');
    tester.view.physicalSize = const Size(360, 700);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final page = tester.widget<ChatWorkbenchPage>(
      find.byType(ChatWorkbenchPage),
    );
    final runtime = page.runtime!;
    final store = page.providers.memoryStore;
    runtime.switchSession(target.sourceSession);
    const original = '画册原文';
    for (final turn in ['second-page', 'third-page']) {
      runtime.messages.add(OxChatMessage(id: turn, isUser: true, text: original));
    }
    final opened = store
        .recordsForLink(target.agentId, id: target.id, layer: 'L2')
        .single;
    final prior = store
        .saveNote(
          opened.copyWith(
            dreaming: OxDreamingProvenance(oxDreamingDigest(original), [
              for (final turn in [
                target.sourceTurnId,
                'second-page',
                'third-page',
              ])
                OxDreamingSource(
                  '',
                  OxMemoryLayer.l0,
                  target.sourceSession,
                  turn,
                ),
            ]),
          ),
          replacing: opened,
        )
        .saved;
    router.pushSubRoute(
      OxSubRouteId.memorySource,
      targetId: target.id,
      params: {'agent': target.agentId, 'layer': target.layer.key},
    );
    await tester.pumpAndSettle();
    expect(find.text('可参与自动召回'), findsOneWidget);
    final sources = find.text('核对 3 个整理来源');
    await tester.ensureVisible(sources);
    await tester.tap(sources);
    await tester.pumpAndSettle();
    const revised = '原画册已换册。';
    runtime.editMessage('third-page', revised);
    await tester.pumpAndSettle();
    expect(find.text('当前不可自动召回'), findsOneWidget);
    expect(find.textContaining('原文已更改 · third-page'), findsOneWidget);
    expect(find.text(target.content), findsOneWidget);

    Future<void> tap(String label) async {
      final control = find.text(label);
      if (control.evaluate().isEmpty) {
        final list = find.byType(ListView).last;
        await tester.scrollUntilVisible(
          control,
          140,
          scrollable: find
              .descendant(of: list, matching: find.byType(Scrollable))
              .first,
        );
      }
      await tester.ensureVisible(control.last);
      await tester.pumpAndSettle();
      await tester.tap(control.last);
      await tester.pumpAndSettle();
    }

    OxMemoryRecord current() => store
        .recordsForLink(target.agentId, id: target.id, layer: 'L2')
        .single;

    router.pop();
    router.pushSubRoute(OxSubRouteId.memoryWorkbench);
    await tester.pumpAndSettle();
    await tap('来源待核对 (1)');
    await tap(target.content);
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.memorySource);
    await tap('核对 3 个整理来源');
    expect(find.textContaining('原文已更改 · third-page'), findsOneWidget);
    await tap('复核并修订记忆');
    expect(find.text('当前来源不足 3 个正文一致的独立轮次。'), findsOneWidget);
    await tap('编辑记忆正文');
    expect(find.text('编辑记忆'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '手工核对的画册索引');
    await tap('保存');
    final manual = current();
    expect(manual.content, '手工核对的画册索引');
    expect(manual.dreaming, prior.dreaming);
    expect(find.text('当前不可自动召回'), findsOneWidget);

    for (final id in ['replacement-first', 'replacement-second']) {
      runtime.messages.add(OxChatMessage(id: id, isUser: true, text: revised));
    }
    await tap('复核并修订记忆');
    await tap(revised);
    expect(find.text('当前来源原文'), findsOneWidget);
    runtime.editMessage('replacement-second', '另一次登记。');
    await tester.pumpAndSettle();
    await tap('确认修订为新版本');
    expect(find.text('选中的来源已变化。请重新核对。'), findsOneWidget);
    expect(current().currentVersion, manual.currentVersion);

    runtime.editMessage('replacement-second', revised);
    await tester.pumpAndSettle();
    await tap('重新核对来源');
    await tap(revised);
    await tester.enterText(find.byType(TextField).last, '画册索引已更新');
    await tap('确认修订为新版本');
    final saved = current();
    expect(saved.history.last, manual.currentVersion);
    expect(saved.version, manual.version + 1);
    expect(saved.content, '画册索引已更新');
    expect(saved.dreaming?.sources.map((source) => source.turn).toSet(), {
      'third-page',
      'replacement-first',
      'replacement-second',
    });
    expect(find.text('可参与自动召回'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('来源待核对 (0)'), findsOneWidget);
    expect(find.text('暂无来源待核对的记忆'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('从记忆库复核校订，重启后仍可处理缺失的来源', (tester) async {
    final router = await open(tester, 'ox://chat');
    final page = tester.widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage));
    final runtime = page.runtime!;
    final store = page.providers.memoryStore;
    final persistence = page.providers.persistence!;

    Future<void> tap(String label) async {
      final button = find.text(label);
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
    }

    OxMemoryRecord note(OxMemoryStore store) => store
        .recordsForLink(target.agentId, id: target.id, layer: target.layer.key)
        .single;

    final original = note(store);
    final corrected = store.saveNote(
      original.copyWith(
        sourceMessageDigest: OxMemoryRecord.digestSourceMessage('画册原文'),
      ),
      replacing: original,
    ).saved;
    store.setRecallPaused(corrected, paused: true);
    store.upsert(corrected.copyWith(
      id: 'retired',
      content: '旧档案来源已退役',
      sourceTurnId: 'retired',
      sourceMessageDigest: corrected.sourceMessageDigest,
      javaSource: OxJavaMemorySource('archive', 'memory.md', {
        'id': 'retired',
        'source_deleted': true,
      }),
    ));
    store.upsert(other.copyWith(
      sourceMessageDigest: OxMemoryRecord.digestSourceMessage('园艺旧原文'),
    ));
    router.switchTab(OxMainTab.settings);
    await tester.pumpAndSettle();
    final memorySetting = find.widgetWithText(OxListTile, '记忆系统');
    if (memorySetting.evaluate().isEmpty) {
      await tester.scrollUntilVisible(memorySetting, 170);
    }
    await tap('记忆系统');
    await tester.pumpAndSettle();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.memoryWorkbench);
    expect(find.textContaining('来源待核对'), findsNothing);
    expect(find.textContaining('来源已删除'), findsOneWidget);

    const changed = '画册调整至二楼。';
    runtime.editMessage('page', changed);
    await tester.pumpAndSettle();
    expect(runtime.memorySourceAvailable(note(store)), isFalse);
    await tap('来源待核对 (1)');
    expect(find.textContaining('已暂停召回'), findsOneWidget);
    expect(find.text('旧档案来源已退役'), findsNothing);
    expect(find.text(other.content), findsNothing);
    await tap(target.content);
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.memorySource);
    await tap('用当前消息重新校订');
    expect(find.text('已保存正文 · L2 · 第 ${corrected.version} 版'), findsOneWidget);
    expect(tester.widget<TextField>(memoryEditorBody).controller!.text, changed);
    await tap('查看消息原文');
    expect(
      find.descendant(
        of: find.byType(OxExcerptReader),
        matching: find.text(changed, findRichText: true),
      ),
      findsOneWidget,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    const newest = '画册调整至三楼。';
    runtime.editMessage('page', newest);
    await tester.enterText(memoryEditorBody, '尚未确认的画册位置');
    await tap('确认校订为新版本');
    expect(find.text('来源消息已变化。请重新核对。'), findsOneWidget);
    expect(note(store).currentVersion, corrected.currentVersion);
    expect(
      tester.widget<TextField>(memoryEditorBody).controller!.text,
      '尚未确认的画册位置',
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap('用当前消息重新校订');
    expect(tester.widget<TextField>(memoryEditorBody).controller!.text, newest);
    await tap('确认校订为新版本');
    final reviewed = note(store);
    expect(reviewed.version, corrected.version + 1);
    expect(reviewed.history.last, corrected.currentVersion);
    expect(reviewed.content, newest);
    expect(reviewed.recallPaused, isTrue);
    expect(runtime.memorySourceAvailable(reviewed), isTrue);

    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('来源待核对 (0)'), findsOneWidget);
    runtime.deleteMessage('page');
    await tester.pumpAndSettle();
    expect(find.text('来源待核对 (1)'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    final restoredRouter = OxRouter()..pushSubRoute(OxSubRouteId.memoryWorkbench);
    addTearDown(restoredRouter.dispose);
    await tester.pumpWidget(OxApp(persistence: persistence, router: restoredRouter));
    await tester.pumpAndSettle();
    final restored = tester.widget<MemoryWorkbenchPage>(find.byType(MemoryWorkbenchPage));
    final reopened = restored.providers!.memoryStore;
    expect(note(reopened).currentVersion, reviewed.currentVersion);
    await tap('来源待核对 (1)');
    await tap(newest);
    expect(find.text('用当前消息重新校订'), findsNothing);
    await tap('改用手动来源');
    expect(find.text('手动录入'), findsOneWidget);
    await tap('保存');
    final cold = OxMemoryStore.withStateFile(persistence.filePath, persistence.loadSync);
    addTearDown(cold.dispose);
    final manual = note(cold);
    expect(manual.content, newest);
    expect(manual.version, reviewed.version + 1);
    expect(manual.history.last, reviewed.currentVersion);
    expect(manual.sourceSession, '手动录入');
    expect(manual.requiresSourceReview, isFalse);
    expect(manual.recallPaused, isTrue);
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

  testWidgets('已审核记忆可复核失效来源，并从历史版本回到原聊天', (tester) async {
    final router = await open(tester, 'ox://chat');
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final chat = tester.widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage));
    final runtime = chat.runtime!;
    final providers = chat.providers;
    final store = providers.memoryStore;
    const owner = 'library';
    const original = '画册原文';
    runtime.createSession('整理归档', agentId: owner);
    final archive = runtime.activeSessionId;
    runtime.messages.addAll([
      OxChatMessage(id: 'archive-page', isUser: true, text: original),
      OxChatMessage(id: 'reply', isUser: false, text: '已收到。'),
      OxChatMessage(id: 'next', isUser: true, text: '继续检查索引。'),
    ]);
    expect(runtime.compactLocalSessionHistory(keepRecent: 2).ok, isTrue);
    final offline = store.appendL0(
      agentId: owner, turnId: 'offline-page', sourceSession: '纸本登记', content: original,
    );
    final scan = store.startDreaming(owner, store.dreamingReview(owner));
    await tester.runAsync(() => store.scanDreaming(
      owner,
      scan,
      chatSource: runtime.dreamingChatSource(owner),
      conversationRecords: runtime.memoryConversationRecords(owner),
      active: () => true,
    ));
    final review = store.dreamingReview(owner);
    final suggestion = review.pending.single;
    expect(suggestion.sources.map((ref) => ref.session).toSet(), {'reading', archive, '纸本登记'});
    final approved = store.decideDreaming(
      owner,
      review,
      suggestion.digest,
      accept: true,
      chatSource: runtime.dreamingChatSource(owner),
      replacing: store.recordsForLink(owner, id: target.id, layer: 'L2').single,
    )!.saved;
    final current = store.saveNote(
      approved.copyWith(content: '已核准的画册索引'), replacing: approved,
    ).saved;
    router.pushSubRoute(OxSubRouteId.memorySource,
        targetId: current.id, params: {'agent': owner, 'layer': 'L2'});
    await tester.pumpAndSettle();

    Future<void> tap(String label) async {
      final control = find.text(label).last;
      await tester.ensureVisible(control);
      await tester.pumpAndSettle();
      await tester.tap(control);
      await tester.pumpAndSettle();
    }

    Future<void> closeReader() async {
      await tester.tap(find.bySemanticsLabel('关闭面板').last);
      await tester.pumpAndSettle();
    }

    expect(find.text('第 ${current.version} 版'), findsOneWidget);
    expect(find.text('可参与自动召回'), findsOneWidget);
    await tap('暂停召回');
    expect(find.text('已暂停召回'), findsOneWidget);
    await tap('解除暂停');
    expect(find.text('可参与自动召回'), findsOneWidget);
    await tap('核对 3 个整理来源');
    await tap('L0 · 整理归档');
    expect(find.text('压缩前原文'), findsOneWidget);
    expect(find.text(original), findsOneWidget);
    expect(find.text('定位来源消息'), findsNothing);
    await closeReader();

    store.setRecallPaused(offline, paused: true);
    providers.notifyMemoryChanged();
    runtime.switchSession('reading');
    runtime.editMessage('page', '现行画册原文');
    runtime.switchSession(archive);
    await tester.pumpAndSettle();
    expect(find.text('当前不可自动召回'), findsOneWidget);
    expect(find.textContaining('原文已更改 · page'), findsOneWidget);
    expect(find.textContaining('已暂停召回 · offline-page'), findsOneWidget);
    await tap('L0 · 纸本登记');
    expect(find.text('来源记忆'), findsOneWidget);
    expect(find.text(original), findsOneWidget);
    await closeReader();

    await tap('查看版本');
    await tap('核对第 ${approved.version} 版的 3 个来源');
    await tap('L0 · reading');
    expect(find.text('现行画册原文'), findsOneWidget);
    await tap('定位来源消息');
    expect(router.memoryVisit?.sessionId, 'reading');
    expect(runtime.highlightedMessageId, 'page');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.memorySource);
    expect(runtime.activeSessionId, archive);

    await tap('L0 · reading');
    final staleJump = tester.widget<OxListTile>(
      find.widgetWithText(OxListTile, '定位来源消息'),
    ).onTap!;
    runtime.switchSession('reading');
    runtime.deleteMessage('page');
    runtime.switchSession(archive);
    staleJump();
    await tester.pumpAndSettle();
    expect(router.memoryVisit, isNull);
    expect(runtime.activeSessionId, archive);
    expect(find.textContaining('来源当前不可用 · page'), findsOneWidget);

    await tap('L0 · 整理归档');
    expect(find.text(original), findsOneWidget);
    runtime.switchSession('planting');
    await tester.pumpAndSettle();
    expect(find.text(original), findsNothing);
    expect(find.text('这条来源当前不可用。'), findsOneWidget);
    expect(router.memoryVisit, isNull);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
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
    final reply = find.ancestor(
      of: find.textContaining('阅读行 1 ·', findRichText: true),
      matching: find.byWidgetPredicate(
        (widget) => widget is GestureDetector && widget.onLongPress != null,
      ),
    ).first;
    final more = find.descendant(
      of: reply,
      matching: find.byWidgetPredicate(
        (widget) => widget is Tooltip && widget.message == '更多',
      ),
    );
    await tester.ensureVisible(more);
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.tap(find.text('存为记忆'));
    await tester.pumpAndSettle();
    await tester.enterText(memoryEditorBody, '春季藏书索引');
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
    expect(find.text('这条来源当前不可用。'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('阅读压缩前原文'), findsNothing);
    expect(find.text('关联消息当前不可用。'), findsOneWidget);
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
