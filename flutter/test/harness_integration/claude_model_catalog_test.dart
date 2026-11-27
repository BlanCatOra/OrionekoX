import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/harness/harness_transport.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';

void main() {
  test('Claude 模型查询保留 CLI 的 default ID 且兼容不支持此后端的主机', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <Object?>[];
    server.listen((request) async {
      expect(request.method, 'POST');
      expect(request.uri.path, '/v1/backends/claude/models');
      requests.add(jsonDecode(await utf8.decoder.bind(request).join()));
      request.response.headers.contentType = ContentType.json;
      if (requests.length == 1) {
        request.response.write(
          jsonEncode({
            'ok': true,
            'backend': 'claude',
            'models': [
              {'id': 'default', 'label': 'CLI recommended'},
              {'id': 'project-model', 'label': 'Project model'},
            ],
          }),
        );
      } else {
        request.response.statusCode = 422;
        request.response.write('{"ok":false,"code":"unsupported_catalog"}');
      }
      await request.response.close();
    });
    final transport = OxHarnessTransport();
    final config = OxHarnessConnectionConfig(
      harness: 'claude',
      endpoint: 'http://127.0.0.1:${server.port}',
      cwd: '/project',
      model: 'manual-choice',
    );
    expect(await transport.modelCatalog(config, call: OxHarnessCall()), {
      'default': 'CLI recommended',
      'project-model': 'Project model',
    });
    expect(await transport.modelCatalog(config, call: OxHarnessCall()), isNull);
    expect(requests, [
      {'cwd': '/project'},
      {'cwd': '/project'},
    ]);
  });
}
