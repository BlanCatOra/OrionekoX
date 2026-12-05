import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

class ChatSessionSheetContent extends StatelessWidget {
  const ChatSessionSheetContent({
    super.key,
    required this.runtime,
    required this.onCreate,
    required this.onSelect,
    required this.onDelete,
  });

  final OxChatRuntimeController runtime;
  final VoidCallback onCreate;
  final void Function(String id) onSelect;
  final void Function(String id) onDelete;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        OxButton(label: '新建会话', expanded: true, onPressed: onCreate),
        SizedBox(height: t.spacing.sm),
        ...runtime.recentSessions.map(
          (s) => OxListTile(
            title: runtime.sessionLibraryTitle(s),
            subtitle: [s.agentId, runtime.sessionLibraryTimeLabel(s)].where((v) => v.isNotEmpty).join(' · '),
            trailing: s.id == runtime.activeSessionId
                ? const OxBadge(label: '当前', tone: OxBadgeTone.accent)
                : OxButton(
                    label: '删除',
                    tone: OxButtonTone.ghost,
                    onPressed: () => onDelete(s.id),
                  ),
            onTap: () => onSelect(s.id),
          ),
        ),
      ],
    );
  }
}
