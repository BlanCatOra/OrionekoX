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
  });

  final String label;
  final OxBadgeTone tone;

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
        fg = c.contentSecondary;
        border = c.borderDefault;
      case OxBadgeTone.accent:
        bg = c.brandPrimary.withValues(alpha: isDark ? 0.20 : 0.11);
        fg = c.accentInk;
        border = c.accentInk;
      case OxBadgeTone.success:
        bg = c.statusSuccess.withValues(alpha: isDark ? 0.18 : 0.11);
        fg = c.statusSuccess;
        border = c.statusSuccess;
      case OxBadgeTone.warning:
        bg = c.statusWarning.withValues(alpha: isDark ? 0.18 : 0.12);
        fg = c.statusWarning;
        border = c.statusWarning;
      case OxBadgeTone.danger:
        bg = c.statusError.withValues(alpha: isDark ? 0.18 : 0.11);
        fg = c.statusError;
        border = c.statusError;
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

    return Semantics(
      label: label,
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(7),
            border: Border.all(
              color: tone == OxBadgeTone.neutral
                  ? border.withValues(alpha: isDark ? 0.55 : 0.72)
                  : border.withValues(alpha: isDark ? 0.34 : 0.24),
              width: 0.85,
            ),
          ),
          child: Text(
            label,
            style: t.typography.label.copyWith(
              fontSize: 12.0,
              color: fg,
              fontWeight: FontWeight.w600,
              height: 1.2,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }
}
