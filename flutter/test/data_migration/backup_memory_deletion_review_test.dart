import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/memory/ox_memory_deleted_lineages.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/backup/backup_page.dart';

import 'synthetic_keyed_vault.dart';

const _catalog = 'catalog';
const _annex = 'annex';
const _deleted = OxDeletedMemoryLineages.key;
const _shelf = OxMemoryRecord(
  id: 'shelf',
  agentId: _catalog,
  layer: OxMemoryLayer.l2,
  content: '旧地图存放在西库。',
);
const _hours = OxMemoryRecord(
  id: 'hours',
  agentId: _catalog,
  layer: OxMemoryLayer.l2,
  content: '阅览室下午开放。',
);

String _backup(
  Map<String, dynamic> memory, {
  Map<String, dynamic> data = const {},
  OxBackupScope scope = OxBackupScope.all,
}) => jsonEncode({
  'format': 'orionekox.backup',
  'version': 1,
  'scope': scope.name,
  if (scope == OxBackupScope.selectedAgent) 'agentId': _catalog,
  'data': {...data, 'memoryStore': memory},
});

void _delete(OxMemoryStore store, OxMemoryRecord note) {
  store.saveNote(note);
  store.remove(note.agentId, note.id, note.layer);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('备份导出按范围保留已删除笔记标识并拒绝错配和损坏的标识', () async {
    final store = OxMemoryStore();
    addTearDown(store.dispose);
    _delete(store, _shelf);
    _delete(store, _shelf.copyWith(agentId: _annex));
    final service = OxBackupService(
      readState: () => {'fontScale': 1.0},
      readMemory: store.backupSnapshot,
    );

    Future<Map> export(OxBackupScope scope) async {
      final doc = await service.exportDocument(scope, agentId: _catalog);
      return jsonDecode(doc.json)['data'] as Map;
    }

    final allMemory = (await export(OxBackupScope.all))['memoryStore'] as Map;
    final markers = allMemory[_deleted] as Map;
    expect(markers.keys, unorderedEquals([_catalog, _annex]));
    expect(allMemory['agents'], isEmpty);
    final selected = await export(OxBackupScope.selectedAgent);
    final selectedMemory = selected['memoryStore'] as Map<String, dynamic>;
    expect((selectedMemory[_deleted] as Map).keys, [_catalog]);
    expect(
      service
          .preflight(
            _backup(selectedMemory, scope: OxBackupScope.selectedAgent),
          )
          .ok,
      isTrue,
    );
    expect(
      (await export(OxBackupScope.settingsOnly)).containsKey('memoryStore'),
      isFalse,
    );

    for (final raw in [
      _backup(
        allMemory.cast<String, dynamic>(),
        scope: OxBackupScope.selectedAgent,
      ),
      _backup(
        allMemory.cast<String, dynamic>(),
        scope: OxBackupScope.settingsOnly,
      ),
      _backup({_deleted: markers}),
      _backup({
        'agents': {},
        _deleted: {
          _catalog: [
            {
              'id': _shelf.id,
              'fingerprints': ['broken'],
            },
          ],
        },
      }),
    ]) {
      expect(service.preflight(raw).ok, isFalse);
      expect(() => service.prepareImport(raw), throwsFormatException);
    }
  });

  test('预检按重定位后的记录匹配，并保留其他 Agent 的同名笔记', () async {
    final dir = Directory.systemTemp.createTempSync('ox-backup-preview-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final local = OxMemoryStore();
    final source = OxMemoryStore();
    addTearDown(local.dispose);
    addTearDown(source.dispose);
    const session = 's_main';
    const turn = 'catalog-turn';
    const archivedMessage = '请更新馆藏地图索引。';
    final archived = _shelf.copyWith(
      sourceSession: session,
      sourceTurnId: turn,
      sourceMessageDigest: OxMemoryRecord.digestSourceMessage(archivedMessage),
    );
    _delete(local, archived);
    local.saveNote(_hours);
    local.saveNote(_hours.copyWith(agentId: _annex));
    source.saveNote(archived);
    source.saveNote(archived.copyWith(agentId: _annex));
    _delete(source, _hours);

    Map<String, dynamic> chat(String text) => {
      'chatSessions': [
        {'id': session, 'agentId': _catalog},
      ],
      'chatMessages': {
        session: [
          {'id': turn, 'text': text, 'isUser': true},
        ],
      },
    };

    final raw = _backup(
      source.backupSnapshot(),
      data: chat(archivedMessage),
    ).padRight(33 * 1024);
    final service = OxBackupService(
      readState: () => chat('馆藏地图索引已核对。'),
      readMemory: local.backupSnapshot,
      statePath: '${dir.path}/state.json',
    );
    final preview = await service.preflightDocument(raw);
    expect(preview.ok, isTrue, reason: preview.message);
    expect(preview.needsConfirmation, isTrue);
    expect(preview.chatChanges.summary(), '将新增 1 个会话，将新增 1 条消息');
    expect(preview.entries, 3);
    expect(preview.memoryDeletion.skippedIncoming, 1);
    expect(preview.memoryDeletion.removedLocal, 1);
    expect(preview.chatSourceCopies[session], startsWith('s_backup_'));

    final import = await service.prepareDocument(raw);
    final memory = import.incomingMemory!;
    final relocated = (memory['agents'][_catalog] as List).single as Map;
    expect(relocated['id'], startsWith('mem_backup_'));
    expect(relocated['sourceSession'], preview.chatSourceCopies[session]);
    expect(import.memoryDeletion.matches(preview.memoryDeletion), isTrue);
    local.mergeBackupSnapshot(memory);
    expect(local.readCurrentRecords(_catalog), isEmpty);
    expect(
      local.readCurrentRecords(_annex).map((row) => row.id),
      unorderedEquals([_hours.id, _shelf.id]),
    );
  });

  test('提交前匹配笔记的版本变化时拒绝过期确认，即使移除数量相同', () async {
    final dir = Directory.systemTemp.createTempSync('ox-backup-delete-review-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final vault = SyntheticKeyedVault();
    final path = '${dir.path}/state.json';
    final persistence = OxPersistenceService(
      filePath: path,
      vaultClient: vault,
    );
    final target = OxAppProviders(persistence: persistence)..restoreFromDisk();
    addTearDown(target.dispose);
    final source = OxMemoryStore();
    addTearDown(source.dispose);
    final revised = _shelf.copyWith(content: '旧地图存放在东库。');
    source.saveNote(_shelf);
    source.saveNote(revised, replacing: _shelf);
    source.remove(revised.agentId, revised.id, revised.layer);

    target.memoryStore.saveNote(_shelf);
    target.memoryStore.saveNote(_shelf.copyWith(agentId: _annex));
    target.persistNow();
    await target.flushPersistence(throwOnError: true);
    final originalState = File(path).readAsStringSync();
    final raw = _backup(
      source.backupSnapshot(),
      data: {
        'fontScale': 1.25,
        'providers': [
          {'id': 'archive', 'name': '馆藏接口', 'apiKey': 'fixture-key'},
        ],
      },
    );
    final review = target.backupService.preflight(raw);
    expect(review.ok, isTrue, reason: review.message);
    expect(review.memoryDeletion.removedLocal, 1);
    final started = vault.wrapStarted = Completer<void>();
    final release = vault.wrapGate = Completer<void>();
    final rejected = expectLater(
      target.importBackupJson(
        raw,
        reviewedMemoryDeletion: review.memoryDeletion,
      ),
      throwsA(isA<OxBackupMemoryDeletionChanged>()),
    );
    try {
      await started.future.timeout(const Duration(seconds: 5));
      target.memoryStore.saveNote(revised, replacing: _shelf);
    } finally {
      release.complete();
    }
    await rejected;
    expect(File(path).readAsStringSync(), originalState);
    expect(
      target.memoryStore.readCurrentRecords(_catalog).single.content,
      revised.content,
    );

    final latest = target.backupService.preflight(raw);
    expect(latest.memoryDeletion.removedLocal, 1);
    expect(latest.memoryDeletion.matches(review.memoryDeletion), isFalse);
    await target.importBackupJson(
      raw,
      reviewedMemoryDeletion: latest.memoryDeletion,
    );
    expect(persistence.loadSync()['fontScale'], 1.25);
    expect(target.memoryStore.readCurrentRecords(_catalog), isEmpty);
    expect(
      target.memoryStore.readCurrentRecords(_annex).single.content,
      _shelf.content,
    );
  });

  testWidgets('备份页在预检和执行确认中显示两项实际删除影响', (tester) async {
    final target = OxAppProviders();
    addTearDown(target.dispose);
    final source = OxMemoryStore();
    addTearDown(source.dispose);
    _delete(target.memoryStore, _shelf);
    target.memoryStore.saveNote(_hours);
    source.saveNote(_shelf);
    _delete(source, _hours);

    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: target.themeController,
          child: BackupPage(providers: target),
        ),
      ),
    );
    await tester.enterText(
      find.byType(TextField).first,
      _backup(source.backupSnapshot()),
    );
    await tester.pumpAndSettle();
    const skipped = '本机已删除的来档笔记将跳过，共 1 条。';
    const removed = '源设备已删除的本机匹配笔记将移除，共 1 条。';
    expect(find.text(skipped), findsOneWidget);
    expect(find.text(removed), findsOneWidget);

    final action = find.text('按预检方案导入');
    await tester.ensureVisible(action);
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.text('确认执行导入'), findsOneWidget);
    expect(find.textContaining('$skipped\n$removed'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(
      target.memoryStore.readCurrentRecords(_catalog).single.id,
      _hours.id,
    );
  });
}
