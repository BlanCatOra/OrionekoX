import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

/// 进度即底色的卡片容器（无额外进度条，进度值由左至右以柔光底色平滑推进）。
///
/// 当 [progress] 触及 `1.0` 时，卡片边缘触发一次克制的完成光泽脉冲。
class OxFillProgressCard extends StatefulWidget {
  const OxFillProgressCard({
    super.key,
    required this.progress,
    required this.child,
    required this.backgroundColor,
    required this.fillColor,
    required this.borderColor,
    this.borderRadius = const BorderRadius.all(Radius.circular(14)),
    this.padding = const EdgeInsets.all(14),
    this.onTap,
  });

  final double progress;
  final Widget child;
  final Color backgroundColor;
  final Color fillColor;
  final Color borderColor;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  State<OxFillProgressCard> createState() => _OxFillProgressCardState();
}

class _OxFillProgressCardState extends State<OxFillProgressCard>
    with TickerProviderStateMixin {
  late final AnimationController _fillCtrl;
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _fillCtrl = AnimationController.unbounded(
      vsync: this,
      value: widget.progress.clamp(0.0, 1.0),
    );
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
  }

  @override
  void didUpdateWidget(OxFillProgressCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    final prev = oldWidget.progress.clamp(0.0, 1.0);
    final next = widget.progress.clamp(0.0, 1.0);
    if ((next - prev).abs() < 0.001) return;
    final motion = OxMotionScope.of(context);
    if (!motion.physicsEnabled) {
      _fillCtrl.value = next;
      return;
    }
    _fillCtrl.animateWith(
      SpringSimulation(OxMotionSpec.gentleSpring, _fillCtrl.value, next, 0.8),
    );
    if (prev < 0.999 && next >= 0.999) {
      OxHaptics.trigger(OxHapticKind.success, enabled: motion.hapticsEnabled);
      _pulseCtrl.duration = motion.scale(const Duration(milliseconds: 520));
      _pulseCtrl.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _fillCtrl.dispose();
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final content = ClipRRect(
      borderRadius: widget.borderRadius,
      child: AnimatedBuilder(
        animation: Listenable.merge(<Listenable>[_fillCtrl, _pulseCtrl]),
        builder: (context, child) {
          final p = _fillCtrl.value.clamp(0.0, 1.0);
          final pulse = math.sin(_pulseCtrl.value * math.pi).clamp(0.0, 1.0);
          return Container(
            decoration: BoxDecoration(
              color: widget.backgroundColor,
              borderRadius: widget.borderRadius,
              border: Border.all(
                color: Color.lerp(widget.borderColor, widget.fillColor, pulse * 0.45) ??
                    widget.borderColor,
                width: 1.0,
              ),
            ),
            child: Stack(
              children: <Widget>[
                if (p > 0.001)
                  Positioned.fill(
                    child: FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: p,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: widget.fillColor.withValues(
                            alpha: (widget.fillColor.a + pulse * 0.14)
                                .clamp(0.0, 1.0),
                          ),
                        ),
                      ),
                    ),
                  ),
                Padding(padding: widget.padding, child: child),
              ],
            ),
          );
        },
        child: widget.child,
      ),
    );

    if (widget.onTap == null) return content;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      child: content,
    );
  }
}

/// 底部抽屉式组件托盘：主卡片位置保持不动，点击下方托盘边缘顺滑抽出明细。
class OxExpandableTrayCard extends StatelessWidget {
  const OxExpandableTrayCard({
    super.key,
    required this.headerCard,
    required this.trayLabel,
    required this.trayBody,
    required this.expanded,
    required this.onToggle,
    required this.trayColor,
    required this.borderColor,
    this.borderRadius = const BorderRadius.all(Radius.circular(14)),
    this.trayLabelStyle,
    this.trailingIcon,
    this.unifiedShell = false,
    this.headerColor,
    this.boxShadow,
    this.trayLabelAlignment = MainAxisAlignment.center,
    this.dividerColor,
  });

  final Widget headerCard;
  final String trayLabel;
  final Widget trayBody;
  final bool expanded;
  final VoidCallback onToggle;
  final Color trayColor;
  final Color borderColor;
  final BorderRadius borderRadius;
  final TextStyle? trayLabelStyle;
  final Widget? trailingIcon;
  final bool unifiedShell;
  final Color? headerColor;
  final List<BoxShadow>? boxShadow;
  final MainAxisAlignment trayLabelAlignment;
  final Color? dividerColor;

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    final traySection = DecoratedBox(
      decoration: BoxDecoration(
        color: trayColor,
        borderRadius: unifiedShell
            ? BorderRadius.zero
            : BorderRadius.vertical(bottom: borderRadius.bottomLeft),
        border: unifiedShell
            ? Border(
                top: BorderSide(
                  color: dividerColor ?? borderColor,
                  width: 0.75,
                ),
              )
            : Border(
                left: BorderSide(color: borderColor, width: 1.0),
                right: BorderSide(color: borderColor, width: 1.0),
                bottom: BorderSide(color: borderColor, width: 1.0),
              ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (motion.expandDuration == Duration.zero)
            expanded
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                    child: trayBody,
                  )
                : const SizedBox.shrink()
          else
            AnimatedSize(
              duration: motion.expandDuration,
              curve: OxMotionSpec.expandCollapseCurve,
              alignment: Alignment.topCenter,
              child: expanded
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                      child: trayBody,
                    )
                  : const SizedBox.shrink(),
            ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              OxHaptics.trigger(
                OxHapticKind.select,
                enabled: motion.hapticsEnabled,
              );
              onToggle();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 9.5,
              ),
              child: Row(
                mainAxisAlignment: trayLabelAlignment,
                children: <Widget>[
                  Text(trayLabel, style: trayLabelStyle),
                  if (trailingIcon != null) ...<Widget>[
                    const SizedBox(width: 4),
                    AnimatedRotation(
                      turns: expanded ? 0.5 : 0.0,
                      duration: motion.microDuration,
                      curve: OxMotionSpec.microCurve,
                      child: trailingIcon!,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );

    if (unifiedShell) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: headerColor ?? trayColor,
          borderRadius: borderRadius,
          border: Border.all(color: borderColor, width: 1.0),
          boxShadow: boxShadow,
        ),
        child: ClipRRect(
          borderRadius: borderRadius,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              headerCard,
              traySection,
            ],
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        headerCard,
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: traySection,
        ),
      ],
    );
  }
}

/// 跟手波浪放大的连续图标排（手指左右划过时按高斯曲线连续缩放并上抬避开指肚）。
class OxMagnifyDock extends StatefulWidget {
  const OxMagnifyDock({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    required this.onSelect,
    this.itemExtent = 54.0,
    this.maxScale = 1.38,
    this.maxLift = 9.0,
    this.sigmaItems = 1.15,
  });

  final int itemCount;
  final Widget Function(BuildContext context, int index, double prominence)
      itemBuilder;
  final ValueChanged<int> onSelect;
  final double itemExtent;
  final double maxScale;
  final double maxLift;
  final double sigmaItems;

  @override
  State<OxMagnifyDock> createState() => _OxMagnifyDockState();
}

class _OxMagnifyDockState extends State<OxMagnifyDock> {
  double? _pointerX;
  int? _focusedIndex;

  void _updatePointer(double localX, double totalWidth) {
    if (widget.itemCount <= 0 || totalWidth <= 0) return;
    final slotW = totalWidth / widget.itemCount;
    final idx = (localX / slotW).floor().clamp(0, widget.itemCount - 1);
    if (idx != _focusedIndex) {
      final motion = OxMotionScope.of(context);
      OxHaptics.trigger(OxHapticKind.select, enabled: motion.hapticsEnabled);
    }
    setState(() {
      _pointerX = localX.clamp(0.0, totalWidth);
      _focusedIndex = idx;
    });
  }

  void _releasePointer({required bool commit}) {
    final target = _focusedIndex;
    setState(() {
      _pointerX = null;
      _focusedIndex = null;
    });
    if (commit && target != null) {
      widget.onSelect(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : widget.itemCount * widget.itemExtent;
        final slotW = widget.itemCount > 0 ? width / widget.itemCount : width;

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (d) => _updatePointer(d.localPosition.dx, width),
          onHorizontalDragUpdate: (d) =>
              _updatePointer(d.localPosition.dx, width),
          onHorizontalDragEnd: (_) => _releasePointer(commit: true),
          onHorizontalDragCancel: () => _releasePointer(commit: false),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: List<Widget>.generate(widget.itemCount, (i) {
              double prominence = 0.0;
              if (motion.physicsEnabled && _pointerX != null && slotW > 0) {
                final center = (i + 0.5) * slotW;
                final distSlots = (_pointerX! - center) / slotW;
                prominence = math.exp(
                  -(distSlots * distSlots) /
                      (2.0 * widget.sigmaItems * widget.sigmaItems),
                );
              }
              final scale = 1.0 + (widget.maxScale - 1.0) * prominence;
              final dy = -widget.maxLift * prominence;

              return Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => widget.onSelect(i),
                  child: AnimatedContainer(
                    duration: _pointerX == null
                        ? motion.microDuration
                        : Duration.zero,
                    curve: OxMotionSpec.microCurve,
                    alignment: Alignment.center,
                    transformAlignment: Alignment.bottomCenter,
                    transform: Matrix4.identity()
                      ..translateByDouble(0.0, dy, 0.0, 1.0)
                      ..scaleByDouble(scale, scale, 1.0, 1.0),
                    child: widget.itemBuilder(context, i, prominence),
                  ),
                ),
              );
            }),
          ),
        );
      },
    );
  }
}

/// 滚动自适应收起的悬浮新建按钮（下滚缩成圆形图标，上滚平顺展开文案）。
class OxScrollCollapseFab extends StatelessWidget {
  const OxScrollCollapseFab({
    super.key,
    required this.expanded,
    required this.icon,
    required this.label,
    required this.onTap,
    required this.backgroundColor,
    required this.foregroundColor,
    this.borderColor,
    this.shadowColor = const Color(0x24000000),
    this.height = 48.0,
  });

  final bool expanded;
  final Widget icon;
  final String label;
  final VoidCallback onTap;
  final Color backgroundColor;
  final Color foregroundColor;
  final Color? borderColor;
  final Color shadowColor;
  final double height;

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          OxHaptics.trigger(OxHapticKind.tap, enabled: motion.hapticsEnabled);
          onTap();
        },
        child: AnimatedContainer(
          duration: motion.expandDuration,
          curve: OxMotionSpec.expandCollapseCurve,
          height: height,
          padding: EdgeInsets.symmetric(horizontal: expanded ? 18 : 14),
          decoration: BoxDecoration(
            color: backgroundColor,
            borderRadius: BorderRadius.circular(999),
            border: borderColor == null
                ? null
                : Border.all(color: borderColor!, width: 0.9),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: shadowColor,
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              icon,
              ClipRect(
                child: motion.expandDuration == Duration.zero
                    ? (expanded
                        ? Padding(
                            padding: const EdgeInsets.only(left: 7),
                            child: Text(
                              label,
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 14.0,
                                fontWeight: FontWeight.w600,
                                color: foregroundColor,
                                height: 1.2,
                              ),
                            ),
                          )
                        : const SizedBox.shrink())
                    : AnimatedSize(
                        duration: motion.expandDuration,
                        curve: OxMotionSpec.expandCollapseCurve,
                        child: expanded
                            ? Padding(
                                padding: const EdgeInsets.only(left: 7),
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: 14.0,
                                    fontWeight: FontWeight.w600,
                                    color: foregroundColor,
                                    height: 1.2,
                                  ),
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 可跟手拖动的声波进度条（已走过波形高亮，按住拖动实时校准进度）。
class OxWaveformScrubBar extends StatefulWidget {
  const OxWaveformScrubBar({
    super.key,
    required this.amplitudes,
    required this.progress,
    required this.activeColor,
    required this.inactiveColor,
    this.onChanged,
    this.height = 36.0,
    this.groupCount = 1,
  });

  final List<double> amplitudes;
  final double progress;
  final Color activeColor;
  final Color inactiveColor;
  final ValueChanged<double>? onChanged;
  final double height;

  /// 可选波簇分段数（如 3 表示按 3 轮对话切分波簇，簇间留出呼吸间距与细分隔刻度）。
  final int groupCount;

  @override
  State<OxWaveformScrubBar> createState() => _OxWaveformScrubBarState();
}

class _OxWaveformScrubBarState extends State<OxWaveformScrubBar> {
  int _lastTickBucket = -1;

  void _scrub(double localX, double width) {
    if (width <= 0 || widget.onChanged == null) return;
    final p = (localX / width).clamp(0.0, 1.0);
    final bucket = (p * 12).round();
    if (bucket != _lastTickBucket) {
      _lastTickBucket = bucket;
      final motion = OxMotionScope.of(context);
      OxHaptics.trigger(OxHapticKind.select, enabled: motion.hapticsEnabled);
    }
    widget.onChanged!(p);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth.isFinite ? constraints.maxWidth : 240.0;
        final touchH = math.max(44.0, widget.height);
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => _scrub(d.localPosition.dx, w),
          onHorizontalDragUpdate: (d) => _scrub(d.localPosition.dx, w),
          child: SizedBox(
            width: w,
            height: touchH,
            child: Center(
              child: SizedBox(
                width: w,
                height: widget.height,
                child: RepaintBoundary(
                  child: CustomPaint(
                    painter: _WaveformBarsPainter(
                      amplitudes: widget.amplitudes,
                      progress: widget.progress.clamp(0.0, 1.0),
                      activeColor: widget.activeColor,
                      inactiveColor: widget.inactiveColor,
                      groupCount: widget.groupCount,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _WaveformBarsPainter extends CustomPainter {
  const _WaveformBarsPainter({
    required this.amplitudes,
    required this.progress,
    required this.activeColor,
    required this.inactiveColor,
    this.groupCount = 1,
  });

  final List<double> amplitudes;
  final double progress;
  final Color activeColor;
  final Color inactiveColor;
  final int groupCount;

  @override
  void paint(Canvas canvas, Size size) {
    final count = amplitudes.length;
    if (count == 0) return;
    final groups = groupCount.clamp(1, math.max(1, count ~/ 3));
    final double gapW = groups > 1 ? 10.0 : 0.0;
    final double totalGapW = gapW * (groups - 1);
    final double usableW = math.max(1.0, size.width - totalGapW);
    final double step = usableW / count;
    final double barW = math.max(1.8, step * 0.50);
    final double midY = size.height / 2;
    final activePaint = Paint()
      ..color = activeColor
      ..strokeCap = StrokeCap.round
      ..strokeWidth = barW;
    final inactivePaint = Paint()
      ..color = inactiveColor
      ..strokeCap = StrokeCap.round
      ..strokeWidth = barW;

    // 轨道中轴细线（让右半段未播区域结构完整可读）
    canvas.drawLine(
      Offset(0, midY),
      Offset(size.width, midY),
      Paint()
        ..color = inactiveColor.withValues(alpha: 0.45)
        ..strokeWidth = 1.0,
    );

    double xForIndex(int idx) {
      final groupIdx = groups <= 1
          ? 0
          : ((idx * groups) ~/ count).clamp(0, groups - 1);
      return groupIdx * gapW + (idx + 0.5) * step;
    }

    // 分簇间隔刻度线
    if (groups > 1) {
      final dividerPaint = Paint()
        ..color = inactiveColor.withValues(alpha: 0.55)
        ..strokeWidth = 0.85;
      for (var g = 1; g < groups; g++) {
        final firstInGroup = (g * count + groups - 1) ~/ groups;
        final prevX = xForIndex(math.max(0, firstInGroup - 1));
        final nextX = xForIndex(math.min(count - 1, firstInGroup));
        final divX = (prevX + nextX) * 0.5;
        canvas.drawLine(
          Offset(divX, midY - size.height * 0.28),
          Offset(divX, midY + size.height * 0.28),
          dividerPaint,
        );
      }
    }

    final activeCount = (progress * count).round().clamp(0, count);
    final double cursorX = activeCount <= 0
        ? 3.0
        : (activeCount >= count
            ? size.width - 3.0
            : ((xForIndex(activeCount - 1) + xForIndex(activeCount)) * 0.5)
                .clamp(3.0, size.width - 3.0));

    for (var i = 0; i < count; i++) {
      final x = xForIndex(i);
      final amp = amplitudes[i].clamp(0.16, 1.0);
      final halfH = (size.height * 0.36) * amp;
      canvas.drawLine(
        Offset(x, midY - halfH),
        Offset(x, midY + halfH),
        i < activeCount ? activePaint : inactivePaint,
      );
    }

    // 独立贯通式播放头指针 + 醒目圆形拖拽滑块（明确可横向拖拽暗示）
    final isLightInk = activeColor.computeLuminance() > 0.5;
    final haloColor = isLightInk
        ? const Color(0xFF0E131D)
        : const Color(0xFFFFFFFF);
    canvas.drawLine(
      Offset(cursorX, 5.5),
      Offset(cursorX, size.height - 1.0),
      Paint()
        ..color = activeColor
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );
    // 滑块柔和投影 + 描边光环 + 实心握柄圆点
    canvas.drawCircle(
      Offset(cursorX, 5.5),
      6.6,
      Paint()..color = haloColor.withValues(alpha: 0.92),
    );
    canvas.drawCircle(
      Offset(cursorX, 5.5),
      4.8,
      Paint()..color = activeColor,
    );
    canvas.drawCircle(
      Offset(cursorX, 5.5),
      1.6,
      Paint()..color = haloColor,
    );
  }

  @override
  bool shouldRepaint(_WaveformBarsPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.inactiveColor != inactiveColor ||
      oldDelegate.amplitudes != amplitudes;
}
