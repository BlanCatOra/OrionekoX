import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class PersonaEditorPage extends StatefulWidget {
  const PersonaEditorPage({super.key});

  @override
  State<PersonaEditorPage> createState() => _PersonaEditorPageState();
}

class _PersonaEditorPageState extends State<PersonaEditorPage> {
  final TextEditingController _roleCtrl =
      TextEditingController(text: '你是严谨的工程与文献协作者。');
  final TextEditingController _rulesCtrl =
      TextEditingController(text: '1. 不编造未检索到的接口。\n2. 优先输出可编译代码。');
  final TextEditingController _toneCtrl =
      TextEditingController(text: '克制、直接、少废话。');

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
      trailing: OxButton(
        label: '预览',
        tone: OxButtonTone.ghost,
        onPressed: () {
          OxSheet.show<void>(
            context,
            title: '合成后 System Prompt',
            child: Text(
              '${_roleCtrl.text}\n\n${_rulesCtrl.text}\n\n${_toneCtrl.text}',
              style: t.typography.mono,
            ),
          );
        },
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
