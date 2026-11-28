import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import 'ox_motion_spec.dart';

/// 物理弹簧线性进度条（支持可选分段刻度）。
///
/// 进度变更时使用临界阻尼弹簧平滑推进，杜绝生硬线性跳变；
/// 轨道与已完成段共享 [ClipRRect] 与 [StackFit.expand]，像素级齐平零溢出；
/// 减弱动态模式下直接到位。
class OxSpringProgressBar extends StatefulWidget {
  const OxSpringProgressBar({
    super.key,
    required this.value,
    required this.trackColor,
    required this.fillColor,
    this.height = 6.0,
    this.borderRadius = 999.0,
    this.segments = 1,
    this.segmentDividerColor,
    this.minVisibleFraction = 0.0,
    this.animated = true,
  });

  /// 归一化进度值（0.0..1.0）。
  final double value;
  final Color trackColor;
  final Color fillColor;
  final double height;
  final double borderRadius;

  /// 大于 1 时叠加等距分段刻度线（例如 C-60 磁带 6 段 10 MIN 刻度）。
  final int segments;
  final Color? segmentDividerColor;

  /// 非零进度时的最小可见宽度占比（用于 1/60 等极小比例保持可辨）。
  final double minVisibleFraction;

  final bool animated;

  @override
  State<OxSpringProgressBar> createState() => _OxSpringProgressBarState();
}

class _OxSpringProgressBarState extends State<OxSpringProgressBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  bool get _animate =>
      widget.animated &&
      TickerMode.valuesOf(context).enabled &&
      OxMotionScope.of(context).physicsEnabled;

  double _targetOf(double raw) {
    final c = raw.clamp(0.0, 1.0);
    if (c <= 0.0) return 0.0;
    return c < widget.minVisibleFraction ? widget.minVisibleFraction : c;
  }

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController.unbounded(
      vsync: this,
      value: _targetOf(widget.value),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_animate) {
      _ctrl.value = _targetOf(widget.value);
    }
  }

  @override
  void didUpdateWidget(covariant OxSpringProgressBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = _targetOf(widget.value);
    if (oldWidget.value == widget.value &&
        oldWidget.minVisibleFraction == widget.minVisibleFraction &&
        oldWidget.animated == widget.animated) {
      return;
    }
    if (!_animate || (target - _ctrl.value).abs() < 0.001) {
      _ctrl.value = target;
      return;
    }
    final motion = OxMotionScope.of(context);
    _ctrl.animateWith(
      SpringSimulation(
        motion.scaleSpring(OxMotionSpec.gentleSpring),
        _ctrl.value,
        target,
        _ctrl.velocity,
      ),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (context, _) {
            final v = _ctrl.value.clamp(0.0, 1.0);
            return Stack(
              fit: StackFit.expand,
              children: <Widget>[
                ColoredBox(color: widget.trackColor),
                if (v > 0.0)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: v,
                      heightFactor: 1.0,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: widget.fillColor,
                          borderRadius: BorderRadius.circular(
                            widget.borderRadius,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (widget.segments > 1)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      for (var i = 0; i < widget.segments; i++)
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(
                              border: i == widget.segments - 1
                                  ? null
                                  : Border(
                                      right: BorderSide(
                                        color:
                                            widget.segmentDividerColor ??
                                            const Color(0x99FFFFFF),
                                        width: 1.0,
                                      ),
                                    ),
                            ),
                          ),
                        ),
                    ],
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
