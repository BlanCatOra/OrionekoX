import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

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

class OxCollapsible extends StatelessWidget {
  const OxCollapsible({
    super.key,
    required this.expanded,
    required this.child,
  });

  final bool expanded;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    return AnimatedCrossFade(
      duration: motion.scale(const Duration(milliseconds: 220)),
      firstChild: const SizedBox.shrink(),
      secondChild: child,
      crossFadeState:
          expanded ? CrossFadeState.showSecond : CrossFadeState.showFirst,
    );
  }
}

class OxFadeSlideIn extends StatefulWidget {
  const OxFadeSlideIn({
    super.key,
    required this.child,
    this.delayMs = 0,
  });

  final Widget child;
  final int delayMs;

  @override
  State<OxFadeSlideIn> createState() => _OxFadeSlideInState();
}

class _OxFadeSlideInState extends State<OxFadeSlideIn> {
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(Duration(milliseconds: widget.delayMs), () {
      if (mounted) setState(() => _visible = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    final duration = motion.scale(const Duration(milliseconds: 200));
    if (duration == Duration.zero) return widget.child;

    return AnimatedOpacity(
      opacity: _visible ? 1.0 : 0.0,
      duration: duration,
      child: AnimatedSlide(
        offset: _visible ? Offset.zero : const Offset(0, 0.03),
        duration: duration,
        child: widget.child,
      ),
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
      child: child,
    );
  }
}
