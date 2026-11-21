import 'package:material_ui/material_ui.dart';
import 'package:ox_motion/ox_motion.dart';

/// 单条引用/记忆溯源条目。
class OxCitationItem {
  const OxCitationItem({
    required this.index,
    required this.title,
    this.subtitle,
    this.confidence,
    this.stale = false,
    this.id,
  });

  final int index;
  final String title;
  final String? subtitle;
  final double? confidence;
  final bool stale;
  final String? id;
}

/// 书刊风行内引用徽标芯片：等宽编号 `[1]` + 来源名称 + 可选置信度。
class OxCitationChip extends StatelessWidget {
  const OxCitationChip({
    super.key,
    required this.item,
    required this.backgroundColor,
    required this.borderColor,
    required this.indexBgColor,
    required this.indexFgColor,
    required this.textColor,
    required this.mutedColor,
    required this.warningColor,
    required this.labelStyle,
    required this.monoStyle,
    this.onTap,
  });

  final OxCitationItem item;
  final Color backgroundColor;
  final Color borderColor;
  final Color indexBgColor;
  final Color indexFgColor;
  final Color textColor;
  final Color mutedColor;
  final Color warningColor;
  final TextStyle labelStyle;
  final TextStyle monoStyle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final pill = Container(
      padding: const EdgeInsets.fromLTRB(5, 4, 9, 4),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: item.stale ? warningColor.withValues(alpha: 0.55) : borderColor,
          width: 0.9,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1.5),
            decoration: BoxDecoration(
              color: item.stale
                  ? warningColor.withValues(alpha: 0.14)
                  : indexBgColor,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '${item.index}',
              style: monoStyle.copyWith(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: item.stale ? warningColor : indexFgColor,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              item.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: labelStyle.copyWith(
                fontSize: 11.8,
                fontWeight: FontWeight.w500,
                color: item.stale ? mutedColor : textColor,
                decoration: item.stale ? TextDecoration.lineThrough : null,
              ),
            ),
          ),
          if (item.confidence != null) ...<Widget>[
            const SizedBox(width: 5),
            Text(
              '${(item.confidence!.clamp(0.0, 1.0) * 100).round()}%',
              style: monoStyle.copyWith(
                fontSize: 10.2,
                color: item.stale ? warningColor : mutedColor,
              ),
            ),
          ],
        ],
      ),
    );

    if (onTap == null) return pill;
    return OxSpringPress(
      pressedScale: 0.97,
      onTap: onTap,
      child: Semantics(
        button: true,
        label: '引用 ${item.index}：${item.title}',
        child: pill,
      ),
    );
  }
}

/// 记忆与事实来源引用条，支持折行展示与逐条点击溯源。
class OxCitationStrip extends StatelessWidget {
  const OxCitationStrip({
    super.key,
    required this.items,
    required this.backgroundColor,
    required this.borderColor,
    required this.indexBgColor,
    required this.indexFgColor,
    required this.textColor,
    required this.mutedColor,
    required this.warningColor,
    required this.labelStyle,
    required this.monoStyle,
    this.heading,
    this.onTapItem,
  });

  final List<OxCitationItem> items;
  final Color backgroundColor;
  final Color borderColor;
  final Color indexBgColor;
  final Color indexFgColor;
  final Color textColor;
  final Color mutedColor;
  final Color warningColor;
  final TextStyle labelStyle;
  final TextStyle monoStyle;
  final String? heading;
  final ValueChanged<OxCitationItem>? onTapItem;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (heading != null && heading!.isNotEmpty) ...<Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.auto_stories_outlined, size: 13, color: mutedColor),
              const SizedBox(width: 5),
              Text(
                heading!,
                style: labelStyle.copyWith(
                  fontSize: 11.2,
                  fontWeight: FontWeight.w600,
                  color: mutedColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
        ],
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: <Widget>[
            for (final item in items)
              OxCitationChip(
                item: item,
                backgroundColor: backgroundColor,
                borderColor: borderColor,
                indexBgColor: indexBgColor,
                indexFgColor: indexFgColor,
                textColor: textColor,
                mutedColor: mutedColor,
                warningColor: warningColor,
                labelStyle: labelStyle,
                monoStyle: monoStyle,
                onTap: onTapItem == null ? null : () => onTapItem!(item),
              ),
          ],
        ),
      ],
    );
  }
}
