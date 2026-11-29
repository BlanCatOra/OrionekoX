part of 'ox_operit_prompt_grants.dart';

/// 对应计划模式当前会话与安装的授权，撤回任一回调即撤回会话开关。
class OxOperitPlanSession {
  OxOperitPlanSession._(
    this._grants,
    this._compose,
    this._catalog,
    this._chatId,
  ) : _token = _read(_grants, [_compose.token, _catalog.token, _chatId]);

  static const packageId = 'com.operit.plan_mode_bundle';
  static const composeHook = (
    family: OxOperitPromptFamily.compose,
    id: 'plan_mode_prompt',
  );
  static const catalogHook = (
    family: OxOperitPromptFamily.toolCompose,
    id: 'plan_mode_tool_prompt',
  );
  static const estimateHook = (
    family: OxOperitPromptFamily.estimateFinalize,
    id: 'plan_mode_prompt_estimate_finalize',
  );
  static const requiredHooks = [composeHook, catalogHook];
  static const restrictedTools = {
    'apply_file',
    'create_file',
    'edit_file',
    'delete_file',
    'workspace_write',
    'shell_exec',
  };

  static bool supports(OxInstalledOperitPackage installed) =>
      installed.package.id == packageId && installed.package.version == '0.1.0';

  static bool canPreview(
    OxInstalledOperitPackage installed,
    Iterable<OxOperitPromptHookId> hooks,
  ) => supports(installed) && requiredHooks.every(hooks.contains);

  final OxOperitPromptGrants _grants;
  final OxOperitPromptGrant _compose, _catalog;
  final String _chatId;
  final String? _token;

  static const _where = 'compose_token=? AND catalog_token=? AND session=?';
  List<String> get _identity => [_compose.token, _catalog.token, _chatId];

  bool get enabled => _token != null;
  Set<String> get excludedTools => enabled ? restrictedTools : const {};
  late final String? requestFingerprint = _token == null
      ? null
      : sha256.convert(utf8.encode(_token)).toString();

  bool ownsRequest(OxOperitPromptReceipt? receipt) =>
      enabled && requestFingerprint == receipt?.planModeFingerprint;

  bool seeds(OxOperitPromptGrant grant) =>
      enabled &&
      (grant.token == _compose.token || grant.token == _catalog.token);

  bool seedsEstimate(OxOperitPromptGrant grant) =>
      enabled &&
      grant.hook == estimateHook &&
      grant.agentId == _compose.agentId &&
      grant.packageKey == _compose.packageKey &&
      grant.installation == _compose.installation &&
      grant.sourceDigest == _compose.sourceDigest;

  static String? _read(OxOperitPromptGrants grants, List<String> identity) {
    if (!grants._file.existsSync()) return null;
    final db = sqlite3.open(grants._file.path, mode: OpenMode.readOnly);
    try {
      db.execute('PRAGMA busy_timeout=1000');
      db.execute('BEGIN');
      if (db.userVersion < 3) return null;
      return db
              .select('SELECT token FROM plan_session WHERE $_where', identity)
              .firstOrNull?['token']
          as String?;
    } finally {
      db.close();
    }
  }

  void checkCurrent() {
    if (!_grants.isCurrent(_compose) ||
        !_grants.isCurrent(_catalog) ||
        _token != _read(_grants, _identity)) {
      throw const FormatException('计划提示设置已更改，请重试。');
    }
  }

  void setEnabled(bool value) => _write(value);

  /// 聊天轮次落盘失败时回滚会话开关。
  bool disableForImplementation(bool Function() saveTurn) {
    if (!enabled) throw const FormatException('此会话的计划提示已关闭。');
    return _write(false, saveTurn: saveTurn);
  }

  bool _write(bool value, {bool Function()? saveTurn}) {
    final db = sqlite3.open(_grants._file.path);
    try {
      db.execute('PRAGMA busy_timeout=1000');
      db.execute('BEGIN IMMEDIATE');
      checkCurrent();
      OxOperitPromptGrants._migrate(db);
      if (value != enabled) {
        if (value) {
          db.execute('INSERT INTO plan_session VALUES(?,?,?,?)', [
            ..._identity,
            OxOperitPromptGrants._newToken(),
          ]);
        } else {
          db.execute('DELETE FROM plan_session WHERE $_where', _identity);
        }
      }
      if (saveTurn?.call() == false) return false;
      db.execute('COMMIT');
    } finally {
      db.close();
    }
    if (value != enabled) _grants._notifyChanged();
    return true;
  }
}

extension OxOperitPlanGrants on OxOperitPromptGrants {
  OxOperitPlanSession? planSession(
    String chatId,
    List<OxOperitPromptGrant> authorized,
  ) {
    if (chatId.trim().isEmpty) return null;
    for (final compose in authorized.where(
      (g) => g.hook == OxOperitPlanSession.composeHook,
    )) {
      final installed = _packages.find(compose.packageKey);
      if (installed == null ||
          !OxOperitPlanSession.supports(installed) ||
          !compose._matches(installed)) {
        continue;
      }
      final catalog = authorized
          .where(
            (g) =>
                g.agentId == compose.agentId &&
                g.packageKey == compose.packageKey &&
                g.hook == OxOperitPlanSession.catalogHook &&
                g._matches(installed),
          )
          .firstOrNull;
      if (catalog != null) {
        return OxOperitPlanSession._(this, compose, catalog, chatId);
      }
    }
    return null;
  }
}
