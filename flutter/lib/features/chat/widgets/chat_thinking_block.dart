import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';

class ChatThinkingBlock extends StatelessWidget {
  const ChatThinkingBlock({
    super.key,
    required this.text,
    required this.expanded,
    required this.onToggle,
  });

  final String text;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onToggle,
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: sp.xs),
            child: Row(
              children: [
                Icon(
                  expanded ? Icons.expand_less : Icons.expand_more,
                  size: 16,
                  color: t.colors.inkMuted,
                ),
                SizedBox(width: sp.xs),
                Expanded(
                  child: Text(
                    expanded ? '收起思考过程' : '展开思考过程',
                    style: t.typography.topBarSubtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
        OxCollapsible(
          expanded: expanded,
          child: Container(
            width: double.infinity,
            padding: EdgeInsets.all(sp.sm),
            decoration: BoxDecoration(
              color: t.colors.surfaceSubtle,
              borderRadius: t.radius.chipBorderRadius,
            ),
            child: Text(text, style: t.typography.bodyMuted),
          ),
        ),
      ],
    );
  }
}
