import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class OxAuthorizationCard extends StatelessWidget {
  const OxAuthorizationCard({
    super.key,
    required this.label,
    required this.statusLabel,
    required this.statusIcon,
    this.detail = '',
    this.accountLabel = '',
    this.workspaceLabel = '',
    this.actionLabel = '授权',
    this.onAction,
    this.onCancel,
    this.actions = const [],
  });

  final String label;
  final String statusLabel;
  final IconData statusIcon;
  final String detail;
  final String accountLabel;
  final String workspaceLabel;
  final String actionLabel;
  final VoidCallback? onAction;
  final VoidCallback? onCancel;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final buttons = [
      if (onAction != null)
        OxButton(
          label: actionLabel,
          size: OxButtonSize.compact,
          tone: OxButtonTone.tintedCapsule,
          onPressed: onAction,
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
      padding: EdgeInsets.all(sp.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            statusIcon,
            size: t.components.iconMd,
            color: t.colors.contentSecondary,
          ),
          SizedBox(width: sp.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: t.typography.cardTitle),
                SizedBox(height: sp.xs),
                Semantics(
                  liveRegion: true,
                  child: OxInlineTextMorph(
                    text: statusLabel,
                    style: t.typography.label,
                  ),
                ),
                if (detail.isNotEmpty ||
                    accountLabel.isNotEmpty ||
                    workspaceLabel.isNotEmpty) ...[
                  SizedBox(height: sp.xs),
                  if (detail.isNotEmpty)
                    Text(detail, style: t.typography.bodyMuted),
                  if (accountLabel.isNotEmpty)
                    Text('账号 · $accountLabel', style: t.typography.bodyMuted),
                  if (workspaceLabel.isNotEmpty)
                    Text(
                      '工作区 · $workspaceLabel',
                      style: t.typography.bodyMuted,
                    ),
                ],
                if (buttons.isNotEmpty) ...[
                  SizedBox(height: sp.sm),
                  Wrap(spacing: sp.xs, runSpacing: sp.xs, children: buttons),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
