import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_keyboard_action.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_search_highlight.dart';

/// 统一列表行控件：语义令牌着色、150ms 微交互反馈、标准长按菜单回调与危险操作高亮。
class OxListTile extends StatefulWidget {
  const OxListTile({
    super.key,
    required this.title,
    this.wrapTitle = false,
    this.subtitle,
    this.subtitleMaxLines = 3,
    this.matchQuery = '',
    this.leading,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.selected = false,
    this.destructive = false,
    this.showDivider = true,
    this.showChevron = false,
    this.horizontalPadding = 16.0,
  });

  final String title, matchQuery;
  final bool wrapTitle;
  final String? subtitle;

  /// 为 null 时按副标题内容换行。
  final int? subtitleMaxLines;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool selected;
  final bool destructive;
  final bool showDivider;
  final bool showChevron;
  final double horizontalPadding;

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
    const leadingWidth = 22.0;
    final leadingSpacing = widget.leading == null ? 0.0 : leadingWidth + sp.md;
    final baseFontSize = t.typography.body.fontSize ?? 16.0;
    final largeText =
        MediaQuery.textScalerOf(context).scale(baseFontSize) >
        baseFontSize * 1.2;

    final Color titleColor = widget.destructive
        ? c.statusError
        : (widget.selected ? c.brandPrimary : c.contentPrimary);

    final rowContent = ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: t.components.rowMinHeight > 46.0
            ? t.components.rowMinHeight
            : 46.0,
      ),
      child: AnimatedContainer(
        duration: motion.microDuration,
        curve: OxMotionSpec.standardCurve,
        color: _pressed && hasTap
            ? c.contentPrimary.withValues(alpha: 0.048)
            : (widget.selected
                  ? c.brandPrimary.withValues(alpha: 0.08)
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
                padding: EdgeInsets.symmetric(
                  horizontal: widget.horizontalPadding,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    if (widget.leading != null) ...<Widget>[
                      SizedBox(
                        width: leadingWidth,
                        height: leadingWidth,
                        child: Center(child: widget.leading!),
                      ),
                      SizedBox(width: sp.md),
                    ],
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10.0),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            OxSearchHighlight(
                              widget.title,
                              query: widget.matchQuery,
                              baseStyle: t.typography.body.copyWith(
                                color: titleColor,
                              ),
                              maxLines: widget.wrapTitle
                                  ? null
                                  : (widget.matchQuery.isEmpty && !largeText
                                        ? 1
                                        : 2),
                            ),
                            if (widget.subtitle != null &&
                                widget.subtitle!.isNotEmpty) ...<Widget>[
                              const SizedBox(height: 2.0),
                              OxSearchHighlight(
                                widget.subtitle!,
                                query: widget.matchQuery,
                                baseStyle: t.typography.bodyMuted.copyWith(
                                  color: c.contentSecondary,
                                ),
                                maxLines: widget.subtitleMaxLines,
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
                  padding: EdgeInsetsDirectional.only(
                    start: widget.horizontalPadding + leadingSpacing,
                    end: widget.horizontalPadding,
                  ),
                  child: SizedBox(
                    height: 1.0,
                    child: ColoredBox(color: c.borderSubtle),
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    void activate() {
      OxHaptics.trigger(
        widget.destructive ? OxHapticKind.danger : OxHapticKind.tap,
        enabled: motion.hapticsEnabled,
      );
      widget.onTap?.call();
    }

    final Widget wrapped = !hasTap
        ? rowContent
        : GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            onLongPress: widget.onLongPress,
            onTap: widget.onTap == null ? null : activate,
            child: rowContent,
          );

    final control = Semantics(
      button: widget.onTap != null,
      selected: widget.selected,
      explicitChildNodes: widget.trailing != null,
      label: widget.subtitle == null
          ? widget.title
          : '${widget.title}，${widget.subtitle}',
      child: wrapped,
    );
    return widget.onTap == null
        ? control
        : OxKeyboardAction(onActivate: activate, child: control);
  }
}
