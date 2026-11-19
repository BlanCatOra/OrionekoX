import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_chamfer.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:ox_glass/ox_glass.dart';

class OxCard extends StatefulWidget {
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
  State<OxCard> createState() => _OxCardState();
}

class _OxCardState extends State<OxCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final motion = OxMotionScope.of(context);
    final isPaper = t.id == 'paper_ink';
    final effectivePadding =
        widget.padding ?? EdgeInsets.all(t.spacing.cardPadding);
    final useChamfer =
        widget.chamfered ?? (widget.highlighted && t.id == 'terminal_mono');

    final Color cardBg = widget.highlighted
        ? (isPaper ? const Color(0xFFFAF2E6) : c.surfaceElevated)
        : c.surface;
    final Color borderColor = widget.highlighted
        ? c.accent.withValues(alpha: isPaper ? 0.42 : 0.52)
        : (isPaper ? const Color(0xFFE1D7C8) : c.border);
    final resolvedLeftAccent =
        widget.leftAccentColor ?? (widget.highlighted ? c.accent : null);

    Widget surface;
    if (useChamfer) {
      surface = DecoratedBox(
        decoration: BoxDecoration(boxShadow: t.resolvedCardShadows),
        child: ClipPath(
          clipper: const OxChamferClipper(),
          child: CustomPaint(
            foregroundPainter: OxChamferBorderPainter(
              borderColor: widget.highlighted ? c.accent : c.glassBorder,
              leftAccentColor: resolvedLeftAccent,
            ),
            child: Container(
              width: double.infinity,
              padding: effectivePadding,
              color: cardBg,
              child: widget.child,
            ),
          ),
        ),
      );
    } else if (t.glass.blurSigma > 0 && !widget.highlighted) {
      surface = LayoutBuilder(
        builder: (context, constraints) {
          final glassBox = DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: t.radius.cardBorderRadius,
              boxShadow: t.resolvedCardShadows,
            ),
            child: OxGlassSurface(
              blurSigma: t.glass.blurSigma,
              saturation: t.glass.saturation,
              borderRadius: t.radius.cardBorderRadius,
              tintColor: c.glassTint,
              fallbackColor: cardBg,
              borderColor: borderColor,
              borderWidth: 1.0,
              innerHighlightColor: c.glassHighlight,
              tier: OxGlassBlurTier.none,
              padding: effectivePadding,
              child: widget.child,
            ),
          );
          if (!constraints.hasBoundedWidth) return glassBox;
          return SizedBox(width: double.infinity, child: glassBox);
        },
      );
    } else {
      surface = AnimatedContainer(
        duration: motion.scale(Duration(milliseconds: t.motion.selectionMs)),
        width: double.infinity,
        padding: effectivePadding,
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: t.radius.cardBorderRadius,
          border: Border.all(
            color: borderColor,
            width: 1.0,
          ),
          boxShadow: t.resolvedCardShadows,
        ),
        child: widget.child,
      );
    }

    Widget interactive;
    if (widget.onTap == null) {
      interactive = surface;
    } else {
      final scaleDuration = _pressed
          ? motion.scale(const Duration(milliseconds: 90))
          : motion.scale(const Duration(milliseconds: 200));
      interactive = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: () {
          OxHaptics.trigger(
            OxHapticKind.tap,
            enabled: motion.hapticsEnabled,
          );
          widget.onTap?.call();
        },
        child: AnimatedScale(
          scale: (_pressed && scaleDuration > Duration.zero) ? 0.985 : 1.0,
          duration: scaleDuration,
          curve: _pressed ? Curves.easeOutCubic : Curves.easeOutBack,
          child: surface,
        ),
      );
    }

    return Semantics(
      container: true,
      button: widget.onTap != null,
      selected: widget.highlighted,
      label: widget.semanticLabel,
      child: interactive,
    );
  }
}
