import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import 'ox_motion_spec.dart';

/// 连续高度折叠容器，支持中途反向并遵循 [OxMotionScope]。
class OxCollapsible extends StatefulWidget {
  const OxCollapsible({
    super.key,
    required this.expanded,
    this.animateExpansion = true,
    this.pauseTransition = false,
    this.transitionBuilder,
    required this.child,
  });

  final bool expanded;

  /// 接替已占用的空间时可直接展开，收起仍使用折叠动效。
  final bool animateExpansion;

  /// 暂停在已绘制的高度，恢复后由 [expanded] 决定过渡方向。
  final bool pauseTransition;

  /// 自定义子节点的视觉过渡，进度与外层高度同步。
  final Widget Function(
    BuildContext context,
    Animation<double> progress,
    Widget child,
  )? transitionBuilder;

  final Widget child;

  @override
  State<OxCollapsible> createState() => _OxCollapsibleState();
}

class _OxCollapsibleState extends State<OxCollapsible>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final CurvedAnimation _sizeCurve;
  late final CurvedAnimation _opacityCurve;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: OxMotionSpec.expandCollapseDuration,
      reverseDuration: OxMotionSpec.expandCollapseDuration,
      value: widget.expanded ? 1.0 : 0.0,
    )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed && mounted) {
          setState(() {});
        }
      });
    _sizeCurve = CurvedAnimation(
      parent: _ctrl,
      curve: OxMotionSpec.expandCollapseCurve,
      reverseCurve: OxMotionSpec.exitCurve,
    );
    _opacityCurve = CurvedAnimation(
      parent: _ctrl,
      curve: const Interval(0.10, 0.85, curve: OxMotionSpec.standardCurve),
      reverseCurve: OxMotionSpec.exitCurve,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!widget.pauseTransition &&
        OxMotionScope.of(context).expandDuration == Duration.zero) {
      _ctrl.value = widget.expanded ? 1.0 : 0.0;
    }
  }

  @override
  void didUpdateWidget(OxCollapsible oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pauseTransition) {
      _ctrl.stop();
      return;
    }
    if (widget.expanded == oldWidget.expanded && !oldWidget.pauseTransition) {
      return;
    }
    final motion = OxMotionScope.of(context);
    final dur = motion.expandDuration;
    if (dur == Duration.zero || (widget.expanded && !widget.animateExpansion)) {
      _ctrl.value = widget.expanded ? 1.0 : 0.0;
    } else if (widget.expanded) {
      _ctrl.duration = dur;
      _ctrl.forward();
    } else {
      _ctrl.reverseDuration = dur;
      _ctrl.reverse();
    }
  }

  @override
  void dispose() {
    _sizeCurve.dispose();
    _opacityCurve.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.expanded && _ctrl.isDismissed) {
      return const SizedBox.shrink();
    }
    return ClipRect(
      child: SizeTransition(
        alignment: Alignment.topCenter,
        sizeFactor: _sizeCurve,
        child:
            widget.transitionBuilder?.call(context, _sizeCurve, widget.child) ??
            FadeTransition(opacity: _opacityCurve, child: widget.child),
      ),
    );
  }
}

/// 分页标签切换平滑容器：顶部对齐防止高度跳动，减弱动效使用短淡切或直切。
class OxAnimatedTabBody extends StatelessWidget {
  const OxAnimatedTabBody({
    super.key,
    required this.tabKey,
    required this.child,
  });

  final Object tabKey;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    final duration = motion.expandDuration;
    final keyedChild = KeyedSubtree(
      key: ValueKey<Object>(tabKey),
      child: child,
    );
    if (duration == Duration.zero) {
      return keyedChild;
    }
    return AnimatedSwitcher(
      duration: duration,
      reverseDuration: motion.microDuration,
      switchInCurve: OxMotionSpec.expandCollapseCurve,
      switchOutCurve: OxMotionSpec.exitCurve,
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          alignment: Alignment.topCenter,
          children: <Widget>[
            ...previousChildren,
            ?currentChild,
          ],
        );
      },
      transitionBuilder: (childWidget, animation) {
        final slide = Tween<Offset>(
          begin: const Offset(0, 0.02),
          end: Offset.zero,
        ).animate(animation);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(position: slide, child: childWidget),
        );
      },
      child: keyedChild,
    );
  }
}

/// 轻量化三点矩阵脉冲加载指示器（800ms linear 循环；减弱动态下保留加载反馈）。
class OxDotMatrixPulse extends StatefulWidget {
  const OxDotMatrixPulse({
    super.key,
    this.color,
    this.dotSize = 4.5,
  });

  final Color? color;
  final double dotSize;

  @override
  State<OxDotMatrixPulse> createState() => _OxDotMatrixPulseState();
}

class _OxDotMatrixPulseState extends State<OxDotMatrixPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: OxMotionSpec.loadingCycleDuration,
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    final baseColor = widget.color ?? Theme.of(context).colorScheme.primary;
    final cycle = motion.loadingCycleDuration;

    if (cycle == Duration.zero) {
      if (_ctrl.isAnimating) _ctrl.stop();
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: List<Widget>.generate(3, (i) {
          return Container(
            width: widget.dotSize,
            height: widget.dotSize,
            margin: EdgeInsets.only(right: i < 2 ? 3.0 : 0),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: baseColor.withValues(alpha: i == 1 ? 0.9 : 0.45),
            ),
          );
        }),
      );
    }

    if (_ctrl.duration != cycle) {
      _ctrl.duration = cycle;
    }
    if (!_ctrl.isAnimating) _ctrl.repeat();

    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List<Widget>.generate(3, (i) {
            final phase = (_ctrl.value - i * 0.18) % 1.0;
            final wave = 0.5 + 0.5 * math.sin(phase * math.pi * 2);
            final scale = motion.reduceMotion ? 1.0 : (0.72 + 0.36 * wave);
            final alpha = 0.35 + 0.65 * wave;
            return Container(
              margin: EdgeInsets.only(right: i < 2 ? 3.0 : 0),
              child: Transform.scale(
                scale: scale,
                child: Container(
                  width: widget.dotSize,
                  height: widget.dotSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: baseColor.withValues(alpha: alpha),
                  ),
                ),
              ),
            );
          }),
        );
      },
    );
  }
}

/// 路由切换/列表入场轻量位移淡入容器（遵循 220ms easeOut，减弱动效直切）。
class OxFadeSlideIn extends StatefulWidget {
  const OxFadeSlideIn({
    super.key,
    required this.child,
    this.delayMs = 0,
    this.delay,
    this.duration = OxMotionSpec.expandCollapseDuration,
    this.offsetY = 6.0,
  });

  final Widget child;
  final int delayMs;
  final Duration? delay;
  final Duration duration;
  final double offsetY;

  @override
  State<OxFadeSlideIn> createState() => _OxFadeSlideInState();
}

class _OxFadeSlideInState extends State<OxFadeSlideIn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final CurvedAnimation _curve;
  Timer? _delayTimer;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: widget.duration);
    _curve = CurvedAnimation(
      parent: _ctrl,
      curve: OxMotionSpec.expandCollapseCurve,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final motion = OxMotionScope.of(context);
    final scaledDuration = motion.scale(widget.duration);
    if (scaledDuration == Duration.zero) {
      _delayTimer?.cancel();
      _delayTimer = null;
      _ctrl.value = 1.0;
      _started = true;
      return;
    }
    _ctrl.duration = scaledDuration;
    if (_started) return;
    _started = true;

    final rawDelay = widget.delay ?? Duration(milliseconds: widget.delayMs);
    final scaledDelay = motion.scale(rawDelay);
    if (scaledDelay <= Duration.zero) {
      _ctrl.forward();
      return;
    }
    _delayTimer = Timer(scaledDelay, () {
      if (mounted) _ctrl.forward();
    });
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _delayTimer = null;
    _curve.dispose();
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    if (motion.isReduced) {
      return widget.child;
    }

    return AnimatedBuilder(
      animation: _curve,
      builder: (context, child) {
        final t = _curve.value;
        // 透明度先于位移落定，避免尾段出现淡灰拖影。
        final opacity = (t * 1.45).clamp(0.0, 1.0);
        return Opacity(
          opacity: opacity,
          child: Transform.translate(
            offset: Offset(0, widget.offsetY * (1.0 - t)),
            child: child,
          ),
        );
      },
      child: widget.child,
    );
  }
}

/// 保存确认弹簧脉冲反馈组件（物理弹簧回弹；减弱动效直接跳过缩放）。
class OxSavePulse extends StatefulWidget {
  const OxSavePulse({
    super.key,
    required this.active,
    required this.child,
  });

  final bool active;
  final Widget child;

  @override
  State<OxSavePulse> createState() => _OxSavePulseState();
}

class _OxSavePulseState extends State<OxSavePulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController.unbounded(
      vsync: this,
      value: widget.active ? 1.03 : 1.0,
    );
  }

  @override
  void didUpdateWidget(OxSavePulse oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active == oldWidget.active) return;
    final motion = OxMotionScope.of(context);
    final target = widget.active ? 1.03 : 1.0;
    if (!motion.physicsEnabled) {
      _ctrl.value = 1.0;
      return;
    }
    _ctrl.animateWith(
      SpringSimulation(
        OxMotionSpec.snappySpring,
        _ctrl.value,
        target,
        widget.active ? 0.6 : -0.4,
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
    final motion = OxMotionScope.of(context);
    if (!motion.physicsEnabled) return widget.child;
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) => Transform.scale(
        scale: _ctrl.value.clamp(0.92, 1.12),
        child: child,
      ),
      child: widget.child,
    );
  }
}

/// 物理弹簧按压微反馈组件（按下 150ms 收敛，松手以物理弹簧回弹；减弱动效降级或跳过）。
class OxSpringPress extends StatefulWidget {
  const OxSpringPress({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.pressedScale = 0.96,
    this.haptic = OxHapticKind.tap,
    this.triggerHaptic = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double pressedScale;
  final OxHapticKind haptic;
  final bool triggerHaptic;

  @override
  State<OxSpringPress> createState() => _OxSpringPressState();
}

class _OxSpringPressState extends State<OxSpringPress>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController.unbounded(vsync: this, value: 1.0);
  }

  void _pressDown() {
    final motion = OxMotionScope.of(context);
    if (!motion.physicsEnabled) {
      _ctrl.value = 1.0;
      return;
    }
    _ctrl.animateTo(
      widget.pressedScale,
      duration: motion.microDuration,
      curve: OxMotionSpec.microCurve,
    );
  }

  void _release() {
    final motion = OxMotionScope.of(context);
    if (!motion.physicsEnabled) {
      _ctrl.value = 1.0;
      return;
    }
    _ctrl.animateWith(
      SpringSimulation(OxMotionSpec.snappySpring, _ctrl.value, 1.0, 0.8),
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final interactive = widget.onTap != null || widget.onLongPress != null;
    final motion = OxMotionScope.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTapDown: interactive ? (_) => _pressDown() : null,
      onTapUp: interactive ? (_) => _release() : null,
      onTapCancel: interactive ? _release : null,
      onTap: widget.onTap == null
          ? null
          : () {
              if (widget.triggerHaptic) {
                OxHaptics.trigger(
                  widget.haptic,
                  enabled: motion.hapticsEnabled,
                );
              }
              widget.onTap!();
            },
      onLongPress: widget.onLongPress,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, child) {
          final scale = motion.physicsEnabled
              ? _ctrl.value.clamp(0.85, 1.08)
              : 1.0;
          if ((scale - 1.0).abs() < 0.0005) return child!;
          return Transform.scale(scale: scale, child: child);
        },
        child: widget.child,
      ),
    );
  }
}
