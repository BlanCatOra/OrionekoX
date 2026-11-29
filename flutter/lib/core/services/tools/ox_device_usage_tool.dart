import '../device_usage/ox_device_usage_sharing.dart';
import 'ox_tool_registry.dart';

abstract final class OxDeviceUsageTool {
  static const spec = OxToolSpec(
    name: oxDeviceUsageToolName,
    description: '经用户确认，读取其为当前 Agent 选定的 Android 应用今日前台时长。',
    source: OxToolSource.builtin,
    policy: OxToolPolicy.ask,
    inputSchema: {
      'type': 'object',
      'properties': {},
      'additionalProperties': false,
    },
  );

  static const traceSummary = '已读取所选应用的今日前台时长';
}
