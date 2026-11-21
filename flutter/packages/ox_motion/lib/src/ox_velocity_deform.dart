import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

/// 2. 速度形变（液态拖拽拉伸）组件。
///
/// 拖动速度越快，沿运动方向产生越明显的拉伸形变，垂直方向轻微收缩；
/// 形变上限严格控制在 [maxDeform]（默认 0.20，即不超过原始尺寸 20%）；
/// 停止拖动或松手后以物理弹簧恢复原形，恢复过程随形变量自适应。
/// 可作为独立拖拽容器使用，也可通过外部 [velocity] 驱动（如配合 Draggable 卡片）。
class OxVelocityDeform extends StatefulWidget {
  const OxVelocityDeform({
    super.key,
    required this.child,
    this.maxDeform = 0.20,
    this.velocitySensitivity = 1800.0,
    this.velocity,
    this.handlePan = true,
    this.onPanUpdate,
    this.onPanEnd,
  });

  final Widget child;

  /// 形变比例上限，默认 0.20（不超过原始尺寸 20%）。
  final double maxDeform;

  /// 达到最大形变所需的参考速度（dp/s）。
  final double velocitySensitivity;

  /// 外部驱动的速度矢量（dp/s）。传入后优先按外部速度计算形变。
  final Offset? velocity;

  /// 是否自带平移手势监听（设为 false 时由外部回调/velocity 驱动）。
  final bool handlePan;

  final ValueChanged<DragUpdateDetails>? onPanUpdate;
  final ValueChanged<DragEndDetails>? onPanEnd;

  @override
  State<OxVelocityDeform> createState() => _OxVelocityDeformState();
}

class _OxVelocityDeformState extends State<OxVelocityDeform>
    with TickerProviderStateMixin {
  late final AnimationController _stretchX;
  late final AnimationController _stretchY;
  late final AnimationController _skewCtrl;
  DateTime? _lastMoveTime;

  @override
  void initState() {
    super.initState();
    _stretchX = AnimationController.unbounded(vsync: this, value: 0.0);
    _stretchY = AnimationController.unbounded(vsync: this, value: 0.0);
    _skewCtrl = AnimationController.unbounded(vsync: this, value: 0.0);
  }

  @override
  void didUpdateWidget(OxVelocityDeform oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.velocity != null && widget.velocity != oldWidget.velocity) {
      _applyVelocity(widget.velocity!);
    }
  }

  void _applyVelocity(Offset velocityPxPerSec) {
    final motion = OxMotionScope.of(context);
    if (!motion.physicsEnabled) {
      _resetImmediate();
      return;
    }
    final maxD = widget.maxDeform.clamp(0.0, 0.20);
    final sens = math.max(200.0, widget.velocitySensitivity);
    final speed = velocityPxPerSec.distance;
    if (speed < 12.0) {
      _springRecover();
      return;
    }
    final ratio = (speed / sens).clamp(0.0, 1.0);
    final ux = velocityPxPerSec.dx / speed;
    final uy = velocityPxPerSec.dy / speed;

    // 沿运动方向拉伸，垂直方向轻微收敛以保持物理体积感。
    final targetDx = ((ux.abs() - uy.abs() * 0.45) * ratio * maxD)
        .clamp(-maxD * 0.5, maxD);
    final targetDy = ((uy.abs() - ux.abs() * 0.45) * ratio * maxD)
        .clamp(-maxD * 0.5, maxD);
    final targetSkew = (ux * uy * ratio * maxD * 0.35).clamp(-0.08, 0.08);

    _stretchX.value = _stretchX.value + (targetDx - _stretchX.value) * 0.45;
    _stretchY.value = _stretchY.value + (targetDy - _stretchY.value) * 0.45;
    _skewCtrl.value = _skewCtrl.value + (targetSkew - _skewCtrl.value) * 0.45;
  }

  void _springRecover() {
    final motion = OxMotionScope.of(context);
    if (!motion.physicsEnabled) {
      _resetImmediate();
      return;
    }
    // 形变量越大，恢复刚度略柔、持续时间略长，贴合弹性直觉。
    final magnitude =
        math.max(_stretchX.value.abs(), _stretchY.value.abs()).clamp(0.0, 0.2);
    final stiffness = 260.0 - magnitude * 400.0;
    final spring = OxMotionSpec.springWith(
      mass: 1.0,
      stiffness: stiffness.clamp(160.0, 260.0),
      dampingRatio: OxMotionSpec.defaultDampingRatio,
    );
    _stretchX.animateWith(SpringSimulation(spring, _stretchX.value, 0.0, 0.0));
    _stretchY.animateWith(SpringSimulation(spring, _stretchY.value, 0.0, 0.0));
    _skewCtrl.animateWith(SpringSimulation(spring, _skewCtrl.value, 0.0, 0.0));
  }

  void _resetImmediate() {
    _stretchX.value = 0.0;
    _stretchY.value = 0.0;
    _skewCtrl.value = 0.0;
  }

  void _handlePanStart(DragStartDetails details) {
    _stretchX.stop();
    _stretchY.stop();
    _skewCtrl.stop();
    _lastMoveTime = DateTime.now();
  }

  void _handlePanUpdate(DragUpdateDetails details) {
    final now = DateTime.now();
    final dtSec = _lastMoveTime == null
        ? 0.016
        : math.max(
            0.004,
            now.difference(_lastMoveTime!).inMicroseconds / 1000000.0,
          );
    _lastMoveTime = now;
    _applyVelocity(details.delta / dtSec);
    widget.onPanUpdate?.call(details);
  }

  void _handlePanEnd(DragEndDetails details) {
    _lastMoveTime = null;
    _springRecover();
    widget.onPanEnd?.call(details);
  }

  @override
  void dispose() {
    _stretchX.dispose();
    _stretchY.dispose();
    _skewCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    final animated = AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[_stretchX, _stretchY, _skewCtrl]),
      builder: (context, child) {
        if (!motion.physicsEnabled) return child!;
        final maxD = widget.maxDeform.clamp(0.0, 0.20);
        final sx = (1.0 + _stretchX.value).clamp(1.0 - maxD, 1.0 + maxD);
        final sy = (1.0 + _stretchY.value).clamp(1.0 - maxD, 1.0 + maxD);
        final skew = _skewCtrl.value.clamp(-0.08, 0.08);
        if ((sx - 1.0).abs() < 0.0005 &&
            (sy - 1.0).abs() < 0.0005 &&
            skew.abs() < 0.0005) {
          return child!;
        }
        final matrix = Matrix4.identity()
          ..setEntry(0, 0, sx)
          ..setEntry(1, 1, sy)
          ..setEntry(0, 1, skew);
        return Transform(
          alignment: Alignment.center,
          transform: matrix,
          child: child,
        );
      },
      child: widget.child,
    );

    if (!widget.handlePan) return animated;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onPanStart: _handlePanStart,
      onPanUpdate: _handlePanUpdate,
      onPanEnd: _handlePanEnd,
      onPanCancel: _springRecover,
      child: animated,
    );
  }
}
