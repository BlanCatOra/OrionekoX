import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/chat_features/ox_local_compaction.dart';
import 'package:orionekox/core/services/memory/ox_dreaming_scheduler.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

const repeated = '四次核对同一段会议原文';
const linkedReply = OxMemoryRecord(
  id: 'linked-reply',
  layer: OxMemoryLayer.l3,
  agentId: 'a',
  sourceSession: 'a-fork',
  sourceTurnId: 'fork-reply',
  content: '会后事项',
);

Map<String, dynamic> chatState(Map<String, String> epochs, int count) => {
  'agents': [
    for (final owner in epochs.keys) {'id': owner},
  ],
  'chatSessions': [
    for (final owner in epochs.keys) {'id': '$owner-chat', 'agentId': owner},
    {'id': 'a-fork', 'agentId': 'a'},
  ],
  'chatMessages': {
    for (final entry in epochs.entries)
      '${entry.key}-chat': [
        for (var i = 0; i < count; i++)
          {
            'id': 'u$i',
            'isUser': true,
            'text': i < 4 ? repeated : '会议记录编号 $i',
            'dreamingCompletion': [entry.key, entry.value],
          },
        if (entry.key == 'a')
          {'id': 'reply', 'isUser': false, 'turnId': 'u0', 'text': '会后事项'},
      ],
    'a-fork': [
      {
        'id': 'fork-question',
        'isUser': true,
        'activitySource': ['a-chat', 'u0'],
      },
      {
        'id': 'fork-reply',
        'isUser': false,
        'turnId': 'fork-question',
        'activitySource': ['a-chat', 'reply'],
      },
    ],
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('orionekox/dreaming-worker');
  late Directory dir;
  late String path;
  late OxMemoryStore store;
  Map<String, dynamic> readChat() => jsonDecode(File(path).readAsStringSync());
  OxMemoryStore reopen() => OxMemoryStore.withStateFile(
    path,
    () => File(path).existsSync() ? readChat() : const {},
  );

  setUp(() {
    dir = Directory.systemTemp.createTempSync('ox-dreaming-worker');
    path = '${dir.path}/state.json';
    store = reopen();
  });
  tearDown(() {
    store.dispose();
    dir.deleteSync(recursive: true);
  });

  String enable(String owner) {
    store.configureBackgroundDreaming(
      owner,
      store.dreamingReview(owner),
      enabled: true,
    );
    return store.dreamingRegistration(owner)!;
  }

  Future<void> prepareLayerReview() async {
    for (var stage = 1; stage <= 5; stage++) {
      expect(
        await store.advanceBackgroundDreaming(
          'a',
          tier: 'standard',
          readChat: readChat,
          allowed: () async => true,
        ),
        isTrue,
      );
    }
    expect(store.dreamingReview('a').background.batch!.stage, 5);
  }

  Future<void> runWorker({
    bool retry = false,
    void Function()? beforeFirstCommit,
  }) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <MethodCall>[];
    var gates = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'open':
          return {'statePath': path, 'tier': 'standard', 'remainingMs': 60000};
        case 'allowed':
          // 工作进程预检、循环、阶段开始后，第四次许可位于首次落盘前。
          if (++gates == 4) beforeFirstCommit?.call();
          return true;
        case 'finished':
          return null;
        default:
          fail('未知工作者通道方法 ${call.method}');
      }
    });
    try {
      await oxRunDreamingWorker();
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
    }
    expect(calls.first.method, 'open');
    expect(calls.last.method, 'finished');
    expect(calls.last.arguments, retry);
  }

  test('工作者按明确的分支回复来源重选批次，保留其他轮次与 Agent', () async {
    final epochs = {'a': enable('a'), 'b': enable('b')};
    final file = File(path)
      ..writeAsStringSync(jsonEncode(chatState(epochs, 50)));
    await prepareLayerReview();
    store.upsert(linkedReply);
    final paused = store.setRecallPaused(linkedReply, paused: true);
    store.upsert(
      const OxMemoryRecord(
        id: 'label-only',
        layer: OxMemoryLayer.l2,
        agentId: 'a',
        sourceSession: 'a-chat',
        content: '只记录来源会话',
        recallPaused: true,
      ),
    );
    store.upsert(
      const OxMemoryRecord(
        id: 'other-owner',
        layer: OxMemoryLayer.l2,
        agentId: 'b',
        sourceSession: 'a-chat',
        sourceTurnId: 'u1',
        content: '其他 Agent 的来源标注',
        recallPaused: true,
      ),
    );

    await runWorker();
    var current = store.dreamingReview('a').background;
    expect(current.batch, isNull);
    expect(current.processed, isEmpty);
    expect(current.drafts, isEmpty);
    expect(store.dreamingReview('b').background.processed, hasLength(50));

    final expanded = jsonEncode(chatState(epochs, 51));
    file.writeAsStringSync(expanded);
    await runWorker();
    current = store.dreamingReview('a').background;
    final first = jsonEncode(['a-chat', 'u0']);
    expect(current.processed, hasLength(50));
    expect(current.processed, isNot(contains(first)));
    expect(current.drafts.single.sources.map((ref) => ref.turn), [
      'u1',
      'u2',
      'u3',
    ]);
    expect(current.lastReports.last, contains('0 条既有长期原文'));
    expect(file.readAsStringSync(), expanded);
    expect(store.recordsOf('a').first.toJson(), paused.toJson());

    final restored = store.setRecallPaused(paused, paused: false);
    file.writeAsStringSync(jsonEncode(chatState(epochs, 100)));
    await runWorker();
    current = store.dreamingReview('a').background;
    expect(current.processed, contains(first));
    expect(current.processed, hasLength(100));
    expect(restored.toJson(), linkedReply.toJson());
  });

  test('压缩后的检查点可续跑，分支回复暂停后草稿采用也会重验来源', () async {
    final epoch = enable('a');
    final image = chatState({'a': epoch}, 50);
    final messages = image['chatMessages']['a-chat'] as List;
    messages.insert(1, messages.removeLast());
    File(path).writeAsStringSync(jsonEncode(image));
    await prepareLayerReview();
    final persistence = OxPersistenceService(filePath: path);
    final runtime = OxChatRuntimeController(
      persistence: persistence,
      seedInitialDemo: false,
    );
    addTearDown(runtime.dispose);
    runtime.switchSession('a-chat');
    expect(runtime.compactLocalSessionHistory(keepRecent: 2).ok, isTrue);
    expect(runtime.messagesOf('a-chat').any((row) => row.id == 'u0'), isFalse);
    expect(
      runtime.messagesOf('a-chat').any((row) => row.id == 'reply'),
      isFalse,
    );
    final compacted = File(path).readAsStringSync();
    final duplicate = readChat();
    final live = duplicate['chatMessages']['a-chat'] as List;
    final archive = live.first[OxLocalCompaction.key] as Map;
    live.add((archive['messages'] as List).first);
    expect(OxDreamingChatSnapshot(duplicate, 'a', epoch).raw, hasLength(49));
    final rebound = readChat();
    rebound['chatSessions'][0]['agentId'] = 'another';
    expect(OxDreamingChatSnapshot(rebound, 'a', epoch).raw, isEmpty);
    store.upsert(linkedReply);
    await runWorker(
      retry: true,
      beforeFirstCommit: () {
        final other = reopen();
        try {
          other.setRecallPaused(linkedReply, paused: true);
        } finally {
          other.dispose();
        }
      },
    );
    var review = store.dreamingReview('a');
    expect(review.background.batch?.stage, 5);
    expect(review.background.drafts, isEmpty);
    expect(review.background.processed, isEmpty);

    await runWorker();
    expect(store.dreamingReview('a').background.batch, isNull);
    final paused = linkedReply.copyWith(recallPaused: true);
    store.setRecallPaused(paused, paused: false);
    await runWorker();
    review = store.dreamingReview('a');
    final item = review.background.drafts.single;
    expect(item.sources.map((r) => r.turn), ['u0', 'u1', 'u2', 'u3']);
    final chat = OxDreamingChatSnapshot(readChat(), 'a', epoch);
    void accept() => store.decideDreaming(
      'a',
      review,
      item.digest,
      background: true,
      accept: true,
      chatSource: (r) =>
          chat.raw[jsonEncode([r.sourceSession, r.sourceTurnId])],
    );

    store.setRecallPaused(linkedReply, paused: true);
    expect(accept, throwsA(isA<OxMemoryStorageException>()));
    expect(
      store.dreamingReview('a').background.drafts.single.digest,
      item.digest,
    );
    store.setRecallPaused(paused, paused: false);
    accept();
    expect(
      store
          .recordsOf('a')
          .where((r) => r.layer == OxMemoryLayer.l2)
          .single
          .content,
      repeated,
    );
    expect(File(path).readAsStringSync(), compacted);
  });

  test('工作者跨批累计原文来源，并在采用和召回前核对压缩原文', () async {
    final epoch = enable('a');
    final file = File(path);
    const original = '把温度计放在阴凉处。';
    Map<String, dynamic> snapshot(int count) {
      final data = chatState({'a': epoch}, count);
      final messages = data['chatMessages']['a-chat'] as List;
      messages.insert(1, messages.removeLast());
      for (final row in messages.where((row) => row['isUser'] == true)) {
        final id = row['id'];
        row['text'] = ['u0', 'u1', 'u99'].contains(id) ? original : '记录 $id';
      }
      return data;
    }

    file.writeAsStringSync(jsonEncode(snapshot(50)));
    final l0 = store.appendL0(
      agentId: 'a',
      turnId: 'baseline',
      sourceSession: 'a-chat',
      content: '保留原始记录。',
    );
    await runWorker();
    expect(store.dreamingReview('a').background.processed, hasLength(50));
    expect(store.dreamingReview('a').background.drafts, isEmpty);
    store.dispose();
    store = reopen();

    file.writeAsStringSync(jsonEncode(snapshot(100)));
    final persistence = OxPersistenceService(filePath: path);
    OxChatRuntimeController openChat() => OxChatRuntimeController(
      persistence: persistence,
      seedInitialDemo: false,
    );
    final runtime = openChat();
    addTearDown(runtime.dispose);
    runtime.switchSession('a-chat');
    expect(runtime.compactLocalSessionHistory(keepRecent: 2).ok, isTrue);
    final compacted = file.readAsStringSync();
    await runWorker();
    final opened = store.dreamingReview('a');
    expect(opened.background.processed, hasLength(100));
    expect(opened.background.lastReports[2], contains('1 组'));
    final draft = opened.background.drafts.single;
    expect(draft.sources.map((ref) => (ref.session, ref.turn)), [
      ('a-chat', 'u0'),
      ('a-chat', 'u1'),
      ('a-chat', 'u99'),
    ]);
    for (final ref in draft.sources.take(2)) {
      final archived = runtime.locateMessageForReading(
        agentId: 'a',
        sessionId: ref.session,
        messageId: ref.turn,
      );
      expect(archived?.archived, isTrue);
      expect(archived?.message.text, original);
    }
    final note = store
        .decideDreaming(
          'a',
          opened,
          draft.digest,
          background: true,
          accept: true,
          chatSource: runtime.dreamingChatSource('a', epoch: epoch),
        )!
        .saved;
    expect(note.content, original);
    expect(note.dreaming?.sources, draft.sources);
    expect(runtime.memorySourceCheck('a', store.recordsOf('a'))(note), isTrue);
    expect(store.recordsOf('a').first.toJson(), l0.toJson());
    expect(file.readAsStringSync(), compacted);

    final modified = readChat();
    final archive =
        modified['chatMessages']['a-chat'][0][OxLocalCompaction.key];
    (archive['messages'] as List).singleWhere(
      (row) => row['id'] == 'u0',
    )['text'] = '把温度计放在日照处。';
    persistence.saveCompactedChatSync(modified);
    final changed = openChat();
    addTearDown(changed.dispose);
    expect(changed.memorySourceCheck('a', store.recordsOf('a'))(note), isFalse);
    expect(store.recordsOf('a').last.dreaming?.sources, draft.sources);
  });

  test('层级评估重验历史来源的原文、暂停状态和 Markdown 冲突', () async {
    final epoch = enable('a');
    final file = File(path);
    const shade = '把温度计放在阴凉处。';
    const light = '把温度计放在日照处。';
    const cabinet = '把记录交给前台。';
    Map<String, dynamic> snapshot(int count) {
      final data = chatState({'a': epoch}, count);
      for (final row in (data['chatMessages']['a-chat'] as List).where(
        (row) => row['isUser'] == true,
      )) {
        row['text'] = switch (row['id']) {
          'u0' || 'u1' || 'u94' || 'u95' || 'u149' => shade,
          'u96' || 'u97' => light,
          'u2' || 'u98' || 'u99' => cabinet,
          final id => '记录 $id',
        };
      }
      return data;
    }

    file.writeAsStringSync(jsonEncode(snapshot(50)));
    await runWorker();
    expect(store.dreamingReview('a').background.drafts, isEmpty);
    final second = snapshot(100);
    file.writeAsStringSync(jsonEncode(second));
    await prepareLayerReview();
    expect(
      store.dreamingReview('a').background.batch!.reports[2],
      contains('2 组'),
    );

    second['chatMessages']['a-chat'][0]['text'] = light;
    file.writeAsStringSync(jsonEncode(second));
    const paused = OxMemoryRecord(
      id: 'linked-note',
      agentId: 'a',
      layer: OxMemoryLayer.l2,
      sourceSession: 'a-chat',
      sourceTurnId: 'u1',
      content: '保留这条手写笔记。',
      recallPaused: true,
    );
    store.upsert(paused);
    final conflict = store.appendL0(
      agentId: 'a',
      turnId: 'u2',
      sourceSession: 'a-chat',
      content: '把记录交给仓库。',
    );
    await runWorker();
    var background = store.dreamingReview('a').background;
    expect(background.drafts, isEmpty);
    expect(background.processed, hasLength(100));
    expect(
      background
          .processedEvidence[OxDreamingInput.keyOf('a-chat', 'u0')]
          ?.digest,
      oxDreamingDigest(shade),
    );

    store.setRecallPaused(paused, paused: false);
    final third = jsonEncode(snapshot(150));
    file.writeAsStringSync(third);
    await runWorker();
    background = store.dreamingReview('a').background;
    expect(background.processed, hasLength(150));
    expect(background.processedEvidence, hasLength(150));
    final draft = background.drafts.single;
    expect(draft.digest, oxDreamingDigest(shade));
    expect(draft.sources.map((ref) => ref.turn), [
      'u0',
      'u1',
      'u94',
      'u95',
      'u149',
    ]);
    expect(
      store.recordsOf('a').first.toJson(),
      paused.copyWith(recallPaused: false).toJson(),
    );
    expect(store.recordsOf('a').last.toJson(), conflict.toJson());
    expect(file.readAsStringSync(), third);
  });
}
