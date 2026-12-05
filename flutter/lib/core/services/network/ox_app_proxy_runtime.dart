import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'ox_local_proxy_bridge.dart';
import 'ox_mihomo_controller.dart';
import 'ox_network_proxy.dart';

/// Optional userspace Tailscale backend hook (populated by `OxTailscaleService`).
abstract class OxTailscaleBackend {
  bool get isRunning;
  String? get httpProxyUrl;
  String? get socksProxyUrl;
  int? get socksPort;
  String get tailscaleIp;
  String get magicDnsName;
  String get backendState;
  String get authUrl;
  String get lastError;
  bool get advertisingExitNode;
  String get activeExitNode;

  Future<void> reconcile({
    required bool enabled,
    required OxTailscaleConfig config,
    required Directory workDir,
    String? androidNativeLibDir,
    int? fixedSocksPort,
    String? upstreamHttpProxyUrl,
  });

  Future<void> stop();
  Future<void> logout();
}

class OxProxyConnectivityResult {
  const OxProxyConnectivityResult({
    required this.ok,
    required this.elapsedMs,
    this.statusCode,
    this.viaProxyUrl,
    this.error,
  });

  final bool ok;
  final int elapsedMs;
  final int? statusCode;
  final String? viaProxyUrl;
  final String? error;
}

class OxProxyHttpOverrides extends HttpOverrides {
  OxProxyHttpOverrides(this._runtime);

  final OxAppProxyRuntime _runtime;

  @override
  String findProxyFromEnvironment(Uri url, Map<String, String>? environment) {
    final resolved = _runtime.resolveDartFindProxy(url);
    if (resolved != 'DIRECT') return resolved;
    return super.findProxyFromEnvironment(url, environment);
  }
}

/// Central runtime coordinating userspace Mihomo, Tailscale, and manual proxy
/// listeners on `127.0.0.1`. Never touches Android `VpnService` or Mihomo `tun`.
class OxAppProxyRuntime extends ChangeNotifier {
  OxAppProxyRuntime._();

  static final OxAppProxyRuntime instance = OxAppProxyRuntime._();

  final OxMihomoController mihomo = OxMihomoController();
  final OxLocalProxyBridge _manualBridge = OxLocalProxyBridge();

  OxTailscaleBackend? _tailscaleBackend;
  OxNetworkProxyConfig _config = const OxNetworkProxyConfig();
  OxMihomoSnapshot _mihomoSnapshot = const OxMihomoSnapshot();
  String _lastError = '';
  bool _reconciling = false;
  Future<void> _serialQueue = Future<void>.value();

  String? _androidNativeLibDir;
  Directory? _workRootDir;
  Future<void> Function(Map<String, String> containerEnv)? onSyncContainerEnv;

  OxNetworkProxyConfig get config => _config;
  OxMihomoSnapshot get mihomoSnapshot => _mihomoSnapshot;
  OxTailscaleBackend? get tailscale => _tailscaleBackend;
  String get lastError => _lastError;
  bool get isReconciling => _reconciling;

  void attachTailscaleBackend(OxTailscaleBackend backend) {
    _tailscaleBackend = backend;
    notifyListeners();
  }

  void notifyChanged() => notifyListeners();

  void configureEnvironment({
    Directory? workRootDir,
    String? androidNativeLibDir,
    Future<void> Function(Map<String, String> containerEnv)? syncContainerEnv,
  }) {
    if (workRootDir != null) _workRootDir = workRootDir;
    if (androidNativeLibDir != null) _androidNativeLibDir = androidNativeLibDir;
    if (syncContainerEnv != null) onSyncContainerEnv = syncContainerEnv;
  }

  static void installHttpOverrides() {
    HttpOverrides.global = OxProxyHttpOverrides(instance);
  }

  String? get activeHttpProxyUrl {
    switch (_config.mode) {
      case OxProxyMode.off:
        return null;
      case OxProxyMode.mihomo:
      case OxProxyMode.tailscaleAndMihomo:
        return mihomo.httpProxyUrl;
      case OxProxyMode.tailscaleOnly:
        return _tailscaleBackend?.httpProxyUrl;
      case OxProxyMode.manual:
        if (_manualBridge.isRunning) return _manualBridge.localHttpProxyUrl;
        final uri = _config.manualUpstreamUri;
        if (uri == null) return null;
        if (_config.scheme == OxProxyScheme.http &&
            _config.username.isEmpty &&
            _config.password.isEmpty) {
          return uri.toString();
        }
        return null;
    }
  }

  String? get activeSocksProxyUrl {
    switch (_config.mode) {
      case OxProxyMode.off:
        return null;
      case OxProxyMode.mihomo:
      case OxProxyMode.tailscaleAndMihomo:
        return mihomo.socksProxyUrl;
      case OxProxyMode.tailscaleOnly:
        return _tailscaleBackend?.socksProxyUrl;
      case OxProxyMode.manual:
        if (_config.scheme == OxProxyScheme.socks5) {
          return _config.manualUpstreamUri?.toString();
        }
        return activeHttpProxyUrl;
    }
  }

  String resolveDartFindProxy(Uri url) {
    if (!_config.isEnabled || !_config.scopes.apiRequests) {
      return 'DIRECT';
    }
    if (OxNetworkProxyConfig.matchesNoProxy(
      url.host,
      _config.effectiveNoProxyCsv,
    )) {
      return 'DIRECT';
    }
    final httpUrl = activeHttpProxyUrl;
    if (httpUrl == null) return 'DIRECT';
    final parsed = Uri.tryParse(httpUrl);
    if (parsed == null || parsed.host.isEmpty || !parsed.hasPort) {
      return 'DIRECT';
    }
    return 'PROXY ${parsed.host}:${parsed.port}';
  }

  Map<String, String> envFor(
    OxProxyScope scope, {
    Map<String, String>? baseEnv,
  }) {
    final env = <String, String>{...?baseEnv};
    for (final key in OxNetworkProxyConfig.proxyEnvKeys) {
      env.remove(key);
    }
    if (!_config.isEnabled || !_config.scopes.isEnabled(scope)) {
      return env;
    }
    final httpUrl = activeHttpProxyUrl;
    final socksUrl = activeSocksProxyUrl;
    if ((httpUrl == null || httpUrl.isEmpty) &&
        (socksUrl == null || socksUrl.isEmpty)) {
      return env;
    }
    env.addAll(
      OxNetworkProxyConfig.buildProcessEnv(
        httpProxyUrl: httpUrl,
        socksProxyUrl: socksUrl,
        noProxyCsv: _config.effectiveNoProxyCsv,
      ),
    );
    return env;
  }

  List<String> chromiumProxyArgs() {
    if (!_config.isEnabled || !_config.scopes.other) {
      return const [];
    }
    final httpUrl = activeHttpProxyUrl;
    if (httpUrl == null || httpUrl.isEmpty) return const [];
    final bypass = _config.effectiveNoProxyCsv.replaceAll(',', ';');
    return [
      '--proxy-server=$httpUrl',
      if (bypass.isNotEmpty) '--proxy-bypass-list=$bypass',
    ];
  }

  Future<void> applyConfig(OxNetworkProxyConfig next) {
    _config = next;
    notifyListeners();
    _serialQueue = _serialQueue
        .catchError((_) {})
        .then((_) => _reconcile(next));
    return _serialQueue;
  }

  Future<void> refreshMihomoSnapshot() async {
    _mihomoSnapshot = await mihomo.fetchSnapshot();
    notifyListeners();
  }

  Future<void> selectMihomoNode(String groupName, String nodeName) async {
    await mihomo.selectProxy(groupName, nodeName);
    await refreshMihomoSnapshot();
  }

  Future<void> setMihomoRuleMode(OxMihomoRuleMode mode) async {
    if (mihomo.isRunning) {
      await mihomo.patchRuleMode(mode);
    }
  }

  Future<int?> testMihomoNodeDelay(String nodeName) async {
    final delay = await mihomo.testDelay(
      nodeName,
      url: _config.mihomo.latencyTestUrl,
    );
    await refreshMihomoSnapshot();
    return delay;
  }

  Future<Map<String, int?>> testMihomoGroupDelays(List<String> nodeNames) async {
    final results = await mihomo.testGroupDelays(
      nodeNames,
      url: _config.mihomo.latencyTestUrl,
    );
    await refreshMihomoSnapshot();
    return results;
  }

  Future<OxProxyConnectivityResult> testConnectivity({Uri? targetUri}) async {
    final uri =
        targetUri ?? Uri.parse('https://www.gstatic.com/generate_204');
    final sw = Stopwatch()..start();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(uri);
      final resp = await req.close().timeout(const Duration(seconds: 12));
      await resp.drain<void>();
      sw.stop();
      return OxProxyConnectivityResult(
        ok: resp.statusCode >= 200 && resp.statusCode < 400,
        elapsedMs: sw.elapsedMilliseconds,
        statusCode: resp.statusCode,
        viaProxyUrl: activeHttpProxyUrl,
      );
    } catch (e) {
      sw.stop();
      return OxProxyConnectivityResult(
        ok: false,
        elapsedMs: sw.elapsedMilliseconds,
        viaProxyUrl: activeHttpProxyUrl,
        error: e.toString(),
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<void> shutdown() async {
    await mihomo.stop();
    await _manualBridge.stop();
    await _tailscaleBackend?.stop();
    _mihomoSnapshot = const OxMihomoSnapshot();
    notifyListeners();
  }

  @visibleForTesting
  void resetForTest() {
    _config = const OxNetworkProxyConfig();
    _mihomoSnapshot = const OxMihomoSnapshot();
    _lastError = '';
    _reconciling = false;
    _serialQueue = Future<void>.value();
    unawaited(mihomo.stop());
    unawaited(_manualBridge.stop());
    notifyListeners();
  }

  Future<void> _reconcile(OxNetworkProxyConfig cfg) async {
    _reconciling = true;
    _lastError = '';
    notifyListeners();

    try {
      final rootDir = _workRootDir ??
          Directory('${Directory.systemTemp.path}/orionekox-network');
      final needsTailscale = cfg.mode == OxProxyMode.tailscaleOnly ||
          cfg.mode == OxProxyMode.tailscaleAndMihomo;
      final needsMihomo = cfg.mode == OxProxyMode.mihomo ||
          cfg.mode == OxProxyMode.tailscaleAndMihomo;
      final needsManualBridge = cfg.mode == OxProxyMode.manual &&
          cfg.manualUpstreamUri != null &&
          (cfg.scheme == OxProxyScheme.socks5 ||
              cfg.scheme == OxProxyScheme.https ||
              cfg.username.isNotEmpty ||
              cfg.password.isNotEmpty);

      if (!needsManualBridge) {
        await _manualBridge.stop();
      } else {
        await _manualBridge.start(
          upstreamScheme: cfg.scheme,
          upstreamHost: cfg.host.trim(),
          upstreamPort: cfg.port,
          username: cfg.username,
          password: cfg.password,
        );
      }

      if (!needsTailscale) {
        await _tailscaleBackend?.stop();
      }

      final hasActiveMihomoProfile = cfg.mihomo.activeProfile != null &&
          cfg.mihomo.activeProfile!.rawYaml.trim().isNotEmpty;

      if (cfg.mode == OxProxyMode.tailscaleAndMihomo &&
          hasActiveMihomoProfile &&
          needsMihomo) {
        final bin = await OxMihomoController.resolveBinaryPath(
          overridePath: cfg.mihomo.binaryPathOverride,
          androidNativeLibDir: _androidNativeLibDir,
        );
        if (bin == null) {
          await mihomo.stop();
          _mihomoSnapshot = const OxMihomoSnapshot(
            lastError: '未找到 ox-mihomo 内核二进制文件',
          );
          _lastError = '未找到 ox-mihomo 内核二进制文件，请先构建或指定内核路径';
        } else {
          final tsSocksPort = await OxMihomoController.allocateLoopbackPort();
          await mihomo.start(
            binaryPath: bin,
            workDir: Directory('${rootDir.path}/mihomo'),
            config: cfg.mihomo,
            tailscaleSocksPort: tsSocksPort,
            chainViaTailscale: true,
          );
          _mihomoSnapshot = await mihomo.fetchSnapshot();
          if (_tailscaleBackend != null) {
            await _tailscaleBackend!.reconcile(
              enabled: true,
              config: cfg.tailscale,
              workDir: Directory('${rootDir.path}/tailnet'),
              androidNativeLibDir: _androidNativeLibDir,
              fixedSocksPort: tsSocksPort,
              upstreamHttpProxyUrl: mihomo.httpProxyUrl,
            );
          }
        }
      } else {
        if (needsTailscale) {
          if (_tailscaleBackend != null) {
            await _tailscaleBackend!.reconcile(
              enabled: true,
              config: cfg.tailscale,
              workDir: Directory('${rootDir.path}/tailnet'),
              androidNativeLibDir: _androidNativeLibDir,
            );
          } else if (cfg.mode == OxProxyMode.tailscaleOnly) {
            _lastError = 'Tailscale 用户态核心尚未初始化';
          }
        }

        if (!needsMihomo) {
          await mihomo.stop();
          _mihomoSnapshot = const OxMihomoSnapshot();
        } else if (!hasActiveMihomoProfile) {
          await mihomo.stop();
          _mihomoSnapshot = const OxMihomoSnapshot();
        } else {
          final bin = await OxMihomoController.resolveBinaryPath(
            overridePath: cfg.mihomo.binaryPathOverride,
            androidNativeLibDir: _androidNativeLibDir,
          );
          if (bin == null) {
            await mihomo.stop();
            _mihomoSnapshot = const OxMihomoSnapshot(
              lastError: '未找到 ox-mihomo 内核二进制文件',
            );
            _lastError = '未找到 ox-mihomo 内核二进制文件，请先构建或指定内核路径';
          } else {
            await mihomo.start(
              binaryPath: bin,
              workDir: Directory('${rootDir.path}/mihomo'),
              config: cfg.mihomo,
              tailscaleSocksPort: _tailscaleBackend?.socksPort,
              chainViaTailscale: false,
            );
            _mihomoSnapshot = await mihomo.fetchSnapshot();
          }
        }
      }

      if (onSyncContainerEnv != null) {
        final containerEnv = envFor(OxProxyScope.containerCli);
        await onSyncContainerEnv!(containerEnv);
      }
    } catch (e) {
      _lastError = e.toString();
    } finally {
      _reconciling = false;
      notifyListeners();
    }
  }
}
