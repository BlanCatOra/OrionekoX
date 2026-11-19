import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_switch.dart';

class PaperInkAgentEditPage extends StatefulWidget {
  const PaperInkAgentEditPage({
    super.key,
    this.initialName = '文献与综述助手',
    this.initialRole = '深度检索 · 结构化摘要',
    this.initialPrompt = '请优先核验一手来源，输出结构化结论并保留出处链接。',
    this.onSave,
    this.onCancel,
  });

  final String initialName;
  final String initialRole;
  final String initialPrompt;
  final void Function(Map<String, dynamic> draft)? onSave;
  final VoidCallback? onCancel;

  @override
  State<PaperInkAgentEditPage> createState() => _PaperInkAgentEditPageState();
}

class _PaperInkAgentEditPageState extends State<PaperInkAgentEditPage> {
  late final TextEditingController _nameController;
  late final TextEditingController _roleController;
  late final TextEditingController _promptController;

  String _selectedModel = 'Gemini 2.5 Pro';
  double _temperature = 0.3;
  bool _allowWebSearch = true;
  bool _allowWorkspace = true;

  static const List<String> _models = <String>[
    'Gemini 2.5 Pro',
    'Gemini 2.5 Flash',
    'Claude 3.7 Sonnet',
  ];

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
    _roleController = TextEditingController(text: widget.initialRole);
    _promptController = TextEditingController(text: widget.initialPrompt);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _roleController.dispose();
    _promptController.dispose();
    super.dispose();
  }

  void _handleSave() {
    widget.onSave?.call(<String, dynamic>{
      'name': _nameController.text.trim(),
      'role': _roleController.text.trim(),
      'prompt': _promptController.text.trim(),
      'model': _selectedModel,
      'temperature': _temperature,
      'allowWebSearch': _allowWebSearch,
      'allowWorkspace': _allowWorkspace,
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;

    return Scaffold(
      backgroundColor: c.canvas,
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(t),
            Expanded(
              child: ListView(
                padding: EdgeInsets.all(sp.pageHorizontal),
                children: [
                  _buildSectionCard(
                    t,
                    title: '基础身份',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildTextField(t, label: 'Agent 名称', controller: _nameController),
                        SizedBox(height: sp.md),
                        _buildTextField(t, label: '职责标签', controller: _roleController),
                      ],
                    ),
                  ),
                  SizedBox(height: sp.md),
                  _buildSectionCard(
                    t,
                    title: '系统指令',
                    child: _buildTextField(
                      t,
                      label: 'System Prompt',
                      controller: _promptController,
                      maxLines: 5,
                    ),
                  ),
                  SizedBox(height: sp.md),
                  _buildSectionCard(
                    t,
                    title: '模型与采样',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: sp.sm,
                          runSpacing: sp.sm,
                          children: _models.map((model) {
                            final selected = model == _selectedModel;
                            return GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => setState(() => _selectedModel = model),
                              child: Container(
                                padding: EdgeInsets.symmetric(
                                  horizontal: sp.md,
                                  vertical: sp.xs + 2,
                                ),
                                decoration: BoxDecoration(
                                  color: selected ? c.accentSoft : c.surfaceSubtle,
                                  borderRadius: t.radius.chipBorderRadius,
                                  border: Border.all(
                                    color: selected ? c.accent : c.border,
                                  ),
                                ),
                                child: Text(
                                  model,
                                  style: t.typography.label.copyWith(
                                    color: selected ? c.accent : c.inkSecondary,
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        SizedBox(height: sp.md),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Temperature',
                                style: t.typography.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(
                              _temperature.toStringAsFixed(2),
                              style: t.typography.mono,
                            ),
                          ],
                        ),
                        Slider(
                          value: _temperature,
                          min: 0.0,
                          max: 1.0,
                          divisions: 20,
                          activeColor: c.accent,
                          inactiveColor: c.border,
                          onChanged: (v) => setState(() => _temperature = v),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: sp.md),
                  _buildSectionCard(
                    t,
                    title: '工具权限',
                    child: Column(
                      children: [
                        _buildToggleRow(
                          t,
                          title: '联网检索',
                          subtitle: '允许查询公开网页与实时资料',
                          value: _allowWebSearch,
                          onChanged: (v) => setState(() => _allowWebSearch = v),
                        ),
                        Divider(color: c.border, height: sp.lg),
                        _buildToggleRow(
                          t,
                          title: 'Workspace 读取',
                          subtitle: '允许读取授权文档与邮件上下文',
                          value: _allowWorkspace,
                          onChanged: (v) => setState(() => _allowWorkspace = v),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: sp.xl),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final ty = t.typography;

    return Container(
      height: sp.topBarHeight,
      padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onCancel ?? () => Navigator.of(context).maybePop(),
            child: Padding(
              padding: EdgeInsets.all(sp.xs),
              child: Icon(Icons.arrow_back, size: 20, color: c.inkPrimary),
            ),
          ),
          SizedBox(width: sp.sm),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '编辑 Agent',
                  style: ty.topBarTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '纸墨版 · Paper Ink',
                  style: ty.topBarSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          SizedBox(width: sp.sm),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _handleSave,
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: sp.md, vertical: sp.xs + 2),
              decoration: BoxDecoration(
                color: c.accent,
                borderRadius: t.radius.chipBorderRadius,
              ),
              child: Text(
                '保存',
                style: ty.label.copyWith(color: c.accentOn),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionCard(
    OxThemeTokens t, {
    required String title,
    required Widget child,
  }) {
    final c = t.colors;
    final sp = t.spacing;

    return Container(
      padding: EdgeInsets.all(sp.cardPadding),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: t.radius.cardBorderRadius,
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: t.typography.sectionTitle),
          SizedBox(height: sp.md),
          child,
        ],
      ),
    );
  }

  Widget _buildTextField(
    OxThemeTokens t, {
    required String label,
    required TextEditingController controller,
    int maxLines = 1,
  }) {
    final c = t.colors;
    final sp = t.spacing;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: t.typography.label),
        SizedBox(height: sp.xs),
        TextField(
          controller: controller,
          maxLines: maxLines,
          style: maxLines > 1 ? t.typography.mono : t.typography.body,
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: c.surfaceElevated,
            contentPadding: EdgeInsets.all(sp.md),
            enabledBorder: OutlineInputBorder(
              borderRadius: t.radius.controlBorderRadius,
              borderSide: BorderSide(color: c.border),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: t.radius.controlBorderRadius,
              borderSide: BorderSide(color: c.accent, width: 1.5),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildToggleRow(
    OxThemeTokens t, {
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: t.typography.body,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                subtitle,
                style: t.typography.bodyMuted,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        SizedBox(width: t.spacing.sm),
        OxSwitch(
          value: value,
          semanticLabel: title,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
