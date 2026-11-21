import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

/// 统一骨架占位条（800ms linear 循环；减弱动态模式下保留加载动画反馈）。
class OxSkeletonBox extends StatefulWidget {
  const OxSkeletonBox({
    super.key,
    this.width = double.infinity,
    this.height = 14,
  });

  final double width;
  final double height;

  @override
  State<OxSkeletonBox> createState() => _OxSkeletonBoxState();
}

class _OxSkeletonBoxState extends State<OxSkeletonBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: OxMotionSpec.loadingCycleDuration,
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final motion = OxMotionScope.of(context);
    final cycle = motion.loadingCycleDuration;

    if (cycle == Duration.zero) {
      if (_controller.isAnimating) _controller.stop();
      return Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: c.surfaceSubtle,
          borderRadius: t.radius.chipBorderRadius,
        ),
      );
    }

    if (_controller.duration != cycle) {
      _controller.duration = cycle;
    }
    if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final color = Color.lerp(
          c.surfaceSubtle,
          c.borderDefault,
          OxMotionSpec.loadingCycleCurve.transform(_controller.value),
        )!;
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: color,
            borderRadius: t.radius.chipBorderRadius,
          ),
        );
      },
    );
  }
}

class OxSkeletonCard extends StatelessWidget {
  const OxSkeletonCard({super.key});

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return Container(
      padding: EdgeInsets.all(sp.cardPadding),
      decoration: BoxDecoration(
        color: t.colors.surface,
        borderRadius: t.radius.cardBorderRadius,
        border: Border.all(
          color: t.colors.borderDefault,
          width: t.components.borderThin,
        ),
      ),
      child: OxSkeletonShimmer(
        baseColor: t.colors.surfaceSubtle,
        highlightColor: t.colors.rimHighlight.withValues(
          alpha: t.brightness == Brightness.dark ? 0.24 : 0.65,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const OxSkeletonBox(width: 140, height: 14),
            SizedBox(height: sp.sm),
            const OxSkeletonBox(height: 12),
            SizedBox(height: sp.xs + 2),
            const OxSkeletonBox(width: 210, height: 12),
          ],
        ),
      ),
    );
  }
}
