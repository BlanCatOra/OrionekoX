import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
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
    this.commitOnRelease = false,
    this.showStepLabels = true,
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

  /// 拖动时预览档位，松手时才通知调用方。
  final bool commitOnRelease;

  /// 为每个刻度显示标签。紧凑布局可仅显示当前档位。
  final bool showStepLabels;

  @override
  State<OxTactileDetentBar> createState() => _OxTactileDetentBarState();
}

class _OxTactileDetentBarState extends State<OxTactileDetentBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _posCtrl;
  bool _dragging = false;
  bool _focused = false;
  int _lastHapticIndex = -1;

  int get _clampedIndex =>
      widget.selectedIndex.clamp(0, widget.steps.length - 1);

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
    if (!listEquals(oldWidget.steps, widget.steps)) _dragging = false;
    if (_dragging) return;
    _lastHapticIndex = _clampedIndex;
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
        motion.scaleSpring(OxMotionSpec.snappySpring),
        _posCtrl.value,
        target,
        velocity,
      ),
    );
  }

  bool _previewStep(int index) {
    if (_lastHapticIndex == index) return false;
    _lastHapticIndex = index;
    final motion = OxMotionScope.of(context);
    OxHaptics.trigger(OxHapticKind.select, enabled: motion.hapticsEnabled);
    return true;
  }

  void _commitStep(int index) {
    _previewStep(index);
    if (index != _clampedIndex) widget.onChanged(index);
    _animateTo(_fractionFor(index));
  }

  void _handlePointerX(
    double localX,
    double trackWidth, {
    bool commit = false,
  }) {
    const pad = 12.0;
    final usable = (trackWidth - pad * 2).clamp(1.0, double.infinity);
    final raw = ((localX - pad) / usable).clamp(0.0, 1.0);
    final maxIdx = widget.steps.length - 1;
    final nearest = (raw * maxIdx).round().clamp(0, maxIdx);

    if (commit) {
      _commitStep(nearest);
    } else {
      if (_previewStep(nearest) &&
          !widget.commitOnRelease &&
          nearest != _clampedIndex) {
        widget.onChanged(nearest);
      }
      _posCtrl.value = raw;
    }
  }

  void _cancelDrag() {
    if (!_dragging) return;
    _dragging = false;
    _lastHapticIndex = _clampedIndex;
    _animateTo(_fractionFor(_clampedIndex));
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final index = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => _clampedIndex - 1,
      LogicalKeyboardKey.arrowRight => _clampedIndex + 1,
      LogicalKeyboardKey.home => 0,
      LogicalKeyboardKey.end => widget.steps.length - 1,
      _ => null,
    };
    if (index == null) return KeyEventResult.ignored;
    _commitStep(index.clamp(0, widget.steps.length - 1));
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    _posCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeIdx = _clampedIndex;
    final lastIdx = widget.steps.length - 1;
    return Focus(
      includeSemantics: false,
      onKeyEvent: _onKey,
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: Semantics(
        focusable: true,
        focused: _focused,
        slider: true,
        label: widget.semanticLabel,
        value: widget.steps[activeIdx],
        increasedValue: activeIdx < lastIdx
            ? widget.steps[activeIdx + 1]
            : null,
        decreasedValue: activeIdx > 0 ? widget.steps[activeIdx - 1] : null,
        onIncrease: activeIdx < lastIdx
            ? () => _commitStep(activeIdx + 1)
            : null,
        onDecrease: activeIdx > 0 ? () => _commitStep(activeIdx - 1) : null,
        excludeSemantics: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth.isFinite
                ? constraints.maxWidth
                : 260.0;
            return Listener(
              onPointerCancel: (_) => _cancelDrag(),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapUp: (d) =>
                    _handlePointerX(d.localPosition.dx, width, commit: true),
                onHorizontalDragStart: (d) {
                  _posCtrl.stop();
                  _dragging = true;
                  _handlePointerX(d.localPosition.dx, width);
                },
                onHorizontalDragUpdate: (d) {
                  if (_dragging) _handlePointerX(d.localPosition.dx, width);
                },
                onHorizontalDragEnd: (_) {
                  if (!_dragging) return;
                  _dragging = false;
                  if (widget.commitOnRelease) {
                    _commitStep(_lastHapticIndex);
                  } else {
                    _animateTo(_fractionFor(_clampedIndex));
                  }
                },
                onHorizontalDragCancel: _cancelDrag,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: _focused
                        ? Border.all(color: widget.activeColor)
                        : null,
                  ),
                  child: SizedBox(width: width, child: _buildTrack(width)),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildTrack(double width) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: widget.height),
    child: AnimatedBuilder(
      animation: _posCtrl,
      builder: (context, _) {
        final current = _dragging ? _lastHapticIndex : _clampedIndex;
        return Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            RepaintBoundary(
              child: CustomPaint(
                size: Size(width, 24),
                painter: _DetentRulerPainter(
                  fraction: _posCtrl.value.clamp(0.0, 1.0),
                  stepCount: widget.steps.length,
                  activeColor: widget.activeColor,
                  trackColor: widget.trackColor,
                  tickColor: widget.tickColor,
                  thumbColor: widget.thumbColor ?? widget.activeColor,
                ),
              ),
            ),
            const SizedBox(height: 3),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: widget.showStepLabels
                  ? Row(
                      textDirection: TextDirection.ltr,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        for (var i = 0; i < widget.steps.length; i++)
                          Flexible(child: _label(i, current)),
                      ],
                    )
                  : _label(current, current),
            ),
          ],
        );
      },
    ),
  );

  Widget _label(int index, int current) => Text(
    widget.steps[index],
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style:
        (index == current
                ? widget.activeLabelStyle ??
                      TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: widget.activeColor,
                      )
                : widget.labelStyle ??
                      TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w500,
                        color: widget.tickColor,
                      ))
            .copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
  );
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
    canvas.drawCircle(Offset(thumbX, cy), 5.5, Paint()..color = thumbColor);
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
