import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_keyboard_action.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_search_highlight.dart';

/// 列表行共用的文字、附件、状态与触控反馈。
class OxListTile extends StatefulWidget {
  const OxListTile({
    super.key,
    required this.title,
    this.wrapTitle = false,
    this.subtitle,
    this.subtitleMaxLines = 3,
    this.fullWidthSubtitle = false,
    this.matchQuery = '',
    this.leading,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.toggled,
    this.selected = false,
    this.destructive = false,
    this.titleColor,
    this.subtitleColor,
    this.showDivider = true,
    this.showChevron = false,
    this.horizontalPadding = 16.0,
  });

  final String title, matchQuery;
  final bool wrapTitle;
  final String? subtitle;

  /// 为 null 时按副标题内容换行。
  final int? subtitleMaxLines;
  final bool fullWidthSubtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool? toggled;
  final bool selected;
  final bool destructive;
  final Color? titleColor;
  final Color? subtitleColor;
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
    final trailing = widget.trailing;
    final toggled = widget.toggled;
    const leadingWidth = 22.0;
    final leadingSpacing = widget.leading == null ? 0.0 : leadingWidth + sp.md;
    final baseFontSize = t.typography.body.fontSize ?? 16.0;
    final largeText =
        MediaQuery.textScalerOf(context).scale(baseFontSize) >
        baseFontSize * 1.2;

    final titleColor =
        widget.titleColor ??
        (widget.destructive
            ? c.statusError
            : widget.selected
            ? c.brandPrimary
            : c.contentPrimary);
    final selectedFill = widget.selected
        ? c.brandPrimary.withValues(alpha: 0.08)
        : const Color(0x00000000);
    final pressed = _pressed && hasTap;
    final subtitle = widget.subtitle;
    final subtitleText = subtitle == null || subtitle.isEmpty
        ? null
        : OxSearchHighlight(
            subtitle,
            query: widget.matchQuery,
            baseStyle: t.typography.bodyMuted.copyWith(
              color: widget.subtitleColor ?? c.contentSecondary,
            ),
            maxLines: widget.subtitleMaxLines,
          );
    final subtitleBelow = widget.fullWidthSubtitle && subtitleText != null;

    final rowContent = ConstrainedBox(
      constraints: BoxConstraints(
        minHeight: t.components.rowMinHeight > 46.0
            ? t.components.rowMinHeight
            : 46.0,
      ),
      child: AnimatedContainer(
        duration: pressed ? Duration.zero : motion.microDuration,
        curve: OxMotionSpec.microCurve,
        color: pressed
            ? Color.alphaBlend(
                c.contentPrimary.withValues(alpha: 0.055),
                selectedFill,
              )
            : selectedFill,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: widget.horizontalPadding,
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final chevronRoom = widget.showChevron
                      ? (widget.trailing != null ? 6.0 : sp.sm) + 18.0
                      : 0.0;
                  final trailingMaxWidth = constraints.hasBoundedWidth
                      ? (constraints.maxWidth -
                              leadingSpacing -
                              sp.sm -
                              chevronRoom -
                              48.0)
                          .clamp(0.0, constraints.maxWidth)
                      : double.infinity;
                  return Row(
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
                          padding: EdgeInsets.only(
                            top: 10,
                            bottom: subtitleBelow ? 2 : 10,
                          ),
                          child: ExcludeSemantics(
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
                                if (!subtitleBelow &&
                                    subtitleText != null) ...<Widget>[
                                  const SizedBox(height: 2.0),
                                  subtitleText,
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (trailing != null) ...<Widget>[
                        SizedBox(width: sp.sm),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: trailingMaxWidth,
                          ),
                          child: toggled == null
                              ? trailing
                              : ExcludeFocus(
                                  child: ExcludeSemantics(child: trailing),
                                ),
                        ),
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
                  );
                },
              ),
            ),
            if (subtitleBelow)
              Padding(
                padding: EdgeInsetsDirectional.only(
                  start: widget.horizontalPadding + leadingSpacing,
                  end: widget.horizontalPadding,
                  bottom: 10,
                ),
                child: ExcludeSemantics(child: subtitleText),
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
            excludeFromSemantics: true,
            onTapDown: (_) => setState(() => _pressed = true),
            onTapUp: (_) => setState(() => _pressed = false),
            onTapCancel: () => setState(() => _pressed = false),
            onLongPress: widget.onLongPress,
            onTap: widget.onTap == null ? null : activate,
            child: rowContent,
          );

    final control = Semantics(
      button: toggled == null && widget.onTap != null,
      toggled: toggled,
      enabled: toggled == null ? null : widget.onTap != null,
      selected: widget.selected,
      explicitChildNodes: trailing != null && toggled == null,
      label: (widget.subtitle?.isEmpty ?? true)
          ? widget.title
          : '${widget.title}，${widget.subtitle}',
      onTap: widget.onTap == null ? null : activate,
      onLongPress: widget.onLongPress,
      child: wrapped,
    );
    return widget.onTap == null
        ? control
        : OxKeyboardAction(onActivate: activate, child: control);
  }
}
