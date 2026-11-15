import 'package:material_ui/material_ui.dart';
import 'agent_row.dart';
import 'settings_row.dart';

class PaperInkAgentDetailPage extends StatefulWidget {
  const PaperInkAgentDetailPage({super.key, required this.agent});

  final PaperInkAgentData agent;

  @override
  State<PaperInkAgentDetailPage> createState() =>
      _PaperInkAgentDetailPageState();
}

class _PaperInkAgentDetailPageState extends State<PaperInkAgentDetailPage> {
  late bool _inheritsModel = widget.agent.inheritsGlobalModel;
  late String _model = widget.agent.model;
  late String _memoryScope = widget.agent.memoryScope;
  late bool _allowFileWrite = widget.agent.tools.contains('文件写入');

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
        title: Text(widget.agent.name),
      ),
      body: ListView(
        children: [
          _sectionTitle('身份', ink),
          PaperInkSettingsRow(
            item: PaperInkSettingItem(
              id: 'id_name',
              groupTitle: '身份',
              title: '名称',
              kind: PaperInkRowKind.readOnly,
              valueText: widget.agent.name,
            ),
          ),
          PaperInkSettingsRow(
            item: PaperInkSettingItem(
              id: 'id_status',
              groupTitle: '身份',
              title: '运行状态',
              kind: PaperInkRowKind.readOnly,
              valueText: widget.agent.statusLabel,
            ),
          ),
          _sectionTitle('接入（继承 vs 覆盖）', ink),
          PaperInkSettingsRow(
            item: PaperInkSettingItem(
              id: 'inherit_model',
              groupTitle: '接入',
              title: '跟随全局默认模型',
              kind: PaperInkRowKind.toggle,
              boolValue: _inheritsModel,
              onToggle: (v) => setState(() {
                _inheritsModel = v;
                if (v) _model = 'Claude 3.7 Sonnet (全局)';
              }),
            ),
          ),
          PaperInkSettingsRow(
            item: PaperInkSettingItem(
              id: 'agent_model',
              groupTitle: '接入',
              title: '当前生效模型',
              kind: _inheritsModel
                  ? PaperInkRowKind.readOnly
                  : PaperInkRowKind.picker,
              valueText: _model,
              inheritedHint: 'model',
              isOverridden: !_inheritsModel,
              options: const ['Claude 3.7 Sonnet', 'GPT-4.1', 'DeepSeek-R1'],
              onPick: (v) => setState(() => _model = v),
            ),
          ),
          _sectionTitle('人设', ink),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Text(
              widget.agent.persona,
              style: TextStyle(fontSize: 14, height: 1.5, color: ink),
            ),
          ),
          _sectionTitle('工具权限', ink),
          PaperInkSettingsRow(
            item: PaperInkSettingItem(
              id: 'tool_write',
              groupTitle: '工具权限',
              title: '允许写入本地工作区',
              kind: PaperInkRowKind.toggle,
              boolValue: _allowFileWrite,
              onToggle: (v) => setState(() => _allowFileWrite = v),
            ),
          ),
          _sectionTitle('记忆范围', ink),
          PaperInkSettingsRow(
            item: PaperInkSettingItem(
              id: 'memory_scope',
              groupTitle: '记忆范围',
              title: '读取范围',
              kind: PaperInkRowKind.picker,
              valueText: _memoryScope,
              options: const ['仅当前会话', '跨会话项目记忆', '全局用户记忆'],
              onPick: (v) => setState(() => _memoryScope = v),
            ),
          ),
          const SizedBox(height: 16),
          PaperInkSettingsRow(
            item: PaperInkSettingItem(
              id: 'delete_agent',
              groupTitle: '危险区',
              title: '删除此 Agent',
              kind: PaperInkRowKind.navigation,
              isDanger: true,
              requiresConfirm: true,
              dangerScope: '将永久移除设定文件与专属记忆索引，不影响历史对话正文。',
              onTap: () => Navigator.pop(context),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionTitle(String text, Color ink) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: ink,
        ),
      ),
    );
  }
}

class PaperInkNewAgentWizard extends StatefulWidget {
  const PaperInkNewAgentWizard({super.key});

  @override
  State<PaperInkNewAgentWizard> createState() => _PaperInkNewAgentWizardState();
}

class _PaperInkNewAgentWizardState extends State<PaperInkNewAgentWizard> {
  int _step = 0;
  double _cropScale = 1.0;
  final _nameCtrl = TextEditingController();
  String _provider = 'Anthropic · Claude 3.7 Sonnet (继承)';
  final _personaCtrl = TextEditingController(text: '保持克制、准确引用出处。');

  @override
  void dispose() {
    _nameCtrl.dispose();
    _personaCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final steps = ['头像裁剪', '名字', '接入', '设定文件'];
    return Scaffold(
      appBar: AppBar(title: Text('新建 Agent · ${steps[_step]}')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('步骤 ${_step + 1} / 4：${steps[_step]}'),
            const SizedBox(height: 16),
            Expanded(child: _buildStepBody()),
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
                  child: Text(_step < 3 ? '下一步' : '完成创建'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStepBody() {
    switch (_step) {
      case 0:
        return Column(
          children: [
            Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Theme.of(context).colorScheme.outline),
              ),
              alignment: Alignment.center,
              child: Transform.scale(
                scale: _cropScale,
                child: const Icon(Icons.person_outline, size: 48),
              ),
            ),
            Slider(
              value: _cropScale,
              min: 0.8,
              max: 1.6,
              onChanged: (v) => setState(() => _cropScale = v),
            ),
          ],
        );
      case 1:
        return TextField(
          controller: _nameCtrl,
          decoration: const InputDecoration(
            labelText: 'Agent 名称',
            hintText: '例如：文献校对员',
          ),
        );
      case 2:
        return RadioGroup<String>(
          groupValue: _provider,
          onChanged: (v) => setState(() => _provider = v!),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <String>[
            'Anthropic · Claude 3.7 Sonnet (继承)',
            'OpenAI · GPT-4.1 (独立覆盖)',
            '本地 Ollama · Qwen 2.5 (独立覆盖)',
            ].map((e) => RadioListTile<String>(
              title: Text(e),
              value: e,
            )).toList(),
          ),
        );
      default:
        return TextField(
          controller: _personaCtrl,
          maxLines: 6,
          decoration: const InputDecoration(
            labelText: '设定文件（System Prompt / 行为边界）',
            border: OutlineInputBorder(),
          ),
        );
    }
  }
}
