import 'package:flutter/widgets.dart';

import 'ox_glass_surface.dart';

/// 底部光学毛玻璃操作栏容器。
///
/// 自动处理底部安全区留白，顶部采用 0.8px 细描边与 1px 内高光檐线，
/// 在支持毛玻璃的设备上提供通透层次，在桌面/低性能环境无感回退至 [fallbackColor]。
class OxGlassBottomBar extends StatelessWidget {
  const OxGlassBottomBar({
    super.key,
    required this.child,
    required this.tintColor,
    required this.fallbackColor,
    required this.borderColor,
    this.innerHighlightColor,
    this.tier = OxGlassBlurTier.staticBlur,
    this.padding = const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    this.includeSafeAreaBottom = true,
  });

  final Widget child;
  final Color tintColor;
  final Color fallbackColor;
  final Color borderColor;
  final Color? innerHighlightColor;
  final OxGlassBlurTier tier;
  final EdgeInsetsGeometry padding;
  final bool includeSafeAreaBottom;

  @override
  Widget build(BuildContext context) {
    final bottomInset = includeSafeAreaBottom
        ? MediaQuery.paddingOf(context).bottom
        : 0.0;

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: borderColor, width: 0.8)),
      ),
      child: OxGlassSurface(
        tier: tier,
        tintColor: tintColor,
        fallbackColor: fallbackColor,
        borderColor: const Color(0x00000000),
        borderWidth: 0,
        borderRadius: BorderRadius.zero,
        innerHighlightColor: innerHighlightColor ?? const Color(0x00000000),
        padding: EdgeInsets.only(bottom: bottomInset),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}
