import 'dart:convert';

import 'package:orionekox/core/services/settings/ox_system_assistant.dart';

import 'ox_tool_executor.dart';
import 'ox_tool_registry.dart';

enum OxPhoneSystemApproval {
  mediaVolume('媒体音量'),
  brightness('屏幕亮度'),
  flashlight('手电筒'),
  appLaunch('打开应用'),
  settings('打开系统设置'),
  navigation('系统导航'),
  lookup('查询状态和应用');

  const OxPhoneSystemApproval(this.label);

  final String label;

  static OxPhoneSystemApproval? forAction(Object? action) => switch (action) {
    'set_media_volume' => mediaVolume,
    'set_brightness' || 'set_auto_brightness' => brightness,
    'set_flashlight' => flashlight,
    'open_app' => appLaunch,
    'internet' || 'bluetooth' || 'display' || 'volume' || 'battery' => settings,
    'home' || 'back' || 'recents' || 'quick_settings' => navigation,
    'status' || 'find_app' => lookup,
    _ => null,
  };
}

abstract final class OxPhoneSystemTool {
  static const name = 'phone_system';
  static const operations = [
    'status',
    'internet',
    'bluetooth',
    'display',
    'volume',
    'battery',
    'find_app',
    'open_app',
    'set_media_volume',
    'set_brightness',
    'set_auto_brightness',
    'set_flashlight',
    'home',
    'back',
    'recents',
    'quick_settings',
  ];
  static const spec = OxToolSpec(
    name: name,
    description: '读取 Android 系统操作状态，按名称或包名打开应用，设置音量、亮度和手电筒，打开系统设置或进行系统导航。',
    source: OxToolSource.builtin,
    policy: OxToolPolicy.ask,
    permissions: ['Android 系统操作'],
    inputSchema: {
      'type': 'object',
      'properties': {
        'action': {'type': 'string', 'enum': operations},
        'value': {
          'type': 'integer',
          'minimum': 0,
          'maximum': 100,
          'description': 'set_media_volume 或 set_brightness 使用的百分比',
        },
        'enabled': {
          'type': 'boolean',
          'description': 'set_auto_brightness 或 set_flashlight 使用的启停状态',
        },
        'query': {
          'type': 'string',
          'maxLength': 60,
          'description': 'find_app 使用的搜索词，或 open_app 使用的准确应用名。open_app 只传 query 与 package_name 中的一项。',
        },
        'package_name': {
          'type': 'string',
          'maxLength': 255,
          'description': '已知包名时用于 open_app；按名称打开应用时使用 query。',
        },
      },
      'required': ['action'],
      'additionalProperties': false,
    },
  );

  static void bind(OxToolExecutor executor) {
    executor.registerCancellableLocalHandler(name, (
      args,
      owner,
      _,
      checkCurrent,
      invocation,
    ) async {
      if (owner == null || invocation?.workflow == true) {
        throw const OxToolExecutionError('请在前台聊天中发起系统操作。');
      }
      final action = args['action'];
      final value = args['value'];
      final enabled = args['enabled'];
      final query = args['query'];
      final package = args['package_name'];
      final validQuery =
          query is String && query.trim().isNotEmpty && query.length <= 60;
      final validPackage =
          package is String && package.isNotEmpty && package.length <= 255;
      final validTarget = switch (action) {
        'open_app' =>
          (query == null && validPackage) || (package == null && validQuery),
        'find_app' => package == null && validQuery,
        _ => query == null && package == null,
      };
      if (!operations.contains(action) ||
          (action == 'set_media_volume' || action == 'set_brightness'
              ? value is! int || value < 0 || value > 100
              : value != null) ||
          (action == 'set_auto_brightness' || action == 'set_flashlight'
              ? enabled is! bool
              : enabled != null) ||
          !validTarget) {
        throw const OxToolExecutionError('请检查系统操作参数。');
      }
      checkCurrent();
      final result = await OxSystemAssistant.phoneSystem(
        action as String,
        value: value as int?,
        enabled: enabled as bool?,
        query: query as String?,
        packageName: package as String?,
        assistantRequestId: invocation?.assistantRequestId,
      );
      checkCurrent();
      return (text: jsonEncode(result), memorySources: null, image: null);
    });
  }
}
