import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class AgentAutoApproval extends StatelessWidget {
  const AgentAutoApproval(this.providers, this.agentId, {super.key});

  final OxAppProviders providers;
  final String agentId;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: providers,
    builder: (context, _) {
      final agent = providers.activeAgentById(agentId);
      if (agent == null || providers.agentUsesHarness(agent) ||
          providers.toolPermissionMode != OxToolPermissionMode.full) {
        return const SizedBox.shrink();
      }
      final label = '${agent.name} · 自动批准已启用的工具';
      return OxListTile(
        title: label,
        wrapTitle: true,
        horizontalPadding: 0,
        showDivider: false,
        trailing: OxSwitch(
          value: providers.automaticToolsFor(agentId),
          semanticLabel: label,
          onChanged: (value) => providers.setAutomaticTools(agentId, value),
        ),
      );
    },
  );
}
