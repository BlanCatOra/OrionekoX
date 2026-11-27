import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:sqlite3/sqlite3.dart';

/// 用户给一个 Agent 和一次包安装授予的单个预处理权限。
class OxOperitPromptGrant {
  OxOperitPromptGrant._(Row row)
    : agentId = row['agent'] as String,
      packageKey = row['package_key'] as String,
      installation = row['installation'] as String,
      sourceDigest = row['digest'] as String,
      hookId = row['hook'] as String,
      token = row['token'] as String;

  final String agentId, packageKey, installation, sourceDigest, hookId, token;

  bool _matches(OxInstalledOperitPackage? current) =>
      current != null &&
      current.installation == installation &&
      current.sourceDigest == sourceDigest;
}

/// 授权只属于本机的应用资料。没有授权时，聊天只检查文件是否存在。
class OxOperitPromptGrants {
  OxOperitPromptGrants(String statePath)
    : _file = File('$statePath.operit-prompt.sqlite3'),
      _packages = OxOperitPackageStore(statePath: statePath);

  final File _file;
  final OxOperitPackageStore _packages;

  static const _identity =
      'agent=? AND package_key=? AND installation=? AND digest=?';
  static const _schema = '''
    CREATE TABLE IF NOT EXISTS prompt_grant(
      agent TEXT NOT NULL, package_key TEXT NOT NULL, installation TEXT NOT NULL,
      digest TEXT NOT NULL, hook TEXT NOT NULL, token TEXT NOT NULL,
      PRIMARY KEY(agent, package_key, installation, digest, hook)
    ) WITHOUT ROWID''';

  List<OxOperitPromptGrant> _read(String where, List<Object?> values) {
    if (!_file.existsSync()) return const [];
    final db = sqlite3.open(_file.path, mode: OpenMode.readOnly);
    try {
      db.execute('PRAGMA busy_timeout=1000');
      // 首次授权可能刚创建数据库文件，建表的事务尚未提交。
      if (db.userVersion == 0) return const [];
      if (db.userVersion != 1) throw const FormatException('此版本无法读取对话预处理授权。');
      return [
        for (final row in db.select(
          'SELECT * FROM prompt_grant WHERE $where ORDER BY package_key,hook',
          values,
        ))
          OxOperitPromptGrant._(row),
      ];
    } finally {
      db.close();
    }
  }

  /// 仅查询已授权的包，并核对当前安装。安装或索引列表无需全目录扫描。
  List<OxOperitPromptGrant> forAgent(String agentId) {
    final installed = <String, OxInstalledOperitPackage?>{};
    return [
      for (final grant in _read('agent=?', [agentId]))
        if (grant._matches(
          installed.putIfAbsent(
            grant.packageKey,
            () => _packages.find(grant.packageKey),
          ),
        ))
          grant,
    ];
  }

  /// 管理页可以在脚本缺失或发现失败时按原安装撤销授权。
  List<OxOperitPromptGrant> forInstallation(
    String agentId,
    OxInstalledOperitPackage installed,
  ) => _read(_identity, [
    agentId,
    installed.key,
    installed.installation,
    installed.sourceDigest,
  ]);

  /// 跨越异步边界后重新核对，撤销后重新启用会得到另一份授权。
  bool isCurrent(OxOperitPromptGrant grant) =>
      _read('$_identity AND hook=? AND token=?', [
        grant.agentId,
        grant.packageKey,
        grant.installation,
        grant.sourceDigest,
        grant.hookId,
        grant.token,
      ]).isNotEmpty &&
      grant._matches(_packages.find(grant.packageKey));

  void setEnabled(
    String agentId,
    OxInstalledOperitPackage installed,
    String hookId, {
    required bool enabled,
    String? expectedToken,
  }) {
    if (agentId.trim().isEmpty || hookId.trim().isEmpty) {
      throw const FormatException('请先选择 Agent 和预处理项。');
    }
    if (enabled) {
      _packages.currentInstallation(installed);
      _file.parent.createSync(recursive: true);
    } else if (!_file.existsSync()) {
      return;
    }
    final db = sqlite3.open(_file.path);
    try {
      db.execute('PRAGMA busy_timeout=1000');
      db.execute('BEGIN IMMEDIATE');
      if (db.userVersion == 0) {
        db.execute(_schema);
        db.userVersion = 1;
      } else if (db.userVersion != 1) {
        throw const FormatException('此版本无法写入对话预处理授权。');
      }
      final identity = [
        agentId,
        installed.key,
        installed.installation,
        installed.sourceDigest,
        hookId,
      ];
      if (enabled) {
        _packages.currentInstallation(installed);
        final random = Random.secure();
        final token = base64Url.encode(
          List.generate(24, (_) => random.nextInt(256)),
        );
        db.execute(
          'INSERT OR IGNORE INTO prompt_grant(agent,package_key,installation,digest,hook,token) VALUES(?,?,?,?,?,?)',
          [...identity, token],
        );
      } else if (expectedToken == null) {
        db.execute(
          'DELETE FROM prompt_grant WHERE $_identity AND hook=?',
          identity,
        );
      } else {
        db.execute(
          'DELETE FROM prompt_grant WHERE $_identity AND hook=? AND token=?',
          [...identity, expectedToken],
        );
        if (db.updatedRows == 0 &&
            db
                .select(
                  'SELECT 1 FROM prompt_grant WHERE $_identity AND hook=?',
                  identity,
                )
                .isNotEmpty) {
          throw const FormatException('授权已更改，请查看当前选择后重试。');
        }
      }
      db.execute('COMMIT');
    } finally {
      db.close(); // 未完成的写事务由 SQLite 回滚。
    }
  }
}
