import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ox_chat/ox_chat.dart';
import 'package:ox_motion/ox_motion.dart';

OxEditorialMarkdownTheme _testTheme() {
  return const OxEditorialMarkdownTheme(
    bodyStyle: TextStyle(fontSize: 15, height: 1.6, color: Color(0xFF1E1914)),
    monoStyle: TextStyle(
      fontFamily: 'monospace',
      fontSize: 12.5,
      height: 1.5,
      color: Color(0xFF1E1914),
    ),
    codeBg: Color(0xFFE8E0D1),
    codeFg: Color(0xFF1E1914),
    borderColor: Color(0xFFD7CDBA),
    mutedColor: Color(0xFF4F463D),
    accentColor: Color(0xFF9E3B24),
    copyBadgeBg: Color(0xFF1E1914),
    copyBadgeFg: Color(0xFFFFFFFF),
    successColor: Color(0xFF245B32),
    syntaxPalette: OxSyntaxPalette.paperInk,
  );
}

void main() {
  group('OxSyntaxHighlighter', () {
    test('识别 Dart 关键字、类型、注解、字符串、注释与数字', () {
      const source = '''
@immutable
class SampleCard {
  // 注释
  final int count = 42;
  final String label = 'hello';
}''';
      final tokens = OxSyntaxHighlighter.tokenize(source, language: 'dart');
      expect(
        tokens.any((t) =>
            t.kind == OxSyntaxTokenKind.annotation && t.text == '@immutable'),
        isTrue,
      );
      expect(
        tokens.any((t) =>
            t.kind == OxSyntaxTokenKind.keyword && t.text == 'class'),
        isTrue,
      );
      expect(
        tokens.any((t) =>
            t.kind == OxSyntaxTokenKind.typeName && t.text == 'SampleCard'),
        isTrue,
      );
      expect(
        tokens.any((t) =>
            t.kind == OxSyntaxTokenKind.comment && t.text.contains('注释')),
        isTrue,
      );
      expect(
        tokens.any((t) =>
            t.kind == OxSyntaxTokenKind.number && t.text == '42'),
        isTrue,
      );
      expect(
        tokens.any((t) =>
            t.kind == OxSyntaxTokenKind.string && t.text == "'hello'"),
        isTrue,
      );
    });

    test('识别 JSON 键名、数值、字符串与布尔字面量', () {
      const json = '{"model": "gpt-4.1", "tokens": 1280, "ok": true}';
      final tokens = OxSyntaxHighlighter.tokenize(json, language: 'json');
      expect(
        tokens.any((t) =>
            t.kind == OxSyntaxTokenKind.property && t.text == '"model"'),
        isTrue,
      );
      expect(
        tokens.any((t) =>
            t.kind == OxSyntaxTokenKind.string && t.text == '"gpt-4.1"'),
        isTrue,
      );
      expect(
        tokens.any((t) =>
            t.kind == OxSyntaxTokenKind.number && t.text == '1280'),
        isTrue,
      );
      expect(
        tokens.any((t) =>
            t.kind == OxSyntaxTokenKind.keyword && t.text == 'true'),
        isTrue,
      );
    });

    test('识别 Shell 变量、注释与 SQL 大小写无关关键字', () {
      final shTokens = OxSyntaxHighlighter.tokenize(
        '# run\nexport HOME="\$PWD"',
        language: 'sh',
      );
      expect(
        shTokens.any((t) => t.kind == OxSyntaxTokenKind.comment),
        isTrue,
      );
      expect(
        shTokens.any((t) =>
            t.kind == OxSyntaxTokenKind.keyword && t.text == 'export'),
        isTrue,
      );

      final sqlTokens = OxSyntaxHighlighter.tokenize(
        'select id from memories where score > 0.8',
        language: 'sqlite',
      );
      expect(
        sqlTokens.where((t) => t.kind == OxSyntaxTokenKind.keyword).length,
        greaterThanOrEqualTo(3),
      );
    });

    test('resolve 按主题与亮度返回匹配配色板', () {
      expect(
        OxSyntaxHighlighter.displayLanguage('ts'),
        equals('TypeScript'),
      );
      expect(
        OxSyntaxPalette.resolve(
          brightness: Brightness.dark,
          themeId: 'terminal_mono',
        ),
        equals(OxSyntaxPalette.terminalMono),
      );
      expect(
        OxSyntaxPalette.resolve(
          brightness: Brightness.light,
          themeId: 'orrery_astral',
        ),
        equals(OxSyntaxPalette.orreryAstral),
      );
    });
  });

  group('OxEditorialMarkdown & 组件', () {
    testWidgets('计划块保留正文与代码围栏，错误标签回到 Markdown', (tester) async {
      Widget plan(Widget body, String markdown) =>
          KeyedSubtree(key: const ValueKey('rendered-plan'), child: body);
      int? openedFence;
      Future<void> render(String text) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: OxEditorialMarkdown(
                text: text,
                theme: _testTheme(),
                wrapPlanBlock: plan,
                onOpenMarkdown: (ordinal) => openedFence = ordinal,
              ),
            ),
          ),
        ),
      );
      const source = '''开头正文
~~~text
<plantodo>示例原文</plantodo>
~~~
<plantodo>
## 整理记录
1. 检查表头中的 `</plantodo>` 示例
```md
# 参照表头
</plantodo>
```
</plantodo>
收尾正文
```markdown
# 附录
```''';
      await render(source);
      final card = find.byKey(const ValueKey('rendered-plan'));
      expect(card, findsOneWidget);
      for (final text in ['开头正文', '整理记录', '收尾正文']) {
        expect(find.text(text, findRichText: true), findsOneWidget);
      }
      expect(
        find.text('<plantodo>示例原文</plantodo>', findRichText: true),
        findsOneWidget,
      );

      final markdownButtons = find.text('预览 Markdown');
      expect(markdownButtons, findsNWidgets(2));
      await tester.ensureVisible(markdownButtons.first);
      await tester.tap(markdownButtons.first);
      expect(openedFence, 1);
      expect(
        OxEditorialMarkdown.markdownFenceAt(source, 1)?.text,
        '# 参照表头\n</plantodo>',
      );
      await tester.ensureVisible(markdownButtons.last);
      await tester.tap(markdownButtons.last);
      expect(openedFence, 2);
      expect(OxEditorialMarkdown.markdownFenceAt(source, 2)?.text, '# 附录');

      for (final invalid in [
        '<plantodo>\n尚未闭合',
        '<plantodo> \n </plantodo>',
        '<plantodo><step>子标签</step></plantodo>',
        '<plantodo>\n<plantodo>内层标签</plantodo>\n</plantodo>',
        '`<plantodo>代码示例</plantodo>`',
        '> <plantodo>引用示例</plantodo>',
        '    <plantodo>缩进示例</plantodo>',
      ]) {
        await render(invalid);
        expect(card, findsNothing, reason: invalid);
        expect(
          find.textContaining('<plantodo>', findRichText: true),
          findsWidgets,
        );
        expect(tester.takeException(), isNull);
      }
      await render('<plantodo> </plantodo>\r\n<PLANTODO>核对记录</PLANTODO>');
      expect(card, findsOneWidget);
      expect(find.text('核对记录', findRichText: true), findsOneWidget);
    });

    testWidgets('管道表逐段写入时保留旧行、末行正文和单元格内的竖线', (tester) async {
      Future<void> render(String text) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxEditorialMarkdown(text: text, theme: _testTheme(), streaming: true),
          ),
        ),
      );
      Finder cell(String text) => find.descendant(
        of: find.byType(Table),
        matching: find.text(text, findRichText: true),
      );
      await render('|');
      expect(find.textContaining('|', findRichText: true), findsWidgets);
      expect(tester.takeException(), isNull);

      const prefix = '| Name | Qty |\n| --- | --- |\n| Pine | One |\n';
      for (final tail in [
        '|', '| Elm', '| Elm |', r'| Elm | A\|', r'| Elm | A\|B |',
      ]) {
        await render(prefix + tail);
        expect(cell('Name'), findsWidgets);
        expect(cell('Pine'), findsWidgets);
        expect(cell('One'), findsWidgets);
        if (tail.contains('Elm')) expect(cell('Elm'), findsWidgets);
        if (tail.endsWith(r'\|')) expect(cell('A|'), findsWidgets);
        if (tail.contains('B')) expect(cell('A|B'), findsWidgets);
        expect(tester.takeException(), isNull);
      }
      await render(r'| H\|1 | H2 |' '\n| --- | --- |\n' r'| `a\|b` | **c\|d** |');
      for (final text in ['H|1', 'H2', 'a|b', 'c|d']) {
        expect(cell(text), findsWidgets);
      }
      await render(r'| Left\|side | West |');
      expect(find.text('Left|side', findRichText: true), findsWidgets);
      expect(find.text('West', findRichText: true), findsWidgets);
      await render('城市｜南港\n风向｜西南');
      for (final text in ['城市', '南港', '风向', '西南']) {
        expect(find.text(text, findRichText: true), findsWidgets);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('完整渲染标题、引用、列表、多列表格与带行号代码块', (tester) async {
      const sample = '''
## 架构审校结论

> 所有本地数据默认留存本机，不静默上传。

- [x] 完成 `ox_motion` 物理原语
- [ ] 验证 **端到端** 与 *斜体* 及 ~~旧方案~~
1. 检查 [规范文档](https://example.com)

---

| 模块 | 状态 | 覆盖 |
| --- | --- | --- |
| ox_chat | 完成 | 100% |
| ox_glass | 完成 | 100% |

```dart
final greeting = 'OrionekoX';
final score = 98;
print(greeting);
```
''';

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: OxEditorialMarkdown(
                  text: sample,
                  theme: _testTheme(),
                  streaming: true,
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.textContaining('架构审校结论'), findsOneWidget);
      expect(find.textContaining('所有本地数据默认留存本机'), findsOneWidget);
      expect(find.text('Dart'), findsOneWidget);
      expect(find.text('3 行'), findsOneWidget);
      expect(find.text('复制'), findsOneWidget);
      expect(find.text('ox_chat'), findsOneWidget);
      expect(find.byType(OxStreamingCaret), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('支持未闭合流式代码围栏与双栏中文摘要表', (tester) async {
      const sample = '''
状态｜已就绪
模式｜本地优先

```python
def run():
    return 42''';

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: OxEditorialMarkdown(
                text: sample,
                theme: _testTheme(),
              ),
            ),
          ),
        ),
      );

      expect(find.text('状态'), findsOneWidget);
      expect(find.text('已就绪'), findsOneWidget);
      expect(find.text('Python'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxToolCallBadge 支持运行态与完成态渲染与点击', (tester) async {
      var tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: Column(
                children: <Widget>[
                  OxToolCallBadge(
                    name: 'workspace_reader',
                    state: OxToolCallState.running,
                    backgroundColor: const Color(0xFFFFFDF9),
                    borderColor: const Color(0xFFD7CDBA),
                    foregroundColor: const Color(0xFF1E1914),
                    accentColor: const Color(0xFF9E3B24),
                    successColor: const Color(0xFF245B32),
                    errorColor: const Color(0xFFB3261E),
                    mutedColor: const Color(0xFF4F463D),
                    labelStyle: const TextStyle(fontSize: 12),
                    monoStyle: const TextStyle(fontSize: 11),
                    onTap: () => tapped = true,
                  ),
                  const OxToolCallBadge(
                    name: 'sqlite_fts_query',
                    state: OxToolCallState.success,
                    durationMs: 142,
                    backgroundColor: Color(0xFFFFFDF9),
                    borderColor: Color(0xFFD7CDBA),
                    foregroundColor: Color(0xFF1E1914),
                    accentColor: Color(0xFF9E3B24),
                    successColor: Color(0xFF245B32),
                    errorColor: Color(0xFFB3261E),
                    mutedColor: Color(0xFF4F463D),
                    labelStyle: TextStyle(fontSize: 12),
                    monoStyle: TextStyle(fontSize: 11),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('workspace_reader'), findsOneWidget);
      expect(find.text('142ms'), findsOneWidget);
      await tester.tap(find.text('workspace_reader'));
      expect(tapped, isTrue);
    });

    test('两处分离的修订各自计数，相同的中间行保持原行号', () {
      final common = [for (var i = 0; i < 30; i++) '索引 $i\n'].join();
      final previous = '甲\n${common}乙\n';
      final current = '新甲\n${common}新乙  ';
      final diff = oxUnifiedTextDiff(previous, current)!;
      final parsed = OxCodeDiffView.parseUnifiedDiff(diff);
      expect(parsed.where((l) => l.kind == OxDiffLineKind.added).map((l) => l.text),
          ['新甲', '新乙  ']);
      expect(parsed.where((l) => l.kind == OxDiffLineKind.removed).map((l) => l.oldLine),
          [1, 32]);
      expect(diff, isNot(contains('索引 15')));
      expect(diff, endsWith(r'\ No newline at end of file' '\n'));
      expect(oxUnifiedTextDiff('a\n', 'a\n'), '');
      expect(oxUnifiedTextDiff('', 'a\n'), '@@ -0,0 +1,1 @@\n+a\n');
      expect(oxUnifiedTextDiff('a\n', ''), '@@ -1,1 +0,0 @@\n-a\n');
      expect(oxUnifiedTextDiff('a\r\n', 'a\n'), contains('-a\r\n+a\n'));
      expect(oxUnifiedTextDiff('a\n' * 3000, 'b\n' * 3000), isNull);
    });

    testWidgets('差异保留补丁头、正文符号与空白，复制提供完整原文', (tester) async {
      const patch = '--- a/a.txt\r\n+++ b/a.txt\r\n@@ -7,2 +7,2 @@\r\n'
          '--- 旧  \r\n+++ 新  \r\n 尾\r\n';
      final parsed = OxCodeDiffView.parseUnifiedDiff(patch);
      expect(parsed.take(3).every((l) => l.oldLine == null && l.newLine == null), isTrue);
      expect((parsed[3].kind, parsed[3].oldLine, parsed[3].text),
          (OxDiffLineKind.removed, 7, '-- 旧  '));
      expect((parsed[4].kind, parsed[4].newLine, parsed[4].text),
          (OxDiffLineKind.added, 7, '++ 新  '));
      expect((parsed.last.oldLine, parsed.last.newLine), (8, 8));
      String? copied;
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: OxCodeDiffView.fromUnified(patch))));
      await tester.widget<OxCopyFeedbackButton>(find.byType(OxCopyFeedbackButton)).onCopy();
      expect(copied, patch);
    });

    testWidgets('长补丁按页阅读，最后一页可返回原位置', (tester) async {
      final diff = [for (var i = 1; i <= 121; i++) '+段落 $i'].join('\n');
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(
        child: OxCodeDiffView.fromUnified(diff),
      ))));
      expect(find.text('段落 1'), findsOneWidget);
      expect(find.text('段落 61'), findsNothing);
      for (var page = 2; page <= 3; page++) {
        await tester.tap(find.byTooltip('下一页差异'));
        await tester.pumpAndSettle();
        expect(find.text('${(page - 1) * 60 + 1}', findRichText: true), findsOneWidget);
      }
      expect(find.text('段落 121'), findsOneWidget);
      await tester.tap(find.byTooltip('上一页差异'));
      await tester.pumpAndSettle();
      expect(find.text('段落 61'), findsOneWidget);
    });

    testWidgets('OxCodeDiffView 解析 Unified Diff 并展示增删统计与双列行号', (tester) async {
      const diff = '''
@@ -10,3 +10,3 @@
 final tier = OxGlassBlurTier.none;
-final opacity = 0.4;
+final opacity = 0.85;
''';
      final parsed = OxCodeDiffView.parseUnifiedDiff(diff);
      expect(parsed.length, equals(4));
      expect(parsed[1].oldLine, equals(10));
      expect(parsed[2].kind, equals(OxDiffLineKind.removed));
      expect(parsed[3].kind, equals(OxDiffLineKind.added));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: OxCodeDiffView.fromUnified(
                  diff,
                  fileLabel: 'ox_glass_surface.dart',
                  palette: OxCodeDiffPalette.resolve(
                    themeId: 'orrery_astral',
                    brightness: Brightness.light,
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('ox_glass_surface.dart'), findsOneWidget);
      expect(find.text('+1'), findsOneWidget);
      expect(find.text('-1'), findsOneWidget);
      expect(find.text('final opacity = 0.85;'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxThinkingAccordion 在减弱动态下展开与收起零异常', (tester) async {
      var expanded = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: StatefulBuilder(
                builder: (context, setState) {
                  return OxThinkingAccordion(
                    content: '步骤一：校验设计系统语义令牌；步骤二：核对 360dp 零溢出。',
                    expanded: expanded,
                    streaming: true,
                    durationLabel: '1.4s',
                    onToggle: () => setState(() => expanded = !expanded),
                    surfaceColor: const Color(0xFFF5F0E6),
                    borderColor: const Color(0xFFD7CDBA),
                    accentColor: const Color(0xFF9E3B24),
                    headerTextStyle: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF4F463D),
                    ),
                    bodyTextStyle: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF3F372F),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );

      expect(find.text('展开思考过程'), findsOneWidget);
      expect(find.text('1.4s'), findsOneWidget);
      expect(find.textContaining('校验设计系统语义令牌'), findsNothing);

      await tester.tap(find.text('展开思考过程'));
      await tester.pump();
      expect(find.text('收起思考过程'), findsOneWidget);
      expect(find.textContaining('校验设计系统语义令牌'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxCitationStrip 展示引用编号、置信度、过时标记并触发点击', (tester) async {
      OxCitationItem? selected;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: OxCitationStrip(
                heading: '引用事实源',
                items: const <OxCitationItem>[
                  OxCitationItem(
                    index: 1,
                    title: 'material_ui 导入规范',
                    confidence: 0.98,
                  ),
                  OxCitationItem(
                    index: 2,
                    title: '旧版模糊层级草稿',
                    confidence: 0.45,
                    stale: true,
                  ),
                ],
                backgroundColor: const Color(0xFFFFFDF9),
                borderColor: const Color(0xFFD7CDBA),
                indexBgColor: const Color(0x1C9E3B24),
                indexFgColor: const Color(0xFF7C2A17),
                textColor: const Color(0xFF1E1914),
                mutedColor: const Color(0xFF4F463D),
                warningColor: const Color(0xFF6B3800),
                labelStyle: const TextStyle(fontSize: 12),
                monoStyle: const TextStyle(fontSize: 11),
                onTapItem: (item) => selected = item,
              ),
            ),
          ),
        ),
      );

      expect(find.text('引用事实源'), findsOneWidget);
      expect(find.text('material_ui 导入规范'), findsOneWidget);
      expect(find.text('98%'), findsOneWidget);
      expect(find.text('45%'), findsOneWidget);
      await tester.tap(find.text('material_ui 导入规范'));
      await tester.pumpAndSettle();
      expect(selected?.index, equals(1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxMessageActionBar 集成复制反馈、快捷动作与时间戳', (tester) async {
      var quoted = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: OxMessageActionBar(
                textToCopy: '本地优先架构核对完成。',
                timestampLabel: '07:14',
                metaLabel: 'gpt-4.1',
                foregroundColor: const Color(0xFF4F463D),
                successColor: const Color(0xFF245B32),
                badgeBackgroundColor: const Color(0xFF1E1914),
                badgeTextColor: const Color(0xFFFFFFFF),
                labelStyle: const TextStyle(fontSize: 12),
                monoStyle: const TextStyle(fontSize: 11),
                actions: <OxMessageQuickAction>[
                  OxMessageQuickAction(
                    icon: Icons.format_quote_rounded,
                    label: '引用',
                    onTap: () => quoted = true,
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('复制回答'), findsOneWidget);
      expect(find.text('07:14 · gpt-4.1'), findsOneWidget);
      final quoteSize = tester.getSize(find.ancestor(
        of: find.text('引用'),
        matching: find.byType(OxSpringPress),
      ));
      expect(quoteSize.width, greaterThanOrEqualTo(44));
      expect(quoteSize.height, greaterThanOrEqualTo(44));
      await tester.tap(find.text('引用'));
      await tester.pumpAndSettle();
      expect(quoted, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxMessageActionBar flushStart 时首枚图标图形墨迹按 opticalStartInset 视觉对齐且保留 44dp 热区', (
      tester,
    ) async {
      const labelStyle = TextStyle(fontSize: 12);
      final glyphInset = OxMessageActionBar.iconGlyphInsetFor(labelStyle);
      for (final opticalInset in const [0.0, 3.5]) {
        var selected = false;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(24),
                child: OxMotionScope(
                  config: const OxMotionConfig(reduceMotion: true),
                  child: OxMessageActionBar(
                    flushStart: true,
                    opticalStartInset: opticalInset,
                    showCopyAction: false,
                    textToCopy: '',
                    timestampLabel: '',
                    foregroundColor: const Color(0xFF4F463D),
                    successColor: const Color(0xFF245B32),
                    badgeBackgroundColor: const Color(0xFF1E1914),
                    badgeTextColor: const Color(0xFFFFFFFF),
                    labelStyle: labelStyle,
                    monoStyle: const TextStyle(fontSize: 11),
                    actions: <OxMessageQuickAction>[
                      OxMessageQuickAction(
                        icon: Icons.select_all_rounded,
                        label: '选择文本',
                        iconOnly: true,
                        onTap: () => selected = true,
                      ),
                      OxMessageQuickAction(
                        icon: Icons.refresh_rounded,
                        label: '重新生成',
                        iconOnly: true,
                        onTap: () {},
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        final barLeft = tester.getTopLeft(find.byType(OxMessageActionBar)).dx;
        final firstIconLeft =
            tester.getTopLeft(find.byIcon(Icons.select_all_rounded)).dx;
        final inkLeft = firstIconLeft + glyphInset;
        expect(
          (inkLeft - (barLeft + opticalInset)).abs(),
          lessThanOrEqualTo(0.5),
          reason: 'opticalInset=$opticalInset inkLeft=$inkLeft barLeft=$barLeft',
        );

        final pressBox = tester.getSize(
          find.ancestor(
            of: find.byIcon(Icons.select_all_rounded),
            matching: find.byType(OxSpringPress),
          ),
        );
        expect(pressBox.width, greaterThanOrEqualTo(44));
        expect(pressBox.height, greaterThanOrEqualTo(44));

        await tester.tap(find.byIcon(Icons.select_all_rounded));
        await tester.pumpAndSettle();
        expect(selected, isTrue);
      }
    });

    testWidgets('OxPromptSuggestionBar 与 OxComposerCapsule 渲染与点击正常', (
      tester,
    ) async {
      String? picked;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: <Widget>[
                    OxPromptSuggestionBar(
                      suggestions: <OxPromptSuggestion>[
                        OxPromptSuggestion(
                          label: '命令协助',
                          icon: Icons.code_rounded,
                          onTap: () => picked = 'cmd',
                        ),
                        OxPromptSuggestion(
                          label: '添加附件',
                          icon: Icons.attach_file_rounded,
                          onTap: () => picked = 'file',
                        ),
                      ],
                      surfaceColor: const Color(0xFFFFFDF9),
                      borderColor: const Color(0xFFD7CDBA),
                      foregroundColor: const Color(0xFF1E1914),
                      labelStyle: const TextStyle(fontSize: 13),
                    ),
                    const SizedBox(height: 12),
                    const OxComposerCapsule(
                      leading: Icon(Icons.add_rounded, size: 18),
                      modeChip: Text('对话'),
                      input: Text('输入消息或本机指令…'),
                      trailing: Icon(Icons.arrow_upward_rounded, size: 18),
                      tintColor: Color(0xF2FCF9F2),
                      fallbackColor: Color(0xFFFFFDF9),
                      borderColor: Color(0xFFD8CEBC),
                      dividerColor: Color(0xFFD7CDBA),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('命令协助'), findsOneWidget);
      expect(find.text('添加附件'), findsOneWidget);
      expect(find.text('输入消息或本机指令…'), findsOneWidget);
      await tester.tap(find.text('命令协助'));
      await tester.pumpAndSettle();
      expect(picked, equals('cmd'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxEditorialMarkdown 支持 GFM 提示框、diff 围栏自动差异视图与可点击链接', (
      tester,
    ) async {
      String? tappedUrl;
      const sample = '''
> [!TIP]
> 查看 [设计规范](https://orionekox.local/spec) 了解令牌边界。

```diff
@@ -1,2 +1,2 @@
-final alpha = 0.2;
+final alpha = 0.8;
```''';

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: OxEditorialMarkdown(
                  text: sample,
                  theme: _testTheme(),
                  onTapLink: (url) => tappedUrl = url,
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('提示'), findsOneWidget);
      expect(find.byType(OxCodeDiffView), findsOneWidget);
      expect(find.text('+1'), findsOneWidget);
      expect(find.text('-1'), findsOneWidget);

      await tester.tap(find.text('设计规范'));
      await tester.pump();
      expect(tappedUrl, equals('https://orionekox.local/spec'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('围栏的标记与长度决定闭合位置，代码从同一张卡完整复制', (tester) async {
      const body = '第一行。\n```\n~~~\n````带文字\n末尾  ';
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
      for (final marker in ['````', '~~~~']) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: OxEditorialMarkdown(
                text: '第一段。\n${marker}text\n$body\n $marker$marker \n末班车出发。',
                theme: _testTheme(),
              ),
            ),
          ),
        );
        final copy = find.byType(OxCopyFeedbackButton);
        expect(copy, findsOneWidget);
        await tester.widget<OxCopyFeedbackButton>(copy).onCopy();
        expect(copied, body);
        expect(find.textContaining('末班车出发。'), findsOneWidget);
      }
    });

    testWidgets('内联链接的标签和目标保留成对括号与转义', (tester) async {
      String? target;
      const url = 'https://rail.example/guide_(east)/part_(2)/map';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxEditorialMarkdown(
              text:
                  '[站台[东口]]($url)。再看 [图](map_(3) "平面图") 和 '
                  r'[标记](track_\(x\))，以及 [大图](<image_(wide)> "大图")。',
              theme: _testTheme(),
              onTapLink: (v) => target = v,
            ),
          ),
        ),
      );
      await tester.tap(find.text('站台[东口]'));
      expect(target, url);
      await tester.tap(find.text('图'));
      expect(target, 'map_(3)');
      await tester.tap(find.text('标记'));
      expect(target, 'track_(x)');
      await tester.tap(find.text('大图'));
      expect(target, 'image_(wide)');
    });

    testWidgets('OxToolTimeline 展开明细与 OxStreamingStatusPill 停止回调均零异常', (
      tester,
    ) async {
      var stopped = false;
      String? tappedStepId;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    OxStreamingStatusPill(
                      statusLabel: '正在调用工具',
                      metricLabel: '1.4s · 42 tok/s',
                      backgroundColor: const Color(0xFFF3EFE6),
                      borderColor: const Color(0xFFD7CDBA),
                      accentColor: const Color(0xFF9E3B24),
                      textColor: const Color(0xFF1F1A15),
                      onStop: () => stopped = true,
                    ),
                    const SizedBox(height: 12),
                    OxToolTimeline(
                      steps: const <OxToolTimelineStep>[
                        OxToolTimelineStep(
                          id: 'st1',
                          toolName: 'sqlite_fts_query',
                          status: OxToolTimelineStatus.success,
                          summary: '检索本地记忆索引',
                          detail: 'hits=4, elapsed=18ms',
                          durationMs: 18,
                        ),
                        OxToolTimelineStep(
                          id: 'st2',
                          toolName: 'workspace_reader',
                          status: OxToolTimelineStatus.running,
                          summary: '读取主题令牌定义',
                        ),
                      ],
                      surfaceColor: const Color(0xFFFFFDF9),
                      borderColor: const Color(0xFFD7CDBA),
                      textColor: const Color(0xFF1F1A15),
                      mutedColor: const Color(0xFF6B6258),
                      accentColor: const Color(0xFF9E3B24),
                      successColor: const Color(0xFF245B32),
                      errorColor: const Color(0xFFB91C1C),
                      warningColor: const Color(0xFFB45309),
                      onTapStep: (step) => tappedStepId = step.id,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('正在调用工具'), findsOneWidget);
      expect(find.text('hits=4, elapsed=18ms'), findsNothing);

      await tester.tap(find.text('sqlite_fts_query'));
      await tester.pumpAndSettle();
      expect(tappedStepId, equals('st1'));
      expect(find.text('hits=4, elapsed=18ms'), findsOneWidget);

      await tester.tap(find.text('停止'));
      await tester.pump();
      expect(stopped, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxCodeBlockCard 渲染语法高亮、语言标签、行号边栏与复制反馈', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: OxMotionScope(
              config: const OxMotionConfig(reduceMotion: true),
              child: const Padding(
                padding: EdgeInsets.all(16),
                child: OxCodeBlockCard(
                  code: '{\n  "model": "gpt-4.1",\n  "temperature": 0.3\n}',
                  language: 'json',
                  title: 'request.json',
                  surfaceColor: Color(0xFFFAF8F3),
                  headerColor: Color(0xFFF1ECE1),
                  borderColor: Color(0xFFD7CDBA),
                  mutedColor: Color(0xFF6B6258),
                  copyBadgeBg: Color(0xFF1F1A15),
                  copyBadgeFg: Color(0xFFFFFDF9),
                  successColor: Color(0xFF245B32),
                  palette: OxSyntaxPalette.paperInk,
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('JSON'), findsOneWidget);
      expect(find.text('request.json'), findsOneWidget);
      expect(find.text('复制'), findsOneWidget);
      expect(find.textContaining('1'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('OxQuoteBanner 渲染引用摘要、作者并响应清除回调', (tester) async {
      var dismissed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: OxQuoteBanner(
                author: 'Ox 助手',
                metaLabel: '10:42',
                excerpt: '所有核心交互均已通过四套主题对比度校验。',
                surfaceColor: const Color(0xFFFAF8F3),
                borderColor: const Color(0xFFD7CDBA),
                accentColor: const Color(0xFF9E3B24),
                textColor: const Color(0xFF1F1A15),
                mutedColor: const Color(0xFF6B6258),
                onDismiss: () => dismissed = true,
              ),
            ),
          ),
        ),
      );

      expect(find.text('Ox 助手'), findsOneWidget);
      expect(find.textContaining('四套主题对比度校验'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('清除引用'));
      await tester.pump();
      expect(dismissed, isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
