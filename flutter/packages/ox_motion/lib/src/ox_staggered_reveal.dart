import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

/// 标题逐行错峰升起/沉降转场控件（行间错峰约 50ms）。
///
/// 切换 [transitionKey] 时，旧标题逐行沉入基线裁切区，新标题以 50ms 节拍逐行升起，
/// 避免整块硬闪；减弱动态模式下退化为 100ms 轻柔淡入。
class OxStaggeredTitleReveal extends StatefulWidget {
  const OxStaggeredTitleReveal({
    super.key,
    required this.lines,
    required this.style,
    this.transitionKey,
    this.lineStagger = const Duration(milliseconds: 50),
    this.lineDuration = const Duration(milliseconds: 300),
    this.textAlign = TextAlign.start,
    this.lineGap = 2.0,
  });

  final List<String> lines;
  final TextStyle style;
  final Object? transitionKey;
  final Duration lineStagger;
  final Duration lineDuration;
  final TextAlign textAlign;
  final double lineGap;

  @override
  State<OxStaggeredTitleReveal> createState() => _OxStaggeredTitleRevealState();
}

class _OxStaggeredTitleRevealState extends State<OxStaggeredTitleReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  Duration _totalDuration(OxMotionConfig motion) {
    final count = widget.lines.isEmpty ? 1 : widget.lines.length;
    final totalMs =
        widget.lineDuration.inMilliseconds +
        (count - 1) * widget.lineStagger.inMilliseconds;
    return motion.scale(Duration(milliseconds: totalMs));
  }

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final motion = OxMotionScope.of(context);
      final dur = _totalDuration(motion);
      if (dur == Duration.zero) {
        _ctrl.value = 1.0;
      } else {
        _ctrl.duration = dur;
        _ctrl.forward(from: 0.0);
      }
    });
  }

  @override
  void didUpdateWidget(OxStaggeredTitleReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed =
        widget.transitionKey != oldWidget.transitionKey ||
        !_sameLines(widget.lines, oldWidget.lines);
    if (!changed) return;
    final motion = OxMotionScope.of(context);
    final dur = _totalDuration(motion);
    if (dur == Duration.zero) {
      _ctrl.value = 1.0;
    } else {
      _ctrl.duration = dur;
      _ctrl.forward(from: 0.0);
    }
  }

  bool _sameLines(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    final count = widget.lines.length;
    final totalMs =
        widget.lineDuration.inMilliseconds +
        (count > 1 ? (count - 1) * widget.lineStagger.inMilliseconds : 0);

    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: switch (widget.textAlign) {
            TextAlign.center => CrossAxisAlignment.center,
            TextAlign.right || TextAlign.end => CrossAxisAlignment.end,
            _ => CrossAxisAlignment.start,
          },
          children: <Widget>[
            for (var i = 0; i < count; i++) ...<Widget>[
              if (i > 0 && widget.lineGap > 0) SizedBox(height: widget.lineGap),
              _buildLine(i, totalMs, motion.physicsEnabled),
            ],
          ],
        );
      },
    );
  }

  Widget _buildLine(int index, int totalMs, bool physicsEnabled) {
    final double start = totalMs <= 0
        ? 0.0
        : (index * widget.lineStagger.inMilliseconds) / totalMs;
    final double end = totalMs <= 0
        ? 1.0
        : ((index * widget.lineStagger.inMilliseconds +
                    widget.lineDuration.inMilliseconds) /
                totalMs)
            .clamp(start + 0.01, 1.0);
    final raw = ((_ctrl.value - start) / (end - start)).clamp(0.0, 1.0);
    final t = Curves.easeOutCubic.transform(raw);

    return ClipRect(
      child: Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, physicsEnabled ? (1.0 - t) * 16.0 : 0.0),
          child: Text(
            widget.lines[index],
            textAlign: widget.textAlign,
            style: widget.style,
          ),
        ),
      ),
    );
  }
}

/// 等宽数值滚轮计数展示控件（适合记忆计数、天数与状态计量）。
class OxRollingCounter extends StatelessWidget {
  const OxRollingCounter({
    super.key,
    required this.value,
    required this.style,
    this.prefix = '',
    this.suffix = '',
    this.duration = const Duration(milliseconds: 360),
  });

  final int value;
  final TextStyle style;
  final String prefix;
  final String suffix;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    final effectiveDuration = motion.scale(duration);
    final tabularStyle = style.copyWith(
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );

    if (effectiveDuration == Duration.zero) {
      return Text('$prefix$value$suffix', style: tabularStyle);
    }

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: value.toDouble()),
      duration: effectiveDuration,
      curve: Curves.easeOutCubic,
      builder: (context, animated, _) {
        return Text('$prefix${animated.round()}$suffix', style: tabularStyle);
      },
    );
  }
}
