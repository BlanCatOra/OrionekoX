import 'package:material_ui/material_ui.dart';

import 'ox_glass_surface.dart';

/// 轻量毛玻璃状态与交互胶囊。
///
/// 统一悬浮导航、模型选择器、在线状态标签与操作胶囊的光学语言：
/// 支持 [OxGlassBlurTier] 分级模糊与安全回退、1px 顶部高光、状态圆点及点击回调。
class OxGlassPill extends StatelessWidget {
  const OxGlassPill({
    super.key,
    required this.label,
    this.leadingIcon,
    this.trailingIcon,
    this.dotColor,
    this.tier = OxGlassBlurTier.staticBlur,
    this.tintColor = const Color(0xE8FCF9F2),
    this.fallbackColor = const Color(0xFFFFFDF9),
    this.borderColor = const Color(0xFFD8CEBC),
    this.highlightColor = const Color(0xE6FFFFFF),
    this.foregroundColor = const Color(0xFF1E1914),
    this.labelStyle,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    this.onTap,
    this.semanticLabel,
  });

  final String label;
  final IconData? leadingIcon;
  final IconData? trailingIcon;
  final Color? dotColor;
  final OxGlassBlurTier tier;
  final Color tintColor;
  final Color fallbackColor;
  final Color borderColor;
  final Color highlightColor;
  final Color foregroundColor;
  final TextStyle? labelStyle;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final effectiveStyle = (labelStyle ??
            const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600))
        .copyWith(color: foregroundColor);

    final content = OxGlassSurface(
      tier: tier,
      borderRadius: BorderRadius.circular(999),
      tintColor: tintColor,
      fallbackColor: fallbackColor,
      borderColor: borderColor,
      innerHighlightColor: highlightColor,
      padding: padding,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (dotColor != null) ...<Widget>[
            Container(
              width: 6.5,
              height: 6.5,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: dotColor,
              ),
            ),
            const SizedBox(width: 6),
          ],
          if (leadingIcon != null) ...<Widget>[
            Icon(leadingIcon, size: 14.5, color: foregroundColor),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              style: effectiveStyle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (trailingIcon != null) ...<Widget>[
            const SizedBox(width: 4),
            Icon(
              trailingIcon,
              size: 14.5,
              color: foregroundColor.withValues(alpha: 0.72),
            ),
          ],
        ],
      ),
    );

    if (onTap == null) {
      return Semantics(label: semanticLabel ?? label, child: content);
    }

    return Semantics(
      button: true,
      label: semanticLabel ?? label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: content,
      ),
    );
  }
}
