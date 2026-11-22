import 'package:material_ui/material_ui.dart';
import 'widgets/agent_row.dart';
import 'widgets/agent_detail_page.dart';
import 'package:orionekox/core/widgets/ox_page_route.dart';

class PaperInkAgentListPage extends StatelessWidget {
  const PaperInkAgentListPage({super.key});

  static const _agents = [
    PaperInkAgentData(
      id: 'ag_01',
      name: '总编校对',
      initials: '校',
      model: 'Claude 3.7 Sonnet',
      statusLabel: '就绪',
      isActive: true,
      inheritsGlobalModel: true,
      persona: '负责长文结构审查、术语一致性与引文核对。',
      tools: ['文件读取', '网页检索'],
      memoryScope: '跨会话项目记忆',
    ),
    PaperInkAgentData(
      id: 'ag_02',
      name: '史料归档',
      initials: '档',
      model: 'DeepSeek-R1',
      statusLabel: '休眠',
      isActive: false,
      inheritsGlobalModel: false,
      persona: '按时间线整理原始笔记与多语种文献摘录。',
      tools: ['文件读取', '文件写入'],
      memoryScope: '仅当前会话',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final paper = isDark ? const Color(0xFF171614) : const Color(0xFFF7F4EC);
    final ink = isDark ? const Color(0xFFEBE6DC) : const Color(0xFF1C1B18);

    return Scaffold(
      backgroundColor: paper,
      appBar: AppBar(
        backgroundColor: paper,
        foregroundColor: ink,
        elevation: 0,
        title: const Text('Agent 名录'),
        actions: [
          IconButton(
            tooltip: '新建 Agent',
            onPressed: () => Navigator.push(
              context,
              OxPageRoute<void>(
                builder: (_) => const PaperInkNewAgentWizard(),
              ),
            ),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: ListView.builder(
        itemCount: _agents.length,
        itemBuilder: (context, index) => PaperInkAgentRow(
          agent: _agents[index],
          onTap: () => Navigator.push(
            context,
            OxPageRoute<void>(
              builder: (_) => PaperInkAgentDetailPage(agent: _agents[index]),
            ),
          ),
        ),
      ),
    );
  }
}
