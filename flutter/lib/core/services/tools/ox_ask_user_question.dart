import 'dart:convert';

import 'ox_tool_registry.dart';

class OxUserQuestionOption {
  const OxUserQuestionOption({
    required this.id,
    required this.label,
    this.description = '',
  });

  final String id;
  final String label;
  final String description;
}

class OxUserQuestion {
  OxUserQuestion({
    required this.id,
    required this.question,
    required List<OxUserQuestionOption> options,
    this.header = '',
    this.allowFreeText = false,
    this.multiSelect = false,
  }) : options = List.unmodifiable(options);

  final String id;
  final String question;
  final List<OxUserQuestionOption> options;
  final String header;
  final bool allowFreeText;
  final bool multiSelect;
}

class OxUserQuestionAnswer {
  const OxUserQuestionAnswer.option(String id)
    : optionId = id,
      optionIds = null,
      text = null;
  OxUserQuestionAnswer.options(Iterable<String> ids)
    : optionId = null,
      optionIds = List.unmodifiable(ids),
      text = null;
  const OxUserQuestionAnswer.freeText(String value)
    : optionId = null,
      optionIds = null,
      text = value;

  static const maxTextLength = 2000;

  final String? optionId;
  final List<String>? optionIds;
  final String? text;
}

class OxUserQuestionnaire {
  OxUserQuestionnaire({
    required List<OxUserQuestion> questions,
    this.title = '等待答复',
    this.description = '',
  }) : questions = List.unmodifiable(_checkedQuestions(questions));

  final List<OxUserQuestion> questions;
  final String title;
  final String description;

  static List<OxUserQuestion> _checkedQuestions(
    List<OxUserQuestion> questions,
  ) {
    if (questions.isEmpty ||
        questions.map((question) => question.id).toSet().length !=
            questions.length) {
      throw const FormatException('问题列表需要至少一项，且问题 ID 必须唯一。');
    }
    for (final question in questions) {
      if (question.multiSelect && question.options.isEmpty) {
        throw const FormatException('多选题需要至少一个选项。');
      }
      if ((!question.allowFreeText && question.options.isEmpty) ||
          question.options.map((option) => option.id).toSet().length !=
              question.options.length) {
        throw const FormatException('问题需要可作答的选项或自填答复，且选项 ID 必须唯一。');
      }
    }
    return questions;
  }

  Map<String, OxUserQuestionAnswer>? validateAnswers(
    Map<String, OxUserQuestionAnswer> answers,
  ) {
    if (answers.length != questions.length) return null;
    final validated = <String, OxUserQuestionAnswer>{};
    for (final question in questions) {
      final answer = answers[question.id];
      if (answer == null) return null;
      if (answer.optionId case final id?) {
        if (question.multiSelect ||
            !question.options.any((option) => option.id == id)) {
          return null;
        }
        validated[question.id] = answer;
      } else if (answer.optionIds case final ids?) {
        if (!question.multiSelect || ids.isEmpty) return null;
        final selected = ids.toSet();
        if (selected.length != ids.length) return null;
        final orderedIds = [
          for (final option in question.options)
            if (selected.contains(option.id)) option.id,
        ];
        if (orderedIds.length != ids.length) return null;
        validated[question.id] = OxUserQuestionAnswer.options(orderedIds);
      } else {
        final text = answer.text!.trim();
        if (!question.allowFreeText ||
            text.isEmpty ||
            text.length > OxUserQuestionAnswer.maxTextLength) {
          return null;
        }
        validated[question.id] = OxUserQuestionAnswer.freeText(text);
      }
    }
    return Map.unmodifiable(validated);
  }
}

class OxUserQuestionnaireResponse {
  const OxUserQuestionnaireResponse.cancelled() : answers = null;
  OxUserQuestionnaireResponse.answered(Map<String, OxUserQuestionAnswer> values)
    : answers = Map.unmodifiable(values);

  final Map<String, OxUserQuestionAnswer>? answers;
}

typedef OxRequestUserAnswers = Future<OxUserQuestionnaireResponse> Function(
  OxUserQuestionnaire questions,
);

abstract final class OxAskUserQuestion {
  static const name = 'ask_user_question';
  static const _maxQuestions = 3;
  static const _maxOptions = 6;
  static const _idPattern = r'^[A-Za-z0-9_.-]{1,64}$';
  static final _id = RegExp(_idPattern);

  static const spec = OxToolSpec(
    name: name,
    description:
        '需要用户选择或补充信息时，在当前聊天里逐题询问并等待答复。'
        '每次询问 1 至 3 题，为问题和题内选项提供稳定 ID。'
        '多选题设置 multi_select，所选项按展示顺序返回 option_ids 与 labels。'
        '设置 allow_free_text 时，用户可以用自填答复替代所选项。'
        '使用本地固定问卷时传 assessment_id，修订一道旧答案时同时传 item_id。'
        'questions 与 assessment_id 二选一。收到 cancelled 表示用户已取消这次答复。',
    source: OxToolSource.builtin,
    policy: OxToolPolicy.auto,
    inputSchema: {
      'type': 'object',
      'properties': {
        'assessment_id': {'type': 'string', 'description': '本地固定问卷 ID。'},
        'item_id': {'type': 'string', 'description': '需修改旧答复的问卷题目 ID。'},
        'questions': {
          'type': 'array',
          'minItems': 1,
          'maxItems': _maxQuestions,
          'items': {
            'type': 'object',
            'properties': {
              'id': {'type': 'string', 'pattern': _idPattern},
              'question': {'type': 'string', 'maxLength': 480},
              'header': {'type': 'string', 'maxLength': 64},
              'allow_free_text': {'type': 'boolean'},
              'multi_select': {
                'type': 'boolean',
                'description': '默认单选。设为 true 时提供至少一个选项，用户可选择一项或多项。',
              },
              'options': {
                'type': 'array',
                'maxItems': _maxOptions,
                'description': '仅需自填答复时传空列表，并设置 allow_free_text。',
                'items': {
                  'type': 'object',
                  'properties': {
                    'id': {'type': 'string', 'pattern': _idPattern},
                    'label': {'type': 'string', 'maxLength': 140},
                    'description': {'type': 'string', 'maxLength': 240},
                  },
                  'required': ['id', 'label'],
                  'additionalProperties': false,
                },
              },
            },
            'required': ['id', 'question', 'options'],
            'additionalProperties': false,
          },
        },
      },
      'additionalProperties': false,
    },
  );

  static void validateAssessmentArguments(Map<String, dynamic> arguments) {
    if (arguments.keys.any(
      (key) => key != 'assessment_id' && key != 'item_id',
    )) {
      throw const FormatException('传入 assessment_id 时，可同时指定 item_id。');
    }
    _readText(arguments['assessment_id'], 'assessment_id', 128);
    if (arguments.containsKey('item_id')) {
      _readText(arguments['item_id'], 'item_id', 128);
    }
  }

  static OxUserQuestionnaire parse(Map<String, dynamic> arguments) {
    final items = arguments['questions'];
    if (arguments.length != 1 ||
        items is! List ||
        items.isEmpty ||
        items.length > _maxQuestions) {
      throw const FormatException('questions 需要包含 1 至 3 个问题。');
    }
    return OxUserQuestionnaire(questions: items.map(_question).toList());
  }

  static OxUserQuestion _question(Object? item) {
    if (item is! Map ||
        item.keys.any(
          (key) => !const {
            'id',
            'question',
            'header',
            'options',
            'allow_free_text',
            'multi_select',
          }.contains(key),
        )) {
      throw const FormatException('问题包含无效字段。');
    }
    final options = item['options'];
    final allowFreeText = item['allow_free_text'] ?? false;
    if (options is! List ||
        options.length > _maxOptions ||
        allowFreeText is! bool) {
      throw const FormatException('每题最多提供 6 个选项，allow_free_text 需要布尔值。');
    }
    final multiSelect = item.containsKey('multi_select')
        ? item['multi_select']
        : false;
    if (multiSelect is! bool) {
      throw const FormatException('multi_select 需要布尔值。');
    }
    return OxUserQuestion(
      id: _readId(item['id']),
      question: _readText(item['question'], 'question', 480),
      header: _readText(item['header'] ?? '', 'header', 64, optional: true),
      options: options.map(_option).toList(),
      allowFreeText: allowFreeText,
      multiSelect: multiSelect,
    );
  }

  static OxUserQuestionOption _option(Object? item) {
    if (item is! Map ||
        item.keys.any(
          (key) => !const {'id', 'label', 'description'}.contains(key),
        )) {
      throw const FormatException('选项包含无效字段。');
    }
    return OxUserQuestionOption(
      id: _readId(item['id']),
      label: _readText(item['label'], 'label', 140),
      description: _readText(
        item['description'] ?? '',
        'description',
        240,
        optional: true,
      ),
    );
  }

  static String _readId(Object? value) {
    if (value is String && _id.hasMatch(value)) return value;
    throw const FormatException('ID 需要 1 至 64 个字母、数字、点、下划线或连字符。');
  }

  static String _readText(
    Object? value,
    String field,
    int max, {
    bool optional = false,
  }) {
    if (value is String && value.length <= max) {
      final text = value.trim();
      if (optional || text.isNotEmpty) return text;
    }
    throw FormatException('$field 需要 ${optional ? '0' : '1'} 至 $max 个字符。');
  }

  static String encode(
    OxUserQuestionnaire questions,
    OxUserQuestionnaireResponse response,
  ) {
    final answers = response.answers;
    if (answers == null) return jsonEncode({'status': 'cancelled'});
    final validated = questions.validateAnswers(answers);
    if (validated == null) throw const FormatException('答复与当前问题不匹配。');
    return jsonEncode({
      'status': 'answered',
      'answers': {
        for (final question in questions.questions)
          question.id: switch (validated[question.id]!) {
            OxUserQuestionAnswer(optionId: final id?) => {
              'option_id': id,
              'label': question.options
                  .firstWhere((option) => option.id == id)
                  .label,
            },
            OxUserQuestionAnswer(optionIds: final ids?) => {
              'option_ids': ids,
              'labels': [
                for (final option in question.options)
                  if (ids.contains(option.id)) option.label,
              ],
            },
            OxUserQuestionAnswer(:final text) => {'text': text},
          },
      },
    });
  }
}
