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
}
