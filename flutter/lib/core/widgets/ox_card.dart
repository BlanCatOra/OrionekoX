import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_chamfer.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:ox_glass/ox_glass.dart';

/// 统一卡片容器：完全由语义令牌驱动表面色、边线与阴影，按压使用物理弹簧回弹。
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
    final resolvedLeftAccent = widget.leftAccentColor;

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
            child: OxGlassSurface(
              borderRadius: t.radius.cardBorderRadius,
              fallbackColor: cardBg,
              borderColor: borderColor,
              borderWidth: t.components.borderThin,
              innerHighlightColor: Colors.transparent,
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
        duration: motion.microDuration,
        curve: OxMotionSpec.microCurve,
        width: double.infinity,
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: t.radius.cardBorderRadius,
          border: t.components.borderThin == 0
              ? null
              : Border.all(color: borderColor, width: t.components.borderThin),
          boxShadow: t.resolvedCardShadows,
        ),
        child: ClipRRect(
          borderRadius: t.radius.cardBorderRadius,
          child: Padding(padding: effectivePadding, child: widget.child),
        ),
      );
    }

    if (!useChamfer) {
      surface = CustomPaint(
        foregroundPainter: resolvedLeftAccent == null
            ? null
            : _CardAccentPainter(t.radius.lg, resolvedLeftAccent),
        child: surface,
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

class _CardAccentPainter extends CustomPainter {
  const _CardAccentPainter(this.radius, this.color);

  final double radius;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final inset = radius > 14.0 ? radius : 14.0;
    if (size.width <= radius * 2 ||
        size.height <= radius * 2.1 + 8 ||
        size.height <= inset * 2) {
      return;
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(2, inset, 2.6, size.height - inset * 2),
        const Radius.circular(1.5),
      ),
      Paint()..color = color.withValues(alpha: 0.78),
    );
  }

  @override
  bool shouldRepaint(_CardAccentPainter oldDelegate) =>
      oldDelegate.radius != radius || oldDelegate.color != color;
}
