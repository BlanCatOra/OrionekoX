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
  });

  final String id;
  final String title;
  final String markdown;
  final int createdAtMs;
}

class OxAgentDiaryReceipt {
  const OxAgentDiaryReceipt({
    required this.id,
    required this.createdAtMs,
    required this.removed,
  });

  final String id;
  final int createdAtMs;
  final bool removed;
}

@immutable
class OxAgentDiaryEntryStamp {
  const OxAgentDiaryEntryStamp({required this.id, required this.createdAtMs});

  final String id;
  final int createdAtMs;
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

/// 一次日记预览的读取与删除权限。关闭页面时调用 [close]。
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

  void close() => _closed = true;
}

/// 本机 Agent 日记。标题与正文由系统密钥加密，访问只在预览期间有效。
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

  final OxVaultClient _vault;
  final Future<String> Function() _resolveDirectory;
  final Future<bool> Function() _canAuthenticate;
  final Future<bool> Function() _authenticate;
  Database? _db;
  bool _disposed = false;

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
          SELECT entry_id, created_at_ms FROM diary_entries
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
        INSERT INTO diary_entries(agent_id, entry_id, created_at_ms, ciphertext)
        VALUES (?, ?, ?, ?) ON CONFLICT(agent_id, entry_id) DO NOTHING
      ''',
          [agentId, id, createdAtMs, ciphertext],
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

  Future<List<OxAgentDiaryEntry>> _list(
    OxAgentDiaryAccess access, {
    required int limit,
    String? entryId,
    ({int startMs, int endMs})? day,
  }) async {
    if (limit < 0) throw const OxAgentDiaryException('日记数量必须大于或等于零。');
    if (entryId != null) _checkId(entryId);
    final agentId = access._agentId;
    final rows = _duringAccess(
      access,
      (db) => db.select(
        '''
      SELECT entry_id, created_at_ms, ciphertext FROM diary_entries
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

    final ciphertexts = <String, String>{};
    for (final row in rows) {
      final ciphertext = row['ciphertext'] as String;
      if (!_isCiphertext(ciphertext)) throw _invalidEntry;
      ciphertexts[_slot(agentId, row['entry_id'] as String)] = ciphertext;
    }
    final Map<String, OxUnwrapItem> plaintexts;
    try {
      plaintexts = await _vault.unwrapBatch(ciphertexts);
    } catch (_) {
      throw const OxAgentDiaryException('无法解密日记，请检查本机密钥后重试。');
    }

    // 解密结束后复核会话与记录，避免返回在此期间撤销访问或删除的内容。
    return _duringAccess(access, (db) {
      final entries = <OxAgentDiaryEntry>[];
      for (final row in rows) {
        final id = row['entry_id'] as String;
        final slot = _slot(agentId, id);
        final current = db.select(
          '''
          SELECT 1 FROM diary_entries WHERE agent_id=? AND entry_id=? AND created_at_ms=? AND ciphertext=?
        ''',
          [agentId, id, row['created_at_ms'], ciphertexts[slot]],
        );
        if (current.isEmpty) continue;
        entries.add(
          _decode(agentId, id, row['created_at_ms'] as int, plaintexts[slot]),
        );
      }
      return List<OxAgentDiaryEntry>.unmodifiable(entries);
    });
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
      return db.updatedRows != 0;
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
      SELECT created_at_ms, ciphertext IS NULL AS removed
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
  }) {
    final db = _db;
    if (db == null || access._closed) throw _closedPreview;
    return _sql(
      () => _transaction(db, () {
        if (_protection(db, access._agentId) != access._protection) {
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
      if (db.userVersion == 0) {
        _transaction(db, () {
          if (db.userVersion != 0) return;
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
        });
      }
      if (db.userVersion != 1) {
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
