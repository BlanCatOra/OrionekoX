import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/harness/harness_connection_code.dart';
import 'package:orionekox/core/services/harness/harness_desktop_host.dart';

void main() {
  final address = Platform.environment['OX_TEST_LAN_IPV6'];
  test(
    '从实际私有 IPv6 Host 取得可兑换的配对邀请',
    () async {
      if (address == null) return;
      final root = await Directory.systemTemp.createTemp('ox-ipv6-sharing-');
      addTearDown(() => root.delete(recursive: true));
      final workspace = await Directory('${root.path}/project').create();
      final host = OxDesktopHarnessHost(
        dataDirectory: Directory('${root.path}/state'),
        bridgePath: File('../tools/ox-harness-bridge.py').absolute.path,
        python: '/usr/bin/python3',
      );
      addTearDown(host.close);

      final available = await oxDesktopShareAddresses();
      expect(
        available.map((row) => InternetAddress.tryParse(row.address)),
        contains(InternetAddress(address)),
      );
      final endpoint = await host.startSharing(workspace.path, address);
      expect(endpoint.host, address);
      expect(endpoint.toString(), 'http://[$address]:${endpoint.port}');
      final grant = await host.issuePairingCode(workspace.path);
      final invite = parseOxHarnessPairingInvite(
        encodeOxHarnessPairingInvite((
          endpoint: endpoint.toString(),
          code: grant.code,
        )),
      );
      final paired = await OxHarnessService().redeemPairing(
        invite.endpoint,
        code: invite.code,
        name: '笔记设备',
        call: OxHarnessCall(),
      );
      expect(paired.name, '笔记设备');
      expect(await host.pairedDevices(workspace.path), [
        (id: paired.id, name: paired.name),
      ]);
      await host.stopSharing(workspace.path);
      final status = await host.shareStatus(workspace.path);
      expect(status.endpoint, isNull);
      expect(status.lastEndpoint, endpoint);
    },
    skip: address == null
        ? 'requires an assigned private IPv6 fixture address'
        : false,
  );
}
