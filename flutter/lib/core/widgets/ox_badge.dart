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

    final Color bg;
    final Color fg;
    final Color border;

    switch (tone) {
      case OxBadgeTone.neutral:
        bg = c.surfaceSubtle;
        fg = c.inkSecondary;
        border = c.border;
      case OxBadgeTone.accent:
        bg = c.accentSoft;
        fg = c.accent;
        border = c.accent;
      case OxBadgeTone.success:
        bg = c.surfaceSubtle;
        fg = c.success;
        border = c.success;
      case OxBadgeTone.warning:
        bg = c.surfaceSubtle;
        fg = c.warning;
        border = c.warning;
      case OxBadgeTone.danger:
        bg = c.surfaceSubtle;
        fg = c.danger;
        border = c.danger;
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
          padding: EdgeInsets.symmetric(horizontal: sp.sm + 2, vertical: 4),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: border.withValues(alpha: 0.45)),
          ),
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
    );
  }
}
