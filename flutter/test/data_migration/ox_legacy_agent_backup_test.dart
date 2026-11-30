import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/backup/ox_external_backup_documents.dart';
import 'package:orionekox/core/services/migration/ox_legacy_workspaces.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';

import 'synthetic_keyed_vault.dart';

const _source = OxExternalBackupSource.legacyAgent;

Map<String, Object> _profile(String code) => {
  'format': 'oxagent',
  'spec': '1',
  'id': 'survey-$code',
  'name': 'Survey',
  'agents_md': 'Project $code.',
  'base_url': 'https://survey.example.test/v1',
  'model': 'survey-base',
  'model_pool': ['survey-base', 'survey-plus'],
  'memory': 'Reading $code.',
};

File _zip(Directory directory, String name, Map<String, List<int>> files) {
  final archive = Archive();
  for (final item in files.entries) {
    archive.addFile(ArchiveFile.bytes(item.key, item.value));
  }
  return File('${directory.path}/$name.oxagent')
    ..writeAsBytesSync(ZipEncoder().encode(archive));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('同名归档在确认后分别保存资料、旧记忆与原件', () async {
    final dir = await Directory.systemTemp.createTemp('ox-agent-archive-');
    addTearDown(() => dir.delete(recursive: true));
    final state = OxPersistenceService(
      filePath: '${dir.path}/state.json',
      vaultClient: SyntheticKeyedVault(),
    );
    await state.saveConfirmed({
      'agents': [
        {
          'id': 'local',
          'name': 'Survey',
          'systemPrompt': 'Local instructions.',
        },
      ],
      'agentId': 'local',
    });
    final app = OxAppProviders(persistence: state)..restoreFromDisk();
    addTearDown(app.dispose);

    for (final (code, number) in [('north', 1), ('south', 2)]) {
      final text = 'Survey $code.\r\n';
      final original = [0, number, 254, 255];
      final input = _zip(dir, code, {
        'agent.json': utf8.encode(jsonEncode(_profile(code))),
        'workspace/notes/guide.txt': [239, 187, 191, ...utf8.encode(text)],
        'workspace/data/reading.bin': original,
      });
      final doc = await OxExternalBackupDocuments.read(input.path, _source);
      expect(doc.agentName, 'Survey');
      expect(doc.hasLegacyMemory, true);
      final before = await File(state.filePath).readAsString();
      final preview = await app.backupService.preflightDocument(doc.json);
      expect(preview.ok, true, reason: preview.message);
      expect(preview.workspace?.added, 2);
      expect(await File(state.filePath).readAsString(), before);

      await app.importBackupJson(
        doc.json,
        reviewedWorkspace: preview.workspace,
      );
      final agent = app.agents.singleWhere(
        (a) => a.systemPrompt == 'Project $code.',
      );
      expect(
        app.memoryStore.recordsOf(agent.id).single.content,
        'Reading $code.',
      );
      final note = app.workspaceStore.byPath(
        'notes/guide.txt',
        ownerId: agent.id,
      )!;
      expect(note.content, text);
      expect(note.utf8Bom, true);

      final stored = app.workspaceStore.byPath(
        'data/reading.bin',
        ownerId: agent.id,
      )!;
      final source = await oxResolveLegacyWorkspaceOriginal(
        files: dir,
        document: stored,
        agentIds: const {},
      );
      expect(await source!.readAsBytes(), original);
      expect(
        await oxResolveLegacyWorkspaceOriginal(
          files: dir,
          document: OxWorkspaceFile(
            path: stored.path,
            ownerId: 'local',
            original: stored.original,
          ),
          agentIds: const {},
        ),
        isNull,
      );
      expect((await app.backupService.preflightDocument(doc.json)).ok, false);
      await expectLater(app.importBackupJson(doc.json), throwsFormatException);
    }
    expect(app.agents.where((agent) => agent.name == 'Survey'), hasLength(3));
    expect(
      app.agents.singleWhere((a) => a.id == 'local').systemPrompt,
      'Local instructions.',
    );
    final stored = (state.loadSync()['workspaceStore']['files'] as List).map(
      (row) => OxWorkspaceFile.fromJson(row as Map<String, dynamic>),
    );
    expect(
      stored.where((row) => row.original?.fromArchive ?? false),
      hasLength(2),
    );
    expect(state.loadSync().containsKey('workspaceOriginalFiles'), false);
  });

  test('纯 JSON 读取模型池，ZIP 拒绝越界路径', () async {
    final dir = await Directory.systemTemp.createTemp('ox-agent-archive-json-');
    addTearDown(() => dir.delete(recursive: true));
    const name = 'plain';
    final profile = jsonEncode(_profile(name));
    final plain = File('${dir.path}/$name.oxagent')..writeAsStringSync(profile);
    final doc = await OxExternalBackupDocuments.read(plain.path, _source);
    final data = jsonDecode(doc.json)['data'] as Map;
    expect((data['providers'] as List).single['models'], [
      'survey-base',
      'survey-plus',
    ]);

    final input = _zip(dir, 'invalid', {
      'agent.json': utf8.encode(profile),
      'workspace/../other.txt': [1, 2, 3],
    });
    await expectLater(
      OxExternalBackupDocuments.read(input.path, _source),
      throwsFormatException,
    );
  });
}
