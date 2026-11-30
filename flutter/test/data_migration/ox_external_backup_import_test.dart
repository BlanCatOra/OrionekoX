import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/backup/ox_external_backup_documents.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:sqlite3/sqlite3.dart';

import 'synthetic_keyed_vault.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final (source, fixture) in [
    (OxExternalBackupSource.kelivo, 'kelivo-backup.zip'),
    (OxExternalBackupSource.rikkaHub, 'rikka-backup.zip'),
  ]) {
    test('${source.label} 备份预检后保存到原 Agent 归属并立即出现在会话列表', () async {
      final dir = await Directory.systemTemp.createTemp('ox-external-import-');
      addTearDown(() => dir.delete(recursive: true));
      final stateFile = File('${dir.path}/state.json');
      final persistence = OxPersistenceService(
        filePath: stateFile.path,
        vaultClient: SyntheticKeyedVault(),
      );
      await persistence.saveConfirmed({
        'agents': [
          {'id': 'local-gardener', 'name': 'Gardener'},
        ],
        'agentId': 'local-gardener',
        'sessionId': 'local-chat',
        'chatSessions': [
          {'id': 'local-chat', 'agentId': 'local-gardener', 'title': 'Garden'},
        ],
        'chatMessages': {
          'local-chat': [
            {'id': 'local-row', 'isUser': true, 'text': 'The garden is open.'},
          ],
        },
      });
      final app = OxAppProviders(persistence: persistence)..restoreFromDisk();
      addTearDown(app.dispose);
      final chat = OxChatRuntimeController(
        appProviders: app,
        seedInitialDemo: false,
        resumeHarness: false,
      );
      addTearDown(chat.dispose);
      app.onWorkflowBackupRestored = (state) {
        if (state != null) chat.refreshWorkflowSessions(state);
      };

      final original = stateFile.readAsBytesSync();
      final document = await OxExternalBackupDocuments.read(
        '../tools/import-fixtures/$fixture',
        source,
      );
      expect(document.conversations, 2);
      final preview = await app.backupService.preflightDocument(document.json);
      expect(preview.ok, isTrue, reason: preview.message);
      expect(stateFile.readAsBytesSync(), original);

      await app.importBackupJson(document.json);
      expect(chat.activeSessionId, 'local-chat');
      expect(chat.messagesOf('local-chat').single.text, 'The garden is open.');
      final imported = chat.sessions.where((row) => row.id != 'local-chat');
      expect(imported.length, 2);
      final saved = persistence.loadSync();
      for (final session in imported) {
        expect(session.agentId, isNot('local-gardener'));
        expect(app.activeAgentById(session.agentId), isNotNull);
        expect(chat.messagesOf(session.id), isNotEmpty);
        expect((saved['chatMessages'] as Map)[session.id], isNotEmpty);
      }
      await app.importBackupJson(document.json);
      expect(chat.sessions.length, 3);
    });
  }

  test('RikkaHub 会话附件落盘后可按原字节读取', () async {
    final dir = await Directory.systemTemp.createTemp('ox-rikka-media-');
    addTearDown(() => dir.delete(recursive: true));
    final source = File('../tools/import-fixtures/rikka-backup.zip');
    final contents = ZipDecoder().decodeBytes(await source.readAsBytes());
    final database = File('${dir.path}/source.sqlite')
      ..writeAsBytesSync(contents.findFile('rikka_hub.db')!.content);
    final db = sqlite3.open(database.path);
    try {
      final row = db
          .select(
            'SELECT id, messages, select_index FROM message_node ORDER BY node_index LIMIT 1',
          )
          .single;
      final variants = jsonDecode(row['messages'] as String) as List;
      final selected = variants[row['select_index'] as int] as Map;
      (selected['parts'] as List).add({
        'type': 'document',
        'url': 'file:///data/local/sample/files/upload/tides.txt',
        'mime': 'text/plain',
      });
      db.execute('UPDATE message_node SET messages = ? WHERE id = ?', [
        jsonEncode(variants),
        row['id'],
      ]);
    } finally {
      db.close();
    }
    final expected = utf8.encode('High tide at noon.\n');
    final archive = Archive()
      ..addFile(contents.findFile('settings.json')!)
      ..addFile(ArchiveFile.bytes('rikka_hub.db', database.readAsBytesSync()))
      ..addFile(ArchiveFile.bytes('upload/tides.txt', expected));
    final input = File('${dir.path}/backup.zip')
      ..writeAsBytesSync(ZipEncoder().encode(archive));
    final document = await OxExternalBackupDocuments.read(
      input.path,
      OxExternalBackupSource.rikkaHub,
    );
    expect(document.attachments, 1);
    expect(document.json, isNot(contains('file:///data/local/sample')));
    final state = OxPersistenceService(
      filePath: '${dir.path}/state.json',
      vaultClient: SyntheticKeyedVault(),
    );
    final app = OxAppProviders(persistence: state);
    addTearDown(app.dispose);
    expect((await app.backupService.preflightDocument(document.json)).ok, true);
    expect(
      await Directory('${state.filePath}.chat-attachments').exists(),
      false,
    );
    await app.importBackupJson(document.json);
    final persisted = state.loadSync();
    final attachment = (persisted['chatMessages'] as Map).values
        .expand((rows) => rows as List)
        .expand((row) => row['attachments'] as List? ?? const [])
        .single;
    expect(attachment['path'], startsWith(dir.path));
    expect(await File(attachment['path'] as String).readAsBytes(), expected);
    expect(attachment['bytes'], expected.length);
    expect(attachment.containsKey('archiveEntry'), false);
    expect(attachment.containsKey('backupFile'), false);
  });

  test('备份 ZIP 先核对所有归档路径', () async {
    final dir = await Directory.systemTemp.createTemp('ox-external-invalid-');
    addTearDown(() => dir.delete(recursive: true));
    final archive = Archive()
      ..addFile(ArchiveFile.bytes('settings.json', utf8.encode('{}')))
      ..addFile(ArchiveFile.bytes('../settings.json', utf8.encode('{}')));
    final file = File('${dir.path}/invalid.zip')
      ..writeAsBytesSync(ZipEncoder().encode(archive));
    await expectLater(
      OxExternalBackupDocuments.read(
        file.path,
        OxExternalBackupSource.rikkaHub,
      ),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('无效路径'),
        ),
      ),
    );
  });
}
