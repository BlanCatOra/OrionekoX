import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/harness/harness.dart';

import '../data_migration/synthetic_keyed_vault.dart';

const _primaryId = 'oxd_0000000000000001';
const _alternateId = 'oxd_0000000000000002';
const _alias = 'oxg_1234567890abcdef1234567890abcdef';
const _turn = '0123456789abcdef0123456789abcdef';
const _approval = 'fedcba9876543210fedcba9876543210';
final _primaryToken = 'oxdt_${'P' * 43}';
final _alternateToken = 'oxdt_${'A' * 43}';
final _ticket = 'oxgl_${'T' * 43}';
final _receipt = 'R' * 43;

bool _hasOpenSsl() {
  try {
    return Process.runSync('openssl', ['version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

class _Host {
  _Host(this.key, this.modulus);

  final String key, modulus;
  late final HttpServer primary, alternate;
  var primaryOffline = false, alternateOffline = false;
  var loseAccept = false, badPrimaryProof = false, badAlternateProof = false;
  var linked = false, submitted = false, approved = false;
  final privateRequests = <(bool, String)>[];
  int linkAccepts = 0;

  String endpoint(HttpServer server) => 'http://127.0.0.1:${server.port}';

  OxHarnessConnectionConfig get source => OxHarnessConnectionConfig(
    harness: 'codex',
    endpoint: endpoint(primary),
    token: _primaryToken,
  );

  Future<void> listen() async {
    primary = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    alternate = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    primary.listen((request) => serve(request, false));
    alternate.listen((request) => serve(request, true));
  }

  Future<String> sign(String message) async {
    final process = await Process.start('openssl', [
      'dgst',
      '-sha256',
      '-sign',
      key,
    ]);
    process.stdin.write(message);
    await process.stdin.close();
    final bytes = await process.stdout.expand((chunk) => chunk).toList();
    expect(await process.exitCode, 0);
    return bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  }

  Future<void> serve(HttpRequest request, bool backup) async {
    final response = request.response..headers.contentType = ContentType.json;
    final path = request.uri.path;
    final raw = await utf8.decoder.bind(request).join();
    final body = raw.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(raw) as Map<String, dynamic>;
    final token = backup ? _alternateToken : _primaryToken;
    try {
      if (backup ? alternateOffline : primaryOffline) {
        response.statusCode = 503;
        return;
      }
      if (path == '/v1/pairing/redeem') {
        expect(backup, isTrue);
        expect(request.headers.value(HttpHeaders.authorizationHeader), isNull);
        expect(body, {'code': '123456', 'name': 'Reading phone'});
        response.statusCode = 201;
        response.write(
          jsonEncode({
            'ok': true,
            'device': {'id': _alternateId, 'name': 'Reading phone'},
            'token': _alternateToken,
          }),
        );
        return;
      }
      expect(
        request.headers.value(HttpHeaders.authorizationHeader),
        'Bearer $token',
      );
      if (path == '/v1/host-identity') {
        final nonce = request.uri.queryParameters['nonce'];
        final proof = backup ? badAlternateProof : badPrimaryProof;
        response.write(
          jsonEncode({
            'ok': true,
            'proof': proof
                ? '0' * 512
                : await sign(
                    'ox-host-continuity-v1:$nonce:$token:${endpoint(backup ? alternate : primary)}',
                  ),
          }),
        );
        return;
      }
      if (path == '/v1/gui-link') {
        final data = <String, dynamic>{'ok': true};
        if (request.method == 'GET') {
          data.addAll({
            'device_id': backup ? _alternateId : _primaryId,
            'primary_id': !linked && backup ? _alternateId : _primaryId,
            'alternate_id': linked ? _alternateId : null,
            'continuity_public_key': modulus,
          });
        } else {
          expect(body, {'alternate_id': _alternateId});
          if (request.method == 'DELETE') {
            linked = false;
          } else {
            expect(backup, isFalse);
            data['link_ticket'] = _ticket;
          }
        }
        response.write(jsonEncode(data));
        return;
      }
      if (path == '/v1/gui-link/accept') {
        expect(backup, isTrue);
        expect(body, {'link_ticket': _ticket});
        linkAccepts++;
        linked = true;
        if (loseAccept) {
          alternateOffline = true;
          response.statusCode = 503;
        } else {
          response.write('{"ok":true}');
        }
        return;
      }
      privateRequests.add((backup, path.split('/').last));
      if (path.endsWith('/gui-shares')) {
        response.write(
          jsonEncode({
            'ok': true,
            'sessions': [
              {
                'session_id': _alias,
                'harness': 'codex',
                'model': 'fixture',
                'title': 'Reading notes',
                'receipt': _receipt,
                'after': 0,
                'expires_in': 800,
                'supports_turn_replay': true,
                'supports_approvals': true,
              },
            ],
          }),
        );
        return;
      }
      expect(body['receipt'], _receipt);
      if (path.endsWith('/gui-continuations')) {
        expect(body['turn_id'], _turn);
        expect(submitted, isFalse);
        submitted = true;
        primaryOffline = true;
        response.statusCode = 503;
      } else if (path.endsWith('/gui-history')) {
        response.write(
          jsonEncode({
            'ok': true,
            'session_id': _alias,
            'harness': 'codex',
            'after': submitted ? 1 : 0,
            'retained_after': 0,
            'next_after': approved ? 1 : 0,
            'has_more': false,
            'continuations': [
              if (submitted)
                {
                  'seq': 1,
                  'turn_id': _turn,
                  'status': approved ? 'completed' : 'running',
                  'created_at': 100,
                  'finished_at': approved ? 101 : null,
                  'user_text': 'Review the notes',
                  'assistant_text': approved ? 'The notes are ready.' : '',
                },
            ],
          }),
        );
      } else if (path.endsWith('/gui-permission')) {
        expect(body, {
          'receipt': _receipt,
          'turn_id': _turn,
          'approval_id': _approval,
          'decision': 'allow_once',
        });
        expect(approved, isFalse);
        approved = true;
        response.write('{"ok":true}');
      } else {
        throw StateError('Unexpected shared request');
      }
    } finally {
      await response.close();
    }
  }
}

void main() {
  late Directory root;
  late _Host host;
  final vault = SyntheticKeyedVault();
  OxHarnessService app() => OxHarnessService.withRoot(root, routeVault: vault);

  Future<void> pair(OxHarnessService service) => service.pairGuiBackup(
    host.source,
    endpoint: host.endpoint(host.alternate),
    code: '123456',
    name: 'Reading phone',
    stillCurrent: () => true,
    call: OxHarnessCall(),
  );

  group('共享会话备用连接', () {
    setUp(() async {
      root = await Directory.systemTemp.createTemp('ox-gui-routes-test-');
      final key = '${root.path}/key.pem';
      final created = await Process.run('openssl', [
        'genpkey',
        '-algorithm',
        'RSA',
        '-pkeyopt',
        'rsa_keygen_bits:2048',
        '-out',
        key,
      ]);
      expect(created.exitCode, 0);
      final public = await Process.run('openssl', [
        'rsa',
        '-in',
        key,
        '-modulus',
        '-noout',
      ]);
      expect(public.exitCode, 0);
      host = _Host(
        key,
        (public.stdout as String).trim().split('=').last.toLowerCase(),
      );
      await host.listen();
    });

    tearDown(() async {
      await host.primary.close(force: true);
      await host.alternate.close(force: true);
      await root.delete(recursive: true);
    });

    test('冷启动恢复已接受的配对并按原轮审批，发送与审批各一次', () async {
      host.loseAccept = true;
      await expectLater(
        pair(app()),
        throwsA(isA<OxGuiConnectionInterrupted>()),
      );
      expect(host.linked, isTrue);
      expect(host.linkAccepts, 1);
      host.alternateOffline = false;
      final service = app();
      expect(
        await service.guiBackupEndpoint(host.source),
        host.endpoint(host.alternate),
      );
      final share = (await service.listGuiShares(
        host.source,
        call: OxHarnessCall(),
      )).single;
      await expectLater(
        service.continueGuiShare(
          host.source,
          share,
          after: 0,
          turnId: _turn,
          text: 'Review the notes',
          call: OxHarnessCall(),
          onText: (_) {},
        ),
        throwsA(isA<OxGuiConnectionInterrupted>()),
      );
      final during = await service.readGuiHistory(
        host.source,
        share,
        after: 0,
        call: OxHarnessCall(),
      );
      expect(during.turns.single.turnId, _turn);
      expect(
        service.activeGuiBackupEndpoint(host.source),
        host.endpoint(host.alternate),
      );
      await service.decideGuiPermission(
        host.source,
        share,
        turnId: _turn,
        approvalId: _approval,
        allow: true,
        call: OxHarnessCall(),
      );
      host.primaryOffline = false;
      host.alternateOffline = true;
      final done = await service.readGuiHistory(
        host.source,
        share,
        after: 0,
        call: OxHarnessCall(),
      );
      expect(service.activeGuiBackupEndpoint(host.source), isNull);
      expect(done.turns.single.assistantText, 'The notes are ready.');
      expect(host.privateRequests, [
        (false, 'gui-shares'),
        (false, 'gui-continuations'),
        (true, 'gui-history'),
        (true, 'gui-permission'),
        (false, 'gui-history'),
      ]);
      expect(host.linkAccepts, 1);
    });

    test('活动地址更换 Host 公钥时，同一分享回执和待处理审批仍留在本机', () async {
      final service = app();
      await pair(service);
      host.primaryOffline = true;
      final share = (await service.listGuiShares(
        host.source,
        call: OxHarnessCall(),
      )).single;
      expect(
        service.activeGuiBackupEndpoint(host.source),
        host.endpoint(host.alternate),
      );
      host.badAlternateProof = true;
      await expectLater(
        service.decideGuiPermission(
          host.source,
          share,
          turnId: _turn,
          approvalId: _approval,
          allow: true,
          call: OxHarnessCall(),
        ),
        throwsA(isA<OxHarnessException>()),
      );
      host.badAlternateProof = false;
      host.alternateOffline = true;
      host.primaryOffline = false;
      host.badPrimaryProof = true;
      Future<void> read() => service.readGuiHistory(
        host.source,
        share,
        after: 0,
        call: OxHarnessCall(),
      );
      await expectLater(read(), throwsA(isA<OxHarnessException>()));
      await expectLater(read(), throwsA(isA<OxHarnessException>()));
      expect(
        service.activeGuiBackupEndpoint(host.source),
        host.endpoint(host.alternate),
      );
      expect(host.privateRequests, [(true, 'gui-shares')]);
    });
  }, skip: !_hasOpenSsl());
}
