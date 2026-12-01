import 'dart:convert';

import '../desktop/ox_chromium_session.dart';
import '../desktop/ox_desktop_browser.dart';
import 'ox_tool_executor.dart';
import 'ox_tool_registry.dart';

abstract final class OxBrowserTool {
  static const name = 'browser_control';
  static const spec = OxToolSpec(
    name: name,
    description: '操作当前对话的 Ox 浏览器。先 snapshot 读取页面，再按返回的控件编号点击或输入。',
    source: OxToolSource.builtin,
    policy: OxToolPolicy.auto,
    inputSchema: {
      'type': 'object',
      'properties': {
        'action': {
          'type': 'string',
          'enum': ['snapshot', 'navigate', 'click', 'type', 'scroll', 'back'],
        },
        'url': {
          'type': 'string',
          'description': 'navigate 的完整 HTTP 或 HTTPS 地址',
        },
        'snapshot': {'type': 'integer', 'description': 'snapshot 返回的页面编号'},
        'element': {'type': 'integer', 'description': '当前快照中的控件编号'},
        'text': {'type': 'string', 'description': 'type 输入的正文'},
        'dy': {'type': 'number', 'description': 'scroll 的垂直像素距离，向下为正'},
      },
      'required': ['action'],
      'additionalProperties': false,
    },
  );

  static void bind(OxToolExecutor executor, OxDesktopBrowser browser) {
    executor.registerCancellableLocalHandler(name, (
      arguments,
      owner,
      cancellation,
      checkCurrent,
      invocation,
    ) async {
      if (owner == null || invocation == null || invocation.workflow) {
        throw const OxToolExecutionError('请从已接入浏览器的对话操作。');
      }
      try {
        final response = await browser.agentAction(owner, arguments, () {
          checkCurrent();
          return cancellation?.cancelled != true;
        });
        return (text: jsonEncode(response), memorySources: null, image: null);
      } on OxBrowserException catch (error) {
        throw OxToolExecutionError(error.message);
      }
    });
  }
}
