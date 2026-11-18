import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_chamfer.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:ox_glass/ox_glass.dart';

class OxCard extends StatelessWidget {
  const OxCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding,
    this.highlighted = false,
    this.chamfered,
    this.leftAccentColor,
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? padding;
  final bool highlighted;
  final bool? chamfered;
  final Color? leftAccentColor;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final motion = OxMotionScope.of(context);
    final double defaultPad =
        t.spacing.cardPadding < 20.0 ? 20.0 : t.spacing.cardPadding;
    final effectivePadding = padding ?? EdgeInsets.all(defaultPad);
    final useChamfer =
        chamfered ?? (highlighted && t.id == 'terminal_mono');
    final borderColor = highlighted ? c.accent : c.border;
    final resolvedLeftAccent =
        leftAccentColor ?? (highlighted ? c.accent : null);

    Widget surface;
    if (useChamfer) {
      surface = DecoratedBox(
        decoration: BoxDecoration(boxShadow: t.resolvedCardShadows),
        child: ClipPath(
          clipper: const OxChamferClipper(),
          child: CustomPaint(
            foregroundPainter: OxChamferBorderPainter(
              borderColor: highlighted ? c.accent : c.glassBorder,
              leftAccentColor: resolvedLeftAccent,
            ),
            child: Container(
              width: double.infinity,
              padding: effectivePadding,
              color: highlighted ? c.accentSoft : c.surface,
              child: child,
            ),
          ),
        ),
      );
    } else if (t.glass.blurSigma > 0 && !highlighted) {
      surface = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: t.radius.cardBorderRadius,
          boxShadow: t.resolvedCardShadows,
        ),
        child: OxGlassSurface(
          blurSigma: t.glass.blurSigma,
          saturation: t.glass.saturation,
          borderRadius: t.radius.cardBorderRadius,
          tintColor: c.glassTint,
          fallbackColor: c.glassFallback,
          borderColor: c.glassBorder,
          borderWidth: t.glass.borderWidth,
          innerHighlightColor: c.glassHighlight,
          tier: OxGlassBlurTier.staticBlur,
          padding: effectivePadding,
          child: child,
        ),
      );
    } else {
      surface = AnimatedContainer(
        duration: motion.scale(Duration(milliseconds: t.motion.selectionMs)),
        width: double.infinity,
        padding: effectivePadding,
        decoration: BoxDecoration(
          color: highlighted ? c.accentSoft : c.surface,
          borderRadius: t.radius.cardBorderRadius,
          border: Border.all(
            color: borderColor,
            width: highlighted ? 1.4 : 1.0,
          ),
          boxShadow: t.resolvedCardShadows,
        ),
        child: child,
      );
    }

    final Widget interactive = onTap == null
        ? surface
        : Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: t.radius.cardBorderRadius,
              onTap: onTap,
              child: surface,
            ),
          );

    return Semantics(
      container: true,
      button: onTap != null,
      selected: highlighted,
      label: semanticLabel,
      child: interactive,
    );
  }
}
