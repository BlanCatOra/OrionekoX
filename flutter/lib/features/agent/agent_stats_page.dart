import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class AgentStatsPage extends StatelessWidget {
  const AgentStatsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: 'Agent 使用统计',
      subtitle: '近 30 天汇总',
      children: [
        Row(
          children: [
            Expanded(
              child: OxCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('总对话数', style: t.typography.label),
                    SizedBox(height: sp.xs),
                    Text('42', style: t.typography.display),
                  ],
                ),
              ),
            ),
            SizedBox(width: sp.sm),
            Expanded(
              child: OxCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('工具调用', style: t.typography.label),
                    SizedBox(height: sp.xs),
                    Text('129', style: t.typography.display),
                  ],
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: sp.md),
        const OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              OxListTile(title: 'Token 消耗', subtitle: '输入 184k · 输出 62k'),
              OxListTile(title: '活跃时段', subtitle: '19:00 – 23:00（占比 64%）'),
            ],
          ),
        ),
      ],
    );
  }
}
