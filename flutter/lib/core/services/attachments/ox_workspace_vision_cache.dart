import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:sqlite3/sqlite3.dart';

import 'ox_workspace_vision_package.dart';

typedef OxVisionStamp = ({int modified, int changed});
typedef OxVisionMatch = ({
  String digest,
  double similarity,
  OxVisionStamp stamp,
});

OxVisionStamp visionStamp(FileStat stat) => (
  modified: stat.modified.microsecondsSinceEpoch,
  changed: stat.changed.microsecondsSinceEpoch,
);

final class OxWorkspaceVisionCache {
  const OxWorkspaceVisionCache(this.path);

  final String path;
  static const _revision = '${OxWorkspaceVisionPackage.revision}/pixels-1';

  Future<Map<String, OxVisionStamp>> reconcile(Set<String> keep) => Isolate.run(
    () => _database((db) {
      final versions = <String, OxVisionStamp>{};
      db.execute('BEGIN IMMEDIATE');
      try {
        db.execute('DELETE FROM image_vectors WHERE revision != ?', [
          _revision,
        ]);
        final rows = db.select(
          'SELECT digest, modified, changed FROM image_vectors',
        );
        for (final row in rows) {
          final digest = row['digest'] as String;
          if (keep.contains(digest)) {
            versions[digest] = _stamp(row);
          } else {
            db.execute('DELETE FROM image_vectors WHERE digest = ?', [digest]);
          }
        }
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
      return versions;
    }),
  );

  Future<void> save(String digest, OxVisionStamp stamp, Float32List vector) =>
      Isolate.run(
        () => _database(
          (db) => db.execute(
            '''
        INSERT OR REPLACE INTO image_vectors(digest, revision, modified, changed, vector)
        VALUES(?, ?, ?, ?, ?)
        ''',
            [
              digest,
              _revision,
              stamp.modified,
              stamp.changed,
              vector.buffer.asUint8List(
                vector.offsetInBytes,
                vector.lengthInBytes,
              ),
            ],
          ),
        ),
      );

  Future<List<OxVisionMatch>> search(
    Set<String> eligible,
    Float32List query, {
    required bool image,
  }) => Isolate.run(
    () => _database((db) {
      final matches = <OxVisionMatch>[];
      final digests = eligible.toList(growable: false);
      final length = query.length;
      for (var start = 0; start < digests.length; start += 400) {
        final keys = digests.skip(start).take(400).toList();
        final placeholders = List.filled(keys.length, '?').join(',');
        final rows = db.select(
          'SELECT digest, modified, changed, vector FROM image_vectors '
          'WHERE revision = ? AND digest IN ($placeholders)',
          [_revision, ...keys],
        );
        for (final row in rows) {
          final data = row['vector'] as Uint8List;
          if (data.lengthInBytes != length * 4) continue;
          final bytes = ByteData.sublistView(data);
          var similarity = 0.0;
          for (var index = 0; index < length; ++index) {
            similarity +=
                query[index] * bytes.getFloat32(index * 4, Endian.host);
          }
          if (similarity.isFinite && similarity >= (image ? 0.75 : 0.09)) {
            matches.add((
              digest: row['digest'] as String,
              similarity: similarity,
              stamp: _stamp(row),
            ));
          }
        }
      }
      matches.sort((a, b) {
        final bySimilarity = b.similarity.compareTo(a.similarity);
        return bySimilarity == 0 ? a.digest.compareTo(b.digest) : bySimilarity;
      });
      return matches.take(48).toList(growable: false);
    }),
  );

  Future<void> clear() => Isolate.run(() {
    if (File(path).existsSync()) {
      _database((db) => db.execute('DELETE FROM image_vectors'));
    }
  });

  Future<void> forget(String digest) => Isolate.run(() {
    if (File(path).existsSync()) {
      _database(
        (db) =>
            db.execute('DELETE FROM image_vectors WHERE digest = ?', [digest]),
      );
    }
  });

  static OxVisionStamp _stamp(Row row) =>
      (modified: row['modified'] as int, changed: row['changed'] as int);

  T _database<T>(T Function(Database) use) {
    final db = sqlite3.open(path);
    try {
      db.execute('PRAGMA busy_timeout = 2000');
      db.execute('PRAGMA secure_delete = ON');
      db.execute('''
        CREATE TABLE IF NOT EXISTS image_vectors (
          digest TEXT PRIMARY KEY, revision TEXT NOT NULL,
          modified INTEGER NOT NULL, changed INTEGER NOT NULL, vector BLOB NOT NULL
        )
        ''');
      return use(db);
    } finally {
      db.close();
    }
  }
}
