import 'package:flutter/widgets.dart';

import 'ox_motion_spec.dart';

/// 显示图片占位，首帧解码后沿纵向以软边显露画面。
///
/// 从 [Image.frameBuilder] 传入帧序号和同步读取标记。缓存命中和减少动态时
/// 直接显示图片，动态图像的后续帧延续同一次呈现。
class OxImageReveal extends StatefulWidget {
  const OxImageReveal({
    super.key,
    required this.frame,
    required this.wasSynchronouslyLoaded,
    required this.placeholder,
    required this.child,
    this.enabled = true,
    this.builder,
  });

  final int? frame;
  final bool wasSynchronouslyLoaded;
  final Widget placeholder;
  final Widget child;
  final bool enabled;

  /// 为占位、显露过程和最终画面提供共同的布局。第二个参数表示画面已完整呈现。
  final Widget Function(BuildContext, bool, Widget)? builder;

  @override
  State<OxImageReveal> createState() => _OxImageRevealState();
}

class _OxImageRevealState extends State<OxImageReveal>
    with SingleTickerProviderStateMixin {
  late final _progress = AnimationController(vsync: this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant OxImageReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final motion = OxMotionScope.of(context);
    final visible = TickerMode.valuesOf(context).enabled;
    if (widget.frame == null) {
      if (_progress.isAnimating || _progress.value != 0) _progress.reset();
      return;
    }
    final duration = motion.scale(OxMotionSpec.enterDuration);
    if (_progress.isCompleted) return;
    if (!widget.enabled ||
        !visible ||
        widget.wasSynchronouslyLoaded ||
        duration <= Duration.zero) {
      _progress.value = 1;
    } else if (!_progress.isAnimating) {
      _progress.duration = duration;
      _progress.forward();
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final wrap = widget.builder;
    if (widget.frame == null) {
      return wrap?.call(context, false, widget.placeholder) ??
          widget.placeholder;
    }
    return AnimatedBuilder(
      animation: _progress,
      child: widget.child,
      builder: (context, image) {
        final decoded = image!;
        if (_progress.isCompleted) {
          return wrap?.call(context, true, decoded) ?? decoded;
        }
        final fraction = OxMotionSpec.enterCurve.transform(_progress.value);
        final edge = -1.36 + 2.36 * fraction;
        final reveal = Stack(
          fit: StackFit.passthrough,
          alignment: Alignment.topLeft,
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: TickerMode(enabled: false, child: widget.placeholder),
                ),
              ),
            ),
            ExcludeFocus(
              child: ExcludeSemantics(
                child: IgnorePointer(
                  child: ShaderMask(
                    blendMode: BlendMode.dstIn,
                    shaderCallback: (bounds) => LinearGradient(
                      begin: Alignment(0, edge),
                      end: Alignment(0, edge + 0.36),
                      colors: const [Color(0xFFFFFFFF), Color(0x00FFFFFF)],
                    ).createShader(bounds),
                    child: decoded,
                  ),
                ),
              ),
            ),
          ],
        );
        return wrap?.call(context, false, reveal) ?? reveal;
      },
    );
  }
}
