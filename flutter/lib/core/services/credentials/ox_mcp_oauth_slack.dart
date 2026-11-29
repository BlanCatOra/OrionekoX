import '../tools/ox_mcp_connector_presets.dart';
import 'ox_mcp_oauth_models.dart';

class OxMcpSlackOAuth {
  OxMcpSlackOAuth({required this._request, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  static const defaultScopes = [
    'channels:read',
    'channels:history',
    'search:read.public',
  ];
  static const _resource = 'https://mcp.slack.com';
  static final _authorize = Uri.https('slack.com', '/oauth/v2_user/authorize');
  static final _token = Uri.https('slack.com', '/api/oauth.v2.user.access');
  static final _identity = Uri.https('slack.com', '/api/auth.test');
  static final _opaque = RegExp(r'^[\x21-\x7e]{1,8192}$');
  static final _control = RegExp(r'[\x00-\x1f\x7f]');

  final OxMcpOAuthJson _request;
  final DateTime Function() _clock;

  Uri authorizationUri({
    required String clientId,
    required Uri redirectUri,
    required String state,
    String? challenge,
  }) {
    _validateRedirect(redirectUri);
    return _authorize.replace(
      queryParameters: {
        'response_type': 'code',
        'client_id': _credential(clientId, '请输入 Slack App 的 Client ID。'),
        'redirect_uri': redirectUri.toString(),
        'state': _credential(state, 'Slack 授权状态无效，请重新发起授权。'),
        'scope': defaultScopes.join(','),
        'resource': _resource,
        if (challenge != null) ...{
          'code_challenge': _credential(challenge, 'Slack PKCE 校验值无效。'),
          'code_challenge_method': 'S256',
        },
      },
    );
  }

  Future<OxMcpOAuthGrant> exchange({
    required String clientId,
    required String clientSecret,
    required Uri redirectUri,
    required String code,
    String? verifier,
  }) async {
    _validateRedirect(redirectUri);
    final id = _credential(clientId, '请输入 Slack App 的 Client ID。');
    final secret = _credential(clientSecret, '请输入 Slack App 的 Client Secret。');
    final reply = await _request(
      _token,
      form: {
        'grant_type': 'authorization_code',
        'client_id': id,
        'client_secret': secret,
        'redirect_uri': redirectUri.toString(),
        'code': _credential(code, 'Slack 授权码无效，请重新授权。'),
        'resource': _resource,
        if (verifier != null)
          'code_verifier': _credential(verifier, 'Slack PKCE 校验值无效。'),
      },
    );
    if (reply['ok'] != true) throw _error(reply['error']);
    return _readGrant(reply, id, secret, redirectUri);
  }

  Future<OxMcpOAuthGrant> refresh(OxMcpOAuthGrant previous) async {
    if (previous.preset != OxMcpConnectorPreset.slack || !previous.valid) {
      throw const OxMcpOAuthError('Slack 授权记录无效，请重新授权。', reauthorize: true);
    }
    final expires = previous.refreshExpiresAt;
    if (previous.refreshToken.isEmpty ||
        (expires != null && !expires.isAfter(_clock()))) {
      throw const OxMcpOAuthError('Slack 授权需要重新登录。', reauthorize: true);
    }
    final reply = await _request(
      _token,
      form: {
        'grant_type': 'refresh_token',
        'client_id': previous.clientId,
        'client_secret': previous.clientSecret,
        'refresh_token': previous.refreshToken,
        'resource': _resource,
      },
    );
    if (reply['ok'] != true) throw _error(reply['error'], refreshing: true);
    // 只在核对用户及工作区后交付新令牌，旧续期令牌可能已经失效。
    try {
      return await _readGrant(
        reply,
        previous.clientId,
        previous.clientSecret,
        previous.redirectUri!,
        previous: previous,
      );
    } on OxMcpOAuthError catch (error) {
      throw OxMcpOAuthError(error.message, reauthorize: true);
    }
  }

  Future<OxMcpOAuthGrant> _readGrant(
    Map<String, dynamic> reply,
    String clientId,
    String clientSecret,
    Uri redirectUri, {
    OxMcpOAuthGrant? previous,
  }) async {
    final access = _wireString(reply['access_token']);
    final refresh = _wireString(reply['refresh_token']);
    if (access == null ||
        reply['token_type'] != 'user' ||
        (reply['refresh_token'] != null && refresh == null) ||
        (previous != null && refresh == null)) {
      throw const OxMcpOAuthError('Slack 未返回有效的用户令牌。');
    }
    final now = _clock();
    final expiresAt = _expiry(reply['expires_in'], now);
    final refreshExpiresAt = _expiry(reply['refresh_token_expires_in'], now);
    final declaredUser = reply['authed_user'];
    final rawScope =
        (declaredUser is Map ? declaredUser['scope'] : null) ?? reply['scope'];
    final scopes = switch (rawScope) {
      final String value =>
        value
            .split(RegExp(r'[,\s]+'))
            .where((scope) => scope.isNotEmpty)
            .toSet(),
      null => previous?.scopes ?? const <String>[],
      _ => throw const OxMcpOAuthError('Slack 返回的权限信息无效。'),
    };
    final identity = await _request(
      _identity,
      form: const {},
      headers: {'Authorization': 'Bearer $access'},
    );
    if (identity['ok'] != true) {
      throw _error(
        identity['error'],
        refreshing: previous != null,
        verifying: true,
      );
    }
    final user = _wireString(identity['user_id']);
    final team = _wireString(identity['team_id']);
    if (user == null ||
        team == null ||
        identity['bot_id'] != null ||
        !_matchesClaim(declaredUser, user) ||
        !_matchesClaim(reply['team'], team)) {
      throw const OxMcpOAuthError('Slack 未能核对当前用户和工作区。');
    }
    final result = OxMcpOAuthGrant(
      preset: OxMcpConnectorPreset.slack,
      clientId: clientId,
      clientSecret: clientSecret,
      redirectUri: redirectUri,
      accessToken: access,
      refreshToken: refresh ?? '',
      accountId: user,
      accountLabel: _label(identity['user'], user),
      workspaceId: team,
      workspaceLabel: _label(identity['team'], team),
      expiresAt: expiresAt,
      refreshExpiresAt: refreshExpiresAt,
      scopes: List<String>.unmodifiable(scopes),
    );
    if (!result.valid) throw const OxMcpOAuthError('Slack 返回的授权信息无效。');
    if (previous != null && !previous.sameAccount(result)) {
      throw const OxMcpOAuthError('Slack 用户或工作区已改变，请重新授权。', reauthorize: true);
    }
    return result;
  }

  static void _validateRedirect(Uri uri) {
    if (!OxMcpOAuthGrant.validSlackRedirect(uri)) {
      throw const OxMcpOAuthError('请输入已在 Slack App 中登记的 HTTPS 回调地址。');
    }
  }

  static String _credential(String value, String error) {
    final normalized = value.trim();
    if (normalized.length > 512 || !_opaque.hasMatch(normalized)) {
      throw OxMcpOAuthError(error);
    }
    return normalized;
  }

  static String? _wireString(Object? value) =>
      value is String && _opaque.hasMatch(value) ? value : null;

  static bool _matchesClaim(Object? claim, String id) =>
      claim == null ||
      (claim is Map && (!claim.containsKey('id') || claim['id'] == id));

  static String _label(Object? value, String id) {
    if (value is! String) return id;
    final label = value.replaceAll(_control, ' ').trim();
    return label.isNotEmpty && label.length <= 512 ? label : id;
  }

  static DateTime? _expiry(Object? seconds, DateTime received) {
    if (seconds == null) return null;
    final receivedMs = received.millisecondsSinceEpoch;
    if (seconds is! int ||
        seconds <= 0 ||
        seconds > (32503680000000 - receivedMs) ~/ 1000) {
      throw const OxMcpOAuthError('Slack 返回的授权有效期无效。');
    }
    return DateTime.fromMillisecondsSinceEpoch(
      receivedMs + seconds * 1000,
      isUtc: true,
    );
  }

  static OxMcpOAuthError _error(
    Object? code, {
    bool refreshing = false,
    bool verifying = false,
  }) => switch (code) {
    'invalid_refresh_token' ||
    'invalid_grant' ||
    'token_expired' ||
    'token_revoked' ||
    'invalid_auth' ||
    'account_inactive' => const OxMcpOAuthError(
      'Slack 授权已失效，请重新授权。',
      reauthorize: true,
    ),
    'invalid_code' || 'invalid_code_verifier' => const OxMcpOAuthError(
      'Slack 授权码校验失败，请重新授权。',
      reauthorize: true,
    ),
    'invalid_client_id' || 'bad_client_secret' => OxMcpOAuthError(
      'Slack 拒绝了应用凭据，请核对 Client ID 和 Client Secret。',
      reauthorize: refreshing,
    ),
    'bad_redirect_uri' => const OxMcpOAuthError(
      'Slack 拒绝了回调地址，请核对已登记的 HTTPS 地址。',
    ),
    'pkce_not_allowed' => const OxMcpOAuthError('此 Slack App 当前无法使用 PKCE。'),
    'access_denied' ||
    'workspace_denied_app' ||
    'app_not_admin_approved' => const OxMcpOAuthError('Slack 拒绝了此应用的访问请求。'),
    _ => OxMcpOAuthError(
      verifying ? 'Slack 未能确认当前用户和工作区。' : 'Slack 未能完成本次授权，请重试。',
    ),
  };
}
