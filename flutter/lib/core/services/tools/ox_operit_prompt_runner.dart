import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_tool_package.dart';

/// 同一轮复用已校验的安装包，每次回调在独立的脚本环境里运行。
class OxOperitPromptModule {
  const OxOperitPromptModule(
    this.installed,
    this.archive,
    this.entry,
    this.source,
    this.environment,
  );
  final OxInstalledOperitPackage installed;
  final Uint8List archive;
  final String entry, source;
  final Map<String, String> environment;
}

class OxOperitPromptRunner {
  const OxOperitPromptRunner(this.store);
  final OxOperitPackageStore store;
  static const _channel = MethodChannel('orionekox/operit_script');

  Future<List<String>> discover(OxInstalledOperitPackage installed) async {
    final module = await open(installed);
    if (module == null) return const [];
    final value = await _invoke('discoverFinalize', module, const {});
    if (value is! List ||
        value.any((item) => item is! String || item.trim().isEmpty)) {
      throw const FormatException('工具包返回了无效的预处理清单');
    }
    return List.unmodifiable(value.cast<String>().toSet().toList()..sort());
  }

  Future<OxOperitPromptModule?> open(OxInstalledOperitPackage installed) async {
    if (!installed.filename.toLowerCase().endsWith('.toolpkg')) return null;
    var current = store.currentInstallation(installed);
    if (current.needsIndexUpdate) {
      final indexed = await store.refreshIndex(
        current.key,
        current.sourceDigest,
      );
      if (indexed == null || indexed.needsIndexUpdate) {
        throw const FormatException('工具包清单尚未就绪');
      }
      current = store.currentInstallation(installed);
    }
    final bytes = await store.readSource(current);
    final main = await OxOperitToolPackageReader().readMainScript(bytes);
    if (main == null) return null;
    final groups = <String, List<OxOperitEnvironmentField>>{};
    for (final field in current.package.environment) {
      (groups[field.name] ??= []).add(field);
    }
    // 主包可读自己的配置。子包同名项只有在主清单指定了同名项时才有唯一取值。
    final fields = <String, OxOperitEnvironmentField>{};
    for (final entry in groups.entries) {
      final field = entry.value.length == 1
          ? entry.value.single
          : entry.value.where((f) => f.scope.isEmpty).firstOrNull;
      if (field != null) fields[entry.key] = field;
    }
    final env = await store.environmentForRun(
      current,
      fields,
      requireConfigured: false,
    );
    final module = OxOperitPromptModule(
      current,
      bytes,
      main.entry,
      main.source,
      env,
    );
    ensureCurrent(module);
    return module;
  }

  void ensureCurrent(OxOperitPromptModule module) {
    if (store.currentInstallation(module.installed).environmentRevision !=
        module.installed.environmentRevision) {
      throw const FormatException('工具包配置已更改，请重新发送');
    }
  }

  Future<Object?> run(
    OxOperitPromptModule module,
    Map<String, dynamic> event,
  ) => _invoke('runFinalize', module, event);

  Future<Object?> _invoke(
    String method,
    OxOperitPromptModule module,
    Map<String, dynamic> event,
  ) async {
    ensureCurrent(module);
    try {
      final json = await _channel.invokeMethod<String>(method, {
        'source': module.source,
        'entry': module.entry,
        'archive': module.archive,
        'environment': jsonEncode(module.environment),
        'arguments': jsonEncode(event),
      });
      ensureCurrent(module);
      if (json == null) throw const FormatException('预处理没有返回结果');
      return jsonDecode(json);
    } on PlatformException catch (e) {
      throw FormatException(e.message ?? '对话预处理失败');
    } on MissingPluginException {
      throw const FormatException('此设备缺少 Operit 预处理运行环境');
    }
  }
}
