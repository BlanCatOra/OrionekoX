import 'package:material_ui/material_ui.dart';
import 'widgets/agent_row.dart';
import 'widgets/agent_detail_page.dart';
import 'package:orionekox/core/widgets/ox_page_route.dart';

class TerminalAgentListPage extends StatelessWidget {
  const TerminalAgentListPage({super.key});

  static const _agents = [
    TerminalAgentData(
      pid: 'P-01',
      name: 'CodeAuditor',
      model: 'Claude 3.7 Sonnet',
      state: 'RUNNING',
      isOnline: true,
      isOverridden: false,
      persona: '静态分析、依赖审计与补丁生成。',
      memoryScope: '项目沙箱',
    ),
    TerminalAgentData(
      pid: 'P-02',
      name: 'NetProbe',
      model: 'DeepSeek-R1',
      state: 'IDLE',
      isOnline: false,
      isOverridden: true,
      persona: '诊断延迟、TLS 握手与 MCP 连通性。',
      memoryScope: '仅当前进程',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0E1110) : const Color(0xFFF0F2EF);
    final fg = isDark ? const Color(0xFFE2E6E1) : const Color(0xFF141815);

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        foregroundColor: fg,
        elevation: 0,
        title: const Text('AGENT_TABLE'),
        actions: [
          IconButton(
            tooltip: '新建 Agent',
            onPressed: () => Navigator.push(
              context,
              OxPageRoute<void>(
                builder: (_) => const TerminalNewAgentWizard(),
              ),
            ),
            icon: const Icon(Icons.add),
          ),
        ],
      ),
      body: ListView.builder(
        itemCount: _agents.length,
        itemBuilder: (context, index) => TerminalAgentRow(
          agent: _agents[index],
          onTap: () => Navigator.push(
            context,
            OxPageRoute<void>(
              builder: (_) => TerminalAgentDetailPage(agent: _agents[index]),
            ),
          ),
        ),
      ),
    );
  }
}
