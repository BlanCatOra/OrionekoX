import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';

/// 统一分组标题控件：对齐全局排版缩放、上下视觉节奏与可选右侧操作入口。
class OxSectionHeader extends StatelessWidget {
  const OxSectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.topPadding = 0.0,
    this.bottomPadding = 8.0,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final double topPadding;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;

    return Padding(
      padding: EdgeInsets.only(top: topPadding, bottom: bottomPadding),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: t.typography.label.copyWith(
                    color: c.contentSecondary,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.35,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle != null && subtitle!.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: t.typography.topBarSubtitle.copyWith(
                      color: c.inkMuted,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...<Widget>[
            SizedBox(width: sp.sm),
            trailing!,
          ],
        ],
      ),
    );
  }
}
