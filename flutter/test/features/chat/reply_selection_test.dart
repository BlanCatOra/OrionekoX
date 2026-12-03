import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/widgets/ox_reply_selection.dart';

const _markdown = 'Alpha **Bravo** Charlie';
const _formatted = 'Alpha Bravo Charlie';
final _sheet = find.byType(OxReplySelection);

Widget _host(Widget body) => MaterialApp(
  home: OxMotionScope(
    config: const OxMotionConfig(reduceMotion: true),
    child: OxThemeScope(
      tokens: OxThemes.paperInk,
      child: Scaffold(body: body),
    ),
  ),
);

void _viewport(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(425, 915);
  addTearDown(tester.view.reset);
}

List<String> _captureClipboard(WidgetTester tester) {
  final values = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData')
      values.add(call.arguments['text'] as String);
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return values;
}

Future<void> _copy(WidgetTester tester, String label) async {
  await tester.tap(find.descendant(of: _sheet, matching: find.text(label)));
  await tester.pump(const Duration(seconds: 4));
  await tester.pumpAndSettle();
}

Finder _startsWith(String prefix) => find.descendant(
  of: _sheet,
  matching: find.byWidgetPredicate(
    (widget) =>
        widget is RichText && widget.text.toPlainText().startsWith(prefix),
  ),
);

Future<void> _dragPhrase(WidgetTester tester, String phrase) async {
  final paragraph = tester.renderObject<RenderParagraph>(_startsWith('Alpha '));
  final first = paragraph
      .getBoxesForSelection(const TextSelection(baseOffset: 0, extentOffset: 1))
      .first
      .toRect();
  final last = paragraph
      .getBoxesForSelection(
        TextSelection(
          baseOffset: phrase.length - 1,
          extentOffset: phrase.length,
        ),
      )
      .last
      .toRect();
  expect(first.center.dy, closeTo(last.center.dy, 1));
  final start = paragraph.localToGlobal(
    Offset(first.left + .3, first.center.dy),
  );
  final end = paragraph.localToGlobal(Offset(last.right - .2, last.center.dy));
  final drag = await tester.startGesture(start, kind: PointerDeviceKind.mouse);
  await tester.pump();
  await drag.moveTo(end);
  await tester.pump();
  await drag.up();
  await tester.pumpAndSettle();
  expect(find.text('复制选区'), findsOneWidget);
}

Future<void> _openSheet(WidgetTester tester, String markdown) async {
  await tester.pumpWidget(
    _host(
      Builder(
        builder: (context) {
          return TextButton(
            onPressed: () => OxSheet.show<String>(
              context,
              title: '选择文本',
              bodyHandlesScroll: true,
              child: OxReplySelection(text: markdown),
            ),
            child: const Text('测试选段'),
          );
        },
      ),
    ),
  );
  await tester.tap(find.text('测试选段'));
  await tester.pumpAndSettle();
}

void main() {
  final android = TargetPlatformVariant.only(TargetPlatform.android);

  for (final length in [1600, 1601]) {
    testWidgets('Markdown $length 跨长度阈值选同一排版文本，可显式复制原文', (tester) async {
      _viewport(tester);
      final providers = OxAppProviders();
      addTearDown(providers.dispose);
      final chat = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
        resumeHarness: false,
      );
      addTearDown(chat.dispose);
      const prefix = '$_markdown\n\n';
      final message = prefix + 'A' * (length - prefix.length);
      expect(message.length, length);
      chat.messages.add(
        OxChatMessage(id: 'selection-fixture', isUser: false, text: message),
      );
      final copied = _captureClipboard(tester);
      await tester.pumpWidget(
        _host(
          ChatWorkbenchPage(
            providers: providers,
            runtime: chat,
            showTopBar: false,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final select = find.bySemanticsLabel('选择文本');
      Future<void> open() async {
        await tester.ensureVisible(select);
        await tester.tap(select);
        await tester.pumpAndSettle();
      }

      await open();
      expect(_startsWith(_formatted), findsOneWidget);
      expect(find.byType(OxExcerptReader), findsNothing);
      await _copy(tester, '复制原文');
      await _dragPhrase(tester, _formatted);
      await _copy(tester, '复制选区');
      expect(copied, [message, _formatted]);

      await tester.tap(find.text('原文'));
      await tester.pumpAndSettle();
      expect(find.byType(OxExcerptReader), findsOneWidget);
      expect(find.text('复制选区'), findsNothing);
      expect(
        tester
            .widget<OxButton>(find.widgetWithText(OxButton, '引用选区'))
            .onPressed,
        isNull,
      );
      expect(
        find.descendant(
          of: _sheet,
          matching: find.textContaining(_markdown, findRichText: true),
        ),
        findsAtLeastNWidgets(1),
      );
      if (length == 1601) {
        expect(find.byTooltip('下一段原文'), findsOneWidget);
        await _dragPhrase(tester, _markdown);
        await _copy(tester, '复制选区');
        expect(copied.last, _markdown);
        await tester.tap(find.text('引用选区'));
        await tester.pumpAndSettle();
        expect(chat.currentQuote?.excerpt, _markdown);
        await open();
      } else {
        await tester.tap(find.text('排版'));
        await tester.pumpAndSettle();
      }
      await _dragPhrase(tester, _formatted);
      await tester.tap(find.text('引用选区'));
      await tester.pumpAndSettle();
      expect(chat.currentQuote?.excerpt, _formatted);
      expect(chat.messages.single.text, message);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }, variant: android);
  }

  testWidgets('长回复的排版视图只挂载视口附近的正文块，末段仍可滚动到达', (tester) async {
    _viewport(tester);
    final paragraphs = List.generate(
      240,
      (i) => '记录段落 ${i + 1} ${'现场文字用于核对。' * 8}',
    );
    await _openSheet(tester, paragraphs.join('\n\n'));
    int mounted() => _startsWith('记录段落 ').evaluate().length;
    final first = _startsWith('记录段落 1 ');
    final last = _startsWith('记录段落 240 ');
    expect(first, findsOneWidget);
    expect(last, findsNothing);
    final startCount = mounted();
    expect(startCount, lessThan(40));

    final list = find.descendant(of: _sheet, matching: find.byType(ListView));
    final scroll = find.descendant(of: list, matching: find.byType(Scrollable));
    await tester.scrollUntilVisible(
      last,
      1000,
      scrollable: scroll,
      maxScrolls: 55,
    );
    await tester.pumpAndSettle();
    expect(last.hitTestable(), findsOneWidget);
    expect(first, findsNothing);
    expect(mounted(), lessThan(40));
    print(
      'ARV02 formatted_blocks total=240 start=$startCount end=${mounted()}',
    );
  }, variant: android);

  testWidgets('超长单段分段选取保留 Markdown，翻页清除前一页选区', (tester) async {
    _viewport(tester);
    final message = '$_markdown ${'海岸潮汐' * 2400} **尾段锚点**';
    await _openSheet(tester, message);
    await _dragPhrase(tester, _formatted);
    final next = find.byTooltip('下一段排版');
    expect(next, findsOneWidget);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('复制选区'), findsNothing);
    expect(_startsWith('Alpha '), findsNothing);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.textContaining('尾段锚点', findRichText: true), findsOneWidget);
    expect(find.textContaining('**尾段锚点**', findRichText: true), findsNothing);
    final button = find.byWidgetPredicate(
      (widget) => widget is IconButton && widget.tooltip == '下一段排版',
    );
    expect(tester.widget<IconButton>(button).onPressed, isNull);
    expect(tester.takeException(), isNull);
  }, variant: android);

  testWidgets('长代码围栏先展示有界预览，完整代码原文可查找与复制', (tester) async {
    _viewport(tester);
    final copied = _captureClipboard(tester);
    final code = [
      '@@ -1,240 +1,240 @@',
      for (var i = 1; i <= 240; i++) '+ 调整记录 $i',
      '+ 最后一行代码',
    ].join('\n');
    await _openSheet(tester, '代码如下\n\n~~~diff\n$code\n~~~');
    final open = find.text('查看完整代码');
    expect(open, findsOneWidget);
    expect(find.textContaining('最后一行代码', findRichText: true), findsNothing);
    await tester.ensureVisible(open);
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.text('代码原文'), findsOneWidget);
    expect(find.byType(OxExcerptReader), findsOneWidget);
    final search = find.descendant(
      of: _sheet,
      matching: find.byType(TextField),
    );
    await tester.enterText(search, '最后一行代码');
    await tester.pumpAndSettle();
    expect(find.textContaining('最后一行代码', findRichText: true), findsWidgets);
    await _copy(tester, '复制代码');
    expect(copied, [code]);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(open, findsOneWidget);
    expect(find.byType(OxExcerptReader), findsNothing);
    expect(tester.takeException(), isNull);
  }, variant: android);
}
