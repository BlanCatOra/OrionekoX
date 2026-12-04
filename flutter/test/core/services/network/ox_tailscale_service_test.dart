import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/network/ox_network_proxy.dart';
import 'package:orionekox/core/services/network/ox_tailscale_service.dart';

void main() {
  group('OxTailscaleService', () {
    test('applyStatusJson parses Tailscale IP, MagicDNS, and exitNodeOptions', () {
      final svc = OxTailscaleService.instance;
      addTearDown(svc.stop);

      svc.applyStatusJson({
        'backendState': 'Running',
        'tailscaleIps': ['100.64.0.42'],
        'magicDnsName': 'orionekox.tailnet.ts.net',
        'authUrl': '',
        'advertisingExitNode': true,
        'activeExitNode': '100.64.0.1',
        'peers': [
          {
            'id': 'p1',
            'hostName': 'home-gw',
            'dnsName': 'home-gw.tailnet.ts.net',
            'tailscaleIps': ['100.64.0.1'],
            'online': true,
            'exitNodeOption': true,
            'exitNode': true,
          },
          {
            'id': 'p2',
            'hostName': 'laptop',
            'dnsName': 'laptop.tailnet.ts.net',
            'tailscaleIps': ['100.64.0.2'],
            'online': false,
            'exitNodeOption': false,
            'exitNode': false,
          },
        ],
      });

      expect(svc.backendState, 'Running');
      expect(svc.tailscaleIp, '100.64.0.42');
      expect(svc.magicDnsName, 'orionekox.tailnet.ts.net');
      expect(svc.advertisingExitNode, isTrue);
      expect(svc.activeExitNode, '100.64.0.1');
      expect(svc.peers.length, 2);
      expect(svc.exitNodeOptions.length, 1);
      expect(svc.exitNodeOptions.first.hostName, 'home-gw');
    });

    test('control API sends Bearer token for /status, /prefs (Enable Exit Node), and /logout', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      Map<String, dynamic>? lastPrefs;
      var loggedOut = false;

      server.listen((req) async {
        expect(
          req.headers.value(HttpHeaders.authorizationHeader),
          'Bearer test-token-123',
        );
        if (req.uri.path == '/prefs' && req.method == 'POST') {
          final raw = await utf8.decodeStream(req);
          lastPrefs = Map<String, dynamic>.from(jsonDecode(raw) as Map);
          req.response.statusCode = 200;
          req.response.write('{"ok":true}');
        } else if (req.uri.path == '/status' && req.method == 'GET') {
          req.response.statusCode = 200;
          req.response.write(
            jsonEncode({
              'backendState': 'Running',
              'tailscaleIps': ['100.64.0.99'],
              'magicDnsName': 'ox.ts.net',
              'advertisingExitNode': lastPrefs?['advertiseExitNode'] == true,
              'activeExitNode': lastPrefs?['exitNode'] ?? '',
              'peers': const [],
            }),
          );
        } else if (req.uri.path == '/logout' && req.method == 'POST') {
          loggedOut = true;
          req.response.statusCode = 200;
          req.response.write('{"ok":true}');
        } else {
          req.response.statusCode = 404;
        }
        await req.response.close();
      });

      final svc = OxTailscaleService.instance;
      addTearDown(svc.stop);
      svc.attachControlEndpointForTest(server.port, 'test-token-123');

      await svc.applyLivePrefs(
        const OxTailscaleConfig(
          enableExitNode: true,
          exitNode: '100.64.0.1',
          allowLanAccess: true,
          acceptDns: true,
        ),
      );
      expect(lastPrefs?['advertiseExitNode'], isTrue);
      expect(lastPrefs?['exitNode'], '100.64.0.1');
      expect(lastPrefs?['allowLanAccess'], isTrue);

      await svc.refreshStatus();
      expect(svc.tailscaleIp, '100.64.0.99');
      expect(svc.advertisingExitNode, isTrue);

      await svc.logout();
      expect(loggedOut, isTrue);
    });
  });
}
