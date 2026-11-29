part of 'ox_operit_prompt_grants.dart';

/// 原版思考引导的布尔设置绑定到本次系统提示词授权和会话。
class OxOperitThinkingGuidanceSession {
  OxOperitThinkingGuidanceSession._(this._grants, this._compose, this._chatId)
    : _token = _read(_grants, [_compose.token, _chatId]);

  static const environmentKey = 'OPERIT_THINKING_GUIDANCE_ENABLED';
  static const composeHook = (
    family: OxOperitPromptFamily.compose,
    id: 'thinking_guidance_prompt',
  );
  static const _where = 'compose_token=? AND session=?';

  // Operit 7a39941bad80209973c535046a18195c5da9e647/examples/thinking_guidance.
  // 此主入口只访问自己的布尔设置，清单省略了对应的 env 声明。
  static bool matchesMain(
    OxInstalledOperitPackage installed,
    String entry,
    String source,
  ) =>
      _matchesPackage(installed) &&
      entry == 'dist/main.js' &&
      sha256.convert(utf8.encode(source)).toString() ==
          '80ac2469b1a18f4dbb01965a2e69025232540c8c3a8d5907142eaa8bfa4a36db';

  static bool _matchesPackage(OxInstalledOperitPackage installed) =>
      installed.package.id == 'com.operit.thinking_guidance' &&
      installed.package.version == '1.0.0' &&
      installed.package.environment.isEmpty &&
      installed.package.tools.isEmpty;

  final OxOperitPromptGrants _grants;
  final OxOperitPromptGrant _compose;
  final String _chatId;
  final String? _token;
  List<String> get _identity => [_compose.token, _chatId];

  bool get enabled => _token != null;
  bool seeds(OxOperitPromptGrant grant) => grant.token == _compose.token;

  static String? _read(OxOperitPromptGrants grants, List<String> identity) {
    if (!grants._file.existsSync()) return null;
    final db = sqlite3.open(grants._file.path, mode: OpenMode.readOnly);
    try {
      db.execute('PRAGMA busy_timeout=1000');
      db.execute('BEGIN');
      if (db.userVersion < 4) return null;
      return db
              .select(
                'SELECT token FROM thinking_guidance_session WHERE $_where',
                identity,
              )
              .firstOrNull?['token']
          as String?;
    } finally {
      db.close();
    }
  }

  void checkCurrent() {
    if (!_grants.isCurrent(_compose) || _token != _read(_grants, _identity)) {
      throw const FormatException('思考引导设置或授权已更改，请重试。');
    }
  }

  void toggle() {
    final db = sqlite3.open(_grants._file.path);
    try {
      db.execute('PRAGMA busy_timeout=1000');
      db.execute('BEGIN IMMEDIATE');
      checkCurrent();
      OxOperitPromptGrants._migrate(db);
      if (enabled) {
        db.execute(
          'DELETE FROM thinking_guidance_session WHERE $_where',
          _identity,
        );
      } else {
        db.execute('INSERT INTO thinking_guidance_session VALUES(?,?,?)', [
          ..._identity,
          OxOperitPromptGrants._newToken(),
        ]);
      }
      db.execute('COMMIT');
    } finally {
      db.close();
    }
    _grants._notifyChanged();
  }
}

extension OxOperitThinkingGuidanceGrants on OxOperitPromptGrants {
  OxOperitThinkingGuidanceSession? thinkingGuidanceSession(
    String chatId,
    Iterable<OxOperitPromptGrant> authorized,
  ) {
    if (chatId.trim().isEmpty) return null;
    for (final compose in authorized) {
      if (compose.hook != OxOperitThinkingGuidanceSession.composeHook) continue;
      final installed = _packages.find(compose.packageKey);
      if (installed != null &&
          compose._matches(installed) &&
          OxOperitThinkingGuidanceSession._matchesPackage(installed)) {
        return OxOperitThinkingGuidanceSession._(this, compose, chatId);
      }
    }
    return null;
  }
}
