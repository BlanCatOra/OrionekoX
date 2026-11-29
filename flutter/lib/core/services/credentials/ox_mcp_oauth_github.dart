import 'dart:async';

import '../tools/ox_mcp_connector_presets.dart';
import 'ox_mcp_oauth_models.dart';

class OxMcpGitHubOAuth {
  OxMcpGitHubOAuth({
    required this._request,
    DateTime Function()? clock,
    this._wait,
  }) : _clock = clock ?? DateTime.now;

  static final _device = Uri.https('github.com', '/login/device/code');
  static final _token = Uri.https('github.com', '/login/oauth/access_token');
  static final _identity = Uri.https('api.github.com', '/user');
  static final _opaque = RegExp(r'^[\x21-\x7e]{1,8192}$');
  static const _acceptJson = {'Accept': 'application/json'};
  static const _deviceGrant = 'urn:ietf:params:oauth:grant-type:device_code';
  static const _expiredDevice = OxMcpOAuthError(
    'GitHub 设备码已过期，请重新授权。',
    reauthorize: true,
  );

  final OxMcpOAuthJson _request;
  final DateTime Function() _clock;
  final Future<void> Function(Duration)? _wait;

  Future<OxMcpOAuthGrant> authorize({
    required String clientId,
    required OxMcpOAuthOperation operation,
    required OxMcpOAuthPresent present,
  }) async {
    final id = _clientId(clientId);
    operation.check();
    final device = await _request(
      _device,
      // offline_access 请求可续期的访问令牌。公共资料读取无需附加数据权限。
      form: {'client_id': id, 'scope': 'offline_access'},
      headers: _acceptJson,
    );
    operation.check();
    if (device['error'] != null) throw _error(device['error']);

    final deviceCode = _wireString(device['device_code']);
    final userCode = _wireString(device['user_code']);
    final uri = switch (device['verification_uri']) {
      final String value => Uri.tryParse(value),
      _ => null,
    };
    final deadline = _expiry(device['expires_in'], _clock());
    if (deviceCode == null ||
        userCode == null ||
        deadline == null ||
        uri == null ||
        uri.scheme != 'https' ||
        uri.host != 'github.com' ||
        uri.port != 443 ||
        uri.authority.contains('@') ||
        uri.path != '/login/device' ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const OxMcpOAuthError('GitHub 返回的设备授权信息无效。');
    }
    var interval = _interval(device['interval']) ?? 5;
    await Future.any<void>([
      present(uri, userCode: userCode),
      operation.cancelled,
    ]);

    while (true) {
      operation.check();
      final remaining = deadline.difference(_clock());
      if (remaining <= Duration.zero) throw _expiredDevice;
      final delay = Duration(seconds: interval);
      await _pause(delay < remaining ? delay : remaining, operation);
      operation.check();
      if (!_clock().isBefore(deadline)) throw _expiredDevice;

      final reply = await _request(
        _token,
        form: {
          'client_id': id,
          'device_code': deviceCode,
          'grant_type': _deviceGrant,
        },
        headers: _acceptJson,
      );
      operation.check();
      switch (reply['error']) {
        case null:
          return _readGrant(reply, id, operation: operation);
        case 'authorization_pending':
          continue;
        case 'slow_down':
          final serverInterval = _interval(reply['interval']);
          final minimum = interval + 5;
          interval = serverInterval != null && serverInterval > minimum
              ? serverInterval
              : minimum;
        case final error:
          throw _error(error);
      }
    }
  }

  Future<OxMcpOAuthGrant> refresh(OxMcpOAuthGrant previous) async {
    if (previous.preset != OxMcpConnectorPreset.github || !previous.valid) {
      throw const OxMcpOAuthError('GitHub 授权记录无效，请重新授权。', reauthorize: true);
    }
    final expires = previous.refreshExpiresAt;
    if (previous.refreshToken.isEmpty ||
        (expires != null && !expires.isAfter(_clock()))) {
      throw const OxMcpOAuthError('GitHub 授权需要重新登录。', reauthorize: true);
    }
    final reply = await _request(
      _token,
      form: {
        'client_id': previous.clientId,
        'grant_type': 'refresh_token',
        'refresh_token': previous.refreshToken,
      },
      headers: _acceptJson,
    );
    if (reply['error'] != null) throw _error(reply['error']);
    // 令牌已轮换。只有确认新令牌归属后才交付给调用方。
    try {
      return await _readGrant(reply, previous.clientId, previous: previous);
    } on OxMcpOAuthError catch (error) {
      throw OxMcpOAuthError(error.message, reauthorize: true);
    }
  }

  Future<OxMcpOAuthGrant> _readGrant(
    Map<String, dynamic> reply,
    String clientId, {
    OxMcpOAuthOperation? operation,
    OxMcpOAuthGrant? previous,
  }) async {
    final access = _wireString(reply['access_token']);
    final refresh = _wireString(reply['refresh_token']);
    final tokenType = reply['token_type'];
    if (access == null ||
        (tokenType != null &&
            (tokenType is! String || tokenType.toLowerCase() != 'bearer')) ||
        (reply['refresh_token'] != null && refresh == null) ||
        (previous != null && refresh == null)) {
      throw const OxMcpOAuthError('GitHub 返回的令牌信息无效。');
    }
    final receivedAt = _clock();
    final expiresAt = _expiry(reply['expires_in'], receivedAt);
    final refreshExpiresAt = _expiry(
      reply['refresh_token_expires_in'],
      receivedAt,
    );
    final scopes = switch (reply['scope']) {
      final String value =>
        value
            .split(RegExp(r'[,\s]+'))
            .where((scope) => scope.isNotEmpty)
            .toSet(),
      null => previous?.scopes ?? const <String>[],
      _ => throw const OxMcpOAuthError('GitHub 返回的权限信息无效。'),
    };
    operation?.check();
    final user = await _request(
      _identity,
      headers: {
        'Authorization': 'Bearer $access',
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2026-03-10',
      },
    );
    operation?.check();
    final accountId = user['id'];
    final login = _wireString(user['login']);
    if (accountId is! int || accountId <= 0 || login == null) {
      throw const OxMcpOAuthError('GitHub 未能确认当前账户。');
    }
    final result = OxMcpOAuthGrant(
      preset: OxMcpConnectorPreset.github,
      clientId: clientId,
      accessToken: access,
      accountId: accountId.toString(),
      accountLabel: login,
      refreshToken: refresh ?? '',
      expiresAt: expiresAt,
      refreshExpiresAt: refreshExpiresAt,
      scopes: List<String>.unmodifiable(scopes),
    );
    if (!result.valid) throw const OxMcpOAuthError('GitHub 返回的授权信息无效。');
    if (previous != null && !previous.sameAccount(result)) {
      throw const OxMcpOAuthError('GitHub 账户已改变，请重新授权。', reauthorize: true);
    }
    return result;
  }

  Future<void> _pause(Duration delay, OxMcpOAuthOperation operation) async {
    if (_wait case final wait?) {
      await Future.any<void>([wait(delay), operation.cancelled]);
      return;
    }
    final elapsed = Completer<void>();
    final timer = Timer(delay, elapsed.complete);
    try {
      await Future.any<void>([elapsed.future, operation.cancelled]);
    } finally {
      timer.cancel();
    }
  }

  static String _clientId(String value) {
    final id = value.trim();
    if (id.length > 512 || !_opaque.hasMatch(id)) {
      throw const OxMcpOAuthError('请输入 GitHub OAuth App 的 Client ID。');
    }
    return id;
  }

  static String? _wireString(Object? value) =>
      value is String && _opaque.hasMatch(value) ? value : null;

  static int? _interval(Object? seconds) {
    if (seconds == null) return null;
    if (seconds is! int || seconds <= 0 || seconds > 8640000000000) {
      throw const OxMcpOAuthError('GitHub 返回的授权轮询间隔无效。');
    }
    return seconds;
  }

  static DateTime? _expiry(Object? seconds, DateTime received) {
    if (seconds == null) return null;
    final receivedMs = received.millisecondsSinceEpoch;
    if (seconds is! int ||
        seconds <= 0 ||
        seconds > (32503680000000 - receivedMs) ~/ 1000) {
      throw const OxMcpOAuthError('GitHub 返回的授权有效期无效。');
    }
    return DateTime.fromMillisecondsSinceEpoch(
      receivedMs + seconds * 1000,
      isUtc: true,
    );
  }

  static OxMcpOAuthError _error(Object? code) => switch (code) {
    'expired_token' ||
    'token_expired' ||
    'incorrect_device_code' => _expiredDevice,
    'access_denied' => const OxMcpOAuthError('GitHub 授权已被拒绝。'),
    'device_flow_disabled' => const OxMcpOAuthError(
      '请在 GitHub 应用设置中启用 Device Flow。',
    ),
    'incorrect_client_credentials' => const OxMcpOAuthError(
      'GitHub 拒绝了应用的 Client ID。',
    ),
    'bad_refresh_token' || 'invalid_grant' => const OxMcpOAuthError(
      'GitHub 续期凭据已失效，请重新授权。',
      reauthorize: true,
    ),
    _ => const OxMcpOAuthError('GitHub 未能完成本次授权，请重试。'),
  };
}
