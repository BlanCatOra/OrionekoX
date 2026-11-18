import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class PersonalityQuizPage extends StatefulWidget {
  const PersonalityQuizPage({super.key, this.providers});

  /// 全局状态容器；传入后生成的人设会写回当前 Agent。
  final OxAppProviders? providers;

  @override
  State<PersonalityQuizPage> createState() => _PersonalityQuizPageState();
}

class _PersonalityQuizPageState extends State<PersonalityQuizPage> {
  final Map<int, String> _answers = <int, String>{};

  static const List<Map<String, Object>> _questions = <Map<String, Object>>[
    <String, Object>{'q': '1. 回复篇幅偏好', 'opts': <String>['精炼要点', '详细展开']},
    <String, Object>{'q': '2. 遇到不确定事实时', 'opts': <String>['先追问确认', '给出合理假设']},
    <String, Object>{'q': '3. 语气倾向', 'opts': <String>['客观冷静', '温和同伴']},
    <String, Object>{'q': '4. 代码输出风格', 'opts': <String>['直接完整文件', '先讲思路再给片段']},
  ];

  /// 生成人设草稿文本。
  String get _draft => _answers.values.isEmpty
      ? '偏好：默认均衡'
      : '偏好：${_answers.values.join(' · ')}';

  /// 生成并写回当前 Agent 的系统提示。
  void _generate() {
    final providers = widget.providers;
    if (providers == null) {
      OxSheet.show<void>(
        context,
        title: '已生成人设草稿',
        child: Text(_draft, style: OxThemeScope.of(context).typography.body),
      );
      return;
    }
    final agent = providers.resolveAgent(providers.currentAgentId);
    providers.upsertAgent(
      OxAgentSummary(
        id: agent.id,
        name: agent.name,
        systemPrompt: _draft,
        model: agent.model,
        harness: agent.harness,
        harnessEndpoint: agent.harnessEndpoint,
      ),
    );
    OxSheet.show<void>(
      context,
      title: '已写入当前 Agent',
      child: Text(_draft, style: OxThemeScope.of(context).typography.body),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;

    return OxPageScaffold(
      title: '性格问卷（简版）',
      subtitle: '已完成 ${_answers.length}/${_questions.length} 题',
      children: [
        ...List<Widget>.generate(_questions.length, (i) {
          final q = _questions[i];
          final opts = q['opts']! as List<String>;
          return Padding(
            padding: EdgeInsets.only(bottom: sp.sm),
            child: OxCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(q['q']! as String, style: t.typography.cardTitle),
                  SizedBox(height: sp.sm),
                  Wrap(
                    spacing: sp.sm,
                    children: opts.map((opt) {
                      final selected = _answers[i] == opt;
                      return OxButton(
                        label: opt,
                        tone: selected
                            ? OxButtonTone.primary
                            : OxButtonTone.secondary,
                        onPressed: () => setState(() => _answers[i] = opt),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
          );
        }),
        SizedBox(height: sp.md),
        OxButton(
          label: '生成初始人设',
          expanded: true,
          onPressed: _generate,
        ),
      ],
    );
  }
}
