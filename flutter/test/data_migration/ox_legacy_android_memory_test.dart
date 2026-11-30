import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/backup/ox_java_memory_import.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/migration/ox_legacy_android_migration.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';

import 'synthetic_keyed_vault.dart';

const _receipt = OxPersistenceService.legacyAndroidImportKey;
const _pending = 'memoryImportPending';

String _block(String id, String body, [Map<String, Object> meta = const {}]) =>
    '⟦oxmem⟧${jsonEncode({'id': id, ...meta})}\n$body\n';

OxMemoryRecord _note(String owner, String id, String content) => OxMemoryRecord(
  id: id,
  agentId: owner,
  layer: OxMemoryLayer.l2,
  content: content,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory files;
  late OxPersistenceService persistence;
  late OxLegacyAndroidMigration upgrade;

  File oldFile(String agent, String name, String body) =>
      File('${files.path}/oxagents/$agent/$name')
        ..createSync(recursive: true)
        ..writeAsStringSync(body);

  OxMemoryStore openMemory() {
    final store = OxMemoryStore.withStateFile(
      persistence.filePath,
      persistence.loadForBackupExportSync,
    )..loadFromDisk();
    addTearDown(store.dispose);
    return store;
  }

  OxMemoryStore restoreApp() {
    final app = OxAppProviders(persistence: persistence)..restoreFromDisk();
    addTearDown(app.dispose);
    expect(app.memoryStore.storageError, isNull);
    return app.memoryStore;
  }

  setUp(() {
    files = Directory.systemTemp.createTempSync('ox-java-memory-upgrade-');
    addTearDown(() => files.deleteSync(recursive: true));
    persistence = OxPersistenceService(
      filePath: '${files.path}/orionekox_state.json',
      vaultClient: SyntheticKeyedVault(),
    );
    upgrade = OxLegacyAndroidMigration(
      persistence,
      readPreferences: () async => const {},
      readGroupPreferences: () async => const {},
      readDisplayPreferences: () async => const {},
    );
  });

  test('同名 Agent 按旧 ID 恢复正文、常驻记忆和孤立旧事实', () async {
    for (final id in ['alder', 'cedar']) {
      oldFile(
        id,
        'agent.json',
        jsonEncode({'spec': '1', 'id': id, 'name': 'Atlas'}),
      );
    }
    final previous =
        _block('shared', 'Harbor schedule', {
          'created': 1700000000000,
          'promoted': true,
          'version': 2,
          'source': 'tool:remember',
          'history': [
            {
              'version': 1,
              'text': 'Old harbor schedule',
              'saved_at': 1690000000000,
            },
          ],
        }) +
        _block('obsolete', 'Canceled meeting', {'status': 'superseded'});
    final journal = oldFile('alder', 'memory.md', previous);
    final core = oldFile('alder', 'core.md', '''## ABOUT_USER
2024-06-07 08:45  Keeps a notebook
Uses a project checklist

## CURRENT
（当前任务状态；由会话动态更新）

## PROMOTED_L3
- [shared] Stale mirror
- [obsolete] Canceled meeting
''');
    final earlier = oldFile(
      'alder',
      'memory.txt',
      '''2024-06-07 08:45  Keeps a notebook
2024-06-07 08:46  Harbor schedule
2024-06-07 08:47  Old harbor schedule
2024-06-07 08:48  Canceled meeting
''',
    );
    final archive = oldFile('alder', 'memory.txt.migrated', 'Archived copy\n');
    oldFile(
      'cedar',
      'core.md',
      '## PROMOTED_L3\n- [shared] Orchard calendar\n',
    );
    final originals = {
      for (final file in [journal, core, earlier, archive])
        file: file.readAsBytesSync(),
    };
    await persistence.saveConfirmed({
      'agents': [
        {'id': 'alder', 'name': 'Atlas'},
      ],
    });
    openMemory().upsert(_note('alder', 'local', 'Local project notes'));

    await upgrade.run(files);
    final state = persistence.loadSync();
    final receipt = state[_receipt] as Map;
    final ids = OxPersistenceService.legacyAndroidAgentIds(receipt);
    final alder = ids['alder']!;
    final cedar = ids['cedar']!;
    expect(alder, isNot('alder'));
    expect(alder, isNot(cedar));
    expect(receipt['memoryAgents'], ['alder', 'cedar']);
    expect(state[_pending]['mode'], 'legacyAndroid');

    final memory = restoreApp();
    final canonical = memory.recordsForLink(alder, id: 'shared').single;
    expect(canonical.layer, OxMemoryLayer.l3);
    expect(canonical.content, 'Harbor schedule');
    expect(canonical.javaSource!.agent, 'alder');
    expect(canonical.javaSource!.channel, 'tool:remember');
    expect(canonical.history.single.content, 'Old harbor schedule');
    final oldText = memory
        .recordsOf(alder)
        .singleWhere((record) => record.javaSource!.file == 'memory.txt');
    expect(oldText.content, 'Keeps a notebook');
    expect(oldText.effectiveSection, OxMemorySection.aboutUser);
    expect(
      memory.recordsOf(alder).map((row) => row.content),
      unorderedEquals([
        'Harbor schedule',
        'Keeps a notebook',
        'Uses a project checklist',
      ]),
    );
    expect(memory.recordsOf(cedar).single.content, 'Orchard calendar');
    expect(memory.recordsOf(cedar).single.javaSource!.agent, 'cedar');
    expect(memory.recordsOf('alder').single.content, 'Local project notes');
    expect(memory.search(alder, 'Harbor').single.id, 'shared');
    expect(memory.search(cedar, 'Harbor'), isEmpty);

    final target = File(memory.markdownPath!);
    final bodyAfter = target.readAsBytesSync();
    await upgrade.run(files);
    expect(restoreApp().recordsOf(alder), hasLength(3));
    expect(target.readAsBytesSync(), bodyAfter);
    for (final (file, bytes) in originals.entries.map(
      (entry) => (entry.key, entry.value),
    )) {
      expect(file.readAsBytesSync(), bytes);
    }
  });

  test('旧收据按 Agent 补迁，恢复前的编辑和删除优先，损坏来源可重试', () async {
    await persistence.saveConfirmed({
      'agents': [
        {'id': 'current', 'name': 'Atlas'},
        {'id': 'retry-target', 'name': 'Atlas'},
      ],
      _receipt: {
        'version': 1,
        'completed': true,
        'workspacesCompleted': true,
        'groupsCompleted': true,
        'displayPreferencesCompleted': true,
        'agentIds': {
          'mature': 'current',
          'malformed': 'retry-target',
          'removed': 'removed-target',
        },
      },
    });
    final old =
        _block('keep', 'Previous draft') +
        _block('delete', 'Revised topic', {
          'version': 2,
          'history': [
            {'version': 1, 'text': 'Deleted topic'},
          ],
        }) +
        _block('new', 'Current map');
    final mature = oldFile('mature', 'memory.md', old);
    final corrupt = oldFile('malformed', 'memory.md', '⟦oxmem⟧{\n');
    oldFile(
      'malformed',
      'core.md',
      '## PROMOTED_L3\n- [bad] Outdated mirror\n',
    );
    oldFile('removed', 'memory.md', _block('old', 'Removed owner'));
    final before = openMemory();
    final editable = _note('current', 'keep', 'Previous draft');
    before.upsert(editable);
    final previousImport = OxJavaMemoryImport.parse([
      (
        agent: 'mature',
        file: 'memory.md',
        text: _block('delete', 'Deleted topic'),
      ),
    ]);
    expect(
      before.applyJavaImport(
        before.previewJavaImport(previousImport, {'mature': 'current'}),
      ),
      1,
    );

    await upgrade.run(files);
    final staged = persistence.loadSync();
    expect(staged[_receipt]['memoryAgents'], ['mature', 'removed']);
    expect(corrupt.readAsStringSync(), '⟦oxmem⟧{\n');
    before.upsert(
      editable.copyWith(content: 'Updated locally', layer: OxMemoryLayer.l3),
      replacing: editable,
    );
    before.remove('current', 'delete', OxMemoryLayer.l2);

    corrupt.writeAsStringSync(_block('repair', 'Repaired source'));
    await upgrade.run(files);
    expect(persistence.loadSync()[_pending], staged[_pending]);
    expect(persistence.loadSync()[_receipt]['memoryAgents'], [
      'mature',
      'removed',
    ]);
    final memory = restoreApp();
    expect(
      memory.recordsOf('current').map((n) => n.content),
      unorderedEquals(['Updated locally', 'Current map']),
    );
    expect(memory.recordsOf('retry-target'), isEmpty);
    expect(memory.recordsOf('removed-target'), isEmpty);

    await upgrade.run(files);
    final retried = persistence.loadSync();
    expect(retried[_pending]['id'], isNot(staged[_pending]['id']));
    expect(retried[_receipt]['memoryAgents'], [
      'malformed',
      'mature',
      'removed',
    ]);
    expect(corrupt.readAsStringSync(), _block('repair', 'Repaired source'));
    expect(mature.readAsStringSync(), old);
    corrupt.deleteSync();

    final recovered = restoreApp();
    expect(
      recovered.recordsOf('retry-target').single.content,
      'Repaired source',
    );
    expect(recovered.recordsOf('current'), hasLength(2));
    recovered.remove('current', 'new', OxMemoryLayer.l2);
    await upgrade.run(files);
    expect(restoreApp().recordsOf('current').single.content, 'Updated locally');
  });
}
