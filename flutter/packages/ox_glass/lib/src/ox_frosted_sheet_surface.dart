import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'ox_glass_surface.dart';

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
    this.topOnlyBorder = true,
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
    final side = BorderSide(color: borderColor, width: borderWidth);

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

    final decorated = DecoratedBox(
      decoration: BoxDecoration(
        color: useGlass ? tintColor : OxGlassScope.fallbackColor(context, fallbackColor),
        borderRadius: borderRadius,
        border: topOnlyBorder
            ? Border(top: side, left: side, right: side)
            : Border.fromBorderSide(side),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: shadowColor,
            blurRadius: 36,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: Stack(
          children: <Widget>[
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: 1,
              child: ColoredBox(color: highlightColor),
            ),
            content,
          ],
        ),
      ),
    );

    if (!useGlass) {
      return decorated;
    }
    return ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: decorated,
      ),
    );
  }
}
