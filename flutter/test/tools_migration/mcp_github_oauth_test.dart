import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/credentials/ox_mcp_oauth_github.dart';
import 'package:orionekox/core/services/credentials/ox_mcp_oauth_models.dart';
import 'package:orionekox/core/services/tools/ox_mcp_connector_presets.dart';

const _device = {
  'device_code': 'device-code-for-polling',
  'user_code': 'ZXCV-1234',
  'verification_uri': 'https://github.com/login/device',
  'expires_in': 900,
  'interval': 5,
};
const _token = {
  'access_token': 'issued-access-token',
  'refresh_token': 'issued-refresh-token',
  'expires_in': 28800,
  'refresh_token_expires_in': 15897600,
  'token_type': 'bearer',
};
const _previous = OxMcpOAuthGrant(
  preset: OxMcpConnectorPreset.github,
  clientId: 'fixture-client',
  accessToken: 'old-access-token',
  refreshToken: 'old-refresh-token',
  accountId: '17',
  accountLabel: 'old-reader',
  scopes: ['read:user'],
);

void main() {
  test('设备授权核对固定端点、轮询间隔和令牌归属', () async {
    final steps = <String>[];
    final pauses = <int>[];
    var now = DateTime.utc(2026, 1, 1);
    final queued = <Map<String, dynamic>>[
      {'error': 'authorization_pending'},
      {'error': 'slow_down', 'interval': 12},
      {'error': 'slow_down'},
      {..._token, 'scope': ''},
    ];
    final oauth = OxMcpGitHubOAuth(
      clock: () => now,
      wait: (delay) async {
        pauses.add(delay.inSeconds);
        now = now.add(delay);
      },
      request: (url, {form, headers}) async {
        steps.add(url.path);
        switch (url.toString()) {
          case 'https://github.com/login/device/code':
            expect(form, {
              'client_id': 'fixture-client',
              'scope': 'offline_access',
            });
            expect(headers?['Accept'], 'application/json');
            return _device;
          case 'https://github.com/login/oauth/access_token':
            expect(form, {
              'client_id': 'fixture-client',
              'grant_type': 'urn:ietf:params:oauth:grant-type:device_code',
              'device_code': 'device-code-for-polling',
            });
            expect(headers?['Accept'], 'application/json');
            return queued.removeAt(0);
          case 'https://api.github.com/user':
            expect(form, isNull);
            expect(headers?['Authorization'], 'Bearer issued-access-token');
            return {'id': 17, 'login': 'reader'};
          default:
            fail('Unexpected provider request');
        }
      },
    );
    var presentations = 0;
    final grant = await oauth.authorize(
      clientId: ' fixture-client ',
      operation: OxMcpOAuthOperation(),
      present: (uri, {userCode}) async {
        presentations++;
        expect(uri, Uri.https('github.com', '/login/device'));
        expect(userCode, _device['user_code']);
      },
    );
    expect(pauses, [5, 5, 12, 17]);
    expect(presentations, 1);
    expect(steps.first, '/login/device/code');
    expect(steps.last, '/user');
    expect(
      steps.where((step) => step == '/login/oauth/access_token'),
      hasLength(4),
    );
    expect(grant.preset, OxMcpConnectorPreset.github);
    expect(grant.accountId, '17');
    expect(grant.accountLabel, 'reader');
    expect(grant.scopes, isEmpty);
    expect(grant.expiresAt, now.add(const Duration(hours: 8)));
    expect(grant.refreshExpiresAt, now.add(const Duration(seconds: 15897600)));
    expect(grant.refreshToken, 'issued-refresh-token');
    expect(grant.valid, isTrue);
  });

  test('取消设备授权时停止等待并禁止后续轮询', () async {
    final operation = OxMcpOAuthOperation();
    final waiting = Completer<void>();
    final release = Completer<void>();
    var requests = 0;
    final oauth = OxMcpGitHubOAuth(
      request: (url, {form, headers}) async {
        requests++;
        return _device;
      },
      wait: (_) {
        waiting.complete();
        return release.future;
      },
    );
    final rejected = expectLater(
      oauth.authorize(
        clientId: 'fixture-client',
        operation: operation,
        present: (_, {userCode}) async {},
      ),
      throwsA(
        isA<OxMcpOAuthError>().having(
          (e) => e.message,
          'message',
          contains('已取消'),
        ),
      ),
    );
    await waiting.future;
    operation.cancel();
    await rejected.timeout(const Duration(seconds: 1));
    expect(requests, 1);
    release.complete();
  });

  test('设备码到期时在截止点结束，不发送迟到的轮询', () async {
    var now = DateTime.utc(2026, 1, 1);
    var requests = 0;
    final oauth = OxMcpGitHubOAuth(
      request: (url, {form, headers}) async {
        requests++;
        return {..._device, 'expires_in': 3};
      },
      clock: () => now,
      wait: (delay) async {
        expect(delay, const Duration(seconds: 3));
        now = now.add(delay);
      },
    );
    await expectLater(
      oauth.authorize(
        clientId: 'fixture-client',
        operation: OxMcpOAuthOperation(),
        present: (_, {userCode}) async {},
      ),
      throwsA(
        isA<OxMcpOAuthError>().having(
          (e) => e.reauthorize,
          'reauthorize',
          true,
        ),
      ),
    );
    expect(requests, 1);
  });

  test('设备回执中的其他主机地址不会交给浏览器', () async {
    final oauth = OxMcpGitHubOAuth(
      request: (url, {form, headers}) async => {
        ..._device,
        'verification_uri': 'https://example.com/login/device',
      },
    );
    await expectLater(
      oauth.authorize(
        clientId: 'fixture-client',
        operation: OxMcpOAuthOperation(),
        present: (_, {userCode}) async => fail('Unexpected browser launch'),
      ),
      throwsA(isA<OxMcpOAuthError>()),
    );
  });

  test('续期按设备授权参数换发令牌，核对稳定账户 ID', () async {
    final clock = DateTime(2026, 1, 1, 0, 0, 0, 0, 125);
    final oauth = OxMcpGitHubOAuth(
      clock: () => clock,
      request: (url, {form, headers}) async {
        switch (url.toString()) {
          case 'https://github.com/login/oauth/access_token':
            expect(form, {
              'client_id': 'fixture-client',
              'grant_type': 'refresh_token',
              'refresh_token': 'old-refresh-token',
            });
            expect(headers?['Accept'], 'application/json');
            return _token;
          case 'https://api.github.com/user':
            expect(headers?['Authorization'], 'Bearer issued-access-token');
            return {'id': 17, 'login': 'new-reader'};
          default:
            fail('Unexpected provider request');
        }
      },
    );
    final next = await oauth.refresh(_previous);
    expect(next.sameAccount(_previous), isTrue);
    expect(next.accountLabel, 'new-reader');
    expect(next.scopes, _previous.scopes);
    expect(next.accessToken, 'issued-access-token');
    expect(next.refreshToken, 'issued-refresh-token');
    expect(
      next.expiresAt?.millisecondsSinceEpoch,
      clock.add(const Duration(hours: 8)).millisecondsSinceEpoch,
    );
    expect(
      next.sameCredential(OxMcpOAuthGrant.fromSecretMap(next.toSecretMap())),
      isTrue,
    );
  });

  test('续期发现其他账户时拒绝替换原授权', () async {
    final oauth = OxMcpGitHubOAuth(
      request: (url, {form, headers}) async =>
          form != null ? _token : {'id': 18, 'login': 'another-reader'},
    );
    await expectLater(
      oauth.refresh(_previous),
      throwsA(
        isA<OxMcpOAuthError>()
            .having((e) => e.reauthorize, 'reauthorize', true)
            .having((e) => e.message, 'message', contains('账户已改变')),
      ),
    );
  });

  test('服务拒绝续期时只报告可重授权状态', () async {
    final oauth = OxMcpGitHubOAuth(
      request: (url, {form, headers}) async => {
        'error': 'bad_refresh_token',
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
