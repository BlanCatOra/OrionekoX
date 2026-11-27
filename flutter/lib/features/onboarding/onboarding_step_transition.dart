import 'package:flutter/widgets.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

/// 引导仅保留当前步骤，切换过程中表单、焦点和语义树都属于这一页。
class OnboardingStepTransition extends StatefulWidget {
  const OnboardingStepTransition({
    super.key,
    required this.step,
    required this.child,
    this.onBack,
  });

  final int step;
  final Widget child;
  final VoidCallback? onBack;

  @override
  State<OnboardingStepTransition> createState() =>
      _OnboardingStepTransitionState();
}

class _OnboardingStepTransitionState extends State<OnboardingStepTransition>
    with TickerProviderStateMixin {
  late final _entry = AnimationController(vsync: this, value: 1);
  late final _back = AnimationController(vsync: this, value: 1);
  late final _animation = Listenable.merge([_entry, _back]);
  double _direction = 1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!OxMotionScope.of(context).physicsEnabled) _entry.value = 1;
  }

  @override
  void didUpdateWidget(OnboardingStepTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.step == oldWidget.step) return;
    _direction = widget.step > oldWidget.step ? 1 : -1;
    _back.value = 1;
    final motion = OxMotionScope.of(context);
    if (!motion.physicsEnabled) {
      _entry.value = 1;
      return;
    }
    _entry.duration = motion.pageTransitionDuration;
    _entry.forward(from: 0);
  }

  @override
  void dispose() {
    _entry.dispose();
    _back.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled = OxMotionScope.of(context).physicsEnabled;
    final leading = Directionality.of(context) == TextDirection.rtl
        ? -1.0
        : 1.0;
    final content = ClipRect(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final distance = (constraints.maxWidth * 0.08).clamp(0.0, 32.0);
          return AnimatedBuilder(
            animation: _animation,
            child: KeyedSubtree(
              key: ValueKey(widget.step),
              child: widget.child,
            ),
            builder: (context, child) {
              final entry = enabled
                  ? 1 - OxMotionSpec.standardCurve.transform(_entry.value)
                  : 0.0;
              final drag = enabled ? 1 - _back.value : 0.0;
              return Transform.translate(
                offset: Offset(
                  leading * _direction * entry * distance + drag * distance * 2,
                  0,
                ),
                child: Opacity(
                  opacity: 1 - 0.25 * entry,
                  alwaysIncludeSemantics: true,
                  child: child,
                ),
              );
            },
          );
        },
      ),
    );
    final onBack = widget.onBack;
    return onBack == null
        ? content
        : OxSwipeBackGestureDetector(
            controller: _back,
            onCommitPop: onBack,
            onStartGesture: () => _entry.value = 1,
            child: content,
          );
  }
}
