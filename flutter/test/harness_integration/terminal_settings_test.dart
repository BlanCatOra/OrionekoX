import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';
import 'package:orionekox/features/terminal/terminal_settings_page.dart';

void main() {
  late Directory dir;
  late String statePath;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('termset_');
    statePath = '${dir.path}/state.json';
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: statePath),
    );
  });

  tearDown(() async {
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

  group('默认值', () {
    test('字号 13、光标 block、缓冲 5000', () {
      expect(providers.terminalFontSize, 13.0);
      expect(providers.terminalCursor, 'block');
      expect(providers.terminalScrollback, 5000);
    });
  });

  group('持久化', () {
    test('三项写入后可回读', () async {
      final first = OxAppProviders(
        persistence: OxPersistenceService(filePath: statePath),
      );
      first.updateTerminalFontSize(16);
      first.updateTerminalCursor('bar');
      first.updateTerminalScrollback(10000);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      first.dispose();

      final second = OxAppProviders(
        persistence: OxPersistenceService(filePath: statePath),
      );
      addTearDown(second.dispose);
      second.restoreFromDisk();
      expect(second.terminalFontSize, 16.0);
      expect(second.terminalCursor, 'bar');
      expect(second.terminalScrollback, 10000);
    });

    test('字号夹紧到 10..22', () {
      providers.updateTerminalFontSize(99);
      expect(providers.terminalFontSize, 22.0);
      providers.updateTerminalFontSize(1);
      expect(providers.terminalFontSize, 10.0);
    });

    test('非法光标值被忽略', () {
      providers.updateTerminalCursor('underline');
      expect(providers.terminalCursor, 'block', reason: '枚举只有 block/bar');
    });

    test('缓冲行数夹紧', () {
      providers.updateTerminalScrollback(1);
      expect(providers.terminalScrollback, 1000);
      providers.updateTerminalScrollback(999999);
      expect(providers.terminalScrollback, 100000);
    });
  });

  group('设置页', () {
    testWidgets('显示真实字号与缓冲', (tester) async {
      providers.updateTerminalFontSize(16);
      providers.updateTerminalScrollback(10000);
      await pump(tester, TerminalSettingsPage(providers: providers));
      expect(find.text('字号：16sp'), findsOneWidget);
      expect(find.textContaining('10000 行'), findsOneWidget);
    });

    testWidgets('只有两种光标样式', (tester) async {
      await pump(tester, TerminalSettingsPage(providers: providers));
      expect(find.text('光标: 方块'), findsOneWidget);
      expect(find.text('光标: 竖线'), findsOneWidget);
      expect(find.textContaining('下划线'), findsNothing);
    });

    testWidgets('切换光标写回真实状态', (tester) async {
      await pump(tester, TerminalSettingsPage(providers: providers));
      await tester.tap(find.text('光标: 竖线'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(providers.terminalCursor, 'bar');
    });

    testWidgets('缓冲切换写回真实状态', (tester) async {
      await pump(tester, TerminalSettingsPage(providers: providers));
      await tester.tap(find.text('扩至 10000'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(providers.terminalScrollback, 10000);
    });

    testWidgets('未传 providers 时保留本地演示行为', (tester) async {
      await pump(tester, const TerminalSettingsPage());
      await tester.tap(find.text('光标: 竖线'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
    });
  });

  group('控制器同步', () {
    test('setFontSize 与 setCursorStyle 生效', () {
      final controller = OxTerminalController();
      addTearDown(controller.dispose);
      controller.setFontSize(18);
      expect(controller.fontSize, 18.0);
      controller.setCursorStyle(OxTerminalCursorStyle.bar);
      expect(controller.cursorStyle, OxTerminalCursorStyle.bar);
    });

    test('setFontSize 夹紧到 10..22', () {
      final controller = OxTerminalController();
      addTearDown(controller.dispose);
      controller.setFontSize(99);
      expect(controller.fontSize, 22.0);
    });
  });
}
