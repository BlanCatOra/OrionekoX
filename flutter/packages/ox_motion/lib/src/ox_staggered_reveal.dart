import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

/// 标题逐行升起。关闭或减少动态效果时直接显示全部文字。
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
  }

  bool _started = false;

  void _sync(OxMotionConfig motion, {required bool restart}) {
    final duration = _totalDuration(motion);
    final changed = duration != _ctrl.duration;
    _ctrl.duration = duration;
    if (duration <= Duration.zero) {
      _ctrl.value = 1;
    } else if (restart) {
      _ctrl.forward(from: 0);
    } else if (changed && _ctrl.isAnimating) {
      _ctrl.forward();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync(OxMotionScope.of(context), restart: !_started);
    _started = true;
  }

  @override
  void didUpdateWidget(OxStaggeredTitleReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    final restart =
        widget.transitionKey != oldWidget.transitionKey ||
        !_sameLines(widget.lines, oldWidget.lines);
    if (restart ||
        oldWidget.lineDuration != widget.lineDuration ||
        oldWidget.lineStagger != widget.lineStagger) {
      _sync(OxMotionScope.of(context), restart: restart);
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

    final animate =
        motion.scale(Duration(milliseconds: totalMs)) > Duration.zero;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: switch (widget.textAlign) {
        TextAlign.center => CrossAxisAlignment.center,
        TextAlign.right || TextAlign.end => CrossAxisAlignment.end,
        _ => CrossAxisAlignment.start,
      },
      children: [
        for (var i = 0; i < count; i++) ...[
          if (i > 0 && widget.lineGap > 0) SizedBox(height: widget.lineGap),
          _line(i, totalMs, animate),
        ],
      ],
    );
  }

  Widget _line(int index, int totalMs, bool animate) {
    final text = Text(
      widget.lines[index],
      textAlign: widget.textAlign,
      style: widget.style,
    );
    if (!animate) return text;
    final start = index * widget.lineStagger.inMilliseconds;
    final length = widget.lineDuration.inMilliseconds;
    return ClipRect(
      child: AnimatedBuilder(
        animation: _ctrl,
        child: text,
        builder: (_, child) {
          final elapsed = _ctrl.value * totalMs - start;
          final raw = length <= 0
              ? (elapsed >= 0 ? 1.0 : 0.0)
              : (elapsed / length).clamp(0.0, 1.0);
          final t = Curves.easeOutCubic.transform(raw);
          return Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset(0, (1.0 - t) * 16),
              child: child,
            ),
          );
        },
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
