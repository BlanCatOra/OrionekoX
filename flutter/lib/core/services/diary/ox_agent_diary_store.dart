import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sqlite3/sqlite3.dart';

import '../credentials/ox_credential_vault.dart';

class OxAgentDiaryException implements Exception {
  const OxAgentDiaryException(this.message);

  final String message;

  @override
  String toString() => message;
}

class OxAgentDiaryEntry {
  const OxAgentDiaryEntry({
    required this.id,
    required this.title,
    required this.markdown,
    required this.createdAtMs,
    this.isPrivate = false,
  });

  final String id;
  final String title;
  final String markdown;
  final int createdAtMs;
  final bool isPrivate;
}

/// 日记分享对应的 Agent、会话与接收方指纹。
typedef OxAgentDiaryShareScope = ({
  String agentId,
  String sessionId,
  String recipient,
});

@immutable
final class OxAgentDiarySharedEntry {
  const OxAgentDiarySharedEntry._({
    required this.scope,
    required this.entry,
    required this._grantId,
    required this._ciphertext,
  });

  final OxAgentDiaryShareScope scope;
  final OxAgentDiaryEntry entry;
  final int _grantId;
  final String _ciphertext;
}

class OxAgentDiaryReceipt {
  const OxAgentDiaryReceipt({
    required this.id,
    required this.createdAtMs,
    required this.removed,
    required this.isPrivate,
  });

  final String id;
  final int createdAtMs;
  final bool removed;
  final bool isPrivate;
}

@immutable
class OxAgentDiaryEntryStamp {
  const OxAgentDiaryEntryStamp({
    required this.id,
    required this.createdAtMs,
    this.isPrivate = false,
  });

  final String id;
  final int createdAtMs;
  final bool isPrivate;
}

@immutable
class OxAgentDiaryDayPreview {
  const OxAgentDiaryDayPreview._({
    required this.isProtected,
    required this.entries,
  });

  final bool isProtected;
  final List<OxAgentDiaryEntryStamp> entries;
}

typedef _Protection = ({bool enabled, int revision});

/// 一次日记预览的读取、删除与分享管理权限。关闭页面时调用 [close]。
class OxAgentDiaryAccess {
  OxAgentDiaryAccess._(this._store, this._agentId, this._protection);

  final OxAgentDiaryStore _store;
  final String _agentId;
  final _Protection _protection;
  bool _closed = false;

  bool get isOpen => _store._isOpen(this);
  bool get isProtected => _protection.enabled;

  /// 按时间倒序读取日记，可按条目标识或日界缩小范围。
  Future<List<OxAgentDiaryEntry>> list({
    int limit = 40,
    String? entryId,
    ({int startMs, int endMs})? day,
  }) => _store._list(this, limit: limit, entryId: entryId, day: day);

  Future<void> remove(String id) => _store._remove(this, id);

  /// 查询此篇日记已分享的会话与接收方。
  Set<OxAgentDiaryShareScope> sharedScopes(String entryId) =>
      _store._sharedScopes(this, entryId);

  /// 随当前预览保存一条授权。再次分享会将该条目移至当前范围首位。
  Future<void> shareEntry(
    String entryId, {
    required OxAgentDiaryShareScope scope,
    void Function()? checkCurrent,
  }) => _store._setShared(
    this,
    entryId,
    scope,
    shared: true,
    checkCurrent: checkCurrent,
  );

  /// 撤回指定范围的授权，支持撤回以前使用的接收方。
  Future<void> revokeEntry(
    String entryId, {
    required OxAgentDiaryShareScope scope,
    void Function()? checkCurrent,
  }) => _store._setShared(
    this,
    entryId,
    scope,
    shared: false,
    checkCurrent: checkCurrent,
  );

  void close() => _closed = true;
}

/// 本机 Agent 日记。标题与正文由系统密钥加密，分享授权按会话与接收方保存。
class OxAgentDiaryStore extends ChangeNotifier {
  OxAgentDiaryStore(
    String? statePath, {
    OxVaultClient? vault,
    Future<String> Function()? resolveDirectory,
    Future<bool> Function()? canAuthenticate,
    Future<bool> Function()? authenticate,
  }) : _vault = vault ?? OxPlatformVaultClient(),
       _resolveDirectory =
           resolveDirectory ?? (() => _defaultDirectory(statePath)),
       _canAuthenticate = canAuthenticate ?? _nativeCanAuthenticate,
       _authenticate = authenticate ?? _nativeAuthenticate;

  static const _storage = MethodChannel('orionekox/storage');
  static const _authentication = MethodChannel('orionekox/agent-diary');
  static const _storageUnavailable = OxAgentDiaryException('本机日记存储暂不可用，请重试。');
  static const _closedPreview = OxAgentDiaryException('日记预览已关闭，请重新打开。');
  static const _invalidEntry = OxAgentDiaryException('无法验证日记内容。');
  static const _encryptionFailed = OxAgentDiaryException('无法加密日记，请检查本机密钥后重试。');
  static const _invalidLimit = OxAgentDiaryException('日记数量必须大于或等于零。');
  static const _invalidShareScope = OxAgentDiaryException('日记分享范围无效。');
  static final _recipientPattern = RegExp(r'^[0-9a-fA-F]{64}$');
  static const _liveShares = '''
    FROM diary_shares AS s
    JOIN diary_entries AS e USING (agent_id, entry_id)
    WHERE e.ciphertext IS NOT NULL AND e.private_to_agent=0
  ''';
  static const _scopedShares =
      '''
    $_liveShares AND s.agent_id=? AND s.session_id=? AND s.recipient=?
  ''';

  final OxVaultClient _vault;
  final Future<String> Function() _resolveDirectory;
  final Future<bool> Function() _canAuthenticate;
  final Future<bool> Function() _authenticate;
  Database? _db;
  bool _disposed = false;
  int _visibilityRevision = 0;

  int get visibilityRevision => _visibilityRevision;

  Future<bool> isProtected(String agentId) async {
    _checkId(agentId);
    final db = await _database();
    _checkActive();
    return _sql(() => _protection(db, agentId).enabled);
  }

  /// 读取 `[startMs, endMs)` 内的日记标识与时间。锁定时仅返回保护状态。
  Future<OxAgentDiaryDayPreview> dayPreview(
    String agentId, {
    required int startMs,
    required int endMs,
  }) async {
    _checkId(agentId);
    final db = await _database();
    _checkActive();
    return _sql(
      () => _transaction(db, () {
        if (_protection(db, agentId).enabled) {
          return const OxAgentDiaryDayPreview._(isProtected: true, entries: []);
        }
        final rows = db.select(
          '''
          SELECT entry_id, created_at_ms, private_to_agent FROM diary_entries
          WHERE agent_id=? AND ciphertext IS NOT NULL
            AND created_at_ms>=? AND created_at_ms<?
          ORDER BY created_at_ms DESC, rowid DESC
          ''',
          [agentId, startMs, endMs],
        );
        return OxAgentDiaryDayPreview._(
          isProtected: false,
          entries: List<OxAgentDiaryEntryStamp>.unmodifiable(
            rows.map(
              (row) => OxAgentDiaryEntryStamp(
                id: row['entry_id'] as String,
                createdAtMs: row['created_at_ms'] as int,
                isPrivate: row['private_to_agent'] == 1,
              ),
            ),
          ),
        );
      }, write: false),
    );
  }

  Future<bool> supportsLock() async {
    _checkActive();
    final bool supported;
    try {
      supported = await _canAuthenticate();
    } catch (_) {
      return false;
    }
    _checkActive();
    return supported;
  }

  Future<OxAgentDiaryAccess?> open(
    String agentId, {
    bool requestAuthentication = true,
  }) async {
    _checkId(agentId);
    final db = await _database();
    _checkActive();
    final protection = _sql(() => _protection(db, agentId));
    if (protection.enabled &&
        (!requestAuthentication || !await _verifyIdentity())) {
      return null;
    }
    _checkActive();
    if (_sql(() => _protection(db, agentId)) != protection) return null;
    return OxAgentDiaryAccess._(this, agentId, protection);
  }

  Future<bool> setProtected(String agentId, bool enabled) async {
    _checkId(agentId);
    final db = await _database();
    _checkActive();
    final previous = _sql(() => _protection(db, agentId));
    if (previous.enabled == enabled) return true;
    if (!await _verifyIdentity()) return false;
    _checkActive();
    final changed = _sql(
      () => _transaction(db, () {
        if (_protection(db, agentId) != previous) return false;
        db.execute(
          '''
        INSERT INTO diary_protection(agent_id, enabled, revision) VALUES (?, ?, ?)
        ON CONFLICT(agent_id) DO UPDATE SET enabled=excluded.enabled, revision=excluded.revision
      ''',
          [agentId, enabled ? 1 : 0, previous.revision + 1],
        );
        return true;
      }),
    );
    if (changed) notifyListeners();
    return changed;
  }

  /// 以同一 Agent 和调用 ID 保存一次日记，并在事务提交后返回写入回执。
  Future<OxAgentDiaryReceipt> append({
    required String agentId,
    required String id,
    required String title,
    required String markdown,
    bool isPrivate = false,
    void Function()? checkCurrent,
  }) async {
    _checkId(agentId);
    _checkId(id);
    checkCurrent?.call();
    final db = await _database();
    checkCurrent?.call();
    _checkActive();
    final previous = _sql(() => _receipt(db, agentId, id));
    if (previous != null) return previous;

    final createdAtMs = DateTime.now().millisecondsSinceEpoch;
    final slot = _slot(agentId, id);
    final payload = jsonEncode({
      'version': 1,
      'agentId': agentId,
      'id': id,
      'createdAtMs': createdAtMs,
      'title': title,
      'markdown': markdown,
    });
    final String? ciphertext;
    try {
      ciphertext = (await _vault.wrapBatch({slot: payload}))[slot];
    } catch (_) {
      throw _encryptionFailed;
    }
    if (ciphertext == null || !_isCiphertext(ciphertext)) {
      throw _encryptionFailed;
    }

    _checkActive();
    final (receipt, inserted) = _sql(
      () => _transaction(db, () {
        db.execute(
          '''
        INSERT INTO diary_entries(agent_id, entry_id, created_at_ms, ciphertext, private_to_agent)
        VALUES (?, ?, ?, ?, ?) ON CONFLICT(agent_id, entry_id) DO NOTHING
      ''',
          [agentId, id, createdAtMs, ciphertext, isPrivate ? 1 : 0],
        );
        final inserted = db.updatedRows != 0;
        final receipt = _receipt(db, agentId, id)!;
        checkCurrent?.call();
        _checkActive();
        return (receipt, inserted);
      }),
    );
    if (inserted) notifyListeners();
    return receipt;
  }

  Future<List<OxAgentDiaryEntryStamp>> listForOwner(
    String agentId, {
    required int limit,
    required int offset,
    required VoidCallback checkCurrent,
  }) async {
    _checkId(agentId);
    if (limit < 0 || offset < 0) throw _invalidLimit;
    final db = await _database();
    checkCurrent();
    _checkActive();
    return _sql(() => [
      for (final row in db.select('''
        SELECT entry_id, created_at_ms, private_to_agent FROM diary_entries
        WHERE agent_id=? AND ciphertext IS NOT NULL
        ORDER BY created_at_ms DESC, rowid DESC LIMIT ? OFFSET ?
      ''', [agentId, limit, offset]))
        OxAgentDiaryEntryStamp(
          id: row['entry_id'] as String,
          createdAtMs: row['created_at_ms'] as int,
          isPrivate: row['private_to_agent'] == 1,
        ),
    ]);
  }

  /// 单篇日记的公开状态由所属 Agent 管理。锁定时同步撤销全部分享。
  Future<bool> setPrivateForOwner(
    String agentId,
    String entryId, {
    required bool isPrivate,
    required VoidCallback checkCurrent,
  }) async {
    _checkId(agentId);
    _checkId(entryId);
    final db = await _database();
    checkCurrent();
    _checkActive();
    final changed = _sql(() => _transaction(db, () {
      final entry = _receipt(db, agentId, entryId);
      if (entry == null || entry.removed) {
        throw const OxAgentDiaryException('这条日记已不存在。');
      }
      if (entry.isPrivate == isPrivate) return false;
      db.execute('''
        UPDATE diary_entries SET private_to_agent=? WHERE agent_id=? AND entry_id=?
      ''', [isPrivate ? 1 : 0, agentId, entryId]);
      if (isPrivate) {
        db.execute('DELETE FROM diary_shares WHERE agent_id=? AND entry_id=?', [agentId, entryId]);
      }
      checkCurrent();
      return true;
    }));
    if (changed) {
      _visibilityRevision++;
      notifyListeners();
    }
    return changed;
  }

  /// 查询指定会话与接收方是否有可读取的分享。
  Future<bool> hasSharedEntries(OxAgentDiaryShareScope scope) async {
    _checkShareScope(scope);
    final db = await _database();
    _checkActive();
    return _sql(
      () => db
          .select('SELECT 1 $_scopedShares LIMIT 1', _scopeArguments(scope))
          .isNotEmpty,
    );
  }

  /// 按授权顺序读取最新分享，并在解密后复核每条授权。
  Future<List<OxAgentDiarySharedEntry>> readSharedEntries(
    OxAgentDiaryShareScope scope, {
    String? entryId,
    int limit = 1,
    int offset = 0,
    void Function()? checkCurrent,
  }) async {
    if (limit < 0) throw _invalidLimit;
    if (offset < 0) throw const OxAgentDiaryException('日记读取位置必须大于或等于零。');
    if (entryId != null) _checkId(entryId);
    _checkShareScope(scope);
    checkCurrent?.call();
    final db = await _database();
    checkCurrent?.call();
    _checkActive();
    final rows = _sql(
      () => db.select(
        '''
        SELECT s.grant_id, e.entry_id, e.created_at_ms, e.ciphertext
        $_scopedShares
        ${entryId == null ? '' : 'AND e.entry_id=?'}
        ORDER BY s.grant_id DESC LIMIT ? OFFSET ?
        ''',
        [..._scopeArguments(scope), ?entryId, limit, offset],
      ),
    );
    if (rows.isEmpty) return const [];

    final plaintexts = await _unwrapEntries(scope.agentId, rows);
    checkCurrent?.call();
    _checkActive();
    return _sql(
      () => _transaction(db, () {
        final entries = <OxAgentDiarySharedEntry>[];
        for (final row in rows) {
          final id = row['entry_id'] as String;
          final createdAtMs = row['created_at_ms'] as int;
          final ciphertext = row['ciphertext'] as String;
          final grantId = row['grant_id'] as int;
          if (!_hasLiveShare(
            db,
            scope,
            entryId: id,
            createdAtMs: createdAtMs,
            ciphertext: ciphertext,
            grantId: grantId,
          )) {
            continue;
          }
          entries.add(
            OxAgentDiarySharedEntry._(
              scope: scope,
              entry: _decode(
                scope.agentId,
                id,
                createdAtMs,
                plaintexts[_slot(scope.agentId, id)],
              ),
              grantId: grantId,
              ciphertext: ciphertext,
            ),
          );
        }
        return List<OxAgentDiarySharedEntry>.unmodifiable(entries);
      }, write: false),
    );
  }

  /// 核对读取时的授权与加密记录是否仍有效。
  bool stillShared(OxAgentDiarySharedEntry read) {
    final db = _db;
    if (db == null) return false;
    try {
      return _hasLiveShare(
        db,
        read.scope,
        entryId: read.entry.id,
        createdAtMs: read.entry.createdAtMs,
        ciphertext: read._ciphertext,
        grantId: read._grantId,
      );
    } on SqliteException {
      return false;
    }
  }

  static bool _hasLiveShare(
    Database db,
    OxAgentDiaryShareScope scope, {
    required String entryId,
    required int createdAtMs,
    required String ciphertext,
    required int grantId,
  }) => db
      .select(
        '''
        SELECT 1 $_scopedShares
        AND e.entry_id=? AND e.created_at_ms=? AND e.ciphertext=? AND s.grant_id=?
        ''',
        [..._scopeArguments(scope), entryId, createdAtMs, ciphertext, grantId],
      )
      .isNotEmpty;

  Set<OxAgentDiaryShareScope> _sharedScopes(
    OxAgentDiaryAccess access,
    String entryId,
  ) {
    _checkId(entryId);
    final agentId = access._agentId;
    return _duringAccess(access, (db) {
      final rows = db.select(
        '''
        SELECT s.session_id, s.recipient $_liveShares
        AND s.agent_id=? AND s.entry_id=? ORDER BY s.grant_id DESC
        ''',
        [agentId, entryId],
      );
      return Set<OxAgentDiaryShareScope>.unmodifiable(
        rows.map(
          (row) => (
            agentId: agentId,
            sessionId: row['session_id'] as String,
            recipient: row['recipient'] as String,
          ),
        ),
      );
    });
  }

  Future<void> _setShared(
    OxAgentDiaryAccess access,
    String entryId,
    OxAgentDiaryShareScope scope, {
    required bool shared,
    required void Function()? checkCurrent,
  }) async {
    _checkId(entryId);
    _checkShareScope(scope);
    if (access._agentId != scope.agentId) throw _invalidShareScope;
    final changed = _duringAccess(
      access,
      (db) {
        final args = [..._scopeArguments(scope), entryId];
        if (shared) {
          final entry = _receipt(db, scope.agentId, entryId);
          if (entry == null || entry.removed) {
            throw const OxAgentDiaryException('这条日记已不存在。');
          }
          if (entry.isPrivate) {
            throw const OxAgentDiaryException('请先向 Agent 请求查看私密日记。');
          }
          db.execute('''
            INSERT INTO diary_shares(agent_id, session_id, recipient, entry_id)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(agent_id, entry_id, session_id, recipient)
            DO UPDATE SET grant_id=excluded.grant_id
            ''', args);
        } else {
          db.execute('''
            DELETE FROM diary_shares
            WHERE agent_id=? AND session_id=? AND recipient=? AND entry_id=?
            ''', args);
        }
        return db.updatedRows != 0;
      },
      write: true,
      checkCurrent: checkCurrent,
    );
    if (changed) notifyListeners();
  }

  Future<List<OxAgentDiaryEntry>> _list(
    OxAgentDiaryAccess access, {
    required int limit,
    String? entryId,
    ({int startMs, int endMs})? day,
  }) async {
    if (limit < 0) throw _invalidLimit;
    if (entryId != null) _checkId(entryId);
    final agentId = access._agentId;
    final rows = _duringAccess(
      access,
      (db) => db.select(
        '''
      SELECT entry_id, created_at_ms, ciphertext, private_to_agent FROM diary_entries
      WHERE agent_id=? AND ciphertext IS NOT NULL
      ${entryId == null ? '' : 'AND entry_id=?'}
      ${day == null ? '' : 'AND created_at_ms>=? AND created_at_ms<?'}
      ORDER BY created_at_ms DESC, rowid DESC LIMIT ?
    ''',
        [
          agentId,
          ?entryId,
          if (day != null) ...[day.startMs, day.endMs],
          limit,
        ],
      ),
    );
    if (rows.isEmpty) return const [];

    final visibleRows = rows.where((row) => row['private_to_agent'] == 0);
    final plaintexts = await _unwrapEntries(agentId, visibleRows);

    // 解密结束后复核会话与记录，避免返回在此期间撤销访问或删除的内容。
    return _duringAccess(access, (db) {
      final entries = <OxAgentDiaryEntry>[];
      for (final row in rows) {
        final id = row['entry_id'] as String;
        final slot = _slot(agentId, id);
        final current = db.select(
          '''
          SELECT private_to_agent FROM diary_entries
          WHERE agent_id=? AND entry_id=? AND created_at_ms=? AND ciphertext=?
        ''',
          [agentId, id, row['created_at_ms'], row['ciphertext']],
        );
        if (current.isEmpty) continue;
        final createdAtMs = row['created_at_ms'] as int;
        if (row['private_to_agent'] == 1 || current.single['private_to_agent'] == 1) {
          entries.add(OxAgentDiaryEntry(
            id: id, title: '', markdown: '', createdAtMs: createdAtMs, isPrivate: true,
          ));
        } else {
          entries.add(_decode(agentId, id, createdAtMs, plaintexts[slot]));
        }
      }
      return List<OxAgentDiaryEntry>.unmodifiable(entries);
    });
  }

  Future<Map<String, OxUnwrapItem>> _unwrapEntries(
    String agentId,
    Iterable<Row> rows,
  ) async {
    final ciphertexts = <String, String>{};
    for (final row in rows) {
      final ciphertext = row['ciphertext'] as String;
      if (!_isCiphertext(ciphertext)) throw _invalidEntry;
      ciphertexts[_slot(agentId, row['entry_id'] as String)] = ciphertext;
    }
    if (ciphertexts.isEmpty) return const {};
    try {
      return await _vault.unwrapBatch(ciphertexts);
    } catch (_) {
      throw const OxAgentDiaryException('无法解密日记，请检查本机密钥后重试。');
    }
  }

  Future<void> _remove(OxAgentDiaryAccess access, String id) async {
    _checkId(id);
    final changed = _duringAccess(access, (db) {
      db.execute(
        '''
        UPDATE diary_entries SET ciphertext=NULL
        WHERE agent_id=? AND entry_id=? AND ciphertext IS NOT NULL
      ''',
        [access._agentId, id],
      );
      if (db.updatedRows == 0) return false;
      db.execute('DELETE FROM diary_shares WHERE agent_id=? AND entry_id=?', [
        access._agentId,
        id,
      ]);
      return true;
    }, write: true);
    if (changed) notifyListeners();
  }

  static OxAgentDiaryEntry _decode(
    String agentId,
    String id,
    int createdAtMs,
    OxUnwrapItem? item,
  ) {
    if (item == null || item.status != OxUnwrapStatus.ok) throw _invalidEntry;
    try {
      if (jsonDecode(item.value)
          case {
            'version': 1,
            'agentId': final String sealedAgent,
            'id': final String sealedId,
            'createdAtMs': final int sealedTime,
            'title': final String title,
            'markdown': final String markdown,
          }
          when sealedAgent == agentId &&
              sealedId == id &&
              sealedTime == createdAtMs) {
        return OxAgentDiaryEntry(
          id: id,
          title: title,
          markdown: markdown,
          createdAtMs: createdAtMs,
        );
      }
    } on FormatException {
      throw _invalidEntry;
    }
    throw _invalidEntry;
  }

  static _Protection _protection(Database db, String agentId) {
    final rows = db.select(
      'SELECT enabled, revision FROM diary_protection WHERE agent_id=?',
      [agentId],
    );
    if (rows.isEmpty) return (enabled: false, revision: 0);
    return (
      enabled: rows.single['enabled'] == 1,
      revision: rows.single['revision'] as int,
    );
  }

  static OxAgentDiaryReceipt? _receipt(Database db, String agentId, String id) {
    final rows = db.select(
      '''
      SELECT created_at_ms, ciphertext IS NULL AS removed, private_to_agent
      FROM diary_entries WHERE agent_id=? AND entry_id=?
    ''',
      [agentId, id],
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    return OxAgentDiaryReceipt(
      id: id,
      createdAtMs: row['created_at_ms'] as int,
      removed: row['removed'] == 1,
      isPrivate: row['private_to_agent'] == 1,
    );
  }

  Future<bool> _verifyIdentity() async {
    if (!await supportsLock()) throw const OxAgentDiaryException('系统身份验证不可用。');
    _checkActive();
    try {
      return await _authenticate();
    } catch (_) {
      throw const OxAgentDiaryException('系统身份验证失败，请重试。');
    }
  }

  T _duringAccess<T>(
    OxAgentDiaryAccess access,
    T Function(Database) action, {
    bool write = false,
    void Function()? checkCurrent,
  }) {
    final db = _db;
    if (db == null || access._closed) throw _closedPreview;
    return _sql(
      () => _transaction(db, () {
        checkCurrent?.call();
        if (access._closed ||
            _protection(db, access._agentId) != access._protection) {
          access.close();
          throw _closedPreview;
        }
        return action(db);
      }, write: write),
    );
  }

  bool _isOpen(OxAgentDiaryAccess access) {
    final db = _db;
    if (db == null || access._closed) return false;
    try {
      return _protection(db, access._agentId) == access._protection;
    } on SqliteException {
      return false;
    }
  }

  void _checkActive() {
    if (_disposed) throw _storageUnavailable;
  }

  static void _checkId(String id) {
    if (id.trim().isEmpty || id.contains('\u0000')) {
      throw const OxAgentDiaryException('日记标识无效。');
    }
  }

  static void _checkShareScope(OxAgentDiaryShareScope scope) {
    _checkId(scope.agentId);
    _checkId(scope.sessionId);
    if (scope.recipient.length != 64 ||
        !_recipientPattern.hasMatch(scope.recipient)) {
      throw _invalidShareScope;
    }
  }

  static List<String> _scopeArguments(OxAgentDiaryShareScope scope) => [
    scope.agentId,
    scope.sessionId,
    scope.recipient,
  ];

  static String _slot(String agentId, String id) =>
      jsonEncode(['diary', agentId, id]);

  static bool _isCiphertext(String value) =>
      isOxVaultWrapped(value) && value.length > oxVaultPrefix.length;

  Future<Database> _database() async {
    _checkActive();
    final current = _db;
    if (current != null) return current;
    try {
      final path = await _resolveDirectory();
      if (path.isEmpty) throw _storageUnavailable;
      final directory = Directory(path);
      await _ensureDirectory(directory);
      _checkActive();
      return _db ??= _openDatabase(
        File.fromUri(directory.uri.resolve('diary.sqlite3')).path,
      );
    } on OxAgentDiaryException {
      rethrow;
    } catch (_) {
      throw _storageUnavailable;
    }
  }

  static Future<String> _defaultDirectory(String? statePath) async {
    if (Platform.isAndroid) {
      return await _storage.invokeMethod<String>('getAgentDiaryDirectory') ??
          '';
    }
    if (Platform.isLinux && statePath != null && statePath.isNotEmpty) {
      return '$statePath.agent-diary';
    }
    throw _storageUnavailable;
  }

  static Future<bool> _nativeCanAuthenticate() async =>
      Platform.isAndroid &&
      await _authentication.invokeMethod<bool>('canAuthenticate') == true;

  static Future<bool> _nativeAuthenticate() async =>
      Platform.isAndroid &&
      await _authentication.invokeMethod<bool>('authenticate') == true;

  static Future<void> _ensureDirectory(Directory directory) async {
    if (await directory.exists()) return;
    final parent = await directory.parent.create(recursive: true);
    // 保留临时目录的用户私有权限。
    final staging = await parent.createTemp('.agent-diary-');
    try {
      await staging.rename(directory.path);
    } on FileSystemException {
      if (!await directory.exists()) rethrow;
    } finally {
      if (await staging.exists()) await staging.delete();
    }
  }

  static Database _openDatabase(String path) {
    final db = sqlite3.open(path);
    try {
      db.execute('PRAGMA busy_timeout=1500');
      db.execute('PRAGMA synchronous=FULL');
      db.execute('PRAGMA secure_delete=ON');
      db.execute('PRAGMA foreign_keys=ON');
      if (db.userVersion < 3) {
        _transaction(db, () {
          if (db.userVersion == 0) {
            db.execute('''
              CREATE TABLE diary_entries(
                agent_id TEXT NOT NULL,
                entry_id TEXT NOT NULL,
                created_at_ms INTEGER NOT NULL,
                ciphertext TEXT,
                PRIMARY KEY(agent_id, entry_id)
              ) STRICT;
              CREATE INDEX diary_recent ON diary_entries(agent_id, created_at_ms DESC)
                WHERE ciphertext IS NOT NULL;
              CREATE TABLE diary_protection(
                agent_id TEXT PRIMARY KEY NOT NULL,
                enabled INTEGER NOT NULL CHECK(enabled IN (0, 1)),
                revision INTEGER NOT NULL CHECK(revision > 0)
              ) STRICT;
            ''');
            db.userVersion = 1;
          }
          if (db.userVersion == 1) {
            db.execute('''
              CREATE TABLE diary_shares(
                grant_id INTEGER PRIMARY KEY AUTOINCREMENT,
                agent_id TEXT NOT NULL,
                entry_id TEXT NOT NULL,
                session_id TEXT NOT NULL,
                recipient TEXT NOT NULL
                  CHECK(length(recipient)=64 AND recipient NOT GLOB '*[^0-9a-fA-F]*'),
                UNIQUE(agent_id, entry_id, session_id, recipient),
                FOREIGN KEY(agent_id, entry_id)
                  REFERENCES diary_entries(agent_id, entry_id) ON DELETE CASCADE
              ) STRICT;
              CREATE INDEX diary_shares_scope
                ON diary_shares(agent_id, session_id, recipient, grant_id DESC);
            ''');
            db.userVersion = 2;
          }
          if (db.userVersion == 2) {
            db.execute('''
              ALTER TABLE diary_entries ADD COLUMN private_to_agent INTEGER
                NOT NULL DEFAULT 0 CHECK(private_to_agent IN (0, 1))
            ''');
            db.userVersion = 3;
          }
        });
      }
      if (db.userVersion != 3) {
        throw const OxAgentDiaryException('此版本无法读取本机日记存储。');
      }
      return db;
    } catch (_) {
      db.close();
      rethrow;
    }
  }

  static T _sql<T>(T Function() action) {
    try {
      return action();
    } on SqliteException {
      throw _storageUnavailable;
    }
  }

  static T _transaction<T>(
    Database db,
    T Function() action, {
    bool write = true,
  }) {
    db.execute(write ? 'BEGIN IMMEDIATE' : 'BEGIN');
    try {
      final result = action();
      db.execute('COMMIT');
      return result;
    } finally {
      if (!db.autocommit) db.execute('ROLLBACK');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _db?.close();
    _db = null;
    super.dispose();
  }
}
