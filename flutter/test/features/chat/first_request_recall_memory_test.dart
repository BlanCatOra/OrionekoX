import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_prompt_profiles.dart';
import 'package:orionekox/core/services/memory/ox_core_memory_receipt.dart';
import 'package:orionekox/core/services/memory/ox_harness_memory.dart';
import 'package:orionekox/core/services/memory/ox_memory_record.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/message_detail_page.dart';
import 'package:orionekox/features/chat/widgets/first_request_memory.dart';

void main() {
  const owner = 'recall-reader';
  const recallTitle = '首次请求相关记忆';
  const coreTitle = '首次请求常驻记忆';
  const sentExcerpt = '发送时 v1 · 预算节选';
  const settings = OxPromptProfiles(
    enabled: true,
    includeRecall: true,
    profiles: [
      OxPromptProfile(
        id: 'catalog',
        name: '馆藏',
        memoryBinding: 'query',
        blocks: [OxProfileBlock(key: 'memory_top', content: '')],
      ),
    ],
  );
  const fact = OxMemoryRecord(
    id: 'fact-reference-long-0123456789',
    layer: OxMemoryLayer.l1,
    agentId: owner,
    content: '展品清单已核对。库房温度仍需复查。',
  );
  const preference = OxMemoryRecord(
    id: 'stable-preference',
    layer: OxMemoryLayer.l2,
    agentId: owner,
    content: '优先按展厅分组。',
    recallPaused: true,
  );
  const unavailable = OxMemoryRecord(
    id: 'missing-origin',
    layer: OxMemoryLayer.l1,
    agentId: owner,
    sourceSession: 's_removed_source',
    sourceTurnId: 'removed-message',
    content: '来源已移除的正文',
  );
  const core = OxMemoryRecord(
    id: 'core-record',
    layer: OxMemoryLayer.l3,
    agentId: owner,
    content: '长期维护展品清单。',
  );

  late OxAppProviders providers;
  late OxChatRuntimeController runtime;

  setUp(() {
    providers = OxAppProviders()..ensureBuiltinTools();
    providers.upsertAgent(
      const OxAgentSummary(id: owner, name: '记录员', promptProfiles: settings),
    );
    runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    runtime.updateActiveSessionBinding(agentId: owner);
    for (final row in [fact, preference, unavailable, core]) {
      providers.memoryStore.upsert(row);
    }
  });

  tearDown(() {
    runtime.dispose();
    providers.dispose();
  });

  Map<String, Object> source(OxMemoryRecord row, {bool excerpt = false}) => {
    'id': row.id,
    'layer': row.layer.key,
    'version': row.version,
    'sha256': OxCoreMemorySource.fingerprint(row.content),
    if (excerpt) 'excerpt': true,
  };

  OxChatMessage restoredReply({
    bool withCore = false,
    bool withRelated = false,
  }) {
    final message = OxChatMessage(
      id: withRelated ? 'related-memory-reply' : 'legacy-reply',
      isUser: false,
      text: withRelated ? '已整理展品清单。' : '这是旧消息。',
    );
    return OxChatMessage.fromJson({
      ...message.toJson(),
      if (withRelated)
        'firstRecallMemory': {
          'owner': owner,
          'records': [
            source(fact, excerpt: true),
            source(preference),
            source(unavailable),
          ],
          'uncertain': true,
        },
      if (withCore)
        'firstCoreMemory': {
          'owner': owner,
          'records': [source(core)],
        },
    });
  }

  Future<void> mount(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.textScaleFactorTestValue = 1.65;
    addTearDown(dispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      OxMotionScope(
        config: const OxMotionConfig(reduceMotion: true),
        child: OxThemeHost(
          controller: providers.themeController,
          child: MaterialApp(
            home: Material(type: MaterialType.transparency, child: page),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> expand(WidgetTester tester, String title) async {
    final tile = find.text(title);
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pumpAndSettle();
  }

  testWidgets('聊天详情浮层用实际回执核对当前正文和发送版本', (tester) async {
    final reply = restoredReply(withCore: true, withRelated: true);
    expect(reply.firstRecallMemory?.sources, hasLength(3));
    runtime.messages.add(reply);
    await mount(
      tester,
      ChatWorkbenchPage(
        providers: providers,
        runtime: runtime,
        showTopBar: false,
      ),
    );

    await tester.longPress(find.text(reply.text, findRichText: true));
    await tester.pumpAndSettle();
    final action = find.text('查看消息详情');
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.text(fact.content), findsNothing);
    expect(find.text(core.content), findsNothing);
    await expand(tester, recallTitle);
    expect(find.text(sentExcerpt), findsOneWidget);
    expect(find.text('发送时节选无法核对。'), findsOneWidget);
    expect(find.bySemanticsLabel('发送时版本 1，按预算节选'), findsOneWidget);
    expect(find.text('当前正文'), findsNWidgets(2));
    expect(find.text(fact.content), findsOneWidget);
    expect(find.text(core.content), findsNothing);
    expect(find.text('部分相关记忆在预处理后无法确认来源。'), findsOneWidget);

    const revised = '当前库房温度已复查。清单已更新。';
    const revisedPreference = '优先按展厅和展柜分组。';
    providers.memoryStore.upsert(fact.copyWith(content: revised));
    providers.memoryStore.upsert(
      preference.copyWith(content: revisedPreference),
    );
    providers.notifyMemoryChanged();
    await tester.pumpAndSettle();
    expect(find.text('已编辑'), findsOneWidget);
    expect(find.text(sentExcerpt), findsOneWidget);
    expect(find.text('当前 v1'), findsOneWidget);
    expect(find.text('当前 v2'), findsOneWidget);
    expect(find.text(revised), findsOneWidget);
    expect(find.text(fact.content), findsNothing);
    expect(find.text('已暂停召回'), findsOneWidget);
    expect(find.text(revisedPreference), findsOneWidget);
    expect(find.text('来源不可用'), findsOneWidget);
    expect(find.text(unavailable.content), findsNothing);
    await expand(tester, '查看发送时版本');
    expect(find.text('发送时正文'), findsOneWidget);
    expect(find.text(preference.content), findsOneWidget);
    expect(find.text('旧回执仅含正文校验。'), findsOneWidget);
    providers.upsertAgent(
      providers.activeAgentById(owner)!.copyWith(
        promptProfiles: settings.change(includeRecall: false),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('当前无法查看相关记忆。'), findsOneWidget);
    expect(find.text(preference.content), findsNothing);
    expect(find.text(revisedPreference), findsNothing);
    await expand(tester, coreTitle);
    expect(find.text('L3 · 常驻核心'), findsOneWidget);
    expect(find.text(core.content), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('独立消息详情页显示相关记忆，旧消息保留原展示', (tester) async {
    final related = restoredReply(withRelated: true);
    final legacy = restoredReply(withCore: true);
    final plain = OxChatMessage(
      id: 'plain-reply',
      isUser: false,
      text: '没有回执的旧回复。',
    );
    runtime.messages.addAll([related, legacy, plain]);
    await mount(
      tester,
      MessageDetailPage(runtime: runtime, messageId: related.id),
    );
    expect(find.text(coreTitle), findsNothing);
    await expand(tester, recallTitle);
    expect(find.text(sentExcerpt), findsOneWidget);
    expect(find.text('L1 · 会话摘要'), findsNWidgets(2));
    expect(find.text('L2 · 结构化记忆'), findsOneWidget);
    expect(find.text(fact.content), findsOneWidget);
    expect(tester.takeException(), isNull);

    await mount(
      tester,
      MessageDetailPage(runtime: runtime, messageId: legacy.id),
    );
    expect(find.text(recallTitle), findsNothing);
    await expand(tester, coreTitle);
    expect(find.text(core.content), findsOneWidget);
    await mount(
      tester,
      MessageDetailPage(runtime: runtime, messageId: plain.id),
    );
    expect(find.byType(FirstRequestMemory), findsNothing);
    expect(find.text(plain.text), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('聊天回执在编辑后回到发送时的确切归档消息', (tester) async {
    runtime.createSession('入库登记', agentId: owner);
    final originalSession = runtime.activeSessionId;
    const messageId = 'catalog-note';
    const body = '北侧展厅的索引已入册。';
    runtime.messages.addAll([
      OxChatMessage(id: messageId, isUser: true, text: body),
      OxChatMessage(id: 'confirmation', isUser: false, text: '已收到索引。'),
      OxChatMessage(id: 'follow-up', isUser: true, text: '请登记下一册。'),
    ]);
    expect(runtime.compactLocalSessionHistory(keepRecent: 2).ok, isTrue);
    runtime.createSession('索引复查', agentId: owner);
    final replySession = runtime.activeSessionId;
    const otherBody = '南侧展厅的索引待更新。';
    runtime.messages.add(
      OxChatMessage(id: messageId, isUser: true, text: otherBody),
    );

    final note = preference.copyWith(
      id: 'archived-reference',
      sourceSession: originalSession,
      sourceTurnId: messageId,
      recallPaused: false,
    );
    final store = providers.memoryStore;
    store.upsert(note);
    final reply = OxChatMessage.fromJson({
      ...OxChatMessage(
        id: 'catalog-reply',
        isUser: false,
        text: '已完成复查。',
      ).toJson(),
      'firstRecallMemory': {
        'owner': owner,
        'records': [OxCoreMemorySource.capture(note).toJson()],
      },
    });
    runtime.messages.add(reply);
    store.saveNote(
      note.copyWith(content: '按当前展厅重排索引。', sourceSession: replySession),
      replacing: note,
    );

    await mount(
      tester,
      ChatWorkbenchPage(providers: providers, runtime: runtime),
    );
    await tester.longPress(find.text(reply.text, findRichText: true));
    await tester.pumpAndSettle();
    await expand(tester, '查看消息详情');
    await expand(tester, recallTitle);
    await expand(tester, '查看发送时版本');
    await expand(tester, '阅读压缩前原文');
    final reader = find.byType(OxExcerptReader);
    expect(
      find.descendant(of: reader, matching: find.text(body)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: reader, matching: find.text(otherBody)),
      findsNothing,
    );
    expect(runtime.activeSessionId, replySession);

    runtime.deleteSession(originalSession);
    await tester.pumpAndSettle();
    expect(reader, findsNothing);
    expect(find.text(body), findsNothing);
    expect(find.text('这条来源当前不可用。'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('阅读压缩前原文'), findsNothing);
    expect(find.text('发送时版本 · 来源不可用'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('会话摘要的发送回执打开受权限约束的压缩前原文', (tester) async {
    const body = '第二册索引已核验。';
    runtime.messages.addAll([
      OxChatMessage(id: 'original', isUser: true, text: body),
      OxChatMessage(id: 'acknowledged', isUser: false, text: '已保存校对结果。'),
      OxChatMessage(id: 'next', isUser: true, text: '继续复查索引。'),
    ]);
    expect(runtime.compactLocalSessionHistory(keepRecent: 2).ok, isTrue);
    final summary = runtime
        .memoryConversationRecords(owner, includeOriginals: false)
        .single;
    final reply = OxChatMessage.fromJson({
      ...OxChatMessage(
        id: 'summary-reply',
        isUser: false,
        text: '已更新。',
      ).toJson(),
      'firstRecallMemory': {
        'owner': owner,
        'records': [OxCoreMemorySource.capture(summary).toJson()],
      },
    });
    runtime.messages.add(reply);
    await mount(
      tester,
      MessageDetailPage(runtime: runtime, messageId: reply.id),
    );
    await expand(tester, recallTitle);
    await expand(tester, '查看发送时版本');
    await expand(tester, '查看压缩前原文');
    expect(find.text('压缩前原文'), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) => w is SelectableText && w.data == body),
      findsOneWidget,
    );

    providers.upsertAgent(
      providers
          .activeAgentById(owner)!
          .copyWith(promptProfiles: settings.change(includeRecall: false)),
    );
    await tester.pumpAndSettle();
    expect(find.text('这份归档当前不可用。'), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) => w is SelectableText && w.data == body),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('常驻记忆回执逐条读取整理来源，证据失效时收起原文', (tester) async {
    final session = runtime.activeSessionId;
    const body = '馆藏登记完成后锁柜。';
    const turns = ['locked-first', 'locked-second', 'locked-third'];
    runtime.messages.addAll([
      OxChatMessage(id: turns.first, isUser: true, text: '', rawMarkdown: body),
      for (final turn in turns.skip(1))
        OxChatMessage(id: turn, isUser: true, text: body),
    ]);
    expect(runtime.compactLocalSessionHistory(keepRecent: 2).ok, isTrue);
    final note = core.copyWith(
      id: 'verified-dreaming-core',
      sourceSession: session,
      sourceTurnId: turns.first,
      dreaming: OxDreamingProvenance(OxCoreMemorySource.fingerprint(body), [
        for (final turn in turns)
          OxDreamingSource('', OxMemoryLayer.l0, session, turn),
      ]),
    );
    providers.memoryStore.upsert(note);
    expect(runtime.memorySourceAvailable(note), isTrue);
    final reply = OxChatMessage.fromJson({
      ...OxChatMessage(id: 'core-reply', isUser: false, text: '已复核。').toJson(),
      'firstCoreMemory': {
        'owner': owner,
        'records': [OxCoreMemorySource.capture(note).toJson()],
      },
    });
    runtime.messages.add(reply);
    expect(
      runtime.inspectFirstCoreMemory(reply)?.single.sent?.origin?.dreaming,
      note.dreaming!.sources,
    );

    await mount(
      tester,
      MessageDetailPage(runtime: runtime, messageId: reply.id),
    );
    await expand(tester, coreTitle);
    await expand(tester, '查看发送时版本');
    await expand(tester, '核对 3 个整理来源');
    await expand(tester, 'L0 · $session · ${turns.first}');
    final reader = find.byType(OxExcerptReader);
    expect(find.text('压缩前的来源消息'), findsOneWidget);
    expect(
      find.descendant(of: reader, matching: find.text(body)),
      findsOneWidget,
    );

    runtime.deleteMessage(turns.last);
    await tester.pumpAndSettle();
    expect(reader, findsNothing);
    expect(find.text('这条来源当前不可用。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Harness 详情保留发送回执并按当前授权核对正文', (tester) async {
    const title = '本轮共享记忆';
    final agent = providers
        .activeAgentById(owner)!
        .copyWith(
          harness: 'codex',
          harnessEndpoint: 'https://bridge.example',
          harnessAuthType: 'none',
        );
    providers.upsertAgent(agent);
    final sessionId = runtime.activeSessionId;
    const originalBody = '请登记本次库房湿度。';
    runtime.messages.add(
      OxChatMessage(id: 'humidity-request', isUser: true, text: originalBody),
    );
    expect(
      runtime.updateSessionMemoryScope(sessionId, OxHarnessMemoryScope.agent),
      isTrue,
    );
    final local = OxMemoryRecord(
      id: 'session-checklist',
      layer: OxMemoryLayer.l2,
      agentId: owner,
      content: '移交前复查库房湿度。',
      sourceSession: sessionId,
      sourceTurnId: 'humidity-request',
    );
    const fragment = '移交前复查库房';
    const shared = OxMemoryRecord(
      id: 'collection-schedule',
      layer: OxMemoryLayer.l2,
      agentId: owner,
      content: '每周三复核展品出借登记。',
    );
    final store = providers.memoryStore;
    store.upsert(local);
    store.upsert(shared);
    final legacy = OxChatMessage(
      id: 'a_legacy',
      isUser: false,
      backend: 'codex',
      text: '已处理复核请求。',
    );
    final saved = {
      ...legacy.toJson(),
      'id': 'a_shared_memory',
      'harnessMemoryReceipt': {
        'owner': owner,
        'scope': 'agent',
        'connectionBinding': providers.resolveHarnessConfig(agent).memoryBinding,
        'records': [
          OxCoreMemorySource.capture(
            local,
            range: OxMemoryExcerptRange.capture(0, fragment.length, fragment),
          ).toJson(),
          source(shared),
        ],
      },
    };
    final reply = OxChatMessage.fromJson(saved);
    expect(reply.id, saved['id']);
    expect(
      reply.toJson()['harnessMemoryReceipt'],
      saved['harnessMemoryReceipt'],
    );
    expect(
      OxChatMessage.fromJson({...saved, 'fromTranscript': true})
          .harnessMemoryReceipt,
      isNull,
    );
    runtime.messages.addAll([legacy, reply]);
    final transcript = runtime.exportMessages(OxExportFormat.json);
    expect(transcript, isNot(contains(local.id)));
    expect(transcript, isNot(contains(shared.content)));

    await mount(
      tester,
      MessageDetailPage(runtime: runtime, messageId: reply.id),
    );
    expect(find.text(local.content), findsNothing);
    await expand(tester, title);
    expect(find.text('发送时范围 · 当前 Agent'), findsOneWidget);
    expect(find.text(sentExcerpt), findsOneWidget);
    expect(find.text(local.content), findsOneWidget);
    expect(find.text(shared.content), findsOneWidget);

    const revised = '库房湿度已复查。';
    store.upsert(local.copyWith(content: revised));
    providers.notifyMemoryChanged();
    await tester.pumpAndSettle();
    expect(find.text('已编辑'), findsOneWidget);
    expect(find.text('当前 v2'), findsOneWidget);
    expect(find.text(revised), findsOneWidget);
    expect(find.text(local.content), findsNothing);
    final disclosure = find.text('查看发送时版本').first;
    await tester.ensureVisible(disclosure);
    await tester.tap(disclosure);
    await tester.pumpAndSettle();
    expect(find.text('发送时节选'), findsOneWidget);
    expect(find.text(fragment), findsOneWidget);
    expect(find.text(local.content), findsNothing);
    final originAction = find.text('阅读来源消息');
    expect(originAction, findsOneWidget);

    expect(
      runtime.updateSessionMemoryScope(sessionId, OxHarnessMemoryScope.session),
      isTrue,
    );
    await tester.pumpAndSettle();
    expect(find.text('超出当前共享范围'), findsOneWidget);
    expect(find.text('发送时范围 · 当前 Agent'), findsOneWidget);
    expect(find.text(shared.content), findsNothing);
    expect(find.text(revised), findsOneWidget);
    expect(find.text(fragment), findsOneWidget);

    final edited = store.recordsForLink(owner, id: local.id).single;
    store.saveNote(edited.copyWith(layer: OxMemoryLayer.l3), replacing: edited);
    providers.notifyMemoryChanged();
    await tester.pumpAndSettle();
    expect(find.text('已移至 L3'), findsOneWidget);
    expect(find.text(revised), findsNothing);
    expect(find.text(fragment), findsOneWidget);

    await expand(tester, '阅读来源消息');
    final reader = find.byType(OxExcerptReader);
    expect(
      find.descendant(of: reader, matching: find.text(originalBody)),
      findsOneWidget,
    );

    providers.toolRegistry.setPolicy('memory_search', OxToolPolicy.deny);
    providers.notifyMemoryChanged();
    await tester.pumpAndSettle();
    expect(reader, findsNothing);
    expect(find.text('这条来源当前不可用。'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('当前无法查看记忆正文。'), findsOneWidget);
    expect(find.text(sentExcerpt), findsOneWidget);
    expect(find.text(revised), findsNothing);
    expect(find.text(fragment), findsNothing);

    providers.toolRegistry.setPolicy('memory_search', OxToolPolicy.auto);
    final current = store.recordsOf(owner).singleWhere((r) => r.id == local.id);
    store.setRecallPaused(current, paused: true);
    store.remove(owner, shared.id, shared.layer);
    providers.notifyMemoryChanged();
    await tester.pumpAndSettle();
    expect(find.text('已暂停召回'), findsOneWidget);
    expect(find.text('已删除或移出 L2'), findsOneWidget);
    expect(find.text(revised), findsNothing);
    expect(find.text(fragment), findsNothing);

    expect(
      runtime.updateSessionMemoryScope(sessionId, OxHarnessMemoryScope.off),
      isTrue,
    );
    await tester.pumpAndSettle();
    expect(find.text('当前无法查看记忆正文。'), findsOneWidget);
    expect(find.text(sentExcerpt), findsOneWidget);
    expect(find.text('当前正文'), findsNothing);

    runtime.updateActiveSessionBinding(agentId: 'ox');
    await tester.pumpAndSettle();
    expect(find.text(title), findsNothing);
    await mount(
      tester,
      MessageDetailPage(runtime: runtime, messageId: legacy.id),
    );
    expect(find.text(title), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
