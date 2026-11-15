import 'package:material_ui/material_ui.dart';
import 'widgets/agent_card.dart';
import 'widgets/home_background.dart';
import 'widgets/home_header.dart';
import 'widgets/module_list.dart';

class InstrumentTerminalHomePage extends StatelessWidget {
  const InstrumentTerminalHomePage({super.key});

  void _noop() {}

  @override
  Widget build(BuildContext context) {
    final List<InstrumentModuleRow> rows = <InstrumentModuleRow>[
      InstrumentModuleRow(label: '记忆库', value: '0386', active: false, onTap: _noop),
      InstrumentModuleRow(label: '设定文件', value: 'AGENTS.md', active: true, onTap: _noop),
      InstrumentModuleRow(label: '本地终端', value: 'RUN:02', active: true, onTap: _noop),
      InstrumentModuleRow(label: '待办清单', value: 'OPEN:03', active: false, onTap: _noop),
      InstrumentModuleRow(label: '随手便签', value: '0014', active: false, onTap: _noop),
      InstrumentModuleRow(label: '每日日记', value: '23:40', active: false, onTap: _noop),
    ];

    return Scaffold(
      backgroundColor: InstrumentBackground.chassisBlack,
      body: InstrumentBackground(
        child: SafeArea(
          child: Column(
            children: <Widget>[
              InstrumentHeader(
                agentCount: 14,
                onSwitchAgent: _noop,
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      InstrumentAgentFocus(
                        agentName: '零号 · LOCAL-EXEC',
                        runtimeTag: 'READY // SESSION #1248',
                        messageCount: 1248,
                        memoryCount: 386,
                        daysTogether: 418,
                        onOpenSession: _noop,
                      ),
                      InstrumentModuleList(
                        rows: rows,
                        weatherText: '23°C 阵雨',
                        recentTrack: '坂本龙一 - Merry Christmas Mr. Lawrence',
                      ),
                    ],
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                decoration: const BoxDecoration(
                  color: Color(0xFF171A1F),
                  border: Border(
                    top: BorderSide(color: InstrumentBackground.hairline, width: 1),
                  ),
                ),
                child: SizedBox(
                  width: double.infinity,
                  height: 44,
                  child: OutlinedButton(
                    onPressed: _noop,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF56B6C2),
                      side: const BorderSide(color: Color(0xFF2D333B), width: 1),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    child: const Text(
                      '>_ 开始对话',
                      style: TextStyle(
                        fontFamily: 'IBM Plex Mono',
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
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
