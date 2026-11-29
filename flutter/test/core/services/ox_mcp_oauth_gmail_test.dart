import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/credentials/ox_mcp_oauth_gmail.dart';
import 'package:orionekox/core/services/credentials/ox_mcp_oauth_models.dart';
import 'package:orionekox/core/services/tools/ox_mcp_connector_presets.dart';

const _channel = MethodChannel('orionekox/google_workspace_auth');
const _scope = OxMcpGmailOAuth.readonlyScope;
const _profileScope = 'https://www.googleapis.com/auth/userinfo.profile';
const _account = 'reader@example.test';
const _client = 'desktop-fixture-client';
const _secret = 'desktop-fixture-secret';
final _now = DateTime.utc(2026, 6, 1);
final _redirect = Uri.parse('http://127.0.0.1:43801/oauth/callback');

Map _arguments(MethodCall call) => call.arguments as Map;

OxMcpOAuthGrant _grant({
  bool platformAccount = false,
  DateTime? refreshExpiresAt,
}) => OxMcpOAuthGrant(
  preset: OxMcpConnectorPreset.gmail,
  clientId: platformAccount ? '' : _client,
  clientSecret: platformAccount ? '' : _secret,
  accessToken: 'old-bearer',
  refreshToken: platformAccount ? '' : 'old-refresh',
  accountId: _account,
  accountLabel: _account,
  scopes: const [_scope],
  platformAccount: platformAccount,
  refreshExpiresAt: refreshExpiresAt,
);

Matcher _oauthError({bool? reauthorize}) => throwsA(
  reauthorize == null
      ? isA<OxMcpOAuthError>()
      : isA<OxMcpOAuthError>().having(
          (error) => error.reauthorize,
          'reauthorize',
          reauthorize,
        ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  test('桌面授权使用只读范围、PKCE S256 和绑定的环回回调', () {
    final oauth = OxMcpGmailOAuth(
      request: (_, {form, headers}) async => throw StateError('不应请求网络'),
    );
    final uri = oauth.authorizationUri(
      clientId: _client,
      redirectUri: _redirect,
      state: 'state-fixture',
      challenge: 'c' * 43,
    );
    expect(uri.scheme, 'https');
    expect(uri.host, 'accounts.google.com');
    expect(uri.path, '/o/oauth2/v2/auth');
    expect(uri.queryParameters, {
      'client_id': _client,
      'redirect_uri': _redirect.toString(),
      'response_type': 'code',
      'scope': _scope,
      'state': 'state-fixture',
      'code_challenge': 'c' * 43,
      'code_challenge_method': 'S256',
      'access_type': 'offline',
      'prompt': 'consent select_account',
    });
    for (final redirect in [
      'https://example.test/callback',
      'http://127.0.0.1.example.test:4000/callback',
      'http://user@127.0.0.1:4000/callback',
      'http://127.0.0.1:4000/callback?code=fixture',
    ]) {
      expect(
        () => oauth.authorizationUri(
          clientId: _client,
          redirectUri: Uri.parse(redirect),
          state: 'state-fixture',
          challenge: 'c' * 43,
        ),
        _oauthError(),
      );
    }
  });

  test('换取桌面凭据后核对 Gmail 账号，按服务器有效期保存', () async {
    final paths = <Uri>[];
    final oauth = OxMcpGmailOAuth(
      clock: () => _now,
      request: (url, {form, headers}) async {
        paths.add(url);
        if (paths.length == 1) {
          expect(url.toString(), 'https://oauth2.googleapis.com/token');
          expect(headers, isNull);
          expect(form, {
            'client_id': _client,
            'client_secret': _secret,
            'grant_type': 'authorization_code',
            'redirect_uri': _redirect.toString(),
            'code': 'authorization-code',
            'code_verifier': 'v' * 43,
          });
          return {
            'access_token': 'new-bearer',
            'refresh_token': 'new-refresh',
            'expires_in': 3600,
            'refresh_token_expires_in': 86400,
            'token_type': 'Bearer',
            'scope': '$_scope $_profileScope',
          };
        }
        expect(
          url.toString(),
          'https://gmail.googleapis.com/gmail/v1/users/me/profile',
        );
        expect(form, isNull);
        expect(headers, {'Authorization': 'Bearer new-bearer'});
        return {'emailAddress': 'Reader@example.test'};
      },
    );
    final grant = await oauth.exchange(
      clientId: _client,
      clientSecret: _secret,
      redirectUri: _redirect,
      code: 'authorization-code',
      verifier: 'v' * 43,
    );
    expect(paths, hasLength(2));
    expect(grant.accountId, _account);
    expect(grant.accountLabel, 'Reader@example.test');
    expect(grant.expiresAt, _now.add(const Duration(hours: 1)));
    expect(grant.refreshExpiresAt, _now.add(const Duration(days: 1)));
    expect(grant.refreshToken, 'new-refresh');
    expect(grant.scopes, [_scope, _profileScope]);
    expect(grant.valid, isTrue);
  });

  test('桌面续期复用未轮换的刷新凭据并拒绝不同 Gmail 账号', () async {
    final previous = _grant(
      refreshExpiresAt: _now.add(const Duration(days: 7)),
    );
    var email = 'Reader@example.test';
    final oauth = OxMcpGmailOAuth(
      clock: () => _now,
      request: (url, {form, headers}) async {
        if (form == null) {
          expect(headers, {'Authorization': 'Bearer rotated-bearer'});
          return {'emailAddress': email};
        }
        expect(form, {
          'client_id': _client,
          'client_secret': _secret,
          'grant_type': 'refresh_token',
          'refresh_token': 'old-refresh',
        });
        return {'access_token': 'rotated-bearer', 'expires_in': 10};
      },
    );
    final updated = await oauth.refresh(
      previous,
      operation: OxMcpOAuthOperation(),
    );
    expect(updated.sameAccount(previous), isTrue);
    expect(updated.refreshToken, previous.refreshToken);
    expect(updated.refreshExpiresAt, previous.refreshExpiresAt);
    expect(updated.expiresAt, _now.add(const Duration(seconds: 10)));
    email = 'other@example.test';
    await expectLater(
      oauth.refresh(previous, operation: OxMcpOAuthOperation()),
      _oauthError(reauthorize: true),
    );
  });

  test('拒绝过期续期凭据、Google 已撤销授权与缺失有效期', () async {
    var requests = 0;
    var answer = <String, dynamic>{
      'error': 'invalid_grant',
      'error_description': 'fixture-info',
    };
    final oauth = OxMcpGmailOAuth(
      clock: () => _now,
      request: (_, {form, headers}) async {
        expect(form, isNotNull);
        requests++;
        return answer;
      },
    );
    await expectLater(
      oauth.refresh(
        _grant(refreshExpiresAt: _now),
        operation: OxMcpOAuthOperation(),
      ),
      _oauthError(reauthorize: true),
    );
    expect(requests, 0);
    await expectLater(
      oauth.refresh(_grant(), operation: OxMcpOAuthOperation()),
      _oauthError(reauthorize: true),
    );
    answer = {'access_token': 'bearer-fixture'};
    await expectLater(
      oauth.refresh(_grant(), operation: OxMcpOAuthOperation()),
      _oauthError(reauthorize: false),
    );
    expect(requests, 2);
  });

  test('Android 从平台获得令牌，续期使用已核对账号且有效期保持未知', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(_channel, (call) async {
      calls.add(call);
      if (call.method == 'available') return true;
      return {
        'accessToken': 'platform-bearer',
        'scopes': [_scope],
      };
    });
    var email = 'Reader@example.test';
    final oauth = OxMcpGmailOAuth(
      request: (url, {form, headers}) async {
        expect(url.host, 'gmail.googleapis.com');
        expect(form, isNull);
        expect(headers, {'Authorization': 'Bearer platform-bearer'});
        return {'emailAddress': email};
      },
    );
    expect(await oauth.platformAvailable(), isTrue);
    final first = await oauth.authorizePlatform(
      operation: OxMcpOAuthOperation(),
    );
    expect(_arguments(calls[1])['interactive'], isTrue);
    expect(_arguments(calls[1])['accountHint'], isNull);
    expect(first.platformAccount, isTrue);
    expect(first.accountId, _account);
    expect(first.clientId, isEmpty);
    expect(first.expiresAt, isNull);
    expect(first.refreshExpiresAt, isNull);
    expect(first.refreshToken, isEmpty);
    final next = await oauth.refresh(first, operation: OxMcpOAuthOperation());
    expect(_arguments(calls.last)['interactive'], isFalse);
    expect(_arguments(calls.last)['accountHint'], _account);
    expect(next.sameAccount(first), isTrue);
    email = 'other@example.test';
    await expectLater(
      oauth.refresh(first, operation: OxMcpOAuthOperation()),
      _oauthError(reauthorize: true),
    );
  });

  test('Android 取消关联的原生授权，迟到结果不会触发账号请求', () async {
    final started = Completer<MethodCall>();
    final cancelled = Completer<MethodCall>();
    final reply = Completer<Object?>();
    messenger.setMockMethodCallHandler(_channel, (call) async {
      if (call.method == 'authorize') {
        started.complete(call);
        return reply.future;
      }
      if (call.method == 'cancel') cancelled.complete(call);
      return null;
    });
    var profileCalls = 0;
    final oauth = OxMcpGmailOAuth(
      request: (_, {form, headers}) async {
        profileCalls++;
        return {'emailAddress': _account};
      },
    );
    final operation = OxMcpOAuthOperation();
    final grant = oauth.authorizePlatform(operation: operation);
    final expectation = expectLater(grant, _oauthError());
    final first = await started.future;
    operation.cancel();
    await expectation;
    expect(
      _arguments(await cancelled.future)['requestId'],
      _arguments(first)['requestId'],
    );
    reply.complete({
      'accessToken': 'late-bearer',
      'scopes': [_scope],
    });
    await Future<void>.delayed(Duration.zero);
    expect(profileCalls, 0);
  });

  test('Android 原生通道不可用或缺少 Gmail 范围时不会核对账号', () async {
    var profileCalls = 0;
    final oauth = OxMcpGmailOAuth(
      request: (_, {form, headers}) async {
        profileCalls++;
        return {'emailAddress': _account};
      },
    );
    expect(await oauth.platformAvailable(), isFalse);
    await expectLater(
      oauth.authorizePlatform(operation: OxMcpOAuthOperation()),
      _oauthError(),
    );

    messenger.setMockMethodCallHandler(
      _channel,
      (call) async => call.method == 'available'
          ? true
          : {
              'accessToken': 'other-scope',
              'scopes': [_profileScope],
            },
    );
    await expectLater(
      oauth.authorizePlatform(operation: OxMcpOAuthOperation()),
      _oauthError(reauthorize: true),
    );
    expect(profileCalls, 0);
  });
}
