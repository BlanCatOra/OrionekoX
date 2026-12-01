import 'dart:convert';

import '../desktop/ox_desktop_window_control.dart';
import 'ox_tool_executor.dart';
import 'ox_tool_registry.dart';

abstract final class OxDesktopWindowTool {
  static const name = 'desktop_control';
  static const spec = OxToolSpec(
    name: name,
    source: OxToolSource.builtin,
    policy: OxToolPolicy.auto,
    description: '操作用户在本对话共享的单个桌面窗口。snapshot 返回控件和编号，点击或输入后重新读取。',
    inputSchema: {
      'type': 'object',
      'required': ['action'],
      'additionalProperties': false,
      'properties': {
        'action': {
          'type': 'string',
          'enum': ['snapshot', 'click', 'type'],
        },
        'snapshot': {'type': 'integer'},
        'element': {'type': 'integer'},
        'text': {'type': 'string', 'description': '控件完整的新文本'},
      },
    },
  );

  static void bind(OxToolExecutor executor, OxDesktopWindowControl desktop) {
    executor.registerCancellableLocalHandler(name, (
      args,
      owner,
      cancellation,
      checkCurrent,
      invocation,
    ) async {
      if (owner == null || invocation == null || invocation.workflow) {
        throw const OxToolExecutionError('请从共享窗口的对话操作。');
      }
      try {
        final result = await desktop.perform(owner, args, () {
          checkCurrent();
          if (cancellation?.cancelled == true) {
            throw const OxDesktopControlException('操作已取消。');
          }
        });
        return (text: jsonEncode(result), memorySources: null, image: null);
      } on OxDesktopControlException catch (e) {
        throw OxToolExecutionError(e.message);
      }
    });
  }
}
