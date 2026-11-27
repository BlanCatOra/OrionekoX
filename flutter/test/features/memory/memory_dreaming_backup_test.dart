import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/backup/ox_java_memory_files.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('ox-review-backup-'));
  tearDown(() => root.deleteSync(recursive: true));
  OxAppProviders app(String name) {
    final providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${root.path}/$name.json'),
    )..restoreFromDisk();
    addTearDown(providers.dispose);
    return providers;
  }

  Future<OxDreamingReview> collect(
    OxMemoryStore store,
    String agent,
    String text, {
    required bool confirm,
    String origin = 'chat',
  }) async {
    for (var i = 0; i < 3; i++) {
      store.upsert(
        OxMemoryRecord(
          id: '$origin-$text-$i',
          agentId: agent,
          layer: OxMemoryLayer.l0,
          content: text,
          sourceSession: '$origin-$text-$i',
          sourceTurnId: 'turn-$i',
        ),
      );
    }
    var job = store.startDreaming(agent, store.dreamingReview(agent));
    await store.scanDreaming(agent, job, active: () => true);
    job = store.dreamingReview(agent);
    if (confirm) {
      store.decideDreaming(agent, job, job.pending.single.digest, accept: true);
    } else {
      store.pauseDreaming(agent, job, paused: true);
    }
    return store.dreamingReview(agent);
  }

  test('单 Agent 备份恢复全部整理来源，同归属新增记录可并存', () async {
    final original = app('original');
    await collect(original.memoryStore, 'ox', '先用铅笔', confirm: true);
    await collect(original.memoryStore, 'other', '用蓝色纸', confirm: false);
    final backup = original.backupService.exportJson(
      OxBackupScope.selectedAgent,
      agentId: 'ox',
    );
    final memory = jsonDecode(backup)['data']['memoryStore'];
    expect((memory['dreaming'] as Map).keys, ['ox']);

    final target = app('target');
    await collect(target.memoryStore, 'ox', '保留本地记录', confirm: true);
    await target.importBackupJson(backup);
    await target.importBackupJson(backup);
    final reopened = app('target').memoryStore;
    final review = reopened.dreamingReview('ox');
    expect(review.confirmed, hasLength(2));
    final restored = review.confirmed.singleWhere(
      (s) => s.digest == oxDreamingDigest('先用铅笔'),
    );
    expect(restored.sources.map((s) => s.session).toSet(), hasLength(3));
    reopened.undoDreaming('ox', review, restored.digest);
    expect(
      reopened
          .recordsOf('ox')
          .where((r) => r.layer == OxMemoryLayer.l2)
          .single
          .content,
      '保留本地记录',
    );
    expect(
      reopened.recordsOf('ox').where((r) => r.layer == OxMemoryLayer.l0),
      hasLength(6),
    );
    expect(reopened.dreamingReview('other').pending, isEmpty);
  });

  test('完整备份可在新安装继续暂停的整理，设置备份不携带来源', () async {
    final original = app('original');
    final paused = await collect(
      original.memoryStore,
      'ox',
      '下周二见',
      confirm: false,
    );
    final settings = original.backupService.exportSnapshot(
      OxBackupScope.settingsOnly,
    );
    expect((settings['data'] as Map).containsKey('memoryStore'), isFalse);
    final target = app('target');
    await target.importBackupJson(
      original.backupService.exportJson(OxBackupScope.all),
    );
    final reopened = app('target').memoryStore;
    final review = reopened.dreamingReview('ox');
    expect(review.paused, isTrue);
    expect(
      review.pending.single.evidenceKey,
      paused.pending.single.evidenceKey,
    );
    reopened.pauseDreaming('ox', review, paused: false);
    reopened.decideDreaming(
      'ox',
      reopened.dreamingReview('ox'),
      review.pending.single.digest,
      accept: true,
    );
    expect(
      reopened
          .recordsOf('ox')
          .where((r) => r.layer == OxMemoryLayer.l2)
          .single
          .content,
      '下周二见',
    );
  });
  test('两台设备确认同一正文后合并六个独立来源，重复恢复与撤销仍可用', () async {
    final first = app('first');
    final second = app('second');
    await collect(
      first.memoryStore,
      'ox',
      '记在周四',
      confirm: true,
      origin: 'first',
    );
    await collect(
      second.memoryStore,
      'ox',
      '记在周四',
      confirm: true,
      origin: 'second',
    );
    final backup = first.backupService.exportJson(
      OxBackupScope.selectedAgent,
      agentId: 'ox',
    );
    await second.importBackupJson(backup);
    final firstMerge = second.memoryStore.dreamingReview('ox');
    await second.importBackupJson(backup);
    final store = app('second').memoryStore;
    final review = store.dreamingReview('ox');
    expect(review.revision, firstMerge.revision);
    final confirmed = review.confirmed.single;
    expect(confirmed.sources.map((s) => s.session).toSet().length, 6);
    expect(
      store.recordsOf('ox').where((r) => r.layer == OxMemoryLayer.l0),
      hasLength(6),
    );
    store.undoDreaming('ox', review, confirmed.digest);
    expect(
      store.recordsOf('ox').where((r) => r.layer == OxMemoryLayer.l2),
      isEmpty,
    );
  });

  test('整理期间导入 Java 备份，恢复后两种来源与原始版本完整', () async {
    final original = app('mixed');
    final store = original.memoryStore;
    final paused = await collect(store, 'ox', '窗边的植物', confirm: false);
    final java = OxJavaMemoryFiles.readZip(
      'test/fixtures/java_memory_backup.zip',
    );
    final preview = store.previewJavaImport(java, {'ox': 'ox'});
    store.pauseDreaming('ox', paused, paused: false);
    final resume = store.dreamingReview('ox');
    expect(store.applyJavaImport(preview), 3);
    store.decideDreaming(
      'ox',
      resume,
      resume.pending.single.digest,
      accept: true,
    );
    final target = app('mixed-restore');
    await target.importBackupJson(
      original.backupService.exportJson(
        OxBackupScope.selectedAgent,
        agentId: 'ox',
      ),
    );
    final restored = app('mixed-restore').memoryStore;
    final old = restored.recordsForLink('ox', id: 'j-station').single;
    expect(old.version, 4);
    expect(old.history.single.number, 1);
    expect(old.javaSource!.channel, 'tool:remember');
    expect(
      restored.dreamingReview('ox').confirmed.single.sources,
      hasLength(3),
    );
    expect(
      restored.applyJavaImport(restored.previewJavaImport(java, {'ox': 'ox'})),
      0,
    );
  });
}
