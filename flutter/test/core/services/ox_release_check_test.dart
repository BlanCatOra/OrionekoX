import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/settings/ox_release_check.dart';

void main() {
  test('发布检查按平台与数字版本选择正式版，读取下一页', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final feed = Uri.parse('http://127.0.0.1:${server.port}/releases');
    server.listen((request) async {
      final first = request.uri.queryParameters['page'] == '1';
      if (first) {
        request.response.headers.set('Link', '<$feed?page=2>; rel="next"');
      }
      final tags = first
          ? ['v5.1.0', 'desktop-v0.9.0', 'desktop-v1.0.0']
          : ['desktop-v0.10.0', 'v5.1.9', 'v4.99.0'];
      request.response.write(
        jsonEncode([
          for (final tag in tags)
            {
              'tag_name': tag,
              'draft': tag == 'v5.1.9',
              'prerelease': tag == 'desktop-v1.0.0',
            },
        ]),
      );
      await request.response.close();
    });
    expect(
      (await OxReleaseCheck(feed: feed, desktop: true).latest())?.version,
      '0.10.0',
    );
    expect(
      (await OxReleaseCheck(feed: feed, desktop: false).latest())?.version,
      '5.1.0',
    );
  });
}
