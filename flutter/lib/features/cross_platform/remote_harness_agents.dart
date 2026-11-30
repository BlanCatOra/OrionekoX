import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

List<OxAgentSummary> remoteHarnessAgents(
  OxAppProviders providers, {
  bool requireAuth = false,
}) => providers.agents.where((agent) {
  final config = providers.resolveHarnessConfig(agent);
  return providers.agentUsesHarness(agent) &&
      agent.harness != 'fake' &&
      !config.usesManagedHost &&
      (!requireAuth ||
          config.authHeaders().values.any((v) => v.trim().isNotEmpty)) &&
      OxAppProviders.harnessEndpointOrigin(config.endpoint) != null;
}).toList();

class OxRemoteHarnessAgentTile extends StatelessWidget {
  const OxRemoteHarnessAgentTile({
    super.key,
    required this.agent,
    required this.selected,
    required this.onTap,
    this.trailing,
  });

  final OxAgentSummary agent;
  final bool selected;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => OxListTile(
    title: agent.name,
    subtitle: OxAppProviders.harnessEndpointOrigin(agent.harnessEndpoint),
    leading: Icon(
      selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
    ),
    trailing: trailing,
    selected: selected,
    onTap: onTap,
  );
}
