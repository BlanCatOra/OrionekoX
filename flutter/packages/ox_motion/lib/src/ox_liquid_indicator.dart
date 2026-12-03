import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

/// 液态导航指示器的瞬时几何结果（起点与主轴长度）。
@immutable
class OxLiquidSpan {
  const OxLiquidSpan({required this.start, required this.extent});

  /// 指示器在主轴上的起始坐标（dp）。
  final double start;

  /// 指示器在主轴上的当前长度（dp）。
  final double extent;

  /// 根据起点、终点、基础槽位长度与进度 [progress]（0..1）计算液态拉伸与过冲回弹几何。
  ///
  /// - 前沿推进速度高于后沿，在运动中段产生沿方向最多 +40%（[maxStretchFraction]）的液态拉伸；
  /// - 到达终点后沿运动方向产生约 8%（[overshootFraction]）的轻微过冲，再回弹收敛；
  /// - [fromExtent] 可传入新目标到来时的当前长度，使拉伸连续。
  static OxLiquidSpan compute({
    required double fromStart,
    required double toStart,
    required double baseExtent,
    required double progress,
    double? fromExtent,
    double maxStretchFraction = 0.40,
    double overshootFraction = 0.08,
    double minBound = 0.0,
    double? maxBound,
  }) {
    final p = progress.clamp(0.0, 1.0);
    final delta = toStart - fromStart;
    final initialExtent = fromExtent ?? baseExtent;
    if ((delta.abs() < 0.01 && (initialExtent - baseExtent).abs() < 0.01) ||
        p >= 0.9999) {
      final double settled = maxBound != null
          ? toStart
                .clamp(minBound, math.max(minBound, maxBound - baseExtent))
                .toDouble()
          : toStart;
      return OxLiquidSpan(start: settled, extent: baseExtent);
    }
    if (p <= 0.0001) {
      return OxLiquidSpan(start: fromStart, extent: initialExtent);
    }

    final forward = delta > 0;
    final travel = delta.abs();

    // 连续的液态前沿/后沿曲线：采用快启缓落曲线，起步干脆、中段平滑展宽、尾段精准回弹。
    final double leadT = OxMotionSpec.microCurve.transform(
      (p * 1.24).clamp(0.0, 1.0),
    );
    final double trailT = OxMotionSpec.pageTransitionCurve.transform(
      ((p - 0.12) / 0.88).clamp(0.0, 1.0),
    );

    // 阻尼正弦尾段过冲（峰值 ~0.08 * baseExtent，零跳变收于 p=1.0）。
    final double overshootWave = p > 0.62
        ? math.sin(((p - 0.62) / 0.38) * math.pi) *
              (1.0 - (p - 0.62) / 0.38 * 0.35)
        : 0.0;
    final double overshootPx =
        baseExtent * overshootFraction * overshootWave * (forward ? 1.0 : -1.0);

    // 中心轨迹由前沿与后沿共同构成，额外叠加受限于 +40% 的液态展宽。
    final double rawLeading =
        fromStart + delta * leadT + (forward ? baseExtent : 0.0);
    final double rawTrailing =
        fromStart + delta * trailT + (forward ? 0.0 : baseExtent);

    final double spanFromEdges = (rawLeading - rawTrailing).abs();
    final double stretchCap = baseExtent * (1.0 + maxStretchFraction);
    final double pulseStretch =
        math.sin(p * math.pi) *
        math.min(baseExtent * maxStretchFraction, travel * 0.42);
    final double movingExtent = math
        .min(math.max(spanFromEdges, baseExtent + pulseStretch), stretchCap)
        .clamp(baseExtent, stretchCap);
    final retainedStretch = (initialExtent - baseExtent) * (1.0 - trailT);
    final targetExtent = (movingExtent + retainedStretch)
        .clamp(
          math.min(baseExtent, initialExtent),
          math.max(stretchCap, initialExtent),
        )
        .toDouble();

    // 锚定前沿，使拉伸沿运动方向发生而非对称原地膨胀。
    double start;
    if (forward) {
      final double leadingEdge =
          fromStart +
          baseExtent +
          delta * leadT +
          overshootPx +
          retainedStretch;
      start = leadingEdge - targetExtent;
    } else {
      final double leadingEdge = fromStart + delta * leadT + overshootPx;
      start = leadingEdge;
    }

    if (maxBound != null) {
      final double maxStart = math.max(minBound, maxBound - targetExtent);
      start = start.clamp(minBound, maxStart);
    }

    return OxLiquidSpan(start: start, extent: targetExtent);
  }
}

/// 5. 液态导航指示器核心动画层（支持水平与竖直方向）。
///
/// 切换时指示器先沿运动方向拉伸最多 40%，再收缩至目标位置并带约 8% 回弹，
/// 整体为 320ms 连续动作；减弱动态模式下直接切换至目标位置。
class OxLiquidIndicator extends StatefulWidget {
  const OxLiquidIndicator({
    super.key,
    required this.targetStart,
    required this.baseExtent,
    required this.builder,
    this.axis = Axis.horizontal,
    this.minBound = 0.0,
    this.maxBound,
    this.maxStretchFraction = 0.40,
    this.overshootFraction = 0.08,
  });

  final double targetStart;
  final double baseExtent;
  final Axis axis;
  final double minBound;
  final double? maxBound;
  final double maxStretchFraction;
  final double overshootFraction;

  /// 根据当前液态几何构造具体视觉指示器（通常返回 [Positioned]）。
  final Widget Function(BuildContext context, OxLiquidSpan span) builder;

  @override
  State<OxLiquidIndicator> createState() => _OxLiquidIndicatorState();
}

class _OxLiquidIndicatorState extends State<OxLiquidIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late double _fromStart;
  late double _toStart;
  late double _fromExtent;

  @override
  void initState() {
    super.initState();
    _fromStart = widget.targetStart;
    _toStart = widget.targetStart;
    _fromExtent = widget.baseExtent;
    _ctrl = AnimationController(
      vsync: this,
      duration: OxMotionSpec.liquidIndicatorDuration,
      value: 1.0,
    );
  }

  OxLiquidSpan get _currentSpan => OxLiquidSpan.compute(
    fromStart: _fromStart,
    toStart: _toStart,
    baseExtent: widget.baseExtent,
    progress: _ctrl.value,
    fromExtent: _fromExtent,
    maxStretchFraction: widget.maxStretchFraction,
    overshootFraction: widget.overshootFraction,
    minBound: widget.minBound,
    maxBound: widget.maxBound,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!OxMotionScope.of(context).physicsEnabled && _ctrl.value < 1.0) {
      _ctrl.value = 1.0;
    }
  }

  @override
  void didUpdateWidget(OxLiquidIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((widget.targetStart - _toStart).abs() > 0.25) {
      final motion = OxMotionScope.of(context);
      final span = _currentSpan;
      _fromStart = span.start;
      _fromExtent = span.extent;
      _toStart = widget.targetStart;
      final duration = motion.liquidIndicatorDuration;
      if (!motion.physicsEnabled || duration == Duration.zero) {
        _fromStart = _toStart;
        _ctrl.value = 1.0;
      } else {
        _ctrl.duration = duration;
        _ctrl.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) => widget.builder(context, _currentSpan),
    );
  }
}

/// 液态底部/顶部导航栏单项数据。
@immutable
class OxLiquidTabItem {
  const OxLiquidTabItem({required this.label, required this.icon});

  final String label;
  final IconData icon;
}

/// 5. 液态导航栏组件（适用于底部导航与顶部 Tab 栏）。
class OxLiquidTabBar extends StatelessWidget {
  const OxLiquidTabBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    required this.backgroundColor,
    required this.borderColor,
    required this.indicatorColor,
    required this.indicatorBorderColor,
    required this.activeColor,
    required this.inactiveColor,
    this.height = 58.0,
    this.borderRadius = 18.0,
  });

  final List<OxLiquidTabItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Color backgroundColor;
  final Color borderColor;
  final Color indicatorColor;
  final Color indicatorBorderColor;
  final Color activeColor;
  final Color inactiveColor;
  final double height;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final safeIdx = selectedIndex.clamp(0, items.length - 1);
    final motion = OxMotionScope.of(context);
    const pad = 4.0;

    return Container(
      height: height,
      padding: const EdgeInsets.all(pad),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(color: borderColor),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final innerW = math.max(0.0, constraints.maxWidth);
          final slotW = innerW / items.length;
          return Stack(
            children: <Widget>[
              OxLiquidIndicator(
                targetStart: safeIdx.toDouble(),
                baseExtent: 1,
                maxBound: items.length.toDouble(),
                builder: (context, span) {
                  return PositionedDirectional(
                    start: span.start * slotW,
                    top: 0,
                    bottom: 0,
                    width: span.extent * slotW,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: indicatorColor,
                        borderRadius: BorderRadius.circular(
                          math.max(8.0, borderRadius - 4.0),
                        ),
                        border: Border.all(color: indicatorBorderColor),
                      ),
                    ),
                  );
                },
              ),
              Row(
                children: List<Widget>.generate(items.length, (i) {
                  final active = i == safeIdx;
                  final fg = active ? activeColor : inactiveColor;
                  return Expanded(
                    child: Semantics(
                      button: true,
                      selected: active,
                      label: items[i].label,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          if (i == safeIdx) return;
                          OxHaptics.trigger(
                            OxHapticKind.select,
                            enabled: motion.hapticsEnabled,
                          );
                          onSelected(i);
                        },
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            Icon(items[i].icon, size: 19, color: fg),
                            const SizedBox(height: 2),
                            Text(
                              items[i].label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight:
                                    active ? FontWeight.w600 : FontWeight.w400,
                                color: fg,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ],
          );
        },
      ),
    );
  }
}
