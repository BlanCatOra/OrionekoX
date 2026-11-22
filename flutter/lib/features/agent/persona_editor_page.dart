import 'dart:async' show unawaited;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class PersonaEditorPage extends StatefulWidget {
  const PersonaEditorPage({super.key, this.providers});

  /// 全局状态容器；传入后读写当前 Agent 的系统提示。
  final OxAppProviders? providers;

  @override
  State<PersonaEditorPage> createState() => _PersonaEditorPageState();
}

class _PersonaEditorPageState extends State<PersonaEditorPage> {
  late final TextEditingController _roleCtrl;
  late final TextEditingController _rulesCtrl;
  late final TextEditingController _toneCtrl;

  @override
  void initState() {
    super.initState();
    final providers = widget.providers;
    final prompt = providers == null
        ? ''
        : providers.resolveAgent(providers.currentAgentId).systemPrompt;
    final parts = prompt.split('\n\n');
    _roleCtrl = TextEditingController(
      text: prompt.isEmpty
          ? '你是严谨的工程与文献协作者。'
          : (parts.isNotEmpty ? parts[0] : prompt),
    );
    _rulesCtrl = TextEditingController(
      text: prompt.isEmpty
          ? '1. 不编造未检索到的接口。\n2. 优先输出可编译代码。'
          : (parts.length > 1 ? parts[1] : ''),
    );
    _toneCtrl = TextEditingController(
      text: prompt.isEmpty
          ? '克制、直接、少废话。'
          : (parts.length > 2 ? parts.sublist(2).join('\n\n') : ''),
    );
    _roleCtrl.addListener(_onTextChanged);
    _rulesCtrl.addListener(_onTextChanged);
    _toneCtrl.addListener(_onTextChanged);
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  /// 合成后的系统提示。
  String get _composed => [_roleCtrl.text, _rulesCtrl.text, _toneCtrl.text]
      .where((e) => e.trim().isNotEmpty)
      .join('\n\n');

  /// 保存到当前 Agent 并持久化。
  void _save() {
    final providers = widget.providers;
    if (providers == null) {
      Navigator.of(context).maybePop();
      return;
    }
    final agent = providers.resolveAgent(providers.currentAgentId);
    providers.upsertAgent(agent.copyWith(systemPrompt: _composed));
    OxToast.show(context, '已保存人设配置', tone: OxToastTone.success);
    Navigator.of(context).maybePop();
  }

  @override
  void dispose() {
    _roleCtrl.removeListener(_onTextChanged);
    _rulesCtrl.removeListener(_onTextChanged);
    _toneCtrl.removeListener(_onTextChanged);
    _roleCtrl.dispose();
    _rulesCtrl.dispose();
    _toneCtrl.dispose();
    super.dispose();
  }

  void _insertVariable(String token) {
    final current = _rulesCtrl.text;
    _rulesCtrl.text = current.isEmpty ? token : '$current\n$token';
  }

  void _openPreviewSheet() {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final composed = _composed;
    OxSheet.show<void>(
      context,
      title: '合成后系统提示词（${composed.length} 字）',
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.surfaceSubtle,
                  borderRadius: BorderRadius.circular(t.radius.sm),
                  border: Border.all(color: c.borderSubtle),
                ),
                child: SelectableText(
                  composed.isEmpty ? '（空提示词）' : composed,
                  style: t.typography.body,
                ),
              ),
              const SizedBox(height: 12),
              OxButton(
                label: '复制合成提示词',
                icon: Icons.copy_rounded,
                tone: OxButtonTone.secondary,
                expanded: true,
                onPressed: () {
                  unawaited(Clipboard.setData(ClipboardData(text: composed)));
                  OxToast.show(context, '已复制系统提示词', tone: OxToastTone.success);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final totalChars = _composed.length;

    return OxPageScaffold(
      title: '人设编辑器',
      subtitle: '结构化区块 · 变量插入 · 共 $totalChars 字',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          OxButton(
            label: '保存',
            size: OxButtonSize.compact,
            onPressed: _save,
          ),
          SizedBox(width: sp.xs),
          OxButton(
            label: '预览',
            tone: OxButtonTone.ghost,
            size: OxButtonSize.compact,
            onPressed: _openPreviewSheet,
          ),
        ],
      ),
      children: [
        OxSectionHeader(
          title: '快捷插入动态变量',
          trailing: OxBadge(label: '共 $totalChars 字'),
        ),
        Wrap(
          spacing: sp.xs,
          runSpacing: sp.xs,
          children: const <String>[
            '{{user_locale}}',
            '{{current_date}}',
            '{{workspace_root}}',
            '{{assistant_name}}',
          ]
              .map(
                (v) => OxButton(
                  label: '+ $v',
                  tone: OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: () => _insertVariable(v),
                ),
              )
              .toList(),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: OxTextField(
            label: '区块 1 · 身份定位',
            controller: _roleCtrl,
            maxLines: 3,
          ),
        ),
        SizedBox(height: sp.sm),
        OxCard(
          child: OxTextField(
            label: '区块 2 · 行为约束',
            controller: _rulesCtrl,
            maxLines: 5,
          ),
        ),
        SizedBox(height: sp.sm),
        OxCard(
          child: OxTextField(
            label: '区块 3 · 表达风格',
            controller: _toneCtrl,
            maxLines: 3,
          ),
        ),
      ],
    );
  }
}
