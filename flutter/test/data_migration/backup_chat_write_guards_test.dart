import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/backup/ox_backup_service.dart';

Map<String, dynamic> _state(String text) => {
  'chatSessions': [
    {'id': 'trip', 'agentId': 'guide'},
  ],
  'chatMessages': {
    'trip': [
      {'id': 'map', 'text': text},
    ],
  },
};
String _backup(Map data) => jsonEncode({
  'format': 'orionekox.backup',
  'version': 1,
  'scope': 'all',
  'data': data,
});

void main() {
  test('备份中的空值或错误类型不能清除已有聊天记录', () {
    final local = _state('本机地图');
    final service = OxBackupService(readState: () => local);
    for (final data in <Map>[
      {'chatSessions': null},
      {'chatSessions': {}},
      {'chatMessages': null},
      {'chatMessages': '旧格式'},
      {
        'chatMessages': {'trip': null},
      },
      {
        'chatMessages': {'trip': {}},
      },
    ]) {
      final raw = _backup(data);
      expect(service.preflight(raw).ok, isFalse, reason: data.toString());
      expect(() => service.prepareImport(raw), throwsFormatException);
    }
    final blank = service.merge(
      _backup({'chatSessions': [], 'chatMessages': {}}),
    );
    expect(blank, local);
  });

  test('实际写入前检测会话变化，避免用旧快照替换后来编辑的正文', () {
    final old = _state('上午的路线');
    final service = OxBackupService(readState: () => old);
    final plan = service.prepareImport(_backup(_state('备份中的路线')));
    final latest = _state('刚修改的路线');
    expect(
      () => plan.reconcilePreferences(plan.state, latest),
      throwsFormatException,
    );
    expect(latest['chatMessages']['trip'].single['text'], '刚修改的路线');
  });
}
