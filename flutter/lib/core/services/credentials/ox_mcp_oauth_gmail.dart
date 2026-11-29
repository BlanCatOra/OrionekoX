import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';

import '../tools/ox_mcp_connector_presets.dart';
import 'ox_mcp_oauth_models.dart';

class OxMcpGmailOAuth {
  OxMcpGmailOAuth({
    required this._request,
    DateTime Function()? clock,
    MethodChannel? channel,
  }) : _clock = clock ?? DateTime.now,
       _channel =
           channel ?? const MethodChannel('orionekox/google_workspace_auth');

  static const readonlyScope = 'https://www.googleapis.com/auth/gmail.readonly';
  static final _tokenEndpoint = Uri.https('oauth2.googleapis.com', '/token');
  static final _profileEndpoint = Uri.https(
    'gmail.googleapis.com',
    '/gmail/v1/users/me/profile',
  );
  static final _challenge = RegExp(r'^[A-Za-z0-9_-]{43}$');
  static final _verifier = RegExp(r'^[A-Za-z0-9._~-]{43,128}$');
  static final _visible = RegExp(r'^[\x21-\x7e]+$');
  static final _email = RegExp(r'^[^@\s\x00-\x1f\x7f]+@[^@\s\x00-\x1f\x7f]+$');
  static final _random = Random.secure();
  static const _invalidClient = OxMcpOAuthError(
    '请核对 Gmail 的 Desktop app OAuth 客户端 ID 和密钥。',
  );
  static const _reauthorize = OxMcpOAuthError(
    '请重新授予 Gmail 的只读权限。',
    reauthorize: true,
  );
  static const _unavailable = OxMcpOAuthError(
    'Google Play 服务暂不可用，无法在此设备授权 Gmail。',
  );
  static const _cancelled = OxMcpOAuthError('已取消 Gmail 授权。');

  final OxMcpOAuthJson _request;
  final DateTime Function() _clock;
  final MethodChannel _channel;

  Uri authorizationUri({
    required String clientId,
    required Uri redirectUri,
    required String state,
    required String challenge,
  }) {
    if (!_validClientValue(clientId)) throw _invalidClient;
    _checkRedirect(redirectUri);
    if (!_visible.hasMatch(state) || !_challenge.hasMatch(challenge)) {
      throw const OxMcpOAuthError('Gmail 授权校验参数无效。');
    }
    return Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
      'client_id': clientId,
      'redirect_uri': redirectUri.toString(),
      'response_type': 'code',
      'scope': readonlyScope,
      'state': state,
      'code_challenge': challenge,
      'code_challenge_method': 'S256',
      'access_type': 'offline',
      'prompt': 'consent select_account',
    });
  }

  Future<OxMcpOAuthGrant> exchange({
    required String clientId,
    required String clientSecret,
    required Uri redirectUri,
    required String code,
    required String verifier,
  }) async {
    if (!_validClientValue(clientId) || !_validClientValue(clientSecret)) {
      throw _invalidClient;
    }
    _checkRedirect(redirectUri);
    if (!_visible.hasMatch(code) || !_verifier.hasMatch(verifier)) {
      throw const OxMcpOAuthError('Gmail 授权码或校验参数无效。');
    }
    return _issueDesktopGrant({
      'client_id': clientId,
      'client_secret': clientSecret,
      'redirect_uri': redirectUri.toString(),
      'code': code,
      'code_verifier': verifier,
      'grant_type': 'authorization_code',
    });
  }

  Future<bool> platformAvailable() async {
    try {
      return await _channel.invokeMethod<bool>('available') == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<OxMcpOAuthGrant> authorizePlatform({
    required OxMcpOAuthOperation operation,
    bool interactive = true,
    String accountHint = '',
  }) async {
    operation.check();
    if ((!interactive || accountHint.isNotEmpty) && !_validEmail(accountHint)) {
      throw _reauthorize;
    }
    final requestId = base64Url.encode(
      List.generate(18, (_) => _random.nextInt(256)),
    );
    final native = _channel.invokeMapMethod<String, dynamic>('authorize', {
      'requestId': requestId,
      'interactive': interactive,
      if (accountHint.isNotEmpty) 'accountHint': accountHint,
    });
    var waiting = true;
    final cancelled = operation.cancelled.then<Map<String, dynamic>?>((_) {
      if (waiting) {
        _channel.invokeMethod<void>('cancel', {
          'requestId': requestId,
        }).ignore();
      }
      throw _cancelled;
    });
    final Map<String, dynamic>? result;
    try {
      result = await Future.any([native, cancelled]);
    } on MissingPluginException {
      throw _unavailable;
    } on PlatformException catch (error) {
      throw switch (error.code) {
        'cancelled' => _cancelled,
        'unavailable' => _unavailable,
        'reauthorize' => _reauthorize,
        'busy' => const OxMcpOAuthError('已有 Gmail 授权操作正在进行。'),
        'configuration' => const OxMcpOAuthError(
          '请核对 Google OAuth Android 客户端的包名、签名和 AI agent 设置。',
        ),
        _ => const OxMcpOAuthError('暂时无法完成 Gmail 授权，请重试。'),
      };
    } finally {
      waiting = false;
    }
    operation.check();
    final token = _readAccessToken(result?['accessToken']);
    final rawScopes = result?['scopes'];
    if (rawScopes is! List) throw _reauthorize;
    final scopes = _grantedScopes(rawScopes);
    final email = await _getProfile(token, accountHint: accountHint);
    operation.check();
    return OxMcpOAuthGrant(
      preset: OxMcpConnectorPreset.gmail,
      clientId: '',
      accessToken: token,
      accountId: email.toLowerCase(),
      accountLabel: email,
      scopes: scopes,
      // Play Services 可能交付缓存令牌，授权结果没有提供有效期。
      platformAccount: true,
    );
  }

  Future<OxMcpOAuthGrant> refresh(
    OxMcpOAuthGrant previous, {
    required OxMcpOAuthOperation operation,
  }) async {
    operation.check();
    if (previous.preset != OxMcpConnectorPreset.gmail ||
        !_validEmail(previous.accountId)) {
      throw _reauthorize;
    }
    if (previous.platformAccount) {
      return authorizePlatform(
        operation: operation,
        interactive: false,
        accountHint: previous.accountId,
      );
    }
    final refreshExpiry = previous.refreshExpiresAt;
    if (!_validClientValue(previous.clientId) ||
        !_validClientValue(previous.clientSecret) ||
        !_validToken(previous.refreshToken) ||
        (refreshExpiry != null && !_clock().isBefore(refreshExpiry))) {
      throw _reauthorize;
    }
    final grant = await _issueDesktopGrant(
      {
        'client_id': previous.clientId,
        'client_secret': previous.clientSecret,
        'grant_type': 'refresh_token',
        'refresh_token': previous.refreshToken,
      },
      previous: previous,
      operation: operation,
    );
    operation.check();
    return grant;
  }

  Future<OxMcpOAuthGrant> _issueDesktopGrant(
    Map<String, String> form, {
    OxMcpOAuthGrant? previous,
    OxMcpOAuthOperation? operation,
  }) async {
    final reply = await _request(_tokenEndpoint, form: form);
    operation?.check();
    if (reply['error'] case final String error) {
      throw switch (error) {
        'invalid_client' || 'unauthorized_client' =>
          previous == null
              ? _invalidClient
              : OxMcpOAuthError(_invalidClient.message, reauthorize: true),
        'invalid_grant' || 'invalid_scope' || 'access_denied' => _reauthorize,
        _ => const OxMcpOAuthError('Google 暂未签发 Gmail 凭据，请重试。'),
      };
    }
    final tokenType = reply['token_type'];
    if (tokenType != null &&
        (tokenType is! String || tokenType.toLowerCase() != 'bearer')) {
      throw const OxMcpOAuthError('Google 返回的 Gmail 凭据类型无效。');
    }
    final token = _readAccessToken(reply['access_token']);
    final scopes = _grantedScopes(switch (reply['scope']) {
      final String scope =>
        scope.split(RegExp(r'\s+')).where((value) => value.isNotEmpty),
      null => previous?.scopes ?? const [readonlyScope],
      _ => throw _reauthorize,
    });
    final receivedRefresh = reply['refresh_token'];
    if (receivedRefresh != null &&
        (receivedRefresh is! String || !_validToken(receivedRefresh))) {
      throw const OxMcpOAuthError('Google 返回的 Gmail 续期凭据无效。');
    }
    final now = _clock().toUtc();
    final expiresAt = _expiry(now, reply['expires_in']);
    final refreshSeconds = reply['refresh_token_expires_in'];
    final refreshToken =
        receivedRefresh as String? ?? previous?.refreshToken ?? '';
    final DateTime? refreshExpiry = refreshToken.isEmpty
        ? null
        : refreshSeconds != null
        ? _expiry(now, refreshSeconds)
        : refreshToken == previous?.refreshToken
        ? previous?.refreshExpiresAt
        : null;
    final email = await _getProfile(
      token,
      accountHint: previous?.accountId ?? '',
    );
    operation?.check();
    return OxMcpOAuthGrant(
      preset: OxMcpConnectorPreset.gmail,
      clientId: form['client_id']!,
      clientSecret: form['client_secret']!,
      accessToken: token,
      refreshToken: refreshToken,
      accountId: email.toLowerCase(),
      accountLabel: email,
      expiresAt: expiresAt,
      refreshExpiresAt: refreshExpiry,
      scopes: scopes,
    );
  }

  Future<String> _getProfile(
    String token, {
    required String accountHint,
  }) async {
    final profile = await _request(
      _profileEndpoint,
      headers: {'Authorization': 'Bearer $token'},
    );
    final email = profile['emailAddress'];
    if (email is! String || !_validEmail(email)) {
      if (profile['error'] case {'code': 401 || 403}) throw _reauthorize;
      throw const OxMcpOAuthError('无法确认 Gmail 授权对应的账号。');
    }
    if (accountHint.isNotEmpty &&
        email.toLowerCase() != accountHint.toLowerCase()) {
      throw const OxMcpOAuthError(
        'Gmail 授权对应的账号已更改，请使用原账号重试。',
        reauthorize: true,
      );
    }
    return email;
  }

  static String _readAccessToken(Object? value) {
    if (value is String && _validToken(value)) return value;
    throw const OxMcpOAuthError('Google 返回的 Gmail 访问凭据无效。');
  }

  static List<String> _grantedScopes(Iterable<Object?> values) {
    final scopes = <String>{};
    for (final scope in values) {
      if (scope is! String || scope.length > 256 || !_visible.hasMatch(scope)) {
        throw _reauthorize;
      }
      scopes.add(scope);
    }
    if (scopes.length > 96 || !scopes.contains(readonlyScope)) {
      throw _reauthorize;
    }
    return List.unmodifiable(scopes.toList()..sort());
  }

  static DateTime _expiry(DateTime now, Object? seconds) {
    // 与凭据库支持的时间范围一致。
    const latestMs = 32503680000000;
    if (seconds is! int ||
        seconds <= 0 ||
        seconds > (latestMs - now.millisecondsSinceEpoch) ~/ 1000) {
      throw const OxMcpOAuthError('Google 返回的 Gmail 凭据有效期无效。');
    }
    return now.add(Duration(seconds: seconds));
  }

  static bool _validClientValue(String value) =>
      value.length <= 512 && _visible.hasMatch(value);
  static bool _validToken(String value) =>
      value.length <= 8192 && _visible.hasMatch(value);
  static bool _validEmail(String value) =>
      value.length <= 512 && _email.hasMatch(value);

  static void _checkRedirect(Uri value) {
    if (value.scheme != 'http' ||
        !const {'127.0.0.1', '::1'}.contains(value.host) ||
        !value.hasPort ||
        value.port < 1 ||
        value.port > 65535 ||
        value.authority.contains('@') ||
        value.hasQuery ||
        value.hasFragment) {
      throw const OxMcpOAuthError('Gmail Desktop app 授权需要本机环回回调地址。');
    }
  }
}
