import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_chat_transcript_import.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

/// 确认会话来源、归属和标题后导入。已有同版本的对话直接打开。
Future<OxChatSessionMeta?> showTranscriptImport(
  BuildContext context, {
  required OxChatRuntimeController runtime,
  required OxAppProviders? providers,
  required String initialAgentId,
  required List<OxImportedTranscript> documents,
  Future<void> Function()? verifyCopy,
  ValueListenable<bool>? sourceAvailable,
}) async {
  final copy = verifyCopy != null;
  var agentId = initialAgentId;
  var selected = documents.indexWhere((d) => d.unavailable.isEmpty);
  if (selected < 0) selected = 0;
  final titles = <String, String>{};
  final agents = providers?.agents ?? const <OxAgentSummary>[];
  Object? connectionFor(OxAppProviders config, OxAgentSummary agent) =>
      config.agentUsesHarness(agent)
      ? config.resolveHarnessConfig(agent).memoryBinding
      : config.resolveProviderForAgent(agent);
  final targets = {
    if (copy && providers != null)
      for (final agent in agents)
        agent.id: (agent, connectionFor(providers, agent)),
  };
  bool currentTarget() {
    if (!copy || providers == null) return true;
    final agent = providers.activeAgentById(agentId);
    return agent != null &&
        targets[agent.id] == (agent, connectionFor(providers, agent));
  }

  final theme = OxThemeScope.of(context);
  OxTranscriptImportMatch? confirmedMatch;
  var saveNewVersion = false;
  Widget guardSource(Widget child) => sourceAvailable == null
      ? child
      : ValueListenableBuilder<bool>(
          valueListenable: sourceAvailable,
          child: child,
          builder: (_, available, form) =>
              available ? form! : const Text('当前对话或连接已更改。'),
        );
  final confirmed = await OxSheet.show<bool>(
    context,
    title: copy ? '导入独立聊天副本' : '导入对话',
    child: guardSource(StatefulBuilder(
      builder: (context, update) {
        final doc = documents[selected];
        final firstMessage =
            doc.rows.where((row) => row.user).firstOrNull ??
            doc.rows.firstOrNull;
        final match = runtime.transcriptImportMatch(agentId, doc);
        final existing = match?.session;
        final canSaveVersion = match?.canSaveVersion ?? false;
        final previousCount = match?.previousSourceCount;
        final existingNote = switch ((existing, canSaveVersion, previousCount)) {
          (null, _, _) => null,
          (final session?, true, final count?) =>
            '来源内容已更新。「${session.title}」导入时有 $count 条。',
          (final session?, true, null) => '已有同源会话「${session.title}」。',
          (final session?, false, _) => copy
              ? '此版本已保存到「${session.title}」。'
              : '此文件已导入到「${session.title}」。',
        };
        void confirm({bool save = false}) {
          confirmedMatch = match;
          saveNewVersion = save;
          Navigator.pop(context, true);
        }
        final title =
            titles[doc.digest] ??
            (doc.title.trim().isEmpty ? '导入的对话' : doc.title);
        final owner = '归属 Agent · ${runtime.agentLabelOf(agentId)}';
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (documents.length > 1)
              OxButton(
                label:
                    '选择会话 · ${selected + 1}/${documents.length} · ${doc.title}',
                tone: OxButtonTone.secondary,
                onPressed: () async {
                  final index = await _chooseTranscriptItem(
                    context,
                    title: '选择要导入的会话',
                    count: documents.length,
                    selected: selected,
                    label: (i) => documents[i].title,
                    detail: (i) => documents[i].unavailable.isEmpty
                        ? '${documents[i].rows.length} 条消息'
                        : documents[i].unavailable,
                  );
                  if (context.mounted && index != null) {
                    update(() => selected = index);
                  }
                },
              ),
            if (agents.length > 1)
              OxButton(
                label: owner,
                tone: OxButtonTone.ghost,
                onPressed: () async {
                  final index = await _chooseTranscriptItem(
                    context,
                    title: '选择归属 Agent',
                    count: agents.length,
                    selected: agents.indexWhere((a) => a.id == agentId),
                    label: (i) => agents[i].name,
                  );
                  if (context.mounted && index != null) {
                    update(() => agentId = agents[index].id);
                  }
                },
              )
            else
              Text(owner, style: theme.typography.body),
            SizedBox(height: theme.spacing.xs),
            if (doc.unavailable.isNotEmpty)
              Text(doc.unavailable, style: theme.typography.body)
            else ...[
              Text(
                doc.operit
                    ? '所选会话有 ${doc.rows.length} 条记录'
                    : copy
                    ? '副本包含 ${doc.rows.length} 条消息'
                    : '文件中有 ${doc.rows.length} 条消息',
                style: theme.typography.bodyMuted,
              ),
              if (firstMessage != null && (existing == null || canSaveVersion)) ...[
                SizedBox(height: theme.spacing.xs),
                Text(
                  firstMessage.text.characters.take(120).toString(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.typography.body,
                ),
              ],
              if (doc.previewNote.isNotEmpty)
                Text(doc.previewNote, style: theme.typography.bodyMuted),
              if (doc.alternatives > 0)
                Text(
                  '仅导入当时显示的回复，另有 ${doc.alternatives} 个备选版本。',
                  style: theme.typography.bodyMuted,
                ),
              if (doc.emptyMessages > 0)
                Text(
                  '已略过 ${doc.emptyMessages} 条无可见正文的消息。',
                  style: theme.typography.bodyMuted,
                ),
              SizedBox(height: theme.spacing.md),
              if (existing == null || canSaveVersion)
                OxTextField(
                  key: ValueKey(doc.digest),
                  label: '会话标题',
                  initialValue: title,
                  onChanged: (value) =>
                      update(() => titles[doc.digest] = value),
                ),
              if (canSaveVersion) SizedBox(height: theme.spacing.xs),
              if (existingNote != null)
                Text(existingNote, style: theme.typography.body),
              SizedBox(height: theme.spacing.md),
              if (canSaveVersion)
                OxButton(
                  label: '另存为新会话',
                  onPressed: title.trim().isNotEmpty
                      ? () => confirm(save: true)
                      : null,
                ),
              OxButton(
                label: existing == null ? '导入并打开' : '打开已有会话',
                tone: canSaveVersion
                    ? OxButtonTone.secondary
                    : OxButtonTone.primary,
                onPressed: existing != null || title.trim().isNotEmpty
                    ? () => confirm()
                    : null,
              ),
            ],
            OxButton(
              label: '取消',
              tone: OxButtonTone.ghost,
              onPressed: () => Navigator.pop(context),
            ),
          ],
        );
      },
    )),
  );

  if (!context.mounted ||
      confirmed != true ||
      ModalRoute.isCurrentOf(context) == false) {
    return null;
  }
  void requireTarget() {
    if (sourceAvailable?.value == false) throw const FormatException('当前对话或连接已更改。');
    if (!currentTarget()) throw const FormatException('所选 Agent 的配置已更改，请重新选择。');
  }

  requireTarget();
  if (verifyCopy != null) {
    await verifyCopy();
    if (!context.mounted || ModalRoute.isCurrentOf(context) == false) {
      return null;
    }
    requireTarget();
  }
  final doc = documents[selected];
  if (confirmedMatch != runtime.transcriptImportMatch(agentId, doc)) {
    throw const FormatException('已有会话发生变化，请重新确认。');
  }
  return runtime.importTranscript(
    doc,
    agentId: agentId,
    title: titles[doc.digest] ?? doc.title,
    saveNewVersion: saveNewVersion,
  );
}

Future<int?> _chooseTranscriptItem(
  BuildContext context, {
  required String title,
  required int count,
  required int selected,
  required String Function(int) label,
  String Function(int)? detail,
}) {
  final theme = OxThemeScope.of(context);
  var shown = List<int>.generate(count, (i) => i);
  return OxSheet.show<int>(
    context,
    title: title,
    child: StatefulBuilder(
      builder: (context, update) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (count > 8)
            OxTextField(
              label: '搜索',
              onChanged: (value) => update(() {
                final query = value.trim().toLowerCase();
                shown = [
                  for (var i = 0; i < count; i++)
                    if (label(i).toLowerCase().contains(query)) i,
                ];
              }),
            ),
          if (shown.isEmpty)
            Text('没有匹配项', style: theme.typography.bodyMuted)
          else
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .44,
              ),
              child: Material(
                type: MaterialType.transparency,
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: shown.length,
                  itemBuilder: (context, pos) {
                    final i = shown[pos];
                    return ListTile(
                      title: Text(label(i)),
                      subtitle: detail == null ? null : Text(detail(i)),
                      selected: i == selected,
                      trailing: i == selected ? const Icon(Icons.check) : null,
                      onTap: () => Navigator.pop(context, i),
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
