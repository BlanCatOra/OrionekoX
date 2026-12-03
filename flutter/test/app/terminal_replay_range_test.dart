import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/ox_terminal_service.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';
import 'package:orionekox/features/terminal/terminal_history_page.dart';

class _OutputFrame extends OxTerminalFrame {
  _OutputFrame(this.text)
    : super(
        rows: 1,
        columns: 1,
        cursorRow: 0,
        cursorColumn: 0,
        cursorVisible: false,
        history: 0,
        scrollTotal: 0,
        alternate: false,
        cells: Int32List(0),
      );

  final String text;

  @override
  String extractPlainText() => text;
}

void main() {
  test('没有原生历史时按 UTF-8 裁剪会话并记录是否省略早前输出', () {
    final session = OxPtySessionEntry(
      id: 'gallery',
      name: '展台',
      cwd: '',
      shell: '/bin/sh',
      frame: _OutputFrame('A界${'z' * 23998}'),
    );
    final shortened = session.historySnapshot()!;
    expect(shortened.output, 'z' * 23998);
    expect(shortened.toJson()['outputTruncated'], isTrue);
    session.frame = _OutputFrame('z' * 24000);
    final exact = session.historySnapshot()!;
    expect(utf8.encode(exact.output), hasLength(24000));
    expect(exact.toJson()['outputTruncated'], isFalse);
  });

  testWidgets('冷读回放仅对实际裁剪的记录说明范围并复制保留原文', (tester) async {
    final directory = Directory.systemTemp.createTempSync('ox-archive-range-');
    addTearDown(() => directory.deleteSync(recursive: true));
    final persistence = OxPersistenceService(
      filePath: '${directory.path}/state.json',
    );
    final providers = OxAppProviders(persistence: persistence);
    addTearDown(providers.dispose);
    final retained = '${'z' * 23988}\nTAIL✓';
    const channel = MethodChannel('terminal-archive-fixture');
    var clock = 1000;
    Map<String, Object> archive(
      String id,
      String name,
      String output, {
      bool? truncated,
    }) => {
      'sessionId': id,
      'name': name,
      'output': output,
      'atMs': ++clock,
      'exitCode': 23,
      if (truncated != null) 'outputTruncated': truncated,
    };
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => [
        archive('old', '旧档案', '旧版保存的原文'),
        archive('exact', '完整档案', '完整文本', truncated: false),
        archive('tail', '末尾档案', retained, truncated: true),
      ],
    );
    final clipboard = <String>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });
    final bridge = MethodChannelOxTerminalBridge(
      methodChannel: channel,
      platformSupportedOverride: true,
    );
    await tester.runAsync(() async {
      final entries = await bridge.readLiveHistory();
      await providers.rememberTerminalSessions(entries!);
    });
    final reopened = OxAppProviders(
      persistence: OxPersistenceService(filePath: persistence.filePath),
    )..restoreFromDisk();
    addTearDown(reopened.dispose);

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 480);
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: reopened.themeController,
          child: TerminalHistoryPage(providers: reopened),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final notice = find.text('输出已截断，保留末尾 ${utf8.encode(retained).length} 字节。');
    await _tap(tester, find.text('末尾档案'));
    expect(notice, findsOneWidget);
    expect(tester.getRect(notice).right, lessThanOrEqualTo(320));
    expect(tester.getRect(notice).bottom, lessThan(480));
    await _tap(tester, find.text('复制保留的输出'));
    expect(clipboard, [retained]);
    expect(
      reopened.terminalHistory.entries.first.toJson()['outputTruncated'],
      isTrue,
    );

    for (final title in ['完整档案', '旧档案']) {
      await _tap(tester, find.text(title));
      expect(notice, findsNothing);
      await _tap(tester, find.text('复制输出'));
    }
    expect(clipboard, [retained, '完整文本', '旧版保存的原文']);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target);
  await tester.pumpAndSettle();
}
