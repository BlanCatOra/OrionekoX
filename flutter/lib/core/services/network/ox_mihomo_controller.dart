import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'ox_app_proxy_runtime.dart';
import 'ox_network_proxy.dart';

class OxMihomoProxyGroupInfo {
  const OxMihomoProxyGroupInfo({
    required this.name,
    required this.type,
    required this.now,
    required this.all,
  });

  final String name;
  final String type;
  final String now;
  final List<String> all;
}

class OxMihomoNodeInfo {
  const OxMihomoNodeInfo({
    required this.name,
    required this.type,
    this.delayMs,
  });

  final String name;
  final String type;
  final int? delayMs;
}

class OxMihomoSnapshot {
  const OxMihomoSnapshot({
    this.running = false,
    this.version = '',
    this.mixedPort,
    this.controllerPort,
    this.groups = const [],
    this.nodes = const {},
    this.lastError,
  });

  final bool running;
  final String version;
  final int? mixedPort;
  final int? controllerPort;
  final List<OxMihomoProxyGroupInfo> groups;
  final Map<String, OxMihomoNodeInfo> nodes;
  final String? lastError;

  String? get httpProxyUrl =>
      running && mixedPort != null ? 'http://127.0.0.1:$mixedPort' : null;

  String? get socksProxyUrl =>
      running && mixedPort != null ? 'socks5://127.0.0.1:$mixedPort' : null;
}

class OxSubscriptionFetchResult {
  const OxSubscriptionFetchResult({
    required this.rawYaml,
    required this.sourceType,
    this.suggestedName,
    this.uploadBytes,
    this.downloadBytes,
    this.totalBytes,
    this.expireMs,
  });

  final String rawYaml;
  final String sourceType; // 'subscription'
  final String? suggestedName;
  final int? uploadBytes;
  final int? downloadBytes;
  final int? totalBytes;
  final int? expireMs;
}

/// Manages the userspace Mihomo process bound strictly to `127.0.0.1`.
class OxMihomoController {
  Process? _process;
  int? _mixedPort;
  int? _controllerPort;
  String _secret = '';
  String _lastError = '';
  String _version = '';
  final List<String> _recentLogs = [];

  bool get isRunning => _process != null && _mixedPort != null;
  int? get mixedPort => _mixedPort;
  int? get controllerPort => _controllerPort;
  String get lastError => _lastError;
  String get version => _version;
  List<String> get recentLogs => List.unmodifiable(_recentLogs);

  String? get httpProxyUrl =>
      isRunning ? 'http://127.0.0.1:$_mixedPort' : null;

  String? get socksProxyUrl =>
      isRunning ? 'socks5://127.0.0.1:$_mixedPort' : null;

  static Future<String?> resolveBinaryPath({
    String? overridePath,
    String? androidNativeLibDir,
  }) async {
    final candidates = <String>[
      if (overridePath != null && overridePath.trim().isNotEmpty)
        overridePath.trim(),
      if (Platform.isAndroid &&
          androidNativeLibDir != null &&
          androidNativeLibDir.isNotEmpty)
        '$androidNativeLibDir/libox-mihomo.so',
      if (!Platform.isAndroid) ...[
        '${File(Platform.resolvedExecutable).parent.path}/ox-mihomo',
        '${File(Platform.resolvedExecutable).parent.path}/mihomo',
        '${Directory.current.path}/build/ox-network-cores/linux-amd64/ox-mihomo',
        '${Directory.current.path}/flutter/build/ox-network-cores/linux-amd64/ox-mihomo',
        '${Directory.current.path}/tools/ox-mihomo/bin/ox-mihomo',
        '${Directory.current.path}/../tools/ox-mihomo/bin/ox-mihomo',
      ],
    ];

    for (final path in candidates) {
      if (File(path).existsSync()) {
        return path;
      }
    }

    if (!Platform.isAndroid) {
      final pathEnv = Platform.environment['PATH'] ?? '';
      final sep = Platform.isWindows ? ';' : ':';
      final ext = Platform.isWindows ? '.exe' : '';
      for (final dir in pathEnv.split(sep)) {
        final d = dir.trim();
        if (d.isEmpty) continue;
        for (final name in ['ox-mihomo$ext', 'mihomo$ext']) {
          final candidate = '$d${Platform.pathSeparator}$name';
          if (File(candidate).existsSync()) {
            return candidate;
          }
        }
      }
    }
    return null;
  }

  static const _mmdbMarker = <int>[
    0xAB, 0xCD, 0xEF, 0x4D, 0x61, 0x78, 0x4D, 0x69, 0x6E, 0x64, 0x2E, 0x63,
    0x6F, 0x6D, // \xab\xcd\xefMaxMind.com
  ];

  /// Checks whether [file] is a complete, non-corrupted MaxMind DB file.
  static bool isValidMmdbFile(File file) {
    try {
      if (!file.existsSync()) return false;
      final len = file.lengthSync();
      if (len < 65536) return false;
      final readLen = len > 131072 ? 131072 : len;
      final raf = file.openSync(mode: FileMode.read);
      try {
        raf.setPositionSync(len - readLen);
        final tail = raf.readSync(readLen);
        for (var i = tail.length - _mmdbMarker.length; i >= 0; i--) {
          var matched = true;
          for (var j = 0; j < _mmdbMarker.length; j++) {
            if (tail[i + j] != _mmdbMarker[j]) {
              matched = false;
              break;
            }
          }
          if (matched) return true;
        }
        return false;
      } finally {
        raf.closeSync();
      }
    } catch (_) {
      return false;
    }
  }

  static bool _validateAndHealGeoAssets(
    Directory workDir, {
    required bool isMmdb,
    required List<String> names,
  }) {
    var hasValid = false;
    for (final name in names) {
      final f = File('${workDir.path}/$name');
      if (!f.existsSync()) continue;
      final ok = isMmdb ? isValidMmdbFile(f) : f.lengthSync() >= 65536;
      if (ok) {
        hasValid = true;
      } else {
        try {
          f.deleteSync();
        } catch (_) {}
      }
    }
    return hasValid;
  }

  Future<void> start({
    required String binaryPath,
    required Directory workDir,
    required OxMihomoConfig config,
    int? tailscaleSocksPort,
    bool chainViaTailscale = false,
  }) async {
    await stop();
    _lastError = '';
    _recentLogs.clear();

    final profile = config.activeProfile;
    if (profile == null || profile.rawYaml.trim().isEmpty) {
      throw StateError('请先导入或配置 Mihomo 配置文件');
    }

    if (!await workDir.exists()) {
      await workDir.create(recursive: true);
    }

    final mixedPort = await _allocateLoopbackPort();
    final controllerPort = await _allocateLoopbackPort();
    final secret = _randomSecret();

    final hasGeoIp = _validateAndHealGeoAssets(
      workDir,
      isMmdb: true,
      names: const ['geoip.metadb', 'Country.mmdb'],
    );
    final hasGeoSite = _validateAndHealGeoAssets(
      workDir,
      isMmdb: false,
      names: const ['geosite.dat', 'GeoSite.dat'],
    );

    final runtimeYaml = OxMihomoYamlBuilder.buildRuntimeYaml(
      sourceYaml: profile.rawYaml,
      mixedPort: mixedPort,
      controllerPort: controllerPort,
      controllerSecret: secret,
      ruleMode: config.ruleMode,
      tailscaleSocksPort: tailscaleSocksPort,
      chainViaTailscale: chainViaTailscale,
      hasGeoIp: hasGeoIp,
      hasGeoSite: hasGeoSite,
    );

    final configFile = File('${workDir.path}/runtime-config.yaml');
    await configFile.writeAsString(runtimeYaml);

    final tmpDir = Directory('${workDir.path}/tmp');
    if (!await tmpDir.exists()) {
      await tmpDir.create(recursive: true);
    }
    final env = <String, String>{
      ...Platform.environment,
      'HOME': workDir.path,
      'XDG_CACHE_HOME': '${workDir.path}/cache',
      'XDG_CONFIG_HOME': workDir.path,
      'TMPDIR': tmpDir.path,
    };

    final proc = await Process.start(
      binaryPath,
      ['-d', workDir.path, '-f', configFile.path],
      workingDirectory: workDir.path,
      environment: env,
    );
    _process = proc;
    _mixedPort = mixedPort;
    _controllerPort = controllerPort;
    _secret = secret;

    proc.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_appendLog, onError: (_) {});
    proc.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_appendLog, onError: (_) {});
    unawaited(
      proc.exitCode.then((code) {
        if (identical(_process, proc)) {
          _process = null;
          _mixedPort = null;
          _controllerPort = null;
          if (code != 0) {
            _lastError = 'Mihomo 进程已退出 (code=$code)';
          }
        }
      }),
    );

    // Wait for external-controller readiness.
    final deadline = DateTime.now().add(const Duration(seconds: 15));
    while (DateTime.now().isBefore(deadline)) {
      if (_process == null) {
        final tail = _recentLogs.length <= 5
            ? _recentLogs.join(' | ')
            : _recentLogs.sublist(_recentLogs.length - 5).join(' | ');
        final detail = tail.isNotEmpty ? ' ($tail)' : '';
        throw StateError(
          '${_lastError.isNotEmpty ? _lastError : 'Mihomo 启动失败，请检查配置 YAML'}$detail',
        );
      }
      try {
        final data = await _requestJson('GET', '/version');
        _version = data['version']?.toString() ?? 'mihomo';
        // Apply remembered node selections if present.
        for (final entry in config.selectedNodes.entries) {
          if (entry.value.isNotEmpty) {
            try {
              await selectProxy(entry.key, entry.value);
            } catch (_) {}
          }
        }
        return;
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 180));
      }
    }

    await stop();
    final tail = _recentLogs.length <= 5
        ? _recentLogs.join(' | ')
        : _recentLogs.sublist(_recentLogs.length - 5).join(' | ');
    throw StateError(
      tail.isNotEmpty
          ? 'Mihomo 控制端口在超时时间内未就绪 ($tail)'
          : 'Mihomo 控制端口在超时时间内未就绪',
    );
  }

  Future<void> stop() async {
    final proc = _process;
    _process = null;
    _mixedPort = null;
    _controllerPort = null;
    _secret = '';
    _version = '';
    if (proc != null) {
      proc.kill(ProcessSignal.sigterm);
      await proc.exitCode
          .timeout(const Duration(seconds: 2), onTimeout: () {
            proc.kill(ProcessSignal.sigkill);
            return -1;
          })
          .catchError((_) => -1);
    }
  }

  Future<OxMihomoSnapshot> fetchSnapshot() async {
    if (!isRunning) {
      return OxMihomoSnapshot(
        running: false,
        lastError: _lastError.isEmpty ? null : _lastError,
      );
    }
    try {
      final raw = await _requestJson('GET', '/proxies');
      final proxiesMap = raw['proxies'];
      final groups = <OxMihomoProxyGroupInfo>[];
      final nodes = <String, OxMihomoNodeInfo>{};

      if (proxiesMap is Map) {
        for (final entry in proxiesMap.entries) {
          final name = entry.key.toString();
          final val = entry.value;
          if (val is! Map) continue;
          final type = val['type']?.toString() ?? '';
          final allRaw = val['all'];
          if (allRaw is List) {
            groups.add(
              OxMihomoProxyGroupInfo(
                name: name,
                type: type,
                now: val['now']?.toString() ?? '',
                all: allRaw.map((e) => e.toString()).toList(),
              ),
            );
          } else {
            int? delayMs;
            final history = val['history'];
            if (history is List && history.isNotEmpty && history.last is Map) {
              final d = (history.last as Map)['delay'];
              if (d is num && d > 0) delayMs = d.toInt();
            }
            nodes[name] = OxMihomoNodeInfo(
              name: name,
              type: type,
              delayMs: delayMs,
            );
          }
        }
      }

      return OxMihomoSnapshot(
        running: true,
        version: _version,
        mixedPort: _mixedPort,
        controllerPort: _controllerPort,
        groups: groups,
        nodes: nodes,
        lastError: _lastError.isEmpty ? null : _lastError,
      );
    } catch (e) {
      return OxMihomoSnapshot(
        running: isRunning,
        version: _version,
        mixedPort: _mixedPort,
        controllerPort: _controllerPort,
        lastError: e.toString(),
      );
    }
  }

  Future<void> selectProxy(String groupName, String nodeName) async {
    await _requestJson(
      'PUT',
      '/proxies/${Uri.encodeComponent(groupName)}',
      body: {'name': nodeName},
    );
  }

  Future<void> patchRuleMode(OxMihomoRuleMode mode) async {
    await _requestJson(
      'PATCH',
      '/configs',
      body: {'mode': mode.name},
    );
  }

  Future<int?> testDelay(
    String proxyName, {
    String url = 'https://www.gstatic.com/generate_204',
    int timeoutMs = 5000,
  }) async {
    final encodedName = Uri.encodeComponent(proxyName);
    final encodedUrl = Uri.encodeQueryComponent(url);
    final res = await _requestJson(
      'GET',
      '/proxies/$encodedName/delay?timeout=$timeoutMs&url=$encodedUrl',
      timeout: Duration(milliseconds: timeoutMs + 2000),
    );
    final delay = res['delay'];
    if (delay is num && delay > 0) {
      return delay.toInt();
    }
    return null;
  }

  Future<Map<String, int?>> testGroupDelays(
    List<String> nodeNames, {
    String url = 'https://www.gstatic.com/generate_204',
    int timeoutMs = 4500,
    int concurrency = 4,
  }) async {
    final results = <String, int?>{};
    if (nodeNames.isEmpty) return results;
    final queue = List<String>.from(nodeNames);
    final workerCount = concurrency.clamp(1, queue.length);

    Future<void> worker() async {
      while (queue.isNotEmpty) {
        final name = queue.removeAt(0);
        try {
          results[name] = await testDelay(name, url: url, timeoutMs: timeoutMs);
        } catch (_) {
          results[name] = null;
        }
      }
    }

    await Future.wait(List.generate(workerCount, (_) => worker()));
    return results;
  }

  static Future<int> allocateLoopbackPort() => _allocateLoopbackPort();

  static String? parseContentDispositionName(String? header) {
    if (header == null || header.trim().isEmpty) return null;
    final starMatch = RegExp(
      r"filename\*\s*=\s*(?:UTF-8|utf-8)''([^;]+)",
    ).firstMatch(header);
    if (starMatch != null) {
      final raw = starMatch.group(1)?.trim() ?? '';
      if (raw.isNotEmpty) {
        try {
          return Uri.decodeComponent(raw).trim();
        } catch (_) {
          return raw;
        }
      }
    }
    final plainMatch = RegExp(
      r'filename\s*=\s*"?([^";]+)"?',
      caseSensitive: false,
    ).firstMatch(header);
    if (plainMatch != null) {
      final raw = plainMatch.group(1)?.trim() ?? '';
      if (raw.isNotEmpty) return raw;
    }
    return null;
  }

  static Future<OxSubscriptionFetchResult> fetchSubscription(String url) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      throw const FormatException('订阅 URL 格式无效');
    }

    Future<OxSubscriptionFetchResult> perform(String? proxyUrl) async {
      final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
      if (proxyUrl != null) {
        final parsed = Uri.tryParse(proxyUrl);
        if (parsed != null && parsed.host.isNotEmpty && parsed.hasPort) {
          client.findProxy = (_) => 'PROXY ${parsed.host}:${parsed.port}';
        }
      } else {
        client.findProxy = (_) => 'DIRECT';
      }
      try {
        final req = await client.getUrl(uri);
        req.headers.set(HttpHeaders.userAgentHeader, 'ClashMetaForAndroid/2.11');
        final resp = await req.close().timeout(const Duration(seconds: 25));
        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          throw HttpException('订阅拉取失败: HTTP ${resp.statusCode}');
        }
        final body = await utf8.decodeStream(resp);
        final userInfoHeader = resp.headers.value('subscription-userinfo') ?? '';
        final stats = _parseSubscriptionUserInfo(userInfoHeader);
        final disposition = resp.headers.value('content-disposition');
        final suggestedName =
            parseContentDispositionName(disposition) ?? uri.host;

        final trimmed = body.trim();
        String rawYaml;
        if (trimmed.contains('proxies:') || trimmed.contains('proxy-groups:')) {
          rawYaml = trimmed;
        } else {
          final parsedLinks = OxProxyLinkParser.parseShareInput(trimmed);
          if (parsedLinks.isEmpty) {
            throw const FormatException('订阅返回内容既不是 Clash YAML，也不包含受支持的节点链接');
          }
          rawYaml = OxProxyLinkParser.buildMihomoYamlFromProxies(parsedLinks);
        }

        return OxSubscriptionFetchResult(
          rawYaml: rawYaml,
          sourceType: 'subscription',
          suggestedName: suggestedName,
          uploadBytes: stats.$1,
          downloadBytes: stats.$2,
          totalBytes: stats.$3,
          expireMs: stats.$4,
        );
      } finally {
        client.close(force: true);
      }
    }

    try {
      return await perform(null);
    } catch (directError) {
      final activeProxy = OxAppProxyRuntime.instance.activeHttpProxyUrl;
      if (activeProxy != null && activeProxy.isNotEmpty) {
        return await perform(activeProxy);
      }
      if (directError is FormatException) rethrow;
      rethrow;
    }
  }

  static (int?, int?, int?, int?) _parseSubscriptionUserInfo(String header) {
    if (header.trim().isEmpty) return (null, null, null, null);
    int? upload;
    int? download;
    int? total;
    int? expireMs;
    for (final part in header.split(';')) {
      final kv = part.trim().split('=');
      if (kv.length != 2) continue;
      final k = kv[0].trim().toLowerCase();
      final v = int.tryParse(kv[1].trim());
      if (v == null) continue;
      if (k == 'upload') upload = v;
      if (k == 'download') download = v;
      if (k == 'total') total = v;
      if (k == 'expire') expireMs = v * 1000;
    }
    return (upload, download, total, expireMs);
  }

  Future<Map<String, dynamic>> _requestJson(
    String method,
    String path, {
    Map<String, dynamic>? body,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final port = _controllerPort;
    if (port == null) {
      throw StateError('Mihomo 未运行');
    }
    final client = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..connectionTimeout = timeout;
    try {
      final uri = Uri.parse('http://127.0.0.1:$port$path');
      final req = await client.openUrl(method, uri);
      if (_secret.isNotEmpty) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_secret');
      }
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      final resp = await req.close().timeout(timeout);
      final text = await utf8.decodeStream(resp);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw HttpException('Mihomo API $method $path -> ${resp.statusCode}: $text');
      }
      if (text.trim().isEmpty) return const {};
      final decoded = jsonDecode(text);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
      return const {};
    } finally {
      client.close(force: true);
    }
  }

  void _appendLog(String line) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) return;
    _recentLogs.add(trimmed);
    if (_recentLogs.length > 120) {
      _recentLogs.removeRange(0, _recentLogs.length - 120);
    }
  }

  static Future<int> _allocateLoopbackPort() async {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    return port;
  }

  static String _randomSecret() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }
}
