import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:flutter/services.dart';

/// 一台被发现的 Harness 主机。
///
/// 字段与原生 `OxDeviceDiscovery.Device` 对齐：name / host / port。
class OxDiscoveredHost {
  const OxDiscoveredHost({
    required this.name,
    required this.host,
    required this.port,
  });

  final String name;
  final String host;
  final int port;

  /// 主机与端口，IPv6 地址使用方括号并保留网络接口标识。
  String get endpoint => Uri(host: host, port: port).authority;

  /// 从平台通道返回的映射还原；字段异常时返回 null。
  static OxDiscoveredHost? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['name'];
    final host = raw['host'];
    final port = raw['port'];
    if (name is! String || host is! String || port is! int) return null;
    if (host.trim().isEmpty || port < 1 || port > 65535) return null;
    try {
      final address = Uri(host: host.trim(), port: port);
      return OxDiscoveredHost(name: name, host: address.host, port: port);
    } on FormatException {
      return null;
    }
  }
}

/// 通过 Android NSD 或 Linux Avahi 查找局域网中的 Ox Host。
class OxDeviceDiscoveryService {
  OxDeviceDiscoveryService({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('orionekox/discovery');

  final MethodChannel _channel;
  static int _nextId = 0;
  int? _activeId;

  Future<bool> isSupported() async {
    try {
      return await _channel.invokeMethod<bool>('isSupported') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<List<OxDiscoveredHost>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final id = ++_nextId;
    _activeId = id;
    try {
      final raw = await _channel
          .invokeMethod<List<Object?>>('discover', {'scanId': id})
          .timeout(timeout);
      return (raw ?? const [])
          .map(OxDiscoveredHost.fromMap)
          .whereType<OxDiscoveredHost>()
          .toList(growable: false);
    } on MissingPluginException {
      return const <OxDiscoveredHost>[];
    } on TimeoutException {
      unawaited(_cancel(id));
      throw const _ScanError('扫描超时，请重试或手动输入主机地址。');
    } on PlatformException catch (error) {
      if (error.code == 'AVAHI_UNAVAILABLE') {
        throw const _ScanError('无法连接 Avahi 服务。请启动该服务，或手动输入主机地址。');
      }
      throw const _ScanError('局域网扫描中断，请重试或手动输入主机地址。');
    } finally {
      if (_activeId == id) _activeId = null;
    }
  }

  Future<void> _cancel(int id) async {
    if (!Platform.isLinux) return;
    try {
      await _channel.invokeMethod<void>('cancel', {'scanId': id});
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }
}

class _ScanError implements Exception {
  const _ScanError(this.message);
  final String message;
}

/// 一次页面扫描的结果只属于发起它的页面。
class OxDeviceDiscoveryScan extends ChangeNotifier {
  int _generation = 0;
  int? _nativeId;
  OxDeviceDiscoveryService? _service;
  List<OxDiscoveredHost>? hosts;
  String message = '';
  bool get scanning => _service != null;
  bool get canCancel => scanning && Platform.isLinux;

  Future<void> start(OxDeviceDiscoveryService service) async {
    _stop();
    final generation = _generation;
    _service = service;
    hosts = null;
    message = '';
    notifyListeners();
    try {
      final supported = await service.isSupported();
      if (generation != _generation) return;
      if (!supported) throw const _ScanError('当前平台不支持设备发现。');
      final result = service.discover();
      _nativeId = service._activeId;
      final found = await result;
      if (generation != _generation) return;
      hosts = found;
      message = found.isEmpty
          ? '未发现可连接的主机。请确认 Ox Host 已开启局域网公告。'
          : '发现 ${found.length} 台主机。';
    } on _ScanError catch (error) {
      if (generation != _generation) return;
      hosts = const [];
      message = error.message;
    } finally {
      if (generation == _generation) {
        _service = null;
        _nativeId = null;
        notifyListeners();
      }
    }
  }

  void _stop() {
    _generation++;
    final id = _nativeId;
    if (id != null) unawaited(_service!._cancel(id));
    _nativeId = null;
    _service = null;
  }

  void cancel() {
    if (!scanning) return;
    _stop();
    notifyListeners();
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }
}
