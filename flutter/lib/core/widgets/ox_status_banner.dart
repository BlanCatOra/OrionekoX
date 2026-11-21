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

    final isDark = t.brightness == Brightness.dark;
    final (Color accent, IconData icon) = switch (tone) {
      OxStatusTone.info => (
          isDark ? c.statusInfo : c.contentSecondary,
          Icons.info_outline,
        ),
      OxStatusTone.success => (c.statusSuccess, Icons.check_circle_outline),
      OxStatusTone.warning => (c.statusWarning, Icons.warning_amber_rounded),
      OxStatusTone.error => (c.statusError, Icons.error_outline),
    };

    final Color bgColor = (tone == OxStatusTone.info && !isDark)
        ? c.surface
        : accent.withValues(alpha: isDark ? 0.14 : 0.09);
    final Color borderColor = (tone == OxStatusTone.info && !isDark)
        ? c.borderDefault
        : accent.withValues(alpha: 0.34);

    final lines = message == null
        ? const <String>[]
        : message!
            .split('\n')
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();

    return Semantics(
      container: true,
      liveRegion: tone == OxStatusTone.error || tone == OxStatusTone.warning,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: t.radius.cardBorderRadius,
          border: Border.all(
            color: borderColor,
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
                  child: Icon(icon, size: 17, color: accent),
                ),
                SizedBox(width: sp.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: t.typography.body.copyWith(
                          fontSize: 14.0,
                          fontWeight: FontWeight.w600,
                          height: 1.35,
                          color: c.contentPrimary,
                        ),
                      ),
                      if (lines.length == 1) ...[
                        const SizedBox(height: 5),
                        Text(
                          lines.first,
                          style: t.typography.bodyMuted.copyWith(
                            fontSize: 13.0,
                            height: 1.6,
                            color: c.contentSecondary,
                          ),
                        ),
                      ] else if (lines.length > 1) ...[
                        const SizedBox(height: 6),
                        for (var i = 0; i < lines.length; i++) ...[
                          if (i > 0 && lines[i].startsWith('清理范围：'))
                            Padding(
                              padding: const EdgeInsets.only(top: 2, bottom: 7),
                              child: SizedBox(
                                height: 1.0,
                                width: double.infinity,
                                child: ColoredBox(color: c.borderDefault),
                              ),
                            ),
                          Padding(
                            padding: EdgeInsets.only(
                              bottom: i == lines.length - 1 ? 0 : 6,
                            ),
                            child: _buildStructuredLine(
                              lines[i],
                              t.typography.bodyMuted.copyWith(
                                fontSize: 12.5,
                                height: 1.55,
                                color: c.contentSecondary,
                              ),
                              c.contentPrimary,
                            ),
                          ),
                        ],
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

  Widget _buildStructuredLine(
    String line,
    TextStyle bodyStyle,
    Color labelColor,
  ) {
    final colonIndex = line.indexOf('：');
    if (colonIndex > 0 && colonIndex <= 8) {
      final prefix = line.substring(0, colonIndex);
      final rest = line.substring(colonIndex + 1).trim();
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 74,
            child: Text(
              prefix,
              style: bodyStyle.copyWith(
                fontSize: 12.0,
                color: labelColor,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              rest,
              style: bodyStyle.copyWith(fontSize: 12.0, height: 1.5),
            ),
          ),
        ],
      );
    }
    return Text(line, style: bodyStyle);
  }
}
