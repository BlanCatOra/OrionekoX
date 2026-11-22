import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

/// 弹簧动态徽章：显隐时弹性弹出/收起，文案或计数变化时触发轻盈阻尼脉冲。
///
/// 遵循 [OxMotionScope]：减弱动效或关闭动效时直接切换且不调度物理模拟。
class OxSpringBadge extends StatefulWidget {
  const OxSpringBadge({
    super.key,
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
    this.visible = true,
    this.borderColor,
    this.dotColor,
    this.textStyle,
    this.padding = const EdgeInsets.symmetric(horizontal: 8.5, vertical: 3.5),
    this.borderRadius = 999.0,
    this.semanticLabel,
  });

  final String label;
  final Color backgroundColor;
  final Color foregroundColor;
  final bool visible;
  final Color? borderColor;
  final Color? dotColor;
  final TextStyle? textStyle;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final String? semanticLabel;

  @override
  State<OxSpringBadge> createState() => _OxSpringBadgeState();
}

class _OxSpringBadgeState extends State<OxSpringBadge>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController.unbounded(vsync: this, value: 1.0);
  }

  @override
  void didUpdateWidget(OxSpringBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.label == oldWidget.label || !widget.visible) return;
    final motion = OxMotionScope.of(context);
    if (!motion.physicsEnabled) {
      _pulseCtrl.value = 1.0;
      return;
    }
    _pulseCtrl.value = 1.15;
    _pulseCtrl.animateWith(
      SpringSimulation(OxMotionSpec.snappySpring, 1.15, 1.0, -0.8),
    );
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    final duration = motion.scale(const Duration(milliseconds: 220));

    final pill = AnimatedBuilder(
      animation: _pulseCtrl,
      builder: (context, child) {
        final scale = _pulseCtrl.value.clamp(0.85, 1.24);
        return Transform.scale(scale: scale, child: child);
      },
      child: Container(
        padding: widget.padding,
        decoration: BoxDecoration(
          color: widget.backgroundColor,
          borderRadius: BorderRadius.circular(widget.borderRadius),
          border: widget.borderColor != null
              ? Border.all(color: widget.borderColor!, width: 0.85)
              : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (widget.dotColor != null) ...<Widget>[
              Container(
                width: 6.0,
                height: 6.0,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.dotColor,
                ),
              ),
              const SizedBox(width: 5.5),
            ],
            Text(
              widget.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: (widget.textStyle ??
                      const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        height: 1.15,
                      ))
                  .copyWith(
                color: widget.foregroundColor,
                fontFeatures: const <FontFeature>[
                  FontFeature.tabularFigures(),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    final content = AnimatedSwitcher(
      duration: duration,
      switchInCurve: Curves.easeOutBack,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, anim) {
        if (duration == Duration.zero) return child;
        return FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.78, end: 1.0).animate(anim),
            child: child,
          ),
        );
      },
      child: widget.visible
          ? KeyedSubtree(key: const ValueKey<bool>(true), child: pill)
          : const SizedBox.shrink(key: ValueKey<bool>(false)),
    );

    if (widget.semanticLabel == null) return content;
    return Semantics(label: widget.semanticLabel, child: content);
  }
}
