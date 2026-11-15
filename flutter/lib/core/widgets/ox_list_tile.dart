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
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    final row = ConstrainedBox(
      constraints: BoxConstraints(minHeight: t.components.rowMinHeight),
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: sp.md, vertical: sp.sm + 2),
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
                    const SizedBox(height: 2),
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
