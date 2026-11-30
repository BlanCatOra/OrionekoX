import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/backup/ox_external_backup_documents.dart';
import 'package:orionekox/core/services/backup/ox_legacy_local_backup.dart'
    show oxLegacyLocalBackupReceipts;
import 'package:orionekox/core/services/ox_persistence_service.dart';

import 'synthetic_keyed_vault.dart';

const _source = OxExternalBackupSource.legacyLocalBackup;
const _oldOwner = 'field-notes';
const _prefix = 'files/oxagents/$_oldOwner';
const _legacyFiles = '/data/user/12/example.orionekox/files';

File _archive(Directory directory, Map<String, List<int>> files) {
  final archive = Archive()
    ..addFile(
      ArchiveFile.bytes(
        'backup-manifest.txt',
        utf8.encode('OrionekoX backup\n'),
      ),
    );
  for (final item in files.entries) {
    archive.addFile(ArchiveFile.bytes(item.key, item.value));
  }
  return File('${directory.path}/snapshot.zip')
    ..writeAsBytesSync(ZipEncoder().encode(archive));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('旧整包恢复旧版大附件和提示词，并在保存后识别重复归档', () async {
    final dir = await Directory.systemTemp.createTemp('ox-local-backup-test-');
    addTearDown(() => dir.delete(recursive: true));
    final disk = OxPersistenceService(
      filePath: '${dir.path}/state.json',
      vaultClient: SyntheticKeyedVault(),
    );
    await disk.saveConfirmed({
      'agents': [
        {
          'id': 'local',
          'name': 'Field notes',
          'systemPrompt': 'Current notes.',
        },
      ],
      'agentId': 'local',
      'userNickname': 'Local name',
    });
    final app = OxAppProviders(persistence: disk)..restoreFromDisk();
    addTearDown(app.dispose);
    final activeTheme = app.themeController.value;
    final stateBefore = await File(disk.filePath).readAsString();
    final bytes = Uint8List(16 * 1024 * 1024 + 128)..fillRange(0, 1024, 0x5a);
    final digest = sha256.convert(bytes).toString();
    final input = _archive(dir, {
      '$_prefix/agent.json': utf8.encode(
        jsonEncode({
          'id': _oldOwner,
          'name': 'Field notes',
          'agents_md': 'An earlier set of notes.',
          'base_url': 'https://notes.example.test/v1',
          'model': 'field-model',
        }),
      ),
      '$_prefix/AGENTS.md': utf8.encode('Record the weather.'),
      '$_prefix/chat.json': utf8.encode(
        jsonEncode([
          {
            'id': 'asset',
            'role': 'user',
            'kind': 'file',
            'content': 'Read the field notes.',
            'file_path': '$_legacyFiles/oxagents/$_oldOwner/media/field.bin',
            'file_name': 'field.bin',
            'attachment_bytes': bytes.length,
            'attachment_sha256': digest,
          },
          {
            'id': 'missing',
            'role': 'user',
            'kind': 'file',
            'content': 'Read the other note.',
            'file_path':
                '$_legacyFiles/oxworkspace/$_oldOwner/attachments/missing.txt',
            'file_name': 'missing.txt',
            'attachment_bytes': 17,
          },
        ]),
      ),
      '$_prefix/media/field.bin': bytes,
      'shared_prefs/orioneko_config.xml': utf8.encode(
        '<map><string name="nickname">Field &amp; Trail</string></map>',
      ),
      'files/ox_chat_dialogs/dialog_431.json': utf8.encode(
        jsonEncode({'inBubbleArgb': -2822167, 'fontScale': 1.12}),
      ),
    });
    final doc = await OxExternalBackupDocuments.read(input.path, _source);
    final files = doc.stagedFiles!;
    addTearDown(files.close);
    expect(doc.attachments, 1);
    expect(doc.missingAttachments, 1);
    expect(doc.appearancePresets, 1);
    expect(doc.json.contains('chatAttachmentFiles'), false);
    expect(doc.json.contains(_legacyFiles), false);

    final preview = await app.backupService.preflightDocument(
      doc.json,
      stagedBackup: files,
    );
    expect(preview.ok, true, reason: preview.message);
    expect(preview.workspace?.added, 1);
    expect(preview.conflicts, 1);
    expect(await File(disk.filePath).readAsString(), stateBefore);

    await app.importBackupJson(
      doc.json,
      stagedBackup: files,
      reviewedWorkspace: preview.workspace,
    );
    final stagedSource = File(files.files.values.single.path);
    await files.close();
    expect(await stagedSource.exists(), false);
    final restored = disk.loadSync();
    final owner = app.agents.singleWhere(
      (a) => a.systemPrompt == 'Record the weather.',
    );
    expect(app.currentAgentId, 'local');
    expect(app.userNickname, 'Field & Trail');
    expect(app.themeController.value, activeTheme);
    final appearance = app.themeSkinService.presets.single;
    final alternate = app.workspaceStore.byPath(
      'AGENTS（旧配置）.md',
      ownerId: owner.id,
    );
    expect(alternate?.content, 'An earlier set of notes.');
    final messages = (restored['chatMessages'] as Map).values.single as List;
    final attachments = messages
        .expand((m) => m['attachments'] as List)
        .toList();
    final file = File(attachments.first['path'] as String);
    expect(await file.length(), bytes.length);
    expect((await sha256.bind(file.openRead()).single).toString(), digest);
    expect(attachments.last['path'], '');
    expect(
      (await app.backupService.preflightDocument(doc.json)).message,
      '这份旧版备份已导入。',
    );
    final withoutReceipt = OxBackupService(
      readState: () => {...restored}..remove(oxLegacyLocalBackupReceipts),
    );
    expect(
      (await withoutReceipt.preflightDocument(doc.json)).message,
      '这份旧版备份已导入。',
    );

    final settings = await app.backupService.exportDocument(
      OxBackupScope.settingsOnly,
    );
    final received = OxAppProviders(
      persistence: OxPersistenceService(
        filePath: '${dir.path}/transfer/state.json',
        vaultClient: SyntheticKeyedVault(),
      ),
    );
    addTearDown(received.dispose);
    final settingsPreview = await received.backupService.preflightDocument(
      settings.json,
    );
    expect(settingsPreview.ok, true, reason: settingsPreview.message);
    await received.importBackupJson(settings.json);
    expect(
      received.themeSkinService.presets.single.config.toJson(),
      appearance.config.toJson(),
    );
  });

  test('旧整包拒绝越界路径与带 DTD 的配置', () async {
    final dir = await Directory.systemTemp.createTemp('ox-bad-local-backup-');
    addTearDown(() => dir.delete(recursive: true));
    for (final files in [
      {
        'files/oxagents/../outside': <int>[1],
      },
      {
        'shared_prefs/orioneko_config.xml': utf8.encode(
          '<!DOCTYPE map SYSTEM "file:///not-a-profile"><map></map>',
        ),
      },
    ]) {
      final input = _archive(dir, files);
      await expectLater(
        OxExternalBackupDocuments.read(input.path, _source),
        throwsFormatException,
      );
    }
  });
}
