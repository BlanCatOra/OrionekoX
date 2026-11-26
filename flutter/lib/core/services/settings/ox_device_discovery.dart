import 'dart:async';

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

/// 设备发现服务。
///
/// 通过 Android NSD 查找局域网中的 Ox Host。
/// 平台不支持或未注册通道时返回空列表并给出原因，不伪造设备。
class OxDeviceDiscoveryService {
  OxDeviceDiscoveryService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('orionekox/discovery');

  final MethodChannel _channel;

  /// 平台是否支持发现。
  Future<bool> isSupported() async {
    try {
      final value = await _channel.invokeMethod<bool>('isSupported');
      return value ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// 扫描一次，返回发现的主机列表。
  ///
  /// 通道不可用时返回空列表——调用方据此显示「未发现」而不是假设备。
  Future<List<OxDiscoveredHost>> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    try {
      final raw = await _channel
          .invokeMethod<List<Object?>>('discover')
          .timeout(timeout);
      if (raw == null) return const <OxDiscoveredHost>[];
      return raw
          .map(OxDiscoveredHost.fromMap)
          .whereType<OxDiscoveredHost>()
          .toList(growable: false);
    } on MissingPluginException {
      return const <OxDiscoveredHost>[];
    } on PlatformException {
      return const <OxDiscoveredHost>[];
    } on TimeoutException {
      return const <OxDiscoveredHost>[];
    }
  }
}
