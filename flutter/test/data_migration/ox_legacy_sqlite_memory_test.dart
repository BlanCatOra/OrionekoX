import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/migration/ox_legacy_android_migration.dart';
import 'package:orionekox/core/services/migration/ox_legacy_sqlite_memory.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:sqlite3/sqlite3.dart';

import 'synthetic_keyed_vault.dart';

const _receipt = OxPersistenceService.legacyAndroidImportKey;
const _ids = {'cedar': 'new-cedar', 'fern': 'new-fern'};
const _agents = {
  'agents': [
    {'id': 'new-cedar', 'name': 'Archive Cartographer'},
    {'id': 'new-fern', 'name': 'Archive Cartographer'},
  ],
};

// v1.0.5 OxMemoryStore.Helper.onCreate 的 memories 表。
const _schema = '''CREATE TABLE memories (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  agent_id TEXT NOT NULL,
  kind TEXT NOT NULL,
  role TEXT,
  text TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  last_access INTEGER NOT NULL,
  access_count INTEGER NOT NULL DEFAULT 0,
  importance REAL NOT NULL DEFAULT 0.5,
  stability REAL NOT NULL DEFAULT 3,
  difficulty REAL NOT NULL DEFAULT 5,
  memory_type TEXT NOT NULL DEFAULT 'short',
  valid_from INTEGER NOT NULL DEFAULT 0,
  invalid_at INTEGER NOT NULL DEFAULT 0,
  subject TEXT,
  source TEXT,
  hash TEXT NOT NULL,
  vec BLOB
)''';

void _insert(
  Database db,
  String owner,
  String body, {
  String kind = 'fact',
  String? hash,
  String? id,
  int invalidAt = 0,
}) {
  db.execute(
    '''
    INSERT INTO memories(agent_id, kind, role, text, created_at, last_access, source, hash
      ${id != null ? ', public_id' : ''}${invalidAt > 0 ? ', invalid_at' : ''})
    VALUES (?, ?, 'user', ?, 1700000000000, 1700000000000, 'tool:remember', ?
      ${id != null ? ', ?' : ''}${invalidAt > 0 ? ', ?' : ''})
  ''',
    [
      owner,
      kind,
      body,
      hash ?? OxMemoryRecord.digestSourceMessage(body),
      ?id,
      if (invalidAt > 0) invalidAt,
    ],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Directory files;
  late File database;
  late OxPersistenceService persistence;
  late OxLegacyAndroidMigration migration;

  File old(String id, String name, String data) =>
      File('${files.path}/oxagents/$id/$name')
        ..createSync(recursive: true)
        ..writeAsStringSync(data);

  setUp(() {
    root = Directory.systemTemp.createTempSync('ox-java-sqlite-memory-');
    addTearDown(() => root.deleteSync(recursive: true));
    files = Directory('${root.path}/files')..createSync();
    Directory('${root.path}/databases').createSync();
    database = File('${root.path}/databases/oxmemory.db');
    persistence = OxPersistenceService(
      filePath: '${files.path}/orionekox_state.json',
      vaultClient: SyntheticKeyedVault(),
    );
    migration = OxLegacyAndroidMigration(
      persistence,
      readPreferences: () async => const {},
      readGroupPreferences: () async => const {},
      readDisplayPreferences: () async => const {},
    );
  });

  Future<OxMemoryStore> restore() async {
    final app = OxAppProviders(persistence: persistence);
    addTearDown(app.dispose);
    await app.restoreFromDiskAsync();
    expect(app.memoryStore.storageError, isNull);
    return app.memoryStore;
  }

  test('冷启动从旧真实表形态恢复 WAL 独存资料，正式正文和失效状态优先', () async {
    for (final id in _ids.keys) {
      old(
        id,
        'agent.json',
        jsonEncode({'spec': '1', 'id': id, 'name': 'Archive Cartographer'}),
      );
    }
    const canonicalHash = 'canonical-anchor';
    old(
      'cedar',
      'memory.md',
      '''⟦oxmem⟧{"id":"canonical","hash":"$canonicalHash"}
Canonical harbor
⟦oxmem⟧{"id":"obsolete","status":"superseded"}
Obsolete location
''',
    );
    final writer = sqlite3.open('${root.path}/writing.db');
    try {
      writer.execute(_schema);
      writer.execute('PRAGMA user_version = 4');
      writer.execute('PRAGMA journal_mode = WAL');
      writer.execute('PRAGMA wal_autocheckpoint = 0');
      _insert(writer, 'cedar', 'Stale indexed body', hash: canonicalHash);
      _insert(writer, 'cedar', 'Obsolete location');
      _insert(writer, 'cedar', 'Cedar flood map');
      _insert(writer, 'cedar', 'Invalid address', invalidAt: 1700000001000);
      _insert(writer, 'fern', 'Fern orchard map', kind: 'note');
      _insert(writer, 'fern', 'Derived summary', kind: 'summary');
      _insert(writer, 'other', 'Unmapped archive');
      File('${root.path}/writing.db').copySync(database.path);
      File('${root.path}/writing.db-wal').copySync('${database.path}-wal');
    } finally {
      writer.close();
    }
    final wal = File('${database.path}-wal');
    final original = [database.readAsBytesSync(), wal.readAsBytesSync()];
    final base = sqlite3.open(
      '${database.uri}?immutable=1',
      uri: true,
      mode: OpenMode.readOnly,
    );
    try {
      expect(
        base.select('SELECT count(*) AS total FROM memories').single['total'],
        0,
      );
    } finally {
      base.close();
    }

    await migration.run(files);
    final state = persistence.loadSync();
    final receipt = state[_receipt] as Map;
    final ids = OxPersistenceService.legacyAndroidAgentIds(receipt);
    expect(receipt['sqliteMemory']['agents'], {'cedar': null, 'fern': null});
    expect(ids['cedar'], isNot(ids['fern']));
    final memory = await restore();
    expect(
      memory.recordsOf(ids['cedar']!).map((row) => row.content),
      unorderedEquals(['Canonical harbor', 'Cedar flood map']),
    );
    final record = memory.recordsOf(ids['fern']!).single;
    expect(record.content, 'Fern orchard map');
    expect(record.id, startsWith('legacy-sqlite-'));
    expect(record.javaSource!.file, OxJavaMemorySource.sqliteFile);
    expect(record.javaSource!.agent, 'fern');
    expect(memory.search(ids['cedar']!, 'orchard'), isEmpty);
    expect(memory.search(ids['fern']!, 'orchard').single.id, record.id);
    final body = File(memory.markdownPath!).readAsBytesSync();
    await migration.run(files);
    expect((await restore()).recordsOf(ids['fern']!).single.id, record.id);
    expect(File(memory.markdownPath!).readAsBytesSync(), body);
    expect(database.readAsBytesSync(), original[0]);
    expect(wal.readAsBytesSync(), original[1]);
    expect(File('${database.path}-shm').existsSync(), isFalse);
    expect(
      files.listSync().any(
        (entity) => entity.path.contains('.ox-memory-snapshot-'),
      ),
      isFalse,
    );
  });

  test('早期缺失列支持按行分批，损坏后保留游标并可续接', () async {
    final db = sqlite3.open(database.path);
    // v1.0.5 的 onUpgrade <2 才添加这些列。
    db.execute(
      _schema.replaceAll(
        RegExp(
          r'^  (difficulty|valid_from|invalid_at|subject) .*\n',
          multiLine: true,
        ),
        '',
      ),
    );
    db.execute('PRAGMA user_version = 1');
    _insert(db, 'cedar', 'Earlier archive');
    _insert(db, 'cedar', 'Later archive');
    db.close();
    final original = database.readAsBytesSync();
    Future<({OxLegacySqliteProgress progress, List<OxMemoryRecord> records})>
    read(OxLegacySqliteProgress prior) => oxPlanLegacySqliteMemory(
      files: files,
      current: _agents,
      agentIds: _ids,
      textCompleted: {'cedar'},
      previous: prior,
      maxRows: 1,
    );
    final first = await read(OxLegacySqliteProgress(null));
    expect(first.progress.agents, {'cedar': 1});
    expect(first.records.single.content, 'Earlier archive');

    database.writeAsStringSync('damaged fixture');
    final failed = await read(first.progress);
    expect(failed.progress.toJson(), first.progress.toJson());
    expect(failed.records, isEmpty);
    database.writeAsBytesSync(original);
    final second = await read(failed.progress);
    expect(second.progress.complete('cedar'), isTrue);
    expect(second.records.single.content, 'Later archive');
    expect(second.records.single.id, isNot(first.records.single.id));
  });

  test('旧回执补迁 SQLite，在恢复时保留本机编辑和删除', () async {
    await persistence.saveConfirmed({
      ..._agents,
      _receipt: {
        'version': 1,
        'completed': true,
        'workspacesCompleted': true,
        'groupsCompleted': true,
        'displayPreferencesCompleted': true,
        'agentIds': _ids,
        'memoryAgents': ['cedar', 'fern'],
      },
    });
    final db = sqlite3.open(database.path);
    db.execute(_schema);
    db.execute('ALTER TABLE memories ADD COLUMN public_id TEXT');
    db.execute(
      "ALTER TABLE memories ADD COLUMN status TEXT NOT NULL DEFAULT 'active'",
    );
    _insert(db, 'cedar', 'Earlier draft', hash: 'edited-hash');
    _insert(db, 'cedar', 'Removed subject', id: 'removed');
    _insert(db, 'cedar', 'New subject', id: 'new-record');
    _insert(db, 'fern', 'Other collection', id: 'removed');
    db.close();

    final local = await restore();
    local.upsert(
      OxMemoryRecord(
        id: 'local-edit',
        agentId: 'new-cedar',
        layer: OxMemoryLayer.l3,
        content: 'Edited draft',
        javaSource: OxJavaMemorySource('cedar', 'memory.md', {
          'id': 'local-edit',
          'hash': 'edited-hash',
        }),
      ),
    );
    local.upsert(
      OxMemoryRecord(
        id: 'removed',
        agentId: 'new-cedar',
        layer: OxMemoryLayer.l3,
        content: 'Removed subject',
        javaSource: OxJavaMemorySource('cedar', 'memory.md', {'id': 'removed'}),
      ),
    );
    await migration.run(files);
    local.remove('new-cedar', 'removed', OxMemoryLayer.l3);

    final recovered = await restore();
    expect(
      recovered.recordsOf('new-cedar').map((row) => row.content),
      unorderedEquals(['Edited draft', 'New subject']),
    );
    expect(recovered.recordsOf('new-fern').single.content, 'Other collection');
    expect(recovered.recordsOf('new-fern').single.id, 'removed');
  });
}
