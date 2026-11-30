import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 屏幕刷新率与显示参数原生桥接服务。
abstract final class OxDisplayService {
  static const MethodChannel _channel = MethodChannel('orionekox/display');

  static Future<List<int>> supportedRefreshRates() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return const [];
    try {
      return await _channel.invokeListMethod<int>('supportedRefreshRates') ?? const [];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  /// 请求系统切换首选刷新率（Hz）；`0` 表示恢复系统自动。
  static Future<bool> setPreferredRefreshRate(int hz) async {
    if (!Platform.isAndroid) return false;
    try {
      final ok = await _channel.invokeMethod<bool>(
        'setPreferredRefreshRate',
        <String, dynamic>{'hz': hz},
      );
      return ok ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}
