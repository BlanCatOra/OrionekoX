import 'package:flutter/widgets.dart';

import 'ox_material_bevel_frame.dart';

/// 建筑级倒角光学计量指标卡（[OxGlassMetricTile]）。
///
/// 结合 [OxMaterialBevelFrame] 的 1px 双色倒角光沿与等宽数字排版，
/// 适合承载运行遥测、本地存储占用、模型吞吐与统计汇总指标。
class OxGlassMetricTile extends StatelessWidget {
  const OxGlassMetricTile({
    super.key,
    required this.eyebrow,
    required this.value,
    this.caption,
    this.leadingIcon,
    this.trailingBadge,
    required this.backgroundColor,
    required this.foregroundColor,
    required this.mutedColor,
    this.accentColor,
    this.eyebrowStyle,
    this.valueStyle,
    this.captionStyle,
    this.borderRadius = 12.0,
    this.isDark = false,
    this.onTap,
  });

  final String eyebrow;
  final String value;
  final String? caption;
  final IconData? leadingIcon;
  final Widget? trailingBadge;
  final Color backgroundColor;
  final Color foregroundColor;
  final Color mutedColor;
  final Color? accentColor;
  final TextStyle? eyebrowStyle;
  final TextStyle? valueStyle;
  final TextStyle? captionStyle;
  final double borderRadius;
  final bool isDark;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final resolvedEyebrowStyle = (eyebrowStyle ??
            TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.9,
              color: mutedColor,
            ))
        .copyWith(color: mutedColor);

    final resolvedValueStyle = (valueStyle ??
            TextStyle(
              fontSize: 24.0,
              fontWeight: FontWeight.w600,
              height: 1.12,
              color: foregroundColor,
            ))
        .copyWith(
      color: foregroundColor,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    );

    final resolvedCaptionStyle = (captionStyle ??
            TextStyle(
              fontSize: 11.5,
              height: 1.35,
              color: mutedColor,
            ))
        .copyWith(color: mutedColor);

    final content = OxMaterialBevelFrame(
      backgroundColor: backgroundColor,
      borderRadius: borderRadius,
      isDark: isDark,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              if (leadingIcon != null) ...<Widget>[
                Icon(
                  leadingIcon,
                  size: 14.5,
                  color: accentColor ?? mutedColor,
                ),
                const SizedBox(width: 6),
              ],
              Expanded(
                child: Text(
                  eyebrow,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: resolvedEyebrowStyle,
                ),
              ),
              if (trailingBadge != null) ...<Widget>[
                const SizedBox(width: 8),
                trailingBadge!,
              ],
            ],
          ),
          const SizedBox(height: 5),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: resolvedValueStyle,
          ),
          if (caption != null && caption!.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: 3),
            Text(
              caption!.trim(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: resolvedCaptionStyle,
            ),
          ],
        ],
      ),
    );

    if (onTap == null) return content;
    return Semantics(
      button: true,
      label: '$eyebrow $value',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: content,
      ),
    );
  }
}
