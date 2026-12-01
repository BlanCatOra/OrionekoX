import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/assessments/ox_assessment_catalog.dart';
import 'package:orionekox/core/services/assessments/ox_assessment_chat.dart';
import 'package:orionekox/core/services/assessments/ox_assessment_store.dart';
import 'package:orionekox/core/services/tools/ox_ask_user_question.dart';

const _instrumentId = 'ipip-neo-120';
final _definition = OxAssessmentCatalog.find(_instrumentId)!;

Future<OxAssessmentRun> _answer(
  OxAssessmentStore store,
  OxAssessmentRun run,
  int itemId,
  int value, {
  void Function()? checkCurrent,
}) => store.answer(
  _instrumentId,
  runId: run.runId,
  expectedRevision: run.revision,
  itemId: itemId,
  value: value,
  checkCurrent: checkCurrent,
);

Matcher _failsWith(OxAssessmentError code) => throwsA(
  isA<OxAssessmentException>().having((error) => error.code, '错误码', code),
);

void main() {
  test('自测、理想 Agent 和各 Agent 的答卷独立保存', () async {
    final dir = Directory.systemTemp.createTempSync('assessment_subjects_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/state.json';
    const id = 'ipip-ipc-32';
    final root = OxAssessmentStore(path);
    final ideal = root.forPerspective(OxAssessmentPerspective.ideal);
    final model = root.forPerspective(
      OxAssessmentPerspective.agent,
      agentId: 'a',
    );
    final run = await model.start(id);
    final saved = await model.completeFromModel(
      run,
      modelLabel: 'fixture-model',
      answers: {for (final item in run.definition.items) item.id: 3},
      checkCurrent: () {},
    );
    final scores = saved.result!.domains;
    expect(scores, hasLength(8));
    expect(
      scores.map((score) => (score.value, score.min, score.max)),
      List.filled(8, (12, 4, 20)),
    );
    expect(await root.load(id), isNull);
    expect(await ideal.load(id), isNull);
    expect(
      await root
          .forPerspective(OxAssessmentPerspective.agent, agentId: 'b')
          .load(id),
      isNull,
    );
    final restored = OxAssessmentStore(path)
        .forPerspective(OxAssessmentPerspective.agent, agentId: 'a');
    expect((await restored.load(id))!.modelLabel, 'fixture-model');
    final updated = await restored.answer(
      id,
      runId: saved.runId,
      expectedRevision: saved.revision,
      itemId: 1,
      value: 4,
    );
    expect(updated.editedAfterModel, isTrue);
  });

  test('聊天修订沿用原题，等用户提交后保存，工具回执仅含进度', () async {
    final store = OxAssessmentStore(null);
    final initial = await store.start(_instrumentId);
    await _answer(store, initial, 1, 2);
    const args = {'assessment_id': _instrumentId, 'item_id': '1'};

    final cancelled = await OxAssessmentChat.ask(store, args, (form) async {
      expect(form.questions.single.question, _definition.findItem(1)!.text);
      expect(
        form.questions.single.options
            .singleWhere((o) => o.id == '2')
            .description,
        '当前答案',
      );
      return const OxUserQuestionnaireResponse.cancelled();
    }, () {});
    expect(jsonDecode(cancelled)['status'], 'cancelled');
    expect((await store.load(_instrumentId))!.answers, {1: 2});

    final receipt = await OxAssessmentChat.ask(store, args, (_) async {
      return OxUserQuestionnaireResponse.answered({
        '1': const OxUserQuestionAnswer.option('5'),
      });
    }, () {});
    expect(jsonDecode(receipt), {
      'status': 'revised',
      'assessment_id': _instrumentId,
      'version': _definition.version,
      'answered_count': 1,
      'item_count': 120,
      'item_id': '1',
    });
    expect((await store.load(_instrumentId))!.answers, {1: 5});
  });

  test('普通话版逐题保留发布题号、题文和 Johnson 计分键', () {
    expect(
      _definition.items.map((item) => item.id),
      List.generate(120, (i) => i + 1),
    );
    expect(_definition.options.map((option) => option.value), [1, 2, 3, 4, 5]);
    expect(_definition.findItem(121), isNull);
    expect(OxAssessmentCatalog.find('other'), isNull);
    // 对照 IPIP 普通话发布页与 Johnson 计分表得到的题号、题文、侧面和反向题清单。
    final items = [
      for (final item in _definition.items)
        [item.id, item.text, item.facetId, item.reverseKeyed],
    ];
    expect(
      sha256.convert(utf8.encode(jsonEncode(items))).toString(),
      'a7a67ce9aad7632d6c0e8ad76cbc762e0e0ebb62d9a9f39e106015a772d28947',
    );
  });

  test('五维与三十侧面按正反键求和，缺项或越界无法计分', () {
    final allOne = {for (var id = 1; id <= 120; id++) id: 1};
    final allFive = {for (var id = 1; id <= 120; id++) id: 5};
    final first = _definition.score(allOne);
    final last = _definition.score(allFive);
    expect(first.domains.map((score) => score.scale.id), [
      'N',
      'E',
      'O',
      'A',
      'C',
    ]);
    // 官方对照表的五维反向项数依次为 7、6、12、17、13。
    expect(first.domains.map((score) => score.value), [52, 48, 72, 92, 76]);
    expect(last.domains.map((score) => score.value), [92, 96, 72, 52, 68]);
    expect(
      first.domains.map((score) => (score.min, score.max)),
      List.filled(5, (24, 120)),
    );
    expect(
      first.facets.map((score) => (score.min, score.max)),
      List.filled(30, (4, 20)),
    );
    final answers = {for (var id = 1; id <= 120; id++) id: 3};
    for (final id in [28, 58, 88]) {
      answers[id] = 5;
    }
    answers[118] = 1;
    final mixed = _definition.score(answers);
    expect(
      mixed.facets.singleWhere((score) => score.scale.id == 'O6').value,
      16,
    );
    expect(mixed.domains.map((score) => score.value), [72, 72, 76, 72, 72]);
    expect(() => _definition.score({...answers, 88: 6}), throwsArgumentError);
    expect(() => _definition.score(answers..remove(88)), throwsArgumentError);
  });

  test('按题号保存和续答，修订前置检查失败时保留当前答案', () async {
    final root = Directory.systemTemp.createTempSync('ox-assessment-store-');
    addTearDown(() => root.deleteSync(recursive: true));
    final path = '${root.path}/state.json';
    final store = OxAssessmentStore(path);
    final secondStore = OxAssessmentStore(path);
    final run = await store.start(_instrumentId);
    await expectLater(
      _answer(store, run, 2, 5),
      _failsWith(OxAssessmentError.invalidAnswer),
    );
    await expectLater(
      _answer(store, run, 1, 0),
      _failsWith(OxAssessmentError.invalidAnswer),
    );
    await expectLater(
      store.finish(
        _instrumentId,
        runId: run.runId,
        expectedRevision: run.revision,
      ),
      _failsWith(OxAssessmentError.incomplete),
    );
    final first = await _answer(store, run, 1, 3);
    final loaded = (await secondStore.load(_instrumentId))!;
    expect(loaded.runId, run.runId);
    expect(loaded.answers, {1: 3});
    expect(loaded.nextUnanswered?.id, 2);
    expect(loaded.revision, first.revision);

    final accepted = _answer(store, loaded, 2, 4);
    final conflicting = _answer(secondStore, loaded, 1, 1);
    await expectLater(conflicting, _failsWith(OxAssessmentError.conflict));
    final latest = await accepted;
    await expectLater(
      _answer(
        secondStore,
        latest,
        1,
        5,
        checkCurrent: () => throw StateError('作答会话已结束。'),
      ),
      throwsStateError,
    );
    expect((await secondStore.load(_instrumentId))!.answers, {1: 3, 2: 4});
    final edited = await _answer(secondStore, latest, 1, 5);
    expect(edited.answers.keys, [1, 2]);
    final saved = File('$path.assessments/$_instrumentId.json');
    expect((jsonDecode(await saved.readAsString()) as Map)['answers'], [
      {'itemId': 1, 'value': 5},
      {'itemId': 2, 'value': 4},
    ]);

    await secondStore.delete(
      _instrumentId,
      runId: edited.runId,
      expectedRevision: edited.revision,
    );
    final restarted = await store.start(_instrumentId);
    expect(restarted.runId, isNot(edited.runId));
    expect(restarted.answers, isEmpty);
    await expectLater(
      _answer(store, run, 1, 5),
      _failsWith(OxAssessmentError.conflict),
    );
  });

  test('完成答卷后修订原题重算分数，已授权摘要需重新授权', () async {
    final root = Directory.systemTemp.createTempSync('ox-assessment-result-');
    addTearDown(() => root.deleteSync(recursive: true));
    final path = '${root.path}/state.json';
    final store = OxAssessmentStore(path);
    var run = await store.start(_instrumentId);
    for (final item in _definition.items) {
      run = await _answer(store, run, item.id, 3);
    }
    expect(run.result, isNull);
    expect(await store.sharedSummary(_instrumentId), isNull);
    await expectLater(
      store.finish(
        _instrumentId,
        runId: run.runId,
        expectedRevision: run.revision,
        checkCurrent: () => throw StateError('作答会话已结束。'),
      ),
      throwsStateError,
    );
    expect((await store.load(_instrumentId))!.result, isNull);
    run = await store.finish(
      _instrumentId,
      runId: run.runId,
      expectedRevision: run.revision,
    );
    expect(run.result!.domains.map((score) => score.value), List.filled(5, 72));
    expect(await store.sharedSummary(_instrumentId), isNull);

    run = await store.setSummarySharing(
      _instrumentId,
      runId: run.runId,
      expectedRevision: run.revision,
      enabled: true,
    );
    final secondStore = OxAssessmentStore(path);
    final summary = (await secondStore.sharedSummary(_instrumentId))!.toJson();
    expect(summary.keys, [
      'instrumentId',
      'version',
      'name',
      'scoreType',
      'domains',
    ]);
    expect(summary['scoreType'], 'raw');
    expect(summary['domains'], hasLength(5));
    final same = await _answer(store, run, 88, 3);
    expect(same.revision, run.revision);
    expect(same.summaryShared, isTrue);

    final edited = await _answer(secondStore, run, 88, 5);
    expect(edited.completedAt, run.completedAt);
    expect(edited.runId, run.runId);
    expect(edited.answeredCount, 120);
    expect(edited.answers[88], 5);
    expect(
      edited.result!.facets
          .singleWhere((score) => score.scale.id == 'O6')
          .value,
      10,
    );
    expect(
      edited.result!.domains
          .singleWhere((score) => score.scale.id == 'O')
          .value,
      70,
    );
    expect(await store.sharedSummary(_instrumentId), isNull);
    expect((await store.load(_instrumentId))!.result!.domains[2].value, 70);
  });
}
