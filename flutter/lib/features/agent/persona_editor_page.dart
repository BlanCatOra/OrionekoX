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
    // 有全局状态时用当前 Agent 的系统提示初始化，否则用演示文本。
    final providers = widget.providers;
    final prompt =
        providers == null ? '' : providers.resolveAgent(providers.currentAgentId).systemPrompt;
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
  }

  /// 合成后的系统提示。
  String get _composed =>
      [_roleCtrl.text, _rulesCtrl.text, _toneCtrl.text]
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
    providers.upsertAgent(
      OxAgentSummary(
        id: agent.id,
        name: agent.name,
        systemPrompt: _composed,
        model: agent.model,
        harness: agent.harness,
        harnessEndpoint: agent.harnessEndpoint,
      ),
    );
    Navigator.of(context).maybePop();
  }

  @override
  void dispose() {
    _roleCtrl.dispose();
    _rulesCtrl.dispose();
    _toneCtrl.dispose();
    super.dispose();
  }

  void _insertVariable(String token) {
    _rulesCtrl.text = '${_rulesCtrl.text}\n$token';
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: '人设编辑器',
      subtitle: '结构化区块 · 变量插入',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          OxButton(
            label: '保存',
            onPressed: _save,
          ),
          SizedBox(width: sp.xs),
          OxButton(
            label: '预览',
            tone: OxButtonTone.ghost,
            onPressed: () {
          OxSheet.show<void>(
            context,
            title: '合成后 System Prompt',
            child: Text(_composed, style: t.typography.mono),
          );
            },
          ),
        ],
      ),
      children: [
        Wrap(
          spacing: sp.sm,
          runSpacing: sp.sm,
          children: <String>['{{user_locale}}', '{{current_date}}', '{{workspace_root}}']
              .map(
                (v) => OxButton(
                  label: '+ $v',
                  tone: OxButtonTone.secondary,
                  onPressed: () => _insertVariable(v),
                ),
              )
              .toList(),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: OxTextField(label: '区块 1 · 身份定位', controller: _roleCtrl, maxLines: 2),
        ),
        SizedBox(height: sp.sm),
        OxCard(
          child: OxTextField(label: '区块 2 · 行为约束', controller: _rulesCtrl, maxLines: 4),
        ),
        SizedBox(height: sp.sm),
        OxCard(
          child: OxTextField(label: '区块 3 · 表达风格', controller: _toneCtrl, maxLines: 2),
        ),
      ],
    );
  }
}
