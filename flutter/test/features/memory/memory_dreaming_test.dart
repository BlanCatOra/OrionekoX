import 'dart:io';

import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';

void main() {
  late Directory root;
  late OxMemoryStore store;
  OxMemoryStore open() =>
      OxMemoryStore.withStateFile('${root.path}/test.json', () => {});
  void restart() {
    store.dispose();
    store = open();
  }

  void record(
    String agent,
    String id,
    String text, {
    String? turn,
    String? session,
    OxMemoryLayer layer = OxMemoryLayer.l0,
  }) {
    store.upsert(
      OxMemoryRecord(
        id: id,
        agentId: agent,
        content: text,
        layer: layer,
        sourceSession: session ?? 'session-$id',
        sourceTurnId: turn ?? 'turn-$id',
      ),
    );
  }

  void repeat(String agent, String text) {
    for (var i = 0; i < 3; i++) {
      record(agent, '$text-$i', text);
    }
  }

  Future<OxDreamingReview> scan(
    String owner, {
    OxDreamingChatSource? source,
  }) async {
    final job = store.startDreaming(owner, store.dreamingReview(owner));
    await store.scanDreaming(
      owner,
      job,
      chatSource: source,
      active: () => true,
    );
    return store.dreamingReview(owner);
  }

  setUp(() {
    root = Directory.systemTemp.createTempSync('ox-dreaming-');
    store = open();
  });
  tearDown(() {
    store.dispose();
    root.deleteSync(recursive: true);
  });

  test('三次独立重复才生成候选，同轮多份、其他 Agent、近似以及已有 L2 不计', () async {
    repeat('a', '使用刚烧开的水。');
    record('a', '1', '使用刚烧开的水！');
    record('a', '2', '使用刚烧开的水！');
    record('b', '3', '使用刚烧开的水！');
    record('a', 'x', '另一条。', session: 'one', turn: 'one');
    record(
      'a',
      'y',
      '另一条。',
      session: 'one',
      turn: 'one',
      layer: OxMemoryLayer.l1,
    );
    record('a', 'z', '另一条。');
    repeat('a', '留在原来的 L2。');
    record('a', 'long', '留在原来的 L2。', layer: OxMemoryLayer.l2);
    final job = await scan('a');
    expect(job.pending, hasLength(1));
    expect(job.pending.single.sources.map((r) => r.turn).toSet(), hasLength(3));
    expect(job.pending.single.digest, oxDreamingDigest('使用刚烧开的水。'));
    expect(store.recordsOf('a').where((r) => r.isLongTerm), hasLength(1));
    expect(store.dreamingReview('b').phase, OxDreamingPhase.ready);
  });

  test('暂停的记忆不进入按需整理，已经扫描的建议也不能再使用它', () async {
    repeat('a', '每周核对档案。');
    final review = await scan('a');
    expect(review.pending, hasLength(1));
    final selected = store.recordsOf('a').last;
    final paused = store.setRecallPaused(selected, paused: true);
    expect(
      () => store.decideDreaming(
        'a',
        review,
        review.pending.single.digest,
        accept: true,
      ),
      throwsA(isA<OxMemoryStorageException>()),
    );
    store.cancelDreaming('a', store.dreamingReview('a'));
    expect((await scan('a')).pending, isEmpty);
    store.setRecallPaused(paused, paused: false);
    expect((await scan('a')).pending, hasLength(1));
  });

  test('查找被中止不写候选，按已保存阶段恢复、暂停、继续；确认和撤销随 Markdown 原子落盘', () async {
    repeat('a', '分行记录结果');
    repeat('b', '分行记录结果');
    var job = store.startDreaming('a', store.dreamingReview('a'));
    await store.scanDreaming('a', job, active: () => false);
    restart();
    job = store.dreamingReview('a');
    expect(job.phase, OxDreamingPhase.scanning);
    await store.scanDreaming('a', job, active: () => true);
    job = store.dreamingReview('a');
    store.pauseDreaming('a', job, paused: true);
    restart();
    job = store.dreamingReview('a');
    expect(job.paused, isTrue);
    expect(job.pending, hasLength(1));
    expect(
      () => store.decideDreaming(
        'a',
        job,
        job.pending.single.digest,
        accept: true,
      ),
      throwsA(isA<OxMemoryStorageException>()),
    );
    store.pauseDreaming('a', job, paused: false);
    job = store.dreamingReview('a');
    final candidate = job.pending.single;
    store.decideDreaming('a', job, candidate.digest, accept: true);
    expect(
      () => store.decideDreaming('a', job, candidate.digest, accept: true),
      throwsA(isA<OxMemoryStorageException>()),
    );
    restart();
    job = store.dreamingReview('a');
    expect(job.phase, OxDreamingPhase.finished);
    expect(job.confirmed.single.sources, hasLength(3));
    final saved = store.recordsOf('a').singleWhere((r) => r.isLongTerm);
    expect(saved.content, '分行记录结果');
    expect(store.sourceOf('a', saved)?.content, saved.content);
    expect(store.recordsOf('b').where((r) => r.isLongTerm), isEmpty);
    store.undoDreaming('a', job, candidate.digest);
    restart();
    expect(store.recordsOf('a'), hasLength(3));
    expect(store.dreamingReview('a').confirmed, isEmpty);
  });

  test('来源或产物由另一编辑者更改后，旧建议和撤销不修改用户数据', () async {
    repeat('a', '旧原文');
    var job = await scan('a');
    final digest = job.pending.single.digest;
    final other = open();
    final original = other.recordsOf('a').first;
    other.upsert(original.copyWith(content: '改过的原文'), replacing: original);
    other.dispose();
    expect(
      () => store.decideDreaming('a', job, digest, accept: true),
      throwsA(isA<OxMemoryStorageException>()),
    );
    expect(store.recordsOf('a').where((r) => r.isLongTerm), isEmpty);
    store.cancelDreaming('a', job);
    record('a', '补充', '旧原文');
    job = await scan('a');
    store.decideDreaming('a', job, digest, accept: true);
    job = store.dreamingReview('a');
    final result = store.recordsOf('a').singleWhere((r) => r.isLongTerm);
    store.upsert(result.copyWith(content: '后续本人编辑'), replacing: result);
    expect(
      () => store.undoDreaming('a', job, digest),
      throwsA(isA<OxMemoryStorageException>()),
    );
    expect(
      store.recordsOf('a').singleWhere((r) => r.isLongTerm).content,
      '后续本人编辑',
    );
  });

  test('拒绝同一份证据后不会重新建议，有新独立来源时可重新核对', () async {
    repeat('a', '相同说明');
    final old = await scan('a');
    store.decideDreaming('a', old, old.pending.single.digest, accept: false);
    restart();
    expect((await scan('a')).pending, isEmpty);
    record('a', 'fourth', '相同说明');
    expect((await scan('a')).pending.single.sources, hasLength(4));
  });

  test('只给 L1 原文匹配的归属轮次计数，分支重复回指不产生额外来源', () async {
    for (final id in ['one', 'two', 'fork', 'changed', 'third']) {
      record('a', id, '茶叶规格', layer: OxMemoryLayer.l1);
    }
    OxDreamingTurn? source(OxMemoryRecord r) => switch (r.id) {
      'changed' => (session: 's', turn: 'changed', text: '修改后的茶叶规格'),
      'fork' => (session: 's', turn: 'one', text: r.content),
      _ => (session: 's', turn: r.id, text: r.content),
    };
    final result = await scan('a', source: source);
    expect(result.pending.single.sources.map((r) => r.turn), [
      'one',
      'two',
      'third',
    ]);
    expect(
      () => store.decideDreaming(
        'a',
        result,
        result.pending.single.digest,
        accept: true,
      ),
      throwsA(isA<OxMemoryStorageException>()),
    );
    store.decideDreaming(
      'a',
      result,
      result.pending.single.digest,
      accept: true,
      chatSource: source,
    );
    expect(
      store.recordsOf('a').singleWhere((r) => r.isLongTerm).sourceTurnId,
      'one',
    );
  });

  test('两个 Agent 同版本相同原文也不能交叉确认；取消不修改原记忆', () async {
    repeat('a', '同一句');
    repeat('b', '同一句');
    final a = await scan('a');
    final b = await scan('b');
    expect(a.revision, b.revision);
    expect(
      () => store.decideDreaming('b', a, a.pending.single.digest, accept: true),
      throwsA(isA<OxMemoryStorageException>()),
    );
    store.cancelDreaming('a', a);
    restart();
    expect(store.dreamingReview('a').phase, OxDreamingPhase.ready);
    expect(store.dreamingReview('b').pending, hasLength(1));
    expect(store.recordsOf('a').where((r) => r.isLongTerm), isEmpty);
  });
  test('写盘中断不发布记忆或推进进度，恢复原文件后原建议可重试', () async {
    repeat('a', '保存确认');
    var opened = await scan('a');
    final path = File(store.markdownPath!);
    final hold = path.renameSync('${path.path}.before');
    expect(
      () => store.decideDreaming(
        'a',
        opened,
        opened.pending.single.digest,
        accept: true,
      ),
      throwsA(isA<OxMemoryStorageException>()),
    );
    expect(store.recordsOf('a').where((r) => r.isLongTerm), isEmpty);
    hold.renameSync(path.path);
    opened = store.dreamingReview('a');
    expect(opened.pending, hasLength(1));
    store.decideDreaming(
      'a',
      opened,
      opened.pending.single.digest,
      accept: true,
    );
    expect(store.recordsOf('a').where((r) => r.isLongTerm), hasLength(1));
  });

  test('回读真实聊天归属，分支与原发言仅记一次，重新改绑到另一 Agent 后不能确认', () async {
    final disk = OxPersistenceService(filePath: '${root.path}/chats.json');
    final sessionOwners = {
      's1': 'a',
      's2': 'a',
      'branch': 'a',
      's3': 'a',
      's4': 'b',
    };
    disk.saveSync({
      'sessionId': 's3',
      'chatSessions': [
        for (final e in sessionOwners.entries)
          OxChatSessionMeta(
            id: e.key,
            title: e.key,
            agentId: e.value,
            updatedAt: '',
          ).toJson(),
      ],
      'chatMessages': {
        for (final s in sessionOwners.keys)
          s: [
            {
              'id': 'msg',
              'isUser': true,
              'text': '核对聊天原文',
              if (s == 'branch') 'activitySource': ['s1', 'msg'],
            },
          ],
      },
    });
    final runtime = OxChatRuntimeController(
      persistence: disk,
      seedInitialDemo: false,
    );
    addTearDown(runtime.dispose);
    for (final s in sessionOwners.keys) {
      record(
        'a',
        s,
        '核对聊天原文',
        session: s,
        turn: 'msg',
        layer: OxMemoryLayer.l1,
      );
    }
    final job = await scan('a', source: runtime.dreamingChatSource('a'));
    expect(job.pending.single.sources.map((s) => s.session), [
      's1',
      's2',
      's3',
    ]);
    runtime.updateActiveSessionBinding(agentId: 'b');
    expect(
      () => store.decideDreaming(
        'a',
        job,
        job.pending.single.digest,
        accept: true,
        chatSource: runtime.dreamingChatSource('a'),
      ),
      throwsA(isA<OxMemoryStorageException>()),
    );
    expect(store.recordsOf('a').where((r) => r.isLongTerm), isEmpty);
  });
}
