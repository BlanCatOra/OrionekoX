import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/chat_features/ox_protected_reply.dart';
import 'package:ox_chat/ox_chat.dart';

const _question =
    '<question><title>先处理哪一类？</title>'
    '<option>笔记 &amp; 摘要</option><option>图片 &#39;示例&#39;</option></question>';
const _ask =
    '<planask>\r\n<title>整理确认</title>\r\n'
    '<description>请先确认位置。</description>\r\n$_question\r\n</planask>';

void main() {
  test('按原版格式组装选项和多行自填答复', () {
    final questions = OxPlanQuestionnaire.parse(_ask)!;
    expect(questions.source, _ask);
    expect(questions.title, '整理确认');
    expect(questions.description, '请先确认位置。');
    expect(questions.questions.single.id, 'q1');
    expect(questions.questions.single.options, [
      (id: 'option_1', label: '笔记 & 摘要'),
      (id: 'option_2', label: "图片 '示例'"),
    ]);
    expect(
      questions.answerMessage({'q1': '  笔记 & 摘要  '}),
      '计划确认答复：\n主题：整理确认\n- 先处理哪一类？：笔记 & 摘要',
    );
    expect(
      questions.answerMessage({'q1': '  按月份\n再按用途  '}),
      '计划确认答复：\n主题：整理确认\n- 先处理哪一类？：按月份\n再按用途',
    );
    for (final answers in <Map<String, String>>[
      {},
      {'q1': '  '},
      {'unknown': '手工整理'},
      {'q1': '手工整理', 'unknown': '另一个答复'},
    ]) {
      expect(questions.answerMessage(answers), isNull);
    }
    final three = OxPlanQuestionnaire.parse(
      '<planask>${_question * 3}</planask>',
    )!;
    expect(three.questions.map((q) => q.id), ['q1', 'q2', 'q3']);
  });

  test('拒绝残缺、未知字段、重复标识和超出题数的问答', () {
    for (final raw in [
      '<planask/>',
      _ask.replaceFirst('</planask>', ''),
      '<planask>${_question * 4}</planask>',
      _ask.replaceFirst('<question>', '<question type="multiple">'),
      _ask.replaceFirst('<option>', '<option id="option_2">'),
      _ask.replaceFirst('<title>', '<calendar>'),
      _ask.replaceFirst('笔记 &amp; 摘要', '<script>内容</script>'),
      _ask.replaceFirst('笔记 &amp; 摘要', '词 &unknown; 词'),
      _ask.replaceFirst('<option>笔记 &amp; 摘要</option>', ''),
      _ask.replaceFirst('<option>笔记 &amp; 摘要</option>', '<option> </option>'),
      '<planask>${_question.replaceFirst('<question>', '<question id="q2">')}$_question</planask>',
      '<planask><!-- header -->$_question</planask>',
      '<planask>$_ask</planask>',
      '$_ask 随附内容',
    ]) {
      expect(OxPlanQuestionnaire.parse(raw), isNull, reason: raw);
    }
  });

  test('切句保留闭合和残缺的问答原文，只识别独立块', () {
    final text = '开头。\r\n$_ask\r\n结尾！下一句。';
    final parts = splitProtectedReply(text, short: true, preserve: true).parts;
    expect(parts.join(), text);
    expect(parts, contains('$_ask\r\n'));
    expect(parts, contains('结尾！'));
    expect(OxEditorialMarkdown.hasSinglePlanQuestionnaire(text, _ask), isTrue);

    for (final example in [
      '目录示例：$_ask',
      '    $_ask',
      '```xml\n$_ask\n```',
      '`$_ask`',
      '<plantodo>\n$_ask\n</plantodo>',
      '$_ask\n$_ask',
    ]) {
      expect(
        OxEditorialMarkdown.hasSinglePlanQuestionnaire(example, _ask),
        isFalse,
      );
    }
    final incomplete = _ask.replaceFirst('</planask>', '');
    final damaged = splitProtectedReply(
      '开始。\r\n$incomplete',
      short: true,
      preserve: false,
    );
    expect(damaged.parts.last, incomplete);
  });
}
