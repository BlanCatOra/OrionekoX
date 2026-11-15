import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

/// 基于本地 JSON 文件的轻量持久化服务，用于跨重启保留主题、字号、
/// 背景强度、当前 Agent/会话与草稿状态。
class OxPersistenceService {
  OxPersistenceService({String? filePath})
      : _filePath = filePath ?? resolveDefaultStatePath();

  static const MethodChannel _storageChannel =
      MethodChannel('orionekox/storage');

  final String _filePath;

  String get filePath => _filePath;

  /// 异步解析并创建持久化实例：Android 优先向原生 MethodChannel 查询真实 filesDir，
  /// 桌面端落入标准用户数据目录，测试或特殊环境可通过 overrideFilePath 注入隔离路径。
  static Future<OxPersistenceService> create({
    String? overrideFilePath,
  }) async {
    if (overrideFilePath != null && overrideFilePath.trim().isNotEmpty) {
      return OxPersistenceService(filePath: overrideFilePath.trim());
    }
    const envDir = String.fromEnvironment('OX_STATE_DIR', defaultValue: '');
    if (envDir.isNotEmpty) {
      return OxPersistenceService(
        filePath: '$envDir${Platform.pathSeparator}orionekox_state.json',
      );
    }
    if (Platform.isAndroid) {
      final nativeDir = await queryNativeFilesDir();
      if (nativeDir != null && nativeDir.isNotEmpty) {
        return OxPersistenceService(
          filePath: '$nativeDir${Platform.pathSeparator}orionekox_state.json',
        );
      }
    }
    return OxPersistenceService(filePath: resolveDefaultStatePath());
  }

  /// 同步解析默认持久化文件路径（不猜测任何第三方 Android 包目录）。
  static String resolveDefaultStatePath() {
    const envDir = String.fromEnvironment('OX_STATE_DIR', defaultValue: '');
    if (envDir.isNotEmpty) {
      return '$envDir${Platform.pathSeparator}orionekox_state.json';
    }
    if (Platform.isWindows) {
      final appData = Platform.environment['APPDATA'];
      if (appData != null && appData.trim().isNotEmpty) {
        return '$appData${Platform.pathSeparator}orionekox${Platform.pathSeparator}orionekox_state.json';
      }
    } else if (Platform.isMacOS) {
      final home = Platform.environment['HOME'];
      if (home != null && home.trim().isNotEmpty) {
        return '$home/Library/Application Support/orionekox/orionekox_state.json';
      }
    } else if (!Platform.isAndroid && !Platform.isIOS) {
      final xdg = Platform.environment['XDG_DATA_HOME'];
      if (xdg != null && xdg.trim().isNotEmpty) {
        return '$xdg${Platform.pathSeparator}orionekox${Platform.pathSeparator}orionekox_state.json';
      }
      final home = Platform.environment['HOME'];
      if (home != null && home.trim().isNotEmpty) {
        return '$home${Platform.pathSeparator}.local${Platform.pathSeparator}share${Platform.pathSeparator}orionekox${Platform.pathSeparator}orionekox_state.json';
      }
    }
    return '${Directory.systemTemp.path}${Platform.pathSeparator}orionekox_state.json';
  }

  /// 查询宿主 Android MainActivity 注册的 orionekox/storage 通道获取应用私有 filesDir。
  static Future<String?> queryNativeFilesDir() async {
    try {
      final res = await _storageChannel.invokeMethod<String>('getFilesDir');
      if (res != null && res.trim().isNotEmpty) return res.trim();
    } catch (_) {}
    return null;
  }

  Future<Map<String, dynamic>> load() async {
    try {
      final file = File(_filePath);
      if (!await file.exists()) return <String, dynamic>{};
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return <String, dynamic>{};
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      return <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Map<String, dynamic> loadSync() {
    try {
      final file = File(_filePath);
      if (!file.existsSync()) return <String, dynamic>{};
      final raw = file.readAsStringSync();
      if (raw.trim().isEmpty) return <String, dynamic>{};
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      return <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<void> save(Map<String, dynamic> state) async {
    final file = File(_filePath);
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(state));
  }

  void saveSync(Map<String, dynamic> state) {
    final file = File(_filePath);
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(jsonEncode(state));
  }
}
