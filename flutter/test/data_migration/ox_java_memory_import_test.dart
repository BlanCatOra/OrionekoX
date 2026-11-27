import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/backup/ox_java_memory_files.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/backup/ox_java_memory_import.dart';
import 'package:orionekox/core/services/memory/ox_core_memory.dart';
import 'package:orionekox/core/services/memory/ox_memory_markdown_codec.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/backup/backup_page.dart';
import 'package:orionekox/features/backup/java_memory_import_page.dart';

const _fixture = 'test/fixtures/java_memory_backup.zip';
const _targets = {'ox': 'alice', 'other': 'bob'};
OxMemoryRecord _note(String id, String content, {String owner = 'alice'}) =>
    OxMemoryRecord(
      id: id,
      agentId: owner,
      layer: OxMemoryLayer.l2,
      content: content,
    );
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('从桌面系统窗口读取原始目录、ZIP 或取消选择', () async {
    if (!Platform.isLinux) return;
    final root = await Directory.systemTemp.createTemp('ox-memory-picker-');
    addTearDown(() => root.delete(recursive: true));
    final folder = Directory('${root.path}/资料 | 甲 ');
    final agent = await Directory('${folder.path}/catalogue').create(recursive: true);
    await File('${agent.path}/memory.md').writeAsString('⟦oxmem⟧{"id":"note"}\n核对目录\n');
    var cancel = false;
    const channel = MethodChannel('orionekox/file_picker');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (cancel) return null;
      if (call.method == 'pickDirectory') return [folder.path];
      expect(call.method, 'pickFiles');
      expect(call.arguments['extensions'], ['zip']);
      return [File(_fixture).absolute.path];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    expect((await OxJavaMemoryFiles.pick(true))!.agents, ['catalogue']);
    expect((await OxJavaMemoryFiles.pick(false))!.records, isNotEmpty);
    cancel = true;
    expect(await OxJavaMemoryFiles.pick(true), isNull);
  });

  test('原 Java 写入的备份保存层级、来源和非连续版本号，重复导入可跳过', () {
    // ZIP 来自 OxLocalBackup.backup，正文由 OxMemoryOntology 写入。
    final source = OxJavaMemoryFiles.readZip(_fixture);
    expect(source.agents.toSet(), {'ox', 'other'});
    expect(source.records.length, 4);
    expect(source.excluded, 2);
    expect(source.staleMirrors, 0);
    expect(
      source.sections.map((s) => s.name),
      containsAll(['CORE', 'ABOUT_USER', 'ABOUT_AGENT', 'CURRENT']),
    );
    final store = OxMemoryStore();
    addTearDown(store.dispose);
    final preview = store.previewJavaImport(source, _targets);
    expect(store.allRecords, isEmpty);
    expect(store.applyJavaImport(preview), 4);
    final n = store.recordsForLink('alice', id: 'j-station').single;
    expect(n.layer, OxMemoryLayer.l3);
    expect(n.version, 4);
    expect(n.content, '车站改在北门\n第二行');
    expect(n.sourceSession, isEmpty);
    expect(
      DateTime.parse(n.updatedAt).millisecondsSinceEpoch,
      n.javaSource!.metadata['created'],
    );
    expect(n.sourceTurnId, 'old-turn-not-in-flutter');
    expect(n.javaSource!.channel, 'tool:remember');
    expect(n.javaSource!.agent, 'ox');
    expect(n.history.map((v) => v.number), [1]);
    expect(n.history.single.content, '车站原在西门');
    expect(n.javaSource!.versionDetails(1)!['origin'], 'user');
    expect(n.javaSource!.versionDetails(1)!['provenance'], 'user:manual');
    expect(
      store.recordsForLink('bob', id: 'j-paper').single.content,
      '另一个 Agent 的米色',
    );
    expect(
      OxCoreMemory.select(
        'alice',
        store.recordsOf('alice'),
        sourceAvailable: (_) => true,
      ).entries,
      isEmpty,
    );
    final repeat = store.previewJavaImport(source, _targets);
    expect(
      repeat.entries.every((e) => e.action == OxJavaMemoryAction.duplicate),
      isTrue,
    );
    expect(store.applyJavaImport(repeat), 0);
    final markdown = OxMemoryMarkdownCodec.decode(
      'alice',
      store.exportMarkdown('alice'),
    );
    final old = markdown.firstWhere((r) => r.id == n.id);
    expect(old.toJson(), n.toJson());
    final json = store.backupSnapshot();
    final recovered = OxMemoryStore();
    addTearDown(recovered.dispose);
    recovered.restore(json);
    final restored = recovered.recordsForLink('alice', id: n.id).single;
    expect(restored.toJson(), n.toJson());
    recovered.restoreVersion(restored, 1);
    final next = recovered.recordsForLink('alice', id: n.id).single;
    expect(next.version, 5);
    expect(next.content, '车站原在西门');
    expect(next.history.map((v) => v.number), [1, 4]);
    expect(next.javaSource!.channel, 'tool:remember');
  });

  test('Flutter 备份从现有导出和导入入口往返保留 Java 来源与历史', () async {
    final dir = Directory.systemTemp.createTempSync('ox-java-backup-');
    addTearDown(() => dir.deleteSync(recursive: true));
    OxAppProviders app(String tag) => OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/$tag.json'),
    )..restoreFromDisk();
    final original = app('before');
    addTearDown(original.dispose);
    final src = OxJavaMemoryFiles.readZip(_fixture);
    original.memoryStore.applyJavaImport(
      original.memoryStore.previewJavaImport(src, {'ox': 'ox'}),
    );
    final json = original.backupService.exportJson(OxBackupScope.all);
    final incoming = app('after');
    addTearDown(incoming.dispose);
    await incoming.importBackupJson(json);
    final old = original.memoryStore
        .recordsForLink('ox', id: 'j-station')
        .single;
    final result = incoming.memoryStore
        .recordsForLink('ox', id: 'j-station')
        .single;
    expect(result.toJson(), old.toJson());
    expect(result.history.single.number, 1);
    expect(result.version, 4);
  });
  test('只有 core.md 时按原标识恢复 L3，多行正文保持原样，过时镜像不会复活记录', () {
    const core = '## CORE\n自定义规则\n## PROMOTED_L3\n- [old] 临时地点\n次行\n';
    final partial = OxJavaMemoryImport.parse([
      (agent: 'native', file: 'core.md', text: core),
    ]);
    final only = partial.records.single;
    expect(
      (only.id, only.layer, only.content),
      ('old', OxMemoryLayer.l3, '临时地点\n次行'),
    );
    expect(only.updatedAt, isEmpty);
    expect(only.sourceTurnId, isEmpty);
    expect(only.javaSource!.channel, isEmpty);
    expect(only.javaSource!.metadata.containsKey('version'), isFalse);
    expect(only.history, isEmpty);
    final canonical = OxJavaMemoryImport.parse([
      (
        agent: 'native',
        file: 'memory.md',
        text: '⟦oxmem⟧{"id":"old","status":"superseded"}\n已退休',
      ),
      (agent: 'native', file: 'core.md', text: core),
    ]);
    expect(canonical.records, isEmpty);
    expect(canonical.staleMirrors, 1);
    final tmp = Directory.systemTemp.createTempSync('ox-java-dir-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final folder = Directory('${tmp.path}/files/oxagents/native')
      ..createSync(recursive: true);
    File('${folder.path}/core.md').writeAsStringSync(core);
    expect(
      OxJavaMemoryFiles.readDirectory(tmp.path).records.single.content,
      only.content,
    );
    Directory('${folder.path}/oxagents').createSync();
    expect(OxJavaMemoryFiles.readDirectory(folder.path).agents, ['native']);
  });

  test('本机升级只枚举同应用旧目录与原备份命名，选择前不解析也不写入', () async {
    final tmp = Directory.systemTemp.createTempSync('ox-java-upgrade-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    expect(OxJavaMemoryFiles.installedAt(tmp.path), isEmpty);
    final folder = Directory('${tmp.path}/oxagents/ox')
      ..createSync(recursive: true);
    final raw = File('${folder.path}/memory.md')
      ..writeAsStringSync('⟦oxmem⟧{"id":"x"}\n本机旧正文\n');
    final backups = Directory('${tmp.path}/backups')..createSync();
    final native = File('${backups.path}/20261101-112233.zip');
    File(_fixture).copySync(native.path);
    File('${backups.path}/other.zip').writeAsStringSync('其他备份');
    Link('${backups.path}/20260101-010101.zip').createSync(native.path);
    Link('${folder.parent.path}/other').createSync(folder.path);
    final found = OxJavaMemoryFiles.installedAt(tmp.path);
    expect(found.map((v) => v.name), ['本机旧版记忆', '20261101-112233.zip']);
    expect(
      (await OxJavaMemoryFiles.readInstalled(found.first))
          .records
          .single
          .content,
      '本机旧正文',
    );
    expect(
      (await OxJavaMemoryFiles.readInstalled(found.last)).records.length,
      4,
    );
    expect(raw.readAsStringSync(), '⟦oxmem⟧{"id":"x"}\n本机旧正文\n');
    native.deleteSync();
    await expectLater(
      OxJavaMemoryFiles.readInstalled(found.last),
      throwsFormatException,
    );
  });

  test('冲突保留本地与其历史，可选择另存，重试和并发编辑都不会覆盖', () {
    final source = OxJavaMemoryFiles.readZip(_fixture);
    final store = OxMemoryStore();
    addTearDown(store.dispose);
    store.upsert(_note('j-paper', '手写旧版'));
    store.upsert(_note('j-paper', '手写新版'));
    final preview = store.previewJavaImport(source, {'ox': 'alice'});
    expect(
      preview.entries
          .where((e) => e.action == OxJavaMemoryAction.keepLocal)
          .single
          .record
          .content,
      '使用米色纸张',
    );
    store.upsert(_note('j-paper', '预览后的本地保存'));
    expect(
      () => store.applyJavaImport(preview),
      throwsA(isA<OxMemoryStorageException>()),
    );
    expect(store.allRecords.length, 1);
    final again = store.previewJavaImport(source, {
      'ox': 'alice',
    }, keepCopies: true);
    expect(store.applyJavaImport(again), 3);
    expect(
      store.recordsForLink('alice', id: 'j-paper').single.history.length,
      2,
    );
    expect(
      store.recordsForLink('alice', id: 'j-paper~java').single.content,
      '使用米色纸张',
    );
    final repeat = store.previewJavaImport(source, {
      'ox': 'alice',
    }, keepCopies: true);
    expect(store.applyJavaImport(repeat), 0);
    expect(store.recordsOf('bob'), isEmpty);
  });

  test('不同层的同名本地条目保留各自标识，已导入条目移层后重试保留用户变更', () {
    final source = OxJavaMemoryImport.parse([
      (
        agent: 'old',
        file: 'memory.md',
        text: '⟦oxmem⟧{"id":"shared","promoted":true}\n旧版常驻',
      ),
    ]);
    final store = OxMemoryStore();
    addTearDown(store.dispose);
    store.upsert(_note('shared', '本地 L2'));
    final plan = store.previewJavaImport(source, {'old': 'alice'});
    expect(plan.entries.single.action, OxJavaMemoryAction.add);
    expect(store.applyJavaImport(plan), 1);
    expect(
      store.recordsForLink('alice', id: 'shared').map((r) => r.layer).toSet(),
      {OxMemoryLayer.l2, OxMemoryLayer.l3},
    );
    final other = OxMemoryStore();
    addTearDown(other.dispose);
    other.applyJavaImport(other.previewJavaImport(source, {'old': 'alice'}));
    final prior = other.recordsOf('alice').single;
    other.upsert(prior.copyWith(layer: OxMemoryLayer.l2), replacing: prior);
    final retry = other.previewJavaImport(source, {'old': 'alice'});
    expect(retry.entries.single.action, OxJavaMemoryAction.keepLocal);
    expect(other.applyJavaImport(retry), 0);
    expect(other.recordsOf('alice').single.layer, OxMemoryLayer.l2);
  });

  test('失败保持整份快照，写入后未确认就退出仍可幂等重试', () {
    final tmp = Directory.systemTemp.createTempSync('ox-java-transaction-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final path = '${tmp.path}/runtime.json';
    final store = OxMemoryStore.withStateFile(path, () => {});
    addTearDown(store.dispose);
    store.upsert(_note('keep', '保留的正文'));
    final disk = File(store.markdownPath!);
    final before = disk.readAsStringSync();
    final source = OxJavaMemoryFiles.readZip(_fixture);
    final planned = store.previewJavaImport(source, _targets);
    final lock = File('${disk.path}.lock');
    lock.deleteSync();
    Directory(lock.path).createSync();
    expect(
      () => store.applyJavaImport(planned),
      throwsA(isA<OxMemoryStorageException>()),
    );
    expect(disk.readAsStringSync(), before);
    Directory(lock.path).deleteSync();
    expect(store.applyJavaImport(planned), 4);
    final reopen = OxMemoryStore.withStateFile(path, () => {});
    addTearDown(reopen.dispose);
    expect(
      reopen.applyJavaImport(reopen.previewJavaImport(source, _targets)),
      0,
    );
    expect(reopen.recordsForLink('alice', id: 'keep').single.content, '保留的正文');
  });

  test('备份记忆的校验和不符时保留本地库', () {
    final root = Directory.systemTemp.createTempSync('ox-memory-checksum-');
    addTearDown(() => root.deleteSync(recursive: true));
    const marker = 'A small paper notebook.';
    final entry = ArchiveFile.string('files/oxagents/ox/memory.md', marker)
      ..compression = CompressionType.none;
    final bytes = ZipEncoder().encodeBytes(Archive()..addFile(entry));
    final index = latin1.decode(bytes).indexOf(marker);
    expect(index, isNonNegative);
    bytes[index] = 'B'.codeUnitAt(0);
    final file = File('${root.path}/notes.zip')..writeAsBytesSync(bytes);
    expect(() => OxJavaMemoryFiles.readZip(file.path), throwsFormatException);
  });

  test('损坏条目和重复路径报告异常，其他目录的同名文件忽略', () {
    expect(
      () => OxJavaMemoryImport.parse([
        (agent: 'one', file: 'memory.md', text: '⟦oxmem⟧{invalid}\ntext'),
      ]),
      throwsFormatException,
    );
    const doc = (
      agent: 'one',
      file: 'core.md',
      text: '## PROMOTED_L3\n- [x] y\n',
    );
    expect(() => OxJavaMemoryImport.parse([doc, doc]), throwsFormatException);
    final tmp = Directory.systemTemp.createTempSync('ox-java-zip-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final archive = Archive()
      ..add(
        ArchiveFile.bytes(
          'files/other/one/memory.md',
          utf8.encode('unrelated'),
        ),
      );
    final file = File('${tmp.path}/backup.zip')
      ..writeAsBytesSync(ZipEncoder().encode(archive));
    expect(OxJavaMemoryFiles.readZip(file.path).agents, isEmpty);
    file.writeAsBytesSync([0, 1, 2, 3]);
    expect(() => OxJavaMemoryFiles.readZip(file.path), throwsFormatException);
  });

  testWidgets('从备份页可进入旧版导入，选择前只预览，导入后可核对并重复运行', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('ox-java-ui-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final p = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${tmp.path}/state.json'),
    )..restoreFromDisk();
    addTearDown(p.dispose);
    p.upsertAgent(const OxAgentSummary(id: 'local-b', name: '本地乙'));
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(650, 950);
    addTearDown(tester.view.reset);
    Future<void> open(Widget page) async {
      await tester.pumpWidget(
        MaterialApp(
          home: OxThemeHost(controller: p.themeController, child: page),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(String text) async {
      final target = find.text(text).first;
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await open(BackupPage(providers: p));
    await tap('导入旧版记忆');
    expect(find.text('选择备份 ZIP'), findsOneWidget);
    Navigator.of(tester.element(find.text('选择备份 ZIP'))).pop();
    await tester.pumpAndSettle();
    await open(
      JavaMemoryImportPage(
        providers: p,
        pick: (_) async => OxJavaMemoryFiles.readZip(_fixture),
      ),
    );
    await tap('选择备份 ZIP');
    expect(p.memoryStore.allRecords, isEmpty);
    expect(find.text('旧版 Agent · other'), findsOneWidget);
    expect(find.text('导入预览 · 3 条待写入'), findsOneWidget);
    await tap('按预览导入');
    expect(p.memoryStore.recordsOf('ox').length, 3);
    expect(p.memoryStore.recordsOf('other'), isEmpty);
    expect(find.text('已导入 3 条记忆。'), findsOneWidget);
    final owner = find.widgetWithText(OxCard, '旧版 Agent · other');
    final dropdown = find.descendant(
      of: owner,
      matching: find.byType(DropdownButton<String>),
    );
    await tester.ensureVisible(dropdown);
    await tester.tap(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('本地乙 · local-b').last);
    await tester.pumpAndSettle();
    expect(find.text('导入预览 · 1 条待写入'), findsOneWidget);
    await tap('按预览导入');
    expect(
      p.memoryStore.recordsOf('local-b').single.javaSource!.agent,
      'other',
    );
    expect(p.memoryStore.recordsOf('ox').length, 3);
  });
}
