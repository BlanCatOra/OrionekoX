import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ox_chat/ox_chat.dart';

const _ink = Color(0xFF222222);
const _paper = Color(0xFFF7F4EC);
const _theme = OxEditorialMarkdownTheme(
  bodyStyle: TextStyle(fontSize: 16, color: _ink),
  monoStyle: TextStyle(fontSize: 14, color: _ink),
  codeBg: _paper,
  codeFg: _ink,
  borderColor: _ink,
  mutedColor: _ink,
  accentColor: _ink,
  copyBadgeBg: _paper,
  copyBadgeFg: _ink,
  successColor: _ink,
  syntaxPalette: OxSyntaxPalette.paperInk,
);

List<String> _rendered(Key key) => [
  for (final node
      in find
          .descendant(of: find.byKey(key), matching: find.byType(RichText))
          .evaluate())
    (node.widget as RichText).text.toPlainText(),
];

void main() {
  testWidgets('追加正文与首次渲染一致，重写正文后重新排版', (tester) async {
    const opening = '# 工作区记录\r\n\r\n第一段 **原文**。\r\n\r\n';
    const firstFence = '```markdown\r\n# 文件说明\r\n\r\n保留原文';
    const pendingPlan = '<plantodo>\r\n## 核对目录\r\n\r\n1. 列出文档\r\n';
    const questions =
        '<planask>\r\n<question><title>先看哪个？</title>'
        '<option>笔记</option><option>图片</option></question>';
    final throughPlan =
        '$opening$firstFence\r\n```\r\n\r\n'
        '$pendingPlan</plantodo>\r\n\r\n$questions';
    final document =
        '$throughPlan\r\n</planask>\r\n\r\n'
        '```markdown\r\n# 第二个文件\r\n```\r\n\r\n'
        '| 项目 | 数量 |\r\n| --- | --- |\r\n| 笔记';
    const incremental = ValueKey('incremental-document');
    final opened = <int>[];

    Widget preview(Key key, String source, bool streaming, bool plan) =>
        OxEditorialMarkdown(
          key: key,
          theme: _theme,
          text: source,
          streaming: streaming,
          onOpenMarkdown: opened.add,
          wrapPlanBlock: plan
              ? (body, _) => Column(children: [const Text('计划卡片'), body])
              : null,
          buildPlanQuestionnaire: (ask) => Text(ask.questions.single.title),
        );

    final frames = [
      (opening, true, true),
      ('$opening$firstFence', true, true),
      ('$opening$firstFence\r\n```\r\n\r\n$pendingPlan', true, true),
      (throughPlan, true, true),
      (document, true, true),
      (document, false, true),
      (document, false, false),
      (document.replaceFirst('工作区记录', '已修订'), false, true),
    ];

    for (final (index, frame) in frames.indexed) {
      final (source, streaming, plan) = frame;
      final fresh = ValueKey(('fresh-document', index));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    child: preview(incremental, source, streaming, plan),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    child: preview(fresh, source, streaming, plan),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 16));
      expect(_rendered(incremental), _rendered(fresh), reason: '第 $index 个分片');
      if (index == 5) {
        final buttons = find.descendant(
          of: find.byKey(incremental),
          matching: find.widgetWithText(TextButton, '预览 Markdown'),
        );
        expect(buttons, findsNWidgets(2));
        await tester.ensureVisible(buttons.last);
        await tester.tap(buttons.last);
        expect(opened, [1]);
      }
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('长代码围栏追加时重新核对尚可增长的末行', (tester) async {
    final code = List.generate(16, (i) => 'final value$i = $i;').join('\r\n');
    final beginning = '代码示例\r\n\r\n~~~dart\r\n$code';
    final frames = [
      beginning,
      '$beginning\r\n~~',
      '$beginning\r\n~~~',
      '$beginning\r\n~~~more',
      '$beginning\r\n~~~more\r\n~~~\r',
      '$beginning\r\n~~~more\r\n~~~\r\n\r\n后续正文',
    ];
    const incremental = ValueKey('incremental-fence');
    final opened = <(String, String)>[];
    Widget preview(Key key, String text, bool streaming) =>
        SingleChildScrollView(
          child: OxEditorialMarkdown(
            key: key,
            theme: _theme,
            text: text,
            streaming: streaming,
            onOpenCode: (language, source) => opened.add((language, source)),
          ),
        );

    for (final (index, text) in frames.indexed) {
      final fresh = ValueKey(('fresh-fence', index));
      final streaming = index != frames.length - 1;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                Expanded(child: preview(incremental, text, streaming)),
                Expanded(child: preview(fresh, text, streaming)),
              ],
            ),
          ),
        ),
      );
      expect(_rendered(incremental), _rendered(fresh), reason: '第 $index 个分片');
    }

    final full = find.descendant(
      of: find.byKey(incremental),
      matching: find.widgetWithText(TextButton, '查看完整代码'),
    );
    await tester.ensureVisible(full);
    await tester.tap(full);
    expect(opened, [('Dart', '$code\r\n~~~more')]);
    expect(tester.takeException(), isNull);
  });
}
