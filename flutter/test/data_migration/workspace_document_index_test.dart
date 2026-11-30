import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:sqlite3/sqlite3.dart';

import 'synthetic_keyed_vault.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('文档索引按原件版本恢复，同名成员定位独立，最后一个引用移除后清理', () async {
    final root = await Directory.systemTemp.createTemp('ox-workspace-index-');
    addTearDown(() => root.delete(recursive: true));
    final statePath = '${root.path}/state.json';
    final vault = SyntheticKeyedVault();
    final disk = OxPersistenceService(filePath: statePath, vaultClient: vault);
    final agent = const OxAgentSummary(id: 'crew', name: 'Crew');
    final app = OxAppProviders(persistence: disk)..upsertAgent(agent);
    addTearDown(app.dispose);

    final north = Archive()
      ..add(ArchiveFile.string('plan.txt', '北岸计划，验收 ALPHT042。'));
    final south = Archive()
      ..add(ArchiveFile.string('plan.txt', '南岸计划，验收 DELTA057。'));
    final archive = Archive()
      ..add(ArchiveFile.bytes('north.zip', ZipEncoder().encodeBytes(north)))
      ..add(
        ArchiveFile.bytes(
          'south.tar.gz',
          gzip.encode(TarEncoder().encodeBytes(south)),
        ),
      );
    final input = File('${root.path}/plan.zip');
    await input.writeAsBytes(ZipEncoder().encode(archive));
    final shared = await app.importWorkspaceOriginal(
      path: input.path,
      name: 'plan.zip',
      ownerId: '',
    );
    final private = await app.importWorkspaceOriginal(
      path: input.path,
      name: 'plan.zip',
      ownerId: agent.id,
    );
    final index = app.workspaceDocumentIndex!;

    final hits = await index.search(app.workspaceStore.files, '计划');
    expect(hits, hasLength(2));
    expect(hits.map((hit) => hit.file), everyElement(same(shared)));
    expect(
      hits.map((hit) => hit.location),
      containsAll(['north.zip :: plan.txt', 'south.tar.gz :: plan.txt']),
    );
    final selected = (await index.search([private], 'DELTA057')).single;
    final preview = await index.preview(private);
    expect(
      preview.sections[selected.section].memberPath,
      'south.tar.gz :: plan.txt',
    );
    expect(preview.sections[selected.section].text, contains('DELTA057'));
    final managed = (await app.resolveImportedWorkspaceOriginal(shared))!;
    expect(await managed.readAsBytes(), await input.readAsBytes());
    await File('$statePath.workspace-search-v1.sqlite3')
        .writeAsString('invalid derived index');

    final reopened = OxAppProviders(
      persistence: OxPersistenceService(
        filePath: statePath,
        vaultClient: vault,
      ),
    )..restoreFromDisk();
    addTearDown(reopened.dispose);
    final reopenedIndex = reopened.workspaceDocumentIndex!;
    final sharedAfter = reopened.workspaceStore.files.single;
    final privateAfter = reopened.workspaceStore.filesForOwner(agent.id).single;
    expect(
      (await reopenedIndex.search([sharedAfter], 'ALPHT042')).single.snippet,
      contains('ALPHT042'),
    );
    await reopened.removeWorkspaceFile(sharedAfter);
    expect(await managed.exists(), true);
    expect(
      (await reopenedIndex.search([privateAfter], 'DELTA057')).single.file,
      same(privateAfter),
    );
    await reopened.removeWorkspaceFile(privateAfter);
    expect(await managed.exists(), false);
    expect(await reopenedIndex.search([privateAfter], 'DELTA057'), isEmpty);
  });

  test('旧归档按需重新索引并保留 OCR、音频和视频字幕数据', () async {
    final root = await Directory.systemTemp.createTemp(
      'ox-archive-index-upgrade-',
    );
    addTearDown(() => root.delete(recursive: true));
    final statePath = '${root.path}/state.json';
    final app = OxAppProviders(
      persistence: OxPersistenceService(
        filePath: statePath,
        vaultClient: SyntheticKeyedVault(),
      ),
    );
    addTearDown(app.dispose);
    final rawTar = TarEncoder().encodeBytes(
      Archive()..add(ArchiveFile.string('agenda.txt', 'Canal meeting 2028')),
    );
    final rawZip = ZipEncoder().encodeBytes(
      Archive()..add(ArchiveFile.bytes('archive.tar', rawTar)),
    );
    final input = await File('${root.path}/archive.zip').writeAsBytes(rawZip);
    final file = await app.importWorkspaceOriginal(
      path: input.path,
      name: 'archive.zip',
      ownerId: '',
    );
    final index = app.workspaceDocumentIndex!;
    await index.preview(file);

    final archiveKey = '${file.original!.sha256}.zip';
    final wrappedDigest = 'd' * 64;
    final wrappedArchiveKey = '$wrappedDigest.txz';
    final pdfDigest = 'a' * 64;
    final audioDigest = 'b' * 64;
    final videoDigest = 'c' * 64;
    final media = [
      (digest: pdfDigest, key: '$pdfDigest.pdf', text: 'Preserved OCR'),
      (
        digest: audioDigest,
        key: '$audioDigest.audio.recording',
        text: 'Preserved recording',
      ),
      (
        digest: videoDigest,
        key: '$videoDigest.video.clip',
        text: 'Preserved captions',
      ),
    ];
    final dbPath = '$statePath.workspace-search-v1.sqlite3';
    final legacy = sqlite3.open(dbPath);
    try {
      legacy.execute('PRAGMA user_version = 5');
      legacy.execute('DELETE FROM sections WHERE document_key = ?', [
        archiveKey,
      ]);
      legacy.execute('INSERT INTO sections VALUES(?, 0, NULL, ?, ?, ?)', [
        archiveKey,
        'archive.tar',
        'archive.tar',
        'Stale archive row',
      ]);
      legacy.execute(
        'INSERT INTO documents VALUES(?, ?, 10, 1, 1, 0, NULL, 0)',
        [wrappedArchiveKey, wrappedDigest],
      );
      legacy.execute('INSERT INTO sections VALUES(?, 0, NULL, ?, ?, ?)', [
        wrappedArchiveKey,
        'layer.7z',
        'layer.7z',
        '',
      ]);
      for (final entry in media) {
        legacy.execute(
          'INSERT INTO documents VALUES(?, ?, 10, 1, 1, 0, NULL, 0)',
          [entry.key, entry.digest],
        );
        legacy.execute('INSERT INTO sections VALUES(?, 0, NULL, ?, NULL, ?)', [
          entry.key,
          'Saved data',
          entry.text,
        ]);
      }
      legacy.execute('INSERT INTO ocr_pages VALUES(?, 0, ?)', [
        media[0].key,
        '{}',
      ]);
      legacy.execute('INSERT INTO audio_sources VALUES(?, 800, 600, ?, ?)', [
        media[1].key,
        'local',
        'Local',
      ]);
      legacy.execute(
        'INSERT INTO audio_sections VALUES(?, 0, 100, 200, NULL)',
        [media[1].key],
      );
      legacy.execute('INSERT INTO video_sources VALUES(?, ?)', [
        media[2].key,
        '{}',
      ]);
      legacy.execute('INSERT INTO audio_sections VALUES(?, 0, 320, 450, 3)', [
        media[2].key,
      ]);
    } finally {
      legacy.close();
    }

    final hit = (await index.search([file], 'Canal meeting')).single;
    expect(hit.location, 'archive.tar :: agenda.txt');
    final preview = await index.preview(file);
    expect(preview.sections[hit.section].memberPath, hit.location);
    expect(await index.search([file], 'Stale archive row'), isEmpty);
    final upgraded = sqlite3.open(dbPath);
    try {
      expect(upgraded.select('PRAGMA user_version').single['user_version'], 7);
      expect(
        upgraded.select('SELECT key FROM documents WHERE key = ?', [
          wrappedArchiveKey,
        ]),
        isEmpty,
      );
      expect(
        upgraded.select('SELECT text FROM sections WHERE document_key = ?', [
          wrappedArchiveKey,
        ]),
        isEmpty,
      );
      for (final entry in media) {
        final record = upgraded.select(
          'SELECT text FROM sections WHERE document_key = ?',
          [entry.key],
        ).single;
        expect(record['text'], entry.text);
      }
      expect(
        upgraded
            .select('SELECT document_key FROM ocr_pages')
            .single['document_key'],
        media[0].key,
      );
      expect(
        upgraded
            .select('SELECT through_ms FROM audio_sources')
            .single['through_ms'],
        600,
      );
      expect(
        upgraded
            .select('SELECT document_key FROM video_sources')
            .single['document_key'],
        media[2].key,
      );
      expect(
        upgraded
            .select(
              'SELECT start_ms, track_id FROM audio_sections ORDER BY start_ms',
            )
            .map((row) => (row['start_ms'], row['track_id'])),
        [(100, null), (320, 3)],
      );
    } finally {
      upgraded.close();
    }
  });

  test('从 v6 升级只清除含旧版 Office 成员的归档索引', () async {
    final root = await Directory.systemTemp.createTemp('ox-office-index-');
    addTearDown(() => root.delete(recursive: true));
    final statePath = '${root.path}/state.json';
    final app = OxAppProviders(
      persistence: OxPersistenceService(
        filePath: statePath,
        vaultClient: SyntheticKeyedVault(),
      ),
    );
    addTearDown(app.dispose);
    final input = await File('${root.path}/regular.zip').writeAsBytes(
      ZipEncoder().encodeBytes(
        Archive()..add(ArchiveFile.string('notes.txt', 'Saved archive')),
      ),
    );
    final file = await app.importWorkspaceOriginal(
      path: input.path,
      name: 'regular.zip',
      ownerId: '',
    );
    final index = app.workspaceDocumentIndex!;
    await index.preview(file);

    final dbPath = '$statePath.workspace-search-v1.sqlite3';
    final prior = sqlite3.open(dbPath);
    const members = ['Review.PPT', 'notes.doc', 'logs.XlS', 'notes.docx'];
    try {
      prior.execute('PRAGMA user_version = 6');
      for (final (ordinal, member) in members.indexed) {
        final digest = '${ordinal + 1}' * 64;
        final key = '$digest.zip';
        final path = 'team/attachments.zip :: $member';
        prior.execute(
          'INSERT INTO documents VALUES(?, ?, 10, 0, 0, 0, NULL, 0)',
          [key, digest],
        );
        prior.execute('INSERT INTO sections VALUES(?, 0, NULL, ?, ?, ?)', [
          key,
          path,
          path,
          '',
        ]);
      }
    } finally {
      prior.close();
    }

    expect((await index.preview(file)).sections.single.text, 'Saved archive');
    final updated = sqlite3.open(dbPath);
    try {
      expect(updated.select('PRAGMA user_version').single['user_version'], 7);
      expect(
        updated
            .select('SELECT COUNT(*) AS total FROM documents')
            .single['total'],
        2,
      );
      expect(
        updated
            .select('SELECT member FROM sections')
            .map((row) => row['member']),
        unorderedEquals(['notes.txt', 'team/attachments.zip :: notes.docx']),
      );
    } finally {
      updated.close();
    }
  });
}
