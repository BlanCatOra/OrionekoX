import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';

class OxListTile extends StatelessWidget {
  const OxListTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.selected = false,
    this.showDivider = true,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool selected;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final c = t.colors;

    final row = Container(
      constraints: BoxConstraints(minHeight: t.components.rowMinHeight),
      decoration: showDivider
          ? BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: c.border,
                  width: 1.0,
                ),
              ),
            )
          : null,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: sp.lg, vertical: 16.0),
        child: Row(
          children: [
            if (leading != null) ...[
              leading!,
              SizedBox(width: sp.sm + 2),
            ],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: t.typography.body,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      subtitle!,
                      style: t.typography.bodyMuted,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[
              SizedBox(width: sp.sm),
              trailing!,
            ],
          ],
        ),
      ),
    );

    final Widget wrapped = onTap == null
        ? row
        : Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: t.radius.controlBorderRadius,
              onTap: onTap,
              child: row,
            ),
          );

    return Semantics(
      button: onTap != null,
      selected: selected,
      label: subtitle == null ? title : '$title，$subtitle',
      child: wrapped,
    );
  }
}
