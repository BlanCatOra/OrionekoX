import 'package:xml/xml.dart';

typedef OxPlanOption = ({String id, String label});
typedef OxPlanQuestion = ({
  String id,
  String title,
  List<OxPlanOption> options,
});

/// Operit 计划模式的独立问答块。保留原文供卡片绑定和复制。
class OxPlanQuestionnaire {
  const OxPlanQuestionnaire._(
    this.source,
    this.title,
    this.description,
    this.questions,
  );

  final String source, title, description;
  final List<OxPlanQuestion> questions;

  static final _unknownEntity = RegExp(
    r'&(?!amp;|lt;|gt;|quot;|apos;|#[0-9]+;|#x[0-9a-fA-F]+;)',
  );

  static OxPlanQuestionnaire? parse(String source) {
    if (_unknownEntity.hasMatch(source)) return null;
    try {
      final document = XmlDocument.parse(
        source.trim().replaceAll('\r\n', '\n'),
      );
      if (document.children.length != 1) return null;
      final root = document.rootElement;
      if (root.name.qualified.toLowerCase() != 'planask' ||
          root.attributes.isNotEmpty) {
        return null;
      }
      String? title, description;
      final questions = <OxPlanQuestion>[];
      final questionIds = <String>{};
      for (final node in root.children) {
        if (_spacing(node)) continue;
        if (node is! XmlElement) return null;
        switch (node.name.qualified.toLowerCase()) {
          case 'title':
            if (title != null || (title = _text(node)) == null) return null;
          case 'description':
            if (description != null || (description = _text(node)) == null) {
              return null;
            }
          case 'question':
            if (questions.length == 3) return null;
            final question = _question(node, questions.length + 1);
            if (question == null || !questionIds.add(question.id)) return null;
            questions.add(question);
          default:
            return null;
        }
      }
      if (questions.isEmpty) return null;
      return OxPlanQuestionnaire._(
        source,
        title ?? '',
        description ?? '',
        List.unmodifiable(questions),
      );
    } on XmlException {
      return null;
    }
  }

  static OxPlanQuestion? _question(XmlElement element, int ordinal) {
    final id = _id(element, 'q$ordinal');
    if (id == null) return null;
    String? title;
    final options = <OxPlanOption>[];
    final optionIds = <String>{};
    for (final node in element.children) {
      if (_spacing(node)) continue;
      if (node is! XmlElement) return null;
      switch (node.name.qualified.toLowerCase()) {
        case 'title':
          if (title != null || (title = _text(node)) == null) return null;
        case 'option':
          final optionId = _id(node, 'option_${options.length + 1}');
          final label = _text(node, allowId: true);
          if (optionId == null ||
              label == null ||
              label.isEmpty ||
              !optionIds.add(optionId)) {
            return null;
          }
          options.add((id: optionId, label: label));
        default:
          return null;
      }
    }
    if (title == null || title.isEmpty || options.length < 2) return null;
    return (id: id, title: title, options: List.unmodifiable(options));
  }

  static bool _spacing(XmlNode node) =>
      node is XmlText && node.value.trim().isEmpty;

  static String? _text(XmlElement element, {bool allowId = false}) {
    if ((!allowId && element.attributes.isNotEmpty) ||
        element.children.any((child) => child is! XmlText)) {
      return null;
    }
    return element.innerText.trim();
  }

  static String? _id(XmlElement element, String fallback) {
    if (element.attributes.isEmpty) return fallback;
    final attribute = element.attributes.singleOrNull;
    if (attribute?.name.qualified != 'id') return null;
    final id = attribute!.value.trim();
    return id.isEmpty ? fallback : id;
  }

  /// 生成 Operit 原版的普通用户消息。每题需要一项选择或一份自填答复。
  String? answerMessage(Map<String, String> answers) {
    if (answers.length != questions.length) return null;
    final lines = ['计划确认答复：', if (title.isNotEmpty) '主题：$title'];
    for (final question in questions) {
      final answer = answers[question.id]?.trim();
      if (answer == null || answer.isEmpty) return null;
      lines.add('- ${question.title}：$answer');
    }
    return lines.join('\n');
  }
}
