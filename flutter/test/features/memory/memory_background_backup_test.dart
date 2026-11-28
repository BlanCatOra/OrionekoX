import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('ox-memory-archive-'));
  tearDown(() => root.deleteSync(recursive: true));
  OxAppProviders app(String name) {
    final result = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${root.path}/$name.json'),
    )..restoreFromDisk();
    addTearDown(result.dispose);
    return result;
  }

  String enroll(OxMemoryStore store) {
    store.configureBackgroundDreaming(
      'ox',
      store.dreamingReview('ox'),
      enabled: true,
    );
    return store.dreamingReview('ox').background.epoch;
  }

  Map<String, dynamic> chat(Map<String, String> sessions) => {
    'agents': [
      {'id': 'ox'},
    ],
    'chatSessions': [
      for (final id in sessions.keys) {'id': id, 'agentId': 'ox'},
    ],
    'chatMessages': {
      for (final entry in sessions.entries)
        entry.key: [
          for (var i = 0; i < 50; i++)
            {
              'isUser': true,
              'id': 'u$i',
              'text': i < 3 ? '记得给${entry.key}浇水' : '${entry.key} 的第 $i 条记录',
              'dreamingCompletion': ['ox', entry.value],
            },
        ],
    },
  };
  Future<void> advance(
    OxMemoryStore store,
    Map<String, dynamic> state,
    int steps,
  ) async {
    for (var i = 0; i < steps; i++) {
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
  }

  test('两台设备分别登记的后台整理可以恢复，保留暂停状态与两组真实来源', () async {
    final original = app('paper');
    final other = app('ink');
    final a = enroll(original.memoryStore), b = enroll(other.memoryStore);
    expect(a, isNot(b));
    final combined = chat({'paper': a, 'ink': b});
    await advance(original.memoryStore, chat({'paper': a}), 6);
    final edited = original.memoryStore.dreamingReview('ox');
    original.memoryStore.editBackgroundDraft(
      'ox',
      edited,
      edited.background.drafts.single.digest,
      '窗边用米色盆',
    );
    await advance(other.memoryStore, chat({'ink': b}), 2);
    final checkpoint = other.memoryStore.dreamingReview('ox');
    other.memoryStore.configureBackgroundDreaming(
      'ox',
      checkpoint,
      enabled: false,
    );
    final backup = original.backupService.exportJson(
      OxBackupScope.selectedAgent,
      agentId: 'ox',
    );
    await other.importBackupJson(backup);
    final restored = app('ink').memoryStore;
    final job = restored.dreamingReview('ox');
    expect(job.background.enabled, isFalse);
    expect(job.background.epoch, b);
    expect(job.background.batch!.stage, 2);
    expect(job.background.processed, hasLength(50));
    expect(job.background.drafts.single.editedText, '窗边用米色盆');
    restored.configureBackgroundDreaming('ox', job, enabled: true);
    await advance(restored, combined, 4);
    final finished = restored.dreamingReview('ox');
    expect(finished.background.processed, hasLength(100));
    expect(finished.background.drafts, hasLength(2));
    final target = app('third');
    await target.importBackupJson(
      app('ink').backupService.exportJson(OxBackupScope.all),
    );
    final roundTrip = target.memoryStore.dreamingReview('ox');
    expect(roundTrip.background.processed, hasLength(100));
    expect(roundTrip.background.drafts, hasLength(2));
  });
  test('两个登记各有进行中的批次，恢复后逐批核对原消息，保留手改草稿', () async {
    final source = app('left');
    final target = app('right');
    final a = enroll(source.memoryStore);
    final b = enroll(target.memoryStore);
    final data = chat({'left': a, 'right': b});
    await advance(source.memoryStore, chat({'left': a}), 2);
    await advance(target.memoryStore, chat({'right': b}), 3);
    await target.importBackupJson(
      source.backupService.exportJson(OxBackupScope.all),
    );
    final store = target.memoryStore;
    var review = store.dreamingReview('ox');
    expect(review.background.batch!.stage, 3);
    expect(review.background.restoredEpochs, contains(a));
    await advance(store, data, 9);
    review = store.dreamingReview('ox');
    expect(review.background.processed, hasLength(100));
    final suggestion = review.background.drafts.singleWhere(
      (d) => d.sources.first.session == 'left',
    );
    store.editBackgroundDraft('ox', review, suggestion.digest, '给窗边的薄荷浇水');
    review = store.dreamingReview('ox');
    final eligible = OxDreamingChatSnapshot(
      data,
      'ox',
      b,
      restoredEpochs: review.background.restoredEpochs,
    );
    store.decideDreaming(
      'ox',
      review,
      suggestion.digest,
      accept: true,
      background: true,
      chatSource: (r) =>
          eligible.raw[jsonEncode([r.sourceSession, r.sourceTurnId])],
    );
    final exported = target.backupService.exportJson(OxBackupScope.all);
    await source.importBackupJson(exported);
    await source.importBackupJson(exported);
    final cold = app('left').memoryStore;
    final restored = cold.dreamingReview('ox');
    expect(restored.confirmed.single.editedText, '给窗边的薄荷浇水');
    expect(cold.recordsOf('ox').single.content, '给窗边的薄荷浇水');
    cold.undoDreaming('ox', restored, suggestion.digest);
    expect(cold.recordsOf('ox'), isEmpty);
  });

  test('同一批次从较新的恢复点继续，重复导入旧备份不会重启已整理轮次', () async {
    final source = app('source');
    final epoch = enroll(source.memoryStore);
    final data = chat({'chat': epoch});
    await advance(source.memoryStore, data, 1);
    final older = source.backupService.exportJson(OxBackupScope.all);
    await advance(source.memoryStore, data, 3);
    final newer = source.backupService.exportJson(OxBackupScope.all);
    final target = app('target');
    await target.importBackupJson(older);
    await target.importBackupJson(newer);
    final s = target.memoryStore;
    expect(s.dreamingReview('ox').background.batch!.stage, 4);
    await advance(s, data, 2);
    await target.importBackupJson(older);
    final latest = s.dreamingReview('ox');
    expect(latest.background.batch, isNull);
    expect(latest.background.processed, hasLength(50));
    expect(
      await s.advanceBackgroundDreaming(
        'ox',
        tier: 'standard',
        readChat: () => data,
        allowed: () async => true,
      ),
      isFalse,
    );
  });

  test('恢复的历史来源可参与进行中的重复聚类，旧备份保留原处理进度', () async {
    final source = app('source');
    final target = app('target');
    final sourceEpoch = enroll(source.memoryStore);
    final targetEpoch = enroll(target.memoryStore);
    final saved = chat({'garden': sourceEpoch, 'porch': targetEpoch});
    const original = '工具放回水槽旁。';
    for (final session in ['garden', 'porch']) {
      final rows = saved['chatMessages'][session] as List;
      for (var i = 0; i < rows.length; i++) {
        rows[i]['text'] = i < (session == 'garden' ? 2 : 1)
            ? original
            : '$session 记录 $i';
      }
    }
    await advance(source.memoryStore, saved, 6);
    expect(source.memoryStore.dreamingReview('ox').background.drafts, isEmpty);
    await advance(target.memoryStore, saved, 5);
    final store = target.memoryStore;
    expect(
      store.dreamingReview('ox').background.batch!.reports[2],
      contains('0 组'),
    );

    final backup = source.backupService.exportJson(
      OxBackupScope.selectedAgent,
      agentId: 'ox',
    );
    final legacy = jsonDecode(backup);
    final legacyBackground =
        legacy['data']['memoryStore']['dreaming']['ox']['background'] as Map;
    legacyBackground.remove('processedEvidence');
    await target.importBackupJson(jsonEncode(legacy));
    final old = store.dreamingReview('ox').background;
    expect(old.processed, hasLength(50));
    expect(old.processedEvidence, isEmpty);
    expect(old.batch!.stage, 5);

    final wrongEvidence = jsonDecode(backup);
    final wrongBackground =
        wrongEvidence['data']['memoryStore']['dreaming']['ox']['background'];
    wrongBackground['processedEvidence'][0][1] = 'outside';
    final before = store.backupSnapshot();
    await expectLater(
      target.importBackupJson(jsonEncode(wrongEvidence)),
      throwsA(isA<OxMemoryStorageException>()),
    );
    expect(store.backupSnapshot(), before);

    await target.importBackupJson(backup);
    final imported = store.backupSnapshot();
    await target.importBackupJson(backup);
    expect(store.backupSnapshot(), imported);
    final halfway = store.dreamingReview('ox').background;
    expect(halfway.processedEvidence, hasLength(50));
    expect(halfway.batch!.stage, 5);
    await advance(store, saved, 1);
    final combined = store.dreamingReview('ox').background;
    expect(combined.processed, hasLength(100));
    expect(combined.processedEvidence, hasLength(100));
    expect(
      combined.drafts.single.sources.map((ref) => (ref.session, ref.turn)),
      [('garden', 'u0'), ('garden', 'u1'), ('porch', 'u0')],
    );
  });

  test('无效后台检查点在备份写入前返回可读错误', () async {
    final source = app('bad-source');
    final epoch = enroll(source.memoryStore);
    await advance(source.memoryStore, chat({'chat': epoch}), 1);
    final raw =
        jsonDecode(source.backupService.exportJson(OxBackupScope.all)) as Map;
    final bg =
        raw['data']['memoryStore']['dreaming']['ox']['background'] as Map;
    bg['processed'] = [44];
    final target = app('bad-target');
    enroll(target.memoryStore);
    final before = target.memoryStore.backupSnapshot();
    await expectLater(
      target.importBackupJson(jsonEncode(raw)),
      throwsA(isA<OxMemoryStorageException>()),
    );
    expect(target.memoryStore.backupSnapshot(), before);
  });
}
