import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart'
    show Icons, InkWell, Tooltip, TooltipTriggerMode;

/// 书刊级消息引用与回复条（[OxQuoteBanner]）。
///
/// 采用 `ClipRRect` + 统一细描边 + 内置 3dp 强调色竖轨（杜绝非均匀 Border + borderRadius 异常），
/// 适用于对话输入框引用预览、引用转发页及分支溯源头部。
class OxQuoteBanner extends StatelessWidget {
  const OxQuoteBanner({
    super.key,
    required this.excerpt,
    this.author,
    this.metaLabel,
    required this.surfaceColor,
    required this.borderColor,
    required this.accentColor,
    required this.textColor,
    required this.mutedColor,
    this.labelStyle,
    this.bodyStyle,
    this.maxLines = 3,
    this.borderRadius = 10.0,
    this.onTap,
    this.onDismiss,
  });

  final String excerpt;
  final String? author;
  final String? metaLabel;
  final Color surfaceColor;
  final Color borderColor;
  final Color accentColor;
  final Color textColor;
  final Color mutedColor;
  final TextStyle? labelStyle;
  final TextStyle? bodyStyle;
  final int maxLines;
  final double borderRadius;
  final VoidCallback? onTap;
  final VoidCallback? onDismiss;

  @override
  Widget build(BuildContext context) {
    final resolvedLabelStyle = (labelStyle ??
            TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: accentColor,
            ))
        .copyWith(color: accentColor);
    final resolvedBodyStyle = (bodyStyle ??
            TextStyle(
              fontSize: 13.5,
              height: 1.48,
              color: textColor,
            ))
        .copyWith(color: textColor);

    final inner = ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: Container(
        decoration: BoxDecoration(
          color: surfaceColor,
          borderRadius: BorderRadius.circular(borderRadius),
          border: Border.all(color: borderColor, width: 0.85),
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Container(width: 3.0, color: accentColor),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(11, 9, 10, 9),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if ((author != null && author!.trim().isNotEmpty) ||
                          (metaLabel != null && metaLabel!.trim().isNotEmpty) ||
                          onTap != null) ...<Widget>[
                        Row(
                          children: <Widget>[
                            Icon(
                              Icons.format_quote_rounded,
                              size: 14,
                              color: accentColor,
                            ),
                            const SizedBox(width: 4),
                            if (author != null && author!.trim().isNotEmpty)
                              Expanded(
                                child: Text(
                                  author!.trim(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: resolvedLabelStyle,
                                ),
                              )
                            else
                              const Spacer(),
                            if (metaLabel != null &&
                                metaLabel!.trim().isNotEmpty) ...<Widget>[
                              const SizedBox(width: 8),
                              Text(
                                metaLabel!.trim(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: resolvedLabelStyle.copyWith(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w500,
                                  color: mutedColor,
                                ),
                              ),
                            ],
                            if (onTap != null)
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 16,
                                color: mutedColor,
                              ),
                          ],
                        ),
                        const SizedBox(height: 4),
                      ],
                      Text(
                        excerpt,
                        maxLines: maxLines,
                        overflow: TextOverflow.ellipsis,
                        style: resolvedBodyStyle,
                      ),
                    ],
                  ),
                ),
              ),
              if (onDismiss != null)
                Semantics(
                  button: true,
                  label: '清除引用',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onDismiss,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Center(
                        child: Icon(
                          Icons.close_rounded,
                          size: 16,
                          color: mutedColor,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    if (onTap == null) return inner;
    return Tooltip(
      message: '查看引用原文',
      triggerMode: TooltipTriggerMode.manual,
      child: Semantics(
        button: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(borderRadius),
          onTap: onTap,
          child: inner,
        ),
      ),
    );
  }
}
