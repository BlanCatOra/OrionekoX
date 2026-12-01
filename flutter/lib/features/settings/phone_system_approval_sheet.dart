import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/tools/ox_phone_system_tool.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

Future<void> showPhoneSystemApprovals(
  BuildContext context,
  OxAppProviders providers,
  String agentId,
) async {
  final agent = providers.activeAgentById(agentId);
  if (agent == null) return;
  await OxSheet.show<void>(
    context,
    title: '${agent.name} · 系统操作审批',
    child: ListenableBuilder(
      listenable: providers,
      builder: (context, _) {
        final theme = OxThemeScope.of(context);
        final available = providers.activeAgentById(agentId) != null;
        return OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final group in OxPhoneSystemApproval.values)
                Builder(
                  builder: (context) {
                    final policy = providers.phoneSystemApprovalFor(
                      agentId,
                      group,
                    );
                    return OxListTile(
                      title: group.label,
                      showChevron: available,
                      showDivider: group != OxPhoneSystemApproval.values.last,
                      trailing: Text(
                        policy.label,
                        style: theme.typography.label.copyWith(
                          color: switch (policy) {
                            OxToolPolicy.auto => theme.colors.statusSuccess,
                            OxToolPolicy.deny => theme.colors.statusError,
                            OxToolPolicy.ask => theme.colors.contentSecondary,
                          },
                        ),
                      ),
                      onTap: available
                          ? () => _chooseApproval(
                              context,
                              providers,
                              agentId,
                              group,
                            )
                          : null,
                    );
                  },
                ),
            ],
          ),
        );
      },
    ),
  );
}

Future<void> _chooseApproval(
  BuildContext context,
  OxAppProviders providers,
  String agentId,
  OxPhoneSystemApproval group,
) async {
  final owner = ModalRoute.of(context);
  final selected = await showOxSearchPicker(
    context,
    title: group.label,
    choices: {
      for (final policy in OxToolPolicy.values) policy.key: policy.label,
    },
    selectedId: providers.phoneSystemApprovalFor(agentId, group).key,
    searchHint: null,
    emptyLabel: '无可用选项',
    showIdentifiers: false,
    trigger: context,
  );
  if (selected == null || !context.mounted || owner?.isCurrent == false) return;
  try {
    providers.setPhoneSystemApproval(
      agentId,
      group,
      OxToolPolicy.fromKey(selected),
    );
  } on FormatException catch (error) {
    OxToast.show(context, error.message);
  } on Exception {
    OxToast.show(context, '审批设置保存失败，请重试。', tone: OxToastTone.error);
  }
}
