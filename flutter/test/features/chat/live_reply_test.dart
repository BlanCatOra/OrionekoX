import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';

OxReplyRules rules([Map<String, Object> patch = const {}]) =>
    OxReplyRules.parse(
      OxReplyRules.updateDocument(OxReplyRules.template, {
        'mode': 'auto',
        'min_delay_ms': 1000,
        'max_delay_ms': 1000,
        ...patch,
      }),
    );

void main() {
  test('只调整本条自然间隔，不改固定速度、原文与设置范围',(){
    final base=rules({'min_delay_ms':100,'max_delay_ms':1200});
    const text='那本书真的很有意思。读完后来你怎么想？';
    int gap(OxReplyRules rule) {
      final plan=rule.schedule(text,0,random:Random(42));
      expect(plan.map((p)=>p.text).join(),text);
      expect(plan.first.availableAt,0);
      expect(plan.last.availableAt,inInclusiveRange(100,1200));
      return plan.last.availableAt;
    }
    expect(gap(base.withPace('brisk')),lessThan(gap(base)));
    expect(gap(base.withPace('gentle')),greaterThan(gap(base)));
    final typing=rules({'timing':'typing'});
    expect(typing.withPace('brisk'),same(typing));
    expect(base.withPace('unknown'),same(base));
  });

  test('流式只展示完整句，生成耗时计入停顿，结束时不重新计时', () {
    final r = rules();
    const head = '这一整句超过十五个字也不会在词语中间断开。';
    final a = r.streaming('${head}再', '${head}再', 100, []);
    expect(a.single.text, head);
    final b = r.streaming('${head}再见！', '见！', 200, a);
    expect(b.map((p) => p.availableAt), [100, 1100]);
    final c = r.schedule('${head}再见！！明天见', 3300, previous: b);
    expect(c.map((p) => p.availableAt), [100, 1100, 3300]);
    expect(c.map((p) => p.text).join(), '${head}再见！！明天见');
  });

  test('半段结构保持完整，按行等待换行，上限预留最后一段', () {
    final r = rules({'max_segments': 2});
    for (final text in [
      '{"x":"呀！',
      '```\nprint("好。',
      '[链接？',
      '**强调！',
      '1. 项目。',
    ]) {
      expect(r.streaming(text, text, 100, []), isEmpty, reason: text);
    }
    final head = r.streaming('好。行。真的。', '好。行。真的。', 100, []);
    expect(head.single.text, '好。');
    final all = r.schedule('好。行。真的。', 100, previous: head);
    expect(all.last.text, '行。真的。');
    final lines = rules({'mode': 'longform'});
    expect(lines.streaming('甲。乙。', '甲。乙。', 0, []), isEmpty);
    expect(lines.streaming('甲。乙。\n丙', '\n丙', 30, []).single.text, '甲。乙。\n');
  });

  test('自然停顿遵守上下限，简短应答与郑重表达有不同节奏', () {
    final r = rules({'min_delay_ms': 300, 'max_delay_ms': 2000});
    int gap(String end, int seed) =>
        r.schedule('嗯。$end', 0, random: Random(seed)).last.availableAt;
    for (var seed = 0; seed < 100; seed++) {
      final brief = gap('好。', seed);
      final careful = gap('抱歉。', seed);
      expect(brief, inInclusiveRange(300, 2000));
      expect(careful, inInclusiveRange(brief, 2000));
    }
    expect(gap('好。', 4), lessThan(gap('抱歉。', 4)));
    expect(OxReplyRules.readSnapshot(r.toJson())!.live, isTrue);
    expect(
      rules({'delivery': 'complete'}).streaming('嗯。', '嗯。', 1, []),
      isEmpty,
    );
  });
}
