import 'package:material_ui/material_ui.dart';

import 'ox_glass_surface.dart';
import 'ox_refractive_backdrop.dart';

/// 让玻璃随浮层入场，保留它与底页在同一合成层的采样关系。
class OxGlassReveal extends InheritedWidget {
  const OxGlassReveal({
    super.key,
    required this.progress,
    required super.child,
  }) : assert(progress >= 0 && progress <= 1);

  final double progress;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<OxGlassReveal>()?.progress ??
      1;

  @override
  bool updateShouldNotify(OxGlassReveal oldWidget) =>
      progress != oldWidget.progress;
}

/// 底部抽屉与弹层毛玻璃表面容器。
///
/// 统一封装顶部光学高光细线、顶部同心圆角边框、可选拖拽指示条、
/// 降级回退底色以及底部系统安全区留白，供弹层与操作面板复用。
class OxFrostedSheetSurface extends StatelessWidget {
  const OxFrostedSheetSurface({
    super.key,
    required this.child,
    required this.tintColor,
    required this.fallbackColor,
    required this.borderColor,
    required this.highlightColor,
    required this.shadowColor,
    this.handleColor,
    this.blurSigma = 12.0,
    this.borderRadius = const BorderRadius.vertical(top: Radius.circular(24)),
    this.borderWidth = 1.0,
    this.topOnlyBorder = false,
    this.showDragHandle = false,
    this.padding = EdgeInsets.zero,
    this.safeBottom = false,
  });

  final Widget child;
  final Color tintColor;
  final Color fallbackColor;
  final Color borderColor;
  final Color highlightColor;
  final Color shadowColor;
  final Color? handleColor;
  final double blurSigma;
  final BorderRadius borderRadius;
  final double borderWidth;
  final bool topOnlyBorder;
  final bool showDragHandle;
  final EdgeInsetsGeometry padding;
  final bool safeBottom;

  @override
  Widget build(BuildContext context) {
    final useGlass = OxGlassScope.allowsBlur(context) && blurSigma > 0;
    final progress = OxGlassReveal.of(context);
    final alpha = (progress * 1.4).clamp(0.0, 1.0);
    Color revealed(Color color) =>
        useGlass && alpha < 1 ? color.withValues(alpha: color.a * alpha) : color;
    final side = BorderSide(color: revealed(borderColor), width: borderWidth);

    Widget content = Padding(padding: padding, child: child);
    if (showDragHandle) {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Center(
            child: Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(top: 10, bottom: 8),
              decoration: BoxDecoration(
                color: handleColor ?? borderColor,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          Flexible(child: content),
        ],
      );
    }
    if (safeBottom) {
      content = SafeArea(top: false, child: content);
    }
    if (useGlass && alpha < 1) {
      content = Opacity(opacity: alpha, child: content);
    }

    final decorated = DecoratedBox(
      decoration: BoxDecoration(
        color: useGlass ? revealed(tintColor) : OxGlassScope.fallbackColor(context, fallbackColor),
        borderRadius: borderRadius,
        border: topOnlyBorder
            ? Border(top: side, left: side, right: side)
            : Border.fromBorderSide(side),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: revealed(shadowColor),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: Stack(
          children: <Widget>[
            Positioned(
              left: borderRadius.topLeft.x,
              right: borderRadius.topRight.x,
              top: borderWidth,
              height: 1,
              child: ColoredBox(
                color: revealed(
                  highlightColor.withValues(alpha: highlightColor.a * 0.32),
                ),
              ),
            ),
            content,
          ],
        ),
      ),
    );

    if (!useGlass) {
      return alpha < 1 ? Opacity(opacity: alpha, child: decorated) : decorated;
    }
    if (progress == 0) return decorated;
    return OxRefractiveBackdrop.corners(
      borderRadius: borderRadius,
      blurSigma: blurSigma,
      strength: progress,
      child: decorated,
    );
  }
}
