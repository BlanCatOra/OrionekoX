import 'dart:math' as math;

import 'package:flutter/services.dart';

/// 主题日夜切换模式。
enum OxBrightnessMode {
  /// 跟随系统深浅色外观（默认）。
  system,

  /// 手动固定浅色。
  light,

  /// 手动固定深色。
  dark,

  /// 按所在地日出日落时间自动切换日夜模式。
  sunSchedule,
}

/// 离线天文日出日落计算器（基于 NOAA 太阳赤纬与时角公式，无需联网，误差约 ±2 分钟）。
abstract final class OxSunSchedule {
  static const MethodChannel _locationChannel =
      MethodChannel('orionekox/location');

  /// 常见城市经纬度快捷预设（纬度、经度）。
  static const List<({String name, double lat, double lon})> cityPresets =
      <({String name, double lat, double lon})>[
    (name: '北京', lat: 39.9042, lon: 116.4074),
    (name: '上海', lat: 31.2304, lon: 121.4737),
    (name: '深圳', lat: 22.5431, lon: 114.0579),
    (name: '成都', lat: 30.5728, lon: 104.0668),
    (name: '香港', lat: 22.3193, lon: 114.1694),
    (name: '东京', lat: 35.6762, lon: 139.6503),
    (name: '纽约', lat: 40.7128, lon: -74.0060),
    (name: '伦敦', lat: 51.5074, lon: -0.1278),
  ];

  /// 尝试通过原生通道读取设备最近粗略定位（需用户已授予位置权限，无权限时静默返回 null）。
  static Future<({double lat, double lon})?> fetchDeviceLocation() async {
    try {
      final map = await _locationChannel
          .invokeMapMethod<String, dynamic>('getLastKnownLocation');
      if (map == null) return null;
      final lat = (map['latitude'] as num?)?.toDouble();
      final lon = (map['longitude'] as num?)?.toDouble();
      if (lat == null || lon == null) return null;
      if (lat.isNaN || lon.isNaN) return null;
      return (lat: lat.clamp(-89.9, 89.9), lon: lon.clamp(-180.0, 180.0));
    } catch (_) {
      return null;
    }
  }

  /// 计算指定日期与经纬度的本地日出、日落时刻。
  ///
  /// 极昼或极夜地区返回标准回退（06:30 / 18:30）。
  static ({DateTime sunrise, DateTime sunset}) computeSunTimes({
    required DateTime date,
    required double latitude,
    required double longitude,
  }) {
    final dayStart = DateTime(date.year, date.month, date.day);
    final dayOfYear = dayStart.difference(DateTime(date.year, 1, 1)).inDays + 1;
    final tzOffsetHours = date.timeZoneOffset.inMinutes / 60.0;

    // 太阳平均近点角与赤纬（弧度）
    final gamma = 2.0 * math.pi / 365.0 * (dayOfYear - 1);
    final eqTimeMinutes = 229.18 *
        (0.000075 +
            0.001868 * math.cos(gamma) -
            0.032077 * math.sin(gamma) -
            0.014615 * math.cos(2 * gamma) -
            0.040849 * math.sin(2 * gamma));
    final decl = 0.006918 -
        0.399912 * math.cos(gamma) +
        0.070257 * math.sin(gamma) -
        0.006758 * math.cos(2 * gamma) +
        0.000907 * math.sin(2 * gamma) -
        0.002697 * math.cos(3 * gamma) +
        0.00148 * math.sin(3 * gamma);

    final latRad = latitude * math.pi / 180.0;
    const zenithRad = 90.833 * math.pi / 180.0;
    final cosHa = (math.cos(zenithRad) / (math.cos(latRad) * math.cos(decl))) -
        math.tan(latRad) * math.tan(decl);

    if (cosHa.isNaN || cosHa < -1.0 || cosHa > 1.0) {
      return (
        sunrise: dayStart.add(const Duration(hours: 6, minutes: 30)),
        sunset: dayStart.add(const Duration(hours: 18, minutes: 30)),
      );
    }

    final haDeg = math.acos(cosHa) * 180.0 / math.pi;
    final solarNoonMin = 720.0 - 4.0 * longitude - eqTimeMinutes + tzOffsetHours * 60.0;
    final sunriseMin = (solarNoonMin - haDeg * 4.0).round().clamp(0, 1439);
    final sunsetMin = (solarNoonMin + haDeg * 4.0).round().clamp(0, 1439);

    return (
      sunrise: dayStart.add(Duration(minutes: sunriseMin)),
      sunset: dayStart.add(Duration(minutes: sunsetMin)),
    );
  }

  /// 当前时刻是否处于日落之后 / 日出之前的夜间时段。
  static bool isNightNow({
    DateTime? now,
    required double latitude,
    required double longitude,
  }) {
    final t = now ?? DateTime.now();
    final sun = computeSunTimes(
      date: t,
      latitude: latitude,
      longitude: longitude,
    );
    return t.isBefore(sun.sunrise) || !t.isBefore(sun.sunset);
  }

  static String formatHm(DateTime dt) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }
}
