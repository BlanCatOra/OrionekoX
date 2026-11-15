import 'package:sqlite3/sqlite3.dart';

class OxMemoryFtsHit {
  const OxMemoryFtsHit({
    required this.id,
    required this.layer,
    required this.snippet,
    required this.sourceSession,
    required this.rank,
  });

  final String id;
  final String layer;
  final String snippet;
  final String sourceSession;
  final double rank;
}

/// 基于 SQLite FTS5 的可重建记忆索引引擎。
/// Markdown 文件为事实来源，本索引可随时清空并从源文本重建。
class OxMemoryFtsService {
  OxMemoryFtsService({String? dbPath})
      : _db = dbPath == null ? sqlite3.openInMemory() : sqlite3.open(dbPath) {
    _ensureSchema();
  }

  final Database _db;

  void _ensureSchema() {
    _db.execute('''
      CREATE VIRTUAL TABLE IF NOT EXISTS memory_fts USING fts5(
        id UNINDEXED,
        layer UNINDEXED,
        content,
        source_session UNINDEXED
      );
    ''');
  }

  /// 从 Markdown 事实源文本全量重建 FTS5 索引。
  int rebuildFromMarkdown(String markdownSource) {
    _db.execute('DELETE FROM memory_fts;');
    final lines = markdownSource.split('\n');
    String currentId = 'md_0';
    String currentSource = 'memory.md';
    int inserted = 0;

    final stmt = _db.prepare(
      'INSERT INTO memory_fts (id, layer, content, source_session) VALUES (?, ?, ?, ?);',
    );
    try {
      for (final raw in lines) {
        final line = raw.trim();
        if (line.startsWith('## ')) {
          currentId = line.substring(3).split(' ').first.trim();
          continue;
        }
        if (line.startsWith('- Source:')) {
          currentSource = line.substring(9).trim();
          continue;
        }
        if (line.startsWith('- L')) {
          final colonIdx = line.indexOf(':');
          if (colonIdx > 2) {
            final layer = line.substring(2, colonIdx).trim();
            final content = line.substring(colonIdx + 1).trim();
            if (content.isNotEmpty) {
              stmt.execute(<Object?>[currentId, layer, content, currentSource]);
              inserted += 1;
            }
          }
        }
      }
    } finally {
      stmt.close();
    }
    return inserted;
  }

  /// 增量更新或插入单条记忆索引。
  void upsertRecord({
    required String id,
    required String layer,
    required String content,
    required String sourceSession,
  }) {
    _db.execute('DELETE FROM memory_fts WHERE id = ? AND layer = ?;', <Object?>[
      id,
      layer,
    ]);
    _db.execute(
      'INSERT INTO memory_fts (id, layer, content, source_session) VALUES (?, ?, ?, ?);',
      <Object?>[id, layer, content, sourceSession],
    );
  }

  /// 执行 FTS5 全文检索并返回高亮片段。
  List<OxMemoryFtsHit> query(String keyword, {int limit = 20}) {
    final sanitized =
        keyword.trim().replaceAll('"', ' ').replaceAll("'", ' ').trim();
    if (sanitized.isEmpty) return const <OxMemoryFtsHit>[];

    final rows = _db.select(
      '''
      SELECT
        id,
        layer,
        snippet(memory_fts, 2, '[', ']', '…', 12) AS snippet,
        source_session,
        bm25(memory_fts) AS rank
      FROM memory_fts
      WHERE memory_fts MATCH ?
      ORDER BY rank
      LIMIT ?;
      ''',
      <Object?>['"$sanitized"', limit],
    );

    return rows
        .map(
          (r) => OxMemoryFtsHit(
            id: (r['id'] as String?) ?? '',
            layer: (r['layer'] as String?) ?? 'L1',
            snippet: (r['snippet'] as String?) ?? '',
            sourceSession: (r['source_session'] as String?) ?? '',
            rank: ((r['rank'] as num?) ?? 0.0).toDouble(),
          ),
        )
        .toList();
  }

  void dispose() {
    _db.close();
  }
}
