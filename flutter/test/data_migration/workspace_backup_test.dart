import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/backup/ox_backup_workspace.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/backup/backup_page.dart';

Map<String, dynamic> _state(List<OxWorkspaceFile> files) => {
  'agents': [
    {'id': 'reader', 'name': 'Reader'},
  ],
  'workspaceStore': {
    'files': [for (final f in files) f.toJson()],
  },
};

const selected = OxWorkspaceFile(
  path: '/synthetic/private/shelves/note.html',
  sourceName: '书页.html',
  content: ' 页\r\n正文\r尾\n ',
  selectedExcerpt: 'unselected-excerpt',
  utf8Bom: true,
  previousVersion: '',
  previousUtf8Bom: true,
  hasSavedPrevious: true,
);
const other = OxWorkspaceFile(
  path: 'private.txt',
  content: 'unselected-workspace-text',
);
const local = OxWorkspaceFile(
  path: '书页.html',
  content: '本机内容\n',
  previousVersion: '本机上版\r\n',
  selectedExcerpt: '本机选区',
);
const readerDocument = OxWorkspaceFile(
  ownerId: 'reader',
  path: 'library/note.txt',
  content: '读者的资料',
  previousVersion: '读者的上一版\r\n',
  previousUtf8Bom: true,
);
const writerDocument = OxWorkspaceFile(
  ownerId: 'writer',
  path: 'library/note.txt',
  content: '作者的资料',
);

class _Gate extends OxPersistenceService {
  _Gate(String path) : super(filePath: path);
  Completer<void>? waiting;
  final entered = Completer<void>();
  bool fail = false;
  @override
  Future<OxVaultImportResult> importMergedState(
    Map<String, dynamic> state, {
    void Function()? reviewAtCommit,
    OxBackupPreferenceMerge? reconcilePreferences,
  }) async {
    if (waiting != null) {
      if (!entered.isCompleted) entered.complete();
      await waiting!.future;
    }
    return super.importMergedState(
      state, reviewAtCommit: reviewAtCommit, reconcilePreferences: reconcilePreferences,
    );
  }

  @override
  Future<OxVaultImportResult> importWithWorkspace(
    Map<String, dynamic> state, {
    required Map<String, dynamic> Function(Object?) workspaceAtCommit,
    required void Function(Map<String, dynamic>) publishWorkspace,
    void Function()? reviewAtCommit,
    OxBackupPreferenceMerge? reconcilePreferences,
  }) async {
    if (waiting != null) {
      if (!entered.isCompleted) entered.complete();
      await waiting!.future;
    }
    if (fail) throw const FileSystemException('test write failed');
    return super.importWithWorkspace(
      state,
      workspaceAtCommit: workspaceAtCommit,
      publishWorkspace: publishWorkspace,
      reviewAtCommit: reviewAtCommit,
      reconcilePreferences: reconcilePreferences,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('两位 Agent 的同名文本和上一版可在全量备份中独立恢复', () {
    const shared = OxWorkspaceFile(path: 'note.txt', content: '共享的资料');
    final source = OxBackupService(
      readState: () => {
        ..._state([readerDocument, writerDocument, shared]),
        'agents': [
          {'id': 'reader', 'name': 'Reader'},
          {'id': 'writer', 'name': 'Writer'},
        ],
      },
    );
    final archive = source.exportJson(
      OxBackupScope.all,
      workspaceFiles: [readerDocument, writerDocument, shared],
    );
    final target = OxBackupService(readState: () => _state([]));
    final restored = OxWorkspaceStore()
      ..restore(target.merge(archive)['workspaceStore']);
    addTearDown(restored.dispose);
    final reader = restored.byPath(readerDocument.path, ownerId: 'reader')!;
    expect(reader.content, readerDocument.content);
    expect(reader.previousVersion, readerDocument.previousVersion);
    expect(reader.previousUtf8Bom, isTrue);
    expect(
      restored.byPath(writerDocument.path, ownerId: 'writer')?.content,
      writerDocument.content,
    );
    expect(restored.byPath(shared.path)?.content, shared.content);
    expect(restored.files, hasLength(1));
  });

  test('单 Agent 归档拒绝其他 Agent 的文件与篡改的归属', () {
    final source = OxBackupService(
      readState: () => _state([readerDocument, writerDocument]),
    );
    expect(
      () => source.exportSnapshot(
        OxBackupScope.selectedAgent,
        agentId: 'reader',
        workspaceFiles: [writerDocument],
      ),
      throwsFormatException,
    );
    final snapshot = source.exportSnapshot(
      OxBackupScope.selectedAgent,
      agentId: 'reader',
      workspaceFiles: [readerDocument],
    );
    final target = OxBackupService(readState: () => _state([writerDocument]));
    final encoded = jsonEncode(snapshot);
    final restored = OxWorkspaceStore()
      ..restore(target.merge(encoded)['workspaceStore']);
    addTearDown(restored.dispose);
    expect(
      restored.filesForOwner('reader').single.content,
      readerDocument.content,
    );
    expect(
      restored.filesForOwner('writer').single.content,
      writerDocument.content,
    );
    final workspace = snapshot['data']['workspaceDocuments'] as Map;
    final row = (workspace['files'] as List).single as Map;
    row['ownerId'] = 'writer';
    expect(() => target.merge(jsonEncode(snapshot)), throwsFormatException);
    row['ownerId'] = 'reader';
    workspace['version'] = 1;
    expect(() => target.merge(jsonEncode(snapshot)), throwsFormatException);
  });

  test('归档默认省略共享区，明确选取时只输出可移植的快照', () async {
    var source = _state([selected, other]);
    final s = OxBackupService(readState: () => source);
    for (final scope in OxBackupScope.values) {
      final raw = (await s.exportDocument(scope, agentId: 'reader')).json;
      expect(jsonDecode(raw)['data'], isNot(contains('workspaceStore')));
      expect(raw, isNot(contains('workspaceDocuments')));
      expect(raw, isNot(contains('unselected-workspace-text')));
    }
    final raw = (await s.exportDocument(
      OxBackupScope.all,
      workspaceFiles: [selected],
    )).json;
    final row = jsonDecode(raw)['data']['workspaceDocuments']['files'].single;
    expect(row, {
      'name': '书页.html',
      'content': selected.content,
      'utf8Bom': true,
      'previous': {'content': '', 'utf8Bom': true},
    });
    for (final text in [
      'unselected-workspace-text',
      'unselected-excerpt',
      'synthetic/private',
      'note.html',
    ]) {
      expect(raw, isNot(contains(text)));
    }
    for (final scope in [
      OxBackupScope.settingsOnly,
      OxBackupScope.selectedAgent,
    ]) {
      expect(
        () => s.exportSnapshot(
          scope,
          agentId: 'reader',
          workspaceFiles: [selected],
        ),
        throwsFormatException,
      );
    }
    source = _state([selected.copyWith(previousUtf8Bom: false)]);
    await expectLater(
      s.exportDocument(OxBackupScope.all, workspaceFiles: [selected]),
      throwsFormatException,
    );
  });

  test('预检区分原文、上版及 BOM，重名另存可在再次导入和冷启动后去重', () async {
    final dir = Directory.systemTemp.createTempSync('ox-workspace-backup-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final source = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/a/state.json'),
    );
    final target = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/b/state.json'),
    );
    addTearDown(source.dispose);
    addTearDown(target.dispose);
    final actual = await source.saveWorkspaceFile(selected, newCopy: true);
    await source.saveWorkspaceFile(other, newCopy: true);
    await target.saveWorkspaceFile(local, newCopy: true);
    final document = await source.backupService.exportDocument(
      OxBackupScope.all,
      workspaceFiles: [actual],
    );
    final artifact = File('${dir.path}/chosen.oxbak');
    await artifact.writeAsString(document.json, flush: true);
    final raw = await artifact.readAsString();
    final preview = (await target.backupService.preflightDocument(raw))
        .workspace!;
    expect(
      [
        preview.added,
        preview.copies,
        preview.duplicates,
        preview.retainedLocal,
      ],
      [1, 1, 0, 1],
    );
    await target.importBackupJson(raw, reviewedWorkspace: preview);
    final restored = OxAppProviders(
      persistence: OxPersistenceService(filePath: target.persistence!.filePath),
    );
    addTearDown(restored.dispose);
    await restored.restoreFromDiskAsync();
    expect(restored.workspaceStore.files, hasLength(2));
    expect(
      restored.workspaceStore.byPath(local.path)!.toJson(),
      local.toJson(),
    );
    final copy = restored.workspaceStore.byPath('书页 (2).html')!;
    expect(copy.name, selected.name);
    expect(copy.hasPreviousVersion, isTrue);
    expect(OxWorkspaceDocuments.encode(copy.content, bom: copy.utf8Bom), [
      0xef,
      0xbb,
      0xbf,
      ...utf8.encode(selected.content),
    ]);
    expect(
      OxWorkspaceDocuments.encode(
        copy.previousVersion,
        bom: copy.previousUtf8Bom,
      ),
      [0xef, 0xbb, 0xbf],
    );
    expect(copy.selectedExcerpt, isEmpty);
    final again = restored.backupService.preflight(raw).workspace!;
    expect([again.added, again.copies, again.duplicates], [0, 0, 1]);
    await restored.importBackupJson(raw, reviewedWorkspace: again);
    expect(restored.workspaceStore.files, hasLength(2));
    for (final changed in [
      selected.copyWith(previousUtf8Bom: false),
      selected.copyWith(previousVersion: '上版二'),
      selected.copyWith(utf8Bom: false),
    ]) {
      final different = OxBackupService(readState: () => _state([changed]))
          .exportJson(OxBackupScope.all, workspaceFiles: [changed]);
      expect(restored.backupService.preflight(different).workspace!.copies, 1);
    }
  });

  test('旧资料已含相同内部路径的两版文件时，两者仍可分别选择迁移', () {
    final updated = selected.copyWith(content: '晚版');
    final s = OxBackupService(readState: () => _state([selected, updated]));
    final raw = s.exportJson(
      OxBackupScope.all,
      workspaceFiles: [selected, updated],
    );
    final target = OxBackupService(readState: () => _state([]));
    final rows = target.merge(raw)['workspaceStore']['files'] as List;
    expect(rows.map((r) => r['content']), [selected.content, updated.content]);
    expect(rows.map((r) => r['path']), ['书页.html', '书页 (2).html']);
  });

  test('旧快照只恢复可用文本，舍弃来源路径，并识别单 Agent 及损坏的新归档', () {
    final s = OxBackupService(readState: () => _state([]));
    final full = {
      'format': 'orionekox.backup',
      'version': 1,
      'scope': 'all',
      'data': {
        'workspaceStore': {
          'files': [
            {
              'path': r'C:\old-profile\books\reference.txt',
              'content': ' 来源\r\n',
              'previousVersion': 'v1',
            },
            {
              'path': 'content://records/tree/private%2Fspare.txt',
              'content': 'other',
            },
            {'path': 'lost.txt', 'content': '', 'status': 'missingOriginal'},
            {
              'path': 'content://records/bad/%ff',
              'content': 'unknown filename',
            },
            {'path': '', 'sourceName': 'orphan', 'content': 'unregistered'},
            {'path': 'asset.png', 'kind': 'image', 'content': ''},
          ],
        },
      },
    };
    final legacy = jsonEncode(full);
    final counts = s.preflight(legacy).workspace!;
    expect([counts.added, counts.unavailable], [2, 4]);
    final merged = s.merge(legacy)['workspaceStore'];
    expect((merged['files'] as List).map((r) => r['path']), [
      'reference.txt',
      'spare.txt',
    ]);
    expect(jsonEncode(merged), isNot(contains('old-profile')));
    for (final scope in ['selectedAgent', 'settingsOnly']) {
      final forged = jsonEncode({...full, 'scope': scope, 'agentId': 'reader'});
      expect(s.preflight(forged).ok, isFalse);
      expect(() => s.prepareImport(forged), throwsFormatException);
    }
    for (final row in [
      {'name': '../outside.txt', 'content': 'a', 'utf8Bom': false},
      {
        'name': 'encoding.txt',
        'content': String.fromCharCode(0xd800),
        'utf8Bom': false,
      },
      {'name': 'bad.txt', 'content': 'a\u0000', 'utf8Bom': false},
      {
        'name': 'text.txt',
        'content': 'a',
        'utf8Bom': false,
        'previous': {'content': 'b'},
      },
    ]) {
      final bad = jsonEncode({
        ...full,
        'data': {
          OxBackupWorkspace.key: {
            'version': 1,
            'files': [row],
          },
        },
      });
      expect(s.preflight(bad).ok, isFalse);
      expect(() => s.prepareImport(bad), throwsFormatException);
    }
  });

  test('预检后获准的 Agent 写入和失败重试均保留本机版本', () async {
    final dir = Directory.systemTemp.createTempSync('ox-workspace-race-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final disk = _Gate('${dir.path}/state.json');
    final app = OxAppProviders(persistence: disk);
    addTearDown(app.dispose);
    final doc = await app.saveWorkspaceFile(
      const OxWorkspaceFile(path: 'note.txt', content: 'original'),
      newCopy: true,
    );
    final raw = app.backupService.exportJson(
      OxBackupScope.all,
      workspaceFiles: [doc],
    );
    final review = app.backupService.preflight(raw).workspace!;
    expect(review.duplicates, 1);
    app.ensureBuiltinTools();
    disk.waiting = Completer();
    final after = expectLater(
      app.importBackupJson(raw, reviewedWorkspace: review),
      throwsA(isA<OxWorkspaceBackupChanged>()),
    );
    await disk.entered.future.timeout(const Duration(seconds: 3));
    final args = {'path': 'note.txt', 'content': 'approved change'};
    expect(
      (await app.toolExecutor.execute(
        callId: 'one',
        toolName: 'workspace_write',
        arguments: args,
      )).needsConfirmation,
      isTrue,
    );
    expect(
      (await app.toolExecutor.execute(
        callId: 'two',
        toolName: 'workspace_write',
        arguments: args,
        confirmed: true,
      )).ok,
      isTrue,
    );
    disk.waiting!.complete();
    await after;
    expect(app.workspaceStore.byPath('note.txt')!.content, 'approved change');
    final changed = app.backupService.preflight(raw).workspace!;
    expect(changed.copies, 1);
    disk.fail = true;
    final previous = File(disk.filePath).readAsBytesSync();
    await expectLater(
      app.importBackupJson(raw),
      throwsA(isA<FileSystemException>()),
    );
    expect(File(disk.filePath).readAsBytesSync(), previous);
    expect(app.workspaceStore.files, hasLength(1));
    disk.fail = false;
    await app.importBackupJson(raw, reviewedWorkspace: changed);
    expect(app.workspaceStore.byPath('note.txt')!.previousVersion, 'original');
    expect(app.workspaceStore.byPath('note (2).txt')!.content, 'original');
  });

  test('单 Agent 导入不会恢复准备阶段的共享工作区旧值', () async {
    final dir = Directory.systemTemp.createTempSync('ox-agent-workspace-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final disk = _Gate('${dir.path}/state.json');
    final app = OxAppProviders(persistence: disk);
    addTearDown(app.dispose);
    await app.saveWorkspaceFile(local, newCopy: true);
    final incoming = OxBackupService(readState: () => _state([selected]));
    final raw = incoming.exportJson(
      OxBackupScope.selectedAgent,
      agentId: 'reader',
    );
    app.ensureBuiltinTools();
    disk.waiting = Completer();
    final imported = app.importBackupJson(raw);
    await disk.entered.future.timeout(const Duration(seconds: 3));
    final args = {'path': local.path, 'content': 'current local'};
    expect(
      (await app.toolExecutor.execute(
        callId: 'write',
        toolName: 'workspace_write',
        arguments: args,
        confirmed: true,
      )).ok,
      isTrue,
    );
    disk.waiting!.complete();
    await imported;
    expect(app.workspaceStore.byPath(local.path)!.content, 'current local');
    final files = disk.loadSync()['workspaceStore']['files'] as List;
    expect(files.single['content'], 'current local');
    expect(app.hasStoredAgent('reader'), isTrue);
  });

  testWidgets('备份页逐份选择；返回、切换范围和更换资料清除未确认的选择', (t) async {
    final app = OxAppProviders();
    addTearDown(app.dispose);
    app.workspaceStore.upsert(selected);
    app.workspaceStore.upsert(other);
    await t.pumpWidget(MaterialApp(home: BackupPage(providers: app)));
    await t.pumpAndSettle();
    Future<void> tap(String label) async {
      final el = find.text(label).first;
      await t.ensureVisible(el);
      await t.tap(el);
      await t.pumpAndSettle();
    }

    expect(find.text('未选择'), findsOneWidget);
    await tap('共享工作区文本');
    await tap('书页.html');
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(find.text('未选择'), findsOneWidget);
    await tap('共享工作区文本');
    await tap('书页.html');
    await tap('使用所选文件（1）');
    expect(find.text('已选 1 份'), findsOneWidget);
    await tap('指定 Agent');
    expect(find.text('共享工作区文本'), findsNothing);
    await tap('全部数据');
    expect(find.text('未选择'), findsOneWidget);
    await tap('共享工作区文本');
    await tap('书页.html');
    await tap('使用所选文件（1）');
    final replacement = OxAppProviders();
    addTearDown(replacement.dispose);
    replacement.workspaceStore.upsert(other);
    await t.pumpWidget(MaterialApp(home: BackupPage(providers: replacement)));
    await t.pumpAndSettle();
    expect(find.text('未选择'), findsOneWidget);
    expect(find.textContaining('/synthetic/private'), findsNothing);
  });
}
