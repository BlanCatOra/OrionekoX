import 'dart:convert';

import '../tools/ox_ask_user_question.dart';
import '../tools/ox_tool_registry.dart';
import 'ox_assessment_catalog.dart';
import 'ox_assessment_store.dart';

abstract final class OxAssessmentChat {
  static const catalogTool = OxToolSpec(
    name: 'assessment_catalog',
    description: '浏览本机正式问卷。可按题号查阅原题和选项，或读取用户已分享的结果。',
    source: OxToolSource.builtin,
    policy: OxToolPolicy.auto,
    inputSchema: {
      'type': 'object',
      'properties': {
        'assessment_id': {'type': 'string'},
        'item_id': {'type': 'string', 'description': '量表中的原始题号'},
      },
      'additionalProperties': false,
    },
  );

  static Map<String, Object> _metadata(OxAssessmentDefinition definition) => {
    'id': definition.id,
    'version': definition.version,
    'name': definition.name,
    'title': definition.title,
    'item_count': definition.items.length,
    'items_source': definition.itemsSource,
  };

  static OxAssessmentDefinition _definition(Object? id) {
    final definition = id is String ? OxAssessmentCatalog.find(id) : null;
    if (definition == null) throw const FormatException('请先选择已安装的问卷。');
    return definition;
  }

  static OxAssessmentItem _item(OxAssessmentDefinition definition, Object? id) {
    final value = id is String ? int.tryParse(id) : null;
    final item = value == null ? null : definition.findItem(value);
    if (item == null) throw const FormatException('请指定量表中的题号。');
    return item;
  }

  static Future<String> read(
    OxAssessmentStore store,
    Map<String, dynamic> arguments,
  ) async {
    if (arguments.isEmpty) {
      return jsonEncode({
        'assessments': OxAssessmentCatalog.definitions.map(_metadata).toList(),
      });
    }
    if (arguments.keys.any(
      (key) => key != 'assessment_id' && key != 'item_id',
    )) {
      throw const FormatException('请核对问卷查询字段。');
    }
    final definition = _definition(arguments['assessment_id']);
    if (arguments.containsKey('item_id')) {
      final item = _item(definition, arguments['item_id']);
      return jsonEncode({
        ..._metadata(definition),
        'item_id': item.id.toString(),
        'question': item.text,
        'options': [
          for (final option in definition.options)
            {'id': option.value.toString(), 'label': option.label},
        ],
      });
    }
    final summary = await store.sharedSummary(definition.id);
    return jsonEncode({
      ..._metadata(definition),
      if (summary != null) 'shared_summary': summary.toJson(),
    });
  }

  static Future<String> ask(
    OxAssessmentStore store,
    Map<String, dynamic> arguments,
    OxRequestUserAnswers askUser,
    void Function() checkCurrent,
  ) async {
    final definition = _definition(arguments['assessment_id']);
    final revisionItem = arguments.containsKey('item_id')
        ? _item(definition, arguments['item_id'])
        : null;
    checkCurrent();
    OxAssessmentRun run;
    if (revisionItem == null) {
      run = await store.start(definition.id);
    } else {
      final saved = await store.load(definition.id);
      if (saved == null || !saved.answers.containsKey(revisionItem.id)) {
        throw const FormatException('这道题还没有已保存的答案。');
      }
      run = saved;
    }

    String result(String status, [int? item]) => jsonEncode({
      'status': status,
      'assessment_id': definition.id,
      'version': definition.version,
      'answered_count': run.answeredCount,
      'item_count': definition.items.length,
      if (item != null) 'item_id': item.toString(),
    });

    while (true) {
      checkCurrent();
      final item = revisionItem ?? run.nextUnanswered;
      if (item == null) {
        run = await store.finish(
          definition.id,
          runId: run.runId,
          expectedRevision: run.revision,
          checkCurrent: checkCurrent,
        );
        return result('completed');
      }
      final itemId = item.id.toString();
      final previous = run.answers[item.id];
      final form = OxUserQuestionnaire(
        title: definition.title,
        description: revisionItem == null
            ? '按你的实际情况作答。作答保存在此设备。'
            : '确认后更新本机答案。',
        questions: [
          OxUserQuestion(
            id: itemId,
            header: '第 $itemId 题 · 共 ${definition.items.length} 题',
            question: item.text,
            options: [
              for (final option in definition.options)
                OxUserQuestionOption(
                  id: option.value.toString(),
                  label: option.label,
                  description: previous == option.value ? '当前答案' : '',
                ),
            ],
          ),
        ],
      );
      final answer = await askUser(form);
      checkCurrent();
      if (answer.answers == null) return result('cancelled');
      final picked = form.validateAnswers(answer.answers!)?[itemId]?.optionId;
      if (picked == null) throw const FormatException('请选择这道题提供的选项。');
      run = await store.answer(
        definition.id,
        runId: run.runId,
        expectedRevision: run.revision,
        itemId: item.id,
        value: int.parse(picked),
        checkCurrent: checkCurrent,
      );
      if (revisionItem != null) return result('revised', item.id);
    }
  }
}
