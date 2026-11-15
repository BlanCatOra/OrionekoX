import 'package:material_ui/material_ui.dart';
import 'agent_row.dart';
import 'settings_row.dart';

class TerminalAgentDetailPage extends StatefulWidget {
  const TerminalAgentDetailPage({super.key, required this.agent});

  final TerminalAgentData agent;

  @override
  State<TerminalAgentDetailPage> createState() =>
      _TerminalAgentDetailPageState();
}

class _TerminalAgentDetailPageState extends State<TerminalAgentDetailPage> {
  late bool _override = widget.agent.isOverridden;
  late String _model = widget.agent.model;
  late String _mem = widget.agent.memoryScope;
  bool _shellAccess = false;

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
        title: Text('${widget.agent.pid} // ${widget.agent.name}'),
      ),
      body: ListView(
        children: [
          TerminalSettingsRow(
            item: TerminalSettingItem(
              code: 'ID.NAME',
              title: '身份标识',
              kind: TerminalRowKind.readOnly,
              valueText: widget.agent.name,
            ),
          ),
          TerminalSettingsRow(
            item: TerminalSettingItem(
              code: 'CONN.OVR',
              title: '独立覆盖全局模型',
              kind: TerminalRowKind.toggle,
              boolValue: _override,
              onToggle: (v) => setState(() {
                _override = v;
                if (!v) _model = 'Claude 3.7 Sonnet (全局)';
              }),
            ),
          ),
          TerminalSettingsRow(
            item: TerminalSettingItem(
              code: 'CONN.MDL',
              title: '生效模型',
              kind: _override
                  ? TerminalRowKind.picker
                  : TerminalRowKind.readOnly,
              valueText: _model,
              overrideState: _override ? 'OVERRIDE' : 'INHERIT',
              options: const ['Claude 3.7 Sonnet', 'GPT-4.1', 'DeepSeek-R1'],
              onPick: (v) => setState(() => _model = v),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Text(
              'PERSONA:\n${widget.agent.persona}',
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12.5,
                color: fg.withValues(alpha: 0.85),
              ),
            ),
          ),
          TerminalSettingsRow(
            item: TerminalSettingItem(
              code: 'PERM.SH',
              title: '终端命令执行权限',
              kind: TerminalRowKind.toggle,
              boolValue: _shellAccess,
              onToggle: (v) => setState(() => _shellAccess = v),
            ),
          ),
          TerminalSettingsRow(
            item: TerminalSettingItem(
              code: 'MEM.SCP',
              title: '记忆读写范围',
              kind: TerminalRowKind.picker,
              valueText: _mem,
              options: const ['仅当前进程', '项目沙箱', '全局只读'],
              onPick: (v) => setState(() => _mem = v),
            ),
          ),
          TerminalSettingsRow(
            item: TerminalSettingItem(
              code: 'SYS.DEL',
              title: '销毁此 Agent 实例',
              kind: TerminalRowKind.navigation,
              isDanger: true,
              requiresConfirm: true,
              dangerScope: '影响范围：清除实例配置与独立记忆库，不可恢复。',
              onTap: () => Navigator.pop(context),
            ),
          ),
        ],
      ),
    );
  }
}

class TerminalNewAgentWizard extends StatefulWidget {
  const TerminalNewAgentWizard({super.key});

  @override
  State<TerminalNewAgentWizard> createState() => _TerminalNewAgentWizardState();
}

class _TerminalNewAgentWizardState extends State<TerminalNewAgentWizard> {
  int _step = 0;
  double _zoom = 1.0;
  final _nameCtrl = TextEditingController();
  String _conn = 'INHERIT: Claude 3.7 Sonnet';
  final _specCtrl = TextEditingController(text: 'role: diagnostics\nstrict: true');

  @override
  void dispose() {
    _nameCtrl.dispose();
    _specCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const labels = ['01 头像裁剪', '02 名字', '03 接入', '04 设定文件'];
    return Scaffold(
      appBar: AppBar(title: Text('INIT AGENT · ${labels[_step]}')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Expanded(
              child: switch (_step) {
                0 => Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 110,
                        height: 110,
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                        child: Transform.scale(
                          scale: _zoom,
                          child: const Icon(Icons.terminal, size: 48),
                        ),
                      ),
                      Slider(
                        value: _zoom,
                        min: 0.8,
                        max: 1.5,
                        onChanged: (v) => setState(() => _zoom = v),
                      ),
                    ],
                  ),
                1 => TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(labelText: 'PROCESS_NAME'),
                  ),
                2 => RadioGroup<String>(
                    groupValue: _conn,
                    onChanged: (v) => setState(() => _conn = v!),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <String>[
                      'INHERIT: Claude 3.7 Sonnet',
                      'OVERRIDE: DeepSeek-R1',
                      'OVERRIDE: Local vLLM',
                      ].map((e) => RadioListTile<String>(
                        title: Text(e),
                        value: e,
                      )).toList(),
                    ),
                  ),
                _ => TextField(
                    controller: _specCtrl,
                    maxLines: 7,
                    style: const TextStyle(fontFamily: 'monospace'),
                    decoration: const InputDecoration(
                      labelText: 'agent.yaml',
                      border: OutlineInputBorder(),
                    ),
                  ),
              },
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                if (_step > 0)
                  TextButton(
                    onPressed: () => setState(() => _step--),
                    child: const Text('PREV'),
                  )
                else
                  const SizedBox.shrink(),
                FilledButton(
                  onPressed: () {
                    if (_step < 3) {
                      setState(() => _step++);
                    } else {
                      Navigator.pop(context);
                    }
                  },
                  child: Text(_step < 3 ? 'NEXT' : 'COMMIT'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
