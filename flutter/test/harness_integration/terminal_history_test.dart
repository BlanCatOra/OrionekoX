import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/terminal_features/ox_terminal_history_store.dart';
import 'package:orionekox/features/terminal/terminal_history_page.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;
  final copied = <String>[];

  setUp(() async {
    copied.clear();
    dir = await Directory.systemTemp.createTemp('termhist_');
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    );
    // 拦截剪贴板：Clipboard.setData 走 flutter/platform 通道。
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments;
            if (args is Map && args['text'] is String) {
              copied.add(args['text'] as String);
            }
          }
          return null;
        });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    providers.dispose();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<void> pump(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: Builder(builder: (context) => page),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 200));
  }

  OxTerminalHistoryEntry makeEntry({
    String id = 'h1',
    String command = 'flutter test',
    String output = 'All tests passed',
    int exitCode = 0,
  }) {
    return OxTerminalHistoryEntry(
      id: id,
      command: command,
      output: output,
      exitCode: exitCode,
      at: '2026-11-16T19:00:00',
    );
  }

  testWidgets('无历史时显示空态', (tester) async {
    await pump(tester, TerminalHistoryPage(providers: providers));
    expect(find.textContaining('暂无终端历史'), findsOneWidget);
  });

  testWidgets('显示真实历史命令与退出码', (tester) async {
    providers.terminalHistory.add(makeEntry());
    await pump(tester, TerminalHistoryPage(providers: providers));
    expect(find.text('flutter test'), findsOneWidget);
    expect(find.textContaining('退出码 0'), findsOneWidget);
    expect(find.text('成功'), findsOneWidget);
  });

  testWidgets('失败命令标注失败', (tester) async {
    providers.terminalHistory.add(makeEntry(exitCode: 1));
    await pump(tester, TerminalHistoryPage(providers: providers));
    expect(find.text('失败'), findsOneWidget);
  });

  testWidgets('点击条目显示输出回放与复制按钮', (tester) async {
    providers.terminalHistory.add(makeEntry());
    await pump(tester, TerminalHistoryPage(providers: providers));
    await tester.tap(find.text('flutter test'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('输出回放'), findsOneWidget);
    expect(find.text('All tests passed'), findsOneWidget);
    expect(find.text('复制命令'), findsOneWidget);
  });

  testWidgets('复制命令只写剪贴板，不执行', (tester) async {
    providers.terminalHistory.add(makeEntry(command: 'git status --short'));
    await pump(tester, TerminalHistoryPage(providers: providers));
    await tester.tap(find.text('git status --short'));
    await tester.pumpAndSettle();
    final copyButton = find.text('复制命令');
    await tester.ensureVisible(copyButton);
    await tester.pumpAndSettle();
    await tester.tap(copyButton);
    await tester.pumpAndSettle();
    expect(copied, ['git status --short']);
    expect(find.text('复制命令'), findsNothing);
    expect(find.text('git status --short'), findsOneWidget);
  });

  testWidgets('删除条目从真实存储移除', (tester) async {
    providers.terminalHistory.add(makeEntry());
    await pump(tester, TerminalHistoryPage(providers: providers));
    expect(providers.terminalHistory.entries.length, 1);

    final close = find.byIcon(Icons.close);
    expect(close, findsOneWidget);
    await tester.tap(close);
    await tester.pump(const Duration(milliseconds: 300));

    expect(providers.terminalHistory.entries, isEmpty);
  });

  testWidgets('保存两份画面后冷启，从指定会话复制原行和缩进', (tester) async {
    const text = '  展厅 🧭𠮷桥\n    第二行';
    providers.terminalHistory.add(makeEntry());
    await tester.runAsync(
      () => Future.wait([
        providers.saveTerminalScreen(
          sessionId: 'west',
          title: '西廊',
          text: text,
        ),
        providers.saveTerminalScreen(
          sessionId: 'east',
          title: '东廊',
          text: '另一份画面',
        ),
      ]),
    );
    final reopened = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    )..restoreFromDisk();
    addTearDown(reopened.dispose);
    expect(reopened.terminalHistory.entries.map((e) => e.sessionId), [
      'east',
      'west',
      '',
    ]);
    final west = reopened.terminalHistory.entries[1];
    expect(west.isScreen, isTrue);
    expect(west.toJson(), isNot(contains('command')));
    expect(west.toJson(), isNot(contains('exitCode')));
    await pump(tester, TerminalHistoryPage(providers: reopened));
    await tester.tap(find.text('西廊'));
    await tester.pumpAndSettle();
    expect(find.text(text), findsOneWidget);
    await tester.tap(find.text('复制画面'));
    await tester.pumpAndSettle();
    expect(copied, [text]);
    expect(find.text('复制画面'), findsNothing);
    expect(find.text('东廊'), findsOneWidget);
    await reopened.removeTerminalHistory(west.id);
    final cold = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    )..restoreFromDisk();
    addTearDown(cold.dispose);
    expect(cold.terminalHistory.entries.map((e) => e.sessionId), ['east', '']);
  });

  test('画面写盘失败时保留原命令记录，可用相同内容重试', () async {
    final parent = File('${dir.path}/blocked')..writeAsStringSync('occupied');
    final app = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${parent.path}/prefs.json'),
    );
    addTearDown(app.dispose);
    app.terminalHistory.add(makeEntry());
    Future<void> save() =>
        app.saveTerminalScreen(sessionId: 'one', title: '第一台', text: '保存的行');
    await expectLater(save(), throwsA(isA<FileSystemException>()));
    expect(app.terminalHistory.entries.map((e) => e.id), ['h1']);
    parent.deleteSync();
    await save();
    expect(app.terminalHistory.entries.map((e) => e.output), [
      '保存的行',
      'All tests passed',
    ]);
  });

  testWidgets('未传 providers 时用演示数据', (tester) async {
    await pump(tester, const TerminalHistoryPage());
    expect(find.textContaining('flutter analyze'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
