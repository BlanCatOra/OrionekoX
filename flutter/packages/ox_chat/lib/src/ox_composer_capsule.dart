import 'package:flutter/widgets.dart';
import 'package:ox_glass/ox_glass.dart';

/// 悬浮毛玻璃对话输入胶囊。
///
/// 统一封装外层 [OxGlassSurface] 胶囊、可选前置动作（如附件 `+`）、模式切换槽、
/// 细垂线分隔符、多行输入槽与尾部发送/停止按钮槽，保证多主题下光影、圆角与间距一致。
class OxComposerCapsule extends StatelessWidget {
  const OxComposerCapsule({
    super.key,
    required this.input,
    required this.trailing,
    this.leading,
    this.modeChip,
    required this.tintColor,
    required this.fallbackColor,
    required this.borderColor,
    required this.dividerColor,
    this.innerHighlightColor = const Color(0x28FFFFFF),
    this.shadowColor,
    this.tier = OxGlassBlurTier.live,
    this.blurSigma = 18.0,
    this.radius = 28.0,
    this.padding = const EdgeInsets.fromLTRB(8, 6, 8, 6),
  });

  final Widget input;
  final Widget trailing;
  final Widget? leading;
  final Widget? modeChip;
  final Color tintColor;
  final Color fallbackColor;
  final Color borderColor;
  final Color dividerColor;
  final Color innerHighlightColor;
  final Color? shadowColor;
  final OxGlassBlurTier tier;
  final double blurSigma;
  final double radius;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: shadowColor == null
            ? null
            : <BoxShadow>[
                BoxShadow(
                  color: shadowColor!,
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      child: OxGlassSurface(
        tier: tier,
        blurSigma: blurSigma,
        borderRadius: BorderRadius.circular(radius),
        tintColor: tintColor,
        fallbackColor: fallbackColor,
        borderColor: borderColor,
        innerHighlightColor: innerHighlightColor,
        padding: padding,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            if (leading != null) ...<Widget>[
              leading!,
              const SizedBox(width: 6),
            ],
            if (modeChip != null) ...<Widget>[
              modeChip!,
              const SizedBox(width: 8),
              Container(
                width: 1.0,
                height: 18.0,
                color: dividerColor,
              ),
              const SizedBox(width: 8),
            ],
            Expanded(child: input),
            const SizedBox(width: 8),
            trailing,
          ],
        ),
      ),
    );
  }
}
