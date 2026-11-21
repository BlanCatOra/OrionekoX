import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

/// 1. 磁吸吸附交互组件。
///
/// 拖动阶段完全 1:1 跟随手指，不做任何预判偏移；
/// 进入 [snapRadius] 判定范围后，以真实弹簧模拟（轻微过冲）吸入目标锚点；
/// 通过滞回半径 [hysteresis] 避免在吸附边缘反复跳动；
/// 减弱动态模式下取消过冲，直接到位。
class OxMagneticSnap extends StatefulWidget {
  const OxMagneticSnap({
    super.key,
    required this.child,
    required this.anchors,
    this.initialOffset = Offset.zero,
    this.snapRadius = 48.0,
    this.hysteresis = 14.0,
    this.bounds,
    this.onSnapped,
    this.onPositionChanged,
    this.spring,
  });

  final Widget child;

  /// 可吸附锚点坐标列表（局部坐标系）。
  final List<Offset> anchors;

  /// 初始位置。
  final Offset initialOffset;

  /// 触发磁吸的判定距离（dp）。
  final double snapRadius;

  /// 脱离已吸附锚点所需的额外滞回距离（dp），防止边缘反复横跳。
  final double hysteresis;

  /// 可选活动范围边界。
  final Rect? bounds;

  /// 成功吸附至某个锚点索引时回调。
  final ValueChanged<int?>? onSnapped;

  /// 位置实时变化回调。
  final ValueChanged<Offset>? onPositionChanged;

  /// 可选自定义弹簧描述，默认使用 [OxMotionSpec.standardSpring]（阻尼比 0.7）。
  final SpringDescription? spring;

  @override
  State<OxMagneticSnap> createState() => _OxMagneticSnapState();
}

class _OxMagneticSnapState extends State<OxMagneticSnap>
    with TickerProviderStateMixin {
  late final AnimationController _xCtrl;
  late final AnimationController _yCtrl;

  Offset _rawPointerOffset = Offset.zero;
  int? _lockedAnchorIndex;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _rawPointerOffset = widget.initialOffset;
    _xCtrl = AnimationController.unbounded(
      vsync: this,
      value: widget.initialOffset.dx,
    )..addListener(_notifyPosition);
    _yCtrl = AnimationController.unbounded(
      vsync: this,
      value: widget.initialOffset.dy,
    )..addListener(_notifyPosition);
  }

  void _notifyPosition() {
    widget.onPositionChanged?.call(Offset(_xCtrl.value, _yCtrl.value));
  }

  @override
  void dispose() {
    _xCtrl.dispose();
    _yCtrl.dispose();
    super.dispose();
  }

  Offset _clampToBounds(Offset raw) {
    final rect = widget.bounds;
    if (rect == null) return raw;
    return Offset(
      raw.dx.clamp(rect.left, rect.right),
      raw.dy.clamp(rect.top, rect.bottom),
    );
  }

  int? _findNearestAnchor(Offset pos, double threshold) {
    int? bestIndex;
    var bestDist = double.infinity;
    for (var i = 0; i < widget.anchors.length; i++) {
      final d = (widget.anchors[i] - pos).distance;
      if (d <= threshold && d < bestDist) {
        bestDist = d;
        bestIndex = i;
      }
    }
    return bestIndex;
  }

  void _animateTo(Offset target, {Offset velocity = Offset.zero}) {
    final motion = OxMotionScope.of(context);
    if (!motion.physicsEnabled) {
      _xCtrl.value = target.dx;
      _yCtrl.value = target.dy;
      return;
    }
    final springDesc = widget.spring ?? OxMotionSpec.standardSpring;
    _xCtrl.animateWith(
      SpringSimulation(springDesc, _xCtrl.value, target.dx, velocity.dx),
    );
    _yCtrl.animateWith(
      SpringSimulation(springDesc, _yCtrl.value, target.dy, velocity.dy),
    );
  }

  void _handlePanStart(DragStartDetails details) {
    _xCtrl.stop();
    _yCtrl.stop();
    _dragging = true;
    _rawPointerOffset = Offset(_xCtrl.value, _yCtrl.value);
  }

  void _handlePanUpdate(DragUpdateDetails details) {
    if (!_dragging) return;
    _rawPointerOffset = _clampToBounds(_rawPointerOffset + details.delta);
    final motion = OxMotionScope.of(context);

    // 已经处于磁吸锁定态时，需超出 snapRadius + hysteresis 才脱离，避免边缘震荡。
    if (_lockedAnchorIndex != null &&
        _lockedAnchorIndex! < widget.anchors.length) {
      final anchor = widget.anchors[_lockedAnchorIndex!];
      final dist = (_rawPointerOffset - anchor).distance;
      if (dist <= widget.snapRadius + widget.hysteresis) {
        return;
      }
      _lockedAnchorIndex = null;
      widget.onSnapped?.call(null);
    }

    final hit = _findNearestAnchor(_rawPointerOffset, widget.snapRadius);
    if (hit != null) {
      _lockedAnchorIndex = hit;
      OxHaptics.trigger(OxHapticKind.select, enabled: motion.hapticsEnabled);
      _animateTo(widget.anchors[hit]);
      widget.onSnapped?.call(hit);
      return;
    }

    // 吸附范围外严格 1:1 跟手，无缓动与预判偏移。
    _xCtrl.value = _rawPointerOffset.dx;
    _yCtrl.value = _rawPointerOffset.dy;
  }

  void _handlePanEnd(DragEndDetails details) {
    _dragging = false;
    final currentPos = _rawPointerOffset;
    final hit = _lockedAnchorIndex ??
        _findNearestAnchor(currentPos, widget.snapRadius);
    if (hit != null && hit < widget.anchors.length) {
      _lockedAnchorIndex = hit;
      // 约束注入初速度，防止高速甩动时飞过目标锚点。
      final v = details.velocity.pixelsPerSecond;
      final clampedV = Offset(
        v.dx.clamp(-600.0, 600.0),
        v.dy.clamp(-600.0, 600.0),
      );
      _animateTo(widget.anchors[hit], velocity: clampedV);
      widget.onSnapped?.call(hit);
    } else {
      _lockedAnchorIndex = null;
      widget.onSnapped?.call(null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[_xCtrl, _yCtrl]),
      builder: (context, child) {
        return Transform.translate(
          offset: Offset(_xCtrl.value, _yCtrl.value),
          child: child,
        );
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onPanStart: _handlePanStart,
        onPanUpdate: _handlePanUpdate,
        onPanEnd: _handlePanEnd,
        child: widget.child,
      ),
    );
  }
}
