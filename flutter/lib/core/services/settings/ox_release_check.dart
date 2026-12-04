import 'dart:async';
import 'dart:convert';
import 'dart:io';

const oxReleasesWebUrl = 'https://github.com/BlanCatOra/OrionekoX/releases';

class OxPublishedVersion {
  const OxPublishedVersion(this.tag, this.version);

  final String tag;
  final String version;
  String get pageUrl => '$oxReleasesWebUrl/tag/$tag';

  int compareWith(String installed) => _compareVersions(version, installed);
}

int _compareVersions(String first, String second) {
  final a = first.split('.').map(int.parse).toList();
  final b = second.split('.').map(int.parse).toList();
  for (var i = 0; i < 3; i++) {
    final order = a[i].compareTo(b[i]);
    if (order != 0) return order;
  }
  return 0;
}

class OxReleaseCheck {
  OxReleaseCheck({Uri? feed, bool? desktop})
    : feed =
          feed ??
          Uri.https('api.github.com', '/repos/BlanCatOra/OrionekoX/releases'),
      desktop = desktop ?? (Platform.isLinux || Platform.isWindows);

  final Uri feed;
  final bool desktop;

  Future<OxPublishedVersion?> latest() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    final prefix = desktop ? 'desktop-v' : 'v';
    final tagPattern = RegExp('^$prefix(\\d{1,8}\\.\\d{1,8}\\.\\d{1,8})\$');
    final desktopAssetPattern = RegExp(
      r'^OrionekoX-Desktop-(\d{1,8}\.\d{1,8}\.\d{1,8})-',
    );
    final desktopTitlePattern = RegExp(
      r'(?:Desktop|桌面)\s+(\d{1,8}\.\d{1,8}\.\d{1,8})\b',
    );

    String? extractVersion(Map row, String tag) {
      final direct = tagPattern.firstMatch(tag)?.group(1);
      if (direct != null) return direct;
      if (!desktop) return null;
      final assets = row['assets'];
      if (assets is List) {
        for (final asset in assets.whereType<Map>()) {
          final name = asset['name'];
          if (name is String) {
            final match = desktopAssetPattern.firstMatch(name)?.group(1);
            if (match != null) return match;
          }
        }
      }
      final title = row['name'];
      if (title is String) {
        return desktopTitlePattern.firstMatch(title)?.group(1);
      }
      return null;
    }

    Future<OxPublishedVersion?> fetch() async {
      OxPublishedVersion? latest;
      var page = 1;
      while (true) {
        final request = await client.getUrl(
          feed.replace(queryParameters: {'page': '$page', 'per_page': '50'}),
        );
        request.headers.set('Accept', 'application/vnd.github+json');
        request.headers.set('User-Agent', 'OrionekoX');
        final response = await request.close();
        if (response.statusCode != HttpStatus.ok) {
          throw HttpException('发布列表暂不可访问。');
        }
        final bytes = <int>[];
        await for (final chunk in response) {
          if (bytes.length + chunk.length > 4 * 1024 * 1024) {
            throw const FormatException('发布列表超过读取范围。');
          }
          bytes.addAll(chunk);
        }
        final entries = jsonDecode(utf8.decode(bytes));
        if (entries is! List) throw const FormatException('发布列表格式有误。');
        for (final row in entries.whereType<Map>()) {
          if (row['draft'] != false || row['prerelease'] != false) continue;
          final tag = row['tag_name'];
          if (tag is! String) continue;
          final version = extractVersion(row, tag);
          if (version == null) continue;
          final candidate = OxPublishedVersion(tag, version);
          if (latest == null || candidate.compareWith(latest.version) > 0) {
            latest = candidate;
          }
        }
        if (!((response.headers.value('link') ?? '').contains('rel="next"'))) {
          return latest;
        }
        page++;
      }
    }

    try {
      return await fetch().timeout(const Duration(seconds: 15));
    } finally {
      client.close(force: true);
    }
  }
}
