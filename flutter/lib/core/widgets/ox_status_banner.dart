import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_button.dart';

/// 状态横幅语义级别。
enum OxStatusTone { info, success, warning, error }

/// 统一内联状态与透明度说明横幅（消费 Semantic Status Tokens）。
///
/// 用于数据边界说明、操作结果回执、配置生效提示与可恢复故障提示。
class OxStatusBanner extends StatelessWidget {
  const OxStatusBanner({
    super.key,
    required this.title,
    this.message,
    this.tone = OxStatusTone.info,
    this.actionLabel,
    this.onAction,
    this.secondaryActionLabel,
    this.onSecondaryAction,
  });

  final String title;
  final String? message;
  final OxStatusTone tone;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String? secondaryActionLabel;
  final VoidCallback? onSecondaryAction;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;

    final (Color accent, IconData icon) = switch (tone) {
      OxStatusTone.info => (c.statusInfo, Icons.info_outline),
      OxStatusTone.success => (c.statusSuccess, Icons.check_circle_outline),
      OxStatusTone.warning => (c.statusWarning, Icons.warning_amber_rounded),
      OxStatusTone.error => (c.statusError, Icons.error_outline),
    };

    return Semantics(
      container: true,
      liveRegion: tone == OxStatusTone.error || tone == OxStatusTone.warning,
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.all(sp.md),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: t.brightness == Brightness.dark ? 0.14 : 0.09),
          borderRadius: t.radius.controlBorderRadius,
          border: Border.all(
            color: accent.withValues(alpha: 0.36),
            width: t.components.borderThin,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 1.5),
                  child: Icon(icon, size: t.components.iconSm, color: accent),
                ),
                SizedBox(width: sp.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: t.typography.body.copyWith(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: c.contentPrimary,
                        ),
                      ),
                      if (message != null && message!.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          message!,
                          style: t.typography.bodyMuted.copyWith(
                            fontSize: 12.5,
                            height: 1.45,
                            color: c.contentSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            if (actionLabel != null && onAction != null) ...[
              SizedBox(height: sp.sm),
              Wrap(
                spacing: sp.sm,
                runSpacing: sp.xs,
                children: <Widget>[
                  OxButton(
                    label: actionLabel!,
                    tone: tone == OxStatusTone.error
                        ? OxButtonTone.danger
                        : OxButtonTone.tintedCapsule,
                    size: OxButtonSize.compact,
                    onPressed: onAction,
                  ),
                  if (secondaryActionLabel != null && onSecondaryAction != null)
                    OxButton(
                      label: secondaryActionLabel!,
                      tone: OxButtonTone.ghost,
                      size: OxButtonSize.compact,
                      onPressed: onSecondaryAction,
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
