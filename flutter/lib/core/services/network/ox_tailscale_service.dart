import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'ox_app_proxy_runtime.dart';
import 'ox_network_proxy.dart';

class OxTailscalePeer {
  const OxTailscalePeer({
    required this.id,
    required this.hostName,
    required this.dnsName,
    required this.tailscaleIps,
    required this.online,
    required this.exitNodeOption,
    required this.exitNode,
  });

  final String id;
  final String hostName;
  final String dnsName;
  final List<String> tailscaleIps;
  final bool online;
  final bool exitNodeOption;
  final bool exitNode;

  String get displayTarget =>
      tailscaleIps.isNotEmpty ? tailscaleIps.first : (dnsName.isNotEmpty ? dnsName : hostName);

  factory OxTailscalePeer.fromJson(Map<String, dynamic> json) {
    final rawIps = json['tailscaleIps'];
    final ips = <String>[];
    if (rawIps is List) {
      for (final ip in rawIps) {
        final s = ip.toString().trim();
        if (s.isNotEmpty) ips.add(s);
      }
    }
    return OxTailscalePeer(
      id: json['id']?.toString() ?? '',
      hostName: json['hostName']?.toString() ?? '',
      dnsName: json['dnsName']?.toString() ?? '',
      tailscaleIps: ips,
      online: json['online'] == true,
      exitNodeOption: json['exitNodeOption'] == true,
      exitNode: json['exitNode'] == true,
    );
  }
}

/// Manages the userspace `ox-tailnet` (`tailscale.com/tsnet`) process bound
/// strictly to `127.0.0.1`. Never allocates a kernel TUN or Android `VpnService`.
class OxTailscaleService implements OxTailscaleBackend {
  OxTailscaleService._();

  static final OxTailscaleService instance = OxTailscaleService._();

  Process? _process;
  Timer? _pollTimer;
  int? _httpPort;
  int? _socksPort;
  int? _controlPort;
  String _controlToken = '';

  String _runningHostname = '';
  String _runningLoginServer = '';
  String _runningAuthKey = '';
  int? _runningFixedSocksPort;
  String _runningUpstreamProxy = '';

  String _tailscaleIp = '';
  String _magicDnsName = '';
  String _backendState = '';
  String _authUrl = '';
  String _lastError = '';
  bool _advertisingExitNode = false;
  String _activeExitNode = '';
  List<OxTailscalePeer> _peers = const [];

  @override
  bool get isRunning => _process != null && _controlPort != null;

  @override
  String? get httpProxyUrl =>
      isRunning && _httpPort != null ? 'http://127.0.0.1:$_httpPort' : null;

  @override
  String? get socksProxyUrl =>
      isRunning && _socksPort != null ? 'socks5://127.0.0.1:$_socksPort' : null;

  @override
  int? get socksPort => _socksPort;

  @override
  String get tailscaleIp => _tailscaleIp;

  @override
  String get magicDnsName => _magicDnsName;

  @override
  String get backendState => _backendState;

  @override
  String get authUrl => _authUrl;

  @override
  String get lastError => _lastError;

  @override
  bool get advertisingExitNode => _advertisingExitNode;

  @override
  String get activeExitNode => _activeExitNode;

  List<OxTailscalePeer> get peers => List.unmodifiable(_peers);

  List<OxTailscalePeer> get exitNodeOptions =>
      _peers.where((p) => p.exitNodeOption).toList(growable: false);

  static String? resolveBinaryPath({
    String? overridePath,
    String? androidNativeLibDir,
  }) {
    final candidates = <String>[
      if (overridePath != null && overridePath.trim().isNotEmpty)
        overridePath.trim(),
      if (Platform.isAndroid &&
          androidNativeLibDir != null &&
          androidNativeLibDir.isNotEmpty)
        '$androidNativeLibDir/libox-tailnet.so',
      if (!Platform.isAndroid) ...[
        '${File(Platform.resolvedExecutable).parent.path}/ox-tailnet',
        '${Directory.current.path}/build/ox-network-cores/linux-amd64/ox-tailnet',
        '${Directory.current.path}/flutter/build/ox-network-cores/linux-amd64/ox-tailnet',
        '${Directory.current.path}/tools/ox-tailnet/bin/ox-tailnet',
      ],
    ];
    for (final path in candidates) {
      if (File(path).existsSync()) return path;
    }
    if (!Platform.isAndroid) {
      final pathEnv = Platform.environment['PATH'] ?? '';
      final sep = Platform.isWindows ? ';' : ':';
      final ext = Platform.isWindows ? '.exe' : '';
      for (final dir in pathEnv.split(sep)) {
        final d = dir.trim();
        if (d.isEmpty) continue;
        final candidate = '$d${Platform.pathSeparator}ox-tailnet$ext';
        if (File(candidate).existsSync()) return candidate;
      }
    }
    return null;
  }

  @override
  Future<void> reconcile({
    required bool enabled,
    required OxTailscaleConfig config,
    required Directory workDir,
    String? androidNativeLibDir,
    int? fixedSocksPort,
    String? upstreamHttpProxyUrl,
  }) async {
    if (!enabled) {
      await stop();
      return;
    }

    final upstreamProxy = upstreamHttpProxyUrl?.trim() ?? '';

    // If already running with same identity, update prefs live via HTTP control API.
    if (isRunning &&
        _runningHostname == config.hostname &&
        _runningLoginServer == config.loginServer &&
        _runningAuthKey == config.authKey &&
        _runningFixedSocksPort == fixedSocksPort &&
        _runningUpstreamProxy == upstreamProxy) {
      await applyLivePrefs(config);
      await refreshStatus();
      return;
    }

    await stop();
    _lastError = '';

    final binaryPath = resolveBinaryPath(
      overridePath: config.binaryPathOverride,
      androidNativeLibDir: androidNativeLibDir,
    );
    if (binaryPath == null) {
      _lastError = '未找到 ox-tailnet 用户态内核二进制文件，请先运行构建脚本';
      return;
    }

    if (!await workDir.exists()) {
      await workDir.create(recursive: true);
    }

    final tmpDir = Directory('${workDir.path}/tmp');
    if (!await tmpDir.exists()) {
      await tmpDir.create(recursive: true);
    }

    final token = _randomToken();
    const authEnvKey = 'OX_TAILNET_AUTH_KEY';
    const tokenEnvKey = 'OX_TAILNET_CONTROL_TOKEN';

    final env = <String, String>{
      ...Platform.environment,
      'HOME': workDir.path,
      'XDG_CACHE_HOME': '${workDir.path}/cache',
      'XDG_CONFIG_HOME': workDir.path,
      'TMPDIR': tmpDir.path,
      tokenEnvKey: token,
      if (config.authKey.isNotEmpty) authEnvKey: config.authKey,
      if (upstreamProxy.isNotEmpty) ...{
        'HTTP_PROXY': upstreamProxy,
        'HTTPS_PROXY': upstreamProxy,
        'http_proxy': upstreamProxy,
        'https_proxy': upstreamProxy,
        'NO_PROXY': '127.0.0.1,localhost,::1,100.64.0.0/10,.ts.net',
        'no_proxy': '127.0.0.1,localhost,::1,100.64.0.0/10,.ts.net',
      },
    };

    final socksListen = (fixedSocksPort != null && fixedSocksPort > 0)
        ? '127.0.0.1:$fixedSocksPort'
        : '127.0.0.1:0';

    final args = <String>[
      '--state-dir',
      workDir.path,
      '--hostname',
      config.hostname.trim().isEmpty ? 'orionekox' : config.hostname.trim(),
      '--login-server',
      config.loginServer.trim().isEmpty
          ? 'https://controlplane.tailscale.com'
          : config.loginServer.trim(),
      '--auth-key-env',
      authEnvKey,
      '--control-token-env',
      tokenEnvKey,
      '--advertise-exit-node=${config.enableExitNode}',
      '--exit-node',
      config.exitNode.trim(),
      '--allow-lan-access=${config.allowLanAccess}',
      '--accept-dns=${config.acceptDns}',
      '--http-listen',
      '127.0.0.1:0',
      '--socks-listen',
      socksListen,
      '--control-listen',
      '127.0.0.1:0',
    ];

    final proc = await Process.start(
      binaryPath,
      args,
      workingDirectory: workDir.path,
      environment: env,
    );
    _process = proc;
    _controlToken = token;
    _runningHostname = config.hostname;
    _runningLoginServer = config.loginServer;
    _runningAuthKey = config.authKey;
    _runningFixedSocksPort = fixedSocksPort;
    _runningUpstreamProxy = upstreamProxy;

    final readyCompleter = Completer<Map<String, dynamic>>();
    proc.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
      (line) {
        if (!readyCompleter.isCompleted) {
          try {
            final obj = jsonDecode(line);
            if (obj is Map) {
              readyCompleter.complete(Map<String, dynamic>.from(obj));
            }
          } catch (_) {}
        }
      },
      onError: (_) {},
    );

    proc.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
      if (line.trim().isNotEmpty) {
        _lastError = line.trim();
      }
    }, onError: (_) {});

    unawaited(
      proc.exitCode.then((code) {
        if (identical(_process, proc)) {
          _process = null;
          _httpPort = null;
          _socksPort = null;
          _controlPort = null;
          _pollTimer?.cancel();
          _pollTimer = null;
          if (!readyCompleter.isCompleted) {
            readyCompleter.completeError(
              StateError('ox-tailnet 退出 (code=$code): $_lastError'),
            );
          }
        }
      }),
    );

    final ready = await readyCompleter.future.timeout(
      const Duration(seconds: 20),
    );
    _httpPort = (ready['http_port'] as num?)?.toInt();
    _socksPort = (ready['socks_port'] as num?)?.toInt();
    _controlPort = (ready['control_port'] as num?)?.toInt();
    if (_httpPort == null || _socksPort == null || _controlPort == null) {
      await stop();
      throw StateError('ox-tailnet 返回了无效端口信息');
    }

    await refreshStatus();
    _pollTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(refreshStatus()),
    );
  }

  Future<void> applyLivePrefs(OxTailscaleConfig config) async {
    final port = _controlPort;
    if (port == null) return;
    await _requestControlJson(
      'POST',
      Uri.parse('http://127.0.0.1:$port/prefs'),
      token: _controlToken,
      body: {
        'advertiseExitNode': config.enableExitNode,
        'exitNode': config.exitNode.trim(),
        'allowLanAccess': config.allowLanAccess,
        'acceptDns': config.acceptDns,
      },
    );
  }

  Future<void> refreshStatus() async {
    final port = _controlPort;
    if (port == null) return;
    try {
      final data = await _requestControlJson(
        'GET',
        Uri.parse('http://127.0.0.1:$port/status'),
        token: _controlToken,
      );
      applyStatusJson(data);
    } catch (e) {
      _lastError = e.toString();
    }
  }

  void applyStatusJson(Map<String, dynamic> data) {
    _backendState = data['backendState']?.toString() ?? '';
    _magicDnsName = data['magicDnsName']?.toString() ?? '';
    _authUrl = data['authUrl']?.toString() ?? '';
    _advertisingExitNode = data['advertisingExitNode'] == true;
    _activeExitNode = data['activeExitNode']?.toString() ?? '';

    final rawIps = data['tailscaleIps'];
    _tailscaleIp = (rawIps is List && rawIps.isNotEmpty)
        ? rawIps.first.toString()
        : '';

    final rawPeers = data['peers'];
    final parsedPeers = <OxTailscalePeer>[];
    if (rawPeers is List) {
      for (final item in rawPeers) {
        if (item is Map) {
          parsedPeers.add(
            OxTailscalePeer.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }
    _peers = parsedPeers;
    OxAppProxyRuntime.instance.notifyChanged();
  }

  @visibleForTesting
  void attachControlEndpointForTest(int port, String token) {
    _controlPort = port;
    _controlToken = token;
  }

  Future<void> triggerLogin() async {
    final port = _controlPort;
    if (port == null) return;
    try {
      await _requestControlJson(
        'POST',
        Uri.parse('http://127.0.0.1:$port/login'),
        token: _controlToken,
      );
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await refreshStatus();
    } catch (e) {
      _lastError = e.toString();
      OxAppProxyRuntime.instance.notifyChanged();
    }
  }

  @override
  Future<void> logout() async {
    final port = _controlPort;
    if (port == null) return;
    await _requestControlJson(
      'POST',
      Uri.parse('http://127.0.0.1:$port/logout'),
      token: _controlToken,
    );
    await refreshStatus();
  }

  @override
  Future<void> stop() async {
    _pollTimer?.cancel();
    _pollTimer = null;
    final port = _controlPort;
    final tok = _controlToken;
    if (port != null) {
      try {
        await _requestControlJson(
          'POST',
          Uri.parse('http://127.0.0.1:$port/stop'),
          token: tok,
          timeout: const Duration(seconds: 2),
        );
      } catch (_) {}
    }
    final proc = _process;
    _process = null;
    _httpPort = null;
    _socksPort = null;
    _controlPort = null;
    _controlToken = '';
    _runningHostname = '';
    _runningLoginServer = '';
    _runningAuthKey = '';
    _tailscaleIp = '';
    _magicDnsName = '';
    _backendState = '';
    _authUrl = '';
    _advertisingExitNode = false;
    _activeExitNode = '';
    _peers = const [];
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

  static Future<Map<String, dynamic>> _requestControlJson(
    String method,
    Uri uri, {
    required String token,
    Map<String, dynamic>? body,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final client = HttpClient()
      ..findProxy = ((_) => 'DIRECT')
      ..connectionTimeout = timeout;
    try {
      final req = await client.openUrl(method, uri);
      if (token.isNotEmpty) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      final resp = await req.close().timeout(timeout);
      final text = await utf8.decodeStream(resp);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw HttpException('ox-tailnet API $method -> ${resp.statusCode}: $text');
      }
      if (text.trim().isEmpty) return const {};
      final decoded = jsonDecode(text);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : const {};
    } finally {
      client.close(force: true);
    }
  }

  static String _randomToken() {
    final rng = Random.secure();
    final bytes = List<int>.generate(24, (_) => rng.nextInt(256));
    return base64UrlEncode(bytes).replaceAll('=', '');
  }
}
