import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_tool_package.dart';

class OxOperitScriptRunner {
  const OxOperitScriptRunner(this.store);

  final OxOperitPackageStore store;
  static const _channel = MethodChannel('orionekox/operit_script');
  static final _exportName = RegExp(r'^[A-Za-z_][A-Za-z0-9_]{0,63}$');
  static final _subpackageId = RegExp(r'^[A-Za-z0-9_-]+$');

  static bool canRun(OxInstalledOperitPackage installed, OxOperitTool tool) {
    if (tool.advice) return false;
    final parts = tool.name.split(':');
    final filename = installed.filename.toLowerCase();
    if (!_exportName.hasMatch(parts.last)) return false;
    if (filename.endsWith('.js')) return parts.length == 1;
    return filename.endsWith('.toolpkg') &&
        parts.length == 2 &&
        _subpackageId.hasMatch(parts.first);
  }

  Future<String> run(
    OxInstalledOperitPackage installed,
    OxOperitTool tool,
    Map<String, dynamic> arguments,
  ) async {
    if (!canRun(installed, tool) ||
        !installed.package.tools.any(
          (item) => item.name == tool.name && !item.advice,
        )) {
      throw const FormatException('工具清单没有可执行的同名工具');
    }
    final parts = tool.name.split(':');
    final bytes = await store.readSource(installed);
    final subpackage = parts.length == 1
        ? null
        : await OxOperitToolPackageReader().readSubpackageScript(
            bytes,
            parts.first,
          );
    try {
      final raw = await _channel.invokeMethod<String>('run', {
        'source': subpackage?.source ?? utf8.decode(bytes),
        if (subpackage != null) ...{
          'archive': bytes,
          'entry': subpackage.entry,
        },
        'tool': parts.last,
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
