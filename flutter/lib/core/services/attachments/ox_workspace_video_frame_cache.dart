part of 'ox_workspace_video_frame_index.dart';

typedef _FrameMatch = ({
  String digest,
  OxVisionStamp stamp,
  int timeMs,
  String snippet,
  double? similarity,
});

final class _FrameCache {
  const _FrameCache(this.path);

  final String path;
  static const _version = 1;
  static const _model = OxWorkspaceVisionIndex.modelRevision;

  Future<bool> exists() => File(path).exists();

  Future<OxWorkspaceVideoFrameProgress> progress(_Source source) async {
    if (!await exists()) return OxWorkspaceVideoFrameIndex.empty;
    return Isolate.run(
      () => _database((db) {
        final row = _scan(db, source.digest);
        return row == null || !_matchesSource(row, source)
            ? OxWorkspaceVideoFrameIndex.empty
            : (
                textMs: row['text_ms'] as int,
                visualMs: row['model'] == _model ? row['visual_ms'] as int : 0,
              );
      }),
    );
  }

  Future<void> save(
    _Source source,
    OxWorkspaceVideoFrameProgress progress,
    List<_IndexedFrame> frames,
  ) => Isolate.run(
    () => _database((db) {
      db.execute('BEGIN IMMEDIATE');
      try {
        final row = _scan(db, source.digest);
        if (row != null && !_matchesSource(row, source)) {
          _delete(db, source.digest);
        } else if (row != null && row['model'] != _model) {
          db.execute('DELETE FROM frame_vectors WHERE digest = ?', [
            source.digest,
          ]);
        }
        for (final frame in frames) {
          if (frame.text case final text?) {
            db.execute(
              'DELETE FROM frame_text WHERE digest = ? AND time_ms = ?',
              [source.digest, frame.timeMs],
            );
            if (text.isNotEmpty) {
              db.execute('INSERT INTO frame_text VALUES(?, ?, ?)', [
                source.digest,
                frame.timeMs,
                text,
              ]);
            }
          }
          if (frame.vector case final vector?) {
            db.execute('INSERT OR REPLACE INTO frame_vectors VALUES(?, ?, ?)', [
              source.digest,
              frame.timeMs,
              vector.buffer.asUint8List(
                vector.offsetInBytes,
                vector.lengthInBytes,
              ),
            ]);
          }
        }
        db.execute(
          'INSERT OR REPLACE INTO frame_scans VALUES(?, ?, ?, ?, ?, ?, ?)',
          [
            source.digest,
            _version,
            source.stamp.modified,
            source.stamp.changed,
            progress.textMs,
            progress.visualMs,
            _model,
          ],
        );
        db.execute('COMMIT');
      } catch (_) {
        db.execute('ROLLBACK');
        rethrow;
      }
    }),
  );

  Future<List<_FrameMatch>> text(List<String> keys, String query) =>
      Isolate.run(
        () => _database((db) {
          final text = OxSearchText.literal(query);
          final short = query.runes.length < 3;
          final term = short ? query : '"${query.replaceAll('"', '""')}"';
          final predicate = short
              ? 'instr(lower(frame_text.content), lower(?)) > 0'
              : 'frame_text MATCH ?';
          final found = <_FrameMatch>[];
          final latest = <String, ({int timeMs, String text})>{};
          for (final batch in _batches(keys)) {
            for (final row in db.select(
              '''
        SELECT frame_text.digest, frame_text.time_ms, frame_text.content,
               frame_scans.modified, frame_scans.changed
        FROM frame_text JOIN frame_scans ON frame_scans.digest=frame_text.digest
        WHERE frame_scans.format=? AND frame_text.digest IN (${_slots(batch)}) AND $predicate
        ORDER BY frame_text.digest, frame_text.time_ms LIMIT ?
        ''',
              [_version, ...batch, term, 120 - found.length],
            )) {
              final value = row['content'] as String;
              final match = text.firstMatch(value);
              if (match == null) continue;
              final hit = _entry(
                row,
                snippet: OxSearchText.snippet(value, match),
              );
              final prior = latest[hit.digest];
              latest[hit.digest] = (timeMs: hit.timeMs, text: value);
              if (prior != null &&
                  prior.text == value &&
                  hit.timeMs - prior.timeMs <= 6000) {
                continue;
              }
              found.add(hit);
            }
            if (found.length >= 120) break;
          }
          return found;
        }),
      );

  Future<bool> hasVisual(List<String> keys) => Isolate.run(
    () => _database((db) {
      for (final batch in _batches(keys)) {
        if (db.select(
          'SELECT 1 FROM frame_scans WHERE format=? AND model=? '
          'AND visual_ms > 0 AND digest IN (${_slots(batch)}) LIMIT 1',
          [_version, _model, ...batch],
        ).isNotEmpty)
          return true;
      }
      return false;
    }),
  );

  Future<List<_FrameMatch>> visual(
    List<String> keys,
    Float32List query, {
    required bool image,
  }) => Isolate.run(
    () => _database((db) {
      final matches = <_FrameMatch>[];
      final needle = ByteData.sublistView(query);
      for (final batch in _batches(keys)) {
        ({_FrameMatch earliest, ByteData pixels, int lastTimeMs})? scene;
        for (final row in db.select(
          '''
        SELECT frame_vectors.digest, frame_vectors.time_ms, frame_vectors.vector,
               frame_scans.modified, frame_scans.changed
        FROM frame_vectors JOIN frame_scans ON frame_scans.digest=frame_vectors.digest
        WHERE frame_scans.format=? AND frame_scans.model=? AND frame_vectors.digest IN (${_slots(batch)})
        ORDER BY frame_vectors.digest, frame_vectors.time_ms
        ''',
          [_version, _model, ...batch],
        )) {
          final stored = row['vector'] as Uint8List;
          if (stored.lengthInBytes != query.length * 4) continue;
          final bytes = ByteData.sublistView(stored);
          final match = _cosine(needle, bytes);
          if (!match.isFinite || match < (image ? 0.75 : 0.09)) {
            if (scene != null) matches.add(scene.earliest);
            scene = null;
            continue;
          }
          final current = _entry(row, similarity: match);
          final prior = scene;
          if (prior != null &&
              prior.earliest.digest == current.digest &&
              current.timeMs - prior.lastTimeMs <= 6000 &&
              _cosine(prior.pixels, bytes) >= 0.985) {
            final head = prior.earliest;
            scene = (
              earliest: (
                digest: head.digest,
                stamp: head.stamp,
                timeMs: head.timeMs,
                snippet: head.snippet,
                similarity: math.max(head.similarity!, match),
              ),
              pixels: prior.pixels,
              lastTimeMs: current.timeMs,
            );
          } else {
            if (prior != null) matches.add(prior.earliest);
            scene = (
              earliest: current,
              pixels: bytes,
              lastTimeMs: current.timeMs,
            );
          }
        }
        if (scene != null) matches.add(scene.earliest);
      }
      matches.sort((a, b) => b.similarity!.compareTo(a.similarity!));
      final accepted = <_FrameMatch>[];
      final positions = <String, List<int>>{};
      for (final hit in matches) {
        final nearby = positions[hit.digest] ??= [];
        if (nearby.length >= 3 ||
            nearby.any((time) => (time - hit.timeMs).abs() < 2000))
          continue;
        nearby.add(hit.timeMs);
        accepted.add(hit);
        if (accepted.length == 24) break;
      }
      return accepted;
    }),
  );

  static double _cosine(ByteData first, ByteData second) {
    var score = 0.0;
    for (var offset = 0; offset < first.lengthInBytes; offset += 4) {
      score +=
          first.getFloat32(offset, Endian.host) *
          second.getFloat32(offset, Endian.host);
    }
    return score;
  }

  Future<void> forget(String digest) async {
    if (!await exists()) return;
    await Isolate.run(
      () => _database((db) {
        db.execute('BEGIN IMMEDIATE');
        try {
          _delete(db, digest);
          db.execute('COMMIT');
        } catch (_) {
          db.execute('ROLLBACK');
          rethrow;
        }
      }),
    );
  }

  Future<void> clearVisual() async {
    if (!await exists()) return;
    await Isolate.run(
      () => _database((db) {
        db.execute('BEGIN IMMEDIATE');
        try {
          db.execute('DELETE FROM frame_vectors');
          db.execute('UPDATE frame_scans SET visual_ms = 0');
          db.execute('COMMIT');
        } catch (_) {
          db.execute('ROLLBACK');
          rethrow;
        }
      }),
    );
  }

  static Row? _scan(Database db, String digest) => db.select(
    'SELECT * FROM frame_scans WHERE digest = ?',
    [digest],
  ).firstOrNull;

  static OxVisionStamp _stamp(Row row) =>
      (modified: row['modified'] as int, changed: row['changed'] as int);

  static bool _matchesSource(Row row, _Source source) =>
      row['format'] == _version && _stamp(row) == source.stamp;

  static _FrameMatch _entry(
    Row row, {
    String snippet = '',
    double? similarity,
  }) => (
    digest: row['digest'] as String,
    stamp: _stamp(row),
    timeMs: row['time_ms'] as int,
    snippet: snippet,
    similarity: similarity,
  );

  static Iterable<List<String>> _batches(List<String> keys) sync* {
    for (var start = 0; start < keys.length; start += 400) {
      yield keys.sublist(start, math.min(start + 400, keys.length));
    }
  }

  static String _slots(List<String> keys) =>
      List.filled(keys.length, '?').join(',');

  static void _delete(Database db, String digest) {
    db.execute('DELETE FROM frame_text WHERE digest = ?', [digest]);
    db.execute('DELETE FROM frame_vectors WHERE digest = ?', [digest]);
    db.execute('DELETE FROM frame_scans WHERE digest = ?', [digest]);
  }

  T _database<T>(T Function(Database) use) {
    final db = sqlite3.open(path);
    try {
      db.execute('PRAGMA busy_timeout = 2000');
      db.execute('PRAGMA secure_delete = ON');
      db.execute('''
        CREATE TABLE IF NOT EXISTS frame_scans (
          digest TEXT PRIMARY KEY, format INTEGER NOT NULL, modified INTEGER NOT NULL,
          changed INTEGER NOT NULL, text_ms INTEGER NOT NULL, visual_ms INTEGER NOT NULL,
          model TEXT NOT NULL
        );
        CREATE VIRTUAL TABLE IF NOT EXISTS frame_text USING fts5 (
          digest UNINDEXED, time_ms UNINDEXED, content, tokenize='trigram'
        );
        CREATE TABLE IF NOT EXISTS frame_vectors (
          digest TEXT NOT NULL, time_ms INTEGER NOT NULL, vector BLOB NOT NULL,
          PRIMARY KEY (digest, time_ms)
        );
      ''');
      return use(db);
    } finally {
      db.close();
    }
  }
}
