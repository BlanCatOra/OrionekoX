import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';

String doc(Map<String, Object?> values) =>
    '本机备注\n~~~ox-waifu\r\n${jsonEncode({'version': 1, ...values})}\r\n~~~~\n';

void main() {
  test('限定一个可验证的宿主围栏与版本，拒绝重复键和残缺原文', () {
    final defaultRule = OxReplyRules.parse(OxReplyRules.template);
    expect(defaultRule.mode, 'inherit');
    expect(
      OxReplyRules.parse(doc({'mode': 'off'})).resolve(OxReplyMode.short).mode,
      'off',
    );
    expect(defaultRule.resolve(OxReplyMode.short).mode, 'short');
    for (final raw in [
      '# 旧文档',
      doc({}) + doc({}),
      doc({}).replaceAll('~~~~\n', '~~\n'),
      doc({'mode': 'fake'}),
      doc({'version': 1.0}),
      doc({'mode': null}),
      doc({'p': []}),

      doc({'min_delay_ms': 50, 'max_delay_ms': 40}),
      doc({'max_segments': 0}),
      doc({'typing_ms_per_char': 201}),
      doc({'version': 2}),
      doc({'max_segments': 129}),
      doc({}).replaceFirst('"version":1', r'"version":1,"versi\u006fn":1'),
      '${'汉' * 11000}${doc({})}',
      '${String.fromCharCode(0xd800)}${doc({})}',
    ]) {
      expect(() => OxReplyRules.parse(raw), throwsFormatException);
    }
  });
  test('句末、Unicode、结构及空白都按原位置保留', () {
    final rules = OxReplyRules.parse(
      doc({'mode': 'short', 'typing_ms_per_char': 20, 'min_delay_ms': 0}),
    );
    final blocks = [
      '````dart\r\nprint("！？");\r\n```\r\n````\r\n',
      '~~~\n代码。\n~~~\n',
      '标题甲 | 标题乙\n:--|--:\n带。标点 | 还有！\n',
      '单列\n|---|\n无管。正文！\n',
      '    a.b!\n    c.d?\n',
      '> 引言。\n> 感叹！\n',
      '- 清单。\n- 下一项！\n',
      '<plantodo>\n## 汇总记录\n1. 读取数据。\n   - 统计条目。\n</plantodo>\n',
      r'$$a. b！$$',
      r'\[甲。乙！\]',
      r'\(甲。乙！\)',
      r'$a!+b$',
      '``a.`b!``',
      '[原始[标。签！]](https://example.test/a_(b) "题。")',
      'https://example.test/q?a.b!',
      'one.a@example.test',
      '👩🏽‍🔬',
      'e\u0301',
    ];
    for (final block in blocks) {
      final text =
          '起点。\r\n\r\n${block.startsWith('http') ? '链接 ' : ''}$block\n\n结尾？下一句！';
      final segments = rules.schedule(text, 800);
      expect(segments.map((s) => s.text).join(), text, reason: block);
      final protected = block.startsWith('http')
          ? block.replaceFirst(RegExp(r'!$'), '')
          : block;
      expect(
        segments.any((s) => s.text.contains(protected)),
        true,
        reason: block,
      );
      expect(segments.first.availableAt, 800);
    }
  });
  test('正文切句保留成对行内格式并继续切分其余正文', () {
    const marks = ['**雨停了。灯也亮了。**', '*风轻了。云散了。*', '~~旧票。已更换。~~'];
    for (final mode in ['short', 'longform']) {
      final rules = OxReplyRules.parse(doc({'mode': mode}));
      final body = '开场。${marks.join(' 接下来。')} 终点。再见。';
      final parts = rules.schedule(body, 0).map((s) => s.text);
      expect(parts.join(), body);
      for (final mark in marks) {
        expect(parts.any((part) => part.contains(mark)), isTrue, reason: mark);
      }
      expect(parts.last, '再见。');
      final unmatched = rules.schedule('先走。*一颗星。路灯亮。', 0);
      expect(unmatched.last.text, '路灯亮。');
    }
  });

  test('段数上限合并、第一段立即显示、间隔按当前段 Unicode 字数计算', () {
    final rules = OxReplyRules.parse(
      doc({
        'mode': 'longform',
        'max_segments': 2,
        'typing_ms_per_char': 10,
        'min_delay_ms': 0,
      }),
    );
    final parts = rules.schedule('甲。😀！尾。', 20);
    expect(parts.map((s) => s.text), ['甲。', '😀！尾。']);
    expect(parts.last.availableAt, 60);
    expect(
      OxReplyRules.legacy.resolve(OxReplyMode.off).schedule('甲。乙。', 0),
      isEmpty,
    );
    expect(
      OxReplyRules.legacy
          .resolve(OxReplyMode.longform)
          .schedule('401 Unauthorized。第二句。', 0),
      isEmpty,
    );
    expect(rules.schedule('401 Unauthorized。第二句。', 0), hasLength(2));
    final old = OxReplyRules.legacy.resolve(OxReplyMode.longform);
    final result = old.schedule('甲。乙。', 0, random: Random(4));
    expect(result.last.availableAt, greaterThanOrEqualTo(0));
    expect(OxReplyRules.readSnapshot(old.toJson())!.limit, 0);
  });
}
