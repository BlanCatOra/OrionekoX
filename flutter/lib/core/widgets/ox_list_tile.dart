import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_icons.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

class OxListTile extends StatefulWidget {
  const OxListTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.selected = false,
    this.showDivider = true,
    this.showChevron = false,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool selected;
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
    final hasTap = widget.onTap != null;

    final rowContent = ConstrainedBox(
      constraints: BoxConstraints(minHeight: t.components.rowMinHeight),
      child: AnimatedContainer(
        duration: motion.scale(const Duration(milliseconds: 110)),
        color: _pressed && hasTap
            ? c.inkPrimary.withValues(alpha: 0.045)
            : (widget.selected
                ? c.accentSoft.withValues(alpha: 0.55)
                : const Color(0x00000000)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 15.0,
                vertical: 11.5,
              ),
              child: Row(
                children: [
                  if (widget.leading != null) ...[
                    widget.leading!,
                    SizedBox(width: sp.sm + 2),
                  ],
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: t.typography.body.copyWith(
                            fontSize: 14.5,
                            height: 1.38,
                            color: widget.selected ? c.accent : c.inkPrimary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (widget.subtitle != null &&
                            widget.subtitle!.isNotEmpty) ...[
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
                  if (widget.trailing != null) ...[
                    SizedBox(width: sp.sm),
                    widget.trailing!,
                  ],
                  if (widget.showChevron) ...[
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
                    color: c.border.withValues(alpha: 0.72),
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
            onTap: () {
              OxHaptics.trigger(
                OxHapticKind.tap,
                enabled: motion.hapticsEnabled,
              );
              widget.onTap?.call();
            },
            child: rowContent,
          );

    return Semantics(
      button: hasTap,
      selected: widget.selected,
      explicitChildNodes: widget.trailing != null,
      label: widget.subtitle == null
          ? widget.title
          : '${widget.title}，${widget.subtitle}',
      child: wrapped,
    );
  }
}
