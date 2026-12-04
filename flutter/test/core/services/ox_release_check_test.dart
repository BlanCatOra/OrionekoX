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

  test('合并发版时桌面端可从资产名与标题识别最新版本与标签页', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final feed = Uri.parse('http://127.0.0.1:${server.port}/releases');
    server.listen((request) async {
      request.response.write(
        jsonEncode([
          {
            'tag_name': 'desktop-v1.3.0',
            'name': 'OrionekoX Desktop 1.3.0',
            'draft': false,
            'prerelease': false,
          },
          {
            'tag_name': 'v5.1.3',
            'name': 'OrionekoX 5.1.3 / Desktop 1.3.3',
            'draft': false,
            'prerelease': false,
            'assets': [
              {'name': 'OrionekoX-5.1.3-arm64-v8a.apk'},
              {'name': 'OrionekoX-Desktop-1.3.3-linux-x86_64.tar.gz'},
            ],
          },
        ]),
      );
      await request.response.close();
    });

    final desktopLatest = await OxReleaseCheck(feed: feed, desktop: true).latest();
    expect(desktopLatest?.version, '1.3.3');
    expect(desktopLatest?.tag, 'v5.1.3');
    expect(
      desktopLatest?.pageUrl,
      'https://github.com/BlanCatOra/OrionekoX/releases/tag/v5.1.3',
    );

    final androidLatest = await OxReleaseCheck(feed: feed, desktop: false).latest();
    expect(androidLatest?.version, '5.1.3');
    expect(androidLatest?.tag, 'v5.1.3');
  });
}
