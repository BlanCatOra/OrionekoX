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

    final highContrast = MediaQuery.highContrastOf(context);
    final Color bgColor = highContrast
        ? c.surfaceElevated
        : tone == OxStatusTone.info && !isDark
        ? c.surface
        : Color.alphaBlend(
            accent.withValues(alpha: isDark ? .09 : .055),
            c.surfaceElevated,
          );
    final Color borderColor = highContrast
        ? c.borderStrong
        : tone == OxStatusTone.info && !isDark
        ? c.borderDefault
        : Color.alphaBlend(accent.withValues(alpha: .20), c.borderDefault);
    final lines = (message ?? '')
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList(growable: false);
    final bodySize = t.typography.body.fontSize ?? 15.0;
    final titleStyle = t.typography.body.copyWith(
      fontSize: (bodySize * .94).clamp(12.5, 22.0),
      height: 1.35,
      fontWeight: FontWeight.w600,
      color: c.contentPrimary,
    );
    final proseStyle = t.typography.bodyMuted.copyWith(
      fontSize: (bodySize * .87).clamp(11.5, 20.0),
      height: 1.5,
      color: highContrast ? c.contentPrimary : c.contentSecondary,
    );
    final labelStyle = proseStyle.copyWith(
      fontSize: (bodySize * .80).clamp(11.0, 19.0),
      fontWeight: FontWeight.w500,
      height: 1.3,
    );
    final scaler = MediaQuery.textScalerOf(context);
    final iconSize = scaler.scale(titleStyle.fontSize!).clamp(17.0, 22.0);
    final firstLine = scaler.scale(titleStyle.fontSize!) * titleStyle.height!;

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
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Flexible(child: Text(title, style: titleStyle)),
                SizedBox(width: sp.sm),
                Padding(
                  padding: EdgeInsets.only(
                    top: (firstLine - iconSize).clamp(0.0, firstLine) / 2,
                  ),
                  child: ExcludeSemantics(
                    child: Icon(
                      icon,
                      size: iconSize,
                      color: highContrast ? c.contentPrimary : accent,
                    ),
                  ),
                ),
              ],
            ),
            if (lines.length == 1) ...[
              SizedBox(height: sp.xs),
              Text(lines.single, style: proseStyle),
            ] else if (lines.length > 1) ...[
              SizedBox(height: sp.sm),
              _StatusDetails(
                lines: lines,
                labelStyle: labelStyle,
                valueStyle: proseStyle.copyWith(color: c.contentPrimary),
                proseStyle: proseStyle,
              ),
            ],
            if (actionLabel != null && onAction != null) ...[
              SizedBox(height: sp.sm),
              OxActionBar.panel(
                children: [
                  OxButton(
                    wrapLabel: true,
                    label: actionLabel!,
                    tone: highContrast || tone == OxStatusTone.error
                        ? OxButtonTone.secondary
                        : OxButtonTone.tintedCapsule,
                    size: OxButtonSize.compact,
                    onPressed: onAction,
                  ),
                  if (secondaryActionLabel != null && onSecondaryAction != null)
                    OxButton(
                      wrapLabel: true,
                      label: secondaryActionLabel!,
                      tone: OxButtonTone.secondary,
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

class _StatusDetails extends StatelessWidget {
  const _StatusDetails({
    required this.lines,
    required this.labelStyle,
    required this.valueStyle,
    required this.proseStyle,
  });

  final List<String> lines;
  final TextStyle labelStyle;
  final TextStyle valueStyle;
  final TextStyle proseStyle;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final rows = lines
        .map((line) {
          final colon = line.indexOf('：');
          return colon > 0 && colon <= 8
              ? (line.substring(0, colon), line.substring(colon + 1).trim())
              : (null, line);
        })
        .toList(growable: false);
    double labelWidth = 0;
    for (final (label, _) in rows) {
      if (label == null) continue;
      final painter = TextPainter(
        text: TextSpan(text: label, style: labelStyle),
        textDirection: direction,
        textScaler: scaler,
        locale: Localizations.maybeLocaleOf(context),
        maxLines: 1,
      )..layout();
      if (painter.width > labelWidth) labelWidth = painter.width.ceilToDouble();
      painter.dispose();
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        // 为字段值保留一段连续的阅读宽度，列宽不足时按字段名、值的顺序换行。
        final stackValues =
            constraints.maxWidth <
            labelWidth + sp.md + 12 * scaler.scale(valueStyle.fontSize!);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (index, field) in rows.indexed) ...[
              if (index > 0)
                Padding(
                  padding: EdgeInsets.symmetric(vertical: sp.xs + sp.xxs),
                  child: Divider(
                    height: t.components.borderThin,
                    thickness: t.components.borderThin,
                    color: MediaQuery.highContrastOf(context)
                        ? t.colors.borderStrong
                        : t.colors.borderSubtle,
                  ),
                ),
              if (field.$1 == null)
                Text(field.$2, style: proseStyle)
              else if (stackValues) ...[
                Text(field.$1!, style: labelStyle),
                SizedBox(height: sp.xxs),
                Text(field.$2, style: valueStyle),
              ] else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: labelWidth,
                      child: Text(field.$1!, style: labelStyle),
                    ),
                    SizedBox(width: sp.md),
                    Expanded(child: Text(field.$2, style: valueStyle)),
                  ],
                ),
            ],
          ],
        );
      },
    );
  }
}
