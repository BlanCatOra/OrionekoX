import 'package:material_ui/material_ui.dart';
import 'agent_row.dart';
import 'settings_group.dart';
import 'settings_row.dart';

class GlassAgentDetailPage extends StatefulWidget {
  const GlassAgentDetailPage({super.key, required this.agent});

  final GlassAgentData agent;

  @override
  State<GlassAgentDetailPage> createState() => _GlassAgentDetailPageState();
}

class _GlassAgentDetailPageState extends State<GlassAgentDetailPage> {
  late bool _override = widget.agent.isOverridden;
  late String _model = widget.agent.model;
  late String _memory = widget.agent.memoryScope;
  bool _webSearch = true;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0B101B) : const Color(0xFFDCE7F3);

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(widget.agent.name),
      ),
      body: ListView(
        children: [
          GlassSettingsGroup(
            title: '身份与状态',
            items: [
              GlassSettingItem(
                id: 'g_name',
                title: '名称',
                kind: GlassRowKind.readOnly,
                valueText: widget.agent.name,
              ),
              GlassSettingItem(
                id: 'g_status',
                title: '当前状态',
                kind: GlassRowKind.readOnly,
                valueText: widget.agent.status,
              ),
            ],
          ),
          GlassSettingsGroup(
            title: '接入与人设',
            items: [
              GlassSettingItem(
                id: 'g_ovr',
                title: '覆盖全局默认模型',
                kind: GlassRowKind.toggle,
                boolValue: _override,
                onToggle: (v) => setState(() {
                  _override = v;
                  if (!v) _model = 'Claude 3.7 Sonnet (全局)';
                }),
              ),
              GlassSettingItem(
                id: 'g_mdl',
                title: '生效模型',
                kind: _override ? GlassRowKind.picker : GlassRowKind.readOnly,
                valueText: _model,
                inheritBadge: _override ? '覆盖' : '继承',
                options: const ['Claude 3.7 Sonnet', 'GPT-4.1', 'DeepSeek-R1'],
                onPick: (v) => setState(() => _model = v),
              ),
              GlassSettingItem(
                id: 'g_persona',
                title: '人设设定文件',
                kind: GlassRowKind.navigation,
                valueText: widget.agent.persona,
                onTap: () {},
              ),
            ],
          ),
          GlassSettingsGroup(
            title: '工具权限与记忆范围',
            items: [
              GlassSettingItem(
                id: 'g_web',
                title: '允许联网检索',
                kind: GlassRowKind.toggle,
                boolValue: _webSearch,
                onToggle: (v) => setState(() => _webSearch = v),
              ),
              GlassSettingItem(
                id: 'g_mem',
                title: '记忆范围',
                kind: GlassRowKind.picker,
                valueText: _memory,
                options: const ['仅当前会话', '项目空间', '全局记忆'],
                onPick: (v) => setState(() => _memory = v),
              ),
              GlassSettingItem(
                id: 'g_del',
                title: '移除 Agent',
                kind: GlassRowKind.navigation,
                isDanger: true,
                requiresConfirm: true,
                dangerScope: '影响范围：删除该智能体浮层配置与专属记忆，保留历史消息。',
                onTap: () => Navigator.pop(context),
              ),
            ],
          ),
          const SizedBox(height: 36),
        ],
      ),
    );
  }
}

class GlassNewAgentWizard extends StatefulWidget {
  const GlassNewAgentWizard({super.key});

  @override
  State<GlassNewAgentWizard> createState() => _GlassNewAgentWizardState();
}

class _GlassNewAgentWizardState extends State<GlassNewAgentWizard> {
  int _step = 0;
  double _scale = 1.0;
  final _nameCtrl = TextEditingController();
  String _model = '继承全局 (Claude 3.7 Sonnet)';
  final _promptCtrl = TextEditingController(text: '保持透明、直接的对话风格。');

  @override
  void dispose() {
    _nameCtrl.dispose();
    _promptCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const titles = ['头像裁剪', '名字', '接入', '设定文件'];
    return Scaffold(
      appBar: AppBar(title: Text('新建 Agent · ${titles[_step]}')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Expanded(
              child: switch (_step) {
                0 => Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      ClipOval(
                        child: Container(
                          width: 112,
                          height: 112,
                          color: Colors.white.withValues(alpha: 0.14),
                          child: Transform.scale(
                            scale: _scale,
                            child: const Icon(Icons.auto_awesome, size: 46),
                          ),
                        ),
                      ),
                      Slider(
                        value: _scale,
                        min: 0.8,
                        max: 1.6,
                        onChanged: (v) => setState(() => _scale = v),
                      ),
                    ],
                  ),
                1 => TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(labelText: '名字'),
                  ),
                2 => RadioGroup<String>(
                    groupValue: _model,
                    onChanged: (v) => setState(() => _model = v!),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <String>[
                      '继承全局 (Claude 3.7 Sonnet)',
                      '独立覆盖 (GPT-4.1)',
                      '独立覆盖 (DeepSeek-R1)',
                      ].map((e) => RadioListTile<String>(
                        title: Text(e),
                        value: e,
                      )).toList(),
                    ),
                  ),
                _ => TextField(
                    controller: _promptCtrl,
                    maxLines: 6,
                    decoration: const InputDecoration(
                      labelText: '设定文件',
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
                    child: const Text('上一步'),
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
                  child: Text(_step < 3 ? '下一步' : '创建'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
