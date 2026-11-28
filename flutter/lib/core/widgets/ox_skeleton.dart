import 'dart:ui' show SemanticsRole;

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

/// 圆角占位条，可用 [OxSkeletonShimmer] 为一组占位条添加同一束扫光。
class OxSkeletonBox extends StatelessWidget {
  const OxSkeletonBox({
    super.key,
    this.width = double.infinity,
    this.height = 14,
  });

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: t.colors.surfaceMuted,
        borderRadius: t.radius.chipBorderRadius,
      ),
    );
  }
}

/// 等待首段内容时显示的三行占位。
class OxSkeletonText extends StatelessWidget {
  const OxSkeletonText({super.key});

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    return ExcludeSemantics(
      child: OxSkeletonShimmer(
        baseColor: c.surfaceMuted,
        highlightColor: c.rimHighlight.withValues(
          alpha: t.brightness == Brightness.dark ? 0.24 : 0.58,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const FractionallySizedBox(
              widthFactor: 0.44,
              child: OxSkeletonBox(height: 14),
            ),
            SizedBox(height: t.spacing.md),
            const OxSkeletonBox(height: 11),
            SizedBox(height: t.spacing.sm),
            const FractionallySizedBox(
              widthFactor: 0.67,
              child: OxSkeletonBox(height: 11),
            ),
          ],
        ),
      ),
    );
  }
}

/// 在图片的目标画幅中绘制点阵和扫光。
class OxImageSkeleton extends StatelessWidget {
  const OxImageSkeleton({
    super.key,
    this.enabled = true,
    this.outlineRadius,
    this.icon,
  });

  final bool enabled;
  final BorderRadius? outlineRadius;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final light = t.brightness == Brightness.light;
    final radius = outlineRadius;
    return ExcludeSemantics(
      child: Stack(
        fit: StackFit.expand,
        children: [
          OxSkeletonShimmer(
            enabled: enabled,
            period: const Duration(milliseconds: 2250),
            baseColor: c.surfaceMuted,
            highlightColor: (light ? c.surfaceElevated : c.contentPrimary)
                .withValues(alpha: light ? 0.56 : 0.14),
            outline: radius == null
                ? null
                : (
                    radius: radius,
                    color: c.brandPrimary.withValues(
                      alpha: light ? 0.52 : 0.62,
                    ),
                    width: t.components.borderThin + 0.5,
                  ),
            child: ColoredBox(
              color: c.surfaceMuted,
              child: OxDotGrid(
                color: c.inkMuted.withValues(alpha: light ? 0.24 : 0.34),
              ),
            ),
          ),
          if (icon case final glyph?)
            Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: c.surfaceElevated.withValues(alpha: 0.84),
                  borderRadius: t.radius.controlBorderRadius,
                  border: Border.all(color: c.borderSubtle),
                ),
                child: Padding(
                  padding: EdgeInsets.all(t.spacing.sm + 2),
                  child: Icon(glyph, color: c.inkMuted, size: 25),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 以共用轨道显示等待状态和实际进度。
class OxLoadingTrack extends StatelessWidget {
  const OxLoadingTrack({
    super.key,
    this.label,
    this.progress,
    this.height = 6,
    this.enabled = true,
  });

  final String? label;
  final double? progress;
  final double height;

  /// 是否播放轨道动效。
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final value = progress;
    if (value != null && value.isFinite) {
      final fraction = value.clamp(0.0, 1.0);
      return Semantics(
        label: label,
        value: '${(fraction * 100).round()}',
        minValue: '0',
        maxValue: '100',
        role: SemanticsRole.progressBar,
        child: OxSpringProgressBar(
          value: fraction,
          height: height,
          trackColor: c.surfaceMuted,
          fillColor: c.accent,
          borderRadius: t.radius.chipBorderRadius.topLeft.x,
          animated: enabled,
        ),
      );
    }
    final base = Color.alphaBlend(
      c.accent.withValues(alpha: 0.10),
      c.surfaceMuted,
    );
    return Semantics(
      label: label,
      role: SemanticsRole.loadingSpinner,
      child: ClipRRect(
        borderRadius: t.radius.chipBorderRadius,
        child: OxSkeletonShimmer(
          enabled: enabled,
          baseColor: base,
          highlightColor: c.accent.withValues(alpha: 0.50),
          child: SizedBox(
            height: height,
            width: double.infinity,
            child: ColoredBox(color: base),
          ),
        ),
      ),
    );
  }
}

class OxSkeletonCard extends StatelessWidget {
  const OxSkeletonCard({super.key});

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return Container(
      padding: EdgeInsets.all(t.spacing.cardPadding),
      decoration: BoxDecoration(
        color: t.colors.surface,
        borderRadius: t.radius.cardBorderRadius,
        border: Border.all(
          color: t.colors.borderDefault,
          width: t.components.borderThin,
        ),
      ),
      child: const OxSkeletonText(),
    );
  }
}
