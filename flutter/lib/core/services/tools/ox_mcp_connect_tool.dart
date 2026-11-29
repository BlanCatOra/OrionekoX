import 'ox_mcp_connector_presets.dart';
import 'ox_tool_registry.dart';

enum OxMcpConnectAction { list, connect }

typedef OxMcpConnectRequest = ({
  OxMcpConnectAction action,
  OxMcpConnectorPreset? preset,
  String? connectionId,
});

typedef OxRequestMcpConnection = Future<String> Function(
  OxMcpConnectRequest request,
  void Function() checkCurrent,
);

abstract final class OxMcpConnectTool {
  static const name = 'connect_mcp';
  static const _idPattern = r'^[A-Za-z0-9_.-]{1,128}$';
  static final _id = RegExp(_idPattern);

  static const spec = OxToolSpec(
    name: name,
    description:
        '在当前 Agent 的聊天中提出 MCP 连接请求，等待用户处理。'
        '使用 action=list 查看连接预设与当前 Agent 已获授权的连接 ID。'
        '使用 action=connect 打开通用连接表单，或指定 preset_id 或 connection_id。'
        '连接成功后返回本轮可使用的工具名，实际调用仍需用户确认。',
    source: OxToolSource.builtin,
    policy: OxToolPolicy.auto,
    inputSchema: {
      'type': 'object',
      'properties': {
        'action': {
          'type': 'string',
          'enum': ['list', 'connect'],
        },
        'preset_id': {
          'type': 'string',
          'enum': ['github', 'gmail', 'slack'],
        },
        'connection_id': {'type': 'string', 'pattern': _idPattern},
      },
      'required': ['action'],
      'additionalProperties': false,
    },
  );

  static bool validConnectionId(String value) => _id.hasMatch(value);

  static OxMcpConnectRequest parse(Map<String, dynamic> arguments) {
    if (arguments['action'] == 'list' && arguments.length == 1) {
      return (
        action: OxMcpConnectAction.list,
        preset: null,
        connectionId: null,
      );
    }
    if (arguments['action'] == 'connect' && arguments.length == 1) {
      return (
        action: OxMcpConnectAction.connect,
        preset: null,
        connectionId: null,
      );
    }
    if (arguments['action'] == 'connect' && arguments.length == 2) {
      final preset = OxMcpConnectorPreset.values
          .asNameMap()[arguments['preset_id']];
      final id = arguments['connection_id'];
      if (preset != null) {
        return (
          action: OxMcpConnectAction.connect,
          preset: preset,
          connectionId: null,
        );
      }
      if (id is String && validConnectionId(id)) {
        return (
          action: OxMcpConnectAction.connect,
          preset: null,
          connectionId: id,
        );
      }
    }
    throw const FormatException('请选择 MCP 预设或此 Agent 已获授权的连接。');
  }
}
