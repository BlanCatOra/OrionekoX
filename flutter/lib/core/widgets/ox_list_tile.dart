import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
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
      constraints: BoxConstraints(
        minHeight: t.components.rowMinHeight > 54.0
            ? t.components.rowMinHeight
            : 54.0,
      ),
      child: AnimatedContainer(
        duration: motion.microDuration,
        curve: OxMotionSpec.standardCurve,
        color: _pressed && hasTap
            ? c.contentPrimary.withValues(alpha: 0.048)
            : (widget.selected
                ? c.brandSecondary.withValues(alpha: 0.55)
                : const Color(0x00000000)),
        child: AnimatedScale(
          scale: (_pressed && hasTap && motion.physicsEnabled) ? 0.992 : 1.0,
          duration: motion.microDuration,
          curve: OxMotionSpec.microCurve,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16.0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    if (widget.leading != null) ...<Widget>[
                      SizedBox(
                        width: 24,
                        height: 24,
                        child: Center(child: widget.leading!),
                      ),
                      const SizedBox(width: 14.0),
                    ],
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 13.0),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              widget.title,
                              style: t.typography.body.copyWith(
                                fontSize: 15.0,
                                fontWeight: FontWeight.w500,
                                height: 1.34,
                                color: titleColor,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (widget.subtitle != null &&
                                widget.subtitle!.isNotEmpty) ...<Widget>[
                              const SizedBox(height: 3.0),
                              Text(
                                widget.subtitle!,
                                style: t.typography.bodyMuted.copyWith(
                                  fontSize: 13.0,
                                  height: 1.38,
                                  color: c.contentSecondary,
                                ),
                                maxLines: 4,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (widget.trailing != null) ...<Widget>[
                      SizedBox(width: sp.sm),
                      widget.trailing!,
                    ],
                    if (widget.showChevron) ...<Widget>[
                      SizedBox(width: widget.trailing != null ? 6.0 : sp.sm),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: c.contentSecondary,
                      ),
                    ],
                  ],
                ),
              ),
              if (widget.showDivider)
                Padding(
                  padding: EdgeInsets.only(
                    left: widget.leading != null ? 54.0 : 16.0,
                    right: 16.0,
                  ),
                  child: SizedBox(
                    height: 1.0,
                    child: ColoredBox(
                      color: c.borderSubtle,
                    ),
                  ),
                ),
            ],
          ),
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
