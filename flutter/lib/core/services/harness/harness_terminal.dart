import 'dart:convert';

import 'harness_continuations.dart';
import 'harness_digest.dart';
import 'harness_types.dart';

class OxHarnessTerminalConflict extends OxHarnessException {
  OxHarnessTerminalConflict(this.existingOwner)
    : super('这个电脑会话已绑定本机对话，请打开原对话。');
  final String existingOwner;
}

/// 从已鉴权 Host 读到的原生会话设置。receipt 只用于与后续 Host 回执比较。
class OxHarnessTerminalSettings {
  OxHarnessTerminalSettings._(
    this.info,
    this.transport,
    this.interactivePermissions,
    this.receipt,
  );

  final OxHarnessSessionInfo info;
  final String transport, receipt;
  final bool interactivePermissions;

  String? get wireReceipt => info.nativeAdopted ? null : receipt;

  factory OxHarnessTerminalSettings.fromNative(
    OxHarnessConnectionConfig config, OxHarnessSessionInfo info,
  ) {
    if (!info.nativeAdopted || info.terminalSync != false || info.harness != config.harness ||
        info.cwd.isEmpty || info.nativeSession.isEmpty || info.nativeSession.length > 256) {
      throw OxHarnessException('主机未确认原 CLI 会话的归属。');
    }
    if (info.harness == 'opencode' &&
        (info.transport != 'acp' || info.interactivePermissions != true)) {
      throw OxHarnessException('主机未确认 OpenCode 原生会话的 ACP 工具审批，请更新并检查 Ox Host。');
    }
    if (info.harness == 'claude' &&
        (info.transport != 'print-session' || info.interactivePermissions != false)) {
      throw OxHarnessException('主机未确认 Claude Code 原生会话的续接方式，请检查 Ox Host。');
    }
    if (info.harness == 'pi' &&
        (info.transport != 'pi-rpc' || info.interactivePermissions != false)) {
      throw OxHarnessException('主机未确认 Pi 原生会话的续接方式，请检查 Ox Host。');
    }
    final stamp = OxHarnessDigest.sha256Hex(jsonEncode([
      info.sessionId, info.harness, info.cwd, info.nativeSession,
    ]));
    if (info.harness == 'claude' || info.harness == 'pi') {
      return OxHarnessTerminalSettings._(info, info.transport, false, stamp);
    }
    return OxHarnessTerminalSettings._(info, info.harness == 'codex' ? 'app-server' : 'acp', true, stamp);
  }

  factory OxHarnessTerminalSettings.fromSession(
    OxHarnessConnectionConfig config,
    OxHarnessSessionInfo info,
  ) {
    if (info.terminalSync == null) {
      throw OxHarnessException(
        '主机无法确认此会话的创建来源。请用支持接入的新版 Host 和终端以 --sync 新建会话。',
      );
    }
    if (!info.terminalSync!) {
      throw OxHarnessException('此会话没有在终端新建时开启 --sync。');
    }
    final data = info.terminalSettings;
    if (data == null ||
        data['ready'] != true ||
        info.nativeSession.isEmpty ||
        !RegExp(r'^[A-Za-z0-9_.:@/-]{1,256}$').hasMatch(info.nativeSession)) {
      throw OxHarnessException('电脑尚未确认可续聊的原生会话。请在终端完成一轮后重试。');
    }
    final transport = data['transport'],
        approval = data['interactive_permissions'],
        stamp = data['receipt'];
    if (data['system_empty'] != true ||
        data['default_cwd'] is! bool ||
        transport is! String ||
        transport.isEmpty ||
        approval is! bool ||
        stamp is! String ||
        stamp.length != 64 ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(stamp)) {
      throw OxHarnessException('主机未确认电脑会话的原始设置。');
    }
    final cwd = config.cwd.trim();
    final matchesCwd =
        (data['default_cwd'] == true && (config.usesDesktop || cwd.isEmpty)) ||
        (cwd.isNotEmpty && cwd == info.cwd);
    if (info.harness != config.harness ||
        info.cwd.isEmpty ||
        !matchesCwd ||
        config.model.trim() != info.model ||
        config.agent.trim() != info.agent) {
      throw OxHarnessException('电脑会话与所选 Agent 的后端、工作目录、模型或 CLI Agent 不匹配。');
    }
    return OxHarnessTerminalSettings._(info, transport, approval, stamp);
  }
}

/// 用户选择 Agent 后读到的第一页终端记录，仅在该连接及该 Agent 下有效。
class OxHarnessTerminalPreview {
  OxHarnessTerminalPreview(
    this.settings,
    this.page,
    this.agentId,
    OxHarnessConnectionConfig config,
  ) : _binding = config.memoryBinding,
      suggestedOwner = ownerFor(config, settings.info.sessionId);

  final OxHarnessTerminalSettings settings;
  final OxHarnessContinuationPage page;
  final String agentId, suggestedOwner, _binding;
  String get bridge => settings.info.sessionId;
  String get nativeSession => settings.info.nativeSession;
  String get harness => settings.info.harness;
  String get cwd => settings.info.cwd;
  String get model => settings.info.model;
  String get agent => settings.info.agent;
  String get transport => settings.transport;
  bool get interactivePermissions => settings.interactivePermissions;
  bool belongsTo(String id, OxHarnessConnectionConfig config) =>
      id == agentId && _binding == config.memoryBinding;

  static bool isTerminalOwner(String owner) => owner.startsWith('s_terminal_');

  static String ownerFor(OxHarnessConnectionConfig config, String bridge) {
    if (bridge.length != 20 ||
        !RegExp(r'^oxs_[a-f0-9]{16}$').hasMatch(bridge)) {
      throw OxHarnessException('请输入终端显示的 oxs_ 会话 ID。');
    }
    if (config.usesManagedHost) {
      final key = OxHarnessDigest.sha256Hex(jsonEncode([config.bindingEndpoint, bridge]));
      return 's_terminal_$key';
    }
    final uri = Uri.tryParse(config.normalizedEndpoint);
    if (!config.isConfigured ||
        uri == null ||
        !uri.hasAuthority ||
        uri.host.isEmpty ||
        !const {'http', 'https'}.contains(uri.scheme) ||
        uri.authority.contains('@') ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.port < 1 ||
        uri.port > 65535 ||
        config.authHeaders().values.every((value) => value.trim().isEmpty)) {
      throw OxHarnessException('请先选择已保存并配置鉴权的远端 Host。');
    }
    return 's_terminal_${OxHarnessDigest.sha256Hex(jsonEncode(['${uri.origin}${uri.path}', bridge]))}';
  }
}
