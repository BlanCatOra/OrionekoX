import 'dart:convert';

import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_prompt_profiles.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/core/widgets/ox_document_comparison.dart';

part 'prompt_profile_comparison.dart';

String oxProfileRuleLabel(OxProfileRule rule) {
  if (rule.providerDefault) {
    return '服务商默认 · ${rule.provider.isEmpty ? '任意' : rule.provider}';
  }
  if (rule.globalDefault) return '此 Agent 的后备';
  return [
    rule.provider,
    rule.model,
    rule.reasoning,
    rule.source,
  ].map((v) => v.isEmpty ? '*' : v).join(' / ');
}

Future<OxPromptProfiles?> showOxPromptProfileImport(
  BuildContext context, {
  required String agentName,
  required OxPromptProfiles draft,
  required OxPromptProfiles bundle,
  required OxProfileContext matchContext,
}) {
  OxPromptProfiles? merged;
  String? conflict;
  try {
    merged = draft.mergeBundle(bundle);
  } on FormatException catch (error) {
    conflict = error.message;
  }
  final match = bundle.select(matchContext);
  final blockCount = bundle.profiles.fold<int>(
    0,
    (n, p) => n + p.blocks.length,
  );
  final byProfile = <String, List<OxProfileRule>>{};
  for (final rule in bundle.rules) {
    (byProfile[rule.profileId] ??= []).add(rule);
  }
  return OxSheet.show<OxPromptProfiles>(
    context,
    title: '预览配置集',
    bodyHandlesScroll: true,
    child: Builder(
      builder: (sheet) {
        final t = OxThemeScope.of(sheet);
        return CustomScrollView(
          shrinkWrap: true,
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('导入到「$agentName」', style: t.typography.cardTitle),
                  Text(
                    '${bundle.profiles.length} 份配置 · $blockCount 个块 · ${bundle.rules.length} 条规则',
                    style: t.typography.body,
                  ),
                  Text(
                    '使用匹配规则 · ${bundle.enabled ? '开启' : '关闭'}\n允许请求附带召回摘要 · ${bundle.includeRecall ? '开启' : '关闭'}',
                    style: t.typography.bodyMuted,
                  ),
                  Text(
                    match == null
                        ? '按导入设置，当前对话沿用已有的人设。'
                        : '按导入设置，当前对话匹配「${match.profile.name}」。',
                    style: t.typography.body,
                  ),
                  OxListTile(
                    title: '对照当前草稿',
                    showChevron: true,
                    onTap: () => OxSheet.show<void>(
                      sheet,
                      title: '对照当前草稿',
                      bodyHandlesScroll: true,
                      child: _ProfileComparison(
                        draft: draft,
                        bundle: bundle,
                        merged: merged,
                      ),
                    ),
                  ),
                  SizedBox(height: t.spacing.sm),
                ],
              ),
            ),
            SliverList.builder(
              itemCount: bundle.profiles.length,
              itemBuilder: (ctx, index) {
                final profile = bundle.profiles[index];
                final rules = byProfile[profile.id] ?? const <OxProfileRule>[];
                return Material(
                  type: MaterialType.transparency,
                  child: ExpansionTile(
                    key: PageStorageKey(profile.id),
                    tilePadding: EdgeInsets.zero,
                    expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                    title: Text(profile.name, style: t.typography.cardTitle),
                    subtitle: Text(
                      'v${profile.version} · ${profile.blocks.length} 个块 · ${rules.length} 条规则',
                      style: t.typography.bodyMuted,
                    ),
                    children: [
                      Builder(
                        builder: (_) => ListBody(
                          children: [
                            for (final rule in rules)
                              Text(
                                '${oxProfileRuleLabel(rule)} · 优先级 ${rule.priority}',
                                style: t.typography.body,
                              ),
                            for (final block in profile.blocks)
                              Padding(
                                padding: EdgeInsets.only(top: t.spacing.xs),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${oxProfileBlockNames[block.key]} · ${block.enabled ? '启用' : '关闭'}',
                                      style: t.typography.body,
                                    ),
                                    if (block.content.isNotEmpty)
                                      Text(
                                        block.content.length <= 256
                                            ? block.content
                                            : '${block.content.characters.take(256)}…',
                                        maxLines: 4,
                                        overflow: TextOverflow.ellipsis,
                                        style: t.typography.bodyMuted,
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(height: t.spacing.sm),
                  Text(
                    '合并会保留草稿中的其他配置、规则及两个开关。整套还原将替换当前草稿的 ${draft.profiles.length} 份配置、匹配规则和开关。返回编辑页保存后生效。',
                    style: t.typography.bodyMuted,
                  ),
                  if (conflict != null)
                    Text(conflict, style: t.typography.body),
                  SizedBox(height: t.spacing.sm),
                  Wrap(
                    spacing: t.spacing.xs,
                    runSpacing: t.spacing.xs,
                    children: [
                      OxButton(
                        label: '合并到草稿',
                        onPressed: merged == null
                            ? null
                            : () => Navigator.pop(sheet, merged),
                      ),
                      OxButton(
                        label: '整套还原到草稿',
                        tone: OxButtonTone.secondary,
                        onPressed: () => Navigator.pop(sheet, bundle),
                      ),
                      OxButton(
                        label: '取消',
                        tone: OxButtonTone.ghost,
                        onPressed: () => Navigator.pop(sheet),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}
