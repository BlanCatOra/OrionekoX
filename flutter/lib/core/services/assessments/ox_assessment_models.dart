enum OxAssessmentPerspective {
  self('我的自测'),
  agent('Agent 自测'),
  ideal('理想 Agent');

  const OxAssessmentPerspective(this.label);
  final String label;
}

class OxAssessmentOption {
  const OxAssessmentOption(this.value, this.label);

  final int value;
  final String label;
}

class OxAssessmentItem {
  const OxAssessmentItem(
    this.id,
    this.text,
    this.facetId, {
    this.reverseKeyed = false,
  });

  /// 题号来自量表的发布顺序，随量表版本固定。
  final int id;
  final String text;
  final String facetId;
  final bool reverseKeyed;
}

class OxAssessmentScale {
  const OxAssessmentScale(this.id, this.label, {this.domainId});

  final String id;
  final String label;
  final String? domainId;
}

class OxAssessmentScaleScore {
  const OxAssessmentScaleScore(this.scale, this.value, this.min, this.max);

  final OxAssessmentScale scale;
  final int value;
  final int min;
  final int max;

  Map<String, Object> toJson() => {
    'id': scale.id,
    'label': scale.label,
    'score': value,
    'min': min,
    'max': max,
  };
}

class OxAssessmentResult {
  OxAssessmentResult({
    required Iterable<OxAssessmentScaleScore> domains,
    required Iterable<OxAssessmentScaleScore> facets,
  }) : domains = List.unmodifiable(domains),
       facets = List.unmodifiable(facets);

  final List<OxAssessmentScaleScore> domains;
  final List<OxAssessmentScaleScore> facets;
}

class OxAssessmentDefinition {
  const OxAssessmentDefinition({
    required this.id,
    required this.version,
    required this.name,
    required this.title,
    required this.instructions,
    required this.durationLabel,
    required this.authorCredit,
    required this.itemsSource,
    required this.scoringSource,
    required this.licenseSource,
    required this.paperSource,
    required this.translationValidationSource,
    required this.options,
    required this.domains,
    required this.facets,
    required this.items,
  });

  final String id;
  final String version;
  final String name;
  final String title;
  final String instructions;
  final String durationLabel;
  final String authorCredit;
  final String itemsSource;
  final String scoringSource;
  final String licenseSource;
  final String paperSource;
  final String translationValidationSource;
  final List<OxAssessmentOption> options;
  final List<OxAssessmentScale> domains;
  final List<OxAssessmentScale> facets;
  final List<OxAssessmentItem> items;

  OxAssessmentItem? findItem(int id) {
    for (final item in items) {
      if (item.id == id) return item;
    }
    return null;
  }

  bool allowsValue(int value) => options.any((option) => option.value == value);

  /// 汇总完整答案，正向题取原值，反向题按选项范围翻转后求和。
  OxAssessmentResult score(Map<int, int> answers) {
    if (answers.length != items.length) {
      throw ArgumentError('请完成量表中的全部题目。');
    }
    final min = options.first.value;
    final max = options.last.value;
    final scores = <String, int>{};
    final counts = <String, int>{};
    for (final item in items) {
      final value = answers[item.id];
      if (value == null || !allowsValue(value)) {
        throw ArgumentError('量表中有缺失或超出范围的选项。');
      }
      final keyed = item.reverseKeyed ? min + max - value : value;
      scores.update(
        item.facetId,
        (score) => score + keyed,
        ifAbsent: () => keyed,
      );
      counts.update(item.facetId, (count) => count + 1, ifAbsent: () => 1);
    }
    for (final facet in facets) {
      final domain = facet.domainId!;
      final score = scores[facet.id]!;
      final count = counts[facet.id]!;
      scores.update(domain, (total) => total + score, ifAbsent: () => score);
      counts.update(domain, (total) => total + count, ifAbsent: () => count);
    }

    OxAssessmentScaleScore resultFor(OxAssessmentScale scale) {
      final count = counts[scale.id]!;
      return OxAssessmentScaleScore(
        scale,
        scores[scale.id]!,
        min * count,
        max * count,
      );
    }

    return OxAssessmentResult(
      domains: domains.map(resultFor),
      facets: facets.map(resultFor),
    );
  }
}

class OxAssessmentRun {
  OxAssessmentRun({
    required this.runId,
    required this.definition,
    required this.revision,
    required Map<int, int> answers,
    required this.createdAt,
    required this.updatedAt,
    required this.completedAt,
    required this.summaryShared,
    this.modelLabel = '',
    this.editedAfterModel = false,
  }) : answers = Map.unmodifiable({
         for (final item in definition.items)
           if (answers.containsKey(item.id)) item.id: answers[item.id]!,
       });

  final String runId;
  final OxAssessmentDefinition definition;
  final int revision;
  final String modelLabel;
  final bool editedAfterModel;
  final Map<int, int> answers;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? completedAt;
  final bool summaryShared;

  int get answeredCount => answers.length;

  OxAssessmentItem? get nextUnanswered {
    for (final item in definition.items) {
      if (!answers.containsKey(item.id)) return item;
    }
    return null;
  }

  OxAssessmentResult? get result =>
      completedAt == null ? null : definition.score(answers);
}

/// 用户授权后对 Agent 提供的量表摘要。
class OxAssessmentSummary {
  OxAssessmentSummary({
    required this.instrumentId,
    required this.version,
    required this.name,
    required Iterable<OxAssessmentScaleScore> domains,
  }) : domains = List.unmodifiable(domains);

  final String instrumentId;
  final String version;
  final String name;
  final List<OxAssessmentScaleScore> domains;

  Map<String, Object> toJson() => {
    'instrumentId': instrumentId,
    'version': version,
    'name': name,
    'scoreType': 'raw',
    'domains': [for (final domain in domains) domain.toJson()],
  };
}
