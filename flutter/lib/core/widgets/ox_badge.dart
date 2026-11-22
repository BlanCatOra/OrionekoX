import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_chamfer.dart';

enum OxBadgeTone {
  neutral,
  accent,
  success,
  warning,
  danger,
}

class OxBadge extends StatelessWidget {
  const OxBadge({
    super.key,
    required this.label,
    this.tone = OxBadgeTone.neutral,
    this.solid = false,
  });

  final String label;
  final OxBadgeTone tone;

  /// 为 true 时使用高对比实心填充 + 反色文字，用于高亮底卡片上的焦点状态徽标。
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;

    final isDark = t.brightness == Brightness.dark;
    final Color bg;
    final Color fg;
    final Color border;

    switch (tone) {
      case OxBadgeTone.neutral:
        bg = isDark ? c.surfaceElevated : c.surfaceMuted;
        fg = c.contentPrimary.withValues(alpha: isDark ? 0.88 : 0.82);
        border = c.borderStrong;
      case OxBadgeTone.accent:
        if (solid) {
          bg = c.brandPrimary;
          fg = c.accentOn;
          border = c.brandPrimary;
        } else {
          bg = c.brandPrimary.withValues(alpha: isDark ? 0.22 : 0.13);
          fg = c.accentInk;
          border = c.accentInk;
        }
      case OxBadgeTone.success:
        bg = c.statusSuccess.withValues(alpha: isDark ? 0.22 : 0.14);
        fg = isDark
            ? Color.lerp(c.statusSuccess, const Color(0xFFFFFFFF), 0.20)!
            : Color.lerp(c.statusSuccess, const Color(0xFF000000), 0.32)!;
        border = fg;
      case OxBadgeTone.warning:
        bg = c.statusWarning.withValues(alpha: isDark ? 0.22 : 0.15);
        fg = isDark
            ? Color.lerp(c.statusWarning, const Color(0xFFFFFFFF), 0.18)!
            : Color.lerp(c.statusWarning, const Color(0xFF000000), 0.34)!;
        border = fg;
      case OxBadgeTone.danger:
        bg = c.statusError.withValues(alpha: isDark ? 0.22 : 0.14);
        fg = isDark
            ? Color.lerp(c.statusError, const Color(0xFFFFFFFF), 0.16)!
            : Color.lerp(c.statusError, const Color(0xFF000000), 0.24)!;
        border = fg;
    }

    if (t.id == 'terminal_mono') {
      return Semantics(
        label: label,
        child: ExcludeSemantics(
          child: ClipPath(
            clipper: const OxChamferClipper(primaryCut: 5, secondaryCut: 5),
            child: CustomPaint(
              foregroundPainter: OxChamferBorderPainter(
                borderColor: border,
                borderWidth: 1.0,
                primaryCut: 5,
                secondaryCut: 5,
              ),
              child: Container(
                color: bg,
                padding: EdgeInsets.symmetric(horizontal: sp.sm, vertical: 3),
                child: Text(
                  label,
                  style: t.typography.topBarSubtitle.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
        ),
      );
    }

    final badgeRadius = (t.radius.sm * 0.78).clamp(3.0, 12.0);
    final baseLabelSize = t.typography.label.fontSize ?? 12.0;
    final badgeFontSize = baseLabelSize.clamp(10.5, 18.0);

    return Semantics(
      label: label,
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(badgeRadius),
            border: Border.all(
              color: tone == OxBadgeTone.neutral
                  ? border.withValues(alpha: isDark ? 0.44 : 0.36)
                  : border.withValues(alpha: isDark ? 0.40 : 0.36),
              width: 0.9,
            ),
          ),
          child: Text(
            label,
            style: t.typography.label.copyWith(
              fontSize: badgeFontSize,
              color: fg,
              fontWeight: FontWeight.w600,
              height: 1.2,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }
}
