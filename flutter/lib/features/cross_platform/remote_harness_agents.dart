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
  if (!providers.agentUsesHarness(agent) || agent.harness == 'fake') {
    return false;
  }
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

Map<String, String> oxProjectDirectoryLabels(Iterable<String> directories) {
  final paths = directories
      .map((path) => path.trim())
      .where((path) => path.isNotEmpty)
      .toSet();
  final windowsPath = RegExp(r'^(?:[A-Za-z]:[\\/]|\\\\)');
  final segments = {
    for (final path in paths)
      path: (windowsPath.hasMatch(path) ? path.replaceAll('\\', '/') : path)
          .split('/')
          .where((piece) => piece.isNotEmpty)
          .toList(),
  };

  String label(String path, List<String> parts) {
    for (var count = 2; count < parts.length; count++) {
      final suffix = parts.skip(parts.length - count).join('/');
      final repeated = segments.entries.any((entry) {
        if (entry.key == path || entry.value.length < count) return false;
        return entry.value.skip(entry.value.length - count).join('/') == suffix;
      });
      if (!repeated) {
        return windowsPath.hasMatch(path) && path.contains('\\')
            ? '…\\${suffix.replaceAll('/', '\\')}'
            : '…/$suffix';
      }
    }
    return path;
  }

  final labels = {
    for (final entry in segments.entries)
      entry.key: label(entry.key, entry.value),
  };
  final compact = labels.map((path, label) {
    const maxCharacters = 40;
    final characters = label.characters;
    return MapEntry(
      path,
      characters.length > maxCharacters
          ? '…${characters.skip(characters.length - maxCharacters + 1)}'
          : label,
    );
  });
  final counts = <String, int>{};
  for (final candidate in compact.values) {
    counts.update(candidate, (count) => count + 1, ifAbsent: () => 1);
  }
  return compact.map(
    (path, label) => MapEntry(path, counts[label] == 1 ? label : labels[path]!),
  );
}

String oxBriefConnectionValue(String value, {int limit = 36}) {
  final characters = value.characters;
  final length = characters.length;
  if (length <= limit) return value;
  final first = (limit - 1) ~/ 2;
  final last = limit - 1 - first;
  return '${characters.take(first)}…${characters.skip(length - last)}';
}

Map<String, String> oxRemoteHostLabels(Iterable<OxAgentSummary> agents) {
  final targets = {
    for (final agent in agents)
      if (OxAppProviders.harnessCredentialTarget(agent.harnessEndpoint)
          case final String target)
        agent.id: target,
  };
  final groups = <String, List<String>>{};
  final labels = <String, String>{};
  for (final target in targets.values.toSet()) {
    final label = labels[target] = oxBriefConnectionValue(target, limit: 26);
    (groups[label] ??= []).add(target);
  }
  for (final group in groups.values.where((group) => group.length > 1)) {
    final pieces = [for (final target in group) target.characters.toList()];
    var prefix = 0;
    while (pieces.every(
      (part) => part.length > prefix && part[prefix] == pieces.first[prefix],
    )) {
      prefix++;
    }
    final start = prefix > 6 ? prefix - 6 : 0;
    const span = 24;
    for (final (index, part) in pieces.indexed) {
      final snippet = part.skip(start).take(span).join();
      labels[group[index]] =
          '${start > 0 ? '…' : ''}$snippet'
          '${part.length > start + span ? '…' : ''}';
    }
  }
  final occurrences = <String, int>{};
  for (final label in labels.values) {
    occurrences.update(label, (count) => count + 1, ifAbsent: () => 1);
  }
  return targets.map((id, target) {
    final label = labels[target]!;
    return MapEntry(id, occurrences[label] == 1 ? label : target);
  });
}

class OxRemoteHarnessAgentTile extends StatelessWidget {
  const OxRemoteHarnessAgentTile({
    super.key,
    required this.agent,
    required this.selected,
    required this.onTap,
    this.projectDirectoryLabel,
    this.hostLabel,
    this.trailing,
  });

  final OxAgentSummary agent;
  final bool selected;
  final VoidCallback onTap;
  final String? projectDirectoryLabel;
  final String? hostLabel;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final local = agent.harnessEndpoint == oxDesktopHarnessEndpoint;
    final host = local
        ? '本机项目'
        : OxAppProviders.harnessCredentialTarget(agent.harnessEndpoint);
    final directory = projectDirectoryLabel;
    final displayHost =
        hostLabel ?? (host == null ? null : oxBriefConnectionValue(host));
    final subtitle = directory == null
        ? displayHost
        : [
            if (directory.isNotEmpty) directory,
            if (displayHost != null && (!local || directory.isEmpty))
              displayHost,
            [
              oxHarnessLabel(agent.harness),
              oxBriefConnectionValue(agent.harnessModel.trim(), limit: 26),
            ].where((label) => label.isNotEmpty).join(' · '),
          ].join('\n');
    return OxListTile(
      title: agent.name,
      subtitle: subtitle,
      subtitleMaxLines: directory == null ? 3 : null,
      leading: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
      ),
      trailing: trailing,
      selected: selected,
      onTap: onTap,
    );
  }
}
