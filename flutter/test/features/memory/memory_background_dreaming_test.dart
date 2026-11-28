import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/memory/ox_core_memory.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

void main() {
  late Directory dir;
  late String path;
  late OxMemoryStore memory;
  OxMemoryStore reopen() => OxMemoryStore.withStateFile(path, () => {});
  setUp(() {
    dir = Directory.systemTemp.createTempSync('ox-background-review');
    path = '${dir.path}/state.json';
    memory = reopen();
  });
  tearDown(() {
    memory.dispose();
    dir.deleteSync(recursive: true);
  });

  String enable(String owner) {
    memory.configureBackgroundDreaming(
      owner,
      memory.dreamingReview(owner),
      enabled: true,
    );
    return memory.dreamingRegistration(owner)!;
  }

  Map<String, dynamic> snapshot(String epoch, int count) => {
    'agents': [
      {'id': 'a'},
      {'id': 'b'},
    ],
    'chatSessions': [
      {'id': 's', 'agentId': 'a'},
      {'id': 'other', 'agentId': 'b'},
      {'id': 'fork', 'agentId': 'a'},
    ],
    'chatMessages': {
      's': [
        for (var i = 0; i < count; i++)
          {
            'id': 'u$i',
            'isUser': true,
            'text': i < 4 ? '相同原文需要四处来源' : '独立记录第 $i 条',
            'dreamingCompletion': ['a', epoch],
          },
      ],
      'other': [
        {
          'id': 'unowned',
          'isUser': true,
          'text': '另外的 Agent',
          'dreamingCompletion': ['a', epoch],
        },
      ],
      'fork': [
        {
          'id': 'branch',
          'isUser': true,
          'text': '相同原文需要四处来源',
          'activitySource': ['s', 'u1'],
          'dreamingCompletion': ['a', epoch],
        },
      ],
    },
  };
  Future<bool> step(
    Map<String, dynamic> data, {
    String tier = 'standard',
    Future<bool> Function()? gate,
  }) => memory.advanceBackgroundDreaming(
    'a',
    tier: tier,
    readChat: () => data,
    allowed: gate ?? () async => true,
  );

  test('50 个独立完成轮才启动，六阶段检查点跨冷启动、掉电、停用和手写冲突', () async {
    final epoch = enable('a');
    expect(await step(snapshot(epoch, 49)), isFalse);
    final data = snapshot(epoch, 50);
    var calls = 0;
    expect(await step(data, gate: () async => ++calls == 1), isFalse);
    expect(memory.dreamingReview('a').background.batch, isNull);
    expect(await step(data), isTrue);
    memory.dispose();
    memory = reopen();
    var opened = memory.dreamingReview('a');
    expect(opened.background.batch?.stage, 1);
    memory.configureBackgroundDreaming('a', opened, enabled: false);
    expect(await step(data), isFalse);
    expect(enable('a'), epoch);
    memory.appendL0(
      agentId: 'a',
      turnId: 'u3',
      sourceSession: 's',
      content: '来源存在冲突，保留手写记录',
    );
    for (var i = 2; i <= 6; i++) {
      expect(await step(data), isTrue, reason: '阶段 $i');
      memory.dispose();
      memory = reopen();
    }
    opened = memory.dreamingReview('a');
    final bg = opened.background;
    expect(bg.processed, hasLength(50));
    expect(bg.lastReports, hasLength(6));
    expect(bg.lastReports[1], contains('1 处来源冲突'));
    expect(bg.lastReports.last, contains('未计算'));
    expect(bg.topics, isNotEmpty);
    final draft = bg.drafts.single;
    expect(draft.sources, hasLength(3));
    expect(memory.recordsOf('a').single.content, '来源存在冲突，保留手写记录');
    expect(await step(data), isFalse);
    expect(memory.dreamingReview('b').background.drafts, isEmpty);
    memory.editBackgroundDraft('a', opened, draft.digest, '用户修改过的草稿');
    final corpus = OxDreamingChatSnapshot(data, 'a', epoch);
    OxDreamingTurn? source(OxMemoryRecord row) =>
        corpus.raw[jsonEncode([row.sourceSession, row.sourceTurnId])];
    opened = memory.dreamingReview('a');
    memory.decideDreaming(
      'a',
      opened,
      draft.digest,
      background: true,
      accept: true,
      chatSource: source,
    );
    expect(
      memory.recordsOf('a').where((r) => r.isLongTerm).single.content,
      '用户修改过的草稿',
    );
    memory.undoDreaming('a', memory.dreamingReview('a'), draft.digest);
    expect(memory.recordsOf('a').single.content, '来源存在冲突，保留手写记录');
  });

  test('低档只执行阶段 1、3、5，取消的批次不重跑；归档和来源变更不采用', () async {
    final epoch = enable('a');
    final first = snapshot(epoch, 50);
    expect(await step(first, tier: 'minimal'), isTrue);
    memory.cancelBackgroundBatch('a', memory.dreamingReview('a'));
    expect(await step(first, tier: 'minimal'), isFalse);
    final next = snapshot(epoch, 100);
    final rows = (next['chatMessages'] as Map)['s'] as List;
    for (var i = 50; i < 54; i++) {
      rows[i]['text'] = '低端设备保留原始记录';
    }
    rows[54]['text'] = rows[55]['text'] = rows[0]['text'];
    for (var s = 0; s < 6; s++) {
      expect(await step(next, tier: 'minimal'), isTrue);
    }
    final saved = memory.dreamingReview('a');
    final bg = saved.background;
    expect(bg.lastReports.where((r) => r.contains('跳过')), hasLength(3));
    expect(bg.processedEvidence, hasLength(50));
    expect(
      bg.processedEvidence,
      isNot(contains(OxDreamingInput.keyOf('s', 'u0'))),
    );
    expect(bg.topics.single.sources, hasLength(4));
    final item = bg.drafts.single;
    rows[50]['text'] = '已改';
    final original = OxDreamingChatSnapshot(next, 'a', epoch);
    expect(
      () => memory.decideDreaming(
        'a',
        saved,
        item.digest,
        background: true,
        accept: true,
        chatSource: (r) =>
            original.raw[jsonEncode([r.sourceSession, r.sourceTurnId])],
      ),
      throwsA(isA<OxMemoryStorageException>()),
    );
    next['agents'] = [
      {'id': 'a', 'archived': true},
    ];
    expect(await step(next), isFalse);
    expect(memory.recordsOf('a'), isEmpty);
  });

  test('后台编辑草稿采用核对后的本机来源，恢复导入版本时取回旧来源', () async {
    final epoch = enable('a');
    final data = snapshot(epoch, 50);
    final legacySource = OxJavaMemorySource('archive', 'core.md', {
      'id': 'plant',
      'version': 4,
    });
    final opened = OxMemoryRecord(
      id: 'plant',
      agentId: 'a',
      layer: OxMemoryLayer.l3,
      content: '旧版浇水说明',
      updatedAt: '2024-01-01',
      sourceSession: 's_legacy',
      sourceTurnId: 'legacy-turn',
      javaSource: legacySource,
    );
    memory.saveNote(opened);
    memory.saveNote(
      OxMemoryRecord(
        id: 'deleted',
        agentId: 'a',
        layer: OxMemoryLayer.l2,
        content: '来源已移除的导入记录',
        javaSource: OxJavaMemorySource('archive', 'memory.md', {
          'id': 'deleted',
          'source_deleted': true,
        }),
      ),
    );
    for (var i = 0; i < 6; i++) {
      expect(await step(data), isTrue);
    }
    final gathered = memory.dreamingReview('a');
    final suggestion = gathered.background.drafts.single;
    const edited = '人工核对后的浇水说明';
    memory.editBackgroundDraft('a', gathered, suggestion.digest, edited);
    final review = memory.dreamingReview('a');
    final chat = OxDreamingChatSnapshot(data, 'a', epoch);
    OxDreamingTurn? source(OxMemoryRecord row) =>
        chat.raw[OxDreamingInput.keyOf(row.sourceSession, row.sourceTurnId)];
    final preview = memory.previewDreamingUpdate(
      'a',
      review,
      suggestion.digest,
      background: true,
      chatSource: source,
    );
    expect(preview.original, '相同原文需要四处来源');
    expect(preview.body, edited);
    expect(preview.targets.single.id, opened.id);

    final result = memory.decideDreaming(
      'a',
      review,
      suggestion.digest,
      accept: true,
      background: true,
      chatSource: source,
      replacing: preview.targets.single,
    )!;
    final updated = result.saved;
    expect(result.movedToLongTerm, isEmpty);
    expect(updated.layer, OxMemoryLayer.l3);
    expect(updated.version, 5);
    expect(updated.content, edited);
    expect(updated.history.single, opened.currentVersion);
    expect(updated.dreaming?.digest, oxDreamingDigest(preview.original));
    expect(updated.dreaming?.sources, suggestion.sources);
    expect(updated.javaSource?.sameSource(legacySource), isTrue);
    expect(updated.hasImportedSource, isFalse);
    expect(
      OxCoreMemory.select('a', [
        updated,
      ], sourceAvailable: (r) => source(r) != null).entries,
      [edited],
    );
    expect(OxCoreMemory.select('a', [updated]).entries, isEmpty);
    final mismatchedAlias = OxMemoryRecord.fromJson({
      ...updated.toJson(),
      'sourceSession': opened.sourceSession,
      'sourceTurnId': opened.sourceTurnId,
    });
    expect(
      OxCoreMemory.select('a', [
        mismatchedAlias,
      ], sourceAvailable: (_) => true).entries,
      isEmpty,
    );
    final raw = memory.appendL0(
      agentId: 'a',
      turnId: updated.sourceTurnId,
      sourceSession: updated.sourceSession,
      content: preview.original,
    );
    expect(memory.sourceOf('a', updated)?.id, raw.id);

    memory.restoreVersion(updated, 4);
    final restored = memory
        .recordsForLink('a', id: opened.id, layer: 'L3')
        .single;
    expect(restored.version, 6);
    expect(restored.sourceSession, opened.sourceSession);
    expect(restored.sourceTurnId, opened.sourceTurnId);
    expect(restored.hasImportedSource, isTrue);
    expect(restored.history.last.dreaming, updated.dreaming);
    expect(memory.sourceOf('a', restored), isNull);
    expect(
      OxCoreMemory.select('a', [
        restored,
      ], sourceAvailable: (_) => true).entries,
      isEmpty,
    );
  });

  test('真实 HTTP 终帧登记原始提问，重生成、截断、取消和关闭期间的消息不占名额', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var mode = 'complete';
    var requests = 0;
    final waiting = Completer<void>();
    final release = Completer<void>();
    server.listen((req) async {
      await req.drain<void>();
      requests++;
      req.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      req.response.bufferOutput = false;
      req.response.write('data: {"choices":[{"delta":{"content":"收到"}}]}\n\n');
      await req.response.flush();
      if (mode == 'hold') {
        waiting.complete();
        await release.future;
      }
      if (mode == 'complete') req.response.write('data: [DONE]\n\n');
      await req.response.close();
    });
    final persistence = OxPersistenceService(filePath: path);
    final providers = OxAppProviders(persistence: persistence);
    addTearDown(providers.dispose);
    providers.upsertProvider(
      OxProviderConfig(
        id: 'loop',
        name: '回环',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['local'],
        selectedModel: 'local',
        isCustom: true,
      ),
    );
    providers.upsertAgent(
      const OxAgentSummary(
        id: 'a',
        name: '整理测试',
        providerId: 'loop',
        model: 'local',
      ),
    );
    final chat = OxChatRuntimeController(
      persistence: persistence,
      appProviders: providers,
      seedInitialDemo: false,
    );
    addTearDown(chat.dispose);
    chat.updateActiveSessionBinding(agentId: 'a');
    final source = chat.activeSessionId;
    await chat.sendMessageWithActiveConfig('尚未启用');
    final store = providers.memoryStore;
    store.configureBackgroundDreaming(
      'a',
      store.dreamingReview('a'),
      enabled: true,
    );
    final epoch = store.dreamingRegistration('a')!;
    expect(await chat.regenerateMessage(chat.messages.last.id), isTrue);
    chat.switchSession(source);
    await chat.sendMessageWithActiveConfig('正式回答');
    final reply = chat.messages.last;
    expect(await chat.regenerateMessage(reply.id), isTrue);
    mode = 'truncated';
    await chat.sendMessageWithActiveConfig('只有增量');
    mode = 'hold';
    final send = chat.sendMessageWithActiveConfig('已停止');
    await waiting.future;
    chat.stopStream();
    release.complete();
    await send;
    final finished = OxDreamingChatSnapshot(persistence.loadSync(), 'a', epoch);
    expect(finished.raw.values.map((r) => r.text), ['正式回答']);
    final completed = finished.raw.values.single;
    expect(completed.session, source);
    chat.switchSession(source);
    mode = 'truncated';
    await chat.sendMessageWithActiveConfig('压缩前的下一轮');
    expect(chat.compactLocalSessionHistory(keepRecent: 2).ok, isTrue);
    expect(chat.messages.any((row) => row.id == completed.turn), isFalse);
    final compacted = OxDreamingChatSnapshot(
      persistence.loadSync(),
      'a',
      epoch,
    );
    expect(compacted.raw, finished.raw);
    final sourceRecord = OxDreamingSource(
      '',
      OxMemoryLayer.l0,
      completed.session,
      completed.turn,
    ).chatRecord('a');
    expect(chat.dreamingChatSource('a', epoch: epoch)(sourceRecord), completed);
    expect(requests, 7);
  });
  test('纯附件轮次参与排队，通用请求文案不生成记忆或索引', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var posts = 0;
    server.listen((request) async {
      await request.drain<void>();
      posts++;
      request.response.headers.contentType = ContentType(
        'text',
        'event-stream',
        charset: 'utf-8',
      );
      request.response.write(
        'data: {"choices":[{"delta":{"content":"收到"}}]}\n\ndata: [DONE]\n\n',
      );
      await request.response.close();
    });
    final disk = OxPersistenceService(filePath: path);
    final app = OxAppProviders(persistence: disk);
    addTearDown(app.dispose);
    app.upsertProvider(
      OxProviderConfig(
        id: 'loop',
        name: '回环',
        endpoint: 'http://127.0.0.1:${server.port}/v1',
        models: const ['local'],
        selectedModel: 'local',
        isCustom: true,
      ),
    );
    app.upsertAgent(
      const OxAgentSummary(
        id: 'caption',
        name: '来源',
        providerId: 'loop',
        model: 'local',
      ),
    );
    final runtime = OxChatRuntimeController(
      persistence: disk,
      appProviders: app,
      seedInitialDemo: false,
    );
    addTearDown(runtime.dispose);
    runtime.updateActiveSessionBinding(agentId: 'caption');
    final store = app.memoryStore;
    store.configureBackgroundDreaming(
      'caption',
      store.dreamingReview('caption'),
      enabled: true,
    );
    final note = File('${dir.path}/note.txt')..writeAsStringSync('附件正文');
    for (var i = 0; i < 50; i++) {
      if (i < 4) {
        runtime.addPendingAttachment(
          OxChatAttachment(
            id: 'file-$i',
            name: 'note.txt',
            kind: OxAttachmentKind.file,
            sizeLabel: '12 B',
            path: note.path,
            mime: 'text/plain',
          ),
        );
      }
      final body = i < 3
          ? ''
          : i == 3
          ? '请查看我发送的附件。'
          : '第 $i 条独立记录';
      expect(await runtime.sendMessageWithActiveConfig(body), isTrue);
    }
    final epoch = store.dreamingRegistration('caption')!;
    final chat = OxDreamingChatSnapshot(disk.loadSync(), 'caption', epoch);
    expect(posts, 50);
    expect(chat.raw, hasLength(50));
    expect(chat.raw.values.where((r) => r.text.isEmpty), hasLength(3));
    expect(chat.raw.values.where((r) => r.text == '请查看我发送的附件。'), hasLength(1));
    for (var s = 0; s < 6; s++) {
      expect(
        await store.advanceBackgroundDreaming(
          'caption',
          tier: 'minimal',
          readChat: disk.loadSync,
          allowed: () async => true,
        ),
        isTrue,
      );
    }
    final bg = store.dreamingReview('caption').background;
    expect(bg.processed, hasLength(50));
    expect(bg.processedEvidence, hasLength(47));
    expect(bg.drafts, isEmpty);
    expect(bg.topics, isEmpty);
  });
}
