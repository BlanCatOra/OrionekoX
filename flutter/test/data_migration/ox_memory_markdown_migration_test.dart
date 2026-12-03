import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_memory_fts_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_memory_tool_sources.dart';
import 'package:sqlite3/sqlite3.dart';

const _orchard = OxMemoryRecord(
  id: 'shared',
  layer: OxMemoryLayer.l2,
  content: '\n## Orchard\n\n- Source: reference\ntrail marker  \n',
  sourceSession: 'session-a',
  sourceTurnId: 'round-a',
  agentId: 'a',
  updatedAt: '2026-11-27 10:00',
);

const _mountain = OxMemoryRecord(
  id: 'shared',
  layer: OxMemoryLayer.l2,
  content: 'mountain path',
  agentId: 'b',
);

const _newNote = OxMemoryRecord(
  id: 'imported',
  layer: OxMemoryLayer.l3,
  content: 'workshop location',
  agentId: 'a',
);

void main() {
  late Directory root;
  late File state;
  late List<OxAppProviders> providers;

  setUp(() {
    root = Directory.systemTemp.createTempSync('ox_memory_migration_');
    state = File('${root.path}/state.json');
    providers = [];
  });

  tearDown(() {
    for (final provider in providers.reversed) {
      provider.dispose();
    }
    root.deleteSync(recursive: true);
  });

  OxAppProviders open() {
    final provider = OxAppProviders(
      persistence: OxPersistenceService(filePath: state.path),
    );
    providers.add(provider);
    provider.restoreFromDisk();
    return provider;
  }

  Map<String, dynamic> legacy(List<OxMemoryRecord> records) => {
    'agents': {
      for (final agent in records.map((record) => record.agentId).toSet())
        agent: [
          for (final record in records)
            if (record.agentId == agent) record.toJson(),
        ],
    },
  };

  void writeLegacy(List<OxMemoryRecord> records) => state.writeAsStringSync(
    jsonEncode({'memoryStore': legacy(records), 'fontScale': 1.2}),
  );

  Map<String, dynamic> diskState() =>
      jsonDecode(state.readAsStringSync()) as Map<String, dynamic>;

  String backup(List<OxMemoryRecord> records) => jsonEncode({
    'format': 'orionekox.backup',
    'version': 1,
    'data': {'memoryStore': legacy(records)},
  });

  test('旧 JSON 迁移完整正文及归属，磁盘正文优先于旧状态', () {
    writeLegacy([_orchard, _mountain]);
    final first = open();
    final markdown = File(first.memoryStore.markdownPath!);
    final contents = markdown.readAsStringSync();
    expect(markdown.parent.parent.path, state.parent.path);
    expect(contents, contains('    ## Orchard'));
    expect(contents, contains('- Agent: a'));
    expect(contents, contains('- Agent: b'));
    expect(diskState()['memoryStore'], legacy([_orchard, _mountain]));
    expect(first.memoryStore.recordsOf('a').single.toJson(), _orchard.toJson());
    expect(first.memoryStore.search('a', 'trail marker').single.id, 'shared');

    first.memoryStore.remove('a', 'shared', OxMemoryLayer.l2);
    final leftover = markdown.parent.createTempSync('.write-');
    File('${leftover.path}/memory.md').writeAsStringSync(contents);
    expect(diskState().containsKey('memoryStore'), isTrue);

    final second = open();
    expect(second.memoryStore.recordsOf('a'), isEmpty);
    expect(second.memoryStore.search('b', 'mountain').single.id, 'shared');
    second.persistNow();
    expect(diskState().containsKey('memoryStore'), isFalse);
    expect(diskState()['memoryStoreFormat'], 'markdown-v1');
  });

  test('首次迁移失败时保留旧记录，工具写失败后可安全重试', () async {
    writeLegacy([_orchard]);
    final blocker = File('${state.path}.memory')..writeAsStringSync('blocked');
    final provider = open()..ensureBuiltinTools();
    expect(provider.memoryStore.storageError, isNotNull);
    expect(provider.memoryStore.search('a', 'orchard').single.id, 'shared');
    final failed = await provider.toolExecutor.execute(
      callId: 'add-1',
      toolName: 'memory_add',
      arguments: const {'content': 'workshop'},
      context: const (agentId: 'a', sessionId: 'session-a'),
    );
    expect(failed.ok, isFalse);
    expect(provider.memoryStore.recordsOf('a'), hasLength(1));
    provider.persistNow();
    expect(diskState()['memoryStore'], legacy([_orchard]));

    blocker.deleteSync();
    final recovered = await provider.toolExecutor.execute(
      callId: 'add-2',
      toolName: 'memory_add',
      arguments: const {'content': 'workshop'},
      context: const (agentId: 'a', sessionId: 'session-a'),
    );
    expect(recovered.ok, isTrue, reason: recovered.error);
    expect(provider.memoryStore.recordsOf('a'), hasLength(2));
    final second = open();
    expect(second.memoryStore.recordsOf('a'), hasLength(2));
    expect(
      second.memoryStore.search('a', 'workshop').single.sourceSession,
      'session-a',
    );
  });

  test('旧格式中无法迁移的字段留在旧状态，其他记忆正常读取', () {
    final old = {
      'agents': {
        'a': [
          {..._orchard.toJson(), 'customField': '保留字段'},
        ],
      },
    };
    state.writeAsStringSync(jsonEncode({'memoryStore': old}));
    final provider = open();
    expect(
      provider.memoryStore.recordsOf('a').single.toJson(),
      _orchard.toJson(),
    );
    expect(File(provider.memoryStore.markdownPath!).existsSync(), isTrue);
    provider.persistNow();
    expect(diskState()['memoryStore'], old);
  });

  test('正文从空状态独立提交，重启与备份可读，索引可重新派生', () {
    final first = open();
    expect(state.existsSync(), isFalse);
    first.memoryStore.upsert(_orchard);
    first.memoryStore.upsert(_mountain);
    expect(state.existsSync(), isFalse);
    final second = open();
    expect(second.memoryStore.search('a', 'orchard').single.id, 'shared');
    final exported = second.backupService.exportSnapshot(
      OxBackupScope.selectedAgent,
      agentId: 'a',
    );
    expect(exported['data']['memoryStore'], legacy([_orchard]));
    expect(second.memoryStore.exportMarkdown('a'), contains('trail marker'));

    final markdown = File(second.memoryStore.markdownPath!);
    markdown.writeAsStringSync(
      markdown.readAsStringSync().replaceFirst('trail marker', 'fresh index'),
    );
    second.memoryStore.rebuildIndex('a');
    expect(second.memoryStore.search('a', 'trail marker'), isEmpty);
    expect(second.memoryStore.search('a', 'fresh index').single.id, 'shared');
    expect(second.memoryStore.search('b', 'mountain').single.id, 'shared');

    // 另一实例写入前读取当前快照，保留其间已提交的记忆。
    first.memoryStore.upsert(_newNote);
    final third = open();
    expect(third.memoryStore.search('a', 'fresh index').single.id, 'shared');
    expect(third.memoryStore.search('a', 'workshop').single.id, 'imported');
  });

  test('工具读取的版本可在冷启动后从 Markdown 历史回读', () async {
    final first = open()..ensureBuiltinTools();
    first.memoryStore.upsert(_orchard);
    first.memoryStore.upsert(_orchard.copyWith(agentId: 'b'));
    final query = await first.toolExecutor.execute(
      callId: 'orchard-location',
      toolName: 'memory_search',
      arguments: const {'query': 'trail marker'},
      context: const (agentId: 'a', sessionId: 'session-a'),
    );
    expect(query.ok, isTrue, reason: query.error);
    final receipt = jsonEncode(query.memorySources!.toJson());
    expect(receipt, isNot(contains('trail marker')));
    final before = first.memoryStore.readCurrentRecords('a').single;
    first.memoryStore.saveNote(
      before.copyWith(
        content: 'creek footbridge',
        sourceSession: 'session-a-revision',
        sourceTurnId: 'revision-turn',
      ),
      replacing: before,
    );

    final reopened = open().memoryStore;
    reopened.rebuildIndex('a');
    expect(reopened.search('a', 'trail marker'), isEmpty);
    expect(reopened.search('a', 'footbridge').single.id, _orchard.id);
    final sources = OxMemoryToolSources.restore(jsonDecode(receipt))!;
    expect(sources.agent, 'a');
    final reference = sources.records.single;
    final current = reopened.readCurrentRecords(sources.agent).single;
    expect(current.version, 2);
    final called = sources.versionIn(reference, current);
    expect(called, before.currentVersion);
    expect(
      sources.versionIn(reference, reopened.readCurrentRecords('b').single),
      isNull,
    );
  });

  test('暂停召回通过 Markdown、索引重建和实际备份往返，旧记录默认为开启', () async {
    writeLegacy([_orchard, _mountain]);
    final original = open();
    final store = original.memoryStore;
    final opened = store.recordsOf('a').single;
    expect(opened.recallPaused, isFalse);
    store.upsert(
      opened.copyWith(content: '${opened.content}后续页'),
      replacing: opened,
    );
    final edited = store.recordsOf('a').single;
    final paused = store.setRecallPaused(edited, paused: true);
    expect(paused.toJson(), {...edited.toJson(), 'recallPaused': true});
    expect(
      File(store.markdownPath!).readAsStringSync(),
      contains('- Recall: paused'),
    );
    expect(
      () => store.upsert(
        edited.copyWith(content: 'stale edit'),
        replacing: edited,
      ),
      throwsA(isA<OxMemoryEditConflict>()),
    );

    final reopened = open();
    final canonical = reopened.memoryStore;
    canonical.rebuildIndex('a');
    expect(canonical.recordsOf('a').single.toJson(), paused.toJson());
    expect(canonical.recordsOf('b').single.recallPaused, isFalse);
    expect(canonical.search('a', 'trail marker').single.recallPaused, isTrue);
    expect(
      canonical.search('a', 'trail marker', includePaused: false),
      isEmpty,
    );
    final snapshot = reopened.backupService.exportSnapshot(OxBackupScope.all);
    final imported = OxAppProviders(
      persistence: OxPersistenceService(
        filePath: '${root.path}/restored/state.json',
      ),
    );
    providers.add(imported);
    await imported.importBackupJson(jsonEncode(snapshot));
    final restored = imported.memoryStore;
    final current = restored.recordsOf('a').single;
    expect(current.toJson(), paused.toJson());
    final enabled = restored.setRecallPaused(current, paused: false);
    expect(enabled.toJson(), edited.toJson());
    expect(
      restored.search('a', 'trail marker', includePaused: false).single.id,
      current.id,
    );
  });

  test('中文短语命中连续正文，并在搜索时同步原文修改和删除', () {
    final writer = open();
    writer.memoryStore.upsert(
      _orchard.copyWith(content: '🐈本周的星河计划正式启动，工作区用 Codex 编辑。'),
    );
    writer.memoryStore.upsert(
      _mountain.copyWith(content: '另一位的星河计划在上海。'),
    );
    final reader = open();
    expect(
      reader.memoryStore.search('a', '星河').single.snippet,
      contains('星河计划'),
    );
    expect(reader.memoryStore.search('a', '星河计划').single.snippet, isNot(contains('上海')));
    expect(reader.memoryStore.search('a', '用 Codex').single.id, 'shared');
    expect(reader.memoryStore.search('a', '星正式'), isEmpty);

    writer.memoryStore.upsert(_orchard.copyWith(content: '本周改为月影计划。'));
    expect(reader.memoryStore.search('a', '星河'), isEmpty);
    expect(reader.memoryStore.search('a', '月影计划').single.id, 'shared');
    writer.memoryStore.remove('a', 'shared', OxMemoryLayer.l2);
    expect(reader.memoryStore.search('a', '月影'), isEmpty);
    expect(reader.memoryStore.search('b', '星河计划').single.id, 'shared');
  });

  test('旧版持久 FTS 在首次中文查询时原位升级', () {
    final path = '${root.path}/legacy-fts.sqlite';
    final previous = sqlite3.open(path);
    previous.execute('''
      CREATE VIRTUAL TABLE memory_fts USING fts5(
        id UNINDEXED, layer UNINDEXED, content, source_session UNINDEXED
      );
    ''');
    previous.execute(
      'INSERT INTO memory_fts VALUES (?, ?, ?, ?);',
      ['row', 'L2', '之前已经保存了深色主题偏好。', 'source'],
    );
    previous.close();

    final fts = OxMemoryFtsService(dbPath: path);
    addTearDown(fts.dispose);
    final hit = fts.query('深色').single;
    expect(hit.id, 'row');
    expect(hit.sourceSession, 'source');
    expect(hit.snippet, contains('深色'));
    fts.removeRecord('', 'row', 'L2');
    expect(fts.query('深色'), isEmpty);
  });

  test('索引增量更新失败后从已提交正文重建', () {
    final index = _FailOnceFts();
    final store = OxMemoryStore.withStateFile(state.path, () => {}, fts: index);
    addTearDown(store.dispose);
    store.upsert(_orchard);
    index.failNextWrite = true;
    store.upsert(_orchard.copyWith(content: 'replacement text'));

    expect(
      File(store.markdownPath!).readAsStringSync(),
      contains('replacement text'),
    );
    expect(store.recordsOf('a').single.content, 'replacement text');
    expect(store.search('a', 'orchard'), isEmpty);
    expect(store.search('a', 'replacement').single.id, 'shared');
    expect(open().memoryStore.search('a', 'replacement').single.id, 'shared');
  });

  test('不完整的正文保留原样，设置仍可独立导出', () {
    final first = open();
    first.memoryStore.upsert(_orchard);
    first.persistNow();
    final markdown = File(first.memoryStore.markdownPath!);
    final intact = markdown.readAsStringSync();
    final partial = intact.substring(0, intact.indexOf('<!-- End'));
    markdown.writeAsStringSync(partial);

    final second = open();
    expect(second.memoryStore.storageError, contains('格式不完整'));
    expect(
      () => second.memoryStore.upsert(_newNote),
      throwsA(isA<OxMemoryStorageException>()),
    );
    expect(
      () => second.backupService.exportSnapshot(OxBackupScope.all),
      throwsA(isA<OxMemoryStorageException>()),
    );
    expect(
      second.backupService.exportSnapshot(OxBackupScope.settingsOnly)['data'],
      isNot(contains('memoryStore')),
    );
    expect(markdown.readAsStringSync(), partial);

    markdown.writeAsStringSync(intact);
    second.memoryStore.rebuildIndex('a');
    expect(second.memoryStore.search('a', 'orchard').single.id, 'shared');
  });

  test('备份等待设置提交期间新增的记忆会与导入记录合并', () async {
    final persistence = _PausedImportPersistence(state.path);
    final first = OxAppProviders(persistence: persistence);
    providers.add(first);
    first.restoreFromDisk();
    first.memoryStore.upsert(_orchard);

    final importing = first.importBackupJson(backup([_newNote]));
    await persistence.started.future.timeout(const Duration(seconds: 5));
    try {
      first.memoryStore.upsert(_mountain);
    } finally {
      persistence.release.complete();
    }
    await importing;
    final second = open();
    expect(second.memoryStore.recordsOf('a').map((record) => record.id), [
      'shared',
      'imported',
    ]);
    expect(
      second.memoryStore.recordsOf('b').single.toJson(),
      _mountain.toJson(),
    );
  });

  final permissionFixtureAvailable =
      Platform.isLinux &&
      (Process.runSync('id', ['-u']).stdout as String).trim() != '0';
  test(
    '备份正文写入失败后重启恢复，延迟清理的导入记录不会恢复已删记忆',
    () async {
      final first = open();
      first.memoryStore.upsert(_orchard);
      first.memoryStore.upsert(_mountain);
      final markdown = File(first.memoryStore.markdownPath!);
      final previous = markdown.readAsStringSync();
      final directory = markdown.parent.path;
      expect(Process.runSync('chmod', ['500', directory]).exitCode, 0);
      try {
        await expectLater(
          first.importBackupJson(backup([_newNote])),
          throwsA(
            isA<OxMemoryStorageException>().having(
              (error) => error.message,
              'message',
              contains('记忆待恢复'),
            ),
          ),
        );
        expect(markdown.readAsStringSync(), previous);
        expect(first.memoryStore.recordsOf('a').single.id, 'shared');
        expect(
          diskState()['memoryImportPending']['memoryStore'],
          legacy([_newNote]),
        );
      } finally {
        expect(Process.runSync('chmod', ['700', directory]).exitCode, 0);
      }

      final second = open();
      expect(second.memoryStore.search('a', 'workshop').single.id, 'imported');
      expect(second.memoryStore.search('b', 'mountain').single.id, 'shared');
      expect(diskState().containsKey('memoryImportPending'), isTrue);
      second.memoryStore.remove('a', 'imported', OxMemoryLayer.l3);

      final third = open();
      expect(third.memoryStore.search('a', 'workshop'), isEmpty);
      expect(third.memoryStore.search('a', 'orchard').single.id, 'shared');
      third.persistNow();
      expect(diskState().containsKey('memoryImportPending'), isFalse);
    },
    skip: permissionFixtureAvailable
        ? false
        : 'Requires Linux file permission enforcement.',
  );
}

class _PausedImportPersistence extends OxPersistenceService {
  _PausedImportPersistence(String path) : super(filePath: path);

  final started = Completer<void>();
  final release = Completer<void>();

  @override
  Future<OxVaultImportResult> importMergedState(
    Map<String, dynamic> mergedState, {
    void Function()? reviewAtCommit,
    OxBackupPreferenceMerge? reconcilePreferences,
  }) async {
    started.complete();
    await release.future;
    return super.importMergedState(
      mergedState, reviewAtCommit: reviewAtCommit, reconcilePreferences: reconcilePreferences,
    );
  }
}

class _FailOnceFts extends OxMemoryFtsService {
  bool failNextWrite = false;

  @override
  void upsertRecord({
    String agentId = '',
    required String id,
    required String layer,
    required String content,
    required String sourceSession,
    bool recallPaused = false,
    bool sourceDeleted = false,
  }) {
    if (failNextWrite) {
      failNextWrite = false;
      throw SqliteException(
        extendedResultCode: 10,
        message: 'fixture I/O error',
      );
    }
    super.upsertRecord(
      agentId: agentId,
      id: id,
      layer: layer,
      content: content,
      sourceSession: sourceSession,
      recallPaused: recallPaused,
      sourceDeleted: sourceDeleted,
    );
  }
}
