import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

typedef OxBackupReceipt = ({
  String name,
  String scope,
  int bytes,
  DateTime savedAt,
  String? destination,
});

/// 本机成功导出的文件记录。桌面保存位置随记录留在本机。
class OxBackupHistory {
  OxBackupHistory(String statePath)
    : _file = File('$statePath.backups.sqlite3');

  final File _file;
  static const limit = 5;
  static const _schema = 'CREATE TABLE IF NOT EXISTS exports ('
      'id INTEGER PRIMARY KEY, name TEXT NOT NULL, scope TEXT NOT NULL, '
      'bytes INTEGER NOT NULL, saved_at INTEGER NOT NULL, destination TEXT)';

  static bool isDamaged(Object error) => error is SqliteException &&
      const {SqlError.SQLITE_CORRUPT, SqlError.SQLITE_NOTADB}.contains(error.resultCode);

  bool _hasDestination(Database db) => db.select('PRAGMA table_info(exports)')
      .any((row) => row['name'] == 'destination');

  List<OxBackupReceipt> recent() {
    if (!_file.existsSync()) return const [];
    final db = sqlite3.open(_file.path, mode: OpenMode.readOnly);
    try {
      final destination = _hasDestination(db) ? 'destination' : 'NULL AS destination';
      return [
        for (final row in db.select(
          'SELECT name, scope, bytes, saved_at, $destination FROM exports ORDER BY id DESC LIMIT ?',
          [limit],
        ))
          (
            name: row['name'] as String,
            scope: row['scope'] as String,
            destination: row['destination'] as String?,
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
    String? destination,
  }) => _withWriteLock(() {
    final db = sqlite3.open(_file.path);
    try {
      db.execute('PRAGMA busy_timeout = 1500');
      db.execute('BEGIN IMMEDIATE');
      db.execute(_schema);
      if (!_hasDestination(db)) db.execute('ALTER TABLE exports ADD COLUMN destination TEXT');
      db.execute(
        'INSERT INTO exports(name, scope, bytes, saved_at, destination) VALUES (?, ?, ?, ?, ?)',
        [name, scope, bytes, DateTime.now().millisecondsSinceEpoch, destination],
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
  });

  void clear() {
    if (!_file.existsSync()) return;
    _withWriteLock(() {
      if (!_file.existsSync()) return;
      final db = sqlite3.open(_file.path);
      try {
        db.execute('DELETE FROM exports');
      } finally {
        db.close();
      }
    });
  }

  /// 将故障库与辅助文件整体归档，然后启用空的导出记录库。
  bool rebuildDamagedIndex() => _withWriteLock(() {
    try {
      recent();
      return false;
    } on SqliteException catch (error) {
      if (!isDamaged(error)) rethrow;
    }

    final sources = <File>[];
    for (final suffix in const ['-wal', '-shm', '-journal', '']) {
      final path = '${_file.path}$suffix';
      final type = FileSystemEntity.typeSync(path, followLinks: false);
      if (type == FileSystemEntityType.file) {
        sources.add(File(path));
      } else if (type != FileSystemEntityType.notFound || suffix.isEmpty) {
        throw FileSystemException('无法保存故障记录库副本。', path);
      }
    }
    final archive = _file.parent.createTempSync(
      '${_file.uri.pathSegments.last}.recovery-',
    );
    final replacement = File('${archive.path}${Platform.pathSeparator}new.sqlite3');
    final moved = <(File, File)>[];
    try {
      final db = sqlite3.open(replacement.path);
      try {
        db.execute(_schema);
      } finally {
        db.close();
      }
      for (final source in sources) {
        final copy = source.renameSync(
          '${archive.path}${Platform.pathSeparator}${source.uri.pathSegments.last}',
        );
        moved.add((source, copy));
      }
      replacement.renameSync(_file.path);
      return true;
    } catch (_) {
      for (final (source, copy) in moved.reversed) {
        try {
          if (FileSystemEntity.typeSync(source.path, followLinks: false) ==
              FileSystemEntityType.notFound) {
            copy.renameSync(source.path);
          }
        } on FileSystemException {
          // 无法原位恢复的文件保留在归档目录。
        }
      }
      try {
        if (replacement.existsSync()) replacement.deleteSync();
        archive.deleteSync();
      } on FileSystemException {
        // 删除空目录失败时保留可用的故障副本。
      }
      rethrow;
    }
  });

  T _withWriteLock<T>(T Function() write) {
    final lock = File('${_file.path}.lock').openSync(mode: FileMode.append);
    try {
      lock.lockSync(FileLock.exclusive);
      return write();
    } finally {
      lock.closeSync();
    }
  }
}
