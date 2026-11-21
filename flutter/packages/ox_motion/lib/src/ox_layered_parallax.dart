import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

/// 3. 分层视差组件。
///
/// 由后层、中层、前层三层构成，位移系数默认为 0.3x / 0.6x / 1.0x；
/// 位移跟随手指实时 1:1 响应不做平均延迟，依靠层间速度差建立空间深度；
/// 松手后以物理弹簧回正；减弱动态模式下禁用偏移。
class OxLayeredParallax extends StatefulWidget {
  const OxLayeredParallax({
    super.key,
    required this.backLayer,
    required this.midLayer,
    required this.frontLayer,
    this.backFactor = 0.3,
    this.midFactor = 0.6,
    this.frontFactor = 1.0,
    this.maxShift = 18.0,
    this.externalOffset,
    this.interactive = true,
    this.borderRadius = const BorderRadius.all(Radius.circular(16)),
  });

  /// 背景层（位移系数默认 0.3x）。
  final Widget backLayer;

  /// 中景层（位移系数默认 0.6x）。
  final Widget midLayer;

  /// 前景层（位移系数默认 1.0x）。
  final Widget frontLayer;

  final double backFactor;
  final double midFactor;
  final double frontFactor;

  /// 最大基准偏移量（dp）。
  final double maxShift;

  /// 外部提供的归一化偏移（-1.0..1.0），传入后直接驱动三层视差。
  final Offset? externalOffset;

  /// 是否响应卡片内手指拖动/悬停偏移。
  final bool interactive;

  final BorderRadius borderRadius;

  @override
  State<OxLayeredParallax> createState() => _OxLayeredParallaxState();
}

class _OxLayeredParallaxState extends State<OxLayeredParallax>
    with TickerProviderStateMixin {
  late final AnimationController _xCtrl;
  late final AnimationController _yCtrl;

  @override
  void initState() {
    super.initState();
    _xCtrl = AnimationController.unbounded(vsync: this, value: 0.0);
    _yCtrl = AnimationController.unbounded(vsync: this, value: 0.0);
  }

  void _setImmediateOffset(Offset rawPx) {
    final max = widget.maxShift;
    _xCtrl.value = rawPx.dx.clamp(-max, max);
    _yCtrl.value = rawPx.dy.clamp(-max, max);
  }

  void _springBack() {
    final motion = OxMotionScope.of(context);
    if (!motion.physicsEnabled) {
      _xCtrl.value = 0.0;
      _yCtrl.value = 0.0;
      return;
    }
    _xCtrl.animateWith(
      SpringSimulation(OxMotionSpec.gentleSpring, _xCtrl.value, 0.0, 0.0),
    );
    _yCtrl.animateWith(
      SpringSimulation(OxMotionSpec.gentleSpring, _yCtrl.value, 0.0, 0.0),
    );
  }

  @override
  void dispose() {
    _xCtrl.dispose();
    _yCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    final stack = AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[_xCtrl, _yCtrl]),
      builder: (context, _) {
        final Offset baseOffset;
        if (!motion.physicsEnabled) {
          baseOffset = Offset.zero;
        } else if (widget.externalOffset != null) {
          baseOffset = Offset(
            widget.externalOffset!.dx.clamp(-1.0, 1.0) * widget.maxShift,
            widget.externalOffset!.dy.clamp(-1.0, 1.0) * widget.maxShift,
          );
        } else {
          baseOffset = Offset(_xCtrl.value, _yCtrl.value);
        }

        return ClipRRect(
          borderRadius: widget.borderRadius,
          child: Stack(
            fit: StackFit.passthrough,
            children: <Widget>[
              Transform.translate(
                offset: baseOffset * widget.backFactor,
                child: widget.backLayer,
              ),
              Transform.translate(
                offset: baseOffset * widget.midFactor,
                child: widget.midLayer,
              ),
              Transform.translate(
                offset: baseOffset * widget.frontFactor,
                child: widget.frontLayer,
              ),
            ],
          ),
        );
      },
    );

    if (!widget.interactive || widget.externalOffset != null) {
      return stack;
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) {
        _xCtrl.stop();
        _yCtrl.stop();
      },
      onPanUpdate: (details) {
        if (!motion.physicsEnabled) return;
        // 严格实时跟随手指增量，无平滑延迟。
        _setImmediateOffset(
          Offset(_xCtrl.value + details.delta.dx * 0.35,
              _yCtrl.value + details.delta.dy * 0.35),
        );
      },
      onPanEnd: (_) => _springBack(),
      onPanCancel: _springBack,
      child: stack,
    );
  }
}
