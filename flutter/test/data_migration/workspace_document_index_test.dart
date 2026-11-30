import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';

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

    final archive = Archive()
      ..addFile(
        ArchiveFile.bytes('north/plan.txt', utf8.encode('北岸计划，验收 ALPHT042。')),
      )
      ..addFile(
        ArchiveFile.bytes('south/plan.txt', utf8.encode('南岸计划，验收 DELTA057。')),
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
      containsAll([contains('north/plan.txt'), contains('south/plan.txt')]),
    );
    final selected = (await index.search([private], 'DELTA057')).single;
    final preview = await index.preview(private);
    expect(preview.sections[selected.section].memberPath, 'south/plan.txt');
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
}
