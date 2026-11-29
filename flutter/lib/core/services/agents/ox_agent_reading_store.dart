import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:sqlite3/sqlite3.dart';

import '../attachments/ox_workspace_documents.dart';
import '../attachments/ox_workspace_store.dart';

class OxAgentReadingException implements Exception {
  const OxAgentReadingException(this.message);

  final String message;

  @override
  String toString() => message;
}

@immutable
final class OxAgentReadingItem {
  OxAgentReadingItem._(Row row)
    : id = row['id'] as String,
      agentId = row['agent_id'] as String,
      workspaceOwnerId = row['workspace_owner_id'] as String,
      path = row['path'] as String,
      title = row['title'] as String,
      addedAtMs = row['added_at_ms'] as int,
      startedAtMs = row['started_at_ms'] as int?,
      finishedAtMs = row['finished_at_ms'] as int?,
      progress = row['finished_at_ms'] == null
          ? (row['page_start'] as int) * 100 ~/ (row['source_length'] as int)
          : 100,
      reflection = row['reflection'] as String,
      _digest = row['digest'] as String;

  final String id;
  final String agentId;

  /// 资料所属的工作区。空字符串表示共享工作区。
  final String workspaceOwnerId;
  final String path;
  final String title;
  final int addedAtMs;
  final int? startedAtMs;
  final int? finishedAtMs;
  final int progress;
  final String reflection;
  final String _digest;
}

@immutable
final class OxAgentReadingPage {
  OxAgentReadingPage._(Row row, String source)
    : item = OxAgentReadingItem._(row),
      text = source.substring(row['page_start'] as int, row['page_end'] as int),
      token = row['page_token'] as String,
      start = row['page_start'] as int,
      end = row['page_end'] as int,
      last = row['page_end'] == source.length;

  final OxAgentReadingItem item;
  final String text;
  final String token;

  /// 当前文本的 UTF-16 范围 `[start, end)`。
  final int start;
  final int end;
  final bool last;
}

@immutable
final class OxAgentReadingEvent {
  const OxAgentReadingEvent._(this.item, this.atMs, this.finished);

  final OxAgentReadingItem item;
  final int atMs;
  final bool finished;
}

typedef _Source = ({String title, String digest});
typedef _Reading = ({Row row, OxWorkspaceFile file});

/// 按 Agent 保存阅读条目、已确认进度与读后感。正文从工作区当前版本分页读取。
class OxAgentReadingStore extends ChangeNotifier {
  OxAgentReadingStore(
    this._statePath,
    this._workspace, {
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  static const maxReflectionUnits = 4096;
  static const maxListLimit = 200;
  static const _maxPathUnits = 4096;
  static const _maxAgentIdUnits = 256;
  static const _pageUnits = 4096;
  static const _schemaVersion = 2;
  static const _tokenLength = 24;
  static final _random = Random.secure();
  static final _opaqueToken = RegExp(r'^[A-Za-z0-9_-]{24}$');
  static final _control = RegExp(r'[\x00-\x1f\x7f]');
  // 工作区文件对象不可变，可用弱引用复用同一对象的版本摘要。
  static final _sources = Expando<_Source>();
  static const _invalidSource = (title: '', digest: '');

  static const _unavailable = OxAgentReadingException('本机阅读存储暂不可用，请重试。');
  static const _sourceChanged = OxAgentReadingException('阅读原件已变更或不可用，请重新选择。');
  static const _invalidPage = OxAgentReadingException('页码凭据已失效，请重新读取当前页。');
  static const _finishRequired = OxAgentReadingException('已到最后一页，请提交读后感。');

  final String? _statePath;
  final OxWorkspaceStore _workspace;
  final DateTime Function() _now;
  Database? _db;
  bool _disposed = false;

  static bool supports(OxWorkspaceFile file) => _source(file) != null;

  Future<OxAgentReadingItem> enqueue(
    String agentId,
    String path, {
    String ownerId = '',
    void Function()? checkCurrent,
  }) async {
    _checkAgent(agentId);
    if (!_canReadOwner(agentId, ownerId)) {
      throw const OxAgentReadingException('请选择共享资料或此 Agent 的专属文件。');
    }
    if (!_validKey(path, _maxPathUnits)) {
      throw const OxAgentReadingException('请从工作区选择阅读材料。');
    }
    return _write(
      (db) {
        final file = _workspace.byPath(path, ownerId: ownerId);
        final source = _source(file);
        if (source == null || file == null) {
          throw const OxAgentReadingException('请选择可用的 UTF-8 工作区文本。');
        }
        final existing = db
            .select(
              '''
          SELECT * FROM reading_items
          WHERE agent_id=? AND workspace_owner_id=? AND path=? AND digest=?
          ''',
              [agentId, ownerId, path, source.digest],
            )
            .firstOrNull;
        if (existing != null) return (OxAgentReadingItem._(existing), false);
        final id = _newToken();
        db.execute(
          '''
        INSERT INTO reading_items(
          agent_id, id, workspace_owner_id, path, title, digest, source_length, added_at_ms
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        ''',
          [
            agentId,
            id,
            ownerId,
            path,
            source.title,
            source.digest,
            file.content.length,
            _time,
          ],
        );
        return (OxAgentReadingItem._(_find(db, agentId, id)!), true);
      },
      checkCurrent: checkCurrent,
      sourceOf: (item) => item,
    );
  }

  /// 按加入顺序列出阅读记录，包含已完成或原件已失效的条目。
  Future<List<OxAgentReadingItem>> items(
    String agentId, {
    int limit = 100,
    int offset = 0,
  }) async {
    _checkAgent(agentId);
    if (limit < 0 ||
        limit > maxListLimit ||
        offset < 0 ||
        offset > 0x7fffffff) {
      throw const OxAgentReadingException('阅读列表分页范围无效。');
    }
    if (limit == 0) return const [];
    final db = await _database();
    _checkActive();
    return _sql(
      () => db
          .select(
            '''
      SELECT * FROM reading_items WHERE agent_id=?
      ORDER BY added_at_ms, rowid LIMIT ? OFFSET ?
      ''',
            [agentId, limit, offset],
          )
          .map(OxAgentReadingItem._)
          .toList(growable: false),
    );
  }

  Future<OxAgentReadingItem?> find(String agentId, String id) async {
    _checkAgent(agentId);
    _checkItem(id);
    final db = await _database();
    _checkActive();
    return _sql(() {
      final row = _find(db, agentId, id);
      return row == null ? null : OxAgentReadingItem._(row);
    });
  }

  /// 读取待确认页。传入该页的凭据后推进一页，重试保留同一结果。
  Future<OxAgentReadingPage?> readPage(
    String agentId, {
    String? itemId,
    String? previousPage,
    void Function()? checkCurrent,
  }) async {
    _checkAgent(agentId);
    if (itemId != null) _checkItem(itemId);
    if (previousPage != null) _checkPage(previousPage);
    return _write<OxAgentReadingPage?>(
      (db) {
        final reading = _selectReading(db, agentId, itemId, previousPage);
        if (reading == null) return (null, false);
        final (row: row, file: file) = reading;
        final pendingToken = row['page_token'] as String?;
        final replay =
            previousPage == null || previousPage == row['previous_token'];
        if (pendingToken != null && replay) {
          return (OxAgentReadingPage._(row, file.content), false);
        }
        if (previousPage != null && previousPage != pendingToken) {
          throw _invalidPage;
        }
        final start = row['page_end'] as int;
        if (start == file.content.length) throw _finishRequired;
        final end = _pageEnd(file.content, start);
        final id = row['id'] as String;
        db.execute(
          '''
        UPDATE reading_items
        SET started_at_ms=?, page_start=?, page_end=?, previous_token=page_token, page_token=?
        WHERE agent_id=? AND id=?
        ''',
          [row['started_at_ms'] ?? _time, start, end, _newToken(), agentId, id],
        );
        return (
          OxAgentReadingPage._(_find(db, agentId, id)!, file.content),
          true,
        );
      },
      checkCurrent: checkCurrent,
      sourceOf: (page) => page?.item,
    );
  }

  /// 用末页凭据确认完成。重试返回已保存的首次记录。
  Future<OxAgentReadingItem> finish(
    String agentId,
    String itemId,
    String lastPage,
    String reflection, {
    void Function()? checkCurrent,
  }) async {
    _checkAgent(agentId);
    _checkItem(itemId);
    _checkPage(lastPage);
    if (reflection.length > maxReflectionUnits ||
        !OxWorkspaceDocuments.isTextContent(reflection) ||
        !OxWorkspaceDocuments.canEncodeUtf8(reflection) ||
        reflection.trim().isEmpty) {
      throw const OxAgentReadingException('请提交有效的读后感，长度上限为 4096 个 UTF-16 码元。');
    }
    return _write(
      (db) {
        final row = _find(db, agentId, itemId);
        if (row == null || row['page_token'] != lastPage) throw _invalidPage;
        final item = OxAgentReadingItem._(row);
        if (!sourceAvailable(item)) throw _sourceChanged;
        if (row['page_end'] != row['source_length']) {
          throw const OxAgentReadingException('请阅读到最后一页后再提交读后感。');
        }
        if (item.finishedAtMs != null) return (item, false);
        db.execute(
          '''
        UPDATE reading_items SET finished_at_ms=?, reflection=? WHERE agent_id=? AND id=?
        ''',
          [_time, reflection, agentId, itemId],
        );
        return (OxAgentReadingItem._(_find(db, agentId, itemId)!), true);
      },
      checkCurrent: checkCurrent,
      sourceOf: (item) => item,
    );
  }

  Future<bool> remove(String agentId, String id) async {
    _checkAgent(agentId);
    _checkItem(id);
    return _write((db) {
      db.execute('DELETE FROM reading_items WHERE agent_id=? AND id=?', [
        agentId,
        id,
      ]);
      final removed = db.updatedRows != 0;
      return (removed, removed);
    });
  }

  /// 返回 `[startMs, endMs)` 内实际开始和完成的阅读活动。
  Future<List<OxAgentReadingEvent>> activityForDay(
    String agentId, {
    required int startMs,
    required int endMs,
  }) async {
    _checkAgent(agentId);
    if (startMs >= endMs) return const [];
    final db = await _database();
    _checkActive();
    return _sql(
      () => db
          .select(
            '''
      SELECT *, started_at_ms AS event_time, 0 AS event_finished FROM reading_items
      WHERE agent_id=? AND started_at_ms>=? AND started_at_ms<?
      UNION ALL
      SELECT *, finished_at_ms AS event_time, 1 AS event_finished FROM reading_items
      WHERE agent_id=? AND finished_at_ms>=? AND finished_at_ms<?
      ORDER BY event_time DESC, event_finished DESC, id
      ''',
            [agentId, startMs, endMs, agentId, startMs, endMs],
          )
          .map((row) {
            return OxAgentReadingEvent._(
              OxAgentReadingItem._(row),
              row['event_time'] as int,
              row['event_finished'] == 1,
            );
          })
          .toList(growable: false),
    );
  }

  bool sourceAvailable(OxAgentReadingItem item) {
    if (_disposed) return false;
    final file = _sourceFile(
      item.agentId,
      item.workspaceOwnerId,
      item.path,
      item._digest,
    );
    return file != null;
  }

  bool isReading(OxAgentReadingItem item) {
    final db = _db;
    if (db == null || item.startedAtMs == null || !sourceAvailable(item)) {
      return false;
    }
    try {
      final row = _find(db, item.agentId, item.id);
      return row != null &&
          _matchesItem(row, item) &&
          row['started_at_ms'] == item.startedAtMs &&
          row['finished_at_ms'] == null;
    } on SqliteException {
      return false;
    }
  }

  /// 核对已交付的页仍属于同一阅读条目与工作区版本。
  bool stillReadable(OxAgentReadingPage page) {
    final db = _db;
    final item = page.item;
    if (db == null || !sourceAvailable(item)) return false;
    try {
      final row = _find(db, item.agentId, item.id);
      return row != null &&
          _matchesItem(row, item) &&
          (row['page_end'] as int) >= page.end;
    } on SqliteException {
      return false;
    }
  }

  static bool _matchesItem(Row row, OxAgentReadingItem item) =>
      row['workspace_owner_id'] == item.workspaceOwnerId &&
      row['path'] == item.path &&
      row['digest'] == item._digest;

  _Reading? _selectReading(
    Database db,
    String agentId,
    String? id,
    String? token,
  ) {
    if (id == null && token == null) return _nextReading(db, agentId);
    final row = id != null
        ? _find(db, agentId, id)
        : db
              .select(
                '''
      SELECT * FROM reading_items WHERE agent_id=? AND (page_token=? OR previous_token=?)
      ''',
                [agentId, token, token],
              )
              .firstOrNull;
    if (row == null) {
      if (token != null) throw _invalidPage;
      return null;
    }
    if (row['finished_at_ms'] != null) return null;
    final file = _matchingSource(row);
    if (file == null) throw _sourceChanged;
    return (row: row, file: file);
  }

  _Reading? _nextReading(Database db, String agentId) {
    final statement = db.prepare('''
      SELECT * FROM reading_items WHERE agent_id=? AND finished_at_ms IS NULL
      ORDER BY started_at_ms IS NULL, added_at_ms, rowid
      ''');
    try {
      final cursor = statement.selectCursor([agentId]);
      while (cursor.moveNext()) {
        final row = cursor.current;
        final file = _matchingSource(row);
        if (file != null) return (row: row, file: file);
      }
      return null;
    } finally {
      statement.close();
    }
  }

  OxWorkspaceFile? _matchingSource(Row row) => _sourceFile(
    row['agent_id'] as String,
    row['workspace_owner_id'] as String,
    row['path'] as String,
    row['digest'] as String,
  );

  static bool _canReadOwner(String agentId, String ownerId) =>
      ownerId.isEmpty || ownerId == agentId;

  OxWorkspaceFile? _sourceFile(
    String agentId,
    String ownerId,
    String path,
    String digest,
  ) {
    if (!_canReadOwner(agentId, ownerId)) return null;
    final file = _workspace.byPath(path, ownerId: ownerId);
    return _source(file)?.digest == digest ? file : null;
  }

  static _Source? _source(OxWorkspaceFile? file) {
    if (file == null) return null;
    final source = _sources[file] ??= _verifySource(file);
    return source.digest.isEmpty ? null : source;
  }

  static _Source _verifySource(OxWorkspaceFile file) {
    if (file.original != null ||
        !file.status.usable ||
        !file.displayKind.isText ||
        !_validKey(file.path, _maxPathUnits) ||
        file.content.length > OxWorkspaceDocuments.maxBytes ||
        file.content.trim().isEmpty ||
        !OxWorkspaceDocuments.isTextContent(file.content) ||
        !OxWorkspaceDocuments.canEncodeUtf8(file.content)) {
      return _invalidSource;
    }
    final title = OxWorkspaceDocuments.displayName(file);
    if (title == null || !_validKey(title, _maxPathUnits)) {
      return _invalidSource;
    }
    try {
      final bytes = OxWorkspaceDocuments.encode(
        file.content,
        bom: file.utf8Bom,
      );
      // 编码标记与正文开头的 U+FEFF 可能产生相同字节，但分页范围不同。
      return (
        title: title,
        digest: '${file.utf8Bom ? 1 : 0}:${sha256.convert(bytes)}',
      );
    } on FormatException {
      return _invalidSource;
    }
  }

  static int _pageEnd(String text, int start) {
    final end = min(start + _pageUnits, text.length);
    if (end == text.length) return end;
    final unit = text.codeUnitAt(end);
    return unit >= 0xdc00 && unit <= 0xdfff ? end - 1 : end;
  }

  int get _time => _now().millisecondsSinceEpoch;

  static String _newToken() =>
      base64Url.encode(List<int>.generate(18, (_) => _random.nextInt(256)));

  static bool _validKey(String value, int maxUnits) =>
      value.length <= maxUnits &&
      value.trim().isNotEmpty &&
      !_control.hasMatch(value) &&
      OxWorkspaceDocuments.canEncodeUtf8(value);

  static bool _validToken(String value) =>
      value.length == _tokenLength && _opaqueToken.hasMatch(value);

  static void _checkAgent(String id) {
    if (!_validKey(id, _maxAgentIdUnits)) {
      throw const OxAgentReadingException('阅读条目的 Agent 标识无效。');
    }
  }

  static void _checkItem(String id) {
    if (!_validToken(id)) throw const OxAgentReadingException('阅读条目标识无效。');
  }

  static void _checkPage(String token) {
    if (!_validToken(token)) throw _invalidPage;
  }

  static Row? _find(Database db, String agentId, String id) => db.select(
    'SELECT * FROM reading_items WHERE agent_id=? AND id=?',
    [agentId, id],
  ).firstOrNull;

  void _checkActive() {
    if (_disposed) throw _unavailable;
  }

  void _checkCurrent(void Function()? checkCurrent) {
    _checkActive();
    checkCurrent?.call();
    _checkActive();
  }

  Future<T> _write<T>(
    (T, bool) Function(Database) action, {
    void Function()? checkCurrent,
    OxAgentReadingItem? Function(T)? sourceOf,
  }) async {
    _checkCurrent(checkCurrent);
    final db = await _database();
    _checkCurrent(checkCurrent);
    final (value, changed) = _sql(() {
      try {
        return _transaction(db, () {
          final result = action(db);
          _checkCurrent(checkCurrent);
          final source = sourceOf?.call(result.$1);
          if (source != null && !sourceAvailable(source)) throw _sourceChanged;
          return result;
        });
      } finally {
        if (_disposed) db.close();
      }
    });
    if (changed) notifyListeners();
    return value;
  }

  Future<Database> _database() async {
    _checkActive();
    if (_db case final db?) return db;
    final statePath = _statePath;
    if (statePath == null) {
      return _db = _sql<Database>(() => _open(sqlite3.openInMemory()));
    }
    try {
      final directory = Directory('$statePath.agent-reading');
      if (!await directory.exists()) {
        final parent = await directory.parent.create(recursive: true);
        final staging = await parent.createTemp('.agent-reading-');
        try {
          await staging.rename(directory.path);
        } on FileSystemException {
          if (!await directory.exists()) rethrow;
        } finally {
          if (await staging.exists()) await staging.delete();
        }
      }
      _checkActive();
      if (FileSystemEntity.typeSync(directory.path, followLinks: false) !=
              FileSystemEntityType.directory ||
          (Platform.isLinux && directory.statSync().mode & 0x3f != 0)) {
        throw _unavailable;
      }
      final file = File.fromUri(directory.uri.resolve('reading.sqlite3'));
      final type = FileSystemEntity.typeSync(file.path, followLinks: false);
      if (type != FileSystemEntityType.notFound &&
          type != FileSystemEntityType.file) {
        throw _unavailable;
      }
      return _db ??= _sql<Database>(() => _open(sqlite3.open(file.path)));
    } on FileSystemException {
      throw _unavailable;
    }
  }

  static Database _open(Database db) {
    try {
      db.execute('PRAGMA busy_timeout=1500');
      db.execute('PRAGMA synchronous=FULL');
      db.execute('PRAGMA secure_delete=ON');
      if (db.userVersion < _schemaVersion) {
        _transaction(db, () => _upgrade(db));
      }
      if (db.userVersion != _schemaVersion) {
        throw const OxAgentReadingException('此版本无法读取本机阅读存储。');
      }
      return db;
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  static void _upgrade(Database db) {
    switch (db.userVersion) {
      case 0:
        _createItems(db);
      case 1:
        db.execute('ALTER TABLE reading_items RENAME TO reading_items_v1');
        _createItems(db);
        // 保留 rowid，用于加入时间相同的条目排序。
        db.execute('''
          INSERT INTO reading_items(
            rowid, agent_id, id, workspace_owner_id, path, title, digest, source_length,
            added_at_ms, started_at_ms, finished_at_ms, page_start, page_end,
            page_token, previous_token, reflection
          ) SELECT
            rowid, agent_id, id, '', path, title, digest, source_length,
            added_at_ms, started_at_ms, finished_at_ms, page_start, page_end,
            page_token, previous_token, reflection
          FROM reading_items_v1;
          DROP TABLE reading_items_v1;
          ''');
      default:
        return;
    }
    db.execute('''
      CREATE INDEX reading_added ON reading_items(agent_id, added_at_ms);
      CREATE INDEX reading_started ON reading_items(agent_id, started_at_ms);
      CREATE INDEX reading_finished ON reading_items(agent_id, finished_at_ms);
      ''');
    db.userVersion = _schemaVersion;
  }

  static void _createItems(Database db) => db.execute('''
    CREATE TABLE reading_items(
      agent_id TEXT NOT NULL,
      id TEXT NOT NULL,
      workspace_owner_id TEXT NOT NULL CHECK(workspace_owner_id='' OR workspace_owner_id=agent_id),
      path TEXT NOT NULL,
      title TEXT NOT NULL,
      digest TEXT NOT NULL,
      source_length INTEGER NOT NULL CHECK(source_length>0),
      added_at_ms INTEGER NOT NULL,
      started_at_ms INTEGER,
      finished_at_ms INTEGER,
      page_start INTEGER NOT NULL DEFAULT 0 CHECK(page_start>=0),
      page_end INTEGER NOT NULL DEFAULT 0 CHECK(page_end<=source_length),
      page_token TEXT,
      previous_token TEXT,
      reflection TEXT NOT NULL DEFAULT '',
      CHECK((started_at_ms IS NULL AND page_token IS NULL AND page_start=0 AND page_end=0)
        OR (started_at_ms IS NOT NULL AND page_token IS NOT NULL AND page_start<page_end)),
      CHECK((finished_at_ms IS NULL AND reflection='')
        OR (finished_at_ms IS NOT NULL AND page_end=source_length AND reflection!='')),
      PRIMARY KEY(agent_id, id),
      UNIQUE(agent_id, workspace_owner_id, path, digest)
    ) STRICT;
    ''');

  static T _transaction<T>(Database db, T Function() action) {
    db.execute('BEGIN IMMEDIATE');
    try {
      final result = action();
      db.execute('COMMIT');
      return result;
    } finally {
      if (!db.autocommit) db.execute('ROLLBACK');
    }
  }

  static T _sql<T>(T Function() action) {
    try {
      return action();
    } on SqliteException {
      throw _unavailable;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    final db = _db;
    _db = null;
    if (db != null && db.autocommit) db.close();
    super.dispose();
  }
}
