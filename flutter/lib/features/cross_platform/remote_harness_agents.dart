import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

List<OxAgentSummary> remoteHarnessAgents(
  OxAppProviders providers, {
  bool requireAuth = false,
  bool includeDesktop = false,
}) => providers.agents.where((agent) {
  if (!providers.agentUsesHarness(agent) || agent.harness == 'fake') return false;
  final config = providers.resolveHarnessConfig(agent);
  if (config.usesDesktop) {
    return includeDesktop &&
        (defaultTargetPlatform == TargetPlatform.linux ||
            defaultTargetPlatform == TargetPlatform.windows) &&
        config.isConfigured;
  }
  return !config.usesManagedHost &&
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
    subtitle: agent.harnessEndpoint == oxDesktopHarnessEndpoint
        ? '本机项目'
        : OxAppProviders.harnessEndpointOrigin(agent.harnessEndpoint),
    leading: Icon(
      selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
    ),
    trailing: trailing,
    selected: selected,
    onTap: onTap,
  );
}
