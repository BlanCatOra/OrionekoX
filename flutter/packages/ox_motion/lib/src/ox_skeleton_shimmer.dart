import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

/// 低饱和斜向扫光骨架微光容器。
///
/// 专为棉纸与深色玻璃加载占位设计，仅通过轻量 [ShaderMask] 绘制克制光带；
/// 当减弱动效开启或 `enabled == false` 时静止渲染，不消耗额外帧预算。
class OxSkeletonShimmer extends StatefulWidget {
  const OxSkeletonShimmer({
    super.key,
    required this.child,
    required this.baseColor,
    required this.highlightColor,
    this.period = const Duration(milliseconds: 1450),
    this.enabled = true,
  });

  final Widget child;
  final Color baseColor;
  final Color highlightColor;
  final Duration period;
  final bool enabled;

  @override
  State<OxSkeletonShimmer> createState() => _OxSkeletonShimmerState();
}

class _OxSkeletonShimmerState extends State<OxSkeletonShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: widget.period);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant OxSkeletonShimmer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.period != widget.period) {
      _ctrl.duration = widget.period;
    }
    if (oldWidget.enabled != widget.enabled ||
        oldWidget.period != widget.period) {
      _syncAnimation();
    }
  }

  void _syncAnimation() {
    final motion = OxMotionScope.of(context);
    final shouldRun = widget.enabled && motion.physicsEnabled;
    if (shouldRun) {
      final scaledPeriod = motion.scale(widget.period);
      _ctrl.duration =
          scaledPeriod > Duration.zero ? scaledPeriod : widget.period;
      if (!_ctrl.isAnimating) {
        _ctrl.repeat();
      }
    } else {
      if (_ctrl.isAnimating) {
        _ctrl.stop();
      }
      _ctrl.value = 0.0;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    if (!widget.enabled || !motion.physicsEnabled) {
      return widget.child;
    }
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        child: widget.child,
        builder: (context, child) {
          final slide = -1.2 + _ctrl.value * 2.4;
          return ShaderMask(
            blendMode: BlendMode.srcATop,
            shaderCallback: (bounds) {
              return LinearGradient(
                begin: Alignment(slide - 0.55, -0.35),
                end: Alignment(slide + 0.55, 0.35),
                colors: <Color>[
                  widget.baseColor.withValues(alpha: 0.0),
                  widget.highlightColor,
                  widget.baseColor.withValues(alpha: 0.0),
                ],
                stops: const <double>[0.18, 0.5, 0.82],
              ).createShader(bounds);
            },
            child: child,
          );
        },
      ),
    );
  }
}
