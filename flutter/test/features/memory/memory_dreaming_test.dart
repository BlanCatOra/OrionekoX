import 'dart:io';

import 'package:orionekox/core/services/memory/ox_core_memory.dart';
import 'package:orionekox/core/services/memory/ox_harness_memory.dart';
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

  test('投影和已保存来源按原消息合并，暂停及其他 Agent 的记录不计数', () async {
    const body = '每周五核对日历';
    record('a', 'stored', body, session: 'one', turn: 'first');
    record('a', 'paused', body, session: 'alias', turn: 'paused', layer: OxMemoryLayer.l1);
    store.setRecallPaused(
      store.recordsForLink('a', id: 'paused', layer: 'L1').single,
      paused: true,
    );
    var summaryText = body;
    OxDreamingTurn? chat(OxMemoryRecord r) {
      final key = (r.sourceSession, r.sourceTurnId);
      final (session, turn) = switch (key) {
        ('fork', 'copy') => ('one', 'first'),
        ('alias', 'paused') => ('pause', 'origin'),
        _ => key,
      };
      return (session: session, turn: turn, text: session == 'two' ? summaryText : body);
    }

    OxMemoryRecord projection(String session, String turn, {
      OxMemoryLayer layer = OxMemoryLayer.l0,
      String agent = 'a',
    }) => OxMemoryRecord(
      id: 'chat:$session:$turn',
      layer: layer,
      agentId: agent,
      content: body,
      sourceSession: session,
      sourceTurnId: turn,
    );
    final seen = [
      projection('one', 'first'),
      projection('fork', 'copy'),
      projection('two', 'summary', layer: OxMemoryLayer.l1),
      projection('pause', 'origin'),
      projection('foreign', 'text', agent: 'b'),
    ];
    Future<OxDreamingReview> scanChat(List<OxMemoryRecord> records) async {
      await store.scanDreaming(
        'a',
        store.startDreaming('a', store.dreamingReview('a')),
        chatSource: chat,
        conversationRecords: records,
        active: () => true,
      );
      return store.dreamingReview('a');
    }

    expect((await scanChat(seen)).pending, isEmpty);
    final ready = await scanChat([...seen, projection('three', 'last')]);
    final suggestion = ready.pending.single;
    expect(suggestion.sources.map((ref) => ref.session), ['one', 'two', 'three']);
    expect(suggestion.sources.map((ref) => ref.fromChat), [false, true, true]);
    expect(suggestion.sources[1].layer, OxMemoryLayer.l1);
    restart();
    final restored = store.dreamingReview('a');
    expect(restored.pending.single.sources, suggestion.sources);
    summaryText = '摘要已更新';
    expect(
      () => store.decideDreaming(
        'a', restored, suggestion.digest, accept: true, chatSource: chat,
      ),
      throwsA(isA<OxMemoryStorageException>()),
    );
    expect(store.dreamingReview('a').pending, hasLength(1));
    expect(store.recordsOf('a'), hasLength(2));
  });

  test('审核更新原笔记并保留正文和多轮来源，历史随 Markdown 与备份恢复', () async {
    const original = OxMemoryRecord(
      id: 'field-note',
      agentId: 'a',
      layer: OxMemoryLayer.l2,
      section: OxMemorySection.current,
      content: 'Amber 档案\n\n    ## 旧正文\n',
      sourceSession: 'archive',
      sourceTurnId: 'entry',
      updatedAt: '2024-02-01',
    );
    store.saveNote(original, createOnly: true);
    final sibling = original.copyWith(
      content: '无关常驻记忆',
      layer: OxMemoryLayer.l3,
    );
    store.saveNote(sibling);
    OxMemoryRecord note() =>
        store.recordsForLink('a', id: original.id, layer: 'L2').single;
    Future<OxMemoryRecord> update(String text, OxMemoryRecord opened) async {
      repeat('a', text);
      final review = await scan('a');
      final suggestion = review.pending.single;
      final preview = store.previewDreamingUpdate(
        'a',
        review,
        suggestion.digest,
      );
      expect(preview.body, text);
      expect(
        preview.targets.map((row) => row.layer),
        containsAll([OxMemoryLayer.l2, OxMemoryLayer.l3]),
      );
      final accepted = store
          .decideDreaming(
            'a',
            review,
            suggestion.digest,
            accept: true,
            replacing: opened,
          )!
          .saved;
      expect(accepted.id, original.id);
      expect(accepted.layer, OxMemoryLayer.l2);
      expect(accepted.content, text);
      expect(accepted.effectiveSection, OxMemorySection.current);
      expect(accepted.dreaming?.sources, suggestion.sources);
      expect(accepted.dreaming?.digest, suggestion.digest);
      return accepted;
    }

    final second = await update('Indigo 档案', note());
    final third = await update('Cobalt 档案', note());
    expect(third.version, 3);
    expect(third.history, [original.currentVersion, second.currentVersion]);
    expect(
      store.recordsForLink('a', id: original.id, layer: 'L3').single.content,
      sibling.content,
    );
    expect(store.search('a', 'Amber'), isEmpty);
    expect(
      store.search('a', 'Indigo').map((hit) => hit.layer),
      everyElement('L0'),
    );
    final scoped = OxHarnessMemory.select(
      agentId: 'a',
      sessionId: third.sourceSession,
      scope: OxHarnessMemoryScope.agent,
      query: 'Amber',
      records: store.recordsForSharing('a'),
      allowedTurns: {
        third.sourceSession: {third.sourceTurnId},
      },
      conversationText: const {},
    );
    expect(scoped.excerpts, isEmpty);

    restart();
    expect(note().toJson(), third.toJson());
    final confirmed = store.dreamingReview('a').confirmed;
    expect(confirmed.map((item) => item.appliedVersionOf(note())?.content), [
      second.content,
      third.content,
    ]);
    expect(
      () => store.undoDreaming(
        'a',
        store.dreamingReview('a'),
        confirmed.last.digest,
      ),
      throwsA(isA<OxMemoryStorageException>()),
    );
    final portable = OxMemoryStore();
    final backedUp = OxMemoryStore();
    addTearDown(portable.dispose);
    addTearDown(backedUp.dispose);
    portable.rebuildFromMarkdown('a', store.exportMarkdown('a'));
    backedUp.restore(store.backupSnapshot());
    for (final restored in [portable, backedUp]) {
      expect(
        restored
            .recordsForLink('a', id: original.id, layer: 'L2')
            .single
            .toJson(),
        third.toJson(),
      );
    }

    final older = store.reviewDreamingUpdate('a', confirmed.first)!;
    expect(older.applied, second.currentVersion);
    expect(older.record.currentVersion, third.currentVersion);
    expect(older.previous, original.currentVersion);
    expect(
      () => store.revertDreamingUpdate(older),
      throwsA(isA<OxMemoryStorageException>()),
    );
    expect(store.reviewDreamingUpdate('b', confirmed.last), isNull);

    final latest = store.reviewDreamingUpdate('a', confirmed.last)!;
    expect(latest.previous, second.currentVersion);
    final previousSource = second.dreaming!.sources.first;
    final peer = open();
    addTearDown(peer.dispose);
    final evidence = peer
        .recordsForLink(
          'a',
          id: previousSource.id,
          layer: previousSource.layer.key,
        )
        .single;
    final paused = peer.setRecallPaused(evidence, paused: true);
    expect(
      () => store.revertDreamingUpdate(latest),
      throwsA(
        isA<OxMemoryStorageException>().having(
          (error) => error.message,
          'message',
          '上一版的整理来源当前不可用。请核对来源。',
        ),
      ),
    );
    expect(note().currentVersion, third.currentVersion);
    peer.setRecallPaused(paused, paused: false);

    store.setRecallPaused(note(), paused: true);
    expect(
      () => store.revertDreamingUpdate(latest),
      throwsA(isA<OxMemoryEditConflict>()),
    );
    final reopened = store.reviewDreamingUpdate('a', confirmed.last)!;
    final reverted = store.revertDreamingUpdate(reopened).saved;
    expect(reverted.id, original.id);
    expect(reverted.agentId, original.agentId);
    expect(reverted.version, 4);
    expect(reverted.history.last, third.currentVersion);
    expect(reverted.recallPaused, true);
    expect(reverted.effectiveSection, original.effectiveSection);
    expect(note().dreaming, second.dreaming);
    expect(note().sourceSession, second.sourceSession);
    expect(note().sourceTurnId, second.sourceTurnId);
    expect(
      OxDreamingEvidence(store.recordsOf('a'), null).verifiesRecord(note()),
      isTrue,
    );
    expect(store.dreamingReview('a').confirmed, hasLength(2));
    restart();
    expect(note().toJson(), reverted.toJson());
    final resultAfterRestart = store.reviewDreamingUpdate('a', confirmed.last)!;
    expect(resultAfterRestart.applied, third.currentVersion);
    expect(resultAfterRestart.record.version, 4);
    expect(
      () => store.revertDreamingUpdate(resultAfterRestart),
      throwsA(isA<OxMemoryStorageException>()),
    );
    store.restoreVersion(note(), 1);
    expect(note().content, original.content);
    expect(note().sourceSession, original.sourceSession);
    expect(note().sourceTurnId, original.sourceTurnId);
    expect(note().dreaming, isNull);
    expect(note().history.map((version) => version.number), [1, 2, 3, 4]);
  });

  test('回退保留常驻笔记和手动来源，并重新应用常驻预算', () async {
    final original = OxMemoryRecord(
      id: 'catalog',
      agentId: 'a',
      layer: OxMemoryLayer.l3,
      content: '目录' * 500,
      sourceSession: '手动登记',
      recallPaused: true,
    );
    store.saveNote(original);
    repeat('a', '更新目录登记时间。');
    final review = await scan('a');
    final updated = store
        .decideDreaming(
          'a',
          review,
          review.pending.single.digest,
          accept: true,
          replacing: original,
        )!
        .saved;
    expect(updated.recallPaused, isTrue);
    final later = OxMemoryRecord(
      id: 'reading',
      agentId: 'a',
      layer: OxMemoryLayer.l3,
      content: '阅读 ' * 750,
    );
    store.saveNote(later);

    final confirmed = store.dreamingReview('a').confirmed.single;
    final opened = store.reviewDreamingUpdate('a', confirmed)!;
    final result = store.revertDreamingUpdate(opened);
    final restored = result.saved;
    expect(restored.id, original.id);
    expect(restored.layer, OxMemoryLayer.l3);
    expect(restored.recallPaused, isTrue);
    expect(restored.version, 3);
    expect(restored.content, original.content);
    expect(restored.sourceSession, original.sourceSession);
    expect(restored.dreaming, isNull);
    expect(restored.history, [original.currentVersion, updated.currentVersion]);
    final moved = result.movedToLongTerm.single;
    expect(moved.id, later.id);
    expect(moved.layer, OxMemoryLayer.l2);
    expect(moved.content, later.content);
    expect(store.search('a', '阅读').single.layer, 'L2');
  });

  test('已移动的更新可回查历史，已删除的更新不能关联其他 Agent', () async {
    record('a', 'target', '原始笔记', layer: OxMemoryLayer.l2);
    final original = store
        .recordsForLink('a', id: 'target', layer: 'L2')
        .single;
    repeat('a', '整理后的笔记');
    final review = await scan('a');
    final updated = store
        .decideDreaming(
          'a',
          review,
          review.pending.single.digest,
          accept: true,
          replacing: original,
        )!
        .saved;
    final confirmed = store.dreamingReview('a').confirmed.single;
    final opened = store.reviewDreamingUpdate('a', confirmed)!;
    store.rebuildFromMarkdown('b', store.exportMarkdown('a'));

    final moved = store
        .saveNote(updated.copyWith(layer: OxMemoryLayer.l3), replacing: updated)
        .saved;
    expect(
      () => store.revertDreamingUpdate(opened),
      throwsA(isA<OxMemoryEditConflict>()),
    );
    final movedReview = store.reviewDreamingUpdate('a', confirmed)!;
    expect(movedReview.record.layer, OxMemoryLayer.l3);
    expect(movedReview.previous, original.currentVersion);
    expect(
      () => store.revertDreamingUpdate(movedReview),
      throwsA(isA<OxMemoryStorageException>()),
    );

    store.remove('a', moved.id, moved.layer, opened: moved);
    expect(store.reviewDreamingUpdate('a', confirmed), isNull);
    expect(
      store.recordsForLink('b', id: 'target', layer: 'L2').single.content,
      updated.content,
    );
  });

  test('并发修改、移动和删除目标时保留候选和当前记忆', () async {
    record('a', 'target', '需要更新的笔记', layer: OxMemoryLayer.l2);
    record('b', 'target', '其他 Agent 的笔记', layer: OxMemoryLayer.l2);
    repeat('a', '审核过的新事实');
    final review = await scan('a');
    final digest = review.pending.single.digest;
    OxMemoryRecord target() =>
        store.previewDreamingUpdate('a', review, digest).targets.single;
    void confirm(OxMemoryRecord opened) => store.decideDreaming(
      'a',
      review,
      digest,
      accept: true,
      replacing: opened,
    );
    expect(
      () => confirm(store.recordsOf('b').single),
      throwsA(isA<OxMemoryEditConflict>()),
    );

    final other = open();
    addTearDown(other.dispose);
    var opened = target();
    other.saveNote(opened.copyWith(content: '另一窗口已保存'), replacing: opened);
    expect(
      () => confirm(opened),
      throwsA(
        isA<OxMemoryEditConflict>().having(
          (error) => error.current?.content,
          '已保存的正文',
          '另一窗口已保存',
        ),
      ),
    );
    opened = target();
    other.saveNote(opened.copyWith(layer: OxMemoryLayer.l3), replacing: opened);
    expect(() => confirm(opened), throwsA(isA<OxMemoryEditConflict>()));
    opened = target();
    other.remove('a', opened.id, opened.layer, opened: opened);
    expect(() => confirm(opened), throwsA(isA<OxMemoryEditConflict>()));
    expect(store.dreamingReview('a').revision, review.revision);
    expect(store.dreamingReview('a').pending.single.digest, digest);
    expect(store.dreamingReview('a').confirmed, isEmpty);
    expect(store.recordsOf('a').where((row) => row.isLongTerm), isEmpty);
    expect(store.recordsOf('b').single.content, '其他 Agent 的笔记');
  });

  test('复核剩余来源后保留常驻层和旧版本，提交前核对暂停及其他 Agent 的记录', () async {
    const text = '周五核对画册登记。';
    repeat('a', text);
    final job = await scan('a');
    final suggestion = job.pending.single;
    final note = store
        .decideDreaming('a', job, suggestion.digest, accept: true)!
        .saved;
    final core = store
        .saveNote(
          note.copyWith(layer: OxMemoryLayer.l3, content: '核准的画册登记摘要'),
          replacing: note,
        )
        .saved;
    List<String> automaticCore() {
      final rows = store.readCurrentRecords('a');
      return OxCoreMemory.select(
        'a',
        rows,
        sourceAvailable: OxDreamingEvidence.recallCheck(rows),
      ).entries;
    }

    expect(automaticCore(), [core.content]);
    final unavailable = store
        .recordsOf('a')
        .firstWhere((row) => row.id == suggestion.sources.last.id);
    store.setRecallPaused(unavailable, paused: true);
    expect(automaticCore(), isEmpty);
    final opened = store.setRecallPaused(core, paused: true);
    final first = suggestion.sources.first;
    record(
      'a',
      'same-turn',
      text,
      session: first.session,
      turn: first.turn,
      layer: OxMemoryLayer.l1,
    );
    record('b', 'other-agent', text);
    expect(store.previewDreamingSourceRevisions(opened), isEmpty);

    record('a', 'replacement', text);
    final revision = store.previewDreamingSourceRevisions(opened).single;
    expect(revision.original, text);
    expect(revision.body, core.content);
    expect(revision.provenance.sources.map((source) => source.id), [
      ...suggestion.sources.take(2).map((source) => source.id),
      'replacement',
    ]);

    final other = open();
    addTearDown(other.dispose);
    final replacement = other
        .readCurrentRecords('a')
        .singleWhere((row) => row.id == 'replacement');
    final paused = other.setRecallPaused(replacement, paused: true);
    expect(
      () => store.saveDreamingSourceRevision(revision, content: revision.body),
      throwsA(isA<OxMemoryStorageException>()),
    );
    expect(
      other
          .recordsOf('a')
          .singleWhere((row) => row.id == opened.id)
          .currentVersion,
      opened.currentVersion,
    );
    other.setRecallPaused(paused, paused: false);
    final before = store
        .readCurrentRecords('a')
        .where((row) => !row.isLongTerm)
        .map((row) => row.toJson())
        .toList();
    final saved = store
        .saveDreamingSourceRevision(revision, content: revision.body)
        .saved;
    expect(saved.layer, OxMemoryLayer.l3);
    expect(saved.agentId, opened.agentId);
    expect(saved.history, [...opened.history, opened.currentVersion]);
    expect(saved.version, opened.version + 1);
    expect(saved.dreaming, revision.provenance);
    expect(saved.recallPaused, isTrue);
    expect(automaticCore(), isEmpty);
    expect(
      store
          .recordsOf('a')
          .where((row) => !row.isLongTerm)
          .map((row) => row.toJson()),
      before,
    );
    final resumed = store.setRecallPaused(saved, paused: false);
    expect(automaticCore(), [resumed.content]);

    restart();
    expect(
      store.recordsOf('a').singleWhere((row) => row.id == opened.id).toJson(),
      resumed.toJson(),
    );
    expect(automaticCore(), [saved.content]);
  });

  test('曾出现但已替换的长期原文保留在历史，后续整理不会重新加入长期层', () async {
    record('a', 'target', '已经过去的工作安排', layer: OxMemoryLayer.l2);
    repeat('a', '目前的工作安排');
    final current = await scan('a');
    final opened = store.recordsForLink('a', id: 'target', layer: 'L2').single;
    final changed = store
        .decideDreaming(
          'a',
          current,
          current.pending.single.digest,
          accept: true,
          replacing: opened,
        )!
        .saved;
    expect(changed.history.single.content, opened.content);
    repeat('a', opened.content);
    expect((await scan('a')).pending, isEmpty);
    expect(
      store.recordsOf('a').where((row) => row.isLongTerm).single.content,
      changed.content,
    );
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
