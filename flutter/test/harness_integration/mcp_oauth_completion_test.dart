import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';
import 'package:orionekox/core/services/credentials/ox_mcp_oauth_models.dart';
import 'package:orionekox/core/services/credentials/ox_mcp_oauth_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/tools/ox_mcp_connector_presets.dart';
import 'package:orionekox/core/services/tools/ox_mcp_server_config.dart';

import '../data_migration/synthetic_keyed_vault.dart';

const _email = 'oauth-reader@example.test';
const _scope = 'https://www.googleapis.com/auth/gmail.readonly';
const _callbackCode = 'fixture-browser-code';
const _renewedAccess = 'fixture-rotated-access';
const _renewedRefresh = 'fixture-rotated-refresh';

Future<({int status, String body})> _visit(Uri url) async {
  final client = HttpClient();
  try {
    final response = await (await client.getUrl(url)).close();
    return (
      status: response.statusCode,
      body: await response.transform(utf8.decoder).join(),
    );
  } finally {
    client.close(force: true);
  }
}

Map<String, dynamic> _tokens() => {
  'access_token': _renewedAccess,
  'refresh_token': _renewedRefresh,
  'token_type': 'Bearer',
  'scope': _scope,
  'expires_in': 3600,
};

OxMcpServerConfig _stored(String owner) => OxMcpServerConfig(
  id: 'gmail-account',
  name: 'Gmail',
  command: '',
  transport: OxMcpTransport.streamableHttp,
  endpoint: OxMcpConnectorPreset.gmail.endpoint,
  presetId: OxMcpConnectorPreset.gmail.name,
  agentIds: {owner},
  oauth: OxMcpOAuthGrant(
    preset: OxMcpConnectorPreset.gmail,
    clientId: 'fixture-desktop-client',
    clientSecret: 'fixture-desktop-secret',
    accessToken: 'fixture-old-access',
    refreshToken: 'fixture-old-refresh',
    accountId: _email,
    accountLabel: _email,
    expiresAt: DateTime.now().subtract(const Duration(seconds: 10)),
    scopes: const [_scope],
  ),
);

void main() {
  test('Gmail 本机回调核对路径和 state，只把有效单次回调交给 S256 换码', () async {
    late Uri opened;
    var exchanges = 0;
    final service = OxMcpOAuthService(
      request: (uri, {form, headers}) async {
        if (uri.host == 'gmail.googleapis.com') {
          expect(headers?['Authorization'], 'Bearer $_renewedAccess');
          return {'emailAddress': _email};
        }
        expect(uri.host, 'oauth2.googleapis.com');
        exchanges++;
        final verifier = form!['code_verifier']!;
        expect(form['code'], _callbackCode);
        expect(form['redirect_uri'], opened.queryParameters['redirect_uri']);
        final challenge = base64UrlEncode(
          sha256.convert(ascii.encode(verifier)).bytes,
        ).split('=').first;
        expect(opened.queryParameters['code_challenge'], challenge);
        return _tokens();
      },
    );
    final grant = await service.authorize(
      OxMcpConnectorPreset.gmail,
      clientId: 'fixture-desktop-client',
      clientSecret: 'fixture-desktop-secret',
      operation: OxMcpOAuthOperation(),
      present: (uri, {userCode}) async {
        opened = uri;
        final redirect = Uri.parse(uri.queryParameters['redirect_uri']!);
        final state = uri.queryParameters['state']!;
        expect(redirect.host, '127.0.0.1');
        expect(uri.queryParameters['code_challenge_method'], 'S256');
        expect(
          (await _visit(
            redirect.replace(
              queryParameters: {'state': 'unrelated', 'code': _callbackCode},
            ),
          )).status,
          400,
        );
        expect(
          (await _visit(
            redirect.replace(
              path: '/unrelated',
              queryParameters: {'state': state, 'code': _callbackCode},
            ),
          )).status,
          400,
        );
        final result = await _visit(
          redirect.replace(
            queryParameters: {'state': state, 'code': _callbackCode},
          ),
        );
        expect(result.status, 200);
        expect(result.body, isNot(contains(_callbackCode)));
        expect(result.body, isNot(contains(_renewedAccess)));
      },
    );
    expect(exchanges, 1);
    expect(grant.accountLabel, _email);
    expect(grant.refreshToken, _renewedRefresh);
  });

  test('Slack 拒绝与已登记 HTTPS 回调不匹配的链接', () async {
    final service = OxMcpOAuthService(
      request: (uri, {form, headers}) async {
        fail('回调无效时不交换令牌');
      },
    );
    late String state;
    await expectLater(
      service.authorize(
        OxMcpConnectorPreset.slack,
        clientId: '123.456',
        clientSecret: 'fixture-slack-secret',
        redirectUri: Uri.parse('https://example.test/oauth/callback'),
        operation: OxMcpOAuthOperation(),
        present: (uri, {userCode}) async {
          state = uri.queryParameters['state']!;
        },
        readRedirect: () async => Uri.https(
          'different.example.test',
          '/oauth/callback',
          {'state': state, 'code': _callbackCode},
        ),
      ),
      throwsA(
        isA<OxMcpOAuthError>().having((e) => e.message, '原因', contains('不匹配')),
      ),
    );
  });

  test('取消后关闭 Gmail 本机回调并拒绝迟到链接', () async {
    final shown = Completer<Uri>();
    final operation = OxMcpOAuthOperation();
    final service = OxMcpOAuthService(
      request: (uri, {form, headers}) async {
        fail('取消后不访问授权服务');
      },
    );
    final auth = service.authorize(
      OxMcpConnectorPreset.gmail,
      clientId: 'fixture-desktop-client',
      clientSecret: 'fixture-desktop-secret',
      operation: operation,
      present: (url, {userCode}) async => shown.complete(url),
    );
    final received = await shown.future;
    final redirect = Uri.parse(received.queryParameters['redirect_uri']!);
    final ended = expectLater(auth, throwsA(isA<OxMcpOAuthError>()));
    operation.cancel();
    await ended;
    await expectLater(
      HttpClient().getUrl(redirect),
      throwsA(isA<SocketException>()),
    );
  });

  for (final removeWhileWaiting in [false, true]) {
    test(removeWhileWaiting ? '撤下连接后忽略迟到续期' : '并发连接共用一次续期并原子保存', () async {
      final directory = await Directory.systemTemp.createTemp(
        'ox-oauth-renew-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final opened = Completer<void>();
      final issue = Completer<void>();
      int exchanges = 0;
      final service = OxMcpOAuthService(
        request: (uri, {form, headers}) async {
          if (uri.host == 'gmail.googleapis.com')
            return {'emailAddress': _email};
          expect(form?['refresh_token'], 'fixture-old-refresh');
          expect(form?['grant_type'], 'refresh_token');
          if (exchanges++ == 0) opened.complete();
          await issue.future;
          return _tokens();
        },
      );
      final path = '${directory.path}/state.json';
      final vault = SyntheticKeyedVault();
      final disk = OxPersistenceService(filePath: path, vaultClient: vault);
      final app = OxAppProviders(persistence: disk, mcpOAuth: service);
      addTearDown(app.dispose);
      final draft = _stored(app.currentAgentId);
      expect(await app.saveMcpServer(draft, approveLaunch: true), isTrue);
      final previous = app.mcpServers.single;
      expect(
        previous.connectionHeaders['Authorization'],
        'Bearer fixture-old-access',
      );
      expect(
        previous.copyWith(endpoint: 'https://other.example.test/mcp').hasTarget,
        isFalse,
      );
      expect(
        previous
            .copyWith(endpoint: 'https://other.example.test/mcp')
            .connectionHeaders,
        isEmpty,
      );
      Future<bool> connect() => HttpOverrides.runZoned(
        () => app.connectMcpServer(draft.id),
        createHttpClient: (_) =>
            throw const SocketException('Fixture endpoint unavailable'),
      );
      final first = connect();
      await opened.future;
      final second = connect();
      if (removeWhileWaiting) {
        expect(
          await app.removeMcpServerAsync(draft.id, expected: previous),
          isTrue,
        );
      }
      issue.complete();
      expect(await Future.wait([first, second]), [false, false]);
      expect(exchanges, 1);
      final recorded = await File(path).readAsString();
      expect(recorded, isNot(contains(_renewedAccess)));
      expect(recorded, isNot(contains(_renewedRefresh)));
      if (removeWhileWaiting) {
        expect(app.mcpServers, isEmpty);
        expect(recorded, isNot(contains('"oauth":')));
      } else {
        final current = app.mcpServers.single;
        expect(current.launchGrant, previous.launchGrant);
        expect(current.agentIds, previous.agentIds);
        expect(current.oauth?.refreshToken, _renewedRefresh);
        expect(
          current.connectionHeaders['Authorization'],
          'Bearer $_renewedAccess',
        );
        final raw =
            (jsonDecode(recorded)['mcpServers'] as List).single
                as Map<String, dynamic>;
        expect(isOxVaultWrapped(raw['oauth']), isTrue);
        final locked = OxMcpServerConfig.fromJson(raw);
        expect(locked.usesOAuth, isTrue);
        expect(locked.hasTarget, isFalse);
        expect(locked.connectionHeaders, isEmpty);
      }
    });
  }
}
