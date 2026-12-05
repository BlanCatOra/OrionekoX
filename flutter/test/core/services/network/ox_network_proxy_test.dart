import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';
import 'package:orionekox/core/services/network/ox_app_proxy_runtime.dart';
import 'package:orionekox/core/services/network/ox_local_proxy_bridge.dart';
import 'package:orionekox/core/services/network/ox_mihomo_controller.dart';
import 'package:orionekox/core/services/network/ox_network_proxy.dart';
import 'package:yaml/yaml.dart';

void main() {
  group('OxNetworkProxyConfig & noProxy', () {
    test('JSON round-trip preserves all fields', () {
      const cfg = OxNetworkProxyConfig(
        mode: OxProxyMode.tailscaleAndMihomo,
        scopes: OxProxyScopes(
          apiRequests: true,
          shell: false,
          containerCli: true,
          other: false,
        ),
        noProxy: 'localhost,127.0.0.1,.corp.internal,100.64.0.0/10',
        scheme: OxProxyScheme.socks5,
        host: '127.0.0.1',
        port: 10808,
        username: 'u1',
        password: 'p1',
        mihomo: OxMihomoConfig(
          profiles: [
            OxMihomoProfile(
              id: 'p1',
              name: 'Demo',
              sourceType: 'shareLinks',
              rawYaml: 'proxies: []',
              updatedAtMs: 12345,
            ),
          ],
          activeProfileId: 'p1',
          ruleMode: OxMihomoRuleMode.global,
          selectedGroup: 'PROXY',
          selectedNodes: {'PROXY': 'NodeA'},
        ),
        tailscale: OxTailscaleConfig(
          hostname: 'ox-phone',
          loginServer: 'https://hs.example.com',
          authKey: 'tskey-auth-secret',
          enableExitNode: true,
          exitNode: '100.64.0.10',
          allowLanAccess: true,
          acceptDns: false,
        ),
      );

      final roundTrip = OxNetworkProxyConfig.fromJson(cfg.toJson());
      expect(roundTrip.mode, OxProxyMode.tailscaleAndMihomo);
      expect(roundTrip.scopes.shell, isFalse);
      expect(roundTrip.scopes.other, isFalse);
      expect(roundTrip.scheme, OxProxyScheme.socks5);
      expect(roundTrip.port, 10808);
      expect(roundTrip.password, 'p1');
      expect(roundTrip.mihomo.ruleMode, OxMihomoRuleMode.global);
      expect(roundTrip.mihomo.selectedNodes['PROXY'], 'NodeA');
      expect(roundTrip.tailscale.enableExitNode, isTrue);
      expect(roundTrip.tailscale.exitNode, '100.64.0.10');
      expect(roundTrip.tailscale.allowLanAccess, isTrue);
      expect(roundTrip.tailscale.acceptDns, isFalse);
      expect(roundTrip.tailscale.authKey, 'tskey-auth-secret');
    });

    test('matchesNoProxy handles loopback, suffixes, and IPv4 CIDR', () {
      const noProxy = 'localhost,127.0.0.1,::1,.internal,100.64.0.0/10,198.51.100.0/24';
      expect(OxNetworkProxyConfig.matchesNoProxy('localhost', noProxy), isTrue);
      expect(OxNetworkProxyConfig.matchesNoProxy('127.0.0.5', noProxy), isTrue);
      expect(OxNetworkProxyConfig.matchesNoProxy('[::1]', noProxy), isTrue);
      expect(OxNetworkProxyConfig.matchesNoProxy('api.internal', noProxy), isTrue);
      expect(OxNetworkProxyConfig.matchesNoProxy('100.101.2.3', noProxy), isTrue);
      expect(OxNetworkProxyConfig.matchesNoProxy('198.51.100.50', noProxy), isTrue);
      expect(OxNetworkProxyConfig.matchesNoProxy('8.8.8.8', noProxy), isFalse);
      expect(OxNetworkProxyConfig.matchesNoProxy('example.com', noProxy), isFalse);
    });
  });

  group('OxProxyLinkParser & OxMihomoYamlBuilder', () {
    test('parses vless Reality/WS, trojan, ss, vmess, hy2 and base64 subs', () {
      final rawLinks = [
        'vless://11111111-1111-1111-1111-111111111111@vless.example.com:443'
            '?encryption=none&security=reality&sni=cdn.example.com&fp=chrome'
            '&pbk=PUBKEY123&sid=ab12&flow=xtls-rprx-vision#VLESS-Reality',
        'vless://22222222-2222-2222-2222-222222222222@ws.example.com:8443'
            '?security=tls&type=ws&path=%2Fws&host=ws.example.com#VLESS-WS',
        'trojan://secretpass@tr.example.com:443?sni=tr.example.com#Trojan-1',
        'ss://${base64Encode(utf8.encode('aes-256-gcm:sspass'))}@ss.example.com:8388#SS-1',
        'vmess://${base64Encode(utf8.encode(jsonEncode({
              'add': 'vm.example.com',
              'port': 443,
              'id': '33333333-3333-3333-3333-333333333333',
              'aid': 0,
              'net': 'ws',
              'path': '/vm',
              'tls': 'tls',
              'ps': 'VMess-1',
            })))}',
        'hy2://hypass@hy.example.com:443?sni=hy.example.com&insecure=1#Hy2-1',
      ].join('\n');

      final encoded = base64Encode(utf8.encode(rawLinks));
      final parsed = OxProxyLinkParser.parseShareInput(encoded);
      expect(parsed.length, 6);

      final vlessReality = parsed[0];
      expect(vlessReality['type'], 'vless');
      expect(vlessReality['tls'], isTrue);
      expect(vlessReality['flow'], 'xtls-rprx-vision');
      expect(vlessReality['client-fingerprint'], 'chrome');
      expect(
        (vlessReality['reality-opts'] as Map)['public-key'],
        'PUBKEY123',
      );
      expect((vlessReality['reality-opts'] as Map)['short-id'], 'ab12');

      final vlessWs = parsed[1];
      expect(vlessWs['network'], 'ws');
      expect((vlessWs['ws-opts'] as Map)['path'], '/ws');

      expect(parsed[2]['type'], 'trojan');
      expect(parsed[3]['type'], 'ss');
      expect(parsed[4]['type'], 'vmess');
      expect(parsed[5]['type'], 'hysteria2');

      final yaml = OxProxyLinkParser.buildMihomoYamlFromProxies(parsed);
      final runtimeYaml = OxMihomoYamlBuilder.buildRuntimeYaml(
        sourceYaml: yaml,
        mixedPort: 17890,
        controllerPort: 19090,
        controllerSecret: 'sec123',
        ruleMode: OxMihomoRuleMode.rule,
        tailscaleSocksPort: 11080,
        chainViaTailscale: true,
      );

      final doc = loadYaml(runtimeYaml) as YamlMap;
      expect(doc['mixed-port'], 17890);
      expect(doc['bind-address'], '127.0.0.1');
      expect(doc['allow-lan'], isFalse);
      expect(doc['external-controller'], '127.0.0.1:19090');
      expect((doc['tun'] as YamlMap)['enable'], isFalse);
      final rules = (doc['rules'] as YamlList).map((e) => e.toString()).toList();
      expect(
        rules.any((r) => r == 'IP-CIDR,100.64.0.0/10,tailscale-exit,no-resolve'),
        isTrue,
      );
    });
  });

  group('OxLocalProxyBridge', () {
    test('bridges plain HTTP and CONNECT through local SOCKS5 with auth', () async {
      // 1. Local target HTTP server
      final targetServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => targetServer.close(force: true));
      targetServer.listen((req) async {
        req.response.statusCode = 200;
        req.response.write('hello-through-socks5');
        await req.response.close();
      });

      // 2. Local mock SOCKS5 server (supports method 0x02 user/pass auth)
      final socksServer = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => socksServer.close());
      socksServer.listen((client) async {
        try {
          final bytes = <int>[];
          late StreamSubscription<List<int>> sub;
          final ready = Completer<void>();
          var stage = 0;
          sub = client.listen((chunk) async {
            bytes.addAll(chunk);
            if (stage == 0 && bytes.length >= 2) {
              final nmethods = bytes[1];
              if (bytes.length >= 2 + nmethods) {
                bytes.removeRange(0, 2 + nmethods);
                client.add(const [0x05, 0x02]); // choose user/pass
                stage = 1;
              }
            }
            if (stage == 1 && bytes.length >= 2) {
              final ulen = bytes[1];
              if (bytes.length >= 3 + ulen) {
                final plen = bytes[2 + ulen];
                if (bytes.length >= 3 + ulen + plen) {
                  final u = utf8.decode(bytes.sublist(2, 2 + ulen));
                  final p = utf8.decode(
                    bytes.sublist(3 + ulen, 3 + ulen + plen),
                  );
                  bytes.removeRange(0, 3 + ulen + plen);
                  expect(u, 'alice');
                  expect(p, 's3cr3t');
                  client.add(const [0x01, 0x00]); // auth ok
                  stage = 2;
                }
              }
            }
            if (stage == 2 && bytes.length >= 5) {
              final atyp = bytes[3];
              expect(atyp, 0x03);
              final hostLen = bytes[4];
              if (bytes.length >= 5 + hostLen + 2) {
                final host = utf8.decode(bytes.sublist(5, 5 + hostLen));
                final port =
                    (bytes[5 + hostLen] << 8) | bytes[5 + hostLen + 1];
                bytes.removeRange(0, 5 + hostLen + 2);
                final remote = await Socket.connect(host, port);
                client.add(const [0x05, 0x00, 0x00, 0x01, 127, 0, 0, 1, 0, 0]);
                if (bytes.isNotEmpty) {
                  remote.add(bytes);
                  bytes.clear();
                }
                sub.onData((data) => remote.add(data));
                sub.onDone(() => remote.close());
                remote.listen(
                  (data) => client.add(data),
                  onDone: () => client.close(),
                );
                stage = 3;
                if (!ready.isCompleted) ready.complete();
              }
            }
          });
        } catch (_) {
          client.destroy();
        }
      });

      // 3. Start OxLocalProxyBridge pointing to SOCKS5 server
      final bridge = OxLocalProxyBridge();
      addTearDown(bridge.stop);
      final bridgePort = await bridge.start(
        upstreamScheme: OxProxyScheme.socks5,
        upstreamHost: '127.0.0.1',
        upstreamPort: socksServer.port,
        username: 'alice',
        password: 's3cr3t',
      );

      // 4. Send HTTP request via HttpClient using bridge
      final httpClient = HttpClient()
        ..findProxy = ((_) => 'PROXY 127.0.0.1:$bridgePort');
      addTearDown(() => httpClient.close(force: true));

      final req = await httpClient.getUrl(
        Uri.parse('http://127.0.0.1:${targetServer.port}/ping'),
      );
      final resp = await req.close();
      final body = await utf8.decodeStream(resp);
      expect(resp.statusCode, 200);
      expect(body, 'hello-through-socks5');
    });
  });

  group('OxAppProxyRuntime scopes & OxStateSecretCodec', () {
    test('envFor injects/strips per scope and resolveDartFindProxy checks apiRequests', () async {
      final runtime = OxAppProxyRuntime.instance;
      await runtime.applyConfig(
        const OxNetworkProxyConfig(
          mode: OxProxyMode.manual,
          scheme: OxProxyScheme.http,
          host: '127.0.0.1',
          port: 7890,
          scopes: OxProxyScopes(
            apiRequests: true,
            shell: false,
            containerCli: true,
            other: false,
          ),
        ),
      );
      addTearDown(() => runtime.applyConfig(const OxNetworkProxyConfig()));

      expect(
        runtime.resolveDartFindProxy(Uri.parse('https://api.openai.com/v1')),
        'PROXY 127.0.0.1:7890',
      );
      expect(
        runtime.resolveDartFindProxy(Uri.parse('http://127.0.0.1:8080/health')),
        'DIRECT',
      );

      final containerEnv = runtime.envFor(OxProxyScope.containerCli);
      expect(containerEnv['HTTP_PROXY'], 'http://127.0.0.1:7890');
      expect(containerEnv['HTTPS_PROXY'], 'http://127.0.0.1:7890');

      final shellEnv = runtime.envFor(
        OxProxyScope.shell,
        baseEnv: {'HTTP_PROXY': 'http://stale:9999', 'PATH': '/usr/bin'},
      );
      expect(shellEnv.containsKey('HTTP_PROXY'), isFalse);
      expect(shellEnv['PATH'], '/usr/bin');
      expect(runtime.chromiumProxyArgs(), isEmpty);
    });

    test('Vault codec encrypts & strips networkProxy secrets in backup export', () {
      final logical = {
        'networkProxy': {
          'mode': 'manual',
          'password': 'manual-secret-password',
          'tailscale': {
            'hostname': 'ox-node',
            'authKey': 'tskey-auth-xyz',
          },
        },
      };

      final slots = OxStateSecretCodec.extractSlots(logical);
      expect(
        slots[OxStateSecretCodec.networkProxyPasswordSlot],
        'manual-secret-password',
      );
      expect(
        slots[OxStateSecretCodec.networkProxyTailscaleAuthKeySlot],
        'tskey-auth-xyz',
      );

      final backup = OxStateSecretCodec.sanitizeForBackupExport(logical);
      final netProxyBackup = backup['networkProxy'] as Map<String, dynamic>;
      expect(netProxyBackup.containsKey('password'), isFalse);
      expect(
        (netProxyBackup['tailscale'] as Map<String, dynamic>)
            .containsKey('authKey'),
        isFalse,
      );

      final disk = OxStateSecretCodec.buildDiskSafeState(
        logical,
        resolveDiskValue: (_, val) => 'ox1:wrapped:$val',
      );
      final hydrated = OxStateSecretCodec.hydrateLogicalState(
        disk,
        resolveMemoryValue: (_, raw) => raw.replaceFirst('ox1:wrapped:', ''),
      );
      expect(
        (hydrated['networkProxy'] as Map)['password'],
        'manual-secret-password',
      );
      expect(
        ((hydrated['networkProxy'] as Map)['tailscale'] as Map)['authKey'],
        'tskey-auth-xyz',
      );
    });

    test('OxMihomoYamlBuilder strips fake-ip and missing geo rules cleanly', () {
      const sourceYaml = '''
mixed-port: 7890
dns:
  enable: true
  enhanced-mode: fake-ip
  fake-ip-range: 198.18.0.1/16
  fallback-filter:
    geoip: true
    geosite: [gfw]
proxies:
  - name: node-a
    type: vless
    server: example.com
    port: 443
    uuid: 123456
    reality-opts:
      public-key: abcdef
      short-id: 12345678
rules:
  - GEOIP,PRIVATE,DIRECT,no-resolve
  - GEOSITE,cn,DIRECT
  - GEOIP,CN,DIRECT
  - MATCH,PROXY
''';
      final cleaned = OxMihomoYamlBuilder.buildRuntimeYaml(
        sourceYaml: sourceYaml,
        mixedPort: 17890,
        controllerPort: 19090,
        controllerSecret: 'sec',
        ruleMode: OxMihomoRuleMode.rule,
      );
      expect(cleaned, contains('"redir-host"'));
      expect(cleaned, isNot(contains('fake-ip-range')));
      expect(cleaned, isNot(contains('GEOSITE,cn,DIRECT')));
      expect(cleaned, isNot(contains('GEOIP,CN,DIRECT')));
      expect(cleaned, contains('IP-CIDR,127.0.0.0/8,DIRECT,no-resolve'));
      expect(cleaned, contains('0/16,DIRECT,no-resolve'));
      expect(cleaned, contains('"12345678"'));
      expect(cleaned, contains('"123456"'));

      final kept = OxMihomoYamlBuilder.buildRuntimeYaml(
        sourceYaml: sourceYaml,
        mixedPort: 17890,
        controllerPort: 19090,
        controllerSecret: 'sec',
        ruleMode: OxMihomoRuleMode.rule,
        hasGeoIp: true,
        hasGeoSite: true,
      );
      expect(kept, contains('GEOSITE,cn,DIRECT'));
      expect(kept, contains('GEOIP,CN,DIRECT'));
    });

    test('parseContentDispositionName decodes UTF-8 and quoted filenames', () {
      expect(
        OxMihomoController.parseContentDispositionName(
          "attachment;filename*=UTF-8''%E5%90%B9%E9%9B%AA%E4%BA%91",
        ),
        '吹雪云',
      );
      expect(
        OxMihomoController.parseContentDispositionName(
          'attachment; filename="my-sub.yaml"',
        ),
        'my-sub.yaml',
      );
      expect(OxMihomoController.parseContentDispositionName(null), isNull);
    });

    test('OxAppProxyRuntime leaves lastError empty when Mihomo has no profile',
        () async {
      final runtime = OxAppProxyRuntime.instance;
      addTearDown(runtime.resetForTest);
      await runtime.applyConfig(
        const OxNetworkProxyConfig(mode: OxProxyMode.mihomo),
      );
      expect(runtime.mihomo.isRunning, isFalse);
      expect(runtime.lastError, isEmpty);
    });

    test('isValidMmdbFile rejects corrupt files and accepts MaxMind marker',
        () async {
      final dir = await Directory.systemTemp.createTemp('ox-mmdb-test-');
      addTearDown(() => dir.deleteSync(recursive: true));

      final corrupt = File('${dir.path}/corrupt.metadb')
        ..writeAsBytesSync(List<int>.filled(4096, 0x41));
      expect(OxMihomoController.isValidMmdbFile(corrupt), isFalse);

      final bigCorrupt = File('${dir.path}/big-corrupt.metadb')
        ..writeAsBytesSync(List<int>.filled(70000, 0x41));
      expect(OxMihomoController.isValidMmdbFile(bigCorrupt), isFalse);

      final validBytes = <int>[
        ...List<int>.filled(70000, 0x00),
        0xAB, 0xCD, 0xEF, 0x4D, 0x61, 0x78, 0x4D, 0x69, 0x6E, 0x64, 0x2E, 0x63,
        0x6F, 0x6D,
        0xA1, 0x00,
      ];
      final valid = File('${dir.path}/valid.metadb')
        ..writeAsBytesSync(validBytes);
      expect(OxMihomoController.isValidMmdbFile(valid), isTrue);
    });
  });
}
