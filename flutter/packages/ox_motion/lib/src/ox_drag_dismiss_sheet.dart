import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

/// 物理橡皮筋下拉关闭容器（面向底部弹层与悬浮面板）。
///
/// - 向下拖动时 1:1 严格跟手；
/// - 向上过拖时施加 0.18x 阻尼橡皮筋拉伸，不产生生硬撞墙；
/// - 松手时若下拉距离超过 [dismissThreshold]（或高度的 [dismissFraction]）或
///   向下甩动速度超过 [dismissVelocity]，则触发 [onDismiss] 并轻触震动反馈；
///   否则以过阻尼弹簧平稳回弹归位。
class OxDragDismissSheet extends StatefulWidget {
  const OxDragDismissSheet({
    super.key,
    required this.child,
    required this.onDismiss,
    this.dismissFraction = 0.34,
    this.dismissThreshold = 112.0,
    this.dismissVelocity = 650.0,
    this.upwardResistance = 0.18,
    this.maxUpwardStretch = 22.0,
    this.enabled = true,
    this.haptic = true,
  });

  final Widget child;
  final VoidCallback onDismiss;
  final double dismissFraction;
  final double dismissThreshold;
  final double dismissVelocity;
  final double upwardResistance;
  final double maxUpwardStretch;
  final bool enabled;
  final bool haptic;

  @override
  State<OxDragDismissSheet> createState() => _OxDragDismissSheetState();
}

class _OxDragDismissSheetState extends State<OxDragDismissSheet>
    with SingleTickerProviderStateMixin {
  late final AnimationController _offsetCtrl;
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    _offsetCtrl = AnimationController.unbounded(vsync: this, value: 0.0);
  }

  @override
  void dispose() {
    _offsetCtrl.dispose();
    super.dispose();
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    if (!widget.enabled || _dismissed) return;
    final dy = details.delta.dy;
    final current = _offsetCtrl.value;
    double next;
    if (current + dy < 0) {
      final rawUp = current + dy * widget.upwardResistance;
      next = rawUp.clamp(-widget.maxUpwardStretch, 0.0);
    } else {
      next = (current + dy).clamp(-widget.maxUpwardStretch, 800.0);
    }
    _offsetCtrl.value = next;
  }

  void _handleDragEnd(DragEndDetails details) {
    if (!widget.enabled || _dismissed) return;
    final motion = OxMotionScope.of(context);
    final velocity = details.velocity.pixelsPerSecond.dy;
    final box = context.findRenderObject() as RenderBox?;
    final sheetHeight = (box != null && box.hasSize) ? box.size.height : 360.0;
    final dynamicThreshold =
        (sheetHeight * widget.dismissFraction).clamp(72.0, widget.dismissThreshold);

    final shouldDismiss = _offsetCtrl.value >= dynamicThreshold ||
        (velocity >= widget.dismissVelocity && _offsetCtrl.value > 18.0);

    if (shouldDismiss) {
      _dismissed = true;
      if (widget.haptic && motion.physicsEnabled) {
        HapticFeedback.lightImpact();
      }
      widget.onDismiss();
      return;
    }

    if (!motion.physicsEnabled) {
      _offsetCtrl.value = 0.0;
      return;
    }
    _offsetCtrl.animateWith(
      SpringSimulation(
        OxMotionSpec.settleSpring,
        _offsetCtrl.value,
        0.0,
        velocity / 1000.0,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      onVerticalDragUpdate: _handleDragUpdate,
      onVerticalDragEnd: _handleDragEnd,
      onVerticalDragCancel: () {
        if (!mounted || _dismissed) return;
        _offsetCtrl.value = 0.0;
      },
      child: AnimatedBuilder(
        animation: _offsetCtrl,
        child: widget.child,
        builder: (context, child) {
          final dy = _offsetCtrl.value;
          if (dy.abs() < 0.1) return child!;
          return Transform.translate(
            offset: Offset(0, dy),
            child: child,
          );
        },
      ),
    );
  }
}
