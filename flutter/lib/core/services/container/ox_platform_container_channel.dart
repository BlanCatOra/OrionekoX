import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../harness/harness_types.dart';
import 'ox_container_service.dart';

/// 走平台通道的容器实现。
///
/// 对应原生 `runtime/OxContainerRuntime.kt`，通道名 `orionekox/container`。
///
/// 与 [OxUnavailableContainerChannel] 的区别：那个是「这个平台没有容器」的
/// 降级实现，这个是真实设备上的实现。非 Android 平台或通道未注册时，
/// 每次调用会抛 [MissingPluginException]，由 [OxContainerService] 统一
/// 落到 error 状态并保留原因——不静默假装成功。
class OxPlatformContainerChannel
    with OxContainerCommandRunner, OxScopedContainerDiagnostics, OxContainerArchiveInstaller
    implements OxContainerChannel {
  OxPlatformContainerChannel({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(OxContainerRuntime.channelName);

  final MethodChannel _channel;

  @override
  Future<OxContainerState> state() async {
    final name = await _channel.invokeMethod<String>('state');
    return _parseState(name);
  }

  @override
  Future<String> errorText() async =>
      await _channel.invokeMethod<String>('errorText') ?? '';

  @override
  Future<bool> install() async =>
      await _channel.invokeMethod<bool>('install') ?? false;

  @override
  bool get supportsArchive => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<OxContainerArchive?> pickArchive() async {
    const picker = MethodChannel('orionekox/file_picker');
    final data = await picker.invokeMapMethod<String, String>('pickUbuntuArchive');
    if (data == null) return null;
    final uri = data['uri'];
    final name = data['name'];
    final release = data['release'];
    if (uri == null || name == null || release == null) {
      throw const FormatException('无法读取归档信息，请重新选择');
    }
    return (uri: uri, name: name, release: release);
  }

  @override
  Future<bool> installArchive(OxContainerArchive archive) async =>
      await _channel.invokeMethod<bool>('install', {'archiveUri': archive.uri}) ?? false;

  @override
  Future<void> cancelInstall() async {
    await _channel.invokeMethod<bool>('cancelInstall');
  }

  @override
  Future<bool> start() async =>
      await _channel.invokeMethod<bool>('start') ?? false;

  @override
  Future<bool> stop() async =>
      await _channel.invokeMethod<bool>('stop') ?? false;

  @override
  Future<bool> isRunning() async =>
      await _channel.invokeMethod<bool>('isRunning') ?? false;

  @override
  Future<String> diagnostics() async =>
      await _channel.invokeMethod<String>('diagnostics') ?? '';

  @override
  Future<String> diagnosticsFor(int owner) async =>
      await _channel.invokeMethod<String>('diagnostics', {'owner': owner}) ?? '';

  @override
  Future<void> cancelDiagnostics(int owner) =>
      _channel.invokeMethod<void>('cancelDiagnostics', {'owner': owner});

  Future<void> setProxyEnv(Map<String, String> env) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    await _channel.invokeMethod<bool>('setProxyEnv', {'env': env});
  }

  Future<String?> nativeLibraryDir() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    final dir = await _channel.invokeMethod<String>('nativeLibraryDir');
    return (dir != null && dir.isNotEmpty) ? dir : null;
  }

  Future<({String endpoint, String token})> ensureHarnessBridge() async {
    final result = await _channel.invokeMapMethod<String, String>(
      'ensureHarnessBridge',
    );
    final error = result?['error'];
    if (error != null) throw OxHarnessException(error);
    return (endpoint: result?['endpoint'] ?? '', token: result?['token'] ?? '');
  }

  /// 在容器内执行一条命令并返回输出。
  ///
  /// 原生返回结构化结果 `{ok, exit, output, error}`，不是纯字符串。
  /// 这里读出正文；非零退出时把退出码与错误拼在后面，不静默丢失。
  ///
  /// 这是唯一会跑用户命令的入口，只供 compact 模板这类明确配置的用途。
  @override
  Future<String> runCommand(String command, {int timeoutMs = 120000}) async {
    final raw = await _channel.invokeMethod<Object>(
      'runCommand',
      <String, Object>{
        'command': command,
        'timeoutMs': timeoutMs,
      },
    );
    return _formatCommandResult(raw);
  }

  /// 把原生结构化结果压成文本。
  ///
  /// 兼容两种形状：
  /// - 结构化 Map：`{ok, exit, output, error}`
  /// - 纯字符串（旧实现或降级通道）
  static String _formatCommandResult(Object? raw) {
    if (raw == null) return '';
    if (raw is String) return raw;
    if (raw is! Map) return raw.toString();

    final output = raw['output']?.toString() ?? '';
    final ok = raw['ok'] == true;
    final exit = raw['exit'];
    final error = raw['error']?.toString() ?? '';

    if (ok) return output;

    // 失败：保留正文，并把退出码与错误带上。
    final parts = <String>[];
    if (output.isNotEmpty) parts.add(output);
    final exitText = exit == null ? '' : exit.toString();
    if (exitText.isNotEmpty && exitText != '-1') {
      parts.add('(exit $exitText)');
    }
    if (error.isNotEmpty) parts.add(error);
    return parts.join('\n');
  }

  /// 平台返回的状态名映射到枚举。
  ///
  /// 未知字符串一律落到 [OxContainerState.none]：宁可显示「未安装」让用户
  /// 看到安装入口，也不要显示一个不存在的状态把界面卡住。
  static OxContainerState _parseState(String? name) {
    switch (name) {
      case 'installing':
        return OxContainerState.installing;
      case 'ready':
        return OxContainerState.ready;
      case 'error':
        return OxContainerState.error;
      default:
        return OxContainerState.none;
    }
  }
}

/// 通道名常量，与原生 `OxContainerRuntime.CHANNEL` 保持一致。
class OxContainerRuntime {
  const OxContainerRuntime._();

  static const String channelName = 'orionekox/container';
}
