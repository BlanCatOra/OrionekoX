import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/memory/ox_core_memory.dart';
import 'package:orionekox/core/services/memory/ox_core_memory_receipt.dart';
import 'package:orionekox/core/services/memory/ox_harness_memory.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/memory/ox_memory_markdown_file.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';

void main() {
  const leaf = OxMemoryRecord(
    agentId: 'library',
    id: 'shelf',
    layer: OxMemoryLayer.l2,
    content: '旧墨 amber\n    ## 旧标题\n- Layer: L3\n"单行"\n',
    sourceSession: 'archive',
    sourceTurnId: 'first',
    updatedAt: '原记录时间',
  );
  const fresh = '新墨 indigo';
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('ox-memory-version-'));
  tearDown(() => root.deleteSync(recursive: true));

  OxAppProviders open(String name) {
    final p = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${root.path}/$name.json'),
    );
    p.restoreFromDisk();
    addTearDown(p.dispose);
    return p;
  }

  test('正文历史通过 Markdown、设备重启与备份流转，索引及 Harness 只召回当前正文', () async {
    final store = open('first').memoryStore;
    store.upsert(leaf);
    store.upsert(
      leaf.copyWith(
        content: fresh,
        sourceSession: 'work',
        sourceTurnId: 'next',
        updatedAt: '新记录时间',
      ),
      replacing: leaf,
    );
    final saved = store.recordsOf('library').single;
    expect(saved.version, 2);
    expect(saved.history.single, leaf.currentVersion);
    expect(store.search('library', 'amber'), isEmpty);
    expect(store.search('library', 'indigo').single.id, 'shelf');
    for (final (query, isEmpty) in [('amber', true), ('indigo', false)]) {
      final memory = OxHarnessMemory.select(
        agentId: 'library',
        sessionId: 'work',
        scope: OxHarnessMemoryScope.agent,
        query: query,
        records: store.recordsForSharing('library'),
        allowedTurns: {
          'work': {'next'},
        },
        conversationText: {},
      );
      expect(memory.excerpts.isEmpty, isEmpty);
      expect(
        memory.excerpts.map((e) => e.content),
        isNot(contains(leaf.content)),
      );
    }
    final restarted = open('first').memoryStore;
    expect(restarted.recordsOf('library').single.toJson(), saved.toJson());
    final imported = open('markdown').memoryStore;
    expect(
      imported.rebuildFromMarkdown('portable', store.exportMarkdown('library')),
      1,
    );
    final portable = imported.recordsOf('portable').single;
    expect(portable.history, saved.history);
    expect(portable.agentId, 'portable');
    final target = open('backup');
    await target.importBackupJson(
      jsonEncode({
        'format': 'orionekox.backup',
        'version': 1,
        'data': {OxMemoryStore.backupKey: store.backupSnapshot()},
      }),
    );
    final backup = open('backup').memoryStore;
    final fromBackup = backup.recordsOf('library').single;
    expect(fromBackup.toJson(), saved.toJson());
    backup.restoreVersion(fromBackup, 1);
    final restored = backup.recordsOf('library').single;
    expect(restored.version, 3);
    expect(restored.content, leaf.content);
    expect(restored.sourceSession, 'work');
    expect(restored.sourceTurnId, 'next');
    expect(restored.history.last, saved.currentVersion);
    expect(backup.search('library', 'indigo'), isEmpty);
    expect(backup.search('library', 'amber').single.id, 'shelf');
  });

  test('同一时间改回同文仍能识别陈旧编辑，恢复只命中原 Agent、层级、标识', () {
    final store = open('shared').memoryStore;
    final otherAgent = leaf.copyWith(agentId: 'garden');
    final sameIdL3 = leaf.copyWith(layer: OxMemoryLayer.l3);
    for (final row in [leaf, otherAgent, sameIdL3]) {
      store.upsert(row);
    }
    final otherWriter = open('shared').memoryStore;
    otherWriter.upsert(leaf.copyWith(content: fresh), replacing: leaf);
    final second = otherWriter
        .recordsForLink('library', id: 'shelf', layer: 'L2')
        .single;
    otherWriter.upsert(leaf, replacing: second);
    expect(
      () => store.upsert(leaf.copyWith(content: '旧窗口草稿'), replacing: leaf),
      throwsA(isA<OxMemoryStorageException>()),
    );
    expect(
      () => store.restoreVersion(second, 1),
      throwsA(isA<OxMemoryStorageException>()),
    );
    final current = store
        .recordsForLink('library', id: 'shelf', layer: 'L2')
        .single;
    expect(current.updatedAt, leaf.updatedAt);
    expect(current.version, 3);
    expect(current.content, leaf.content);
    store.restoreVersion(current, 2);
    expect(
      store.recordsForLink('library', id: 'shelf', layer: 'L2').single.content,
      fresh,
    );
    expect(store.recordsOf('garden').single.toJson(), otherAgent.toJson());
    expect(
      store.recordsForLink('library', id: 'shelf', layer: 'L3').single.toJson(),
      sameIdL3.toJson(),
    );
  });

  test('消息校订的两版来源随 Markdown 和备份往返，同正文仍能恢复旧来源', () async {
    final store = open('source').memoryStore;
    final before = leaf.copyWith(
      sourceMessageDigest: OxMemoryRecord.digestSourceMessage('旧馆藏登记'),
    );
    store.upsert(before);
    final draft = before.copyWith(
      sourceSession: 'work',
      sourceTurnId: 'next',
      sourceMessageDigest: OxMemoryRecord.digestSourceMessage('新馆藏登记'),
    );
    final revised = store.saveNote(draft, replacing: before).saved;
    expect(revised.version, 2);
    expect(store.saveNote(draft, replacing: revised).saved.version, 2);
    final portable = open('markdown').memoryStore;
    expect(
      portable.rebuildFromMarkdown('library', store.exportMarkdown('library')),
      1,
    );
    expect(portable.recordsOf('library').single.toJson(), revised.toJson());
    await open('backup').importBackupJson(
      jsonEncode({
        'format': 'orionekox.backup',
        'version': 1,
        'data': {OxMemoryStore.backupKey: store.backupSnapshot()},
      }),
    );
    final backup = open('backup').memoryStore;
    final reloaded = backup.recordsOf('library').single;
    expect(reloaded.toJson(), revised.toJson());
    backup.restoreVersion(reloaded, 1);
    final restored = backup.recordsOf('library').single;
    expect(restored.version, 3);
    expect(restored.sourceSession, before.sourceSession);
    expect(restored.sourceTurnId, before.sourceTurnId);
    expect(restored.sourceMessageDigest, before.sourceMessageDigest);
    expect(restored.history.last, revised.currentVersion);
  });

  test('跨层历史随 Markdown 和备份往返，按当时的层级与来源核对', () async {
    final store = open('moved').memoryStore;
    store.upsert(leaf);
    final original = OxCoreMemorySource.capture(leaf);
    final moved = store.saveNote(
      leaf.copyWith(layer: OxMemoryLayer.l3, content: fresh),
      replacing: leaf,
    ).saved;
    final afterMove = OxCoreMemorySource.capture(moved);
    final wrongLayer = OxCoreMemorySource.capture(moved.copyWith(layer: leaf.layer));
    final wrongSource = OxCoreMemorySource.capture(leaf.copyWith(sourceTurnId: 'other'));
    final reopened = open('moved').memoryStore;
    final reloaded = reopened.readCurrentRecords('library').single;
    expect(reloaded.toJson(), moved.toJson());
    expect(original.locateHistorical('library', [reloaded])?.version.content, leaf.content);
    expect(original.locateHistorical('portable', [reloaded]), isNull);
    expect(wrongLayer.locateHistorical('library', [reloaded]), isNull);
    expect(wrongSource.locateHistorical('library', [reloaded]), isNull);

    final markdown = open('moved-markdown').memoryStore;
    markdown.rebuildFromMarkdown('library', store.exportMarkdown('library'));
    expect(markdown.readCurrentRecords('library').single.toJson(), reloaded.toJson());
    final backup = open('moved-backup');
    await backup.importBackupJson(jsonEncode({
      'format': 'orionekox.backup',
      'version': 1,
      'data': {OxMemoryStore.backupKey: store.backupSnapshot()},
    }));
    final imported = backup.memoryStore.readCurrentRecords('library').single;
    expect(imported.toJson(), reloaded.toJson());
    final movedBack = backup.memoryStore.saveNote(
      imported.copyWith(layer: OxMemoryLayer.l2),
      replacing: imported,
    ).saved;
    expect(movedBack.version, moved.version);
    expect(afterMove.locateHistorical('library', [movedBack])?.version.content, fresh);
    expect(original.locateHistorical('library', [movedBack])?.version.content, leaf.content);
  });

  test('应用常驻预算只记录实际保存过的层级', () {
    final store = open('budget-move').memoryStore;
    final core = leaf.copyWith(layer: OxMemoryLayer.l3, updatedAt: '2000-01-01');
    final receipt = OxCoreMemorySource.capture(core);
    store.saveNote(core);
    for (var i = 1; i <= OxCoreMemory.maxEntries; i++) {
      store.saveNote(core.copyWith(
        id: 'core-$i',
        content: '纸本登记第 $i 项',
        updatedAt: '2026-03-01',
      ));
    }
    final demoted = store.recordsForLink('library', id: core.id, layer: 'L2').single;
    expect(receipt.locateHistorical('library', [demoted])?.version.content, core.content);
    final oversized = demoted.copyWith(content: '目录' * OxCoreMemory.maxTokens);
    final saved = store.saveNote(
      oversized.copyWith(layer: OxMemoryLayer.l3),
      replacing: demoted,
    ).saved;
    expect(saved.layer, OxMemoryLayer.l2);
    expect(saved.layerChanges, demoted.layerChanges);
    expect(
      OxCoreMemorySource.capture(saved.copyWith(layer: OxMemoryLayer.l3))
          .locateHistorical('library', [saved]),
      isNull,
    );
  });

  test('Markdown 临时文件发布前重新核对磁盘正文，保留较新的提交', () {
    final first = OxMemoryMarkdownFile('${root.path}/shared');
    final second = OxMemoryMarkdownFile('${root.path}/shared');
    first.write('最初正文', expected: null);
    final opened = first.read();
    second.write('另一处已保存', expected: opened);
    expect(
      () => first.write('过期的内容', expected: opened),
      throwsA(isA<OxMemoryStorageException>()),
    );
    expect(first.read(), '另一处已保存');
  });

  test('旧记录没有历史，改来源、同文保存和层级移动不伪造旧正文', () {
    final store = open('legacy').memoryStore;
    store.rebuildFromMarkdown('library', '## shelf\n- L2: 早期正文\n');
    var saved = store.recordsOf('library').single;
    expect(saved.history, isEmpty);
    final promoted = saved.copyWith(
      layer: OxMemoryLayer.l3,
      sourceSession: 'newer',
    );
    store.upsert(promoted, replacing: saved);
    saved = store.recordsOf('library').single;
    expect(saved.version, 1);
    store.upsert(saved.copyWith(content: '另一个版本'), replacing: saved);
    saved = store.recordsOf('library').single;
    expect(saved.history.single.content, '早期正文');
    expect(saved.history.single.updatedAt, isEmpty);
    expect(saved.history.single.sourceSession, 'newer');
    store.restoreVersion(saved, 1);
    expect(store.recordsOf('library').single.layer, OxMemoryLayer.l3);
    final short = leaf.copyWith(layer: OxMemoryLayer.l1, id: 'short');
    store.upsert(short);
    store.upsert(short.copyWith(content: fresh), replacing: short);
    expect(
      store.recordsForLink('library', id: 'short').single.history,
      isEmpty,
    );
  });
}
