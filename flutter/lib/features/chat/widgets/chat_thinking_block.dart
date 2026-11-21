import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:ox_chat/ox_chat.dart';

class ChatThinkingBlock extends StatelessWidget {
  const ChatThinkingBlock({
    super.key,
    required this.text,
    required this.expanded,
    required this.onToggle,
    this.durationLabel,
    this.streaming = false,
  });

  final String text;
  final bool expanded;
  final VoidCallback onToggle;
  final String? durationLabel;
  final bool streaming;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return OxThinkingAccordion(
      content: text,
      expanded: expanded,
      onToggle: onToggle,
      durationLabel: durationLabel,
      streaming: streaming,
      surfaceColor: t.colors.surfaceSubtle,
      borderColor: t.colors.borderDefault,
      accentColor: t.colors.brandPrimary,
      headerTextStyle: t.typography.topBarSubtitle,
      bodyTextStyle: t.typography.bodyMuted,
      borderRadius: t.radius.chipBorderRadius.topLeft.x,
    );
  }
}
