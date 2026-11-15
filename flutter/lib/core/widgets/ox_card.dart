import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:ox_glass/ox_glass.dart';

class OxCard extends StatelessWidget {
  const OxCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding,
    this.highlighted = false,
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry? padding;
  final bool highlighted;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final motion = OxMotionScope.of(context);
    final effectivePadding = padding ?? EdgeInsets.all(t.spacing.cardPadding);
    final borderColor = highlighted ? c.accent : c.border;

    final Widget surface;
    if (t.glass.blurSigma > 0) {
      surface = OxGlassSurface(
        blurSigma: t.glass.blurSigma,
        saturation: t.glass.saturation,
        borderRadius: t.radius.cardBorderRadius,
        tintColor: highlighted ? c.accentSoft : c.glassTint,
        fallbackColor: c.glassFallback,
        borderColor: highlighted ? c.accent : c.glassBorder,
        borderWidth: t.glass.borderWidth,
        innerHighlightColor: c.glassHighlight,
        tier: OxGlassBlurTier.staticBlur,
        padding: effectivePadding,
        child: child,
      );
    } else {
      surface = AnimatedContainer(
        duration: motion.scale(Duration(milliseconds: t.motion.selectionMs)),
        width: double.infinity,
        padding: effectivePadding,
        decoration: BoxDecoration(
          color: highlighted ? c.accentSoft : c.surface,
          borderRadius: t.radius.cardBorderRadius,
          border: Border.all(color: borderColor),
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
