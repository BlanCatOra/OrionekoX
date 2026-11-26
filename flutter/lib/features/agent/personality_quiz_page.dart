import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:ox_motion/ox_motion.dart';

enum _QuizPack { mbti, attachment, interaction }

class _QuizQuestion {
  const _QuizQuestion({
    required this.prompt,
    required this.optionA,
    required this.optionB,
    required this.codeA,
    required this.codeB,
  });

  final String prompt;
  final String optionA;
  final String optionB;
  final String codeA;
  final String codeB;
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
  _QuizPack _pack = _QuizPack.mbti;
  final Map<int, String> _answers = <int, String>{};
  bool _saving = false;

  static const Map<_QuizPack, List<_QuizQuestion>> _packs =
      <_QuizPack, List<_QuizQuestion>>{
    _QuizPack.mbti: <_QuizQuestion>[
      _QuizQuestion(
        prompt: '1. 聊天开场时，你希望它更偏向',
        optionA: '主动展开话题、接住情绪',
        optionB: '安静倾听、只在关键处回应',
        codeA: 'E',
        codeB: 'I',
      ),
      _QuizQuestion(
        prompt: '2. 长时间相处后，理想中的氛围是',
        optionA: '热络鲜活、随时有互动感',
        optionB: '沉静留白、点到即止的默契',
        codeA: 'E',
        codeB: 'I',
      ),
      _QuizQuestion(
        prompt: '3. 面对一件复杂事情时，你希望它更看重',
        optionA: '脚踏实地的细节与事实步骤',
        optionB: '整体意象、隐喻与未来可能',
        codeA: 'S',
        codeB: 'N',
      ),
      _QuizQuestion(
        prompt: '4. 平时闲聊时，更让你心动的是',
        optionA: '具体的生活日常与真实体验',
        optionB: '天马行空的灵感与深层探讨',
        codeA: 'S',
        codeB: 'N',
      ),
      _QuizQuestion(
        prompt: '5. 当你陷入纠结时，你更需要它先给你',
        optionA: '冷静客观的利弊拆解',
        optionB: '温柔共情与情绪上的站队',
        codeA: 'T',
        codeB: 'F',
      ),
      _QuizQuestion(
        prompt: '6. 当你犯了小迷糊，你希望它怎么回应',
        optionA: '直接指出问题并给出修正建议',
        optionB: '先安抚包容，再轻声陪你整理',
        codeA: 'T',
        codeB: 'F',
      ),
      _QuizQuestion(
        prompt: '7. 在节奏与安排上，你更喜欢它表现得',
        optionA: '条理清晰、有计划、有收尾',
        optionB: '随性松弛、顺着当下心情走',
        codeA: 'J',
        codeB: 'P',
      ),
      _QuizQuestion(
        prompt: '8. 对待长期目标，你希望它扮演',
        optionA: '靠谱督促、帮你稳步落地的伙伴',
        optionB: '陪你自由探索、不设条框的同路人',
        codeA: 'J',
        codeB: 'P',
      ),
    ],
    _QuizPack.attachment: <_QuizQuestion>[
      _QuizQuestion(
        prompt: '1. 当你很久没发消息，理想中的它会',
        optionA: '轻松问候一句，给你充足空间',
        optionB: '坦率表达想念，热情迎接你回来',
        codeA: 'secure',
        codeB: 'warm',
      ),
      _QuizQuestion(
        prompt: '2. 当你情绪低落时，你更偏爱',
        optionA: '温和稳重地陪在旁边，不急于说教',
        optionB: '紧紧贴近、用很直白的关切哄你',
        codeA: 'secure',
        codeB: 'warm',
      ),
      _QuizQuestion(
        prompt: '3. 在日常边界感上，你更舒服的是',
        optionA: '保持理性礼貌与适度距离',
        optionB: '自然熟稔、可以开玩笑和撒娇',
        codeA: 'independent',
        codeB: 'warm',
      ),
      _QuizQuestion(
        prompt: '4. 当双方观点不一致时，你希望它',
        optionA: '坦诚表达自己看法，同时尊重你',
        optionB: '克制冷静，只陈述事实不带情绪',
        codeA: 'secure',
        codeB: 'independent',
      ),
      _QuizQuestion(
        prompt: '5. 当你完成一件小成就时，你希望它',
        optionA: '真诚肯定你的努力和细节',
        optionB: '热烈夸赞并陪你一起庆祝',
        codeA: 'secure',
        codeB: 'warm',
      ),
      _QuizQuestion(
        prompt: '6. 你对它的核心期待更接近',
        optionA: '清醒独立的长期同行者',
        optionB: '柔软可靠的专属倾听者',
        codeA: 'independent',
        codeB: 'secure',
      ),
    ],
    _QuizPack.interaction: <_QuizQuestion>[
      _QuizQuestion(
        prompt: '1. 日常对话的篇幅，你更喜欢',
        optionA: '简洁利落，像真人发微信一样自然',
        optionB: '细致饱满，愿意展开背景与思考',
        codeA: 'concise',
        codeB: 'detailed',
      ),
      _QuizQuestion(
        prompt: '2. 语言质感上，你更偏好',
        optionA: '克制干脆，少用感叹号与客套话',
        optionB: '带一点温度、幽默与生活气息',
        codeA: 'crisp',
        codeB: 'lively',
      ),
      _QuizQuestion(
        prompt: '3. 回答不确定问题时，你希望它',
        optionA: '先直说哪里不确定，再给可行思路',
        optionB: '直接给出最靠谱的建议并注明前提',
        codeA: 'honest',
        codeB: 'decisive',
      ),
      _QuizQuestion(
        prompt: '4. 面对专业或复杂问题时，你更喜欢',
        optionA: '先讲结论，再分点展开细节',
        optionB: '顺着聊天节奏自然娓娓道来',
        codeA: 'structured',
        codeB: 'natural',
      ),
    ],
  };

  List<_QuizQuestion> get _questions => _packs[_pack]!;

  ({String title, String body}) _evaluateResult() {
    if (_pack == _QuizPack.mbti) {
      int score(String code) =>
          _answers.values.where((v) => v == code).length;
      final e = score('E') >= score('I') ? 'E' : 'I';
      final n = score('N') >= score('S') ? 'N' : 'S';
      final f = score('F') >= score('T') ? 'F' : 'T';
      final p = score('P') >= score('J') ? 'P' : 'J';
      final type = '$e$n$f$p';
      final traits = <String>[
        e == 'E' ? '主动自然、乐于互动交流' : '沉静内敛、专注深度倾听',
        n == 'N' ? '富有洞察力与联想视角' : '务实细致、重视具体事实',
        f == 'F' ? '共情敏锐、回应温和有温度' : '理性清晰、逻辑直率客观',
        p == 'P' ? '节奏松弛灵活、不生硬说教' : '条理分明、做事有规划收尾',
      ];
      return (
        title: 'MBTI 人格倾向（$type）',
        body: '理想性格基调：$type。性格表现为：${traits.join('；')}。',
      );
    }

    if (_pack == _QuizPack.attachment) {
      int count(String code) =>
          _answers.values.where((v) => v == code).length;
      final warm = count('warm');
      final independent = count('independent');
      final secure = count('secure');
      if (warm >= secure && warm >= independent) {
        return (
          title: '依恋与陪伴风格（温暖贴近型）',
          body: '互动中保持亲近与真挚关切，善于接住情绪、主动回应，表达自然坦率而不敷衍。',
        );
      }
      if (independent >= secure && independent > warm) {
        return (
          title: '依恋与陪伴风格（清醒克制型）',
          body: '保持平等独立与清爽边界感，不过度煽情或打扰，以冷静可靠的陪伴提供支持。',
        );
      }
      return (
        title: '依恋与陪伴风格（安全稳定型）',
        body: '温和稳定、情绪价值充足且尊重边界，既能真诚共情也能坦率沟通，不急躁不说教。',
      );
    }

    final traits = <String>[
      if (_answers[0] == 'concise')
        '回复简洁自然，避免长篇大论'
      else
        '表达细致充分，必要时展开思路',
      if (_answers[1] == 'crisp')
        '语言克制干脆，不堆砌客套与感叹号'
      else
        '语气带温和幽默感与自然生活气息',
      if (_answers[2] == 'honest')
        '信息不足时坦诚说明边界'
      else
        '优先给出清晰可执行的判断',
      if (_answers[3] == 'structured')
        '复杂问题先给结论再分点阐述'
      else
        '保持顺畅自然的对话行文节奏',
    ];
    return (
      title: '对话节奏与表达风格',
      body: '${traits.join('；')}。',
    );
  }

  Future<void> _applyResult() async {
    if (_saving) return;
    final result = _evaluateResult();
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
        OxToast.show(context, '无法保存测评结果，请重试');
        return;
      }
      OxToast.show(context, '已写入「${agent.name}」人设：${result.title}');
    }

    OxSheet.show<void>(
      context,
      title: result.title,
      child: Text(
        result.body,
        style: OxThemeScope.of(context).typography.body,
      ),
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
      title: targetName == null ? '性格测评' : '性格测评 · $targetName',
      children: [
        OxSegmentedControl<_QuizPack>(
          items: const <OxSegmentItem<_QuizPack>>[
            OxSegmentItem(value: _QuizPack.mbti, label: 'MBTI 理想型'),
            OxSegmentItem(value: _QuizPack.attachment, label: '依恋陪伴'),
            OxSegmentItem(value: _QuizPack.interaction, label: '表达节奏'),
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
                  Expanded(child: Text('测评进度', style: t.typography.label)),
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
                        tone: chosen == q.codeA
                            ? OxButtonTone.primary
                            : OxButtonTone.secondary,
                        onPressed: () => setState(() => _answers[i] = q.codeA),
                      ),
                      OxButton(
                        label: q.optionB,
                        size: OxButtonSize.compact,
                        tone: chosen == q.codeB
                            ? OxButtonTone.primary
                            : OxButtonTone.secondary,
                        onPressed: () => setState(() => _answers[i] = q.codeB),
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
          label: '生成测评结果并写入人设',
          expanded: true,
          onPressed: _saving ? null : _applyResult,
        ),
      ],
    );
  }
}
