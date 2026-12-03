import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

String promptScopeLabel(OxAppProviders providers, List<String>? agentIds) {
  if (agentIds == null) return '全部 Agent';
  if (agentIds.isEmpty) return '未选择 Agent';
  if (agentIds.length == 1) {
    return providers.activeAgentById(agentIds.single)?.name ?? '所选 Agent 不可用';
  }
  return '已选 ${agentIds.length} 个 Agent';
}

/// 关闭面板返回 null。确定后 agentIds 为 null 表示全部，为空表示不应用。
Future<({List<String>? agentIds})?> showPromptScope(
  BuildContext context,
  OxAppProviders providers,
  List<String>? agentIds,
) {
  var all = agentIds == null;
  final selected = <String>{...?agentIds};
  final agents = {for (final a in providers.agents) a.id: a};
  final archived = {for (final a in providers.archivedAgents) a.id: a};
  final ids = {...agents.keys, ...selected}.toList();
  final names = <String>{}, duplicates = <String>{};
  for (final a in agents.values) {
    if (!names.add(a.name)) duplicates.add(a.name);
  }
  return OxSheet.show<({List<String>? agentIds})>(
    context,
    title: '适用范围',
    bodyHandlesScroll: true,
    child: StatefulBuilder(
      builder: (ctx, update) {
        final t = OxThemeScope.of(ctx);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: ListView.builder(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                itemCount: all ? 1 : 1 + ids.length,
                itemBuilder: (ctx, index) {
                  if (index == 0) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        OxSegmentedControl<bool>(
                          items: const [
                            OxSegmentItem(value: true, label: '全部 Agent'),
                            OxSegmentItem(value: false, label: '指定 Agent'),
                          ],
                          selectedValue: all,
                          onChanged: (v) => update(() => all = v),
                        ),
                        SizedBox(height: t.spacing.sm),
                        Text(
                          all
                              ? '包括以后新增的 Agent。'
                              : selected.isEmpty
                              ? '未选择 Agent，暂不应用。'
                              : '仅应用于所选的 ${selected.length} 个 Agent。',
                          style: t.typography.bodyMuted,
                        ),
                      ],
                    );
                  }
                  final id = ids[index - 1];
                  final a = agents[id] ?? archived[id];
                  final checked = selected.contains(id);
                  return OxListTile(
                    key: ValueKey(id),
                    horizontalPadding: 0,
                    title: a?.name ?? '已移除的 Agent',
                    wrapTitle: true,
                    subtitle: a == null
                        ? id
                        : a.archived
                        ? '已归档'
                        : duplicates.contains(a.name)
                        ? id
                        : null,
                    leading: a == null
                        ? null
                        : OxAvatar(
                            name: a.name,
                            avatarSpec: a.avatar,
                            size: 22,
                            isAssistant: true,
                          ),
                    trailing: Icon(
                      checked
                          ? Icons.check_box_rounded
                          : Icons.check_box_outline_blank_rounded,
                      color: checked
                          ? t.colors.brandPrimary
                          : t.colors.contentSecondary,
                    ),
                    toggled: checked,
                    showDivider: index < ids.length,
                    onTap: () => update(() {
                      if (!selected.remove(id)) selected.add(id);
                    }),
                  );
                },
              ),
            ),
            SizedBox(height: t.spacing.md),
            OxButton(
              label: '确定',
              expanded: true,
              onPressed: () => Navigator.of(
                ctx,
              ).pop((agentIds: all ? null : selected.toList(growable: false))),
            ),
          ],
        );
      },
    ),
  );
}
