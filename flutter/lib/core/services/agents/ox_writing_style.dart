enum OxStyleLevel {
  off('关闭'),
  weak('弱'),
  medium('中'),
  strong('强');

  const OxStyleLevel(this.label);
  final String label;
}

enum OxWritingStyle {
  deai(
    'deai',
    '去 AI 味',
    '少用套话，直接说事。',
    '直接进入主题，省去模板化的开场和总结。',
    '用自然的语序和长短句直接表达。删去套用的开场、编号过渡和重复总结。',
  ),
  defensive(
    'defensive',
    '去无依据的限定',
    '删去没有依据的自我限定。',
    '直接答复，指出有依据的不确定性和具体限制。',
    '逐项核对限定语的依据。删去空泛的自我评价，保留与结论有关的不确定性、适用条件和风险。',
  ),
  webnovel(
    'webnovel',
    '去套路网文',
    '少用套话，用具体动作写场景。',
    '用动作、对话和现场细节呈现情绪，省去惯用的神态描写。',
    '把套用的神态、比喻和情绪标签改为人物此刻可观察的动作、对话或环境细节。',
  ),
  lowInfo(
    'low_info',
    '去低信息密度',
    '少说空话，补上具体信息。',
    '删去重复结论和空泛过渡，让每句话补充一项信息。',
    '省去对提问的复述、空泛的强调和同义重复，保留能推进回答的事实与步骤。',
  ),
  highInfo(
    'high_info',
    '去过高信息密度',
    '适当展开，把密集的句子分开。',
    '拆开同时引入多个概念的句子，在要点间补上必要的解释。',
    '一句集中说明一件事。首次出现的术语用白话解释，分段交代步骤之间的关系。',
  );

  const OxWritingStyle(
    this.key,
    this.label,
    this.weak,
    this.medium,
    this.strong,
  );
  final String key;
  final String label;
  final String weak;
  final String medium;
  final String strong;

  String instruction(OxStyleLevel level) => switch (level) {
    OxStyleLevel.off => '',
    OxStyleLevel.weak => weak,
    OxStyleLevel.medium => medium,
    OxStyleLevel.strong => strong,
  };

  static const densityNote = '两项信息密度设置都选了强，本次各按中档生效。调整其中一项后，另一项将恢复所选强度。';

  static ({String text, List<String> notes}) resolve(
    Map<OxWritingStyle, OxStyleLevel> global,
    Map<OxWritingStyle, OxStyleLevel> local, {
    Map<OxWritingStyle, String> globalTexts = const {},
    Map<OxWritingStyle, String> localTexts = const {},
  }) {
    final levels = {...global, ...local};
    final conflict =
        levels[lowInfo] == OxStyleLevel.strong &&
        levels[highInfo] == OxStyleLevel.strong;
    if (conflict) {
      levels[lowInfo] = OxStyleLevel.medium;
      levels[highInfo] = OxStyleLevel.medium;
    }
    final lines = [
      for (final style in values)
        if ((levels[style] ?? OxStyleLevel.off) != OxStyleLevel.off)
          (local.containsKey(style) ? localTexts[style] : globalTexts[style]) ??
              style.instruction(levels[style]!),
    ];
    return (
      text: lines.isEmpty ? '' : '## 写作风格\n${lines.join('\n')}',
      notes: [if (conflict) densityNote],
    );
  }
}
