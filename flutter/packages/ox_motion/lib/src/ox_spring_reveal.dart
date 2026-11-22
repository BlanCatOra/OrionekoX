import 'dart:async';

import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

/// 单次物理弹簧入场容器（[OxSpringReveal]）。
///
/// 挂载后以过阻尼弹簧完成透明渐显 + 微位移上浮 + 轻量缩放落位：
/// - 支持可选 [delay] 用于列表阶梯编排，并在 `dispose` 时自动取消计时器；
/// - 遵循 [OxMotionScope]：减弱动效下零计时器直接落位，杜绝测试残留定时器异常。
class OxSpringReveal extends StatefulWidget {
  const OxSpringReveal({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.offsetY = 10.0,
    this.initialScale = 0.985,
  });

  final Widget child;
  final Duration delay;
  final double offsetY;
  final double initialScale;

  @override
  State<OxSpringReveal> createState() => _OxSpringRevealState();
}

class _OxSpringRevealState extends State<OxSpringReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  Timer? _delayTimer;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController.unbounded(vsync: this, value: 0.0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final motion = OxMotionScope.of(context);
    if (!motion.physicsEnabled) {
      _ctrl.value = 1.0;
      return;
    }
    final scaledDelay = motion.scale(widget.delay);
    if (scaledDelay <= Duration.zero) {
      _runSpring();
    } else {
      _delayTimer = Timer(scaledDelay, () {
        if (!mounted) return;
        _runSpring();
      });
    }
  }

  void _runSpring() {
    _ctrl.animateWith(
      SpringSimulation(
        OxMotionSpec.settleSpring,
        0.0,
        1.0,
        0.0,
      ),
    );
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    if (!motion.physicsEnabled) {
      return widget.child;
    }
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        final t = _ctrl.value;
        // 透明度比位移稍早落定，避免文本在尾段减速时呈半透明虚影。
        final opacity = (t * 1.45).clamp(0.0, 1.0);
        final dy = (1.0 - t) * widget.offsetY;
        final scale = widget.initialScale + (1.0 - widget.initialScale) * t;
        return Opacity(
          opacity: opacity,
          child: Transform.translate(
            offset: Offset(0, dy),
            child: Transform.scale(
              scale: scale.clamp(0.92, 1.04),
              child: child,
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}
