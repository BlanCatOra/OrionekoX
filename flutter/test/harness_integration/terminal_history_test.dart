import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/ox_terminal_service.dart';
import 'package:orionekox/core/services/terminal_features/ox_terminal_history_store.dart';
import 'package:orionekox/features/terminal/terminal_history_page.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';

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

  test('导入终端历史先按时间和标识归并，再按上限持久化', () async {
    final localStart = DateTime.utc(2026, 11, 16, 18);
    for (var number = 0; number < OxTerminalHistoryStore.defaultMaxEntries; number++) {
      providers.terminalHistory.add(OxTerminalHistoryEntry(
        id: 'local-$number', command: 'echo $number', output: '本机 $number',
        exitCode: 0, at: localStart.add(Duration(minutes: number)).toIso8601String(),
      ));
    }
    providers.persistNow();
    final document = jsonEncode({
      'format': 'orionekox.backup', 'version': 1, 'scope': 'all',
      'data': {
        'terminalHistory': {
          'entries': [
            {'id': 'imported-new', 'command': 'echo new', 'output': '最新导入',
              'at': '2026-11-16T21:00:00+01:00', 'exitCode': 0},
            {'id': 'local-99', 'command': 'echo old', 'output': '备份旧版本',
              'at': '2026-11-15T20:00:00Z', 'exitCode': 0},
          ],
        },
      },
    });
    final preflight = await providers.backupService.preflightDocument(document);
    expect(preflight.ok, isTrue);
    expect(preflight.terminalHistorySummary, '终端历史保留 100 条，1 条超出保留上限。');
    expect(preflight.entries, 1);
    expect(preflight.preservedLocal, 99);
    expect(preflight.needsConfirmation, isTrue);

    await providers.importBackupJson(document);
    final history = providers.terminalHistory.entries;
    expect(history, hasLength(100));
    expect(history.first.id, 'imported-new');
    expect(history[1].output, '本机 99');
    expect(history.any((row) => row.id == 'local-0'), isFalse);

    providers.updateFontScale(1.16);
    final reopened = await OxPersistenceService.create(overrideFilePath: providers.persistence!.filePath);
    final stored = reopened.loadSync()['terminalHistory']['entries'] as List;
    expect(stored, history.map((row) => row.toJson()).toList());
  });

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

  testWidgets('多行命令可按原文查找和复制，画面标题与空输出分别展示', (tester) async {
    final command = '${'source line\n' * 80}printf Result.xyz';
    providers.terminalHistory.add(
      makeEntry(command: command, output: '', exitCode: -1),
    );
    providers.terminalHistory.add(
      const OxTerminalHistoryEntry(
        id: 'view',
        command: '',
        screenTitle: '西廊检索',
        output: '原始画面',
        exitCode: -1,
        at: '',
      ),
    );
    await pump(tester, TerminalHistoryPage(providers: providers));
    Future<void> query(String value) async {
      await tester.enterText(find.byType(EditableText).last, value);
      await tester.pumpAndSettle();
    }

    await query('退出码');
    expect(find.text('没有匹配的终端记录'), findsOneWidget);
    await query('西廊');
    expect(find.text('西廊检索', findRichText: true), findsOneWidget);
    expect(find.text('未知状态'), findsNothing);
    await query('result.XYZ');
    await tester.tap(
      find.textContaining('printf Result.xyz', findRichText: true).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('（无输出）'), findsOneWidget);
    await tester.tap(find.byTooltip('查看完整命令'));
    await tester.pumpAndSettle();
    final heading = find.descendant(
      of: find.byType(SelectionArea).last,
      matching: find.byType(RichText),
    );
    final text = tester.widget<RichText>(heading).text.toPlainText();
    expect(text, 'printf Result.xyz');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('复制命令'));
    await tester.pumpAndSettle();
    expect(copied.single, command);
  });

  testWidgets('搜索长归档时只显示当前查询的片段', (tester) async {
    providers.terminalHistory.add(
      makeEntry(command: 'index', output: '${'缓冲' * 30000}结果乙'),
    );
    providers.terminalHistory.add(
      makeEntry(id: 'other', command: 'list', output: '结果甲'),
    );
    await pump(tester, TerminalHistoryPage(providers: providers));
    final field = find.byType(EditableText);
    await tester.enterText(field, '结果甲');
    await tester.enterText(field, '结果乙');
    final title = find.text('index', findRichText: true);
    final end = DateTime.now().add(const Duration(seconds: 5));
    while (title.evaluate().isEmpty && DateTime.now().isBefore(end)) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(title, findsOneWidget);
    expect(find.text('list', findRichText: true), findsNothing);
    expect(find.textContaining('缓冲结果乙', findRichText: true), findsWidgets);
  });

  testWidgets('删除条目写回存储，可撤销并恢复输出', (tester) async {
    providers.terminalHistory.add(makeEntry());
    await pump(tester, TerminalHistoryPage(providers: providers));
    expect(providers.terminalHistory.entries.length, 1);

    final close = find.byTooltip('删除记录');
    expect(close, findsOneWidget);
    await tester.tap(close);
    await tester.pumpAndSettle();

    expect(providers.terminalHistory.entries, isEmpty);
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(providers.terminalHistory.entries.single.output, makeEntry().output);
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

  testWidgets('没有存储时显示空态', (tester) async {
    await pump(tester, const TerminalHistoryPage());
    expect(find.text('暂无终端历史'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('活动终端历史删除后重开不出现，撤销恢复原记录', (tester) async {
    final app = OxAppProviders();
    addTearDown(app.dispose);
    const methods = MethodChannel('test/terminal/history/remove');
    const events = EventChannel('test/terminal/history/remove/events');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      MethodChannel(events.name),
      (_) async => null,
    );
    var reads = 0;
    final at = DateTime.utc(2026, 1, 1).millisecondsSinceEpoch;
    messenger.setMockMethodCallHandler(methods, (call) async {
      expect(call.method, 'readHistory');
      return [
        {
          'sessionId': 'reading-room',
          'name': '阅览室',
          'output': '合成的终端输出',
          'exitCode': -1,
          'atMs': at + reads++,
        },
      ];
    });
    final controller = OxTerminalController(
      bridge: MethodChannelOxTerminalBridge(
        methodChannel: methods,
        eventChannel: events,
        platformSupportedOverride: true,
      ),
    );
    addTearDown(() {
      controller.dispose();
      messenger.setMockMethodCallHandler(methods, null);
      messenger.setMockMethodCallHandler(MethodChannel(events.name), null);
    });

    TerminalHistoryPage history(String key) => TerminalHistoryPage(
      key: ValueKey(key),
      providers: app,
      controller: controller,
    );
    await pump(tester, history('first'));
    expect(reads, 1);
    final original = app.terminalHistory.entries.single;
    await tester.tap(find.byTooltip('删除记录'));
    await tester.pumpAndSettle();
    expect(app.terminalHistory.entries, isEmpty);
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(app.terminalHistory.entries.single.toJson(), original.toJson());

    await tester.tap(find.byTooltip('删除记录'));
    await tester.pumpAndSettle();
    await pump(tester, history('reopened'));
    expect(reads, 2);
    expect(find.text('暂无终端历史'), findsOneWidget);
    expect(app.terminalHistory.entries, isEmpty);
  });

  testWidgets('打开历史即读取活动会话缓冲区，并保留退出后的完整记录', (tester) async {
    const methods = MethodChannel('test/terminal/history');
    const events = EventChannel('test/terminal/events');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      MethodChannel(events.name),
      (_) async => null,
    );
    var requests = 0;
    final at = DateTime.utc(2026, 11, 28).millisecondsSinceEpoch;
    messenger.setMockMethodCallHandler(methods, (call) async {
      expect(call.method, 'readHistory');
      requests++;
      return [
        {
          'sessionId': 'west',
          'name': '图书室终端',
          'output': '已滚出视口的索引行\n最新输出',
          'exitCode': -1,
          'atMs': at,
        },
        {
          'sessionId': 'east',
          'name': 'Ubuntu',
          'output': '容器的旧输出',
          'exitCode': -1,
          'atMs': at + 1,
        },
      ];
    });
    final controller = OxTerminalController(
      bridge: MethodChannelOxTerminalBridge(
        methodChannel: methods,
        eventChannel: events,
        platformSupportedOverride: true,
      ),
    );
    addTearDown(() {
      controller.dispose();
      messenger.setMockMethodCallHandler(methods, null);
      messenger.setMockMethodCallHandler(MethodChannel(events.name), null);
    });
    await pump(
      tester,
      TerminalHistoryPage(providers: providers, controller: controller),
    );
    expect(requests, 1);
    final active = providers.terminalHistory.entries.singleWhere(
      (e) => e.sessionId == 'west',
    );
    expect(active.output, contains('已滚出视口的索引行'));
    expect(find.text('图书室终端'), findsOneWidget);
    expect(find.text('Ubuntu'), findsOneWidget);
    await tester.runAsync(() async {
      const finalRecord = OxTerminalHistoryEntry(
        id: 'session_west',
        sessionId: 'west',
        screenTitle: '图书室终端',
        command: '',
        output: '已滚出视口的索引行\n结束输出',
        exitCode: 0,
        at: '2026-11-28T00:00:01.000Z',
      );
      await providers.rememberTerminalSessions([finalRecord]);
      await providers.rememberTerminalSessions([
        const OxTerminalHistoryEntry(
          id: 'session_west',
          sessionId: 'west',
          screenTitle: '图书室终端',
          command: '',
          output: '过期的活动会话快照',
          exitCode: -1,
          at: '2026-11-28T00:00:02.000Z',
        ),
      ]);
      final stored = providers.terminalHistory.entries.singleWhere(
        (e) => e.sessionId == 'west',
      );
      expect(stored.output, finalRecord.output);
      expect(stored.exitCode, 0);
    });
  });
}
