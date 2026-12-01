import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'ox_tool_executor.dart';
import 'ox_tool_registry.dart';

abstract final class OxPhoneFilesTool {
  static const name = 'phone_files';
  static const _channel = MethodChannel('orionekox/phone_files');

  static const spec = OxToolSpec(
    name: name,
    description:
        '列出当前安卓设备共享存储的目录，或读取其中的 UTF-8 文件。'
        '使用相对路径，例如 Download/notes.md。返回包含截断标记。',
    source: OxToolSource.builtin,
    permissions: ['共享文件'],
    inputSchema: {
      'type': 'object',
      'properties': {
        'action': {
          'type': 'string',
          'enum': ['list', 'read'],
        },
        'path': {
          'type': 'string',
          'description': '相对于手机共享存储的路径。list 可留空以列出根目录。',
          'maxLength': 1024,
        },
      },
      'required': ['action'],
    },
  );

  static void bind(OxToolExecutor executor) {
    executor.registerCancellableLocalHandler(spec.name, (
      args,
      owner,
      _,
      checkCurrent,
      invocation,
    ) async {
      if (owner == null ||
          owner.sessionId.isEmpty ||
          invocation?.workflow == true) {
        throw const OxToolExecutionError('请在 Agent 聊天中使用手机共享文件。');
      }
      if (!Platform.isAndroid) {
        throw const OxToolExecutionError('此会话未连接安卓共享存储。');
      }
      final action = args['action'];
      final path = args['path'] ?? '';
      if ((action != 'list' && action != 'read') ||
          path is! String ||
          (action == 'read' && path.isEmpty)) {
        throw const OxToolExecutionError('请选择目录或提供要读取的文件路径。');
      }
      checkCurrent();
      try {
        final result = await _channel.invokeMapMethod<String, Object?>(
          action as String,
          {'path': path},
        );
        checkCurrent();
        if (result == null) throw const OxToolExecutionError('未能读取共享文件。');
        return (text: jsonEncode(result), memorySources: null, image: null);
      } on PlatformException catch (error) {
        throw OxToolExecutionError(error.message ?? '未能读取共享文件。');
      } on MissingPluginException {
        throw const OxToolExecutionError('本机共享存储服务不可用。');
      }
    });
  }
}
