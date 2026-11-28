import 'package:flutter/widgets.dart';

import 'ox_animated_size.dart';
import 'ox_motion_spec.dart';

/// 在同一位置交接状态文案，朗读时只保留当前内容。
class OxInlineTextMorph extends StatelessWidget {
  const OxInlineTextMorph({
    super.key,
    required this.text,
    this.style,
    this.maxLines = 1,
    this.animated = true,
  });

  final String text;
  final TextStyle? style;
  final int? maxLines;
  final bool animated;

  @override
  Widget build(BuildContext context) {
    final label = Text(
      text,
      key: ValueKey<String>(text),
      style: style,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
    );
    const interval = Duration(milliseconds: 200);
    final duration = OxMotionScope.of(context).scale(interval);
    if (!animated ||
        !TickerMode.valuesOf(context).enabled ||
        duration == Duration.zero) {
      return label;
    }
    const alignment = AlignmentDirectional.centerStart;
    return OxAnimatedSize(
      duration: interval,
      alignment: alignment,
      curve: OxMotionSpec.enterCurve,
      child: ClipRect(
        child: AnimatedSwitcher(
          duration: duration,
          switchInCurve: OxMotionSpec.enterCurve,
          switchOutCurve: OxMotionSpec.exitCurve,
          layoutBuilder: (current, previous) => Stack(
            alignment: alignment,
            children: [
              for (final child in previous)
                Positioned.fill(
                  child: Align(
                    alignment: alignment,
                    child: ExcludeSemantics(child: child),
                  ),
                ),
              ?current,
            ],
          ),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            alwaysIncludeSemantics: true,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.18),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
          child: label,
        ),
      ),
    );
  }
}
