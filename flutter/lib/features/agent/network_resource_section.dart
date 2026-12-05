import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/agents/ox_network_resources.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent/casual_dictionary_sheet.dart';
import 'package:orionekox/features/agent/prompt_preview_sheet.dart';

/// 共享的「网络资源」内置提示词组合包与梗词库板块。
///
/// 在「设置 -> 模型与 Agent -> 提示词插件」和「Skills 管理」中复用，
/// 保证开关状态、样式与预览体验一致。
class OxNetworkResourceSection extends StatelessWidget {
  const OxNetworkResourceSection({
    super.key,
    required this.providers,
    this.topPadding,
  });

  final OxAppProviders providers;
  final double? topPadding;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    return ListenableBuilder(
      listenable: providers,
      builder: (context, _) {
        final items = OxNetworkResources.items;
        final enabledCount =
            items.where((e) => providers.isNetworkResourceEnabled(e.id)).length;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OxSectionHeader(
              title: '网络资源',
              topPadding: topPadding ?? sp.lg,
              trailing: OxBadge(
                label: '已启用 $enabledCount/${items.length}',
                tone: enabledCount > 0
                    ? OxBadgeTone.accent
                    : OxBadgeTone.neutral,
              ),
            ),
            Padding(
              padding: EdgeInsets.only(bottom: sp.sm),
              child: Text(
                '支持工具索引时按需读取（skill_read），不支持工具索引时直接注入完整提示词。${OxNetworkResources.attributionNotice}',
                style: t.typography.bodyMuted,
              ),
            ),
            OxCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final (index, item) in items.indexed)
                    _NetworkResourceTile(
                      item: item,
                      enabled: providers.isNetworkResourceEnabled(item.id),
                      showDivider: index + 1 < items.length,
                      onToggle: (value) =>
                          providers.setNetworkResourceEnabled(item.id, value),
                      onOpenPreview: () => _openItemPreview(context, item),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _openItemPreview(
    BuildContext context,
    OxNetworkResourceItem item,
  ) async {
    if (item.isCasualDictionary) {
      await showCasualDictionary(context, providers);
      return;
    }
    final enabled = providers.isNetworkResourceEnabled(item.id);
    await showOxPromptDocument(
      context,
      title: item.title,
      text: item.promptBody,
      empty: '暂无正文',
      searchLabel: '查找内容',
      copyLabel: '复制提示词',
      copied: '已复制提示词',
      notes: [
        '当前状态：${enabled ? '已启用' : '未启用'}（支持索引时按需读取 ${item.moduleSkillName}，不支持时直接注入）',
        '来源：${item.sourceName} · ${item.license}',
        '仓库：${item.sourceRepo}',
      ],
      showLength: true,
    );
  }
}

class _NetworkResourceTile extends StatelessWidget {
  const _NetworkResourceTile({
    required this.item,
    required this.enabled,
    required this.showDivider,
    required this.onToggle,
    required this.onOpenPreview,
  });

  final OxNetworkResourceItem item;
  final bool enabled;
  final bool showDivider;
  final ValueChanged<bool> onToggle;
  final VoidCallback onOpenPreview;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return OxListTile(
      leading: Icon(
        item.isCasualDictionary
            ? Icons.forum_outlined
            : Icons.public_rounded,
        size: 19,
        color: enabled ? t.colors.brandPrimary : t.colors.contentSecondary,
      ),
      title: item.title,
      subtitle: '${item.category} · ${item.sourceName}\n${item.summary}',
      showDivider: showDivider,
      onTap: onOpenPreview,
      trailing: OxSwitch(
        value: enabled,
        semanticLabel: '${item.title}开关',
        onChanged: onToggle,
      ),
    );
  }
}
