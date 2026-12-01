import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/memory/memory_diff_page.dart';
import 'package:orionekox/features/memory/memory_source_page.dart';
import 'package:orionekox/features/memory/memory_workbench_page.dart';

void main() {
  testWidgets('仅删除 L0 后仍可核对已审核记忆的压缩前原文', (tester) async {
    await tester.binding.setSurfaceSize(const Size(680, 960));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final root = Directory.systemTemp.createTempSync('ox-dreaming-source-');
    addTearDown(() => root.deleteSync(recursive: true));
    final disk = OxPersistenceService(filePath: '${root.path}/state.json');
    ({OxAppProviders app, OxChatRuntimeController runtime}) open() {
      final app = OxAppProviders(persistence: disk)
        ..restoreFromDisk()
        ..ensureBuiltinTools();
      app.toolRegistry.setPolicy('memory_search', OxToolPolicy.auto);
      final runtime = OxChatRuntimeController(
        persistence: disk,
        appProviders: app,
        seedInitialDemo: false,
      );
      return (app: app, runtime: runtime);
    }

    Future<void> show(
      OxAppProviders app,
      OxChatRuntimeController runtime,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(
            controller: app.themeController,
            child: Builder(
              builder: (context) => MemoryWorkbenchPage(
                providers: app,
                runtime: runtime,
                onOpenSource: (row) => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => MemorySourcePage(
                      providers: app,
                      runtime: runtime,
                      agentId: row.agentId,
                      libraryAgentId: row.agentId,
                      memoryId: row.id,
                      layer: row.layer.key,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Future<void> openSource(OxMemoryRecord note) => tap(
      find.descendant(
        of: find.byKey(ValueKey((note.layer, note.id))),
        matching: find.byTooltip('查看来源'),
      ),
    );

    void expectOriginal(String text) {
      expect(find.text('压缩前原文'), findsOneWidget);
      expect(
        tester.widget<OxExcerptReader>(find.byType(OxExcerptReader)).text,
        text,
      );
    }

    final (:app, :runtime) = open();
    var closed = false;
    addTearDown(() {
      if (!closed) {
        runtime.dispose();
        app.dispose();
      }
    });
    const origin = '周三在馆内核对目录。';
    const archivedTurn = 'catalog-a';
    runtime.createSession('馆藏核对', agentId: 'ox');
    final session = runtime.activeSessionId;
    runtime.messages.addAll([
      OxChatMessage(
        id: archivedTurn,
        isUser: true,
        text: '',
        rawMarkdown: origin,
      ),
      for (final turn in ['catalog-b', 'catalog-c'])
        OxChatMessage(id: turn, isUser: true, text: origin),
      OxChatMessage(id: 'extra', isUser: true, text: '登记完毕。'),
    ]);
    expect(runtime.compactLocalSessionHistory(keepRecent: 3).ok, isTrue);
    final stored = app.memoryStore.appendL0(
      agentId: 'ox',
      turnId: archivedTurn,
      sourceSession: session,
      content: origin,
    );
    await show(app, runtime);
    await tap(find.text('整理'));
    await tap(find.text('开始整理'));
    await tap(find.text('确认存为 L2'));
    final note = app.memoryStore
        .recordsOf('ox')
        .singleWhere((r) => r.isLongTerm);
    expect(note.dreaming!.sources.first.id, stored.id);
    expect(runtime.memorySourceAvailable(note), isTrue);
    final paused = app.memoryStore.setRecallPaused(stored, paused: true);
    expect(runtime.memorySourceAvailable(note), isFalse);
    app.memoryStore.setRecallPaused(paused, paused: false);

    await tap(find.text('记忆库'));
    await tap(find.byKey(ValueKey((stored.layer, stored.id))));
    await tap(find.text('删除'));
    await tap(find.text('仅删除 L0'));
    expect(
      app.memoryStore.recordsOf('ox').single.currentVersion,
      note.currentVersion,
    );
    expect(runtime.memorySourceAvailable(note), isTrue);
    expect(find.textContaining('来源待核对'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    runtime.dispose();
    app.dispose();
    closed = true;
    final (app: coldApp, runtime: coldRuntime) = open();
    addTearDown(coldApp.dispose);
    addTearDown(coldRuntime.dispose);
    final saved = coldApp.memoryStore.recordsOf('ox').single;
    expect(saved.toJson(), note.toJson());
    expect(coldRuntime.memorySourceAvailable(saved), isTrue);
    Future<bool> toolCanRead() async => (await coldApp.toolExecutor.execute(
      callId: 'read-catalog',
      toolName: 'memory_search',
      arguments: {'record_id': saved.id, 'layer': saved.layer.key},
      context: (agentId: saved.agentId, sessionId: session),
    )).ok;
    expect(await toolCanRead(), isTrue);

    await show(coldApp, coldRuntime);
    await openSource(saved);
    expect(find.text('可参与自动召回'), findsOneWidget);
    await tap(find.text('核对 3 个整理来源'));
    await tap(find.text('与审核时一致 · $archivedTurn'));
    expectOriginal(origin);
    await tap(find.bySemanticsLabel('关闭面板').last);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(find.text('整理'));
    await tap(find.text('查看 3 个来源'));
    await tap(find.text('来源 1 · 对话'));
    expectOriginal(origin);
    await tap(find.bySemanticsLabel('关闭面板').last);
    await tap(find.text('记忆库'));

    coldRuntime.deleteMessage('catalog-c');
    coldRuntime.messages.add(
      OxChatMessage(id: 'catalog-d', isUser: true, text: origin),
    );
    coldRuntime.editMessage('catalog-d', origin);
    await tester.pumpAndSettle();
    expect(await toolCanRead(), isFalse);
    await openSource(saved);
    await tap(find.text('复核并修订记忆'));
    await tap(find.widgetWithText(OxListTile, '3 个已核对来源'));
    await tap(find.text('确认修订为新版本'));
    final reopened = OxMemoryStore.withStateFile(disk.filePath, disk.loadSync);
    addTearDown(reopened.dispose);
    final revised = reopened.recordsOf('ox').single;
    expect(revised.id, saved.id);
    expect(revised.history.single, saved.currentVersion);
    expect(revised.dreaming!.sources.first, note.dreaming!.sources.first);
    expect(revised.dreaming!.sources.last.turn, 'catalog-d');
    expect(await toolCanRead(), isTrue);

    final summary = coldRuntime.messages.singleWhere(
      (row) => row.isLocalSummary,
    );
    expect(
      coldRuntime
          .restoreLocalCompaction(
            sessionId: session,
            agentId: saved.agentId,
            summaryId: summary.id,
          )
          .ok,
      isTrue,
    );
    await tester.pumpAndSettle();
    await tap(find.text('核对 3 个整理来源'));
    coldRuntime.editMessage(archivedTurn, '周三在馆内核对目录！');
    await tester.pumpAndSettle();
    expect(find.text('原文已更改 · $archivedTurn'), findsOneWidget);
    expect(await toolCanRead(), isFalse);
    coldRuntime.editMessage(archivedTurn, origin);
    expect(await toolCanRead(), isTrue);

    coldApp.upsertAgent(const OxAgentSummary(id: 'garden', name: '园艺员'));
    coldRuntime.updateActiveSessionBinding(agentId: 'garden');
    expect(coldRuntime.memorySourceAvailable(revised), isFalse);
    coldRuntime.updateActiveSessionBinding(agentId: saved.agentId);
    expect(await toolCanRead(), isTrue);

    coldRuntime.createSession('另一批目录', agentId: 'ox');
    coldRuntime.messages.add(
      OxChatMessage(id: archivedTurn, isUser: true, text: origin),
    );
    coldRuntime.switchSession(session);
    coldRuntime.deleteMessage(archivedTurn);
    await tester.pumpAndSettle();
    expect(find.text('来源当前不可用 · $archivedTurn'), findsOneWidget);
    expect(coldRuntime.memorySourceAvailable(revised), isFalse);
    expect(await toolCanRead(), isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('从工作台查看三个来源，切换 Agent 后不能提交旧建议，暂停恢复后可确认及撤销', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    tester.platformDispatcher.textScaleFactorTestValue = 1.45;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    providers.upsertAgent(const OxAgentSummary(id: 'other', name: '另一位'));
    providers.upsertAgent(const OxAgentSummary(
      id: 'archive',
      name: '已归档的研究助手',
      archived: true,
    ));
    final library = ValueNotifier('ox');
    addTearDown(library.dispose);
    final originalName = providers.resolveAgent('ox').name;
    final store = providers.memoryStore;
    for (final agent in ['ox', 'other']) {
      for (var i = 0; i < 3; i++) {
        store.appendL0(
          agentId: agent,
          turnId: 'row-$i',
          sourceSession: 'book-$i',
          content: '给 $agent 的整理论据',
        );
      }
    }
    OxMemoryRecord? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: ValueListenableBuilder(
            valueListenable: library,
            builder: (context, libraryId, _) => MemoryWorkbenchPage(
              providers: providers,
              libraryAgentId: libraryId,
              onAgentSelected: (id) => library.value = id,
              onOpenSource: (r) => opened = r,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final target = find.text(label);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap('整理');
    await tap('开始整理');
    expect(find.text('给 ox 的整理论据'), findsOneWidget);
    await tap('查看 3 个来源');
    await tap('来源 2 · L0');
    expect(opened?.sourceTurnId, 'row-1');
    expect(opened?.agentId, 'ox');
    await tap('收起来源');
    final oldConfirm = tester
        .widget<OxButton>(find.widgetWithText(OxButton, '确认存为 L2'))
        .onPressed!;
    await tap(originalName);
    expect(find.text('选择记忆库'), findsOneWidget);
    expect(find.text('已归档的研究助手'), findsNothing);
    await tap('另一位');
    expect(library.value, 'other');
    expect(providers.currentAgentId, 'ox');
    oldConfirm();
    await tester.pumpAndSettle();
    expect(store.recordsOf('other').where((r) => r.isLongTerm), isEmpty);
    expect(store.recordsOf('ox').where((r) => r.isLongTerm), isEmpty);
    expect(find.text('给 ox 的整理论据'), findsNothing);
    await tap('另一位');
    await tap(originalName);
    expect(library.value, 'ox');
    await tap('暂停');
    await tap('继续整理');
    await tap('确认存为 L2');
    expect(
      store.recordsOf('ox').singleWhere((r) => r.isLongTerm).layer,
      OxMemoryLayer.l2,
    );
    await tap('撤销此次保存');
    expect(store.recordsOf('ox').where((r) => r.isLongTerm), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('后台草稿保留编辑与来源，关闭、空白及其他窗口修改都可恢复', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 700);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    providers.upsertAgent(const OxAgentSummary(id: 'other', name: '另一位'));
    final store = providers.memoryStore;
    store.configureBackgroundDreaming(
      'ox',
      store.dreamingReview('ox'),
      enabled: true,
    );
    final epoch = store.dreamingRegistration('ox')!;
    final state = {
      'agents': [
        {'id': 'ox'},
      ],
      'chatSessions': [
        {'id': 's', 'agentId': 'ox'},
      ],
      'chatMessages': {
        's': [
          for (var i = 0; i < 50; i++)
            {
              'id': 'turn-$i',
              'isUser': true,
              'text': i < 3 ? '周末去散步' : '不同的原文 $i',
              'dreamingCompletion': ['ox', epoch],
            },
        ],
      },
    };
    for (var stage = 0; stage < 6; stage++) {
      expect(
        await store.advanceBackgroundDreaming(
          'ox',
          tier: 'standard',
          readChat: () => state,
          allowed: () async => true,
        ),
        isTrue,
      );
    }

    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: MemoryWorkbenchPage(providers: providers),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final control = find.text(label).last;
      await tester.ensureVisible(control);
      await tester.pumpAndSettle();
      await tester.tap(control);
      await tester.pumpAndSettle();
    }

    final field = find.byType(EditableText);
    await tap('整理');
    await tap('编辑草稿');
    expect(find.bySemanticsLabel('关闭面板'), findsOneWidget);
    await tester.enterText(field, '  ');
    await tap('保存草稿');
    expect(find.text('草稿正文不能为空。'), findsOneWidget);
    await tester.enterText(field, '暂不保存');
    await tester.tap(find.bySemanticsLabel('关闭面板'));
    await tester.pumpAndSettle();
    final draft = store.dreamingReview('ox').background.drafts.single;
    expect(draft.editedText, isNull);

    await tap('编辑草稿');
    await tester.enterText(field, '本机手写草稿');
    store.editBackgroundDraft(
      'ox',
      store.dreamingReview('ox'),
      draft.digest,
      '来自另一窗口',
    );
    await tap('保存草稿');
    expect(tester.widget<EditableText>(field).controller.text, '本机手写草稿');
    expect(
      store.dreamingReview('ox').background.drafts.single.editedText,
      '来自另一窗口',
    );
    await tester.tap(find.bySemanticsLabel('关闭面板'));
    await tester.pumpAndSettle();
    await tap('编辑草稿');
    expect(tester.widget<EditableText>(field).controller.text, '来自另一窗口');
    await tester.enterText(field, '每天散步半小时');
    await tap('保存草稿');
    final saved = store.dreamingReview('ox').background.drafts.single;
    expect(saved.editedText, '每天散步半小时');
    expect(saved.sources.map((s) => s.turn), draft.sources.map((s) => s.turn));
    expect(store.recordsOf('ox').where((r) => r.isLongTerm), isEmpty);

    await tap('编辑草稿');
    await tester.enterText(field, '切换前的草稿');
    providers.setAgent('other');
    await tester.pumpAndSettle();
    await tap('保存草稿');
    expect(find.text('已切换 Agent，请关闭编辑器。'), findsOneWidget);
    expect(store.dreamingReview('other').background.drafts, isEmpty);
    expect(
      store.dreamingReview('ox').background.drafts.single.editedText,
      '每天散步半小时',
    );
    await tester.tap(find.bySemanticsLabel('关闭面板'));
    await tester.pumpAndSettle();
    expect(find.text('待审核草稿 1 条'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('小屏更新与回退都核对当前版本，并保留另一窗口的编辑', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 700);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    final store = providers.memoryStore;
    const target = OxMemoryRecord(
      agentId: 'ox',
      id: 'schedule',
      layer: OxMemoryLayer.l2,
      content: '旧版开放时间',
    );
    store.saveNote(target);
    for (var i = 0; i < 3; i++) {
      store.appendL0(
        agentId: 'ox',
        turnId: 'notice-$i',
        sourceSession: 'log-$i',
        content: '最新开放时间安排',
      );
    }
    OxMemoryRecord? openedSource;
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: MemoryWorkbenchPage(
            providers: providers,
            onOpenSource: (row) => openedSource = row,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String text) async {
      final target = find.text(text).last;
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap('整理');
    await tap('开始整理');
    await tap('更新已有记忆');
    await tap('旧版开放时间');
    expect(find.text('当前正文 · L2 · 第 1 版'), findsOneWidget);
    expect(find.text('拟采用的正文'), findsOneWidget);
    await tap('核对 3 个整理来源');
    await tap('L0 · log-1 · notice-1');
    expect(openedSource?.sourceTurnId, 'notice-1');
    expect(
      store.recordsOf('ox').singleWhere((row) => row.isLongTerm).version,
      1,
    );

    await tap('更新已有记忆');
    await tap('旧版开放时间');
    store.saveNote(target.copyWith(content: '另一窗口已核对的时间'), replacing: target);
    await tap('确认更新为新版本');
    expect(find.text('原记忆已更改或删除。请重新打开记忆。'), findsOneWidget);
    expect(store.dreamingReview('ox').pending, hasLength(1));
    await tester.tap(find.bySemanticsLabel('关闭面板'));
    await tester.pumpAndSettle();

    await tap('更新已有记忆');
    await tap('另一窗口已核对的时间');
    expect(find.text('当前正文 · L2 · 第 2 版'), findsOneWidget);
    await tap('确认更新为新版本');
    final saved = store.recordsOf('ox').singleWhere((row) => row.isLongTerm);
    expect(saved.content, '最新开放时间安排');
    expect(saved.version, 3);
    expect(saved.history.last.content, '另一窗口已核对的时间');
    expect(store.dreamingReview('ox').pending, isEmpty);
    await tap('查看版本');
    expect(find.text('记忆版本'), findsOneWidget);
    expect(find.text('更新前的版本'), findsOneWidget);
    expect(find.text('另一窗口已核对的时间'), findsOneWidget);
    expect(find.textContaining('L2 · 当前 · 第 3 版'), findsOneWidget);
    await tap('回退此更新');
    store.saveNote(saved.copyWith(content: '再次核对后的时间'), replacing: saved);
    await tap('确认回退');
    expect(find.text('原记忆已更改或删除。请重新打开记忆。'), findsOneWidget);
    expect(find.text('再次核对后的时间'), findsOneWidget);
    expect(find.text('回退此更新'), findsNothing);
    expect(find.text('恢复此版本'), findsNothing);
    expect(
      store.recordsOf('ox').singleWhere((row) => row.isLongTerm).version,
      4,
    );
    await tester.tap(find.bySemanticsLabel('关闭面板').last);
    await tester.pumpAndSettle();
    await tap('查看版本');
    expect(find.text('保存后记忆已更改，可查看版本和来源。'), findsOneWidget);
    expect(find.text('另一窗口已核对的时间'), findsOneWidget);
    expect(find.text('再次核对后的时间'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('采用后台草稿前可查看已压缩的原文，保存后保留原始地址', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 720);
    addTearDown(tester.view.reset);
    final root = Directory.systemTemp.createTempSync('ox-dreaming-archive-');
    addTearDown(() => root.deleteSync(recursive: true));
    final path = '${root.path}/state.json';
    final disk = OxPersistenceService(filePath: path);
    final providers = OxAppProviders(persistence: disk)..restoreFromDisk();
    addTearDown(providers.dispose);
    final store = providers.memoryStore;
    store.configureBackgroundDreaming(
      'ox',
      store.dreamingReview('ox'),
      enabled: true,
    );
    final epoch = store.dreamingRegistration('ox')!;
    const body = '资料放在北侧的架子上。';
    disk.saveSync({
      ...disk.loadSync(),
      'agents': [const OxAgentSummary(id: 'ox', name: 'Ox').toJson()],
      'activeChatSessionId': 'archive',
      'chatSessions': [
        OxChatSessionMeta(
          id: 'archive',
          agentId: 'ox',
          title: '资料室',
          updatedAt: '',
        ).toJson(),
      ],
      'chatMessages': {
        'archive': [
          for (var i = 0; i < 50; i++)
            {
              ...OxChatMessage(
                id: 'turn-$i',
                isUser: true,
                text: i < 3 ? body : '登记第 $i 份资料',
              ).toJson(),
              'dreamingCompletion': ['ox', epoch],
            },
        ],
      },
    });
    final runtime = OxChatRuntimeController(
      persistence: disk,
      appProviders: providers,
      seedInitialDemo: false,
    );
    addTearDown(runtime.dispose);
    expect(runtime.compactLocalSessionHistory(keepRecent: 2).ok, isTrue);
    expect(runtime.messagesOf('archive'), hasLength(3));
    final compacted = disk.loadSync()['chatMessages'];
    store.appendL0(
      agentId: 'ox',
      turnId: 'keep',
      sourceSession: 'other',
      content: '保留原始日志。',
    );
    final originalLog = store.recordsOf('ox').single.toJson();

    for (var stage = 1; stage <= 6; stage++) {
      expect(
        await store.advanceBackgroundDreaming(
          'ox',
          tier: 'standard',
          readChat: disk.loadSync,
          allowed: () async => true,
        ),
        isTrue,
        reason: '后台整理阶段 $stage',
      );
    }
    final checked = store.dreamingReview('ox').background;
    expect(checked.processed, hasLength(50));
    final draft = checked.drafts.single;
    expect(draft.sources.map((ref) => ref.turn), [
      'turn-0',
      'turn-1',
      'turn-2',
    ]);
    expect(store.recordsOf('ox').single.toJson(), originalLog);

    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: MemoryWorkbenchPage(providers: providers, runtime: runtime),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final control = find.text(label).first;
      await tester.ensureVisible(control);
      await tester.pumpAndSettle();
      await tester.tap(control);
      await tester.pumpAndSettle();
    }

    await tap('整理');
    await tap('查看 3 个对话来源');
    await tap('来源 1');
    expect(find.text('对话原文'), findsOneWidget);
    expect(find.text('压缩前原文'), findsOneWidget);
    expect(find.text('资料室'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('关闭面板').last);
    await tester.pumpAndSettle();
    await tap('采用草稿并存为 L2');
    expect(store.dreamingReview('ox').background.drafts, isEmpty);
    final cold = OxMemoryStore.withStateFile(path, disk.loadSync);
    addTearDown(cold.dispose);
    final rows = cold.recordsOf('ox');
    final saved = rows.singleWhere((row) => row.layer == OxMemoryLayer.l2);
    expect(saved.content, body);
    expect(saved.dreaming?.sources, draft.sources);
    expect(
      rows.singleWhere((row) => row.layer == OxMemoryLayer.l0).toJson(),
      originalLog,
    );
    expect(disk.loadSync()['chatMessages'], compacted);
    final restored = runtime.restoreLocalCompaction(
      sessionId: 'archive',
      agentId: 'ox',
      summaryId: runtime.messagesOf('archive').first.id,
    );
    expect(restored.ok, isTrue);
    expect(
      await store.advanceBackgroundDreaming(
        'ox',
        tier: 'standard',
        readChat: disk.loadSync,
        allowed: () async => true,
      ),
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('用普通聊天和压缩归档的三处原文更新同一条记忆', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 720);
    addTearDown(tester.view.reset);
    final root = Directory.systemTemp.createTempSync('ox-dreaming-chats-');
    addTearDown(() => root.deleteSync(recursive: true));
    final disk = OxPersistenceService(filePath: '${root.path}/state.json');
    const original = '下一次在星期五核对目录。';
    disk.saveSync({
      'activeChatSessionId': 'archive',
      'chatSessions': [
        for (final id in ['archive', 'first', 'second'])
          OxChatSessionMeta(id: id, agentId: 'ox', title: id, updatedAt: '').toJson(),
      ],
      'chatMessages': {
        for (final id in ['archive', 'first', 'second'])
          id: [
            OxChatMessage(id: 'notice', isUser: true, text: original).toJson(),
            if (id == 'archive') ...[
              OxChatMessage(id: 'open', isUser: false, text: '先检查登记项').toJson(),
              OxChatMessage(id: 'close', isUser: true, text: '再结束整理').toJson(),
            ],
          ],
      },
    });
    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    final runtime = OxChatRuntimeController(persistence: disk, seedInitialDemo: false);
    addTearDown(runtime.dispose);
    runtime.switchSession('archive');
    expect(runtime.compactLocalSessionHistory(keepRecent: 2).ok, isTrue);
    expect(runtime.messagesOf('archive').where((row) => row.id == 'notice'), isEmpty);
    final store = providers.memoryStore;
    store.saveNote(const OxMemoryRecord(
      id: 'schedule',
      layer: OxMemoryLayer.l2,
      agentId: 'ox',
      content: '旧的目录核对时间。',
    ));
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: MemoryWorkbenchPage(providers: providers, runtime: runtime),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final control = find.text(label).last;
      await tester.ensureVisible(control);
      await tester.pumpAndSettle();
      await tester.tap(control);
      await tester.pumpAndSettle();
    }
    Future<void> close() async {
      await tester.tap(find.bySemanticsLabel('关闭面板').last);
      await tester.pumpAndSettle();
    }

    await tap('整理');
    await tap('开始整理');
    expect(find.text(original), findsOneWidget);
    final item = store.dreamingReview('ox').pending.single;
    expect(item.sources.map((ref) => (ref.session, ref.turn)).toSet(), {
      ('archive', 'notice'), ('first', 'notice'), ('second', 'notice'),
    });
    expect(item.sources.every((ref) => ref.fromChat), isTrue);
    await tap('查看 3 个来源');
    final first = item.sources.indexWhere((ref) => ref.session == 'first');
    await tap('来源 ${first + 1} · 对话');
    expect(find.text('对话原文'), findsOneWidget);
    expect(find.text('first'), findsOneWidget);
    await close();
    await tap('收起来源');

    await tap('更新已有记忆');
    await tap('旧的目录核对时间。');
    await tap('核对 3 个整理来源');
    await tap('L0 · archive · notice');
    expect(find.text('对话原文'), findsOneWidget);
    expect(find.text('压缩前原文'), findsOneWidget);
    await close();
    await tap('更新已有记忆');
    await tap('旧的目录核对时间。');
    await tap('确认更新为新版本');
    final saved = store.recordsOf('ox').single;
    expect(saved.id, 'schedule');
    expect(saved.content, original);
    expect(saved.version, 2);
    expect(saved.history.single.content, '旧的目录核对时间。');
    expect(saved.dreaming?.sources, item.sources);
    expect(tester.takeException(), isNull);
  });

  testWidgets('非队首草稿更新后可回退常驻笔记，归档来源在历史版本可查', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 700);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final root = Directory.systemTemp.createTempSync('ox-dreaming-review-');
    addTearDown(() => root.deleteSync(recursive: true));
    final disk = OxPersistenceService(filePath: '${root.path}/state.json');
    final providers = OxAppProviders(persistence: disk)..restoreFromDisk();
    addTearDown(providers.dispose);
    final store = providers.memoryStore;
    final worker = OxMemoryStore.withStateFile(disk.filePath, disk.loadSync);
    addTearDown(worker.dispose);

    const owner = 'ox';
    const session = 'archive';
    const first = '登记表放在资料柜。';
    const selected = '周五归档交接记录。';
    const added = '核对报告后签字。';
    const edited = '每周五归档交接记录。';
    const target = OxMemoryRecord(
      agentId: owner,
      id: 'handoff',
      layer: OxMemoryLayer.l3,
      content: '按月复核交接记录。',
      sourceSession: '手动登记',
      recallPaused: true,
    );
    store.saveNote(target);
    store.configureBackgroundDreaming(
      owner,
      store.dreamingReview(owner),
      enabled: true,
    );
    final epoch = store.dreamingRegistration(owner)!;
    disk.saveSync({
      ...disk.loadSync(),
      'agents': [const OxAgentSummary(id: owner, name: 'Ox').toJson()],
      'activeChatSessionId': session,
      'chatSessions': [
        OxChatSessionMeta(
          id: session,
          agentId: owner,
          title: '归档记录',
          updatedAt: '',
        ).toJson(),
      ],
      'chatMessages': {
        session: [
          for (var i = 0; i < 150; i++)
            {
              ...OxChatMessage(
                id: 'turn-$i',
                isUser: true,
                text: switch (i) {
                  0 || 1 || 2 => first,
                  3 || 4 || 55 => selected,
                  100 || 101 || 102 => added,
                  _ => '核对事项 $i',
                },
              ).toJson(),
              'dreamingCompletion': [owner, epoch],
            },
        ],
      },
    });
    final runtime = OxChatRuntimeController(
      persistence: disk,
      appProviders: providers,
      seedInitialDemo: false,
    );
    addTearDown(runtime.dispose);
    expect(runtime.compactLocalSessionHistory(keepRecent: 2).ok, isTrue);

    Future<void> advanceBatch() async {
      for (var stage = 1; stage <= 6; stage++) {
        expect(
          await worker.advanceBackgroundDreaming(
            owner,
            tier: 'standard',
            readChat: disk.loadSync,
            allowed: () async => true,
          ),
          isTrue,
          reason: '后台整理阶段 $stage',
        );
      }
    }

    await advanceBatch();
    expect(worker.dreamingReview(owner).background.drafts, hasLength(1));
    await advanceBatch();
    final [firstDraft, chosenDraft] = store
        .dreamingReview(owner)
        .background
        .drafts;
    expect(chosenDraft.digest, oxDreamingDigest(selected));
    expect(chosenDraft.sources.map((ref) => ref.turn), [
      'turn-3',
      'turn-4',
      'turn-55',
    ]);

    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: MemoryWorkbenchPage(providers: providers, runtime: runtime),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> tap(String label) async {
      final control = find.text(label).last;
      await tester.ensureVisible(control);
      await tester.pumpAndSettle();
      await tester.tap(control);
      await tester.pumpAndSettle();
    }

    await tap('整理');
    await tap('待审核草稿 2 条');
    expect(find.text(selected), findsOneWidget);
    await tap('草稿 2');
    expect(find.text('第 2 条'), findsOneWidget);
    expect(find.text(selected), findsOneWidget);
    expect(find.text(first), findsNothing);
    await tap('查看 3 个对话来源');
    await tap('来源 3');
    expect(find.text('对话原文'), findsOneWidget);
    expect(find.text('压缩前原文'), findsOneWidget);
    expect(find.text('归档记录'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('关闭面板').last);
    await tester.pumpAndSettle();

    await tap('编辑草稿');
    await tester.enterText(find.byType(EditableText), edited);
    await advanceBatch();
    await tap('保存草稿');
    final afterEdit = store.dreamingReview(owner).background.drafts;
    expect(afterEdit.map((item) => item.digest), [
      firstDraft.digest,
      chosenDraft.digest,
      oxDreamingDigest(added),
    ]);
    expect(afterEdit[1].editedText, edited);
    expect(afterEdit[1].sources, chosenDraft.sources);
    await tap('待审核草稿 3 条');
    final row = tester.widget<OxListTile>(
      find.widgetWithText(OxListTile, '草稿 2'),
    );
    expect(row.selected, isTrue);
    expect(row.subtitle, edited);
    await tap('草稿 2');

    await tap('用草稿更新已有记忆');
    await tap(target.content);
    expect(find.text('当前正文 · L3 · 第 1 版'), findsOneWidget);
    expect(
      find.descendant(
        of: find.widgetWithText(OxCard, '拟采用的正文'),
        matching: find.text(edited),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.widgetWithText(OxCard, '来源原文'),
        matching: find.text(selected),
      ),
      findsOneWidget,
    );
    worker.decideDreaming(
      owner,
      worker.dreamingReview(owner),
      oxDreamingDigest(added),
      accept: false,
      background: true,
    );
    await tester.scrollUntilVisible(
      find.text('确认更新为新版本'),
      140,
      scrollable: find.byType(Scrollable).last,
    );
    await tap('确认更新为新版本');
    expect(find.text('L3 · 已保存为第 2 版'), findsOneWidget);
    expect(
      store.dreamingReview(owner).background.drafts.single.digest,
      firstDraft.digest,
    );

    final cold = OxMemoryStore.withStateFile(disk.filePath, disk.loadSync);
    addTearDown(cold.dispose);
    final saved = cold.recordsOf(owner).single;
    expect(saved.id, target.id);
    expect(saved.layer, OxMemoryLayer.l3);
    expect(saved.content, edited);
    expect(saved.version, 2);
    expect(saved.history.single.content, target.content);
    expect(
      saved.dreaming,
      OxDreamingProvenance(chosenDraft.digest, chosenDraft.sources),
    );
    expect(saved.sourceSession, session);
    expect(saved.sourceTurnId, 'turn-3');

    await tap('采用草稿并存为 L2');
    expect(
      store
          .recordsOf(owner)
          .singleWhere((r) => r.layer == OxMemoryLayer.l2)
          .content,
      first,
    );
    await tap('撤销此次保存');
    expect(store.recordsOf(owner).single.toJson(), saved.toJson());
    expect(store.dreamingReview(owner).background.drafts, isEmpty);

    await tap('查看版本');
    expect(find.text('更新前的版本'), findsOneWidget);
    expect(find.text(target.content), findsOneWidget);
    expect(find.text('来源 · 手动登记'), findsOneWidget);
    expect(find.textContaining('L3 · 当前 · 第 2 版'), findsOneWidget);
    await tap('核对 3 个整理来源');
    final archived = find.widgetWithText(OxListTile, 'L0 · 归档记录').last;
    expect(tester.widget<OxListTile>(archived).subtitle, '与审核时一致 · turn-55');
    await tap('L0 · 归档记录');
    expect(find.text('压缩前原文'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('关闭面板').last);
    await tester.pumpAndSettle();
    await tap('回退此更新');
    expect(store.recordsOf(owner).single.version, 2);
    await tap('确认回退');
    final reverted = cold.readCurrentRecords(owner).single;
    expect(reverted.id, target.id);
    expect(reverted.layer, OxMemoryLayer.l3);
    expect(reverted.version, 3);
    expect(reverted.recallPaused, isTrue);
    expect(reverted.content, target.content);
    expect(reverted.sourceSession, target.sourceSession);
    expect(reverted.dreaming, isNull);
    expect(reverted.history.last, saved.currentVersion);
    expect(find.text('回退此更新'), findsNothing);
    await tester.ensureVisible(find.byType(DropdownButton<int>));
    await tester.tap(find.byType(DropdownButton<int>));
    await tester.pumpAndSettle();
    await tap('第 2 版 · ${saved.updatedAt}');
    await tap('核对第 2 版的 3 个来源');
    await tap('L0 · 归档记录');
    expect(find.text('压缩前原文'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('晋级 L3 后可从来源待核对采用新原文，旧版保留原归因', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 850);
    addTearDown(tester.view.reset);
    final root = Directory.systemTemp.createTempSync('ox-dreaming-new-source-');
    addTearDown(() => root.deleteSync(recursive: true));
    final disk = OxPersistenceService(filePath: '${root.path}/state.json');
    final providers = OxAppProviders(persistence: disk)
      ..restoreFromDisk()
      ..ensureBuiltinTools();
    addTearDown(providers.dispose);
    providers.toolRegistry.setPolicy('memory_search', OxToolPolicy.auto);
    const agent = OxAgentSummary(id: 'ox', name: '目录员');
    providers.upsertAgent(agent);
    providers.upsertAgent(const OxAgentSummary(id: 'other', name: '园艺员'));
    final runtime = OxChatRuntimeController(
      persistence: disk,
      appProviders: providers,
      seedInitialDemo: false,
    );
    addTearDown(runtime.dispose);
    final store = providers.memoryStore;
    const oldText = '周五在库房核对目录。';
    const newText = '周三在阅览室核对目录。';
    const nearText = '周三在阅览室核对目录！';
    const draft = '目录在每周三于阅览室复核。';
    runtime.createSession('旧目录对话', agentId: agent.id);
    final oldSession = runtime.activeSessionId;
    runtime.messages.addAll([
      for (final turn in ['old-a', 'old-b', 'old-c'])
        OxChatMessage(id: turn, isUser: true, text: oldText),
    ]);
    final prepare = providers.captureTurnPrompt(agent);
    String prompt() => prepare(agent, 'chat', const []).hostText;

    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: Builder(
            builder: (context) => MemoryWorkbenchPage(
              providers: providers,
              runtime: runtime,
              onOpenSource: (row) => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (page) => MemorySourcePage(
                    providers: providers,
                    runtime: runtime,
                    agentId: row.agentId,
                    libraryAgentId: row.agentId,
                    memoryId: row.id,
                    layer: row.layer.key,
                    onOpenVersions: (current) => MemoryDiffPage.showRecord(
                      page,
                      providers,
                      current,
                      libraryAgentId: current.agentId,
                      runtime: runtime,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      final control = find.text(label).last;
      await tester.ensureVisible(control);
      await tester.pumpAndSettle();
      await tester.tap(control);
      await tester.pumpAndSettle();
    }

    await tap('整理');
    await tap('开始整理');
    await tap('确认存为 L2');
    final note = store.recordsOf(agent.id).single;
    expect(note.layer, OxMemoryLayer.l2);
    await tap('记忆库');
    await tap('L2 (1)');
    await tap(oldText);
    await tap('L3');
    await tap('保存');
    final core = store.recordsOf(agent.id).single;
    expect(core.layer, OxMemoryLayer.l3);
    expect(core.id, note.id);
    expect(core.version, note.version);
    expect(core.content, note.content);
    expect(core.dreaming, note.dreaming);
    expect(prompt(), contains('- $oldText'));
    readCore() => providers.toolExecutor.execute(
      callId: 'read-core',
      toolName: 'memory_search',
      arguments: {'record_id': core.id, 'layer': core.layer.key},
      context: (agentId: agent.id, sessionId: runtime.activeSessionId),
    );
    expect((await readCore()).output, contains(oldText));

    runtime.editMessage('old-a', '旧目录已停用。');
    runtime.deleteMessage('old-b');
    runtime.deleteMessage('old-c');
    runtime.createSession('现行目录对话', agentId: agent.id);
    final newSession = runtime.activeSessionId;
    runtime.messages.addAll([
      OxChatMessage(id: 'new-a', isUser: true, text: newText),
      OxChatMessage(id: 'new-b', isUser: true, text: newText),
      OxChatMessage(id: 'new-c', isUser: true, text: nearText),
    ]);
    for (final turn in ['other-a', 'other-b', 'other-c']) {
      store.appendL0(
        agentId: 'other',
        turnId: turn,
        sourceSession: 'other-session',
        content: newText,
      );
    }
    expect(prompt(), isNot(contains('- $oldText')));
    expect(prompt(), isNot(contains('- $newText')));
    expect((await readCore()).ok, isFalse);
    await tester.pumpAndSettle();
    await tap('来源待核对 (1)');
    await tap(oldText);
    await tap('复核并修订记忆');
    final sourceField = find.descendant(
      of: find.widgetWithText(OxTextField, '新来源原文'),
      matching: find.byType(TextField),
    );
    await tester.enterText(sourceField, newText);
    await tester.pumpAndSettle();
    await tap('查找来源');
    expect(find.text('当前来源不足 3 个正文一致的独立轮次。'), findsOneWidget);
    expect(find.text('确认修订为新版本'), findsNothing);

    runtime.editMessage('new-c', newText);
    await tester.pumpAndSettle();
    await tap('查找来源');
    await tap(newText);
    expect(find.text('当前来源原文'), findsOneWidget);
    await tap('核对 3 个整理来源');
    expect(find.text('L0 · $newSession · new-c'), findsOneWidget);
    await tap('收起整理来源');
    final bodyField = find.descendant(
      of: find.widgetWithText(OxTextField, '修订正文'),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(bodyField).controller!.text, newText);
    await tester.enterText(bodyField, draft);
    runtime.editMessage('new-c', nearText);
    await tester.pumpAndSettle();
    await tap('确认修订为新版本');
    expect(find.text('选中的来源已变化。请重新核对。'), findsOneWidget);
    expect(
      store.recordsOf(agent.id).single.currentVersion,
      core.currentVersion,
    );
    expect(tester.widget<TextField>(bodyField).controller!.text, draft);
    expect(prompt(), isNot(contains('- $draft')));

    runtime.messages.add(
      OxChatMessage(id: 'new-d', isUser: true, text: newText),
    );
    expect(runtime.compactLocalSessionHistory(keepRecent: 3).ok, isTrue);
    await tester.pumpAndSettle();
    await tap('重新核对来源');
    expect(tester.widget<TextField>(sourceField).controller!.text, newText);
    await tap(newText);
    expect(tester.widget<TextField>(bodyField).controller!.text, draft);
    await tap('确认修订为新版本');
    final cold = OxMemoryStore.withStateFile(disk.filePath, disk.loadSync);
    addTearDown(cold.dispose);
    final saved = cold.recordsOf(agent.id).single;
    expect(saved.layer, OxMemoryLayer.l3);
    expect(saved.id, core.id);
    expect(saved.version, core.version + 1);
    expect(saved.content, draft);
    expect(saved.history.single, core.currentVersion);
    expect(saved.history.single.sourceSession, oldSession);
    expect(saved.sourceSession, newSession);
    expect(saved.dreaming!.digest, oxDreamingDigest(newText));
    expect(saved.dreaming!.sources.map((ref) => ref.turn).toSet(), {
      'new-a',
      'new-b',
      'new-d',
    });
    expect(store.search(agent.id, '周五在库房'), isEmpty);
    expect(store.search(agent.id, '每周三于阅览室').single.id, saved.id);
    expect(prompt(), contains('- $draft'));
    expect(prompt(), isNot(contains('- $oldText')));
    expect((await readCore()).output, contains(draft));

    await tap('核对 3 个整理来源');
    expect(find.text('L0 · 现行目录对话'), findsNWidgets(3));
    await tap('与审核时一致 · new-a');
    expect(find.text('压缩前原文'), findsOneWidget);
    expect(find.text(newText), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('关闭面板').last);
    await tester.pumpAndSettle();
    await tap('与审核时一致 · new-d');
    expect(find.text('与审核时一致'), findsOneWidget);
    expect(find.text(newText), findsOneWidget);
    runtime.editMessage('new-d', nearText);
    await tester.pumpAndSettle();
    expect(find.text('原文已更改'), findsOneWidget);
    expect(find.text(nearText), findsOneWidget);
    expect(find.text(newText), findsNothing);
    expect(prompt(), isNot(contains('- $draft')));
    runtime.deleteMessage('new-d');
    await tester.pumpAndSettle();
    expect(find.text('这条来源当前不可用。'), findsOneWidget);
    expect(find.text(nearText), findsNothing);
    await tester.tap(find.bySemanticsLabel('关闭面板').last);
    await tester.pumpAndSettle();
    expect(find.text('来源当前不可用 · new-d'), findsOneWidget);
    await tap('收起整理来源');
    await tap('查看版本');
    await tap('核对第 ${core.version} 版的 3 个来源');
    expect(find.text('原文已更改 · old-a'), findsOneWidget);
    expect(find.text('来源当前不可用 · old-b'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
