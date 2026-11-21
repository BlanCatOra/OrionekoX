import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_icons.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

/// 统一列表行控件：语义令牌着色、150ms 微交互反馈、标准长按菜单回调与危险操作高亮。
class OxListTile extends StatefulWidget {
  const OxListTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.selected = false,
    this.destructive = false,
    this.showDivider = true,
    this.showChevron = false,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool selected;
  final bool destructive;
  final bool showDivider;
  final bool showChevron;

  @override
  State<OxListTile> createState() => _OxListTileState();
}

class _OxListTileState extends State<OxListTile> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final c = t.colors;
    final motion = OxMotionScope.of(context);
    final hasTap = widget.onTap != null || widget.onLongPress != null;

    final Color titleColor = widget.destructive
        ? c.statusError
        : (widget.selected ? c.brandPrimary : c.contentPrimary);

    final rowContent = ConstrainedBox(
      constraints: BoxConstraints(minHeight: t.components.rowMinHeight),
      child: AnimatedContainer(
        duration: motion.microDuration,
        curve: OxMotionSpec.microCurve,
        color: _pressed && hasTap
            ? c.contentPrimary.withValues(alpha: 0.045)
            : (widget.selected
                ? c.brandSecondary.withValues(alpha: 0.55)
                : const Color(0x00000000)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 15.0,
                vertical: 11.5,
              ),
              child: Row(
                children: <Widget>[
                  if (widget.leading != null) ...<Widget>[
                    widget.leading!,
                    SizedBox(width: sp.sm + 2),
                  ],
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          widget.title,
                          style: t.typography.body.copyWith(
                            fontSize: 14.5,
                            height: 1.38,
                            color: titleColor,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (widget.subtitle != null &&
                            widget.subtitle!.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 2.5),
                          Text(
                            widget.subtitle!,
                            style: t.typography.bodyMuted.copyWith(
                              fontSize: 12.5,
                              height: 1.38,
                            ),
                            maxLines: 4,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (widget.trailing != null) ...<Widget>[
                    SizedBox(width: sp.sm),
                    widget.trailing!,
                  ],
                  if (widget.showChevron) ...<Widget>[
                    SizedBox(width: widget.trailing != null ? 6.0 : sp.sm),
                    OxIcon(
                      OxIconGlyph.chevronRight,
                      size: 14,
                      color: c.inkMuted,
                    ),
                  ],
                ],
              ),
            ),
            if (widget.showDivider)
              Padding(
                padding: const EdgeInsets.only(left: 15.0),
                child: SizedBox(
                  height: 0.8,
                  child: ColoredBox(
                    color: c.borderDefault.withValues(alpha: 0.72),
                  ),
                ),
              ),
          ],
        ),
      ),
    );

    final Widget wrapped = !hasTap
        ? rowContent
        : GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            onLongPress: widget.onLongPress,
            onTap: widget.onTap == null
                ? null
                : () {
                    OxHaptics.trigger(
                      widget.destructive
                          ? OxHapticKind.danger
                          : OxHapticKind.tap,
                      enabled: motion.hapticsEnabled,
                    );
                    widget.onTap?.call();
                  },
            child: rowContent,
          );

    return Semantics(
      button: widget.onTap != null,
      selected: widget.selected,
      explicitChildNodes: widget.trailing != null,
      label: widget.subtitle == null
          ? widget.title
          : '${widget.title}，${widget.subtitle}',
      child: wrapped,
    );
  }
}
