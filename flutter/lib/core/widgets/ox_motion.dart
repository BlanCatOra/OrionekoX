import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';

enum OxMotionPriority { page, overlay, local, control }

enum OxHapticKind { tap, select, success, danger }

abstract final class OxHaptics {
  static void trigger(OxHapticKind kind, {bool enabled = true}) {
    if (!enabled) return;
    switch (kind) {
      case OxHapticKind.tap:
        HapticFeedback.lightImpact();
      case OxHapticKind.select:
        HapticFeedback.selectionClick();
      case OxHapticKind.success:
        HapticFeedback.mediumImpact();
      case OxHapticKind.danger:
        HapticFeedback.heavyImpact();
    }
  }
}

@immutable
class OxMotionConfig {
  const OxMotionConfig({
    this.enabled = true,
    this.durationScale = 1.0,
    this.reduceMotion = false,
    this.hapticsEnabled = true,
  });

  final bool enabled;
  final double durationScale;
  final bool reduceMotion;
  final bool hapticsEnabled;

  Duration scale(Duration base) {
    if (!enabled || reduceMotion) return Duration.zero;
    return Duration(
      milliseconds: (base.inMilliseconds * durationScale).round(),
    );
  }

  OxMotionConfig copyWith({
    bool? enabled,
    double? durationScale,
    bool? reduceMotion,
    bool? hapticsEnabled,
  }) {
    return OxMotionConfig(
      enabled: enabled ?? this.enabled,
      durationScale: durationScale ?? this.durationScale,
      reduceMotion: reduceMotion ?? this.reduceMotion,
      hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
    );
  }
}

class OxMotionScope extends InheritedWidget {
  const OxMotionScope({
    super.key,
    required this.config,
    required super.child,
  });

  final OxMotionConfig config;

  static OxMotionConfig of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<OxMotionScope>();
    return scope?.config ?? const OxMotionConfig();
  }

  @override
  bool updateShouldNotify(OxMotionScope oldWidget) => config != oldWidget.config;
}

/// 连续高度折叠容器（无宽度跳变，支持快速反转中断，减弱动效直切）。
class OxCollapsible extends StatefulWidget {
  const OxCollapsible({
    super.key,
    required this.expanded,
    required this.child,
  });

  final bool expanded;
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
      duration: const Duration(milliseconds: 220),
      reverseDuration: const Duration(milliseconds: 170),
      value: widget.expanded ? 1.0 : 0.0,
    )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed && mounted) {
          setState(() {});
        }
      });
    _sizeCurve = CurvedAnimation(
      parent: _ctrl,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _opacityCurve = CurvedAnimation(
      parent: _ctrl,
      curve: const Interval(0.15, 1.0, curve: Curves.easeOut),
      reverseCurve: Curves.easeIn,
    );
  }

  @override
  void didUpdateWidget(OxCollapsible oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.expanded == oldWidget.expanded) return;
    final motion = OxMotionScope.of(context);
    final enter = motion.scale(const Duration(milliseconds: 220));
    if (enter == Duration.zero) {
      _ctrl.value = widget.expanded ? 1.0 : 0.0;
    } else if (widget.expanded) {
      _ctrl.duration = enter;
      _ctrl.forward();
    } else {
      _ctrl.reverseDuration = motion.scale(const Duration(milliseconds: 170));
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
    final motion = OxMotionScope.of(context);
    if (!motion.enabled || motion.reduceMotion) {
      return widget.expanded ? widget.child : const SizedBox.shrink();
    }
    if (!widget.expanded && _ctrl.isDismissed) {
      return const SizedBox.shrink();
    }
    return ClipRect(
      child: SizeTransition(
        alignment: Alignment.topCenter,
        sizeFactor: _sizeCurve,
        child: FadeTransition(
          opacity: _opacityCurve,
          child: widget.child,
        ),
      ),
    );
  }
}

/// 分页标签切换平滑容器：顶部对齐防止高度跳动，减弱动效直切。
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
    final duration = motion.scale(const Duration(milliseconds: 190));
    final keyedChild = KeyedSubtree(
      key: ValueKey<Object>(tabKey),
      child: child,
    );
    if (duration == Duration.zero) {
      return keyedChild;
    }
    return AnimatedSwitcher(
      duration: duration,
      reverseDuration: motion.scale(const Duration(milliseconds: 130)),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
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

/// 轻量化三点矩阵脉冲加载指示器（对应点阵反馈；减弱动效即时保持静态）。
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
      duration: const Duration(milliseconds: 960),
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
    final baseColor = widget.color ?? OxThemeScope.of(context).colors.accent;
    final reduce = !motion.enabled || motion.reduceMotion;

    if (reduce) {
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

    if (!_ctrl.isAnimating) _ctrl.repeat();

    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List<Widget>.generate(3, (i) {
            final phase = (_ctrl.value - i * 0.18) % 1.0;
            final wave = 0.5 + 0.5 * math.sin(phase * math.pi * 2);
            final scale = 0.72 + 0.36 * wave;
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

class OxFadeSlideIn extends StatefulWidget {
  const OxFadeSlideIn({
    super.key,
    required this.child,
    this.delayMs = 0,
    this.delay,
    this.duration = const Duration(milliseconds: 220),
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
    _curve = CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic);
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
    if (!motion.enabled || motion.reduceMotion) {
      return widget.child;
    }

    return AnimatedBuilder(
      animation: _curve,
      builder: (context, child) {
        final t = _curve.value;
        return Opacity(
          opacity: t,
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

/// 保存确认脉冲反馈组件；减弱动态模式下跳过缩放。
class OxSavePulse extends StatelessWidget {
  const OxSavePulse({
    super.key,
    required this.active,
    required this.child,
  });

  final bool active;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    final duration = motion.scale(const Duration(milliseconds: 160));
    if (duration == Duration.zero) return child;
    return AnimatedScale(
      scale: active ? 1.03 : 1.0,
      duration: duration,
      curve: Curves.easeOutBack,
      child: child,
    );
  }
}
