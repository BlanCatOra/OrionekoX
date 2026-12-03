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
            onShareScreen: (_, _) {},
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
    expect(
      tester.getRect(exitCode).center.dy,
      closeTo(tester.getRect(title).center.dy, 1),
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
    final output = find.byWidgetPredicate(
      (widget) => widget is SelectableText && widget.data == _output,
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
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
