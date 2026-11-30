import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/memory/ox_harness_memory.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/memory/memory_source_page.dart';
import 'package:orionekox/features/memory/memory_workbench_page.dart';
import 'memory_editor_finders.dart';

void main() {
  late Directory dir;
  late OxPersistenceService disk;
  late OxAppProviders providers;
  late OxChatRuntimeController chat;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('message_memory_');
    disk = OxPersistenceService(filePath: '${dir.path}/state.json');
    providers = OxAppProviders(persistence: disk);
    providers.upsertAgent(const OxAgentSummary(id: 'library', name: '资料室'));
    chat = OxChatRuntimeController(
      appProviders: providers,
      persistence: disk,
      seedInitialDemo: false,
    );
    chat.createSession('图书归档', agentId: 'library');
    chat.messages.add(
      OxChatMessage(id: 'turn', isUser: true, text: '请将图册放到书架。'),
    );
  });
  tearDown(() {
    chat.dispose();
    providers.dispose();
    dir.deleteSync(recursive: true);
  });

  testWidgets('记忆库按 Agent 显示来源对话标题与本地日期', (tester) async {
    final original = chat.activeSessionId;
    providers.upsertAgent(const OxAgentSummary(id: 'garden', name: '园艺'));
    chat.createSession('花园笔记', agentId: 'garden');
    final other = chat.activeSessionId;
    chat.switchSession(original);
    for (final source in [original, other]) {
      providers.memoryStore.upsert(OxMemoryRecord(
        id: source, agentId: 'library', layer: OxMemoryLayer.l1,
        content: '索引条目', sourceSession: source, updatedAt: '2025-02-10T05:15:00Z',
      ));
    }
    await tester.pumpWidget(MaterialApp(
      home: MemoryWorkbenchPage(providers: providers, chatTitles: chat.memoryChatTitles),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('图书归档'), findsOneWidget);
    expect(find.textContaining('花园笔记'), findsNothing);
    expect(find.textContaining('原会话未找到'), findsOneWidget);
    expect(find.textContaining('T05:15:00Z'), findsNothing);
  });

  Future<void> openMessageActions(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatWorkbenchPage(providers: providers, runtime: chat),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.longPress(find.text('请将图册放到书架。', findRichText: true));
    await tester.pumpAndSettle();
  }

  Future<void> openEditor(WidgetTester tester) async {
    await openMessageActions(tester);
    await tester.tap(find.text('存为记忆'));
    await tester.pumpAndSettle();
  }

  const entry = OxMemoryRecord(
    id: 'edition',
    agentId: 'library',
    layer: OxMemoryLayer.l2,
    content: '藏书初版',
  );

  Future<void> selectCorrection(WidgetTester tester, String target) async {
    await tester.tap(find.text('用消息校订记忆'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(target));
    await tester.pumpAndSettle();
  }

  Future<void> confirmCorrection(WidgetTester tester) async {
    await tester.tap(find.text('确认校订为新版本'));
    await tester.pumpAndSettle();
  }

  Future<void> editLibrary(WidgetTester tester) async {
    providers.memoryStore.upsert(entry);
    await tester.pumpWidget(
      MaterialApp(home: MemoryWorkbenchPage(providers: providers)),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(entry.content));
    await tester.tap(find.text(entry.content));
    await tester.pumpAndSettle();
  }

  testWidgets('L3 预算对应当前 Agent 的可用来源，选择层级后再显示用途', (tester) async {
    for (final record in [
      entry.copyWith(layer: OxMemoryLayer.l3, content: '甲乙丙'),
      entry.copyWith(id: 'missing', layer: OxMemoryLayer.l3,
          content: '已删来源', sourceSession: chat.activeSessionId, sourceTurnId: 'removed'),
    ]) {
      providers.memoryStore.upsert(record);
    }
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(1.6)),
        child: child!,
      ),
      home: MemoryWorkbenchPage(
        providers: providers, sourceAvailable: chat.memorySourceAvailable,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('常驻预算'), findsNothing);
    await tester.tap(find.text('L3 (2)'));
    await tester.pumpAndSettle();
    expect(find.text('1 条 · 约 3 token'), findsOneWidget);
    expect(find.text('常驻预算'), findsOneWidget);
    await tester.tap(find.text('甲乙丙'));
    await tester.pumpAndSettle();
    expect(find.text('常驻核心 · 随此 Agent 的 API 对话发送'), findsOneWidget);
    await tester.tap(find.text('L2'));
    await tester.pumpAndSettle();
    expect(find.text('常驻核心 · 随此 Agent 的 API 对话发送'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('打开记忆后原 Agent 被归档，保存和删除均保留原资料', (tester) async {
    await editLibrary(tester);
    await tester.enterText(memoryEditorBody, '本次草稿');
    providers.upsertAgent(const OxAgentSummary(id: 'garden', name: '园艺'));
    providers.setAgent('garden');
    await tester.pumpAndSettle();
    expect(find.text('保存到「资料室」'), findsOneWidget);
    await providers.saveAgent(
      providers.activeAgentById('library')!.copyWith(archived: true),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(
      providers.memoryStore.recordsOf('library').single.content,
      entry.content,
    );
    expect(providers.memoryStore.recordsOf('garden'), isEmpty);
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(
      providers.memoryStore.recordsOf('library').single.content,
      entry.content,
    );
  });

  testWidgets('陈旧的删除操作不会移除另一编辑器已保存的新正文', (tester) async {
    await editLibrary(tester);
    providers.memoryStore.upsert(
      entry.copyWith(content: '已核准的新版'),
      replacing: entry,
    );
    providers.notifyMemoryChanged();
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    final cold = OxMemoryStore.withStateFile(disk.filePath, disk.loadSync);
    addTearDown(cold.dispose);
    expect(cold.recordsOf('library').single.content, '已核准的新版');
    expect(find.textContaining('这条记忆已在别处更新'), findsOneWidget);
    expect(find.text('加载最新'), findsOneWidget);
  });

  testWidgets('消息校订替换当前记忆，重建索引与压缩后仍可核对来源', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 740);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final store = providers.memoryStore;
    final session = chat.activeSessionId;
    const older = '馆藏索引 amber';
    const revised = '馆藏索引 indigo';
    const source = '请将图册放到书架。';
    final original = entry.copyWith(
      content: older,
      sourceSession: '旧版目录',
      section: OxMemorySection.current,
    );
    store.upsert(original);
    store.upsert(
      entry.copyWith(id: 'summary', layer: OxMemoryLayer.l1, content: '会话摘要'),
    );
    store.upsert(entry.copyWith(agentId: 'ox', content: '另一助手的藏书'));
    await openMessageActions(tester);
    await tester.tap(find.text('用消息校订记忆'));
    await tester.pumpAndSettle();
    expect(find.text('会话摘要'), findsNothing);
    expect(find.text('另一助手的藏书'), findsNothing);
    await tester.enterText(find.byType(TextField).last, 'edition');
    await tester.pumpAndSettle();
    await tester.tap(find.text(older));
    await tester.pumpAndSettle();
    expect(find.text('已保存正文 · L2 · 第 1 版'), findsOneWidget);
    expect(tester.widget<TextField>(memoryEditorBody).controller!.text, source);
    await tester.enterText(memoryEditorBody, revised);
    expect(store.search('library', 'amber').single.id, entry.id);
    await confirmCorrection(tester);

    final reloaded = OxMemoryStore.withStateFile(disk.filePath, disk.loadSync);
    addTearDown(reloaded.dispose);
    final saved = reloaded
        .recordsOf('library')
        .where((row) => row.isLongTerm)
        .single;
    expect(saved.id, original.id);
    expect(saved.section, OxMemorySection.current);
    expect(saved.content, revised);
    expect(saved.version, 2);
    expect(saved.history.single, original.currentVersion);
    expect(saved.sourceSession, session);
    expect(saved.sourceTurnId, 'turn');
    expect(
      saved.sourceMessageDigest,
      OxMemoryRecord.digestSourceMessage(source),
    );
    expect(
      File(reloaded.markdownPath!).readAsStringSync(),
      isNot(contains(source)),
    );
    expect(reloaded.search('library', 'amber'), isEmpty);
    expect(reloaded.search('library', 'indigo').single.id, entry.id);

    List<String> shared() => OxHarnessMemory.select(
      agentId: 'library',
      sessionId: session,
      scope: OxHarnessMemoryScope.session,
      query: 'indigo',
      records: [saved],
      allowedTurns: {
        session: {'turn'},
      },
      conversationText: {},
      provenanceAvailable: chat.memorySourceCheck('library', [saved]),
    ).excerpts.map((item) => item.content).toList();

    expect(shared(), [revised]);
    await tester.pumpWidget(
      MaterialApp(
        home: MemorySourcePage(
          providers: providers,
          runtime: chat,
          agentId: 'library',
          memoryId: saved.id,
          layer: 'L2',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('阅读来源消息'), findsOneWidget);
    chat.editMessage('turn', '图册改放在阅览室。');
    await tester.pumpAndSettle();
    expect(shared(), isEmpty);
    expect(find.text('阅读来源消息'), findsNothing);
    expect(find.text('当前关联消息无法核对，记忆暂不参与召回。'), findsOneWidget);
    expect(find.text('图册改放在阅览室。'), findsNothing);

    chat.editMessage('turn', source);
    chat.messages.addAll([
      for (var index = 0; index < 4; index++)
        OxChatMessage(
          id: 'catalog-$index',
          isUser: index.isEven,
          text: '第 $index 次盘点。',
        ),
    ]);
    expect(chat.compactLocalSessionHistory(keepRecent: 2).ok, isTrue);
    await tester.pumpAndSettle();
    final read = find.text('阅读压缩前原文');
    expect(read, findsOneWidget);
    expect(shared(), [revised]);
    await tester.ensureVisible(read);
    await tester.tap(read);
    await tester.pumpAndSettle();
    expect(find.text(source, findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('校订遇到磁盘并发更新时保留草稿，并以最新版本继续', (tester) async {
    final store = providers.memoryStore;
    store.upsert(entry);
    await openMessageActions(tester);
    await selectCorrection(tester, entry.content);
    const draft = '本次核对的馆藏位置';
    await tester.enterText(memoryEditorBody, draft);
    final other = OxMemoryStore.withStateFile(disk.filePath, disk.loadSync);
    addTearDown(other.dispose);
    const newBody = '另一处核对的馆藏位置';
    other.saveNote(entry.copyWith(content: newBody), replacing: entry);
    await confirmCorrection(tester);
    expect(store.recordsOf('library').single.content, newBody);
    expect(tester.widget<TextField>(memoryEditorBody).controller!.text, draft);
    final latest = find.text('核对最新版本');
    await tester.ensureVisible(latest);
    await tester.tap(latest);
    await tester.pumpAndSettle();
    expect(find.text('已保存正文 · L2 · 第 2 版'), findsOneWidget);
    expect(tester.widget<TextField>(memoryEditorBody).controller!.text, draft);
    await confirmCorrection(tester);
    final saved = store.recordsOf('library').single;
    expect(saved.content, draft);
    expect(saved.version, 3);
    expect(saved.history.last.content, newBody);
  });

  for (final switchAgent in [false, true]) {
    testWidgets('确认前${switchAgent ? '切换 Agent' : '修改原消息'}时保留校订草稿', (tester) async {
      final store = providers.memoryStore;
      store.upsert(entry);
      await openMessageActions(tester);
      await selectCorrection(tester, entry.content);
      const draft = '已核对的正文';
      await tester.enterText(memoryEditorBody, draft);
      if (switchAgent) {
        providers.setAgent('ox');
      } else {
        chat.editMessage('turn', '正在核对图册。');
      }
      await tester.pumpAndSettle();
      await confirmCorrection(tester);
      expect(
        store.recordsOf('library').single.currentVersion,
        entry.currentVersion,
      );
      expect(store.recordsOf('ox'), isEmpty);
      expect(tester.widget<TextField>(memoryEditorBody).controller!.text, draft);
      expect(find.text(switchAgent
        ? '来源会话或 Agent 已变更。请重新打开消息。'
        : '来源消息已更改。请重新打开消息核对。'), findsOneWidget);
    });
  }

  testWidgets('校订保留层级、分类和召回暂停，常驻预算独立生效', (tester) async {
    expect(await providers.saveCoreMemoryBudget('library', 2000), isTrue);
    final store = providers.memoryStore;
    final original = entry.copyWith(
      layer: OxMemoryLayer.l3,
      section: OxMemorySection.aboutAgent,
      recallPaused: true,
    );
    store.upsert(original);
    await openMessageActions(tester);
    await selectCorrection(tester, original.content);
    await tester.enterText(memoryEditorBody, '藏' * 2001);
    await confirmCorrection(tester);
    final saved = store.recordsOf('library').single;
    expect(saved.id, original.id);
    expect(saved.layer, OxMemoryLayer.l3);
    expect(saved.recallPaused, isTrue);
    expect(saved.section, original.section);
    expect(saved.history.single, original.currentVersion);
  });

  testWidgets('用户确认的正文和来源在重新读取后保留，重复保存复用同条记忆', (tester) async {
    final session = chat.activeSessionId;
    await openEditor(tester);
    expect(providers.memoryStore.recordsOf('library'), isEmpty);
    await tester.enterText(find.byType(TextField).last, '图册在书架上');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    await openEditor(tester);
    expect(
      tester.widget<TextField>(find.byType(TextField).last).controller!.text,
      '图册在书架上',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    final reloaded = OxMemoryStore.withStateFile(disk.filePath, disk.loadSync);
    addTearDown(reloaded.dispose);
    final record = reloaded.recordsOf('library').single;
    expect(record.content, '图册在书架上');
    expect(record.layer, OxMemoryLayer.l2);
    expect(record.sourceSession, session);
    expect(record.sourceTurnId, 'turn');

    Future<void> showSource() async {
      await tester.pumpWidget(
        MaterialApp(
          home: MemorySourcePage(
            providers: providers,
            runtime: chat,
            agentId: record.agentId,
            memoryId: record.id,
            layer: record.layer.key,
            onOpenMessage: (_, _, _) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await showSource();
    expect(find.text('定位来源消息'), findsOneWidget);
    chat.deleteMessage('turn');
    await tester.pumpAndSettle();
    expect(find.text('定位来源消息'), findsNothing);
    expect(find.text('图册在书架上'), findsOneWidget);
    expect(find.text('请将图册放到书架。'), findsNothing);
  });

  testWidgets('分段回复的快捷复制、菜单复制与记忆草稿使用已经显示的正文', (tester) async {
    const shown = '先登记索引。';
    const later = '再取第二本。';
    const whole = '$shown  $later';
    final now = DateTime.now().millisecondsSinceEpoch;
    final reply = OxChatMessage(id: 'answer', isUser: false, text: whole,
        replySegments: [OxReplySegment(shown, now - 10), OxReplySegment(later, now + 60000)]);
    chat.messages.add(reply);
    final clipboard = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clipboard.add(call.arguments['text'] as String);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ChatWorkbenchPage(providers: providers, runtime: chat))));
    await tester.pumpAndSettle();
    final first = find.text(shown, findRichText: true);
    expect(first, findsOneWidget);
    expect(find.text(later, findRichText: true), findsNothing);
    final select = find.bySemanticsLabel('选择文本');
    await tester.tap(select);
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制全文'));
    await tester.pumpAndSettle();
    expect(clipboard, [shown]);
    await tester.tap(find.bySemanticsLabel('关闭面板'));
    await tester.pumpAndSettle();
    final more = find.byWidgetPredicate(
      (widget) => widget is Tooltip && widget.message == '更多',
    );
    await tester.ensureVisible(more);
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制已显示内容'));
    await tester.pumpAndSettle();
    expect(clipboard, [shown, shown]);
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.text('用消息校订记忆'), findsNothing);
    await tester.tap(find.text('存为记忆'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(memoryEditorBody).controller!.text, shown);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    final record = providers.memoryStore.recordsOf('library').single;
    expect(record.content, shown);
    expect(record.sourceTurnId, reply.id);
    await tester.pumpWidget(MaterialApp(home: MemorySourcePage(providers: providers, runtime: chat,
        agentId: record.agentId, memoryId: record.id, layer: record.layer.key)));
    await tester.pumpAndSettle();
    expect(find.textContaining(later, findRichText: true), findsNothing);
    reply.replySegments = [OxReplySegment(shown, now - 10), OxReplySegment(later, now - 1)];
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ChatWorkbenchPage(providers: providers, runtime: chat))));
    await tester.pumpAndSettle();
    await tester.tap(select);
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制全文'));
    await tester.pumpAndSettle();
    expect(clipboard.last, whole);
    expect(record.content, shown);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('同一助手的两段会话可以分别保存同编号消息', (tester) async {
    final first = chat.activeSessionId;
    await openEditor(tester);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    chat.createSession('新书到货', agentId: 'library');
    final second = chat.activeSessionId;
    chat.messages.add(
      OxChatMessage(id: 'turn', isUser: true, text: '请将图册放到书架。'),
    );
    await openEditor(tester);
    await tester.enterText(find.byType(TextField).last, '第二段会话的记录');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    final rows = providers.memoryStore.recordsOf('library');
    expect(
      rows.map((row) => row.sourceSession),
      unorderedEquals([first, second]),
    );
    expect(rows.map((row) => row.id).toSet(), hasLength(2));
    expect(
      rows.singleWhere((row) => row.sourceSession == first).content,
      '请将图册放到书架。',
    );
  });

  test('两个编辑器创建同条消息记忆时保留先保存的正文', () {
    final later = OxMemoryStore.withStateFile(disk.filePath, disk.loadSync);
    addTearDown(later.dispose);
    const target = OxMemoryRecord(
      agentId: 'library',
      id: 'memo',
      layer: OxMemoryLayer.l2,
      sourceSession: 's',
      sourceTurnId: 'turn',
      content: '第一份确认内容',
    );
    expect(later.recordsOf('library'), isEmpty);
    providers.memoryStore.upsert(target, createOnly: true);
    expect(
      () => later.upsert(target.copyWith(content: '第二份草稿'), createOnly: true),
      throwsA(isA<OxMemoryStorageException>()),
    );
    expect(later.recordsOf('library').single.content, '第一份确认内容');
  });

  for (final action in ['切换助手', '归档助手', '改变会话归属', '删除原消息']) {
    testWidgets('编辑消息记忆时$action 后保留原归属', (tester) async {
      await openEditor(tester);
      switch (action) {
        case '切换助手':
          providers.setAgent('ox');
        case '归档助手':
          providers.upsertAgent(
            providers.currentAgent.copyWith(archived: true),
          );
        case '改变会话归属':
          chat.updateActiveSessionBinding(agentId: 'ox');
        case '删除原消息':
          chat.deleteMessage('turn');
      }
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(providers.memoryStore.allRecords, isEmpty);
      expect(
        find.textContaining(action == '删除原消息' ? '来源消息已删除' : '来源会话或 Agent 已变更'),
        findsOneWidget,
      );
    });
  }

  test('两个会话复用同一轮次标识时，原文按会话回查', () {
    final store = providers.memoryStore;
    OxMemoryRecord append(String session, String text) => store.appendL0(
      agentId: 'library',
      sourceSession: session,
      turnId: 'turn',
      content: text,
    );
    final first = append('one', '第一架');
    final second = append('two', '第二架');
    expect(first.id, isNot(second.id));
    expect(append('one', '重试').content, '第一架');
    expect(append('two', '重试').content, '第二架');
    expect(store.findL0('library', 'turn'), isNull);
    expect(
      store.findL0('library', 'turn', sourceSession: 'two')?.content,
      '第二架',
    );
    expect(store.findL0('other', 'turn', sourceSession: 'two'), isNull);
    expect(store.search('library', '第二架').single.id, second.id);
    final restored = OxMemoryStore.withStateFile(disk.filePath, disk.loadSync);
    addTearDown(restored.dispose);
    expect(restored.sourceOf('library', second)?.content, '第二架');
  });
}
