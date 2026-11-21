import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

/// 触感三维倾角与按压回弹物理卡片容器。
///
/// 按下或拖动指针时，根据触点相对卡片中心的归一化偏移施加克制透视倾角
/// （默认最大 3.2°）与按压微缩（默认 `0.985`），松手后以过阻尼弹簧归位。
/// 减弱动效开启时退化为静止点击包装，零透视位移与额外开销。
class OxInteractivePhysicsCard extends StatefulWidget {
  const OxInteractivePhysicsCard({
    super.key,
    required this.child,
    this.onTap,
    this.maxTiltRadians = 0.056,
    this.pressedScale = 0.985,
    this.haptic = false,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double maxTiltRadians;
  final double pressedScale;
  final bool haptic;

  @override
  State<OxInteractivePhysicsCard> createState() =>
      _OxInteractivePhysicsCardState();
}

class _OxInteractivePhysicsCardState extends State<OxInteractivePhysicsCard>
    with TickerProviderStateMixin {
  late final AnimationController _scaleCtrl;
  late final AnimationController _tiltXCtrl;
  late final AnimationController _tiltYCtrl;

  @override
  void initState() {
    super.initState();
    _scaleCtrl = AnimationController.unbounded(vsync: this, value: 1.0);
    _tiltXCtrl = AnimationController.unbounded(vsync: this, value: 0.0);
    _tiltYCtrl = AnimationController.unbounded(vsync: this, value: 0.0);
  }

  @override
  void dispose() {
    _scaleCtrl.dispose();
    _tiltXCtrl.dispose();
    _tiltYCtrl.dispose();
    super.dispose();
  }

  void _updateFromLocalPosition(Offset localPos, Size size) {
    if (size.width <= 1 || size.height <= 1) return;
    final motion = OxMotionScope.of(context);
    if (!motion.physicsEnabled) return;
    final nx = ((localPos.dx / size.width) * 2.0 - 1.0).clamp(-1.0, 1.0);
    final ny = ((localPos.dy / size.height) * 2.0 - 1.0).clamp(-1.0, 1.0);
    _tiltXCtrl.value = -ny * widget.maxTiltRadians;
    _tiltYCtrl.value = nx * widget.maxTiltRadians;
  }

  void _pressAt(Offset localPos) {
    final motion = OxMotionScope.of(context);
    if (!motion.physicsEnabled) return;
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox != null && renderBox.hasSize) {
      _updateFromLocalPosition(localPos, renderBox.size);
    }
    _scaleCtrl.animateWith(
      SpringSimulation(
        OxMotionSpec.snappySpring,
        _scaleCtrl.value,
        widget.pressedScale,
        0.0,
      ),
    );
  }

  void _release() {
    final motion = OxMotionScope.of(context);
    if (!motion.physicsEnabled) {
      _scaleCtrl.value = 1.0;
      _tiltXCtrl.value = 0.0;
      _tiltYCtrl.value = 0.0;
      return;
    }
    _scaleCtrl.animateWith(
      SpringSimulation(OxMotionSpec.gentleSpring, _scaleCtrl.value, 1.0, 0.0),
    );
    _tiltXCtrl.animateWith(
      SpringSimulation(OxMotionSpec.gentleSpring, _tiltXCtrl.value, 0.0, 0.0),
    );
    _tiltYCtrl.animateWith(
      SpringSimulation(OxMotionSpec.gentleSpring, _tiltYCtrl.value, 0.0, 0.0),
    );
  }

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    if (!motion.physicsEnabled) {
      if (widget.onTap == null) return widget.child;
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: widget.child,
      );
    }

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) => _pressAt(e.localPosition),
      onPointerMove: (e) {
        final renderBox = context.findRenderObject() as RenderBox?;
        if (renderBox != null && renderBox.hasSize) {
          _updateFromLocalPosition(e.localPosition, renderBox.size);
        }
      },
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap == null
            ? null
            : () {
                if (widget.haptic) {
                  HapticFeedback.selectionClick();
                }
                widget.onTap?.call();
              },
        child: AnimatedBuilder(
          animation: Listenable.merge(<Listenable>[
            _scaleCtrl,
            _tiltXCtrl,
            _tiltYCtrl,
          ]),
          child: widget.child,
          builder: (context, child) {
            final s = _scaleCtrl.value.clamp(0.92, 1.03);
            final m = Matrix4.identity()
              ..setEntry(3, 2, 0.0011)
              ..rotateX(_tiltXCtrl.value)
              ..rotateY(_tiltYCtrl.value)
              ..multiply(Matrix4.diagonal3Values(s, s, 1.0));
            return Transform(
              alignment: Alignment.center,
              transform: m,
              child: child,
            );
          },
        ),
      ),
    );
  }
}
