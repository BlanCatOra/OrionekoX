import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'ox_glass_surface.dart';

/// 浮空毛玻璃停靠坞容器：用于终端快捷键栏、底部工具条与悬浮操作胶囊。
///
/// 在启用毛玻璃时提供实时背景高斯模糊、顶部 1px 镜面高光边与柔和投影；
/// 当性能降级或单测关闭 [oxGlassEnabled] 时自动回退为高对比半透明面板。
class OxFloatingDock extends StatelessWidget {
  const OxFloatingDock({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(4),
    this.borderRadius = const BorderRadius.all(Radius.circular(14)),
    this.backgroundColor = const Color(0xC21C1D1C),
    this.borderColor = const Color(0x26FFFFFF),
    this.topHighlightColor = const Color(0x24FFFFFF),
    this.blurSigma = 10.0,
    this.shadows = const <BoxShadow>[
      BoxShadow(
        color: Color(0x78000000),
        blurRadius: 24,
        offset: Offset(0, 8),
      ),
    ],
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final BorderRadius borderRadius;
  final Color backgroundColor;
  final Color borderColor;
  final Color topHighlightColor;
  final double blurSigma;
  final List<BoxShadow> shadows;

  @override
  Widget build(BuildContext context) {
    final panel = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: OxGlassScope.fallbackColor(context, backgroundColor),
        borderRadius: borderRadius,
        border: Border.all(color: borderColor, width: 0.9),
      ),
      child: child,
    );

    final withTopRim = Stack(
      children: <Widget>[
        panel,
        Positioned(
          top: 0.5,
          left: borderRadius.topLeft.x * 0.6,
          right: borderRadius.topRight.x * 0.6,
          child: IgnorePointer(
            child: Container(
              height: 0.9,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: <Color>[
                    topHighlightColor.withValues(alpha: 0.0),
                    topHighlightColor,
                    topHighlightColor.withValues(alpha: 0.0),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: shadows,
      ),
      child: OxGlassScope.allowsBlur(context) && blurSigma > 0
          ? ClipRRect(
              borderRadius: borderRadius,
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(
                  sigmaX: blurSigma,
                  sigmaY: blurSigma,
                ),
                child: withTopRim,
              ),
            )
          : ClipRRect(
              borderRadius: borderRadius,
              child: withTopRim,
            ),
    );
  }
}
