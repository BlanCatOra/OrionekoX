import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/backup/ox_backup_history.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/backup/backup_page.dart';

void main() {
  test('导出记录仅保留本机最近五次成功保存的文件及真实大小', () async {
    final dir = await Directory.systemTemp.createTemp('ox-backup-history-');
    addTearDown(() => dir.delete(recursive: true));
    final source = '${dir.path}/source.json';
    final target = '${dir.path}/target.json';
    final history = OxBackupHistory(source);
    expect(history.recent(), isEmpty);
    for (var i = 1; i <= 7; i++) {
      history.record(name: '书单-$i.oxbak', scope: '图书管理员', bytes: i * 201);
    }
    final saved = OxBackupHistory(source).recent();
    expect(saved.map((r) => r.name), [
      '书单-7.oxbak',
      '书单-6.oxbak',
      '书单-5.oxbak',
      '书单-4.oxbak',
      '书单-3.oxbak',
    ]);
    expect(saved.first.bytes, 1407);
    expect(saved.first.scope, '图书管理员');
    expect(OxBackupHistory(target).recent(), isEmpty);
    final service = OxBackupService(statePath: source, readState: () => {});
    final archive = await service.exportDocument(
      OxBackupScope.all,
      agentId: '',
    );
    expect(archive.json, isNot(contains('书单-7.oxbak')));
    final file = File('${dir.path}/书单-7.oxbak')
      ..writeAsStringSync(archive.json);
    history.clear();
    expect(OxBackupHistory(source).recent(), isEmpty);
    expect(file.readAsStringSync(), archive.json);
  });

  testWidgets('从最近导出重建损坏记录库并保留原库与备份文件', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ox-backup-receipts-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final statePath = '${dir.path}/state.json';
    final history = OxBackupHistory(statePath);
    final receipts = File('$statePath.backups.sqlite3');
    history.record(name: '旧备份.oxbak', scope: '全部数据', bytes: 70);
    const damaged = 'damaged receipt database';
    receipts.writeAsStringSync(damaged);
    final backup = File('${dir.path}/原始备份.oxbak')
      ..writeAsStringSync('{"format":"orionekox.backup","version":1,"scope":"all","data":{}}');
    final before = backup.readAsBytesSync();
    final providers = OxAppProviders(persistence: OxPersistenceService(filePath: statePath));
    addTearDown(providers.dispose);
    await tester.pumpWidget(MaterialApp(home: OxThemeHost(
      controller: providers.themeController,
      child: BackupPage(providers: providers),
    )));
    await tester.pumpAndSettle();
    final retry = find.widgetWithText(OxButton, '重新读取');
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(find.text('导出记录库已损坏'), findsOneWidget);

    final rebuild = find.widgetWithText(OxButton, '重建记录库');
    await tester.tap(rebuild.hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('取消').hitTestable());
    await tester.pumpAndSettle();
    expect(receipts.readAsStringSync(), damaged);
    await tester.tap(rebuild.hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(rebuild.hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('没有历史备份记录'), findsOneWidget);
    expect(history.recent(), isEmpty);

    final archive = dir.listSync().whereType<Directory>().singleWhere(
      (entry) => entry.uri.pathSegments.any((part) => part.startsWith('state.json.backups.sqlite3.recovery-')),
    );
    final preserved = File('${archive.path}/${receipts.uri.pathSegments.last}');
    expect(preserved.readAsStringSync(), damaged);
    expect(backup.readAsBytesSync(), before);
    history.record(name: '新导出.oxbak', scope: '全部数据', bytes: 256);
    expect(OxBackupHistory(statePath).recent().single.name, '新导出.oxbak');
    expect(history.rebuildDamagedIndex(), isFalse);
    expect(OxBackupHistory(statePath).recent().single.bytes, 256);
  });
}
