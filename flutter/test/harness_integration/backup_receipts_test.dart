import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/backup/ox_backup_history.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';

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
}
