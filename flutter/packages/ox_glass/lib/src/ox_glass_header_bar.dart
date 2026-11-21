import 'package:flutter/widgets.dart';

import 'ox_glass_surface.dart';

/// 统一半透明毛玻璃顶栏容器。
///
/// 内置顶部安全区留白、底部细描边分隔线及 [OxGlassBlurTier] 分级模糊与安全回退，
/// 支持左侧导航按钮、居中/左对齐标题副标题及右侧动作区。
class OxGlassHeaderBar extends StatelessWidget {
  const OxGlassHeaderBar({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.height = 56.0,
    this.horizontalPadding = 16.0,
    this.tier = OxGlassBlurTier.staticBlur,
    this.blurSigma = 14.0,
    required this.tintColor,
    required this.fallbackColor,
    required this.borderColor,
    this.titleStyle,
    this.subtitleStyle,
    this.safeTop = false,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final double height;
  final double horizontalPadding;
  final OxGlassBlurTier tier;
  final double blurSigma;
  final Color tintColor;
  final Color fallbackColor;
  final Color borderColor;
  final TextStyle? titleStyle;
  final TextStyle? subtitleStyle;
  final bool safeTop;

  @override
  Widget build(BuildContext context) {
    final topInset = safeTop ? MediaQuery.paddingOf(context).top : 0.0;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: borderColor, width: 0.9)),
      ),
      child: OxGlassSurface(
        tier: tier,
        blurSigma: blurSigma,
        borderRadius: BorderRadius.zero,
        tintColor: tintColor,
        fallbackColor: fallbackColor,
        borderColor: const Color(0x00000000),
        borderWidth: 0.0,
        innerHighlightColor: const Color(0x00000000),
        padding: EdgeInsets.fromLTRB(
          horizontalPadding,
          topInset,
          horizontalPadding,
          0,
        ),
        child: SizedBox(
          height: height,
          child: Row(
            children: <Widget>[
              if (leading != null) ...<Widget>[
                leading!,
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: titleStyle ??
                          const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Text(
                        subtitle!,
                        style: subtitleStyle ??
                            const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                            ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
              if (trailing != null) ...<Widget>[
                const SizedBox(width: 8),
                trailing!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
