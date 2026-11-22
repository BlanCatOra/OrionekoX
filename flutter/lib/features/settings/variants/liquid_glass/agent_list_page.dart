import 'package:material_ui/material_ui.dart';
import 'widgets/agent_row.dart';
import 'widgets/agent_detail_page.dart';
import 'package:orionekox/core/widgets/ox_page_route.dart';

class GlassAgentListPage extends StatelessWidget {
  const GlassAgentListPage({super.key});

  static const _agents = [
    GlassAgentData(
      id: 'gl_1',
      name: '日程简报助手',
      model: 'Claude 3.7 Sonnet',
      status: '在线',
      isOnline: true,
      isOverridden: false,
      persona: '汇总日程、待办与核心邮件摘要。',
      memoryScope: '全局记忆',
    ),
    GlassAgentData(
      id: 'gl_2',
      name: '创意伴侣',
      model: 'GPT-4.1',
      status: '待命',
      isOnline: false,
      isOverridden: true,
      persona: '协助视觉灵感发散与脚本润色。',
      memoryScope: '项目空间',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0B101B) : const Color(0xFFDCE7F3);

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text('Agent 浮层'),
        actions: [
          IconButton(
            tooltip: '新建 Agent',
            onPressed: () => Navigator.push(
              context,
              OxPageRoute<void>(
                builder: (_) => const GlassNewAgentWizard(),
              ),
            ),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: ListView.builder(
        itemCount: _agents.length,
        itemBuilder: (context, index) => GlassAgentRow(
          agent: _agents[index],
          onTap: () => Navigator.push(
            context,
            OxPageRoute<void>(
              builder: (_) => GlassAgentDetailPage(agent: _agents[index]),
            ),
          ),
        ),
      ),
    );
  }
}
