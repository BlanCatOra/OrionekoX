import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/chat/widgets/ox_live_markdown.dart';
import 'package:orionekox/features/chat/widgets/ox_plan_ask_card.dart';
import 'package:orionekox/features/chat/widgets/ox_plan_block.dart';
import 'package:ox_chat/ox_chat.dart';

class _PreviewSource extends ValueNotifier<OxLiveMarkdownSnapshot?> {
  _PreviewSource(super.value);

  bool get subscribed => hasListeners;
}

Future<void> _openPreview(
  WidgetTester tester,
  Listenable source,
  OxLiveMarkdownSnapshot? Function() readSnapshot, {
  bool showPlanBlocks = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: OxMotionScope(
          config: const OxMotionConfig(reduceMotion: true),
          child: Builder(
            builder: (context) => TextButton(
              onPressed: () => showOxLiveMarkdown(
                context,
                listenable: source,
                readSnapshot: readSnapshot,
                showPlanBlocks: showPlanBlocks,
              ),
              child: const Text('打开文档'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('打开文档'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('问答在预览内保持只读，损坏内容和复制保留标签原文', (tester) async {
    const body = '<planask>\n<title>归档方式</title>\n'
        '<question id="storage"><title>存放位置</title>'
        '<option id="local">本地</option><option id="shared">共享目录</option>'
        '</question>\n</plan';
    const closed = '${body}ask>';
    const damaged = '$closed 额外标签内容';
    final source = _PreviewSource(const OxLiveMarkdownSnapshot(
      text: body, status: OxLiveMarkdownStatus.generating,
    ));
    addTearDown(source.dispose);
    final messenger = tester.binding.defaultBinaryMessenger;
    String? copied;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await _openPreview(tester, source, () => source.value, showPlanBlocks: true);
    final card = find.byType(OxPlanAskCard);
    expect(card, findsNothing);
    expect(find.text(body), findsOneWidget);
    source.value = const OxLiveMarkdownSnapshot(
      text: closed, status: OxLiveMarkdownStatus.generating,
    );
    await tester.pumpAndSettle();
    expect(tester.widget<OxPlanAskCard>(card).onSubmit, isNull);
    expect(find.text('存放位置'), findsOneWidget);
    expect(find.text('提交答复'), findsNothing);
    source.value = const OxLiveMarkdownSnapshot(
      text: closed, status: OxLiveMarkdownStatus.done,
    );
    await tester.pumpAndSettle();
    expect(find.text('归档方式'), findsOneWidget);
    expect(find.text('提交答复'), findsNothing);
    await tester.tap(find.bySemanticsLabel('复制 Markdown 原文'));
    await tester.pump();
    expect(copied, closed);
    source.value = const OxLiveMarkdownSnapshot(
      text: damaged, status: OxLiveMarkdownStatus.done,
    );
    await tester.pumpAndSettle();
    expect(card, findsNothing);
    expect(find.text(damaged), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('复制 Markdown 原文'));
    await tester.pump();
    expect(copied, damaged);
    await tester.tap(find.bySemanticsLabel('关闭面板'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('计划闭合后在预览内排版，切换与复制均可读取原文', (tester) async {
    const unfinished =
        '<plantodo>\n## 同步离线笔记\n\n1. 核对数据目录\n'
        '   - 记录文件数量\n</plan';
    const closed = '${unfinished}todo>';
    final source = _PreviewSource(
      const OxLiveMarkdownSnapshot(
        text: unfinished,
        status: OxLiveMarkdownStatus.generating,
      ),
    );
    addTearDown(source.dispose);
    final messenger = tester.binding.defaultBinaryMessenger;
    String? copied;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await _openPreview(
      tester,
      source,
      () => source.value,
      showPlanBlocks: true,
    );
    final plan = find.byType(OxPlanBlock);
    expect(plan, findsNothing);
    expect(find.text('<plantodo>', findRichText: true), findsOneWidget);

    source.value = const OxLiveMarkdownSnapshot(
      text: closed,
      status: OxLiveMarkdownStatus.generating,
    );
    await tester.pumpAndSettle();
    expect(plan, findsOneWidget);
    final step = find.text('核对数据目录', findRichText: true);
    final substep = find.text('记录文件数量', findRichText: true);
    expect(
      tester.getTopLeft(substep).dx,
      greaterThan(tester.getTopLeft(step).dx),
    );
    final caret = find.byType(OxStreamingCaret);
    expect(caret, findsOneWidget);
    expect(
      find.descendant(of: caret, matching: find.byType(FadeTransition)),
      findsNothing,
    );
    final element = tester.element(plan);

    source.value = const OxLiveMarkdownSnapshot(
      text: closed,
      status: OxLiveMarkdownStatus.done,
    );
    await tester.pumpAndSettle();
    expect(tester.element(plan), same(element));
    expect(caret, findsNothing);
    expect(find.text('开始实施'), findsNothing);
    await tester.tap(find.bySemanticsLabel('复制 Markdown 原文'));
    await tester.pump();
    expect(copied, closed);

    await tester.tap(find.bySemanticsLabel('查看 Markdown 原文'));
    await tester.pumpAndSettle();
    expect(plan, findsNothing);
    expect(find.text(closed), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('关闭面板'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('Markdown 预览随流式正文更新并保留停止时的正文', (tester) async {
    final source = _PreviewSource(
      const OxLiveMarkdownSnapshot(
        text: '',
        status: OxLiveMarkdownStatus.generating,
      ),
    );
    addTearDown(source.dispose);
    final messenger = tester.binding.defaultBinaryMessenger;
    String? copied;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = call.arguments['text'];
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await _openPreview(tester, source, () => source.value);
    expect(find.text('等待正文'), findsOneWidget);
    expect(find.text('生成中'), findsOneWidget);
    expect(find.bySemanticsLabel('复制 Markdown 原文'), findsNothing);
    expect(source.subscribed, isTrue);

    source.value = const OxLiveMarkdownSnapshot(
      text: '# 交付报告',
      status: OxLiveMarkdownStatus.generating,
    );
    await tester.pumpAndSettle();
    final renderer = find.byType(OxEditorialMarkdown);
    final firstElement = tester.element(renderer);
    expect(find.textContaining('交付报告', findRichText: true), findsWidgets);
    expect(find.byType(OxStreamingCaret), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(OxStreamingCaret),
        matching: find.byType(FadeTransition),
      ),
      findsNothing,
    );

    const body = '''
# 交付报告

| 工作项 | 状态 |
| --- | --- |
| 核对文档 | 完成 |

```dart
final ready = true;''';
    source.value = const OxLiveMarkdownSnapshot(
      text: body,
      status: OxLiveMarkdownStatus.generating,
    );
    await tester.pumpAndSettle();
    expect(tester.element(renderer), same(firstElement));
    expect(find.byType(Table), findsOneWidget);
    expect(find.text('核对文档', findRichText: true), findsOneWidget);
    expect(find.text('Dart'), findsOneWidget);
    expect(
      find.textContaining('final ready = true;', findRichText: true),
      findsWidgets,
    );

    source.value = const OxLiveMarkdownSnapshot(
      text: body,
      status: OxLiveMarkdownStatus.interrupted,
    );
    await tester.pumpAndSettle();
    expect(find.text('已停止生成'), findsOneWidget);
    expect(find.byType(OxStreamingCaret), findsNothing);
    expect(tester.widget<OxEditorialMarkdown>(renderer).text, body);
    await tester.tap(find.bySemanticsLabel('复制 Markdown 原文'));
    await tester.pump();
    expect(copied, body);

    source.value = const OxLiveMarkdownSnapshot(
      text: body,
      status: OxLiveMarkdownStatus.failed,
    );
    await tester.pumpAndSettle();
    expect(find.text('生成失败'), findsOneWidget);
    expect(find.byType(Table), findsOneWidget);

    source.value = null;
    await tester.pumpAndSettle();
    expect(find.text('原消息已不可用'), findsOneWidget);
    expect(tester.widget<OxEditorialMarkdown>(renderer).text, body);

    await tester.tap(find.bySemanticsLabel('关闭面板'));
    await tester.pumpAndSettle();
    expect(source.subscribed, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('阅读旧段落时保留位置，回到底部后继续跟随生成', (tester) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final paragraphs = List.generate(30, (index) => '校对记录 ${index + 1}');
    OxLiveMarkdownSnapshot snapshot(OxLiveMarkdownStatus status) =>
        OxLiveMarkdownSnapshot(text: paragraphs.join('\n\n'), status: status);
    final source = _PreviewSource(snapshot(OxLiveMarkdownStatus.generating));
    addTearDown(source.dispose);
    await _openPreview(tester, source, () => source.value);

    final scroll = tester
        .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
        .controller!;
    expect(scroll.position.maxScrollExtent, greaterThan(100));
    expect(scroll.offset, 0);
    scroll.jumpTo(100);
    paragraphs.add('补充记录');
    source.value = snapshot(OxLiveMarkdownStatus.generating);
    await tester.pumpAndSettle();
    expect(find.textContaining('补充记录', findRichText: true), findsOneWidget);
    expect(scroll.offset, closeTo(100, 0.5));

    await tester.tap(find.bySemanticsLabel('回到最新'));
    await tester.pumpAndSettle();
    expect(scroll.position.extentAfter, lessThanOrEqualTo(0.5));
    expect(find.bySemanticsLabel('回到最新'), findsNothing);
    final previousEnd = scroll.position.maxScrollExtent;
    paragraphs.add('最后一条记录');
    source.value = snapshot(OxLiveMarkdownStatus.done);
    await tester.pump();
    await tester.pump();
    expect(scroll.position.maxScrollExtent, greaterThan(previousEnd));
    expect(scroll.position.extentAfter, lessThanOrEqualTo(0.5));
    expect(find.text('生成完成'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('窄屏放大字号下切换原文，流式更新不夺走阅读位置', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final original = List.generate(30, (i) => '## 第 ${i + 1} 节\n\n**记录**');
    final source = _PreviewSource(
      OxLiveMarkdownSnapshot(
        text: original.join('\n\n'),
        status: OxLiveMarkdownStatus.generating,
      ),
    );
    addTearDown(source.dispose);
    await _openPreview(tester, source, () => source.value);

    final scroll = tester
        .widget<SingleChildScrollView>(find.byType(SingleChildScrollView))
        .controller!;
    scroll.jumpTo(180);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('查看 Markdown 原文'));
    await tester.pumpAndSettle();
    expect(find.byType(OxEditorialMarkdown), findsNothing);
    expect(find.text(source.value!.text), findsOneWidget);

    scroll.jumpTo(90);
    source.value = OxLiveMarkdownSnapshot(
      text: '${source.value!.text}\n\n- 新增内容',
      status: OxLiveMarkdownStatus.generating,
      statusLabel: '连接中断，正在重连',
    );
    await tester.pumpAndSettle();
    expect(find.text('连接中断，正在重连'), findsOneWidget);
    expect(find.text(source.value!.text), findsOneWidget);
    expect(scroll.offset, closeTo(90, 0.5));
    await tester.tap(find.bySemanticsLabel('查看排版预览'));
    await tester.pumpAndSettle();
    expect(scroll.offset, closeTo(180, 0.5));
    expect(find.textContaining('新增内容', findRichText: true), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('回到最新'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('查看 Markdown 原文'));
    await tester.pumpAndSettle();
    expect(scroll.position.extentAfter, lessThanOrEqualTo(0.5));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('一帧内聚合增量并保留真实终态', (tester) async {
    final source = _PreviewSource(
      const OxLiveMarkdownSnapshot(
        text: '# 初稿',
        status: OxLiveMarkdownStatus.generating,
      ),
    );
    addTearDown(source.dispose);
    var reads = 0;
    await _openPreview(tester, source, () {
      reads++;
      return source.value;
    });
    final initialReads = reads;
    for (var i = 0; i < 20; i++) {
      source.value = OxLiveMarkdownSnapshot(
        text: '# 初稿\n\n进度 $i',
        status: OxLiveMarkdownStatus.generating,
      );
      await Future<void>.value();
    }
    source.value = const OxLiveMarkdownSnapshot(
      text: '# 定稿\n\n交付完成。',
      status: OxLiveMarkdownStatus.done,
    );
    expect(reads, initialReads);
    await tester.pump();
    expect(reads, initialReads + 1);
    expect(find.text('生成完成'), findsOneWidget);
    expect(find.text('交付完成。', findRichText: true), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('定时显露正文时面板按下一段时间读取最新内容', (tester) async {
    final source = ChangeNotifier();
    addTearDown(source.dispose);
    final revealAt = DateTime.now().millisecondsSinceEpoch + 1000;
    var revealed = false;
    await _openPreview(
      tester,
      source,
      () => OxLiveMarkdownSnapshot(
        text: revealed ? '# 第一段\n\n第二段' : '# 第一段',
        status: OxLiveMarkdownStatus.done,
        nextUpdateAt: revealed ? null : revealAt,
      ),
    );
    expect(find.text('第二段', findRichText: true), findsNothing);
    revealed = true;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('第二段', findRichText: true), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('多个围栏保留序号，选中的 Markdown 围栏开合前后持续更新', (tester) async {
    const before =
        '地点｜松林\r\n数量｜两份\r\n'
        '```dart x｜备注\r\nfinal ready = true;\r\n```\r\n'
        '~~~~Markdown title=report\r\n# 第一份\r\n'
        '```dart\r\nprint(1);\r\n```\r\n~~~~\r\n';
    const next = '```md\r\n# 第二份';
    final source = ValueNotifier(before + next);
    addTearDown(source.dispose);
    int? openedOrdinal;
    expect(OxEditorialMarkdown.markdownFenceAt(source.value, 0), isNull);
    expect(OxEditorialMarkdown.markdownFenceAt(source.value, 1), (
      text: '# 第一份\r\n```dart\r\nprint(1);\r\n```',
      closed: true,
    ));
    expect(OxEditorialMarkdown.markdownFenceAt(source.value, 2), (
      text: '# 第二份',
      closed: false,
    ));

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: OxMotionScope(
            config: const OxMotionConfig(reduceMotion: true),
            child: ValueListenableBuilder(
              valueListenable: source,
              builder: (context, text, child) => SingleChildScrollView(
                child: OxEditorialMarkdown(
                  text: text,
                  theme: buildOxReplyMarkdownTheme(OxThemes.paperInk),
                  onOpenMarkdown: (ordinal) {
                    openedOrdinal = ordinal;
                    showOxLiveMarkdown(
                      context,
                      listenable: source,
                      readSnapshot: () {
                        final fence = OxEditorialMarkdown.markdownFenceAt(
                          source.value,
                          ordinal,
                        );
                        return fence == null
                            ? null
                            : OxLiveMarkdownSnapshot(
                                text: fence.text,
                                status: fence.closed
                                    ? OxLiveMarkdownStatus.done
                                    : OxLiveMarkdownStatus.generating,
                              );
                      },
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final previewButtons = find.text('预览 Markdown');
    expect(previewButtons, findsNWidgets(2));
    final secondButton = tester.element(previewButtons.last);
    source.value += '\r\n\r\n正文';
    await tester.pump();
    expect(tester.element(previewButtons.last), same(secondButton));
    await tester.ensureVisible(previewButtons.last);
    await tester.tap(previewButtons.last);
    await tester.pumpAndSettle();
    expect(openedOrdinal, 2);
    expect(find.text('第二份', findRichText: true), findsOneWidget);
    expect(find.text('生成中'), findsOneWidget);

    source.value += '后续\r\n```\r\n围栏后的文字';
    await tester.pump();
    expect(find.text('正文后续', findRichText: true), findsOneWidget);
    expect(find.text('生成完成'), findsOneWidget);
    expect(OxEditorialMarkdown.markdownFenceAt(source.value, 2), (
      text: '# 第二份\r\n\r\n正文后续',
      closed: true,
    ));
    final preview = find.byWidgetPredicate(
      (widget) =>
          widget is OxEditorialMarkdown && widget.text.startsWith('# 第二份'),
    );
    expect(
      tester.widget<OxEditorialMarkdown>(preview).text,
      '# 第二份\r\n\r\n正文后续',
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
