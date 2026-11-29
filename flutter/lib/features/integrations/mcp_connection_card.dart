import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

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
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final buttons = [
      if (onConnect != null)
        OxButton(
          label: connectLabel,
          size: OxButtonSize.compact,
          onPressed: onConnect,
        ),
      if (onCancel != null)
        OxButton(
          label: '取消',
          size: OxButtonSize.compact,
          tone: OxButtonTone.ghost,
          onPressed: onCancel,
        ),
      ...actions,
    ];
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(status.icon, size: 18, color: t.colors.contentSecondary),
              SizedBox(width: t.spacing.sm),
              Expanded(child: Text(label, style: t.typography.cardTitle)),
            ],
          ),
          SizedBox(height: t.spacing.xs),
          Semantics(
            liveRegion: true,
            child: Text(status.label, style: t.typography.label),
          ),
          if (detail.isNotEmpty) Text(detail, style: t.typography.bodyMuted),
          if (accountLabel.isNotEmpty)
            Text('账号 · $accountLabel', style: t.typography.bodyMuted),
          if (workspaceLabel.isNotEmpty)
            Text('工作区 · $workspaceLabel', style: t.typography.bodyMuted),
          if (buttons.isNotEmpty) ...[
            SizedBox(height: t.spacing.sm),
            Wrap(
              spacing: t.spacing.xs,
              runSpacing: t.spacing.xs,
              children: buttons,
            ),
          ],
        ],
      ),
    );
  }
}
