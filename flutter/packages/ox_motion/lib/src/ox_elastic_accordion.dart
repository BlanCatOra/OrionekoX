import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Icons;

import 'ox_animated_size.dart';
import 'ox_motion_spec.dart';

/// 物理弹性折叠容器：弹簧旋转箭头 + [OxAnimatedSize] 安全高度过渡 + 微位移动态显隐。
///
/// 遵循 [OxMotionScope]：减弱动效下直接切换高度与显隐，永不触发原生 `AnimatedSize(Duration.zero)` 异常。
class OxElasticAccordion extends StatelessWidget {
  const OxElasticAccordion({
    super.key,
    required this.title,
    required this.expanded,
    required this.onToggle,
    required this.body,
    this.subtitle,
    this.leading,
    this.trailing,
    this.titleStyle,
    this.subtitleStyle,
    this.chevronColor,
    this.headerPadding = const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    this.bodyPadding = const EdgeInsets.fromLTRB(14, 0, 14, 14),
    this.dividerColor,
    this.semanticLabel,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final bool expanded;
  final VoidCallback onToggle;
  final Widget body;
  final TextStyle? titleStyle;
  final TextStyle? subtitleStyle;
  final Color? chevronColor;
  final EdgeInsetsGeometry headerPadding;
  final EdgeInsetsGeometry bodyPadding;
  final Color? dividerColor;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final motion = OxMotionScope.of(context);
    final duration = motion.scale(OxMotionSpec.unfoldDuration);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          button: true,
          expanded: expanded,
          label: semanticLabel ?? title,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              OxHaptics.trigger(
                OxHapticKind.select,
                enabled: motion.hapticsEnabled,
              );
              onToggle();
            },
            child: Padding(
              padding: headerPadding,
              child: Row(
                children: <Widget>[
                  if (leading != null) ...<Widget>[
                    leading!,
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: titleStyle ??
                              const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                height: 1.3,
                              ),
                        ),
                        if (subtitle != null &&
                            subtitle!.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 2),
                          Text(
                            subtitle!,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: subtitleStyle ??
                                const TextStyle(
                                  fontSize: 12.2,
                                  height: 1.4,
                                ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (trailing != null) ...<Widget>[
                    const SizedBox(width: 8),
                    trailing!,
                  ],
                  const SizedBox(width: 6),
                  AnimatedRotation(
                    turns: expanded ? 0.5 : 0.0,
                    duration: duration,
                    curve: OxMotionSpec.expandCollapseCurve,
                    child: Icon(
                      Icons.expand_more_rounded,
                      size: 20,
                      color: chevronColor ?? titleStyle?.color,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        OxAnimatedSize(
          duration: OxMotionSpec.expandCollapseDuration,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: expanded
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (dividerColor != null)
                      Container(height: 0.7, color: dividerColor),
                    Padding(padding: bodyPadding, child: body),
                  ],
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}
