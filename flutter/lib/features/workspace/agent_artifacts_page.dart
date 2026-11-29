import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

import 'workspace_page.dart';

/// 打开指定 Agent 在共享工作区内保存的作品。
Future<void> showOxAgentArtifacts(
  BuildContext context, {
  required OxAppProviders providers,
  required String agentId,
}) {
  return OxSheet.show<void>(
    context,
    title: '作品库',
    bodyHandlesScroll: true,
    child: _AgentArtifacts(providers: providers, agentId: agentId),
  );
}

class _AgentArtifacts extends StatelessWidget {
  const _AgentArtifacts({required this.providers, required this.agentId});

  final OxAppProviders providers;
  final String agentId;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final store = providers.workspaceStore;
    return ListenableBuilder(
      listenable: Listenable.merge([store, providers]),
      builder: (context, _) {
        final agent = providers.activeAgentById(agentId);
        if (agent == null) {
          return SingleChildScrollView(
            child: Text('Agent 资料已不可用。', style: t.typography.bodyMuted),
          );
        }
        final files =
            store.files.indexed
                .where(
                  (entry) =>
                      entry.$2.isArtifact &&
                      entry.$2.artifactSource?.agentId == agentId,
                )
                .toList()
              ..sort((a, b) {
                final aTime = a.$2.publication?.publishedAtMs ?? 0;
                final bTime = b.$2.publication?.publishedAtMs ?? 0;
                return aTime == bTime
                    ? b.$1.compareTo(a.$1)
                    : bTime.compareTo(aTime);
              });
        return ListView.builder(
          primary: false,
          shrinkWrap: true,
          padding: EdgeInsets.only(bottom: t.spacing.sm),
          itemCount: 1 + (files.isEmpty ? 1 : files.length),
          itemBuilder: (itemContext, index) {
            if (index == 0) {
              return Padding(
                padding: EdgeInsets.only(bottom: t.spacing.sm),
                child: Text(
                  agent.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: t.typography.label,
                ),
              );
            }
            if (files.isEmpty) {
              return Text('暂无作品', style: t.typography.bodyMuted);
            }
            final file = files[index - 1].$2;
            return OxListTile(
              key: ValueKey(file.path),
              title: file.path,
              subtitle: _statusOrDate(itemContext, file),
              leading: const Icon(Icons.description_outlined, size: 19),
              showDivider: index != files.length,
              showChevron: true,
              onTap: () => showOxWorkspaceArtifact(
                context,
                providers: providers,
                path: file.path,
                publicationId: file.publication?.id,
                expectedSource: file.artifactSource,
              ),
            );
          },
        );
      },
    );
  }

  String? _statusOrDate(BuildContext context, OxWorkspaceFile file) {
    if (!file.status.usable) return file.status.label;
    final publication = file.publication;
    if (publication == null) return null;
    return MaterialLocalizations.of(context).formatMediumDate(
      DateTime.fromMillisecondsSinceEpoch(publication.publishedAtMs),
    );
  }
}
