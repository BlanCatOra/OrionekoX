import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/credentials/ox_mcp_oauth_models.dart';
import 'package:orionekox/core/services/credentials/ox_mcp_oauth_slack.dart';
import 'package:orionekox/core/services/tools/ox_mcp_connector_presets.dart';

final _redirect = Uri.https('example.com', '/oauth/slack');
const _token = {
  'ok': true,
  'access_token': 'issued-access-token',
  'refresh_token': 'issued-refresh-token',
  'expires_in': 43200,
  'token_type': 'user',
};
const _identity = {
  'ok': true,
  'user_id': 'U17',
  'team_id': 'T28',
  'user': 'reader',
  'team': 'Catalog Desk',
};

final _previous = OxMcpOAuthGrant(
  preset: OxMcpConnectorPreset.slack,
  clientId: 'fixture-client',
  clientSecret: 'fixture-client-secret',
  accountId: 'U17',
  accountLabel: 'old-reader',
  workspaceId: 'T28',
  workspaceLabel: 'Old name',
  accessToken: 'old-access-token',
  refreshToken: 'old-refresh-token',
  redirectUri: _redirect,
  scopes: ['channels:read'],
);

Future<OxMcpOAuthGrant> _exchange(OxMcpSlackOAuth oauth, {String? verifier}) =>
    oauth.exchange(
      clientId: 'fixture-client',
      clientSecret: 'fixture-client-secret',
      redirectUri: _redirect,
      code: 'fixture-code',
      verifier: verifier,
    );

void main() {
  test('生成 Slack MCP 授权地址，默认请求公开频道的读权限', () {
    final oauth = OxMcpSlackOAuth(
      request: (_, {form, headers}) async =>
          fail('Unexpected provider request'),
    );
    final uri = oauth.authorizationUri(
      clientId: 'fixture-client',
      redirectUri: _redirect,
      state: 'fixture-state',
      challenge: 'fixture-challenge',
    );
    expect(uri.scheme, 'https');
    expect(uri.host, 'slack.com');
    expect(uri.path, '/oauth/v2_user/authorize');
    expect(uri.queryParameters, {
      'client_id': 'fixture-client',
      'response_type': 'code',
      'redirect_uri': _redirect.toString(),
      'state': 'fixture-state',
      'resource': 'https://mcp.slack.com',
      'scope': 'channels:read,channels:history,search:read.public',
      'code_challenge': 'fixture-challenge',
      'code_challenge_method': 'S256',
    });
    final withoutPkce = oauth.authorizationUri(
      clientId: 'fixture-client',
      redirectUri: _redirect,
      state: 'fixture-state',
    );
    expect(withoutPkce.queryParameters.containsKey('code_challenge'), isFalse);
    expect(
      withoutPkce.queryParameters.containsKey('code_challenge_method'),
      isFalse,
    );
  });

  test('保留同一 HTTPS 回调，用应用密钥换码后核对用户和工作区', () async {
    final now = DateTime.utc(2026, 1, 1);
    final calls = <String>[];
    final oauth = OxMcpSlackOAuth(
      clock: () => now,
      request: (url, {form, headers}) async {
        calls.add(url.path);
        switch (url.toString()) {
          case 'https://slack.com/api/oauth.v2.user.access':
            expect(form, {
              'grant_type': 'authorization_code',
              'client_id': 'fixture-client',
              'client_secret': 'fixture-client-secret',
              'redirect_uri': _redirect.toString(),
              'code': 'fixture-code',
              'code_verifier': 'fixture-verifier',
              'resource': 'https://mcp.slack.com',
            });
            return {
              ..._token,
              'authed_user': {
                'id': 'U17',
                'scope': 'channels:read,channels:history',
              },
              'team': {'id': 'T28'},
            };
          case 'https://slack.com/api/auth.test':
            expect(form, isEmpty);
            expect(headers, {'Authorization': 'Bearer issued-access-token'});
            return _identity;
          default:
            fail('Unexpected provider request');
        }
      },
    );
    final grant = await _exchange(oauth, verifier: 'fixture-verifier');
    expect(calls, ['/api/oauth.v2.user.access', '/api/auth.test']);
    expect(grant.sameAccount(_previous), isTrue);
    expect(grant.valid, isTrue);
    expect(grant.accountLabel, 'reader');
    expect(grant.workspaceLabel, 'Catalog Desk');
    expect(grant.redirectUri, _redirect);
    expect(grant.expiresAt, now.add(const Duration(hours: 12)));
    expect(grant.refreshExpiresAt, isNull);
    expect(grant.scopes, ['channels:read', 'channels:history']);
  });

  test('回调必须使用已登记的 HTTPS 形式，换码需要应用密钥', () async {
    final oauth = OxMcpSlackOAuth(
      request: (_, {form, headers}) async =>
          fail('Unexpected provider request'),
    );
    expect(
      () => oauth.authorizationUri(
        clientId: 'fixture-client',
        redirectUri: Uri.parse('http://example.com/oauth/slack'),
        state: 'fixture-state',
      ),
      throwsA(isA<OxMcpOAuthError>()),
    );
    await expectLater(
      oauth.exchange(
        clientId: 'fixture-client',
        clientSecret: '',
        redirectUri: _redirect,
        code: 'fixture-code',
        verifier: 'fixture-verifier',
      ),
      throwsA(
        isA<OxMcpOAuthError>().having(
          (e) => e.message,
          'message',
          contains('Client Secret'),
        ),
      ),
    );
  });

  test('换码返回 bot 令牌时拒绝继续建立用户连接', () async {
    final oauth = OxMcpSlackOAuth(
      request: (url, {form, headers}) async {
        expect(url.path, '/api/oauth.v2.user.access');
        return {..._token, 'token_type': 'bot'};
      },
    );
    await expectLater(_exchange(oauth), throwsA(isA<OxMcpOAuthError>()));
  });

  test('令牌声明的工作区需要与 auth.test 核对结果一致', () async {
    final oauth = OxMcpSlackOAuth(
      request: (url, {form, headers}) async => url.path == '/api/auth.test'
          ? _identity
          : {
              ..._token,
              'team': {'id': 'T29'},
            },
    );
    await expectLater(_exchange(oauth), throwsA(isA<OxMcpOAuthError>()));
  });

  test('续期按用户端点换发令牌并保留应用登记信息', () async {
    final now = DateTime(2026, 1, 1, 0, 0, 0, 0, 125);
    final oauth = OxMcpSlackOAuth(
      clock: () => now,
      request: (url, {form, headers}) async {
        switch (url.toString()) {
          case 'https://slack.com/api/oauth.v2.user.access':
            expect(form, {
              'grant_type': 'refresh_token',
              'client_id': 'fixture-client',
              'client_secret': 'fixture-client-secret',
              'refresh_token': 'old-refresh-token',
              'resource': 'https://mcp.slack.com',
            });
            return _token;
          case 'https://slack.com/api/auth.test':
            expect(headers, {'Authorization': 'Bearer issued-access-token'});
            return _identity;
          default:
            fail('Unexpected provider request');
        }
      },
    );
    final next = await oauth.refresh(_previous);
    expect(next.sameAccount(_previous), isTrue);
    expect(next.sameRegistration(_previous), isTrue);
    expect(next.accessToken, 'issued-access-token');
    expect(next.refreshToken, 'issued-refresh-token');
    expect(
      next.expiresAt?.millisecondsSinceEpoch,
      now.add(const Duration(hours: 12)).millisecondsSinceEpoch,
    );
    expect(
      next.sameCredential(OxMcpOAuthGrant.fromSecretMap(next.toSecretMap())),
      isTrue,
    );
    expect(next.scopes, _previous.scopes);
  });

  for (final (field, value) in [('user_id', 'U18'), ('team_id', 'T29')]) {
    test('续期时 $field 改变会要求重新授权', () async {
      final oauth = OxMcpSlackOAuth(
        request: (url, {form, headers}) async => url.path == '/api/auth.test'
            ? {..._identity, field: value}
            : _token,
      );
      await expectLater(
        oauth.refresh(_previous),
        throwsA(
          isA<OxMcpOAuthError>()
              .having((e) => e.reauthorize, 'reauthorize', true)
              .having((e) => e.message, 'message', contains('已改变')),
        ),
      );
    });
  }

  test('续期失败返回重授权状态，隐去提供方错误详情', () async {
    final oauth = OxMcpSlackOAuth(
      request: (_, {form, headers}) async => {
        'ok': false,
        'error': 'invalid_refresh_token',
        'error_description': 'fixture-secret-detail',
      },
    );
    await expectLater(
      oauth.refresh(_previous),
      throwsA(
        isA<OxMcpOAuthError>()
            .having((e) => e.reauthorize, 'reauthorize', true)
            .having(
              (e) => e.toString(),
              'display',
              isNot(contains('fixture-secret-detail')),
            ),
      ),
    );
  });
}
