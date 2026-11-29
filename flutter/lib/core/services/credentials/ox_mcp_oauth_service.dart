import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';

import '../tools/ox_mcp_connector_presets.dart';
import 'ox_mcp_oauth_github.dart';
import 'ox_mcp_oauth_gmail.dart';
import 'ox_mcp_oauth_models.dart';
import 'ox_mcp_oauth_slack.dart';

class OxMcpOAuthService {
  OxMcpOAuthService({OxMcpOAuthJson? request, DateTime Function()? clock})
    : _request = request,
      _clock = clock;

  static const _browserLimit = Duration(minutes: 8);
  static const _renewLimit = Duration(seconds: 35);
  static const _requestLimit = Duration(seconds: 15);
  static const _responseLimit = 256 * 1024;

  final OxMcpOAuthJson? _request;
  final DateTime Function()? _clock;

  bool get gmailUsesPlatformAccount => Platform.isAndroid;

  Future<bool> gmailPlatformAvailable() => gmailUsesPlatformAccount
      ? OxMcpGmailOAuth(request: _request ?? _unusedRequest).platformAvailable()
      : Future.value(false);

  Future<OxMcpOAuthGrant> authorize(
    OxMcpConnectorPreset preset, {
    String clientId = '',
    String clientSecret = '',
    Uri? redirectUri,
    required OxMcpOAuthOperation operation,
    required OxMcpOAuthPresent present,
    Future<Uri> Function()? readRedirect,
  }) => _withTransport(operation, _browserLimit, (request) async {
    final id = clientId.trim();
    final secret = clientSecret.trim();
    switch (preset) {
      case OxMcpConnectorPreset.github:
        return OxMcpGitHubOAuth(
          request: request,
          clock: _clock,
        ).authorize(clientId: id, operation: operation, present: present);
      case OxMcpConnectorPreset.gmail:
        final gmail = OxMcpGmailOAuth(request: request, clock: _clock);
        if (gmailUsesPlatformAccount) {
          return gmail.authorizePlatform(operation: operation);
        }
        if (!(Platform.isLinux || Platform.isWindows || Platform.isMacOS)) {
          throw const OxMcpOAuthError('此设备可使用令牌连接 Gmail。');
        }
        if (id.isEmpty || secret.isEmpty) {
          throw const OxMcpOAuthError(
            '请填写 Google 桌面应用的 Client ID 和 Client Secret。',
          );
        }
        final state = _randomText();
        final verifier = _randomText();
        final challenge = _challenge(verifier);
        return _gmailLoopback(operation, state, (redirect, code) async {
          await present(
            gmail.authorizationUri(
              clientId: id,
              redirectUri: redirect,
              state: state,
              challenge: challenge,
            ),
          );
          final accepted = await code;
          operation.check();
          return gmail.exchange(
            clientId: id,
            clientSecret: secret,
            redirectUri: redirect,
            code: accepted,
            verifier: verifier,
          );
        });
      case OxMcpConnectorPreset.slack:
        if (id.isEmpty || secret.isEmpty) {
          throw const OxMcpOAuthError(
            '请填写 Slack 应用的 Client ID 和 Client Secret。',
          );
        }
        if (!OxMcpOAuthGrant.validSlackRedirect(redirectUri) ||
            readRedirect == null) {
          throw const OxMcpOAuthError('请填写 Slack 应用已登记的 HTTPS 回调地址。');
        }
        final redirect = redirectUri!;
        final state = _randomText();
        final slack = OxMcpSlackOAuth(request: request, clock: _clock);
        await present(
          slack.authorizationUri(
            clientId: id,
            redirectUri: redirect,
            state: state,
          ),
        );
        operation.check();
        final returned = await readRedirect();
        operation.check();
        return slack.exchange(
          clientId: id,
          clientSecret: secret,
          redirectUri: redirect,
          code: _authorizationCode(redirect, returned, state),
        );
    }
  });

  Future<OxMcpOAuthGrant> refresh(
    OxMcpOAuthGrant previous, {
    required OxMcpOAuthOperation operation,
  }) => _withTransport(operation, _renewLimit, (request) async {
    final expires = previous.refreshExpiresAt;
    if (expires != null && !expires.isAfter(_clock?.call() ?? DateTime.now())) {
      throw const OxMcpOAuthError('登录已过期，请重新授权。', reauthorize: true);
    }
    final renewed = await switch (previous.preset) {
      OxMcpConnectorPreset.github => OxMcpGitHubOAuth(
        request: request,
        clock: _clock,
      ).refresh(previous),
      OxMcpConnectorPreset.gmail => OxMcpGmailOAuth(
        request: request,
        clock: _clock,
      ).refresh(previous, operation: operation),
      OxMcpConnectorPreset.slack => OxMcpSlackOAuth(
        request: request,
        clock: _clock,
      ).refresh(previous),
    };
    if (!previous.sameAccount(renewed) || !previous.sameRegistration(renewed)) {
      throw const OxMcpOAuthError('授权账号或工作区已变更，请重新连接。', reauthorize: true);
    }
    if (!previous.scopes.toSet().containsAll(renewed.scopes)) {
      throw const OxMcpOAuthError('权限范围已变更，请重新授权。', reauthorize: true);
    }
    return renewed;
  });

  Future<OxMcpOAuthGrant> _withTransport(
    OxMcpOAuthOperation operation,
    Duration deadline,
    Future<OxMcpOAuthGrant> Function(OxMcpOAuthJson request) run,
  ) async {
    operation.check();
    final client = _request == null
        ? (HttpClient()..connectionTimeout = _requestLimit)
        : null;
    final stopped = operation.cancelled.then<OxMcpOAuthGrant>((_) {
      throw const OxMcpOAuthError('授权操作已取消。');
    });
    Future<Map<String, dynamic>> request(
      Uri uri, {
      Map<String, String>? form,
      Map<String, String>? headers,
    }) async {
      operation.check();
      final result =
          await (_request?.call(uri, form: form, headers: headers) ??
              _loadJson(client!, uri, form: form, headers: headers));
      operation.check();
      return result;
    }

    try {
      final grant = await Future.any([run(request), stopped]).timeout(deadline);
      operation.check();
      if (!grant.valid) throw const OxMcpOAuthError('服务返回的授权资料不完整。');
      return grant;
    } on TimeoutException {
      operation.cancel();
      throw const OxMcpOAuthError('授权等待超时，请重试。');
    } finally {
      client?.close(force: true);
    }
  }

  static Future<Map<String, dynamic>> _unusedRequest(
    Uri uri, {
    Map<String, String>? form,
    Map<String, String>? headers,
  }) async => throw const OxMcpOAuthError('Google 账号服务暂不可用。');

  static Future<Map<String, dynamic>> _loadJson(
    HttpClient client,
    Uri uri, {
    Map<String, String>? form,
    Map<String, String>? headers,
  }) async {
    if (uri.scheme != 'https' || uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      throw const OxMcpOAuthError('授权服务地址无效。');
    }
    try {
      final request = await client
          .openUrl(form == null ? 'GET' : 'POST', uri)
          .timeout(_requestLimit);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      headers?.forEach((name, value) => request.headers.set(name, value));
      if (form != null) {
        request.headers.set(
          HttpHeaders.contentTypeHeader,
          'application/x-www-form-urlencoded',
        );
        final bytes = ascii.encode(Uri(queryParameters: form).query);
        request.contentLength = bytes.length;
        request.add(bytes);
      }
      final response = await request.close().timeout(_requestLimit);
      if (response.statusCode >= 300 && response.statusCode < 400) {
        throw const OxMcpOAuthError('授权服务返回了意外的跳转。');
      }
      if (response.statusCode >= 500 || response.statusCode == 429) {
        throw const OxMcpOAuthError('授权服务暂不可用，请稍后重试。');
      }
      final body = <int>[];
      await for (final chunk in response.timeout(_requestLimit)) {
        if (body.length + chunk.length > _responseLimit) {
          throw const OxMcpOAuthError('授权响应超出大小限制。');
        }
        body.addAll(chunk);
      }
      final decoded = jsonDecode(utf8.decode(body));
      if (decoded is! Map<String, dynamic>) {
        throw const OxMcpOAuthError('授权服务返回了无效结果。');
      }
      if (response.statusCode < 200 || response.statusCode >= 400) {
        if (decoded['error'] is! String && decoded['ok'] != false) {
          throw OxMcpOAuthError(
            '授权服务拒绝请求（HTTP ${response.statusCode}）。',
            reauthorize: response.statusCode == HttpStatus.unauthorized,
          );
        }
        return {'ok': false, 'error': decoded['error']};
      }
      return decoded;
    } on TimeoutException {
      throw const OxMcpOAuthError('授权服务连接超时。');
    } on IOException {
      throw const OxMcpOAuthError('暂时无法访问授权服务，请检查网络后重试。');
    } on FormatException {
      throw const OxMcpOAuthError('授权服务返回了无效结果。');
    }
  }

  static String _randomText() {
    final random = Random.secure();
    return base64UrlEncode(List.generate(32, (_) => random.nextInt(256)))
        .replaceAll('=', '');
  }

  static String _challenge(String verifier) =>
      base64UrlEncode(sha256.convert(ascii.encode(verifier)).bytes)
          .replaceAll('=', '');

  static bool _matchesCallback(Uri expected, Uri actual) =>
      expected.scheme == actual.scheme &&
      expected.host == actual.host &&
      expected.port == actual.port &&
      expected.path == actual.path &&
      !actual.authority.contains('@') &&
      !actual.hasFragment;

  static String _authorizationCode(Uri expected, Uri actual, String state) {
    final params = actual.queryParametersAll;
    if (!_matchesCallback(expected, actual) ||
        params['state']?.singleOrNull != state) {
      throw const OxMcpOAuthError('回调与本次授权不匹配。');
    }
    if (params['error']?.singleOrNull == 'access_denied') {
      throw const OxMcpOAuthError('已取消账号授权。');
    }
    final code = params['code']?.singleOrNull;
    if (params.containsKey('error') ||
        code == null ||
        code.isEmpty ||
        code.length > 4096 ||
        code.contains(RegExp(r'[\s\x00-\x1f\x7f]'))) {
      throw const OxMcpOAuthError('未收到有效的授权码。');
    }
    return code;
  }

  static Future<OxMcpOAuthGrant> _gmailLoopback(
    OxMcpOAuthOperation operation,
    String state,
    Future<OxMcpOAuthGrant> Function(Uri redirect, Future<String> code) finish,
  ) async {
    final HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    } on SocketException {
      throw const OxMcpOAuthError('无法打开 Gmail 的本机回调，请重试。');
    }
    final expected = Uri(
      scheme: 'http',
      host: '127.0.0.1',
      port: server.port,
      path: '/mcp/oauth/gmail',
    );
    final code = Completer<String>();
    // 系统浏览器可能在应用收到启动回执前提交结果。
    code.future.ignore();
    var claimed = false;
    final subscription = server.listen((request) async {
      final incoming = request.requestedUri;
      final response = request.response;
      response.headers.contentType = ContentType(
        'text',
        'plain',
        charset: 'utf-8',
      );
      response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      response.headers.set('Referrer-Policy', 'no-referrer');
      if (claimed ||
          operation.isCancelled ||
          request.method != 'GET' ||
          !_matchesCallback(expected, incoming) ||
          incoming.queryParametersAll['state']?.singleOrNull != state) {
        response.statusCode = HttpStatus.badRequest;
        response.write('授权链接无效。请回到 OrionekoX。');
        await response.close().onError<IOException>((_, _) => response);
        return;
      }
      claimed = true;
      String? accepted;
      OxMcpOAuthError? error;
      try {
        accepted = _authorizationCode(expected, incoming, state);
        response.write('已收到授权结果。请回到 OrionekoX。');
      } on OxMcpOAuthError catch (value) {
        error = value;
        response.statusCode = HttpStatus.badRequest;
        response.write(value.message);
      }
      try {
        await response.close();
      } on IOException {
        // 浏览器关闭后仍可按已接收的结果处理。
      }
      if (error != null) {
        code.completeError(error);
      } else {
        code.complete(accepted!);
      }
    });
    try {
      operation.check();
      return await Future.any([
        finish(expected, code.future),
        operation.cancelled.then<OxMcpOAuthGrant>((_) {
          throw const OxMcpOAuthError('授权操作已取消。');
        }),
      ]);
    } finally {
      await subscription.cancel();
      await server.close(force: true);
    }
  }
}
