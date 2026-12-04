import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

/// 单个已归档会话的元数据。
class OxArchivedSession {
  const OxArchivedSession({
    required this.sessionId,
    required this.agentId,
    required this.kind,
    required this.archivedAt,
    required this.archivedThroughSeq,
    required this.messageCount,
    required this.meta,
    this.summary = '',
    this.summaryStatus = '',
    this.summaryAt = '',
  });

  final String sessionId;
  final String agentId;
  final String kind;
  final String archivedAt;
  final int archivedThroughSeq;
  final int messageCount;
  final Map<String, dynamic> meta;
  final String summary;
  final String summaryStatus;
  final String summaryAt;
}

/// 长会话 L0 原文的冷库。
///
/// 主 state JSON 只保留活跃会话；归档瞬间把整段原文按 `seq` 升序写进本地库，
/// `seq` 取归档时消息在会话列表中的下标，恢复时按同一顺序还原。
/// 表结构刻意保持最小：会话元数据一张，原文一张，均为可重建的派生数据。
class OxArchiveStore {
  OxArchiveStore({String? dbPath})
    : _db = dbPath == null ? sqlite3.openInMemory() : sqlite3.open(dbPath) {
    if (dbPath != null) _db.execute('PRAGMA journal_mode = WAL;');
    _migrate();
  }

  static const sessionTable = 'ox_archived_session';
  static const messageTable = 'ox_archived_message';
  static const searchTable = 'ox_archived_message_fts';
  static const candidateTable = 'ox_memory_candidate';

  final Database _db;

  /// 全文索引是否可用。不可用时检索退回 `LIKE`，不因索引缺失而丢功能。
  bool get searchIndexed => _searchIndexed;
  bool _searchIndexed = false;

  void _migrate() {
    _db.execute('''
CREATE TABLE IF NOT EXISTS $sessionTable (
  sessionId TEXT PRIMARY KEY,
  agentId TEXT NOT NULL DEFAULT '',
  kind TEXT NOT NULL DEFAULT 'standard',
  archivedAt TEXT NOT NULL,
  archivedThroughSeq INTEGER NOT NULL DEFAULT 0,
  messageCount INTEGER NOT NULL DEFAULT 0,
  metaJson TEXT NOT NULL DEFAULT '{}'
)''');
    _db.execute('''
CREATE TABLE IF NOT EXISTS $messageTable (
  sessionId TEXT NOT NULL,
  seq INTEGER NOT NULL,
  payloadJson TEXT NOT NULL,
  PRIMARY KEY (sessionId, seq)
) WITHOUT ROWID''');
    _db.execute(
      'CREATE INDEX IF NOT EXISTS ox_archived_message_page '
      'ON $messageTable (sessionId, seq DESC);',
    );
    _db.execute('''
CREATE TABLE IF NOT EXISTS $candidateTable (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  sessionId TEXT NOT NULL,
  text TEXT NOT NULL,
  createdAt TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending'
)''');
    try {
      _db.execute(
        'CREATE VIRTUAL TABLE IF NOT EXISTS $searchTable USING fts5('
        'sessionId UNINDEXED, seq UNINDEXED, body, tokenize = "trigram")',
      );
      _searchIndexed = true;
    } catch (_) {
      // 编译期没有 FTS5 或没有 trigram 分词时，检索走 LIKE。
      _searchIndexed = false;
    }
    // 归档摘要落在会话元数据上，老库按列补齐。
    for (final column in const [
      'summaryText TEXT NOT NULL DEFAULT \'\'',
      'summaryStatus TEXT NOT NULL DEFAULT \'\'',
      'summaryAt TEXT NOT NULL DEFAULT \'\'',
    ]) {
      try {
        _db.execute('ALTER TABLE $sessionTable ADD COLUMN $column');
      } catch (_) {
        // 列已存在。
      }
    }
  }

  /// 归档后写入的摘要与状态（`pending` / `ready` / `failed`）。
  void setSummary(
    String sessionId,
    String text, {
    String status = 'ready',
    DateTime? at,
  }) {
    _db.execute(
      'UPDATE $sessionTable SET summaryText = ?, summaryStatus = ?, summaryAt = ? '
      'WHERE sessionId = ?',
      [
        text,
        status,
        (at ?? DateTime.now()).toUtc().toIso8601String(),
        sessionId,
      ],
    );
  }

  /// 冷库侧正文检索，返回 `seq` 与原文，按 `seq` 升序。
  List<({int seq, String body})> search(
    String sessionId,
    String query, {
    int limit = 50,
    bool snippets = true,
  }) {
    final needle = query.trim();
    if (needle.isEmpty || limit <= 0) return const [];
    if (_searchIndexed) {
      try {
        final rows = _db.select(
          'SELECT seq, ${snippets ? 'snippet($searchTable, 2, "", "", "…", 24)' : 'body'} AS body '
          'FROM $searchTable WHERE sessionId = ? AND $searchTable MATCH ? '
          'ORDER BY seq ASC LIMIT ?',
          [sessionId, '"${needle.replaceAll('"', '""')}"', limit],
        );
        return [
          for (final row in rows)
            (seq: (row['seq'] as int?) ?? 0, body: row['body'] as String? ?? ''),
        ];
      } catch (_) {
        // 查询语法问题退回 LIKE，结果仍然正确只是慢一点。
      }
    }
    final rows = _db.select(
      'SELECT seq, payloadJson FROM $messageTable '
      'WHERE sessionId = ? AND payloadJson LIKE ? ORDER BY seq ASC LIMIT ?',
      [sessionId, '%${needle.replaceAll('%', '\\%').replaceAll('_', '\\_')}%', limit],
    );
    return [
      for (final row in rows)
        (
          seq: (row['seq'] as int?) ?? 0,
          body: (row['payloadJson'] as String? ?? '').length > 240
              ? '${(row['payloadJson'] as String).substring(0, 240)}…'
              : (row['payloadJson'] as String? ?? ''),
        ),
    ];
  }

  void _transaction(void Function() body) {
    _db.execute('BEGIN IMMEDIATE');
    try {
      body();
      _db.execute('COMMIT');
    } catch (_) {
      _db.execute('ROLLBACK');
      rethrow;
    }
  }

  /// 整段归档。同一会话重复归档会整体替换，不会残留旧游标之后的行。
  void archiveAll({
    required String sessionId,
    required List<Map<String, dynamic>> rows,
    String agentId = '',
    String kind = 'standard',
    int? archivedThroughSeq,
    Map<String, dynamic> meta = const <String, dynamic>{},
    DateTime? archivedAt,
  }) {
    final encoded = <String>[for (final row in rows) jsonEncode(row)];
    final stamp = (archivedAt ?? DateTime.now()).toUtc().toIso8601String();
    final cursor = archivedThroughSeq ?? (rows.isEmpty ? 0 : rows.length - 1);
    _transaction(() {
      _db.execute('DELETE FROM $messageTable WHERE sessionId = ?', [sessionId]);
      if (_searchIndexed) {
        _db.execute('DELETE FROM $searchTable WHERE sessionId = ?', [sessionId]);
      }
      final insert = _db.prepare(
        'INSERT INTO $messageTable (sessionId, seq, payloadJson) VALUES (?, ?, ?)',
      );
      try {
        for (var i = 0; i < encoded.length; i++) {
          insert.execute([sessionId, i, encoded[i]]);
        }
      } finally {
        insert.close();
      }
      if (_searchIndexed) {
        final index = _db.prepare(
          'INSERT INTO $searchTable (sessionId, seq, body) VALUES (?, ?, ?)',
        );
        try {
          for (var i = 0; i < rows.length; i++) {
            index.execute([sessionId, i, _searchBody(rows[i])]);
          }
        } finally {
          index.close();
        }
      }
      _db.execute(
        'INSERT INTO $sessionTable '
        '(sessionId, agentId, kind, archivedAt, archivedThroughSeq, messageCount, metaJson) '
        'VALUES (?, ?, ?, ?, ?, ?, ?) '
        'ON CONFLICT(sessionId) DO UPDATE SET '
        'agentId = excluded.agentId, kind = excluded.kind, '
        'archivedAt = excluded.archivedAt, '
        'archivedThroughSeq = excluded.archivedThroughSeq, '
        'messageCount = excluded.messageCount, metaJson = excluded.metaJson',
        [
          sessionId,
          agentId,
          kind,
          stamp,
          cursor,
          encoded.length,
          jsonEncode(meta),
        ],
      );
    });
  }

  OxArchivedSession? sessionOf(String sessionId) {
    final rows = _db.select(
      'SELECT sessionId, agentId, kind, archivedAt, archivedThroughSeq, '
      'messageCount, metaJson, summaryText, summaryStatus, summaryAt '
      'FROM $sessionTable WHERE sessionId = ?',
      [sessionId],
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    return OxArchivedSession(
      sessionId: row['sessionId'] as String,
      agentId: row['agentId'] as String? ?? '',
      kind: row['kind'] as String? ?? 'standard',
      archivedAt: row['archivedAt'] as String? ?? '',
      archivedThroughSeq: (row['archivedThroughSeq'] as int?) ?? 0,
      messageCount: (row['messageCount'] as int?) ?? 0,
      meta: _decodeMeta(row['metaJson'] as String?),
      summary: row['summaryText'] as String? ?? '',
      summaryStatus: row['summaryStatus'] as String? ?? '',
      summaryAt: row['summaryAt'] as String? ?? '',
    );
  }

  List<OxArchivedSession> sessions() {
    final rows = _db.select(
      'SELECT sessionId FROM $sessionTable ORDER BY archivedAt DESC',
    );
    final result = <OxArchivedSession>[];
    for (final row in rows) {
      final session = sessionOf(row['sessionId'] as String);
      if (session != null) result.add(session);
    }
    return result;
  }

  bool contains(String sessionId) {
    final rows = _db.select(
      'SELECT 1 FROM $sessionTable WHERE sessionId = ? LIMIT 1',
      [sessionId],
    );
    return rows.isNotEmpty;
  }

  int countOf(String sessionId) {
    final rows = _db.select(
      'SELECT COUNT(*) AS c FROM $messageTable WHERE sessionId = ?',
      [sessionId],
    );
    return (rows.first['c'] as int?) ?? 0;
  }

  /// 全量升序读回，用于“从 L0 恢复”。
  List<Map<String, dynamic>> readAll(String sessionId) {
    final rows = _db.select(
      'SELECT payloadJson FROM $messageTable WHERE sessionId = ? ORDER BY seq ASC',
      [sessionId],
    );
    return [for (final row in rows) _decodePayload(row['payloadJson'])];
  }

  /// 闭区间读取，供归纳与压缩只取未归纳的那一段。
  List<Map<String, dynamic>> readRange({
    required String sessionId,
    required int fromSeq,
    required int toSeq,
  }) {
    final rows = _db.select(
      'SELECT payloadJson FROM $messageTable '
      'WHERE sessionId = ? AND seq BETWEEN ? AND ? ORDER BY seq ASC',
      [sessionId, fromSeq, toSeq],
    );
    return [for (final row in rows) _decodePayload(row['payloadJson'])];
  }

  /// 触顶分页：取 `beforeSeq` 之前最近的一页，返回段内仍按升序排列。
  List<Map<String, dynamic>> page({
    required String sessionId,
    int? beforeSeq,
    int limit = 50,
  }) {
    if (limit <= 0) return const <Map<String, dynamic>>[];
    final args = <Object?>[sessionId];
    var sql =
        'SELECT payloadJson FROM $messageTable WHERE sessionId = ?';
    if (beforeSeq != null) {
      sql += ' AND seq < ?';
      args.add(beforeSeq);
    }
    sql += ' ORDER BY seq DESC LIMIT ?';
    args.add(limit);
    final rows = _db.select(sql, args);
    return [
      for (final row in rows.reversed) _decodePayload(row['payloadJson']),
    ];
  }

  void setKind(String sessionId, String kind) {
    _db.execute('UPDATE $sessionTable SET kind = ? WHERE sessionId = ?', [
      kind,
      sessionId,
    ]);
  }

  /// 记忆候选：同一个会话的同一条提要只留一条，避免每次归纳都刷出新候选。
  int addCandidate(
    String sessionId,
    String text, {
    String status = 'pending',
    DateTime? at,
  }) {
    final body = text.trim();
    if (body.isEmpty) return 0;
    final existing = _db.select(
      'SELECT id FROM $candidateTable WHERE sessionId = ? AND text = ? LIMIT 1',
      [sessionId, body],
    );
    if (existing.isNotEmpty) return (existing.first['id'] as int?) ?? 0;
    _db.execute(
      'INSERT INTO $candidateTable (sessionId, text, createdAt, status) VALUES (?, ?, ?, ?)',
      [sessionId, body, (at ?? DateTime.now()).toUtc().toIso8601String(), status],
    );
    return _db.lastInsertRowId;
  }

  List<({int id, String sessionId, String text, String status})> candidates({
    int limit = 50,
    String? status,
  }) {
    final rows = _db.select(
      'SELECT id, sessionId, text, status FROM $candidateTable '
      '${status == null ? '' : 'WHERE status = ? '}ORDER BY id DESC LIMIT ?',
      [if (status != null) status, limit],
    );
    return [
      for (final row in rows)
        (
          id: (row['id'] as int?) ?? 0,
          sessionId: row['sessionId'] as String? ?? '',
          text: row['text'] as String? ?? '',
          status: row['status'] as String? ?? '',
        ),
    ];
  }

  void resolveCandidate(int id, String status) {
    _db.execute('UPDATE $candidateTable SET status = ? WHERE id = ?', [status, id]);
  }

  /// 会话彻底删除时才丢弃冷库；恢复只是读回，不删库。
  void drop(String sessionId) {
    _transaction(() {
      _db.execute('DELETE FROM $messageTable WHERE sessionId = ?', [sessionId]);
      if (_searchIndexed) {
        _db.execute('DELETE FROM $searchTable WHERE sessionId = ?', [sessionId]);
      }
      _db.execute('DELETE FROM $sessionTable WHERE sessionId = ?', [sessionId]);
      _db.execute('DELETE FROM $candidateTable WHERE sessionId = ?', [sessionId]);
    });
  }

  /// 索引里只放可读正文，避免把 JSON 键名也搜出来。
  String _searchBody(Map<String, dynamic> row) {
    final text = row['text'];
    if (text is String && text.trim().isNotEmpty) return text;
    return jsonEncode(row);
  }

  /// 库文件占用，用于验证“主 JSON 体积下降”。
  int get byteSize {
    final pageCount = _db.select('PRAGMA page_count').first['page_count'] as int;
    final pageSize = _db.select('PRAGMA page_size').first['page_size'] as int;
    return pageCount * pageSize;
  }

  void close() => _db.close();

  Map<String, dynamic> _decodePayload(Object? raw) {
    final decoded = jsonDecode(raw as String? ?? '{}');
    return decoded is Map ? Map<String, dynamic>.from(decoded) : <String, dynamic>{};
  }

  Map<String, dynamic> _decodeMeta(String? raw) {
    if (raw == null || raw.isEmpty) return <String, dynamic>{};
    final decoded = jsonDecode(raw);
    return decoded is Map ? Map<String, dynamic>.from(decoded) : <String, dynamic>{};
  }
}