import 'package:sqlite3/sqlite3.dart';

import 'memory/ox_memory_markdown_codec.dart';
import 'memory/ox_memory_record.dart';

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

/// 可从记忆原文重建的 SQLite FTS5 索引。
///
/// 每个 Agent 使用独立的 FTS 表，命中范围、限额及 BM25 语料统计均按 Agent 隔离。
class OxMemoryFtsService {
  OxMemoryFtsService({String? dbPath})
    : _db = dbPath == null ? sqlite3.openInMemory() : sqlite3.open(dbPath);

  static const _defaultTable = 'memory_fts';
  static const _agentTablePrefix = 'memory_fts_agent_';
  static final _agentTablePattern = RegExp(r'^memory_fts_agent_[0-9a-f]+$');

  final Database _db;

  /// 从 Markdown 原文重建指定 Agent 的全文索引。
  int rebuildFromMarkdown(String markdownSource, {String agentId = ''}) {
    final records = OxMemoryMarkdownCodec.decode(
      agentId,
      markdownSource,
      fallbackId: 'md_0',
      fallbackSource: 'memory.md',
    );
    replaceAgentRecords(agentId, records);
    return records.length;
  }

  /// 增量更新或插入单条记忆索引。
  void upsertRecord({
    String agentId = '',
    required String id,
    required String layer,
    required String content,
    required String sourceSession,
  }) {
    final table = _tableName(agentId);
    _transaction(() {
      _ensureTable(table);
      _deleteRecord(table, id, layer);
      _db.execute(_insertSql(table), [id, layer, content, sourceSession]);
    });
  }

  void removeRecord(String agentId, String id, String layer) {
    final table = _tableName(agentId);
    if (_tableExists(table)) _deleteRecord(table, id, layer);
  }

  void replaceAgentRecords(String agentId, List<OxMemoryRecord> records) {
    _transaction(() => _replaceTable(_tableName(agentId), records));
  }

  /// 在一次事务中同步恢复快照及被移除 Agent 的索引。
  void replaceAll(Map<String, List<OxMemoryRecord>> recordsByAgent) {
    final recordsByTable = recordsByAgent.map(
      (agentId, records) => MapEntry(_tableName(agentId), records),
    );
    _transaction(() {
      for (final row in _db.select(
        "SELECT name FROM sqlite_schema WHERE type = 'table';",
      )) {
        final table = row['name'] as String;
        if ((table == _defaultTable || _agentTablePattern.hasMatch(table)) &&
            !recordsByTable.containsKey(table)) {
          _db.execute('DELETE FROM $table;');
        }
      }
      for (final entry in recordsByTable.entries) {
        _replaceTable(entry.key, entry.value);
      }
    });
  }

  /// 执行 FTS5 全文检索并返回高亮片段。
  List<OxMemoryFtsHit> query(
    String keyword, {
    String agentId = '',
    int limit = 20,
  }) {
    final sanitized = keyword
        .trim()
        .replaceAll('"', ' ')
        .replaceAll("'", ' ')
        .trim();
    if (sanitized.isEmpty || limit == 0) return const <OxMemoryFtsHit>[];

    final table = _tableName(agentId);
    if (!_tableExists(table)) return const <OxMemoryFtsHit>[];

    final rows = _db.select(
      '''
      SELECT
        id,
        layer,
        snippet($table, 2, '[', ']', '…', 12) AS snippet,
        source_session,
        bm25($table) AS rank
      FROM $table
      WHERE $table MATCH ?
      ORDER BY rank, id, layer
      LIMIT ?;
      ''',
      ['"$sanitized"', limit],
    );
    return [
      for (final row in rows)
        OxMemoryFtsHit(
          id: row['id'] as String,
          layer: row['layer'] as String,
          snippet: row['snippet'] as String,
          sourceSession: row['source_session'] as String,
          rank: (row['rank'] as num).toDouble(),
        ),
    ];
  }

  static String _tableName(String agentId) {
    if (agentId.isEmpty) return _defaultTable;
    // UTF-16 代码单元逐位编码，表名只含固定前缀和十六进制字符。
    final name = StringBuffer(_agentTablePrefix);
    for (final unit in agentId.codeUnits) {
      name.write(unit.toRadixString(16).padLeft(4, '0'));
    }
    return name.toString();
  }

  void _ensureTable(String table) {
    _db.execute('''
      CREATE VIRTUAL TABLE IF NOT EXISTS $table USING fts5(
        id UNINDEXED,
        layer UNINDEXED,
        content,
        source_session UNINDEXED
      );
    ''');
  }

  bool _tableExists(String table) => _db.select(
    "SELECT 1 FROM sqlite_schema WHERE type = 'table' AND name = ?;",
    [table],
  ).isNotEmpty;

  String _insertSql(String table) =>
      'INSERT INTO $table (id, layer, content, source_session) VALUES (?, ?, ?, ?);';

  void _deleteRecord(String table, String id, String layer) {
    _db.execute('DELETE FROM $table WHERE id = ? AND layer = ?;', [id, layer]);
  }

  void _replaceTable(String table, List<OxMemoryRecord> records) {
    if (records.isEmpty) {
      if (_tableExists(table)) _db.execute('DELETE FROM $table;');
      return;
    }
    _ensureTable(table);
    _db.execute('DELETE FROM $table;');
    final statement = _db.prepare(_insertSql(table));
    try {
      for (final record in records) {
        statement.execute([
          record.id,
          record.layer.key,
          record.content,
          record.sourceSession,
        ]);
      }
    } finally {
      statement.close();
    }
  }

  void _transaction(void Function() operation) {
    _db.execute('BEGIN IMMEDIATE;');
    try {
      operation();
      _db.execute('COMMIT;');
    } catch (_) {
      if (!_db.autocommit) _db.execute('ROLLBACK;');
      rethrow;
    }
  }

  void dispose() {
    _db.close();
  }
}
