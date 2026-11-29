import 'package:flutter/rendering.dart' show SelectedContent;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ox_chat/ox_chat.dart';
import 'package:ox_motion/ox_motion.dart';
import 'package:val_latex_flutter/val_latex_flutter.dart' show Math;

const _theme = OxEditorialMarkdownTheme(
  bodyStyle: TextStyle(fontSize: 15, color: Color(0xFF1E1914)),
  monoStyle: TextStyle(fontSize: 12.5, fontFamily: 'monospace'),
  codeBg: Color(0xFFF6F1E8),
  codeFg: Color(0xFF1E1914),
  borderColor: Color(0xFFD7CDBA),
  mutedColor: Color(0xFF4F463D),
  accentColor: Color(0xFF9E3B24),
  copyBadgeBg: Color(0xFF1E1914),
  copyBadgeFg: Color(0xFFFFFFFF),
  successColor: Color(0xFF245B32),
  syntaxPalette: OxSyntaxPalette.paperInk,
);

Widget _document(
  String source, {
  bool streaming = false,
  ValueChanged<SelectedContent?>? onSelectionChanged,
  ValueChanged<String>? onTapLink,
  double width = 480,
}) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          child: SelectionArea(
            onSelectionChanged: onSelectionChanged,
            child: OxEditorialMarkdown(
              text: source,
              theme: _theme,
              streaming: streaming,
              canOpenLink: (target) => target.startsWith('https://'),
              onTapLink: onTapLink,
            ),
          ),
        ),
      ),
    ),
  ),
);

List<Math> _equations(WidgetTester tester) =>
    tester.widgetList<Math>(find.byType(Math)).toList();

void main() {
  testWidgets('用原生排版显示行内、单行和多行公式', (tester) async {
    await tester.pumpWidget(
      _document(r'''
面积 **$x^2$** 等于 \(\frac{a}{b}\)。

$$
\sum_{n=1}^{3} n
$$

\[\sqrt{y}\]
'''),
    );
    final equations = _equations(tester);
    expect(equations.map((math) => math.tex), [
      'x^2',
      r'\frac{a}{b}',
      r'\sum_{n=1}^{3} n',
      r'\sqrt{y}',
    ]);
    expect(equations.map((math) => math.displayMode), [
      false,
      false,
      true,
      true,
    ]);
    expect(equations.first.textStyle?.fontWeight, FontWeight.w700);
    expect(tester.takeException(), isNull);
  });

  testWidgets('流式闭合行内公式和包含空行的多行公式', (tester) async {
    const first = r'正文 $x^';
    await tester.pumpWidget(_document(first, streaming: true));
    expect(find.textContaining(first), findsOneWidget);
    expect(find.byType(Math), findsNothing);

    const second =
        '${first}2\$\n\n\$\$\n'
        r'\frac{1}{2}'
        '\n\n';
    await tester.pumpWidget(_document(second, streaming: true));
    expect(_equations(tester).map((math) => math.tex), ['x^2']);
    expect(find.textContaining(r'\frac{1}{2}'), findsOneWidget);

    const finalSource = '$second + 3\n\$\$';
    await tester.pumpWidget(_document(finalSource, streaming: true));
    expect(_equations(tester).map((math) => math.tex), [
      'x^2',
      r'\frac{1}{2}'
          '\n\n + 3',
    ]);
    expect(find.byType(OxStreamingCaret), findsOneWidget);

    await tester.pumpWidget(_document(finalSource));
    expect(find.byType(Math), findsNWidgets(2));
    expect(find.byType(OxStreamingCaret), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('保留金额、转义美元符号和代码中的定界符', (tester) async {
    await tester.pumpWidget(
      _document(r'''
总价 $5.00 和 $12，单价 \$2。
金额 $5 到 `echo '$literal$'`，公式 $a*b*c$。
预算$10，公式$x+1$。
[链接](https://example.invalid/$value$)

```text
$$
$a$ \(b\)
$$
```

    $indented$
'''),
    );
    expect(_equations(tester).map((math) => math.tex), ['a*b*c', 'x+1']);
    expect(find.text(r'总价 $5.00 和 $12，单价 $2。'), findsOneWidget);
    expect(find.text(r"echo '$literal$'"), findsOneWidget);
    expect(find.text(r'    $indented$'), findsOneWidget);
  });

  testWidgets('排版失败时保留可读的公式源码', (tester) async {
    const inline = r'\(\invalidcommand\)';
    const block = r'\[\frac{2\]';
    await tester.pumpWidget(_document('正文 $inline。\n\n$block'));
    expect(find.text(inline), findsOneWidget);
    expect(find.text(block), findsOneWidget);
    final semantics = tester.ensureSemantics();
    expect(find.bySemanticsLabel(RegExp('LaTeX 源码')), findsNWidgets(2));
    semantics.dispose();
  });

  testWidgets('选中正文时公式提供带原定界符的 LaTeX', (tester) async {
    String? selected;
    await tester.pumpWidget(
      _document(
        r'前文 \(x+1\) 后文。'
        '\n\n'
        r'\[y^2\]',
        onSelectionChanged: (value) => selected = value?.plainText,
      ),
    );
    tester
        .state<SelectionAreaState>(find.byType(SelectionArea))
        .selectableRegion
        .selectAll();
    await tester.pump();
    expect(selected, contains('前文'));
    expect(selected, contains(r'\(x+1\)'));
    expect(selected, contains('后文。'));
    expect(selected, contains(r'\[y^2\]'));
  });

  testWidgets('窄屏公式可放进标题表格和提示框', (tester) async {
    await tester.pumpWidget(
      _document(r'''
| $x$ | 值 |
| --- | --- |
| A | \(\frac{1}{2}\) |

> [!NOTE]
> $x^2$ 是示例。

\[\left(\frac{1}{2}\right)^{10} = \frac{1}{1024}\]
''', width: 165),
    );
    expect(find.byType(Math), findsNWidgets(4));
    expect(tester.takeException(), isNull);
  });

  testWidgets('HTML 围栏闭合后才显示静态内容，保留完整源码', (tester) async {
    const source = '''
<!doctype html><html><head><title>页面标题</title></head><body>
<h2>清单</h2><p>一份 <strong>摘要</strong> &amp; 备注</p>
<ol><li>第一项</li></ol>
<a href="https://example.invalid/">文档链接</a>
<script src="https://example.invalid/script.js">脚本正文</script>
<style>body{font-weight:100}</style>
<iframe src="https://example.invalid/frame"></iframe>
<img src="https://example.invalid/image.png" alt="图像说明">
<form action="https://example.invalid/submit"><button>提交</button></form>
</body></html>''';
    final links = <String>[];
    const opening = '```html\n';
    await tester.pumpWidget(_document('$opening$source', streaming: true));
    expect(find.text('HTML 预览'), findsNothing);
    expect(find.text('查看 HTML 源码'), findsNothing);
    expect(find.textContaining(source), findsOneWidget);

    String? selected;
    await tester.pumpWidget(
      _document(
        '$opening$source\n```',
        streaming: true,
        onTapLink: links.add,
        onSelectionChanged: (content) => selected = content?.plainText,
      ),
    );
    expect(find.text('HTML 预览'), findsOneWidget);
    expect(find.text('清单'), findsOneWidget);
    expect(find.text('一份 摘要 & 备注'), findsOneWidget);
    expect(find.text('1. 第一项'), findsOneWidget);
    expect(find.text('脚本正文'), findsNothing);
    expect(find.text('页面标题'), findsNothing);
    expect(find.text('提交'), findsNothing);
    expect(find.byType(Image), findsNothing);
    await tester.tap(find.text('文档链接 图像说明'));
    expect(links, isEmpty);

    tester
        .state<SelectionAreaState>(find.byType(SelectionArea))
        .selectableRegion
        .selectAll();
    await tester.pump();
    expect(selected, contains('一份 摘要 & 备注'));
    expect(selected, isNot(contains('<strong>')));

    String? copied;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester
        .widget<OxCopyFeedbackButton>(find.byType(OxCopyFeedbackButton))
        .onCopy();
    expect(copied, source);
    await tester.tap(find.text('查看 HTML 源码'));
    await tester.pump();
    expect(find.text('预览 HTML'), findsOneWidget);
    expect(find.textContaining(source), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('HTML 预览限制首屏内容和来源长度', (tester) async {
    final rows = List.generate(12, (i) => '<p>第 $i 项</p>').join('\n');
    await tester.pumpWidget(_document('```html\n$rows\n```'));
    expect(find.text('第 0 项'), findsOneWidget);
    expect(find.text('第 11 项'), findsNothing);
    expect(find.text('预览节选'), findsOneWidget);
    expect(find.text('查看 HTML 源码'), findsOneWidget);

    final large = '<p>${List.filled(17 * 1024, 'x').join()}</p>';
    await tester.pumpWidget(_document('```html\n$large\n```'));
    expect(find.text('HTML 预览'), findsNothing);
    expect(find.text('查看 HTML 源码'), findsNothing);
  });
}
