import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

/// 精密刻度棘轮调节条：水平跟手滑动或点按，靠近离散刻度点时弹簧吸附并触发微触觉点击。
///
/// 适合调节采样温度、字号档位、动效倍率、播放倍速等离散物理参数；
/// 遵循 [OxMotionScope]，减弱动效模式下取消弹簧过冲直接落位。
class OxTactileDetentBar extends StatefulWidget {
  const OxTactileDetentBar({
    super.key,
    required this.steps,
    required this.selectedIndex,
    required this.onChanged,
    required this.activeColor,
    required this.trackColor,
    required this.tickColor,
    this.thumbColor,
    this.labelStyle,
    this.activeLabelStyle,
    this.height = 46.0,
    this.semanticLabel,
  }) : assert(steps.length >= 2, 'OxTactileDetentBar 至少需要 2 个刻度');

  final List<String> steps;
  final int selectedIndex;
  final ValueChanged<int> onChanged;
  final Color activeColor;
  final Color trackColor;
  final Color tickColor;
  final Color? thumbColor;
  final TextStyle? labelStyle;
  final TextStyle? activeLabelStyle;
  final double height;
  final String? semanticLabel;

  @override
  State<OxTactileDetentBar> createState() => _OxTactileDetentBarState();
}

class _OxTactileDetentBarState extends State<OxTactileDetentBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _posCtrl;
  bool _dragging = false;
  int _lastHapticIndex = -1;

  int get _clampedIndex => widget.selectedIndex.clamp(0, widget.steps.length - 1);

  double _fractionFor(int index) => index / (widget.steps.length - 1);

  @override
  void initState() {
    super.initState();
    _lastHapticIndex = _clampedIndex;
    _posCtrl = AnimationController.unbounded(
      vsync: this,
      value: _fractionFor(_clampedIndex),
    );
  }

  @override
  void didUpdateWidget(OxTactileDetentBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_dragging) return;
    final target = _fractionFor(_clampedIndex);
    if ((_posCtrl.value - target).abs() < 0.001) return;
    _animateTo(target);
  }

  void _animateTo(double target, {double velocity = 0.0}) {
    final motion = OxMotionScope.of(context);
    if (!motion.physicsEnabled) {
      _posCtrl.value = target;
      return;
    }
    _posCtrl.animateWith(
      SpringSimulation(
        OxMotionSpec.snappySpring,
        _posCtrl.value,
        target,
        velocity,
      ),
    );
  }

  void _handlePointerX(double localX, double trackWidth, {bool commit = false}) {
    const pad = 12.0;
    final usable = (trackWidth - pad * 2).clamp(1.0, double.infinity);
    final raw = ((localX - pad) / usable).clamp(0.0, 1.0);
    final maxIdx = widget.steps.length - 1;
    final nearest = (raw * maxIdx).round().clamp(0, maxIdx);

    if (nearest != _lastHapticIndex) {
      _lastHapticIndex = nearest;
      final motion = OxMotionScope.of(context);
      OxHaptics.trigger(OxHapticKind.select, enabled: motion.hapticsEnabled);
      if (nearest != _clampedIndex) {
        widget.onChanged(nearest);
      }
    }

    if (commit) {
      _animateTo(_fractionFor(nearest));
    } else {
      _posCtrl.value = raw;
    }
  }

  @override
  void dispose() {
    _posCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeIdx = _clampedIndex;
    return Semantics(
      slider: true,
      label: widget.semanticLabel,
      value: widget.steps[activeIdx],
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : 260.0;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) =>
                _handlePointerX(d.localPosition.dx, width, commit: true),
            onHorizontalDragStart: (d) {
              _posCtrl.stop();
              _dragging = true;
              _handlePointerX(d.localPosition.dx, width);
            },
            onHorizontalDragUpdate: (d) =>
                _handlePointerX(d.localPosition.dx, width),
            onHorizontalDragEnd: (_) {
              _dragging = false;
              _animateTo(_fractionFor(_clampedIndex));
            },
            onHorizontalDragCancel: () {
              _dragging = false;
              _animateTo(_fractionFor(_clampedIndex));
            },
            child: SizedBox(
              height: widget.height,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  SizedBox(
                    height: 24,
                    child: AnimatedBuilder(
                      animation: _posCtrl,
                      builder: (context, _) {
                        return RepaintBoundary(
                          child: CustomPaint(
                            size: Size(width, 24),
                            painter: _DetentRulerPainter(
                              fraction: _posCtrl.value.clamp(0.0, 1.0),
                              stepCount: widget.steps.length,
                              activeColor: widget.activeColor,
                              trackColor: widget.trackColor,
                              tickColor: widget.tickColor,
                              thumbColor:
                                  widget.thumbColor ?? widget.activeColor,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 3),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        for (var i = 0; i < widget.steps.length; i++)
                          Flexible(
                            child: Text(
                              widget.steps[i],
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: i == 0
                                  ? TextAlign.left
                                  : (i == widget.steps.length - 1
                                      ? TextAlign.right
                                      : TextAlign.center),
                              style: (i == activeIdx
                                      ? (widget.activeLabelStyle ??
                                          TextStyle(
                                            fontSize: 11.0,
                                            fontWeight: FontWeight.w700,
                                            color: widget.activeColor,
                                          ))
                                      : (widget.labelStyle ??
                                          TextStyle(
                                            fontSize: 10.5,
                                            fontWeight: FontWeight.w500,
                                            color: widget.tickColor,
                                          )))
                                  .copyWith(
                                fontFeatures: const <FontFeature>[
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _DetentRulerPainter extends CustomPainter {
  const _DetentRulerPainter({
    required this.fraction,
    required this.stepCount,
    required this.activeColor,
    required this.trackColor,
    required this.tickColor,
    required this.thumbColor,
  });

  final double fraction;
  final int stepCount;
  final Color activeColor;
  final Color trackColor;
  final Color tickColor;
  final Color thumbColor;

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 12.0;
    final usable = (size.width - pad * 2).clamp(1.0, double.infinity);
    final cy = size.height / 2;
    final thumbX = pad + usable * fraction;

    // 底层静音轨道
    final trackPaint = Paint()
      ..color = trackColor
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(pad, cy), Offset(size.width - pad, cy), trackPaint);

    // 激活段填充
    final activePaint = Paint()
      ..color = activeColor
      ..strokeWidth = 3.0
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(pad, cy), Offset(thumbX, cy), activePaint);

    // 精密垂直刻度线
    for (var i = 0; i < stepCount; i++) {
      final t = i / (stepCount - 1);
      final x = pad + usable * t;
      final passed = t <= fraction + 0.001;
      final tickPaint = Paint()
        ..color = passed ? activeColor : tickColor
        ..strokeWidth = passed ? 1.6 : 1.2
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(x, cy - 6.0), Offset(x, cy + 6.0), tickPaint);
    }

    // 指示滑块（外晕环 + 实体中心）
    canvas.drawCircle(
      Offset(thumbX, cy),
      8.5,
      Paint()..color = activeColor.withValues(alpha: 0.22),
    );
    canvas.drawCircle(
      Offset(thumbX, cy),
      5.5,
      Paint()..color = thumbColor,
    );
  }

  @override
  bool shouldRepaint(_DetentRulerPainter oldDelegate) =>
      oldDelegate.fraction != fraction ||
      oldDelegate.stepCount != stepCount ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.tickColor != tickColor ||
      oldDelegate.thumbColor != thumbColor;
}
