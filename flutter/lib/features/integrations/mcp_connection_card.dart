import 'package:material_ui/material_ui.dart';

import 'authorization_card.dart';

enum OxMcpConnectionCardStatus {
  waiting('待连接', Icons.link_outlined),
  connecting('正在连接', Icons.sync_rounded),
  connected('已连接', Icons.check_circle_outline),
  cancelled('已取消', Icons.link_off_rounded),
  failed('连接失败', Icons.error_outline_rounded),
  expired('请求已失效', Icons.timer_off_outlined),
  revoked('授权已撤销', Icons.lock_outline_rounded),
  disabled('已停用', Icons.pause_circle_outline);

  const OxMcpConnectionCardStatus(this.label, this.icon);

  final String label;
  final IconData icon;
}

class OxMcpConnectionCard extends StatelessWidget {
  const OxMcpConnectionCard({
    super.key,
    required this.label,
    required this.status,
    this.detail = '',
    this.accountLabel = '',
    this.workspaceLabel = '',
    this.onConnect,
    this.onCancel,
    this.connectLabel = '连接',
    this.actions = const [],
  });

  final String label;
  final OxMcpConnectionCardStatus status;
  final String detail;
  final String accountLabel;
  final String workspaceLabel;
  final VoidCallback? onConnect;
  final VoidCallback? onCancel;
  final String connectLabel;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => OxAuthorizationCard(
    label: label,
    statusLabel: status.label,
    statusIcon: status.icon,
    detail: detail,
    accountLabel: accountLabel,
    workspaceLabel: workspaceLabel,
    actionLabel: connectLabel,
    onAction: onConnect,
    onCancel: onCancel,
    actions: actions,
  );
}
