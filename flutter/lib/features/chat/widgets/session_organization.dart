import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_session_archive.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

import '../chat_runtime_state.dart';

String sessionOrganizationLabel(OxChatSessionMeta session) {
  final voice = session.sessionKind == OxSessionKind.assistantEphemeral;
  if (session.isArchived) {
    final summary = session.archiveSummaryStatus;
    if (summary == 'pending') return '正在整理摘要…';
    if (summary == 'indexed') {
      return voice ? '语音对话 · 已入记忆库' : '已入记忆库';
    }
    if (summary == 'local') {
      return voice ? '语音对话 · 已生成本地提要' : '已生成本地提要';
    }
    if (summary == 'failed') return voice ? '语音对话 · 摘要待重试' : '摘要待重试';
    return voice ? '语音对话 · 已封存' : '已封存原文';
  }
  if (voice) return '语音对话';
  return session.isPinned ? '已置顶' : '';
}

bool organizeChatSessions(
  BuildContext context,
  OxChatRuntimeController runtime,
  List<OxChatSessionMeta> sessions,
  OxSessionAction action,
) {
  try {
    final expanded = <OxChatSessionMeta>{};
    for (final s in sessions) {
      final family = runtime.branchFamilyOf(s.id);
      if (family.isEmpty) {
        expanded.add(s);
      } else {
        expanded.addAll(family);
      }
    }
    runtime.organizeSessions(expanded, action);
    OxToast.show(
      context,
      '已${action.label} ${sessions.length} 个对话',
      tone: OxToastTone.success,
    );
    return true;
  } on StateError catch (e) {
    OxToast.show(context, e.message, tone: OxToastTone.error);
    return false;
  }
}

List<OxSessionAction> organizationActions(List<OxChatSessionMeta> sessions) {
  if (sessions.isEmpty) return [];
  if (sessions.every((s) => s.isArchived)) return [OxSessionAction.restore];
  if (sessions.any((s) => s.isArchived)) {
    return [OxSessionAction.archive, OxSessionAction.restore];
  }
  return [
    sessions.every((s) => s.isPinned)
        ? OxSessionAction.unpin
        : OxSessionAction.pin,
    OxSessionAction.archive,
  ];
}

class SessionOrganizationBar extends StatelessWidget {
  const SessionOrganizationBar({
    super.key,
    required this.sessions,
    required this.runtime,
    required this.visible,
    required this.onChanged,
  });
  final List<OxChatSessionMeta> sessions;
  final OxChatRuntimeController runtime;
  final Set<String> visible;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    Widget button(OxSessionAction action) {
      final targets = sessions
          .where((s) => s.isArchived == (action == OxSessionAction.restore))
          .toList();
      final hidden = targets.where((s) => !visible.contains(s.id)).length;
      return OxButton(
        label: sessions.length == targets.length
            ? action.label
            : '${action.label} ${targets.length}',
        tone: OxButtonTone.secondary,
        expanded: true,
        onPressed: () async {
          if (hidden > 0) {
            final yes = await OxDialog.confirm(
              context,
              title: '${action.label}对话',
              message:
                  '选中的 ${targets.length} 个对话里有 $hidden 个在筛选结果外，要一起${action.label}吗？',
              confirmLabel: action.label,
            );
            if (!yes || !context.mounted) return;
          }
          if (organizeChatSessions(context, runtime, targets, action)) {
            onChanged();
          }
        },
      );
    }

    final actions = organizationActions(sessions);
    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: t.spacing.pageHorizontal,
            vertical: t.spacing.sm,
          ),
          child: Row(
            children: [
              for (final (index, action) in actions.indexed) ...[
                if (index > 0) SizedBox(width: t.spacing.sm),
                Expanded(child: button(action)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
