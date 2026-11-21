import 'package:flutter/widgets.dart';

import 'ox_material_craft.dart';

/// 自适应材质卡片外壳。
///
/// 统一纸墨、深色玻璃、终端与星仪素纸四套主题的卡片边界工艺：
/// 顶部 1px 光学高光檐线、克制单层阴影、可选细微纸面纹理，并提供同心圆角推导。
class OxAdaptiveCardShell extends StatelessWidget {
  const OxAdaptiveCardShell({
    super.key,
    required this.child,
    required this.backgroundColor,
    required this.borderColor,
    this.rimHighlightColor,
    this.shadowColor,
    this.outerRadius = 16.0,
    this.padding = const EdgeInsets.all(14),
    this.paperNoiseOpacity = 0.0,
    this.paperGrainColor = const Color(0xFF1A1815),
    this.borderWidth = 1.0,
  });

  final Widget child;
  final Color backgroundColor;
  final Color borderColor;
  final Color? rimHighlightColor;
  final Color? shadowColor;
  final double outerRadius;
  final EdgeInsetsGeometry padding;
  final double paperNoiseOpacity;
  final Color paperGrainColor;
  final double borderWidth;

  /// 根据外部圆角与内边距推导严格同心的内部子容器圆角。
  BorderRadius innerRadiusFor(double inset, {double minRadius = 4.0}) {
    return OxConcentricRadius.circular(
      outerRadius,
      inset,
      minRadius: minRadius,
    );
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(outerRadius);
    return Container(
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: radius,
        border: Border.all(color: borderColor, width: borderWidth),
        boxShadow: shadowColor == null
            ? null
            : <BoxShadow>[
                BoxShadow(
                  color: shadowColor!,
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          children: <Widget>[
            if (paperNoiseOpacity > 0.001)
              Positioned.fill(
                child: OxPaperNoiseOverlay(
                  opacity: paperNoiseOpacity,
                  grainColor: paperGrainColor,
                  density: 110,
                ),
              ),
            if (rimHighlightColor != null)
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: 1.0,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: rimHighlightColor),
                  ),
                ),
              ),
            Padding(padding: padding, child: child),
          ],
        ),
      ),
    );
  }
}
