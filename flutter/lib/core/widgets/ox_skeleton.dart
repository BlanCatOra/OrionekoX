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

/// 无确定进度的等待反馈。
class OxLoadingTrack extends StatelessWidget {
  const OxLoadingTrack({super.key, this.label, this.enabled = true});

  final String? label;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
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
            height: 6,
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
