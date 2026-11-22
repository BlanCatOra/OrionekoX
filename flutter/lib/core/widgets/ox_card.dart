import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_chamfer.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:ox_glass/ox_glass.dart';

/// 统一卡片容器：完全由语义令牌驱动表面色、边线、内顶高光与阴影，按压使用物理弹簧回弹。
class OxCard extends StatefulWidget {
  const OxCard({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.padding,
    this.highlighted = false,
    this.chamfered,
    this.leftAccentColor,
    this.semanticLabel,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final EdgeInsetsGeometry? padding;
  final bool highlighted;
  final bool? chamfered;
  final Color? leftAccentColor;
  final String? semanticLabel;

  @override
  State<OxCard> createState() => _OxCardState();
}

class _OxCardState extends State<OxCard> with SingleTickerProviderStateMixin {
  late final AnimationController _scaleCtrl;

  @override
  void initState() {
    super.initState();
    _scaleCtrl = AnimationController.unbounded(vsync: this, value: 1.0);
  }

  @override
  void dispose() {
    _scaleCtrl.dispose();
    super.dispose();
  }

  void _pressDown(OxMotionConfig motion) {
    if (!motion.physicsEnabled) {
      _scaleCtrl.value = 1.0;
      return;
    }
    _scaleCtrl.animateTo(
      0.985,
      duration: motion.microDuration,
      curve: OxMotionSpec.microCurve,
    );
  }

  void _release(OxMotionConfig motion) {
    if (!motion.physicsEnabled) {
      _scaleCtrl.value = 1.0;
      return;
    }
    _scaleCtrl.animateWith(
      SpringSimulation(OxMotionSpec.settleSpring, _scaleCtrl.value, 1.0, 0.35),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final motion = OxMotionScope.of(context);
    final isLight = t.brightness == Brightness.light;
    final effectivePadding =
        widget.padding ?? EdgeInsets.all(t.spacing.cardPadding);
    final useChamfer =
        widget.chamfered ?? (widget.highlighted && t.id == 'terminal_mono');

    final Color cardBg = widget.highlighted
        ? (isLight ? c.surfaceTinted : c.surfaceElevated)
        : c.surface;
    final Color borderColor = widget.highlighted
        ? c.brandPrimary.withValues(alpha: isLight ? 0.48 : 0.62)
        : c.borderDefault;
    final resolvedLeftAccent =
        widget.leftAccentColor ?? (widget.highlighted ? c.brandPrimary : null);

    Widget surface;
    if (useChamfer) {
      surface = DecoratedBox(
        decoration: BoxDecoration(boxShadow: t.resolvedCardShadows),
        child: ClipPath(
          clipper: const OxChamferClipper(),
          child: CustomPaint(
            foregroundPainter: OxChamferBorderPainter(
              borderColor: widget.highlighted ? c.brandPrimary : c.glassBorder,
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
    } else if (!isLight && t.glass.blurSigma > 0 && !widget.highlighted) {
      surface = LayoutBuilder(
        builder: (context, constraints) {
          final glassBox = DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: t.radius.cardBorderRadius,
              boxShadow: t.resolvedCardShadows,
            ),
            child: ClipRRect(
              borderRadius: t.radius.cardBorderRadius,
              child: CustomPaint(
                foregroundPainter: _OxArchivalInnerRimPainter(
                  radius: t.radius.cardBorderRadius.topLeft.x,
                  topRimColor: c.glassHighlight,
                  leftAccentColor: resolvedLeftAccent,
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: <Color>[
                        const Color(0x12FFFFFF),
                        const Color(0x03FFFFFF),
                        const Color(0x00000000),
                      ],
                      stops: const <double>[0.0, 0.35, 1.0],
                    ),
                  ),
                  child: OxGlassSurface(
                    blurSigma: t.glass.blurSigma,
                    saturation: t.glass.saturation,
                    borderRadius: t.radius.cardBorderRadius,
                    tintColor: c.glassTint,
                    fallbackColor: cardBg,
                    borderColor: borderColor,
                    borderWidth: t.components.borderThin,
                    innerHighlightColor: c.glassHighlight,
                    tier: OxGlassBlurTier.none,
                    padding: effectivePadding,
                    child: widget.child,
                  ),
                ),
              ),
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
          topRimColor: c.rimHighlight,
          leftAccentColor: resolvedLeftAccent,
        ),
        child: AnimatedContainer(
          duration: motion.microDuration,
          curve: OxMotionSpec.microCurve,
          width: double.infinity,
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: t.radius.cardBorderRadius,
            border: Border.all(
              color: borderColor,
              width: t.components.borderThin,
            ),
            boxShadow: t.resolvedCardShadows,
          ),
          child: ClipRRect(
            borderRadius: t.radius.cardBorderRadius,
            child: Padding(
              padding: effectivePadding,
              child: widget.child,
            ),
          ),
        ),
      );
    }

    final hasInteraction = widget.onTap != null || widget.onLongPress != null;
    Widget interactive;
    if (!hasInteraction) {
      interactive = surface;
    } else {
      interactive = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => _pressDown(motion),
        onTapUp: (_) => _release(motion),
        onTapCancel: () => _release(motion),
        onLongPress: widget.onLongPress,
        onTap: widget.onTap == null
            ? null
            : () {
                OxHaptics.trigger(
                  OxHapticKind.tap,
                  enabled: motion.hapticsEnabled,
                );
                widget.onTap?.call();
              },
        child: AnimatedBuilder(
          animation: _scaleCtrl,
          builder: (context, child) {
            final s = motion.physicsEnabled
                ? _scaleCtrl.value.clamp(0.94, 1.04)
                : 1.0;
            if ((s - 1.0).abs() < 0.0005) return child!;
            return Transform.scale(scale: s, child: child);
          },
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

    if (leftAccentColor != null && size.height > radius * 2.1 + 8) {
      final accentPaint = Paint()
        ..color = leftAccentColor!.withValues(alpha: 0.78)
        ..style = PaintingStyle.fill;
      final insetY = radius > 14.0 ? radius : 14.0;
      final barRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          2.0,
          insetY,
          2.6,
          size.height - insetY * 2,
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
