import 'package:sqlite3/sqlite3.dart';

import 'chat_features/ox_search_text.dart';
import 'memory/ox_memory_markdown_codec.dart';
import 'memory/ox_memory_record.dart';

class OxMemoryFtsHit {
  const OxMemoryFtsHit({
    required this.id,
    required this.layer,
    required this.snippet,
    required this.sourceSession,
    required this.rank,
    this.similarity,
    this.isLiteral = false,
    this.recallPaused = false,
  });

  final String id;
  final String layer;
  final String snippet;
  final String sourceSession;
  final double rank;
  final double? similarity;
  final bool isLiteral;
  final bool recallPaused;

  String get matchKind {
    if (isLiteral) return 'substring';
    return similarity == null ? 'full_text' : 'semantic';
  }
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
  static final _han = RegExp(
    r'[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\u{20000}-\u{323af}]+',
    unicode: true,
  );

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
    bool recallPaused = false,
    bool sourceDeleted = false,
  }) {
    final table = _tableName(agentId);
    _transaction(() {
      _ensureTable(table);
      _deleteRecord(table, id, layer);
      _db.execute(_insertSql(table), [
        id,
        layer,
        content,
        sourceSession,
        _indexedTerms(content),
        recallPaused ? 1 : 0,
        sourceDeleted ? 1 : 0,
      ]);
    });
  }

  void removeRecord(String agentId, String id, String layer) {
    final table = _tableName(agentId);
    if (_tableExists(table)) _deleteRecord(table, id, layer);
  }

  void removeRecords(
    String agentId,
    Iterable<({String id, String layer})> records,
  ) {
    final table = _tableName(agentId);
    if (!_tableExists(table)) return;
    _transaction(() {
      for (final record in records) {
        _deleteRecord(table, record.id, record.layer);
      }
    });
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
  /// [includePaused] 为 false 时只检索可召回的记录。
  List<OxMemoryFtsHit> query(
    String keyword, {
    String agentId = '',
    int limit = 20,
    bool includePaused = true,
    bool Function(String id, String layer)? includeRecord,
  }) {
    final sanitized = keyword
        .trim()
        .replaceAll('"', ' ')
        .replaceAll("'", ' ')
        .trim();
    if (sanitized.isEmpty || limit == 0) return const <OxMemoryFtsHit>[];

    final table = _tableName(agentId);
    if (!_tableExists(table)) return const <OxMemoryFtsHit>[];
    final hanRuns = _han
        .allMatches(sanitized)
        .map((match) => match[0]!)
        .toList();
    final useTerms = hanRuns.isNotEmpty;
    if (!_currentColumns(_columns(table))) {
      _transaction(() => _ensureTable(table));
    }
    final column = useTerms ? 'han_terms' : 'content';
    final phrase = useTerms ? _splitHan(sanitized) : sanitized;
    final excerpt = useTerms
        ? 'content'
        : "snippet($table, 2, '[', ']', '…', 12) AS snippet";
    final literal = hanRuns.length == 1 && hanRuns.single == sanitized
        ? sanitized
        : null;

    final statement = _db.prepare(
      '''
      SELECT
        id,
        layer,
        $excerpt,
        source_session,
        recall_paused,
        bm25($table) AS rank
      FROM $table
      WHERE $table MATCH ?
      ${includePaused ? '' : 'AND recall_paused = 0 AND source_deleted = 0'}
      ${literal == null ? '' : 'AND instr(content, ?) > 0'}
      ORDER BY rank, id, layer
      LIMIT ?;
      ''',
    );
    try {
      // 所属层级和来源等资格在占用召回名额前确认。
      final rows = statement.selectCursor([
        '$column:"$phrase"',
        ?literal,
        includeRecord == null ? limit : -1,
      ]);
      final hits = <OxMemoryFtsHit>[];
      while (rows.moveNext()) {
        final row = rows.current;
        final id = row['id'] as String;
        final layer = row['layer'] as String;
        if (includeRecord?.call(id, layer) == false) continue;
        hits.add(
          OxMemoryFtsHit(
            id: id,
            layer: layer,
            snippet: useTerms
                ? _hanSnippet(row['content'] as String, [sanitized, ...hanRuns])
                : _rankedSnippet(row['snippet'] as String, sanitized),
            sourceSession: row['source_session'] as String,
            rank: (row['rank'] as num).toDouble(),
            recallPaused: row['recall_paused'] == 1,
          ),
        );
        if (hits.length == limit) break;
      }
      return hits;
    } finally {
      statement.close();
    }
  }

  static String _splitHan(String content) => content.replaceAllMapped(
    _han,
    (match) => ' ${match[0]!.runes.map(String.fromCharCode).join(' ')} ',
  );

  static String _indexedTerms(String content) =>
      _han.hasMatch(content) ? _splitHan(content) : '';

  static String _rankedSnippet(String snippet, String query) {
    if (snippet.length <= 320) return snippet;
    final match = OxSearchText.literal(query).firstMatch(snippet);
    if (match != null) return OxSearchText.snippet(snippet, match);
    // FTS 可以按去重音后的词项命中。用 SQLite 标出的词定位原文。
    final marker = snippet.indexOf('[');
    final start = marker < 0 ? 0 : marker;
    final closing = snippet.indexOf(']', start);
    return _excerpt(snippet, start, closing < 0 ? start : closing + 1);
  }

  static String _excerpt(String text, int start, int end) {
    final part = OxSearchText.window(text, start, end, before: 40, after: 56);
    return '${part.start > 0 ? '…' : ''}${text.substring(part.start, part.end)}${part.end < text.length ? '…' : ''}';
  }

  static String _hanSnippet(String content, List<String> phrases) {
    for (final phrase in phrases) {
      final position = content.indexOf(phrase);
      if (position >= 0) return _excerpt(content, position, position + phrase.length);
    }
    return OxSearchText.snippet(content);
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
    if (!_tableExists(table)) {
      _createTable(table);
      return;
    }
    final columns = _columns(table);
    if (_currentColumns(columns)) return;

    final recall = columns.contains('recall_paused')
        ? 'recall_paused'
        : '0 AS recall_paused';
    final source = columns.contains('source_deleted')
        ? 'source_deleted'
        : '0 AS source_deleted';
    final previous = _db.select(
      'SELECT id, layer, content, source_session, $recall, $source FROM $table;',
    );
    _db.execute('DROP TABLE $table;');
    _createTable(table);
    final insert = _db.prepare(_insertSql(table));
    try {
      for (final row in previous) {
        final content = row['content'] as String;
        insert.execute([
          row['id'],
          row['layer'],
          content,
          row['source_session'],
          _indexedTerms(content),
          row['recall_paused'],
          row['source_deleted'],
        ]);
      }
    } finally {
      insert.close();
    }
  }

  Set<String> _columns(String table) => {
    for (final row in _db.select('PRAGMA table_info($table);'))
      row['name'] as String,
  };

  bool _currentColumns(Set<String> columns) =>
      columns.containsAll(const ['han_terms', 'recall_paused', 'source_deleted']);

  void _createTable(String table) {
    _db.execute('''
      CREATE VIRTUAL TABLE $table USING fts5(
        id UNINDEXED,
        layer UNINDEXED,
        content,
        source_session UNINDEXED,
        han_terms,
        recall_paused UNINDEXED,
        source_deleted UNINDEXED
      );
    ''');
  }

  bool _tableExists(String table) => _db.select(
    "SELECT 1 FROM sqlite_schema WHERE type = 'table' AND name = ?;",
    [table],
  ).isNotEmpty;

  String _insertSql(String table) =>
      'INSERT INTO $table (id, layer, content, source_session, han_terms, recall_paused, source_deleted) VALUES (?, ?, ?, ?, ?, ?, ?);';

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
          _indexedTerms(record.content),
          record.recallPaused ? 1 : 0,
          record.sourceDeleted ? 1 : 0,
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
