import 'package:material_ui/material_ui.dart';
import 'widgets/agent_card.dart';
import 'widgets/home_background.dart';
import 'widgets/home_header.dart';
import 'widgets/module_list.dart';

class LiquidGlassHomePage extends StatelessWidget {
  const LiquidGlassHomePage({super.key});

  void _noop() {}

  @override
  Widget build(BuildContext context) {
    final List<LiquidGlassModuleEntry> entries = <LiquidGlassModuleEntry>[
      LiquidGlassModuleEntry(title: '记忆库', subtitle: '386 条', onTap: _noop),
      LiquidGlassModuleEntry(title: '设定文件', subtitle: 'AGENTS.md', onTap: _noop),
      LiquidGlassModuleEntry(title: '本地终端', subtitle: '2 个运行中', onTap: _noop),
      LiquidGlassModuleEntry(title: '待办清单', subtitle: '3 项待处理', onTap: _noop),
      LiquidGlassModuleEntry(title: '随手便签', subtitle: '14 篇', onTap: _noop),
      LiquidGlassModuleEntry(title: '每日日记', subtitle: '昨晚 23:40', onTap: _noop),
    ];

    return Scaffold(
      backgroundColor: LiquidGlassBackground.deepAbyss,
      body: LiquidGlassBackground(
        child: SafeArea(
          child: Column(
            children: <Widget>[
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      LiquidGlassHeader(
                        weatherText: '23°C 阵雨',
                        agentCount: 14,
                        onSwitchAgent: _noop,
                      ),
                      const SizedBox(height: 18),
                      LiquidGlassAgentCard(
                        agentName: '零号 · 主力助理',
                        messageCount: 1248,
                        memoryCount: 386,
                        daysTogether: 418,
                        onOpenSession: _noop,
                      ),
                      const SizedBox(height: 20),
                      LiquidGlassModuleList(
                        entries: entries,
                        recentTrack: '坂本龙一 · Merry Christmas Mr. Lawrence',
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: FilledButton(
                    onPressed: _noop,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF8AD1E6),
                      foregroundColor: const Color(0xFF0B1219),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(25),
                      ),
                    ),
                    child: const Text(
                      '开始与零号对话',
                      style: TextStyle(
                        fontFamily: 'IBM Plex Sans',
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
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
