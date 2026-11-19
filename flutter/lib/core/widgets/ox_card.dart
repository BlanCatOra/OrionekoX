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
        ? c.accent.withValues(alpha: isPaper ? 0.44 : 0.56)
        : (isPaper ? const Color(0x1C342B22) : c.border);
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
    } else if (!isPaper && t.glass.blurSigma > 0 && !widget.highlighted) {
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
      surface = CustomPaint(
        foregroundPainter: _OxArchivalInnerRimPainter(
          radius: t.radius.cardBorderRadius.topLeft.x,
          topRimColor: isPaper
              ? const Color(0xC8FFFFFF)
              : c.glassHighlight.withValues(alpha: 0.42),
          leftAccentColor: resolvedLeftAccent,
        ),
        child: AnimatedContainer(
          duration: motion.scale(Duration(milliseconds: t.motion.selectionMs)),
          width: double.infinity,
          padding: effectivePadding,
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: t.radius.cardBorderRadius,
            border: Border.all(
              color: borderColor,
              width: 0.85,
            ),
            boxShadow: t.resolvedCardShadows,
          ),
          child: widget.child,
        ),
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

class _OxArchivalInnerRimPainter extends CustomPainter {
  const _OxArchivalInnerRimPainter({
    required this.radius,
    required this.topRimColor,
    required this.leftAccentColor,
  });

  final double radius;
  final Color topRimColor;
  final Color? leftAccentColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= radius * 2 || size.height <= 4) return;
    final left = radius * 0.65;
    final right = size.width - left;
    final fullSpanPaint = Paint()
      ..color = topRimColor.withValues(alpha: topRimColor.a * 0.38)
      ..strokeWidth = 0.8
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(left, 1.1), Offset(right, 1.1), fullSpanPaint);
    final inset = (size.width * 0.18).clamp(left, size.width * 0.42);
    if (size.width - inset > inset) {
      final centerPaint = Paint()
        ..color = topRimColor.withValues(alpha: topRimColor.a * 0.82)
        ..strokeWidth = 0.85
        ..style = PaintingStyle.stroke;
      canvas.drawLine(
        Offset(inset, 1.1),
        Offset(size.width - inset, 1.1),
        centerPaint,
      );
    }

    if (leftAccentColor != null && size.height > radius) {
      final accentPaint = Paint()
        ..color = leftAccentColor!.withValues(alpha: 0.78)
        ..style = PaintingStyle.fill;
      final barRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          1.2,
          radius * 0.48,
          2.4,
          size.height - radius * 0.96,
        ),
        const Radius.circular(1.5),
      );
      canvas.drawRRect(barRect, accentPaint);
    }
  }

  @override
  bool shouldRepaint(_OxArchivalInnerRimPainter oldDelegate) =>
      oldDelegate.radius != radius ||
      oldDelegate.topRimColor != topRimColor ||
      oldDelegate.leftAccentColor != leftAccentColor;
}
