import 'dart:async';
import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/terminal_features/ox_terminal_history_store.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_search_highlight.dart';
import 'package:orionekox/features/terminal/terminal_history_page.dart';

const _title = '质量检查与执行记录汇总：北岸订单同步和审核（补录版）';
const _suffix = '（补录版）';
const _output = '读取 24 条记录\n发现两处重复编号\n等待人工核对';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final (family, asset) in const [
      (paperFontFamily, 'assets/fonts/NotoSerifSC-Variable.ttf'),
      (monoFontFamily, 'assets/fonts/JetBrainsMono-Variable.ttf'),
    ]) {
      final changed = Completer<void>();
      void notice() {
        if (!changed.isCompleted) changed.complete();
      }

      binding.systemFonts.addListener(notice);
      try {
        await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
        await changed.future.timeout(const Duration(seconds: 10));
      } finally {
        binding.systemFonts.removeListener(notice);
      }
    }
  });

  testWidgets('窄窗大字保留回放标题尾部、退出码及复制入口', (tester) async {
    final directory = Directory.systemTemp.createTempSync('ox-replay-panel-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final providers = OxAppProviders(
      persistence: OxPersistenceService(
        filePath: '${directory.path}/state.json',
      ),
    );
    addTearDown(providers.dispose);
    providers.terminalHistory.add(
      const OxTerminalHistoryEntry(
        id: 'session_monthly-sync',
        sessionId: 'monthly-sync',
        command: '',
        screenTitle: _title,
        output: _output,
        exitCode: 23,
        at: '2026-01-12T06:15:00Z',
      ),
    );

    final shared = <String>[];
    final clipboard = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1120, 720);
    tester.platformDispatcher.textScaleFactorTestValue = 1;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: TerminalHistoryPage(
            providers: providers,
            onShareScreen: (_, text) => shared.add(text),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(_title));
    await tester.pumpAndSettle();

    final heading = find.byWidgetPredicate(
      (widget) =>
          widget is OxSearchHighlight &&
          widget.maxLines == 3 &&
          widget.text == _title,
    );
    final title = find.descendant(of: heading, matching: find.byType(RichText));
    final exitCode = find.text('退出码 23');
    final copy = find.text('复制输出');
    expect(find.text('输出回放'), findsOneWidget);
    expect(
      tester.renderObject<RenderParagraph>(title).didExceedMaxLines,
      isFalse,
    );
    final source = find.text('Ox');
    final copyButton = find.widgetWithText(OxButton, '复制输出');
    final shareButton = find.widgetWithText(OxButton, '加入聊天草稿');
    final output = find.byWidgetPredicate(
      (widget) => widget is SelectableText && widget.data == _output,
    );
    expect(
      tester.getRect(exitCode).top,
      greaterThan(tester.getRect(title).bottom),
    );
    expect(
      tester.getRect(exitCode).center.dy,
      closeTo(tester.getRect(source).center.dy, 1),
    );
    expect(
      tester.getRect(output).top,
      greaterThan(tester.getRect(exitCode).bottom),
    );
    expect(
      tester.getRect(copyButton).right,
      lessThan(tester.getRect(shareButton).left),
    );
    expect(
      tester.getRect(copyButton).width,
      lessThan(tester.getRect(output).width / 2),
    );
    expect(tester.getRect(copyButton).height, greaterThanOrEqualTo(48));
    expect(tester.getRect(shareButton).height, greaterThanOrEqualTo(48));
    expect(
      tester.getRect(copyButton).center.dy,
      closeTo(tester.getRect(shareButton).center.dy, 1),
    );
    final ink = tester.widget<SelectableText>(output).style!.color!;
    final paper = OxThemeScope.of(tester.element(output)).colors.readingSurface;
    expect(
      (ink.computeLuminance() + 0.05) / (paper.computeLuminance() + 0.05),
      greaterThanOrEqualTo(4.5),
    );

    tester.view.physicalSize = const Size(320, 480);
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    await tester.pumpAndSettle();

    final titleRect = tester.getRect(title);
    final exitRect = tester.getRect(exitCode);
    final paragraph = tester.renderObject<RenderParagraph>(title);
    expect(paragraph.didExceedMaxLines, isFalse);
    expect(
      paragraph.getBoxesForSelection(
        TextSelection(
          baseOffset: _title.length - _suffix.length,
          extentOffset: _title.length,
        ),
      ),
      isNotEmpty,
    );
    expect(exitRect.top, greaterThanOrEqualTo(titleRect.bottom));
    expect(exitRect.left, greaterThanOrEqualTo(titleRect.left));
    expect(
      tester.renderObject<RenderParagraph>(exitCode).didExceedMaxLines,
      isFalse,
    );
    expect(output.hitTestable(at: const Alignment(0, 0.8)), findsOneWidget);
    await tester.drag(title, const Offset(0, -180));
    await tester.pumpAndSettle();
    expect(copy.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(copy);
    await tester.pumpAndSettle();
    expect(clipboard, [_output]);
    expect(find.text('输出回放'), findsNothing);
    await tester.tap(find.text(_title));
    await tester.pumpAndSettle();
    await tester.ensureVisible(shareButton);
    await tester.pumpAndSettle();
    expect(shareButton.hitTestable(), findsOneWidget);
    await tester.tap(shareButton);
    await tester.pumpAndSettle();
    expect(shared, [_output]);

    tester.view.physicalSize = const Size(640, 320);
    await tester.pumpAndSettle();
    await tester.tap(find.text(_title));
    await tester.pumpAndSettle();
    expect(
      tester.renderObject<RenderParagraph>(title).didExceedMaxLines,
      isFalse,
    );
    await tester.ensureVisible(copyButton);
    await tester.pumpAndSettle();
    expect(copyButton.hitTestable(), findsOneWidget);
    await tester.tap(copyButton);
    await tester.pumpAndSettle();
    expect(clipboard, [_output, _output]);
    tester.view.physicalSize = const Size(320, 650);
    final longTitle = '${'每月归档和索引重新校验' * 6}，包括补档记录';
    providers.terminalHistory.add(
      OxTerminalHistoryEntry(
        id: 'session_index-review',
        sessionId: 'index-review',
        command: '',
        screenTitle: longTitle,
        output: 'completed',
        exitCode: 0,
        at: '',
      ),
    );
    // 重新进入历史页后，列表读取新保存的会话。
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: TerminalHistoryPage(providers: providers),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(longTitle));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('查看完整会话标题'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(SelectableText, longTitle), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('复制输出'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制输出'));
    await tester.pumpAndSettle();
    expect(clipboard.last, 'completed');
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
  testWidgets('夜间回放可查找长输出，查看下一处并复制原文', (tester) async {
    final directory = Directory.systemTemp.createTempSync('ox-replay-night-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final providers = OxAppProviders(
      persistence: OxPersistenceService(
        filePath: '${directory.path}/state.json',
      ),
    );
    addTearDown(providers.dispose);
    const name = '站点索引检查';
    final output = [
      'scan index --verify',
      '开始核对站点索引',
      ...List.generate(
        100,
        (i) => '  item ${i.toString().padLeft(3, '0')}   verified',
      ),
      '索引已完成',
    ].join('\n');
    providers.terminalHistory.add(
      OxTerminalHistoryEntry(
        id: 'session_index',
        sessionId: 'index',
        command: '',
        screenTitle: name,
        output: output,
        exitCode: 0,
        at: '2026-02-20T11:00:00Z',
      ),
    );
    final copied = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(820, 640);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: TerminalHistoryPage(providers: providers),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(name));
    await tester.pumpAndSettle();
    final search = find.byType(TextFormField).last;
    expect(Theme.of(tester.element(search)).brightness, Brightness.dark);
    await tester.enterText(search, '索引');
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    await tester.tap(find.byTooltip('下一处匹配'));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    expect(
      find.textContaining('索引已完成', findRichText: true).hitTestable(),
      findsWidgets,
    );
    await tester.tap(find.text('复制输出'));
    await tester.pumpAndSettle();
    expect(copied, [output]);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
