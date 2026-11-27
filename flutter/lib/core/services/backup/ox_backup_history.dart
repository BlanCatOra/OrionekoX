import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

typedef OxBackupReceipt = ({
  String name,
  String scope,
  int bytes,
  DateTime savedAt,
});

/// 本机成功导出的文件记录。存档正文和系统文件位置由文件选择器管理。
class OxBackupHistory {
  OxBackupHistory(String statePath)
    : _file = File('$statePath.backups.sqlite3');

  final File _file;
  static const limit = 5;

  List<OxBackupReceipt> recent() {
    if (!_file.existsSync()) return const [];
    final db = sqlite3.open(_file.path, mode: OpenMode.readOnly);
    try {
      return [
        for (final row in db.select(
          'SELECT name, scope, bytes, saved_at FROM exports ORDER BY id DESC LIMIT ?',
          [limit],
        ))
          (
            name: row['name'] as String,
            scope: row['scope'] as String,
            bytes: row['bytes'] as int,
            savedAt: DateTime.fromMillisecondsSinceEpoch(
              row['saved_at'] as int,
            ),
          ),
      ];
    } finally {
      db.close();
    }
  }

  void record({
    required String name,
    required String scope,
    required int bytes,
  }) {
    final db = sqlite3.open(_file.path);
    try {
      db.execute('PRAGMA busy_timeout = 1500');
      db.execute('BEGIN IMMEDIATE');
      db.execute(
        'CREATE TABLE IF NOT EXISTS exports ('
        'id INTEGER PRIMARY KEY, name TEXT NOT NULL, scope TEXT NOT NULL, '
        'bytes INTEGER NOT NULL, saved_at INTEGER NOT NULL)',
      );
      db.execute(
        'INSERT INTO exports(name, scope, bytes, saved_at) VALUES (?, ?, ?, ?)',
        [name, scope, bytes, DateTime.now().millisecondsSinceEpoch],
      );
      db.execute(
        'DELETE FROM exports WHERE id NOT IN '
        '(SELECT id FROM exports ORDER BY id DESC LIMIT ?)',
        [limit],
      );
      db.execute('COMMIT');
    } finally {
      db.close();
    }
  }

  void clear() {
    if (!_file.existsSync()) return;
    final db = sqlite3.open(_file.path);
    try {
      db.execute('DELETE FROM exports');
    } finally {
      db.close();
    }
  }
}
