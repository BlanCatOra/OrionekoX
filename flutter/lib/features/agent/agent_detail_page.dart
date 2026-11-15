import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent/agent_stats_page.dart';
import 'package:orionekox/features/agent/persona_editor_page.dart';

class AgentDetailPage extends StatelessWidget {
  const AgentDetailPage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: 'Agent 详情',
      subtitle: 'researcher · 在线',
      children: [
        OxCard(
          highlighted: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('文献与综述助手', style: t.typography.cardTitle),
              SizedBox(height: sp.xs),
              Text('深度检索 · 结构化摘要 · 来源核验', style: t.typography.bodyMuted),
              SizedBox(height: sp.sm),
              const Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OxBadge(label: 'gemini-2.5-pro', tone: OxBadgeTone.accent),
                  OxBadge(label: '42 次对话', tone: OxBadgeTone.neutral),
                  OxBadge(label: '记忆 18 条', tone: OxBadgeTone.success),
                ],
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(
                title: '结构化人设编辑器',
                subtitle: '分段提示词、变量插入与版本历史',
                trailing: Icon(Icons.chevron_right, size: 18, color: t.colors.inkMuted),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const PersonaEditorPage(),
                  ),
                ),
              ),
              OxListTile(
                title: '使用统计',
                subtitle: 'Token 消耗、工具调用与活跃时段',
                trailing: Icon(Icons.chevron_right, size: 18, color: t.colors.inkMuted),
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const AgentStatsPage(),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
