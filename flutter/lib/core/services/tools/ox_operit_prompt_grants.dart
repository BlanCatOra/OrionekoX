import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_family.dart';
import 'package:orionekox/core/services/tools/ox_operit_prompt_receipt.dart';
import 'package:sqlite3/sqlite3.dart';

part 'ox_operit_plan_session.dart';
part 'ox_operit_thinking_guidance.dart';

/// 用户给一个 Agent 和一次包安装授予的单个预处理权限。
class OxOperitPromptGrant {
  OxOperitPromptGrant._(Row row)
    : agentId = row['agent'] as String,
      packageKey = row['package_key'] as String,
      installation = row['installation'] as String,
      sourceDigest = row['digest'] as String,
      family = OxOperitPromptFamily.values.byName(row['family'] as String),
      hookId = row['hook'] as String,
      token = row['token'] as String;

  final String agentId, packageKey, installation, sourceDigest, hookId, token;
  final OxOperitPromptFamily family;
  OxOperitPromptHookId get hook => (family: family, id: hookId);

  bool _matches(OxInstalledOperitPackage? current) =>
      current != null &&
      current.installation == installation &&
      current.sourceDigest == sourceDigest;
}

/// 授权只属于本机的应用资料。没有授权时，聊天只检查文件是否存在。
class OxOperitPromptGrants extends ChangeNotifier {
  OxOperitPromptGrants(String statePath)
    : _file = File('$statePath.operit-prompt.sqlite3'),
      _packages = OxOperitPackageStore(statePath: statePath);

  final File _file;
  final OxOperitPackageStore _packages;

  void _notifyChanged() => notifyListeners();

  static const _identity =
      'agent=? AND package_key=? AND installation=? AND digest=?';
  static const _hookIdentity = '$_identity AND family=? AND hook=?';
  static const _schema = '''
    CREATE TABLE prompt_grant(
      agent TEXT NOT NULL, package_key TEXT NOT NULL, installation TEXT NOT NULL,
      digest TEXT NOT NULL, family TEXT NOT NULL, hook TEXT NOT NULL,
      token TEXT NOT NULL,
      PRIMARY KEY(agent, package_key, installation, digest, family, hook)
    ) WITHOUT ROWID''';

  List<OxOperitPromptGrant> _read(String where, List<Object?> values) {
    if (!_file.existsSync()) return const [];
    final db = sqlite3.open(_file.path, mode: OpenMode.readOnly);
    try {
      db.execute('PRAGMA busy_timeout=1000');
      db.execute('BEGIN');
      // 首次授权可能刚创建数据库文件，建表的事务尚未提交。
      final version = db.userVersion;
      if (version == 0) return const [];
      final table = switch (version) {
        1 => "(SELECT *, 'finalize' AS family FROM prompt_grant)",
        2 || 3 || 4 => 'prompt_grant',
        _ => throw const FormatException('此版本无法读取对话预处理授权。'),
      };
      return [
        for (final row in db.select(
          'SELECT * FROM $table WHERE $where ORDER BY package_key,family,hook',
          values,
        ))
          OxOperitPromptGrant._(row),
      ];
    } finally {
      db.close();
    }
  }

  /// 仅查询已授权的包，并核对当前安装。安装或索引列表无需全目录扫描。
  List<OxOperitPromptGrant> forAgent(
    String agentId, {
    bool? prompt,
    OxOperitPromptFamily? family,
  }) => _currentInstallations(
    _read(
      family != null
          ? 'agent=? AND family=?'
          : switch (prompt) {
              true => 'agent=? AND family!=?',
              false => 'agent=? AND family=?',
              null => 'agent=?',
            },
      [
        agentId,
        if (family != null || prompt != null)
          (family ?? OxOperitPromptFamily.toolLifecycle).name,
      ],
    ),
  );

  List<OxOperitPromptGrant> forChat(String agentId) =>
      _forFamilies(agentId, (family) => family.isChatPrompt);

  List<OxOperitPromptGrant> forEstimate(String agentId) =>
      _forFamilies(agentId, (family) => family.isEstimate);

  List<OxOperitPromptGrant> _forFamilies(
    String agentId,
    bool Function(OxOperitPromptFamily) includes,
  ) {
    final families = OxOperitPromptFamily.values.where(includes).toList();
    final parameters = List.filled(families.length, '?').join(',');
    return _currentInstallations(
      _read('agent=? AND family IN ($parameters)', [
        agentId,
        for (final family in families) family.name,
      ]),
    );
  }

  List<OxOperitPromptGrant> _currentInstallations(
    List<OxOperitPromptGrant> candidates,
  ) {
    final installed = <String, OxInstalledOperitPackage?>{};
    return [
      for (final grant in candidates)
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
      _read('$_hookIdentity AND token=?', [
        grant.agentId,
        grant.packageKey,
        grant.installation,
        grant.sourceDigest,
        grant.family.name,
        grant.hookId,
        grant.token,
      ]).isNotEmpty &&
      grant._matches(_packages.find(grant.packageKey));

  void setEnabled(
    String agentId,
    OxInstalledOperitPackage installed,
    String hookId, {
    required bool enabled,
    OxOperitPromptFamily family = OxOperitPromptFamily.finalize,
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
    var changed = false;
    try {
      db.execute('PRAGMA busy_timeout=1000');
      db.execute('BEGIN IMMEDIATE');
      _migrate(db);
      final identity = [
        agentId,
        installed.key,
        installed.installation,
        installed.sourceDigest,
        family.name,
        hookId,
      ];
      if (enabled) {
        _packages.currentInstallation(installed);
        db.execute(
          'INSERT OR IGNORE INTO prompt_grant(agent,package_key,installation,digest,family,hook,token) VALUES(?,?,?,?,?,?,?)',
          [...identity, _newToken()],
        );
      } else if (expectedToken == null) {
        db.execute('DELETE FROM prompt_grant WHERE $_hookIdentity', identity);
      } else {
        db.execute(
          'DELETE FROM prompt_grant WHERE $_hookIdentity AND token=?',
          [...identity, expectedToken],
        );
        if (db.updatedRows == 0 &&
            db
                .select(
                  'SELECT 1 FROM prompt_grant WHERE $_hookIdentity',
                  identity,
                )
                .isNotEmpty) {
          throw const FormatException('授权已更改，请查看当前选择后重试。');
        }
      }
      changed = db.updatedRows != 0;
      db.execute('COMMIT');
    } finally {
      db.close(); // 未完成的写事务由 SQLite 回滚。
    }
    if (changed) _notifyChanged();
  }

  static String _newToken() {
    final random = Random.secure();
    return base64Url.encode(List.generate(24, (_) => random.nextInt(256)));
  }

  static void _migrate(Database db) {
    switch (db.userVersion) {
      case 0:
        db.execute(_schema);
      case 1:
        db.execute('ALTER TABLE prompt_grant RENAME TO prompt_grant_v1');
        db.execute(_schema);
        db.execute('''
          INSERT INTO prompt_grant (agent,package_key,installation,digest,family,hook,token)
          SELECT agent,package_key,installation,digest,'finalize',hook,token FROM prompt_grant_v1
        ''');
        db.execute('DROP TABLE prompt_grant_v1');
      case 2 || 3:
        break;
      case 4:
        return;
      default:
        throw const FormatException('此版本无法写入对话预处理授权。');
    }
    if (db.userVersion < 3) {
      db.execute('''
        CREATE TABLE plan_session(
          compose_token TEXT NOT NULL, catalog_token TEXT NOT NULL,
          session TEXT NOT NULL, token TEXT NOT NULL,
          PRIMARY KEY(compose_token, catalog_token, session)
        ) WITHOUT ROWID
      ''');
      db.execute('''
        CREATE TRIGGER clear_plan_session AFTER DELETE ON prompt_grant BEGIN
          DELETE FROM plan_session WHERE compose_token=OLD.token OR catalog_token=OLD.token;
        END
      ''');
    }
    db.execute('''
      CREATE TABLE thinking_guidance_session(
        compose_token TEXT NOT NULL, session TEXT NOT NULL, token TEXT NOT NULL,
        PRIMARY KEY(compose_token, session)
      ) WITHOUT ROWID
    ''');
    db.execute('''
      CREATE TRIGGER clear_thinking_guidance_session AFTER DELETE ON prompt_grant BEGIN
        DELETE FROM thinking_guidance_session WHERE compose_token=OLD.token;
      END
    ''');
    db.userVersion = 4;
  }
}
