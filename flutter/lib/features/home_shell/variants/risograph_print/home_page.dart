import 'package:material_ui/material_ui.dart';
import 'widgets/agent_card.dart';
import 'widgets/home_background.dart';
import 'widgets/home_header.dart';
import 'widgets/module_list.dart';

class RisographHomePage extends StatelessWidget {
  const RisographHomePage({super.key});

  void _noop() {}

  @override
  Widget build(BuildContext context) {
    final List<RisographModuleEntry> entries = <RisographModuleEntry>[
      RisographModuleEntry(title: '记忆库', meta: '386 条', onTap: _noop),
      RisographModuleEntry(title: '设定文件', meta: 'AGENTS.md', onTap: _noop),
      RisographModuleEntry(title: '待办清单', meta: '3 项未完', onTap: _noop),
      RisographModuleEntry(title: '随手便签', meta: '14 篇', onTap: _noop),
      RisographModuleEntry(title: '每日日记', meta: '昨晚 23:40', onTap: _noop),
    ];

    return Scaffold(
      backgroundColor: RisographBackground.indigoStock,
      body: RisographBackground(
        child: SafeArea(
          child: Column(
            children: <Widget>[
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      RisographHeader(
                        weatherText: '23°C 阵雨',
                        agentCount: 14,
                        onSwitchAgent: _noop,
                      ),
                      const SizedBox(height: 22),
                      RisographAgentCard(
                        agentName: '零号',
                        daysTogether: 418,
                        messageCount: 1248,
                        memoryCount: 386,
                        onOpenSession: _noop,
                      ),
                      const SizedBox(height: 24),
                      RisographModuleList(
                        recentTrack: '坂本龙一 · Merry Christmas Mr. Lawrence',
                        terminalStatus: '2 个活跃',
                        entries: entries,
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: FilledButton(
                    onPressed: _noop,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFFF6B5B),
                      foregroundColor: const Color(0xFF14161E),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: const Text(
                      '开始对话 · 零号',
                      style: TextStyle(
                        fontFamily: 'IBM Plex Sans',
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
