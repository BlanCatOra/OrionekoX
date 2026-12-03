import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/features/agent/agent_sampling_fields.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/widgets/ox_switch.dart';
import 'package:ox_glass/ox_glass.dart';

class ObsidianGlassAgentEditPage extends StatefulWidget {
  const ObsidianGlassAgentEditPage({
    super.key,
    this.initialName = '文献与综述助手',
    this.initialRole = '深度检索 · 结构化摘要',
    this.initialPrompt = '请优先核验一手来源，输出结构化结论并保留出处链接。',
    this.initialModel,
    this.initialTemperature,
    this.samplingBuilder,
    this.initialSampling,
    this.availableModels,
    this.onSave,
    this.onCancel,
  });

  final String initialName;
  final String initialRole;
  final String initialPrompt;
  final String? initialModel;
  final double? initialTemperature;
  final AgentEditorSamplingBuilder? samplingBuilder;
  final AgentEditorSamplingDraft? initialSampling;
  final List<String>? availableModels;
  final FutureOr<void> Function(Map<String, dynamic> draft)? onSave;
  final VoidCallback? onCancel;

  @override
  State<ObsidianGlassAgentEditPage> createState() =>
      _ObsidianGlassAgentEditPageState();
}

class _ObsidianGlassAgentEditPageState
    extends State<ObsidianGlassAgentEditPage> {
  late final TextEditingController _nameController;
  late final TextEditingController _roleController;
  late final TextEditingController _promptController;

  late String _selectedModel;
  late final AgentEditorSamplingDraft _initialSampling;
  late AgentEditorSamplingDraft _sampling;
  double? get _temperature => _sampling.temperature;
  bool _saving = false;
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
    _selectedModel = widget.initialModel ?? 'Gemini 2.5 Pro';
    _initialSampling = widget.initialSampling ?? (
      temperature: widget.samplingBuilder != null
          ? widget.initialTemperature
          : widget.initialTemperature ?? 0.3,
      topP: null,
      topK: null,
    );
    _sampling = _initialSampling;
  }

  void _changeSampling(AgentEditorSamplingDraft draft) => setState(() => _sampling = draft);
  void _changeTemperature(double? value) =>
      _changeSampling((temperature: value, topP: _sampling.topP, topK: _sampling.topK));

  @override
  void dispose() {
    _nameController.dispose();
    _roleController.dispose();
    _promptController.dispose();
    super.dispose();
  }

  Future<void> _handleSave() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await widget.onSave?.call(<String, dynamic>{
        'name': _nameController.text.trim(),
        'role': _roleController.text.trim(),
        'prompt': _promptController.text,
        'model': _selectedModel,
        'temperature': _temperature,
        'temperatureChanged': _temperature != _initialSampling.temperature,
        if (_sampling.topP != _initialSampling.topP) 'topP': _sampling.topP,
        if (_sampling.topK != _initialSampling.topK) 'topK': _sampling.topK,
        'allowWebSearch': _allowWebSearch,
        'allowWorkspace': _allowWorkspace,
      });
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;

    final page = Scaffold(
      backgroundColor: c.canvas,
      body: Stack(
        children: [
          OxAmbientHaloBackdrop(
            color: c.accent,
            diameter: 300,
            alignment: Alignment.topRight,
            offset: const Offset(70, -100),
          ),
          SafeArea(
            child: Column(
              children: [
                _buildTopBar(t),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.all(sp.pageHorizontal),
                    children: [
                      _buildGlassCard(
                        t,
                        title: '基础身份',
                        tier: OxGlassBlurTier.live,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildField(t, label: 'Agent 名称', controller: _nameController),
                            SizedBox(height: sp.md),
                            _buildField(t, label: '职责标签', controller: _roleController),
                          ],
                        ),
                      ),
                      SizedBox(height: sp.md),
                      _buildGlassCard(
                        t,
                        title: '系统指令',
                        tier: OxGlassBlurTier.staticBlur,
                        child: _buildField(
                          t,
                          label: 'System Prompt',
                          controller: _promptController,
                          maxLines: 5,
                        ),
                      ),
                      SizedBox(height: sp.md),
                      _buildGlassCard(
                        t,
                        title: '模型与采样',
                        tier: OxGlassBlurTier.staticBlur,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: sp.sm,
                              runSpacing: sp.sm,
                              children: (widget.availableModels ?? _models).map((model) {
                                final label = model.isEmpty ? '跟随默认' : model;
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
                                      label,
                                      style: t.typography.label.copyWith(
                                        color: selected ? c.accent : c.inkSecondary,
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                            SizedBox(height: sp.md),
                            if (widget.samplingBuilder case final sampling?)
                              sampling(_selectedModel, _sampling, _changeSampling)
                            else ...[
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
                                    _temperature!.toStringAsFixed(2),
                                    style: t.typography.mono,
                                  ),
                                ],
                              ),
                              Slider(
                                value: _temperature!.clamp(0.0, 2.0),
                                min: 0.0,
                                max: 2.0,
                                divisions: 40,
                                activeColor: c.accent,
                                inactiveColor: c.border,
                                onChanged: _changeTemperature,
                              ),
                            ],
                          ],
                        ),
                      ),
                      SizedBox(height: sp.md),
                      _buildGlassCard(
                        t,
                        title: '工具权限',
                        tier: OxGlassBlurTier.staticBlur,
                        child: Column(
                          children: [
                            _buildSwitchRow(
                              t,
                              title: '联网检索',
                              subtitle: '允许查询公开网页与实时资料',
                              value: _allowWebSearch,
                              onChanged: (v) => setState(() => _allowWebSearch = v),
                            ),
                            Divider(color: c.border, height: sp.lg),
                            _buildSwitchRow(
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
        ],
      ),
    );
    return AbsorbPointer(absorbing: _saving, child: page);
  }

  Widget _buildTopBar(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final ty = t.typography;

    return RepaintBoundary(
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
        decoration: BoxDecoration(
          color: c.surface,
          border: Border(
            bottom: BorderSide(color: c.border.withValues(alpha: 0.78)),
          ),
        ),
        child: SizedBox(
          height: sp.topBarHeight,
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
                      '深色玻璃 · Obsidian Glass',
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
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '保存',
                    style: ty.label.copyWith(color: c.accentOn),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGlassCard(
    OxThemeTokens t, {
    required String title,
    required OxGlassBlurTier tier,
    required Widget child,
  }) {
    final c = t.colors;
    final sp = t.spacing;

    return OxGlassSurface(
      blurSigma: t.glass.blurSigma,
      saturation: t.glass.saturation,
      borderRadius: t.radius.cardBorderRadius,
      tintColor: c.glassTint,
      fallbackColor: c.glassFallback,
      borderColor: c.glassBorder,
      borderWidth: t.glass.borderWidth,
      innerHighlightColor: Colors.transparent,
      tier: tier,
      padding: EdgeInsets.all(sp.cardPadding),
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

  Widget _buildField(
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
            fillColor: c.surfaceSubtle,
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

  Widget _buildSwitchRow(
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
