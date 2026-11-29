import 'package:flutter/services.dart';

enum OxDeviceUsageStatus {
  unsupported,
  permissionRequired,
  userLocked,
  unavailable,
  available,
}

class OxDeviceUsageApp {
  const OxDeviceUsageApp({required this.packageName, required this.label});

  final String packageName;
  final String label;
}

class OxDeviceUsageApps {
  const OxDeviceUsageApps({required this.status, this.apps = const []});

  final OxDeviceUsageStatus status;
  final List<OxDeviceUsageApp> apps;
}

class OxDeviceUsageToday {
  const OxDeviceUsageToday({
    required this.status,
    this.windowStart,
    this.windowEnd,
    this.foregroundByPackage = const {},
  });

  final OxDeviceUsageStatus status;
  final DateTime? windowStart;
  final DateTime? windowEnd;

  /// 依据 Android 活动事件估算的前台时长。分屏时各应用分别计时。
  final Map<String, Duration> foregroundByPackage;
}

class OxDeviceUsagePlatform {
  const OxDeviceUsagePlatform({
    this._channel = const MethodChannel(channelName),
  });

  static const channelName = 'orionekox/device_usage';
  static const maxSelectedApps = 20;
  static final _packageNamePattern = RegExp(
    r'^[A-Za-z0-9_]+(?:\.[A-Za-z0-9_]+)*$',
  );

  final MethodChannel _channel;

  Future<OxDeviceUsageStatus> status() async {
    return _statusOf(await _read('status'));
  }

  /// 返回系统设置页面是否打开。授权状态通过 [status] 单独读取。
  Future<bool> openSettings() async {
    try {
      return await _channel.invokeMethod<Object?>('openSettings') == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// 应用选择界面按需读取当前用户可启动的应用。
  Future<OxDeviceUsageApps> listApps() async {
    final data = await _read('listApps');
    final status = _statusOf(data);
    if (status != OxDeviceUsageStatus.available) {
      return OxDeviceUsageApps(status: status);
    }
    final apps = data['apps'];
    if (apps is! List<Object?>) {
      return const OxDeviceUsageApps(status: OxDeviceUsageStatus.unavailable);
    }
    final byPackage = <String, OxDeviceUsageApp>{};
    for (final app in apps) {
      if (app is! Map<Object?, Object?>) continue;
      final packageName = app['packageName'];
      final label = app['label'];
      if (packageName is String &&
          _validPackageName(packageName) &&
          label is String) {
        byPackage.putIfAbsent(
          packageName,
          () => OxDeviceUsageApp(packageName: packageName, label: label),
        );
      }
    }
    return OxDeviceUsageApps(
      status: status,
      apps: List.unmodifiable(byPackage.values),
    );
  }

  /// 从本机当天午夜统计到查询时刻，使用 Android 活动事件限定时间范围。
  Future<OxDeviceUsageToday> queryToday(Iterable<String> packageNames) async {
    final selected = packageNames.toSet();
    if (selected.length > maxSelectedApps ||
        !selected.every(_validPackageName)) {
      throw ArgumentError('请选择有效的应用，最多 $maxSelectedApps 个。');
    }
    final data = await _read('queryToday', {'packageNames': selected.toList()});
    final status = _statusOf(data);
    if (status != OxDeviceUsageStatus.available) {
      return OxDeviceUsageToday(status: status);
    }

    final start = data['windowStartMs'];
    final end = data['windowEndMs'];
    final durations = data['foregroundMsByPackage'];
    const maxDateTimeMs = 8640000000000000;
    const unavailable = OxDeviceUsageToday(
      status: OxDeviceUsageStatus.unavailable,
    );
    if (start is! int ||
        end is! int ||
        start < -maxDateTimeMs ||
        end > maxDateTimeMs ||
        end < start ||
        durations is! Map<Object?, Object?>) {
      return unavailable;
    }
    final foregroundByPackage = <String, Duration>{};
    for (final packageName in selected) {
      if (!durations.containsKey(packageName)) continue;
      final milliseconds = durations[packageName];
      if (milliseconds is! int ||
          milliseconds < 0 ||
          milliseconds > end - start) {
        return unavailable;
      }
      if (milliseconds > 0) {
        foregroundByPackage[packageName] = Duration(milliseconds: milliseconds);
      }
    }
    return OxDeviceUsageToday(
      status: status,
      windowStart: DateTime.fromMillisecondsSinceEpoch(start),
      windowEnd: DateTime.fromMillisecondsSinceEpoch(end),
      foregroundByPackage: Map.unmodifiable(foregroundByPackage),
    );
  }

  Future<Map<Object?, Object?>> _read(
    String method, [
    Map<String, Object?>? arguments,
  ]) async {
    try {
      final data = await _channel.invokeMethod<Object?>(method, arguments);
      return data is Map<Object?, Object?> ? data : const {};
    } on MissingPluginException {
      return const {'status': 'unsupported'};
    } on PlatformException {
      return const {};
    }
  }

  static bool _validPackageName(String name) =>
      name.length <= 255 && _packageNamePattern.hasMatch(name);

  static OxDeviceUsageStatus _statusOf(Map<Object?, Object?> data) {
    return switch (data['status']) {
      'unsupported' => OxDeviceUsageStatus.unsupported,
      'permissionRequired' => OxDeviceUsageStatus.permissionRequired,
      'userLocked' => OxDeviceUsageStatus.userLocked,
      'available' => OxDeviceUsageStatus.available,
      _ => OxDeviceUsageStatus.unavailable,
    };
  }
}
