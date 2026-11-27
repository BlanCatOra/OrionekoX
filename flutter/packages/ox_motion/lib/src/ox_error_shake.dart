import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

/// 克制阻尼表单错误轻晃与内联下滑提示容器。
///
/// 每次 [shakeEpoch] 递增时执行 3 个衰减周期的水平微震（峰值 7dp，380ms 自动归零），
/// 同时平滑展开底部错误提示，错误消除后自动收起；减弱动态模式下跳过震动仅展示提示。
class OxErrorShake extends StatefulWidget {
  const OxErrorShake({
    super.key,
    required this.child,
    this.shakeEpoch = 0,
    this.errorText,
    this.errorColor = const Color(0xFFB3261E),
    this.amplitude = 7.0,
    this.duration = const Duration(milliseconds: 380),
  });

  final Widget child;
  final int shakeEpoch;
  final String? errorText;
  final Color errorColor;
  final double amplitude;
  final Duration duration;

  @override
  State<OxErrorShake> createState() => _OxErrorShakeState();
}

class _OxErrorShakeState extends State<OxErrorShake>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: widget.duration);
  }

  @override
  void didUpdateWidget(OxErrorShake oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.shakeEpoch != oldWidget.shakeEpoch && widget.shakeEpoch > 0) {
      final motion = OxMotionScope.of(context);
      OxHaptics.trigger(OxHapticKind.danger, enabled: motion.hapticsEnabled);
      if (motion.physicsEnabled) {
        _ctrl.duration = motion.scale(widget.duration);
        _ctrl.forward(from: 0.0);
      }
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
    final hasError =
        widget.errorText != null && widget.errorText!.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        AnimatedBuilder(
          animation: _ctrl,
          builder: (context, child) {
            final t = _ctrl.value;
            final dx = t <= 0.0 || t >= 1.0
                ? 0.0
                : math.sin(t * 6.0 * math.pi) *
                      math.exp(-3.4 * t) *
                      widget.amplitude;
            return Transform.translate(offset: Offset(dx, 0), child: child);
          },
          child: widget.child,
        ),
        if (motion.expandDuration == Duration.zero)
          hasError
              ? Padding(
                  padding: const EdgeInsets.only(top: 6, left: 2),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      widget.errorText!,
                      style: TextStyle(
                        fontSize: 12.0,
                        fontWeight: FontWeight.w500,
                        height: 1.35,
                        color: widget.errorColor,
                      ),
                    ),
                  ),
                )
              : const SizedBox.shrink()
        else
          AnimatedSize(
            duration: motion.expandDuration,
            curve: OxMotionSpec.expandCollapseCurve,
            alignment: Alignment.topLeft,
            child: hasError
                ? Padding(
                    padding: const EdgeInsets.only(top: 6, left: 2),
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        widget.errorText!,
                        style: TextStyle(
                          fontSize: 12.0,
                          fontWeight: FontWeight.w500,
                          height: 1.35,
                          color: widget.errorColor,
                        ),
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
      ],
    );
  }
}
