import '../agent_accounts/ox_agent_account_models.dart';
import 'ox_tool_registry.dart';

enum OxCredentialPurpose {
  readHome('read_home', '读取关注流'),
  draft('draft', '准备发帖草稿');

  const OxCredentialPurpose(this.wire, this.label);

  final String wire;
  final String label;

  static OxCredentialPurpose? fromWire(Object? value) =>
      values.where((purpose) => purpose.wire == value).firstOrNull;

  bool allows(OxAgentAccount account) =>
      !account.paused &&
      account.credentialAvailable &&
      switch (this) {
        readHome => account.allowRead,
        draft => account.allowDrafts,
      };
}

typedef OxRequestCredential = Future<String> Function(
  OxCredentialPurpose purpose,
  void Function() checkCurrent,
);

abstract final class OxCredentialRequestTool {
  static const name = 'request_credential';
  static const service = 'mastodon';
  static const serviceLabel = 'Mastodon';

  static const spec = OxToolSpec(
    name: name,
    description:
        '在此 Agent 的聊天中请用户为 Mastodon 选择账号或授权凭据。'
        '按任务选择读取关注流 read_home 或准备发帖草稿 draft。'
        '授权完成后，用返回的 account_id 调用 agent_accounts。令牌由 Ox 的凭据库管理。',
    source: OxToolSource.builtin,
    policy: OxToolPolicy.auto,
    inputSchema: {
      'type': 'object',
      'properties': {
        'service': {
          'type': 'string',
          'enum': [service],
        },
        'purpose': {
          'type': 'string',
          'enum': ['read_home', 'draft'],
        },
      },
      'required': ['service', 'purpose'],
      'additionalProperties': false,
    },
  );

  static OxCredentialPurpose parse(Map<String, dynamic> arguments) {
    if (arguments.length == 2 && arguments['service'] == service) {
      final purpose = OxCredentialPurpose.fromWire(arguments['purpose']);
      if (purpose != null) return purpose;
    }
    throw const FormatException('请选择 Mastodon 及当前需要的账号权限。');
  }
}
