import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/memory/ox_bge_package.dart';
import 'package:orionekox/core/services/memory/ox_harness_memory.dart';
import 'package:orionekox/core/services/memory/ox_memory_markdown_codec.dart';
import 'package:orionekox/core/services/memory/ox_memory_recall.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/memory/memory_workbench_page.dart';

import '../features/memory/pump_memory_recall.dart';
import '../features/memory/memory_editor_finders.dart';

void main() {
  _HarnessMemoryTestBinding();
  const timeout = Duration(seconds: 5);
  late Directory directory;
  late HttpServer server;
  late OxAppProviders providers;
  late OxChatRuntimeController runtime;
  late OxHarnessService service;
  late OxAgentSummary agent;
  late List<({String bridge, Map<String, dynamic> body})> turns;
  late List<Map<String, dynamic>> creations;
  late int healthCount;
  Object? advertisedVersion;
  Completer<void>? healthReached;
  Completer<void>? releaseHealth;
  Completer<void>? createReached;
  Completer<void>? releaseCreate;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('harness_memory_');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    service = OxHarnessService.withRoot(directory);
    providers = OxAppProviders(
      persistence: OxPersistenceService(
        filePath: '${directory.path}/state.json',
      ),
      harnessService: service,
    )..ensureBuiltinTools();
    runtime = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    final endpoint = 'http://127.0.0.1:${server.port}';
    agent = OxAgentSummary(
      id: 'a',
      name: 'First agent',
      harness: 'codex',
      harnessEndpoint: endpoint,
      harnessAuthType: 'none',
    );
    providers.upsertAgent(agent);
    providers.upsertAgent(
      OxAgentSummary(
        id: 'b',
        name: 'Second agent',
        harness: 'codex',
        harnessEndpoint: endpoint,
        harnessAuthType: 'none',
      ),
    );
    runtime.createSession('First conversation', agentId: agent.id);
    turns = [];
    creations = [];
    healthCount = 0;
    advertisedVersion = 1;
    healthReached = null;
    releaseHealth = null;
    createReached = null;
    releaseCreate = null;
    server.listen((request) async {
      final response = request.response;
      final path = request.uri.path;
      final raw = await utf8.decoder.bind(request).join();
      final body = raw.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(raw) as Map<String, dynamic>;
      if (path == '/v1/health') {
        expect(request.headers.value('X-Ox-Health-Probe'), 'capabilities');
        healthCount++;
        healthReached?.complete();
        await releaseHealth?.future;
        response.headers.contentType = ContentType.json;
        response.write(
          jsonEncode({
            'version': 'test',
            'memory_context': ?advertisedVersion,
            'harnesses': {
              'codex': {'found': true},
            },
          }),
        );
      } else if (path == '/v1/sessions') {
        creations.add(body);
        createReached?.complete();
        await releaseCreate?.future;
        response.statusCode = 201;
        response.headers.contentType = ContentType.json;
        response.write(
          jsonEncode({
            'session': {
              'session_id':
                  'oxs_${creations.length.toString().padLeft(16, '0')}',
            },
          }),
        );
      } else if (path.endsWith('/turns')) {
        final bridge = request.uri.pathSegments[2];
        turns.add((bridge: bridge, body: body));
        response.headers.contentType = ContentType(
          'application',
          'x-ndjson',
          charset: 'utf-8',
        );
        response.writeln(
          jsonEncode({
            'type': 'done',
            'session_id': bridge,
            'text': 'completed',
          }),
        );
      } else {
        response.statusCode = 404;
      }
      await response.close();
    });
  });

  tearDown(() async {
    if (releaseHealth case final latch? when !latch.isCompleted) {
      latch.complete();
    }
    if (releaseCreate case final latch? when !latch.isCompleted) {
      latch.complete();
    }
    runtime.dispose();
    providers.dispose();
    await server.close(force: true);
    await directory.delete(recursive: true);
  });

  Future<void> send(
    String query, {
    String? owner,
    String delivery = 'sent',
  }) async {
    final origin = owner ?? runtime.activeSessionId;
    final result = Completer<OxChatMessage>();
    final previous = runtime.messagesOf(origin).lastOrNull;
    void observe() {
      final message = runtime.messagesOf(origin).lastOrNull;
      if (message != null &&
          !identical(message, previous) &&
          !message.isUser &&
          message.deliveryState == delivery &&
          !result.isCompleted) {
        result.complete(message);
      }
    }

    runtime.addListener(observe);
    try {
      expect(await runtime.sendMessageWithActiveConfig(query), isTrue);
      await result.future.timeout(timeout);
    } finally {
      runtime.removeListener(observe);
    }
  }

  void put(
    String id,
    String body, {
    String agentId = 'a',
    String sessionId = '',
    String turnId = '',
    OxMemoryLayer layer = OxMemoryLayer.l2,
  }) {
    providers.memoryStore.upsert(
      OxMemoryRecord(
        id: id,
        agentId: agentId,
        layer: layer,
        content: body,
        sourceSession: sessionId,
        sourceTurnId: turnId,
      ),
    );
  }

  List<Map<String, dynamic>> records(Map<String, dynamic> body) =>
      ((body['memory_context'] as Map?)?['records'] as List? ?? [])
          .cast<Map<String, dynamic>>();

  List<Object?> memoryIds(Map<String, dynamic> body) =>
      records(body).map((record) => record['id']).toList();

  test('会话默认关闭，手动授权只发送同会话同 Agent 的相关原文', () async {
    final owner = runtime.activeSessionId;
    put('a-local', 'harbor location', sessionId: owner);
    put('a-wide', 'harbor calendar');
    put('b', 'harbor other owner', agentId: 'b');
    put(
      'profile',
      'harbor private profile',
      sessionId: owner,
      layer: OxMemoryLayer.l3,
    );
    await send('harbor');
    expect(healthCount, 0);
    expect(turns.single.body, isNot(contains('memory_context')));

    final firstUser = runtime.messagesOf(owner).first.id;
    put(
      'raw',
      'raw harbor exchange',
      sessionId: owner,
      turnId: firstUser,
      layer: OxMemoryLayer.l0,
    );
    put('duplicate', 'completed', sessionId: owner);
    put(
      'lost',
      'harbor obsolete source',
      sessionId: owner,
      turnId: 'deleted-turn',
    );
    expect(
      runtime.updateSessionMemoryScope(owner, OxHarnessMemoryScope.session),
      isTrue,
    );
    providers.setAgent('b');
    await send('harbor completed');
    expect(healthCount, 1);
    expect(memoryIds(turns.last.body).toSet(), {'a-local', 'raw'});
    expect(
      records(turns.last.body)
          .where((record) => record['id'] == 'raw')
          .single['layer'],
      'l0',
    );
    expect(creations.single['system'], isNot(contains('harbor location')));

    await send('harbor completed');
    expect(turns.last.bridge, turns[1].bridge);
    expect(turns.last.body, isNot(contains('memory_context')));
    final conversation = await service.sessions.read(
      owner,
      providers.resolveHarnessConfig(agent),
    );
    expect(
      jsonEncode(conversation.toJson()),
      isNot(contains('harbor location')),
    );
  });

  testWidgets('编辑记忆改为 L3 后，已授权会话重建桥接并保留本地新正文', (tester) async {
    final owner = runtime.activeSessionId;
    providers.setAgent(agent.id);
    put('location', 'orchard meeting point', sessionId: owner);
    put(
      'location',
      'lighthouse schedule',
      sessionId: owner,
      layer: OxMemoryLayer.l1,
    );
    expect(
      runtime.updateSessionMemoryScope(owner, OxHarnessMemoryScope.session),
      isTrue,
    );
    await tester.runAsync(() => send('orchard'));
    final originalBridge = turns.single.bridge;
    final originalReply = runtime.messages.last;
    expect(
      records(turns.single.body).single['content'],
      'orchard meeting point',
    );

    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: MemoryWorkbenchPage(providers: providers),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('召回测试'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'orchard');
    await pumpMemoryRecall(tester);
    expect(find.textContaining('meeting point'), findsOneWidget);
    await tester.tap(find.text('记忆库'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('orchard meeting point'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('L3'));
    await tester.enterText(
      memoryEditorBody,
      'harbor meeting point',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    final shared = runtime.inspectHarnessMemory(originalReply)!.single;
    expect(shared.state, '已移至 L3');
    expect(shared.current, isNull);
    expect(shared.sent?.text, 'orchard meeting point');

    await tester.runAsync(() => send('orchard harbor'));
    expect(turns.last.bridge, isNot(originalBridge));
    expect(records(turns.last.body), isEmpty);
    expect(
      jsonEncode(turns.last.body),
      isNot(contains('orchard meeting point')),
    );
    expect(
      jsonEncode(turns.last.body),
      isNot(contains('harbor meeting point')),
    );
    runtime.createSession('Next conversation', agentId: agent.id);
    expect(
      runtime.updateSessionMemoryScope(
        runtime.activeSessionId,
        OxHarnessMemoryScope.agent,
      ),
      isTrue,
    );
    await tester.runAsync(() => send('orchard harbor'));
    expect(records(turns.last.body), isEmpty);

    final reopened = OxMemoryStore.withStateFile(
      '${directory.path}/state.json',
      () => {},
    );
    addTearDown(reopened.dispose);
    reopened.rebuildIndex(agent.id);
    expect(reopened.search(agent.id, 'orchard'), isEmpty);
    expect(reopened.search(agent.id, 'harbor').single.layer, 'L3');
    expect(reopened.search(agent.id, 'lighthouse').single.layer, 'L1');
    final exported = OxMemoryMarkdownCodec.decode(agent.id, reopened.exportMarkdown(agent.id));
    final edited = exported.singleWhere((r) => r.layer == OxMemoryLayer.l3);
    expect(edited.content, 'harbor meeting point');
    expect(edited.history.single.content, 'orchard meeting point');
    expect(exported.where((r) => r.content.contains('orchard')), isEmpty);
    final backup = reopened.backupSnapshot()['agents'][agent.id] as List;
    final saved = backup.map((row) => OxMemoryRecord.fromJson(row)).toList();
    expect(saved.where((r) => r.content.contains('orchard')), isEmpty);
    expect(saved.singleWhere((r) => r.layer == OxMemoryLayer.l3).history, edited.history);
    expect(providers.memoryStore.search(agent.id, 'orchard'), isEmpty);

    await tester.tap(find.text('召回测试'));
    await tester.pumpAndSettle();
    expect(find.text('未命中相关记忆'), findsOneWidget);
    await tester.tap(find.text('记忆库'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('harbor meeting point'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确认删除'));
    await tester.pumpAndSettle();
    expect(reopened.search(agent.id, 'harbor'), isEmpty);
    expect(reopened.recordsOf(agent.id).single.content, 'lighthouse schedule');
  });

  test('跨会话范围只读当前 Agent，删除记录或关闭后不续用旧的桥接', () async {
    final owner = runtime.activeSessionId;
    runtime.createSession('Other conversation', agentId: 'a');
    final other = runtime.activeSessionId;
    runtime.switchSession(owner);
    put('own', 'orchard location', sessionId: owner);
    put('other', 'orchard other conversation', sessionId: other);
    put('other-agent', 'orchard second agent', agentId: 'b');
    put('unrelated', 'lighthouse schedule');
    expect(
      runtime.updateSessionMemoryScope(owner, OxHarnessMemoryScope.agent),
      isTrue,
    );
    await send('orchard');
    expect(memoryIds(turns.last.body).toSet(), {'own', 'other'});
    final firstBridge = turns.last.bridge;

    providers.memoryStore.remove('a', 'other', OxMemoryLayer.l2);
    await send('orchard');
    expect(turns.last.bridge, isNot(firstBridge));
    expect(memoryIds(turns.last.body), ['own']);
    final secondBridge = turns.last.bridge;

    expect(
      runtime.updateSessionMemoryScope(owner, OxHarnessMemoryScope.off),
      isTrue,
    );
    await send('orchard');
    expect(turns.last.bridge, isNot(secondBridge));
    expect(turns.last.body, isNot(contains('memory_context')));
    expect(turns.last.body['text'], isNot(contains('orchard location')));
    expect(turns.last.body['text'], isNot(contains('other conversation')));
  });

  test('暂停记忆后发送的新 Harness 轮次撤回旧授权正文，恢复后再次共享', () async {
    final owner = runtime.activeSessionId;
    put('hold', 'orchard private checklist', sessionId: owner);
    put('keep', 'orchard calendar', sessionId: owner);
    put('hold', 'orchard separate agent', agentId: 'b');
    expect(
      runtime.updateSessionMemoryScope(owner, OxHarnessMemoryScope.session),
      isTrue,
    );

    await send('orchard');
    expect(memoryIds(turns.last.body).toSet(), {'hold', 'keep'});
    final previousBridge = turns.last.bridge;
    final store = providers.memoryStore;
    final selected = store
        .recordsOf('a')
        .singleWhere((record) => record.id == 'hold');
    final paused = store.setRecallPaused(selected, paused: true);

    await send('orchard');
    expect(turns.last.bridge, isNot(previousBridge));
    expect(memoryIds(turns.last.body), ['keep']);
    expect(jsonEncode(turns.last.body), isNot(contains(selected.content)));
    expect(store.recordsOf('b').single.recallPaused, isFalse);

    store.setRecallPaused(paused, paused: false);
    await send('orchard');
    expect(memoryIds(turns.last.body), contains('hold'));
    expect(jsonEncode(turns.last.body), contains(selected.content));
  });

  test('撤回同一轮次的关联记忆后，Harness 换桥续聊并保留原始消息', () async {
    final owner = runtime.activeSessionId;
    final original = OxChatMessage(
      id: 'origin',
      isUser: true,
      text: 'Original conversation text',
    );
    runtime.messages.add(original);
    final store = providers.memoryStore;
    final l0 = store.appendL0(
      agentId: agent.id,
      sourceSession: owner,
      turnId: original.id,
      content: original.text,
    );
    put(
      'linked',
      'orchard cabinet red label',
      sessionId: owner,
      turnId: original.id,
    );
    put('session-only', 'orchard map green label', sessionId: owner);
    put(
      'another-agent',
      'orchard notes outside the owner',
      agentId: 'b',
      sessionId: owner,
      turnId: original.id,
    );
    expect(
      runtime.updateSessionMemoryScope(owner, OxHarnessMemoryScope.session),
      isTrue,
    );

    await send('orchard');
    final first = turns.last;
    expect(memoryIds(first.body).toSet(), {'linked', 'session-only'});
    final reviewed = store.previewDeletion(l0);
    expect(reviewed.related.single.id, 'linked');
    store.deleteReviewed(reviewed, includeRelated: true);

    await send('orchard again');
    final next = turns.last;
    expect(next.bridge, isNot(first.bridge));
    expect(memoryIds(next.body), ['session-only']);
    expect(jsonEncode(next.body), isNot(contains('orchard cabinet red label')));
    expect(next.body['text'], contains(original.text));
    expect(runtime.messagesOf(owner).first, same(original));
    expect(store.recordsOf('b').single.id, 'another-agent');
  });

  test('桥接未确认能力时只发聊天并提示，停用读取工具时不探测或外发', () async {
    final owner = runtime.activeSessionId;
    put('own', 'orchard location');
    expect(
      runtime.updateSessionMemoryScope(owner, OxHarnessMemoryScope.agent),
      isTrue,
    );
    advertisedVersion = true;
    await send('orchard');
    expect(healthCount, 1);
    expect(turns.single.body, isNot(contains('memory_context')));
    expect(runtime.harnessMemoryNotice, contains('本轮未共享记忆'));

    providers.toolRegistry.setPolicy('memory_search', OxToolPolicy.deny);
    advertisedVersion = 1;
    await send('orchard');
    expect(healthCount, 1);
    expect(turns.last.body, isNot(contains('memory_context')));
    expect(runtime.harnessMemoryNotice, contains('记忆读取权限未开放'));
  });

  test('改绑的整理来源停止共享，通过复核保存的新版本可共享', () async {
    final origin = runtime.activeSessionId;
    const original = 'Record the blue envelope.';
    for (final turn in ['first', 'second']) {
      runtime.messages.add(OxChatMessage(id: turn, isUser: true, text: original));
    }
    runtime.createSession('Further evidence', agentId: agent.id);
    final evidenceSession = runtime.activeSessionId;
    runtime.messages.add(OxChatMessage(
      id: 'third', isUser: true, text: original,
    ));
    runtime.switchSession(origin);
    final note = OxMemoryRecord(
      id: 'reviewed-note',
      layer: OxMemoryLayer.l2,
      agentId: agent.id,
      content: 'Keep the signed orchard record in the envelope.',
      sourceSession: origin,
      sourceTurnId: 'first',
      dreaming: OxDreamingProvenance(oxDreamingDigest(original), [
        OxDreamingSource('', OxMemoryLayer.l0, origin, 'first'),
        OxDreamingSource('', OxMemoryLayer.l0, origin, 'second'),
        OxDreamingSource('', OxMemoryLayer.l0, evidenceSession, 'third'),
      ]),
    );
    providers.memoryStore.saveNote(note);

    expect(runtime.updateSessionMemoryScope(origin, OxHarnessMemoryScope.session), isTrue);
    await send('orchard');
    expect(memoryIds(turns.last.body), isEmpty);

    expect(runtime.updateSessionMemoryScope(origin, OxHarnessMemoryScope.agent), isTrue);
    await send('orchard');
    final sent = turns.last;
    final reply = runtime.messages.last;
    expect(memoryIds(sent.body), [note.id]);
    final before = runtime.inspectHarnessMemory(reply)!.single;
    expect(before.current?.content, note.content);
    expect(before.sent?.text, note.content);
    expect(before.sent?.origin?.dreaming, note.dreaming!.sources);

    runtime.switchSession(evidenceSession);
    runtime.updateActiveSessionBinding(agentId: 'b');
    runtime.switchSession(origin);
    final receipt = runtime.inspectHarnessMemory(reply)!.single;
    expect(receipt.source.id, note.id);
    expect(receipt.state, '整理来源不可用');
    expect(receipt.current, isNull);
    expect(receipt.sent, isNull);
    await send('orchard again');
    expect(turns.last.bridge, isNot(sent.bridge));
    expect(memoryIds(turns.last.body), isEmpty);
    expect(
      providers.memoryStore.recordsOf(agent.id).single.content,
      note.content,
    );

    runtime.messages.add(
      OxChatMessage(id: 'replacement', isUser: true, text: original),
    );
    final store = providers.memoryStore;
    final revision = store
        .previewDreamingSourceRevisions(
          note,
          chatSource: runtime.dreamingChatSource(agent.id),
          conversationRecords: runtime.memoryConversationRecords(agent.id),
        )
        .single;
    expect(revision.provenance.sources.map((ref) => ref.session).toSet(), {
      origin,
    });
    final saved = store
        .saveDreamingSourceRevision(
          revision,
          content: 'Keep the updated orchard record in the envelope.',
          chatSource: runtime.dreamingChatSource(agent.id),
        )
        .saved;
    providers.notifyMemoryChanged();
    await send('updated orchard');
    expect(memoryIds(turns.last.body), [saved.id]);
    final shared = runtime.inspectHarnessMemory(runtime.messages.last)!.single;
    expect(shared.source.version, saved.version);
    expect(shared.current?.content, saved.content);
  });

  test('准备期间切到其他 Agent 的会话，仍从实际发起会话取记忆', () async {
    final owner = runtime.activeSessionId;
    runtime.createSession('Second conversation', agentId: 'b');
    final other = runtime.activeSessionId;
    runtime.switchSession(owner);
    put('first', 'harbor first agent', sessionId: owner);
    put('second', 'harbor second agent', agentId: 'b', sessionId: other);
    expect(
      runtime.updateSessionMemoryScope(owner, OxHarnessMemoryScope.agent),
      isTrue,
    );

    healthReached = Completer<void>();
    releaseHealth = Completer<void>();
    final pending = send('harbor', owner: owner);
    await healthReached!.future.timeout(timeout);
    runtime.switchSession(other);
    releaseHealth!.complete();
    await pending;
    expect(runtime.activeSessionId, other);
    expect(memoryIds(turns.single.body), ['first']);
    expect(runtime.messagesOf(other), isEmpty);
  });

  test('Agent 停用本机读取时照常发送聊天，其他 Agent 仍可共享自己的记忆', () async {
    final first = runtime.activeSessionId;
    put('a-record', 'orchard map');
    expect(
      runtime.updateSessionMemoryScope(first, OxHarnessMemoryScope.agent),
      isTrue,
    );
    expect(
      await providers.saveAgentProfile(
        agent,
        agent.copyWith(disabledTools: {'memory_search'}),
      ),
      isTrue,
    );
    await send('orchard');
    expect(turns.single.body['text'], 'orchard');
    expect(turns.single.body, isNot(contains('memory_context')));
    expect(healthCount, 0);
    expect(runtime.harnessMemoryNotice, contains('记忆读取权限未开放'));

    runtime.createSession('Second conversation', agentId: 'b');
    put('b-record', 'orchard path', agentId: 'b');
    expect(
      runtime.updateSessionMemoryScope(
        runtime.activeSessionId,
        OxHarnessMemoryScope.agent,
      ),
      isTrue,
    );
    await send('orchard');
    expect(memoryIds(turns.last.body), ['b-record']);
    runtime.switchSession(first);
    final restricted = providers.activeAgentById(agent.id)!;
    expect(
      await providers.saveAgentProfile(
        restricted,
        restricted.copyWith(disabledTools: {}),
      ),
      isTrue,
    );
    await send('orchard');
    expect(memoryIds(turns.last.body), ['a-record']);
  });

  test('已选内容在建会话时被删除，产生零次轮次请求', () async {
    final owner = runtime.activeSessionId;
    put('own', 'harbor location', sessionId: owner);
    expect(
      runtime.updateSessionMemoryScope(owner, OxHarnessMemoryScope.session),
      isTrue,
    );
    createReached = Completer<void>();
    releaseCreate = Completer<void>();
    final pending = send('harbor', delivery: 'failed');
    await createReached!.future.timeout(timeout);
    providers.memoryStore.remove('a', 'own', OxMemoryLayer.l2);
    releaseCreate!.complete();
    await pending;
    expect(turns, isEmpty);
    expect(runtime.lastErrorMessage, contains('请重新发送'));
  });

  test('会话授权重启后持续生效，改绑助手须重新授权', () async {
    final owner = runtime.activeSessionId;
    put('first', 'harbor first agent', sessionId: owner);
    expect(
      runtime.updateSessionMemoryScope(owner, OxHarnessMemoryScope.session),
      isTrue,
    );
    final second = OxChatRuntimeController(
      appProviders: providers,
      seedInitialDemo: false,
    );
    addTearDown(second.dispose);
    expect(second.activeSessionId, owner);
    expect(
      second.effectiveMemoryScope(second.activeSession),
      OxHarnessMemoryScope.session,
    );

    await send('harbor');
    final firstBridge = turns.single.bridge;
    runtime.updateActiveSessionBinding(agentId: 'b');
    put('second', 'harbor second agent', agentId: 'b', sessionId: owner);
    expect(
      runtime.effectiveMemoryScope(runtime.activeSession),
      OxHarnessMemoryScope.off,
    );
    await send('harbor');
    expect(turns.last.bridge, isNot(firstBridge));
    expect(turns.last.body, isNot(contains('memory_context')));
  });

  test('重启后核对跨层移动的 Harness 节选、暂停和来源范围', () async {
    final replySession = runtime.activeSessionId;
    runtime.createSession('样本来源', agentId: agent.id);
    final sourceSession = runtime.activeSessionId;
    const sourceText = 'Catalog appointment';
    runtime.messages.add(
      OxChatMessage(id: 'catalog-source', isUser: true, text: sourceText),
    );
    runtime.switchSession(replySession);
    final original = OxMemoryRecord(
      id: 'harbor-context',
      agentId: agent.id,
      layer: OxMemoryLayer.l2,
      sourceSession: sourceSession,
      sourceTurnId: 'catalog-source',
      sourceMessageDigest: OxMemoryRecord.digestSourceMessage(sourceText),
      content: '${'🗃️目录前页 ' * 1200}harbor${' 🧾目录后页' * 1200}',
    );
    final store = providers.memoryStore;
    store.upsert(original);
    expect(
      runtime.updateSessionMemoryScope(replySession, OxHarnessMemoryScope.agent),
      isTrue,
    );

    await send('harbor');
    final reply = runtime.messages.last;
    final sentText = records(turns.single.body).single['content'] as String;
    expect(sentText, startsWith('…'));
    expect(sentText, endsWith('…'));
    expect(utf8.encode(sentText).length, lessThanOrEqualTo(6000));
    expect(runtime.inspectHarnessMemory(reply)!.single.sent?.text, sentText);

    final edited = store.saveNote(
      original.copyWith(
        layer: OxMemoryLayer.l3,
        content: '目录已重新存档。',
        sourceSession: replySession,
        sourceTurnId: '',
      ),
      replacing: original,
    ).saved;
    providers.persistNow();
    await providers.flushPersistence(throwOnError: true);
    final persisted = File('${directory.path}/state.json').readAsStringSync();
    expect(persisted, isNot(contains(original.content)));
    expect(persisted, isNot(contains(sentText)));
    expect(persisted, isNot(contains(edited.content)));

    final restartedProviders = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${directory.path}/state.json'),
      harnessService: OxHarnessService.withRoot(directory),
    )..restoreFromDisk()..ensureBuiltinTools();
    addTearDown(restartedProviders.dispose);
    final restarted = OxChatRuntimeController(
      appProviders: restartedProviders,
      seedInitialDemo: false,
    );
    addTearDown(restarted.dispose);
    final restored = restarted.messages.singleWhere((row) => row.id == reply.id);
    OxMemoryReceiptRow inspect() => restarted.inspectHarnessMemory(restored)!.single;
    final historical = inspect();
    expect(historical.source.version, 1);
    expect(historical.source.layer, OxMemoryLayer.l2);
    expect(historical.state, '已移至 L3');
    expect(historical.sent?.text, sentText);
    expect(historical.sent?.origin?.session, sourceSession);
    expect(historical.sent?.origin?.turn, 'catalog-source');
    expect(historical.current, isNull);

    final reopened = restartedProviders.memoryStore;
    final paused = reopened.setRecallPaused(edited, paused: true);
    expect(inspect().state, '已暂停召回');
    expect(inspect().sent, isNull);
    final resumed = reopened.setRecallPaused(paused, paused: false);
    expect(inspect().sent?.text, sentText);

    // 同标识但来源不同的条目不能接替原回执。
    reopened.upsert(original.copyWith(sourceSession: replySession));
    expect(inspect().state, '已移至 L3');
    expect(inspect().sent?.origin?.session, sourceSession);
    // 两个匹配完全相同时，停止正文回读。
    reopened.remove(agent.id, original.id, OxMemoryLayer.l2);
    reopened.upsert(original);
    expect(inspect().current, isNull);
    expect(inspect().sent, isNull);
    reopened.remove(agent.id, original.id, OxMemoryLayer.l2);

    final demoted = reopened.saveNote(
      resumed.copyWith(layer: OxMemoryLayer.l2),
      replacing: resumed,
    ).saved;
    expect(inspect().sent?.text, sentText);
    expect(inspect().current?.version, 2);
    expect(inspect().current?.content, edited.content);

    expect(
      restarted.updateSessionMemoryScope(replySession, OxHarnessMemoryScope.session),
      isTrue,
    );
    final limited = inspect();
    expect(limited.sent, isNull);
    expect(limited.sentUnavailable, '发送时版本 · 超出当前共享范围');
    expect(limited.current?.content, edited.content);

    expect(
      restarted.updateSessionMemoryScope(replySession, OxHarnessMemoryScope.agent),
      isTrue,
    );
    restarted.messagesOf(sourceSession).removeWhere((row) => row.id == 'catalog-source');
    expect(inspect().sent, isNull);
    expect(inspect().sentUnavailable, '发送时版本 · 来源不可用');
    expect(inspect().current?.content, edited.content);
    reopened.remove(agent.id, demoted.id, demoted.layer);
    reopened.upsert(original.copyWith(content: 'Another catalog note.'));
    expect(inspect().current, isNull);
    expect(inspect().sent, isNull);

    expect(
      restarted.updateSessionMemoryScope(replySession, OxHarnessMemoryScope.off),
      isTrue,
    );
    expect(restarted.inspectHarnessMemory(restored), isNull);
    expect(restarted.harnessMemoryReceiptFor(restored)!.scope, OxHarnessMemoryScope.agent);
    restarted.updateActiveSessionBinding(agentId: 'b');
    expect(restarted.harnessMemoryReceiptFor(restored), isNull);
  });

  test('旧 Harness 片段只向获准的原连接显示', () async {
    final owner = runtime.activeSessionId;
    put('orchard-note', 'Orchard collection schedule.', sessionId: owner);
    expect(runtime.updateSessionMemoryScope(owner, OxHarnessMemoryScope.agent), isTrue);
    await send('orchard');
    final reply = runtime.messages.last;
    expect(runtime.inspectHarnessMemory(reply)!.single.sent, isNotNull);

    providers.toolRegistry.setPolicy('memory_search', OxToolPolicy.deny);
    expect(runtime.inspectHarnessMemory(reply), isNull);
    providers.toolRegistry.setPolicy('memory_search', OxToolPolicy.auto);
    expect(runtime.inspectHarnessMemory(reply)!.single.sent, isNotNull);

    providers.upsertAgent(agent.copyWith(harnessModel: 'another-model'));
    expect(runtime.inspectHarnessMemory(reply), isNull);
    expect(runtime.updateSessionMemoryScope(owner, OxHarnessMemoryScope.agent), isTrue);
    expect(runtime.harnessMemoryReceiptFor(reply)!.sources, hasLength(1));
    expect(runtime.inspectHarnessMemory(reply), isNull);

    providers.upsertAgent(agent);
    expect(runtime.updateSessionMemoryScope(owner, OxHarnessMemoryScope.agent), isTrue);
    expect(runtime.inspectHarnessMemory(reply)!.single.sent, isNotNull);
    final old = reply.toJson();
    (old['harnessMemoryReceipt'] as Map).remove('connectionBinding');
    final legacy = OxChatMessage.fromJson(old);
    runtime.messages[runtime.messages.indexOf(reply)] = legacy;
    expect(runtime.harnessMemoryReceiptFor(legacy)!.sources, hasLength(1));
    expect(runtime.inspectHarnessMemory(legacy), isNull);
  });

  test('旧版来源被标记为删除后，后续轮次换桥并重新选取记忆', () async {
    final owner = runtime.activeSessionId;
    final original = OxMemoryRecord(
      id: 'old-harbor',
      agentId: 'a',
      layer: OxMemoryLayer.l2,
      content: 'Harbor access at the north gate.',
      javaSource: OxJavaMemorySource('legacy', 'memory.md', {'id': 'old-harbor'}),
    );
    providers.memoryStore.upsert(original);
    put('current', 'Harbor opening hours.');
    expect(
      runtime.updateSessionMemoryScope(owner, OxHarnessMemoryScope.agent),
      isTrue,
    );
    await send('harbor');
    expect(
      memoryIds(turns.single.body),
      unorderedEquals(['old-harbor', 'current']),
    );
    final previousBridge = turns.single.bridge;
    final previousReply = runtime.messagesOf(owner).last;

    final sourceDeleted = original.copyWith(
      javaSource: OxJavaMemorySource('legacy', 'memory.md', {
        'id': 'old-harbor',
        'source_deleted': true,
      }),
    );
    final current = providers.memoryStore.recordsOf('a').singleWhere(
      (record) => record.id == 'current',
    );
    providers.memoryStore.restore({
      'agents': {
        'a': [sourceDeleted.toJson(), current.toJson()],
      },
    });
    expect(providers.memoryStore.search('a', 'harbor'), hasLength(2));
    final historicalSource = runtime
        .inspectHarnessMemory(previousReply)!
        .singleWhere((row) => row.source.id == 'old-harbor');
    expect(historicalSource.state, '来源不可用');
    expect(historicalSource.current, isNull);

    await send('harbor');
    expect(turns.last.bridge, isNot(previousBridge));
    expect(memoryIds(turns.last.body), ['current']);
    expect(jsonEncode(turns.last.body), isNot(contains(original.content)));
  });

  test('中文召回片段符合 UTF-8 字节数与条数限制', () {
    final selected = OxHarnessMemory.select(
      agentId: 'a',
      sessionId: 's_local',
      scope: OxHarnessMemoryScope.agent,
      query: '请问照明方案是什么',
      records: [
        for (var i = 0; i < 10; i++)
          OxMemoryRecord(
            id: 'note_$i',
            layer: OxMemoryLayer.l2,
            content: '照明方案$i ${'数据' * 2000}',
            agentId: 'a',
          ),
      ],
      allowedTurns: const {'s_local': {}},
      conversationText: const {},
    );
    final sizes = selected.excerpts.map(
      (record) => utf8.encode(record.content).length,
    );
    expect(sizes, isNotEmpty);
    expect(sizes.length, lessThanOrEqualTo(8));
    expect(sizes, everyElement(lessThanOrEqualTo(6000)));
    expect(sizes.reduce((a, b) => a + b), lessThanOrEqualTo(16000));
    expect(selected.excerpts.first.content, contains('照明方案'));
  });

  test('长记忆按命中位置摘录，下一轮仍可共享同一记录的另一段', () async {
    final owner = runtime.activeSessionId;
    final middle = '🪴数据' * 1100;
    put('long', '星河计划在北楼。$middle𠮷野会议在南厅。', sessionId: owner);
    expect(
      runtime.updateSessionMemoryScope(owner, OxHarnessMemoryScope.session),
      isTrue,
    );

    await send('星河');
    final firstBridge = turns.last.bridge;
    final first = records(turns.last.body).single['content'] as String;
    expect(first, contains('星河计划在北楼'));
    expect(first, isNot(contains('𠮷野')));

    await send('𠮷野');
    expect(turns.last.bridge, firstBridge);
    final second = records(turns.last.body).single['content'] as String;
    expect(second, contains('𠮷野会议在南厅'));
    expect(second, isNot(contains('星河')));
    expect(second, isNot(contains('\uFFFD')));
    expect(utf8.encode(second).length, lessThanOrEqualTo(6000));

    await send('𠮷野');
    expect(records(turns.last.body), isEmpty);

    put('long', '星河计划在北楼。$middle𠮷野会议已移至东厅。', sessionId: owner);
    await send('𠮷野');
    expect(turns.last.bridge, isNot(firstBridge));
    final updated = records(turns.last.body).single['content'];
    expect(updated, contains('𠮷野会议已移至东厅'));
    expect(updated, isNot(contains('南厅')));
  });

  test('容器连接在能力探测后更换凭据时不发送已选记忆', () async {
    var resolutions = 0;
    String? error;
    final transport = OxHarnessTransport(
      resolveContainer: () async => (
        endpoint: 'http://127.0.0.1:${server.port}',
        token: resolutions++ == 0 ? 'initial-connection' : 'next-connection',
      ),
    );
    final selected = OxHarnessMemory.select(
      agentId: 'a',
      sessionId: 's_local',
      scope: OxHarnessMemoryScope.agent,
      query: 'harbor',
      records: const [
        OxMemoryRecord(
          id: 'note',
          layer: OxMemoryLayer.l2,
          content: 'harbor location',
          agentId: 'a',
        ),
      ],
      allowedTurns: const {'s_local': {}},
      conversationText: const {},
    );
    final handle = transport.turn(
      config: const OxHarnessConnectionConfig(
        harness: 'codex',
        endpoint: oxContainerHarnessEndpoint,
      ),
      sessions: OxHarnessSessions(OxHarnessMemoryConversationStore()),
      owner: 's_local',
      userId: 'question',
      rows: const [
        OxHarnessHistoryRow(id: 'question', role: 'user', content: 'harbor'),
      ],
      callbacks: OxHarnessTurnCallbacks(
        provideMemory: () => selected,
        onError: (message) => error = message,
        onDone: (text, native) => fail('连接已更改，本轮应停止发送'),
      ),
    );
    await handle.done.timeout(timeout);
    expect(error, contains('桥接连接已更改'));
    expect(healthCount, 1);
    expect(turns, isEmpty);
  });

  void harnessModelTest(String label, String? archive, {bool custom = false}) =>
      test('$label 在获准范围内判断得分差，发送同一版本并复核模型选择', () async {
        final model = OxBgePackage(
          '${File(providers.memoryStore.markdownPath!).parent.path}/recall',
        );
        if (custom) {
          final installed = await model.installCustomArchive(archive!);
          expect(model.installed, isFalse);
          providers.setEmbeddingModel(installed.id);
        } else {
          await model.install(archivePath: archive!);
          providers.setEmbeddingModel(OxBgePackage.model);
        }
        const text = '钢笔写完紫墨后，用清水冲洗笔尖。';
        const question = '用过紫色墨水以后怎么清理笔头？';
        final owner = runtime.activeSessionId;
        runtime.createSession('Other notebook', agentId: agent.id);
        final other = runtime.activeSessionId;
        runtime.switchSession(owner);
        put('shelf', text, sessionId: owner);
        put('other-notebook', text, sessionId: other);
        expect(
          runtime.updateSessionMemoryScope(owner, OxHarnessMemoryScope.agent),
          isTrue,
        );
        final progress = <({int indexed, int total})>[];
        runtime.addListener(() {
          if (runtime.activeStreamingReply?.memoryRecallProgress
              case final step?) {
            progress.add(step);
          }
        });
        await send(question);
        expect(records(turns.single.body), isEmpty);
        expect(
          progress,
          containsAllInOrder([(indexed: 0, total: 0), (indexed: 2, total: 2)]),
        );
        expect(runtime.activeStreamingReply, isNull);
        expect(runtime.messages.last.memoryRecallProgress, isNull);

        expect(
          runtime.updateSessionMemoryScope(owner, OxHarnessMemoryScope.session),
          isTrue,
        );
        await send(question);
        expect(records(turns.last.body), [
          {'id': 'shelf', 'layer': 'l2', 'content': text},
        ]);
        final reply = runtime.messages.last;
        final receipt = runtime.harnessMemoryReceiptFor(reply)!;
        expect(receipt.sources.single.semantic, isTrue);
        final restored = OxChatMessage.fromJson(reply.toJson());
        expect(restored.harnessMemoryReceipt?.sources.single.semantic, isTrue);

        await send(question);
        expect(records(turns.last.body), isEmpty);
        expect(runtime.harnessMemoryReceiptFor(runtime.messages.last), isNull);
        final shared = providers.memoryStore
            .recordsOf(agent.id)
            .singleWhere((record) => record.id == 'shelf');
        providers.memoryStore.setRecallPaused(shared, paused: true);
        final before = turns.last.bridge;
        await send(question);
        expect(turns.last.bridge, isNot(before));
        expect(records(turns.last.body), isEmpty);

        runtime.switchSession(other);
        expect(
          runtime.updateSessionMemoryScope(other, OxHarnessMemoryScope.session),
          isTrue,
        );
        createReached = Completer<void>();
        releaseCreate = Completer<void>();
        final beforeSwitch = turns.length;
        final pending = send(question, delivery: 'failed');
        await createReached!.future.timeout(timeout);
        providers.setEmbeddingModel(oxFullTextModel);
        releaseCreate!.complete();
        await pending;
        expect(turns, hasLength(beforeSwitch));
        expect(runtime.lastErrorMessage, contains('授权或内容已变更'));
        expect(runtime.harnessMemoryReceiptFor(runtime.messages.last), isNull);
      }, skip: archive == null ? '请提供对应的 BGE 模型 ZIP。' : false);
  harnessModelTest('官方 BGE', Platform.environment['OX_BGE_TEST_ZIP']);
  harnessModelTest(
    '自定义模型',
    Platform.environment['OX_CUSTOM_BGE_TEST_ZIP'],
    custom: true,
  );
}

/// 界面测试通过本文件的回环 HTTP 服务验证实际发出的轮次。
class _HarnessMemoryTestBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}
