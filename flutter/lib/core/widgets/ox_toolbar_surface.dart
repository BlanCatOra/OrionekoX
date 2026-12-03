import 'package:flutter/rendering.dart' show ImageFilterConfig;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_image_tint.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_v4_effects.dart';
import 'package:ox_glass/ox_glass.dart' show OxGlassScope;

/// 内容滚入顶栏时，在顶栏范围内采样背景，标题和按钮在前景绘制。
class OxToolbarSurface extends StatelessWidget {
  const OxToolbarSurface({
    super.key,
    required this.scrolledUnder,
    required this.child,
    this.dividerVisibility,
  });

  final bool scrolledUnder;
  final Widget child;

  /// 标题经过顶栏底边时，分隔线按滚动进度显现。
  final double? dividerVisibility;

  @override
  Widget build(BuildContext context) {
    final theme = OxThemeScope.of(context);
    final colors = theme.colors;
    final motion = OxMotionScope.of(context);
    final blur = theme.glass.blurSigma.clamp(0.0, 18.0);
    final opaque =
        blur == 0 ||
        !OxGlassScope.allowsBlur(context) ||
        MediaQuery.highContrastOf(context);
    final showSurface =
        scrolledUnder || OxGlobalWallpaperScope.showsPhoto(context);
    final alpha = opaque
        ? 1.0
        : showSurface
        ? (theme.brightness == Brightness.dark ? 0.82 : 0.85)
        : 0.0;
    final canvas = OxImageTint.surface(
      context,
      colors.canvas,
      ink: colors.contentOnCanvas,
      opacity: alpha,
    );

    final edgeAlpha = scrolledUnder ? (opaque ? 0.65 : 0.48) : 0.0;
    final visibility = dividerVisibility?.clamp(0.0, 1.0);
    return Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: ClipRect(
              child: BackdropFilter(
                enabled: scrolledUnder && !opaque,
                filterConfig: ImageFilterConfig.blur(
                  sigmaX: blur,
                  sigmaY: blur,
                  bounded: true,
                ),
                child: AnimatedContainer(
                  duration: motion.microDuration,
                  curve: OxMotionSpec.standardCurve,
                  decoration: BoxDecoration(
                    color: canvas.withValues(alpha: alpha),
                    border: visibility != null
                        ? null
                        : Border(
                            bottom: BorderSide(
                              width: theme.components.borderThin,
                              color: colors.borderDefault.withValues(
                                alpha: edgeAlpha,
                              ),
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (visibility != null && visibility > 0 && edgeAlpha > 0)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: theme.components.borderThin,
            child: IgnorePointer(
              child: ColoredBox(
                color: colors.borderDefault.withValues(
                  alpha: edgeAlpha * visibility,
                ),
              ),
            ),
          ),
        child,
      ],
    );
  }
}
