import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/features/agent/agent_sampling_fields.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';

class TerminalMonoAgentEditPage extends StatefulWidget {
  const TerminalMonoAgentEditPage({
    super.key,
    this.initialName = 'researcher_v2',
    this.initialRole = 'web_search + citation_verify',
    this.initialPrompt = 'Verify primary sources first. Return structured output with source URLs.',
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
  State<TerminalMonoAgentEditPage> createState() =>
      _TerminalMonoAgentEditPageState();
}

class _TerminalMonoAgentEditPageState extends State<TerminalMonoAgentEditPage> {
  late final TextEditingController _nameController;
  late final TextEditingController _roleController;
  late final TextEditingController _promptController;

  late String _selectedModel;
  late final AgentEditorSamplingDraft _initialSampling;
  late AgentEditorSamplingDraft _sampling;
  double? get _temperature => _sampling.temperature;
  bool _saving = false;
  bool _allowWebSearch = true;
  bool _allowWorkspace = false;

  static const List<String> _models = <String>[
    'gemini-4-neon',
    'gpt-6.2-sol',
    'claude-sonnet-5-5',
  ];

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
    _roleController = TextEditingController(text: widget.initialRole);
    _promptController = TextEditingController(text: widget.initialPrompt);
    _selectedModel = widget.initialModel ?? 'gemini-4-neon';
    _initialSampling = widget.initialSampling ?? (
      temperature: widget.samplingBuilder != null
          ? widget.initialTemperature
          : widget.initialTemperature ?? 0.2,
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
      body: SafeArea(
        child: Column(
          children: [
            _buildTopBar(t),
            Expanded(
              child: ListView(
                padding: EdgeInsets.all(sp.pageHorizontal),
                children: [
                  _buildBlock(
                    t,
                    header: '[01] IDENTITY',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildInput(t, keyLabel: 'agent_id', controller: _nameController),
                        SizedBox(height: sp.md),
                        _buildInput(t, keyLabel: 'capability', controller: _roleController),
                      ],
                    ),
                  ),
                  SizedBox(height: sp.md),
                  _buildBlock(
                    t,
                    header: '[02] SYSTEM_PROMPT',
                    child: _buildInput(
                      t,
                      keyLabel: 'instructions',
                      controller: _promptController,
                      maxLines: 5,
                    ),
                  ),
                  SizedBox(height: sp.md),
                  _buildBlock(
                    t,
                    header: '[03] RUNTIME_PARAMS',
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
                                  horizontal: sp.sm + 2,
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
                                  selected ? '> $label' : label,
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
                                  'temperature',
                                  style: t.typography.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Text(
                                _temperature!.toStringAsFixed(2),
                                style: t.typography.mono.copyWith(color: c.accent),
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
                  _buildBlock(
                    t,
                    header: '[04] PERMISSIONS',
                    child: Column(
                      children: [
                        _buildFlagRow(
                          t,
                          flag: '--allow-web-search',
                          value: _allowWebSearch,
                          onChanged: (v) => setState(() => _allowWebSearch = v),
                        ),
                        Divider(color: c.border, height: sp.md),
                        _buildFlagRow(
                          t,
                          flag: '--allow-workspace',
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
    return AbsorbPointer(absorbing: _saving, child: page);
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
        border: Border(bottom: BorderSide(color: c.borderStrong)),
      ),
      child: Row(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onCancel ?? () => Navigator.of(context).maybePop(),
            child: Padding(
              padding: EdgeInsets.all(sp.xs),
              child: Icon(Icons.chevron_left, size: 22, color: c.accent),
            ),
          ),
          SizedBox(width: sp.sm),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AGENT_EDIT.CFG',
                  style: ty.topBarTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  'terminal_mono // token_v2',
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
                'COMMIT',
                style: ty.label.copyWith(color: c.accentOn),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBlock(
    OxThemeTokens t, {
    required String header,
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
          Text(
            header,
            style: t.typography.sectionTitle.copyWith(color: c.accent),
          ),
          SizedBox(height: sp.md),
          child,
        ],
      ),
    );
  }

  Widget _buildInput(
    OxThemeTokens t, {
    required String keyLabel,
    required TextEditingController controller,
    int maxLines = 1,
  }) {
    final c = t.colors;
    final sp = t.spacing;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$keyLabel:', style: t.typography.label),
        SizedBox(height: sp.xs),
        TextField(
          controller: controller,
          maxLines: maxLines,
          style: t.typography.mono,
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
              borderSide: BorderSide(color: c.accent),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFlagRow(
    OxThemeTokens t, {
    required String flag,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final c = t.colors;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(!value),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: t.spacing.xs),
        child: Row(
          children: [
            Expanded(
              child: Text(
                flag,
                style: t.typography.mono,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            SizedBox(width: t.spacing.sm),
            Text(
              value ? '[ON]' : '[OFF]',
              style: t.typography.label.copyWith(
                color: value ? c.accent : c.inkMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
