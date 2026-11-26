import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_tool_package.dart';

class OxOperitScriptRunner {
  const OxOperitScriptRunner(this.store);

  final OxOperitPackageStore store;
  static const _channel = MethodChannel('orionekox/operit_script');

  Future<String> run(
    OxInstalledOperitPackage installed,
    OxOperitTool tool,
    Map<String, dynamic> arguments,
  ) async {
    if (tool.advice ||
        !installed.package.tools.any(
          (item) => item.name == tool.name && !item.advice,
        )) {
      throw const FormatException('工具清单没有可执行的同名工具');
    }
    final source = await store.readJavaScript(installed);
    try {
      final raw = await _channel.invokeMethod<String>('run', {
        'source': source,
        'tool': tool.name,
        'arguments': jsonEncode(arguments),
      });
      if (raw == null) throw const FormatException('工具没有返回结果');
      final value = jsonDecode(raw);
      return value is String
          ? value
          : const JsonEncoder.withIndent('  ').convert(value);
    } on PlatformException catch (error) {
      throw FormatException(error.message ?? 'Operit 工具执行失败');
    } on MissingPluginException {
      throw const FormatException('当前设备没有 Operit 执行环境');
    }
  }
}
