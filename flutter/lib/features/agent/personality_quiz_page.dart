import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_motion/ox_motion.dart';

enum _QuizPack { relationship, companionship, expression }

class _QuizQuestion {
  const _QuizQuestion({
    required this.prompt,
    required this.optionA,
    required this.optionB,
  });

  final String prompt;
  final String optionA;
  final String optionB;
}

class PersonalityQuizPage extends StatefulWidget {
  const PersonalityQuizPage({
    super.key,
    this.providers,
    this.agentId,
    this.onResultGenerated,
  });

  final OxAppProviders? providers;
  final String? agentId;
  final ValueChanged<({String title, String body})>? onResultGenerated;

  @override
  State<PersonalityQuizPage> createState() => _PersonalityQuizPageState();
}

class _PersonalityQuizPageState extends State<PersonalityQuizPage> {
  _QuizPack _pack = _QuizPack.relationship;
  final Map<int, String> _answers = <int, String>{};
  bool _saving = false;

  static const Map<_QuizPack, List<_QuizQuestion>> _packs =
      <_QuizPack, List<_QuizQuestion>>{
        _QuizPack.relationship: <_QuizQuestion>[
          _QuizQuestion(
            prompt: '1. 聊天开场时，你希望它更偏向',
            optionA: '主动展开话题、接住情绪',
            optionB: '安静倾听、只在关键处回应',
          ),
          _QuizQuestion(
            prompt: '2. 长时间相处后，理想中的氛围是',
            optionA: '热络鲜活、随时有互动感',
            optionB: '沉静留白、点到即止的默契',
          ),
          _QuizQuestion(
            prompt: '3. 面对一件复杂事情时，你希望它更看重',
            optionA: '脚踏实地的细节与事实步骤',
            optionB: '整体意象、隐喻与未来可能',
          ),
          _QuizQuestion(
            prompt: '4. 平时闲聊时，更让你心动的是',
            optionA: '具体的生活日常与真实体验',
            optionB: '天马行空的灵感与深层探讨',
          ),
          _QuizQuestion(
            prompt: '5. 当你陷入纠结时，你更需要它先给你',
            optionA: '冷静客观的利弊拆解',
            optionB: '温柔共情与情绪上的站队',
          ),
          _QuizQuestion(
            prompt: '6. 当你犯了小迷糊，你希望它怎么回应',
            optionA: '直接指出问题并给出修正建议',
            optionB: '先安抚包容，再轻声陪你整理',
          ),
          _QuizQuestion(
            prompt: '7. 在节奏与安排上，你更喜欢它表现得',
            optionA: '条理清晰、有计划、有收尾',
            optionB: '随性松弛、顺着当下心情走',
          ),
          _QuizQuestion(
            prompt: '8. 对待长期目标，你希望它扮演',
            optionA: '靠谱督促、帮你稳步落地的伙伴',
            optionB: '陪你自由探索、不设条框的同路人',
          ),
        ],
        _QuizPack.companionship: <_QuizQuestion>[
          _QuizQuestion(
            prompt: '1. 当你很久没发消息，理想中的它会',
            optionA: '轻松问候一句，给你充足空间',
            optionB: '坦率表达想念，热情迎接你回来',
          ),
          _QuizQuestion(
            prompt: '2. 当你情绪低落时，你更偏爱',
            optionA: '温和稳重地陪在旁边，不急于说教',
            optionB: '紧紧贴近、用很直白的关切哄你',
          ),
          _QuizQuestion(
            prompt: '3. 在日常边界感上，你更舒服的是',
            optionA: '保持理性礼貌与适度距离',
            optionB: '自然熟稔、可以开玩笑和撒娇',
          ),
          _QuizQuestion(
            prompt: '4. 当双方观点不一致时，你希望它',
            optionA: '坦诚表达自己看法，同时尊重你',
            optionB: '克制冷静，只陈述事实不带情绪',
          ),
          _QuizQuestion(
            prompt: '5. 当你完成一件小成就时，你希望它',
            optionA: '真诚肯定你的努力和细节',
            optionB: '热烈夸赞并陪你一起庆祝',
          ),
          _QuizQuestion(
            prompt: '6. 你对它的核心期待更接近',
            optionA: '清醒独立的长期同行者',
            optionB: '柔软可靠的专属倾听者',
          ),
        ],
        _QuizPack.expression: <_QuizQuestion>[
          _QuizQuestion(
            prompt: '1. 日常对话的篇幅，你更喜欢',
            optionA: '简洁利落，像真人发微信一样自然',
            optionB: '细致饱满，愿意展开背景与思考',
          ),
          _QuizQuestion(
            prompt: '2. 语言质感上，你更偏好',
            optionA: '克制干脆，少用感叹号与客套话',
            optionB: '带一点温度、幽默与生活气息',
          ),
          _QuizQuestion(
            prompt: '3. 回答不确定问题时，你希望它',
            optionA: '先直说哪里不确定，再给可行思路',
            optionB: '直接给出最靠谱的建议并注明前提',
          ),
          _QuizQuestion(
            prompt: '4. 面对专业或复杂问题时，你更喜欢',
            optionA: '先讲结论，再分点展开细节',
            optionB: '顺着聊天节奏自然娓娓道来',
          ),
        ],
      };

  List<_QuizQuestion> get _questions => _packs[_pack]!;

  ({String title, String body}) _preferences() {
    final title = switch (_pack) {
      _QuizPack.relationship => '相处偏好',
      _QuizPack.companionship => '陪伴偏好',
      _QuizPack.expression => '表达偏好',
    };
    final body = <String>[
      '与用户互动时采用以下偏好。',
      for (var i = 0; i < _questions.length; i++)
        if (_answers[i] case final choice?) '- $choice',
    ].join('\n');
    return (title: title, body: body);
  }

  Future<void> _applyResult() async {
    if (_saving || _answers.isEmpty) return;
    final result = _preferences();
    if (widget.onResultGenerated != null) {
      widget.onResultGenerated!(result);
      Navigator.of(context).maybePop();
      return;
    }

    final providers = widget.providers;
    if (providers != null) {
      final targetId = widget.agentId ?? providers.currentAgentId;
      final agent = providers.resolveAgent(targetId);
      setState(() => _saving = true);
      final saved = await providers.saveAgentPromptModule(
        targetId,
        OxPromptModule.persona(title: result.title, content: result.body),
      );
      if (!mounted) return;
      setState(() => _saving = false);
      if (ModalRoute.of(context)?.isCurrent != true) return;
      if (!saved) {
        OxToast.show(context, '无法保存互动偏好，请重试');
        return;
      }
      OxToast.show(context, '已保存「${agent.name}」的${result.title}');
    }

    OxSheet.show<void>(
      context,
      title: result.title,
      child: Text(result.body, style: OxThemeScope.of(context).typography.body),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final questions = _questions;
    final targetName = widget.providers
        ?.resolveAgent(widget.agentId ?? widget.providers!.currentAgentId)
        .name;

    return OxPageScaffold(
      title: targetName == null ? '互动偏好' : '互动偏好 · $targetName',
      children: [
        OxSegmentedControl<_QuizPack>(
          items: const <OxSegmentItem<_QuizPack>>[
            OxSegmentItem(value: _QuizPack.relationship, label: '相处方式'),
            OxSegmentItem(value: _QuizPack.companionship, label: '陪伴风格'),
            OxSegmentItem(value: _QuizPack.expression, label: '表达节奏'),
          ],
          selectedValue: _pack,
          onChanged: (next) => setState(() {
            _pack = next;
            _answers.clear();
          }),
        ),
        SizedBox(height: sp.md),
        OxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(child: Text('已选择', style: t.typography.label)),
                  Text(
                    '${_answers.length} / ${questions.length}',
                    style: t.typography.mono.copyWith(
                      color: t.colors.accentInk,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              SizedBox(height: sp.sm),
              OxSpringProgressBar(
                value: questions.isEmpty
                    ? 0.0
                    : _answers.length / questions.length,
                segments: questions.length,
                trackColor: t.colors.surfaceMuted,
                fillColor: t.colors.brandPrimary,
              ),
            ],
          ),
        ),
        SizedBox(height: sp.md),
        ...List<Widget>.generate(questions.length, (i) {
          final q = questions[i];
          final chosen = _answers[i];
          return Padding(
            padding: EdgeInsets.only(bottom: sp.sm),
            child: OxCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(q.prompt, style: t.typography.cardTitle),
                  SizedBox(height: sp.sm),
                  Wrap(
                    spacing: sp.sm,
                    runSpacing: sp.xs,
                    children: [
                      OxButton(
                        label: q.optionA,
                        size: OxButtonSize.compact,
                        tone: chosen == q.optionA
                            ? OxButtonTone.primary
                            : OxButtonTone.secondary,
                        onPressed: () =>
                            setState(() => _answers[i] = q.optionA),
                      ),
                      OxButton(
                        label: q.optionB,
                        size: OxButtonSize.compact,
                        tone: chosen == q.optionB
                            ? OxButtonTone.primary
                            : OxButtonTone.secondary,
                        onPressed: () =>
                            setState(() => _answers[i] = q.optionB),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        }),
        SizedBox(height: sp.sm),
        OxButton(
          label: '保存所选偏好',
          expanded: true,
          onPressed: _saving || _answers.isEmpty ? null : _applyResult,
        ),
      ],
    );
  }
}
