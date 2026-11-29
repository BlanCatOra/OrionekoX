import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_agent_reading_store.dart';

class AgentReadingStatus extends StatelessWidget {
  const AgentReadingStatus({
    super.key,
    required this.item,
    required this.onTap,
  });

  final OxAgentReadingItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = OxThemeScope.of(context);
    final title = '正在读《${item.title}》';
    final style = tokens.typography.label.copyWith(
      color: tokens.colors.contentPrimary,
    );
    return Semantics(
      label: title,
      button: true,
      liveRegion: true,
      excludeSemantics: true,
      onTap: onTap,
      child: Tooltip(
        message: title,
        excludeFromSemantics: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: tokens.radius.controlBorderRadius,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.menu_book_outlined,
                    size: 16,
                    color: tokens.colors.brandPrimary,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
