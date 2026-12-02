import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/harness/harness_desktop_host.dart';

void main() {
  final bridge = Platform.environment['OX_TEST_PACKAGED_HOST'];

  test(
    '桌面包可启动项目 Host，配对在重启后仍有效',
    () async {
      final root = await Directory.systemTemp.createTemp('ox-package-host-');
      final project = await Directory('${root.path}/项目 资料').create();
      OxDesktopHarnessHost start() => OxDesktopHarnessHost(
        dataDirectory: Directory('${root.path}/host'),
        bridgePath: bridge,
      );

      var host = start();
      addTearDown(() async {
        await host.close();
        await root.delete(recursive: true);
      });
      Future<int> status(Uri endpoint, String token) async {
        final client = HttpClient()..findProxy = (_) => 'DIRECT';
        try {
          final request = await client.getUrl(endpoint.resolve('/v1/workspaces'));
          if (token.isNotEmpty) {
            request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
          }
          final response = await request.close();
          await response.drain<void>();
          return response.statusCode;
        } finally {
          client.close(force: true);
        }
      }

      final local = await host.resolve(project.path);
      expect(await status(Uri.parse(local.endpoint), local.token), 200);
      expect(await status(Uri.parse(local.endpoint), ''), 401);
      const route = OxDesktopProjectRoute(
        name: '项目审阅',
        backend: 'opencode',
        model: 'provider/review-model',
      );
      await host.saveProjectRoute(project.path, route, makeDefault: true);
      expect((await host.resolveProjectRoute(project.path))?.model, route.model);
      const privateLoopback = '127.0.0.2';
      final shared = await host.startSharing(project.path, privateLoopback);
      final invitation = await host.issuePairingCode(project.path);
      final device = await OxHarnessService().redeemPairing(
        shared.toString(),
        name: '随身设备',
        code: invitation.code,
        call: OxHarnessCall(),
      );
      expect(await status(shared, local.token), 401);
      expect(await status(shared, device.token), 200);

      await host.close();
      host = start();
      expect((await host.resolveProjectRoute(project.path))?.name, route.name);
      expect((await host.shareStatus(project.path)).lastEndpoint, shared);
      expect(await host.startSharing(project.path, privateLoopback), shared);
      expect(await status(shared, device.token), 200);
      await host.revokePairedDevice(project.path, device.id);
      expect(await status(shared, device.token), 401);
    },
    skip: bridge == null
        ? 'Set OX_TEST_PACKAGED_HOST to the desktop bundle script.'
        : false,
  );
}
