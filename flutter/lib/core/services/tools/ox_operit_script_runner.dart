import 'dart:convert';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:orionekox/core/services/tools/ox_operit_linux_trial.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/core/services/tools/ox_operit_tool_package.dart';

class OxOperitScriptRunner {
  const OxOperitScriptRunner(this.store);

  final OxOperitPackageStore store;
  static const _channel = MethodChannel('orionekox/operit_script');
  static final _exportName = RegExp(r'^[A-Za-z_][A-Za-z0-9_]{0,63}$');
  static final _subpackageId = RegExp(r'^[A-Za-z0-9_-]+$');
  static final _jsonContainers = RegExp(r'[\[{]');

  static bool canRun(OxInstalledOperitPackage installed, OxOperitTool tool) {
    if (tool.advice) return false;
    final parts = tool.name.split(':');
    final filename = installed.filename.toLowerCase();
    if (!_exportName.hasMatch(parts.last)) return false;
    if (filename.endsWith('.js') ||
        (filename.endsWith('.ts') && !filename.endsWith('.d.ts'))) {
      return parts.length == 1;
    }
    return filename.endsWith('.toolpkg') &&
        parts.length == 2 &&
        _subpackageId.hasMatch(parts.first);
  }

  Future<String> run(
    OxInstalledOperitPackage installed,
    OxOperitTool tool,
    Map<String, dynamic> arguments, {
    OxOperitLinuxTrial? linuxRun,
    bool manualLinuxTrial = false,
    void Function()? checkCurrent,
  }) async {
    if (defaultTargetPlatform == TargetPlatform.linux && linuxRun == null) {
      throw const FormatException('请从手动试运行或已授权的聊天调用执行 Linux 工具');
    }
    var current = store.currentInstallation(installed);
    if (current.needsIndexUpdate) {
      current =
          await store.refreshIndex(current.key, current.sourceDigest) ??
          current;
      if (current.needsIndexUpdate) {
        throw const FormatException('工具包清单尚未读完，请重新打开');
      }
    }
    final registered = current.package.tools
        .where((item) => item.name == tool.name && !item.advice)
        .firstOrNull;
    if (registered == null || !canRun(installed, registered)) {
      throw const FormatException('工具清单没有可执行的同名工具');
    }
    validateArguments(registered, arguments);
    final parts = registered.name.split(':');
    final fields = current.package.environmentFor(registered.name);
    final environment = await store.environmentForRun(
      current,
      fields,
      use: linuxRun == null
          ? OxOperitEnvironmentUse.package
          : manualLinuxTrial
          ? OxOperitEnvironmentUse.linuxTrial
          : OxOperitEnvironmentUse.linuxChat,
    );
    if (linuxRun == null &&
        utf8.encode(jsonEncode(environment)).length > 96 * 1024) {
      throw const FormatException('此工具的配置超过 96 KB');
    }
    void validate() {
      if (linuxRun?.cancelled == true) {
        throw const FormatException('Operit 工具运行已取消');
      }
      checkCurrent?.call();
      if (store.currentInstallation(current).environmentRevision !=
          current.environmentRevision) {
        throw const FormatException('配置已更改，请重新运行工具');
      }
    }

    final bytes = await store.readExecutable(current, checkCurrent: validate);
    final subpackage = parts.length == 1
        ? null
        : await OxOperitToolPackageReader().readSubpackageScript(
            bytes,
            parts.first,
          );
    if (linuxRun != null) {
      validate();
      Map<String, dynamic>? writes;
      final raw = await linuxRun.run(
        source: subpackage?.source ?? utf8.decode(bytes),
        tool: parts.last,
        arguments: arguments,
        environment: environment,
        checkCurrent: validate,
        onEnvironmentWrites: manualLinuxTrial || fields.isEmpty
            ? null
            : (changes) => writes = changes,
        entry: subpackage?.entry,
        readModule: subpackage == null
            ? null
            : (name, remaining) => OxOperitToolPackageReader()
                  .readLinuxTrialModule(bytes, name, remaining),
      );
      validate();
      // Keep bulky or deeply nested results compact when displaying them in Flutter.
      final output =
          !raw.startsWith('"') &&
              (raw.length > 4096 ||
                  _jsonContainers.allMatches(raw).take(33).length == 33)
          ? raw
          : _display(jsonDecode(raw));
      if (writes case final changes?) {
        await _saveEnvironmentWrites(current, changes, {
          for (final key in environment.keys) key: fields[key]!,
        }, validate);
      }
      return output;
    }
    try {
      validate();
      final reply = await _channel.invokeMethod<Object?>('run', {
        'source': subpackage?.source ?? utf8.decode(bytes),
        if (subpackage != null) ...{
          'archive': bytes,
          'entry': subpackage.entry,
        },
        if (fields.isNotEmpty) 'environment': jsonEncode(environment),
        'tool': parts.last,
        'arguments': jsonEncode(arguments),
      });
      validate();
      final raw = reply is Map ? reply['output'] : reply;
      if (raw is! String) throw const FormatException('工具没有返回结果');
      final value = jsonDecode(raw);
      if (reply case {'writes': final String writes}) {
        await _saveEnvironmentWrites(
          current,
          jsonDecode(writes),
          fields,
          validate,
        );
      }
      return _display(value);
    } on PlatformException catch (error) {
      throw FormatException(error.message ?? 'Operit 工具执行失败');
    } on MissingPluginException {
      throw const FormatException('当前设备没有 Operit 执行环境');
    }
  }

  Future<void> _saveEnvironmentWrites(
    OxInstalledOperitPackage installed,
    Object? writes,
    Map<String, OxOperitEnvironmentField> allowed,
    void Function() validate,
  ) async {
    if (writes is! Map<String, dynamic> ||
        writes.entries.any(
          (entry) => !allowed.containsKey(entry.key) || entry.value is! String,
        )) {
      throw const FormatException('工具请求写入未声明的配置');
    }
    await store.saveEnvironment(installed, {
      for (final e in writes.entries) allowed[e.key]!.slot: e.value as String,
    }, checkBeforeSave: validate);
  }

  static String _display(Object? value) => value is String
      ? value
      : const JsonEncoder.withIndent('  ').convert(value);

  static void validateArguments(
    OxOperitTool tool,
    Map<String, dynamic> arguments,
  ) {
    final required = tool.inputSchema['required'];
    if (required is List) {
      final missing = required.whereType<String>().where(
        (name) => arguments[name] == null,
      );
      if (missing.isNotEmpty) {
        throw FormatException('缺少参数：${missing.join('、')}');
      }
    }
    final properties = tool.inputSchema['properties'];
    if (properties is! Map) return;
    for (final entry in arguments.entries) {
      final property = properties[entry.key];
      if (property is! Map) continue;
      final value = entry.value;
      final expected = switch (property['type']) {
        'string' when value is! String => '字符串',
        'boolean' when value is! bool => '布尔值',
        'object' when value is! Map<String, dynamic> => 'JSON 对象',
        'array' when value is! List => '数组',
        'number' when value is! num || !value.isFinite => '数字',
        'integer' when value is! num || !value.isFinite || value % 1 != 0 =>
          '整数',
        _ => null,
      };
      if (expected != null) {
        throw FormatException('参数「${entry.key}」需要$expected');
      }
    }
  }
}
