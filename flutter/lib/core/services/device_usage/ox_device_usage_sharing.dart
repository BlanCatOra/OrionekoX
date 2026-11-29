import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sqlite3/sqlite3.dart';

import 'ox_device_usage_platform.dart';

const oxDeviceUsageToolName = 'device_usage_today';

class OxDeviceUsageException implements Exception {
  const OxDeviceUsageException(this.message);

  final String message;
}

class OxDeviceUsageRead {
  const OxDeviceUsageRead._(this.agentId, this._revision, this.summary);

  final String agentId;
  final int _revision;
  final Map<String, Object> summary;
}

typedef _Selection = ({Set<String> apps, int revision});

/// 按 Agent 记录本机应用选择和最近读取时间。时长只用于当轮对话。
class OxDeviceUsageSharing {
  OxDeviceUsageSharing({
    this.platform = const OxDeviceUsagePlatform(),
    required this.isAgentActive,
    Future<String?> Function()? resolveDirectory,
    DateTime Function()? clock,
  }) : _resolveDirectory = resolveDirectory ?? _platformDirectory,
       _clock = clock ?? DateTime.now;

  final OxDeviceUsagePlatform platform;
  final bool Function(String) isAgentActive;
  final Future<String?> Function() _resolveDirectory;
  final DateTime Function() _clock;
  static const _storage = MethodChannel('orionekox/storage');
  static const _changed = OxDeviceUsageException('设备使用分享已更改，请重新确认。');
  static const _unavailable = OxDeviceUsageException('本机设备使用设置暂不可用。');
  Database? _db;
  Future<Database>? _opening;
  bool _closed = false;

  /// 聊天启动时读取本机授权。平台通道不可用时不提供工具。
  Future<void> prepare() async {
    try {
      await _database();
    } on OxDeviceUsageException {
      return;
    }
  }

  bool hasSelection(String agentId) {
    final db = _db;
    if (_closed || db == null || !isAgentActive(agentId)) return false;
    try {
      return _selection(db, agentId).apps.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<Set<String>> selection(String agentId) async {
    final db = await _database();
    _checkAgent(agentId);
    return _selection(db, agentId).apps;
  }

  Future<void> saveSelection(String agentId, Set<String> selected) async {
    final apps = Set<String>.unmodifiable(selected);
    final db = await _database();
    _checkAgent(agentId);
    final before = _selection(db, agentId);
    if (setEquals(before.apps, apps)) return;
    if (apps.length > OxDeviceUsagePlatform.maxSelectedApps) {
      throw const OxDeviceUsageException('选择的应用过多。');
    }
    final added = apps.difference(before.apps);
    if (added.isNotEmpty) {
      final installed = await platform.listApps();
      _checkAgent(agentId);
      if (installed.status != OxDeviceUsageStatus.available ||
          !installed.apps
              .map((app) => app.packageName)
              .toSet()
              .containsAll(added)) {
        throw const OxDeviceUsageException('无法核对选择的应用，请重新查看使用情况访问权限。');
      }
    }
    if (_selection(db, agentId).revision != before.revision) throw _changed;
    db.execute(
      '''
      INSERT INTO device_usage_sharing (agent, apps, revision)
      VALUES (?, ?, ?)
      ON CONFLICT(agent) DO UPDATE SET apps = excluded.apps, revision = excluded.revision
    ''',
      [agentId, jsonEncode(apps.toList()..sort()), before.revision + 1],
    );
  }

  Future<DateTime?> lastRead(String agentId) async {
    final db = await _database();
    _checkAgent(agentId);
    final row = db.select(
      'SELECT last_read_ms FROM device_usage_sharing WHERE agent = ?',
      [agentId],
    ).firstOrNull;
    final time = row?['last_read_ms'] as int?;
    return time == null ? null : DateTime.fromMillisecondsSinceEpoch(time);
  }

  Future<void> clearReadHistory(String agentId) async {
    final db = await _database();
    _checkAgent(agentId);
    db.execute(
      'UPDATE device_usage_sharing SET last_read_ms = NULL WHERE agent = ?',
      [agentId],
    );
  }

  Future<OxDeviceUsageRead> readToday(
    String agentId,
    void Function() checkCall,
  ) async {
    final db = await _database();
    checkCall();
    _checkAgent(agentId);
    final grant = _selection(db, agentId);
    if (grant.apps.isEmpty) {
      throw const OxDeviceUsageException('请在 Agent 详情中选择要分享使用时长的应用。');
    }

    void checkGrant() {
      checkCall();
      _checkAgent(agentId);
      if (_selection(db, agentId).revision != grant.revision) throw _changed;
    }

    final installed = await platform.listApps();
    checkGrant();
    _checkStatus(installed.status);
    final labels = {
      for (final app in installed.apps)
        if (grant.apps.contains(app.packageName)) app.packageName: app.label,
    };
    if (labels.isEmpty) {
      throw const OxDeviceUsageException('所选应用已不可用，请重新选择。');
    }
    final today = await platform.queryToday(labels.keys);
    checkGrant();
    _checkStatus(today.status);
    final day = today.windowStart?.toLocal();
    if (day == null) throw _unavailable;
    final summary = {
      'date': day.toIso8601String().split('T').first,
      'apps': [
        for (final entry in labels.entries)
          {
            'label': entry.value,
            'foreground_seconds':
                today.foregroundByPackage[entry.key]?.inSeconds ?? 0,
          },
      ],
    };
    db.execute(
      'UPDATE device_usage_sharing SET last_read_ms = ? WHERE agent = ?',
      [_clock().millisecondsSinceEpoch, agentId],
    );
    return OxDeviceUsageRead._(agentId, grant.revision, summary);
  }

  Future<void> checkSystemPermission() async =>
      _checkStatus(await platform.status());

  bool canShare(OxDeviceUsageRead read) =>
      hasSelection(read.agentId) &&
      _selection(_db!, read.agentId).revision == read._revision;

  void close() {
    if (_closed) return;
    _closed = true;
    _db?.close();
    _db = null;
  }

  Future<Database> _database() {
    if (_closed) throw _unavailable;
    if (_db case final db?) return Future.value(db);
    return _opening ??= _open().whenComplete(() => _opening = null);
  }

  Future<Database> _open() async {
    Database? db;
    try {
      final path = await _resolveDirectory();
      if (_closed || path == null || path.isEmpty) throw _unavailable;
      final directory = await Directory(path).create(recursive: true);
      if (_closed) throw _unavailable;
      db = sqlite3.open(
        File.fromUri(directory.uri.resolve('sharing.sqlite3')).path,
      );
      db.execute('''
        CREATE TABLE IF NOT EXISTS device_usage_sharing (
          agent TEXT PRIMARY KEY,
          apps TEXT NOT NULL,
          revision INTEGER NOT NULL,
          last_read_ms INTEGER
        )
      ''');
      return _db = db;
    } catch (_) {
      db?.close();
      throw _unavailable;
    }
  }

  _Selection _selection(Database db, String agentId) {
    final row = db.select(
      'SELECT apps, revision FROM device_usage_sharing WHERE agent = ?',
      [agentId],
    ).firstOrNull;
    if (row == null) return (apps: const {}, revision: 0);
    final raw = jsonDecode(row['apps'] as String);
    if (raw is! List || raw.any((item) => item is! String)) throw _unavailable;
    return (
      apps: Set<String>.unmodifiable(raw.cast<String>()),
      revision: row['revision'] as int,
    );
  }

  void _checkAgent(String agentId) {
    if (_closed || !isAgentActive(agentId)) throw _changed;
  }

  static void _checkStatus(OxDeviceUsageStatus status) {
    switch (status) {
      case OxDeviceUsageStatus.available:
        return;
      case OxDeviceUsageStatus.permissionRequired:
        throw const OxDeviceUsageException('请在 Android 设置中开启使用情况访问。');
      case OxDeviceUsageStatus.userLocked:
        throw const OxDeviceUsageException('请解锁设备后再读取使用时长。');
      case OxDeviceUsageStatus.unsupported:
      case OxDeviceUsageStatus.unavailable:
        throw const OxDeviceUsageException('此设备当前无法读取使用时长。');
    }
  }

  static Future<String?> _platformDirectory() => Platform.isAndroid
      ? _storage.invokeMethod<String>('getDeviceUsageDirectory')
      : Future.value(null);
}
