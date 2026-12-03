import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/desktop/ox_desktop_window_control.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/desktop/desktop_window_picker.dart';

const _owner = (agentId: 'editor', sessionId: 'monthly-report');
const _agent = '资料整理助手';
const _app = '工作表';
const _report = '客户服务项目月度数据合并和验收记录汇总工作簿';
const _first = '$_report（华东版）';
const _second = '$_report（西南版）';
const _fresh = '便签';
const _edit = '填写 · 备注编辑区';
const _unavailable = '无法连接桌面无障碍服务，请检查当前会话的 AT-SPI。';

class _WindowHelper {
  _WindowHelper() {
    addTearDown(() => root.deleteSync(recursive: true));
    final helper = _file('windows')
      ..writeAsStringSync(r'''#!/bin/sh
while IFS= read -r command; do
  IFS= read -r mode < mode.txt
  printf '%s: %s\n' "$mode" "$command" >> commands.txt
  case "$command" in
    windows)
      if [ "$mode" = unavailable ]; then
        while [ ! -f respond ]; do sleep 0.01; done
      fi
      cat "$mode.json"
      printf '\n'
      ;;
    'select 11'|'select 22'|'select 33') printf '{"ok":true}\n' ;;
    snapshot)
      printf '{"ok":true,"elements":[{"id":3,"name":"备注编辑区","role":"text","edit":true}]}\n'
      ;;
    'type 3 12')
      IFS= read -r value
      if [ "$value" = 'check totals' ]; then
        printf '{"ok":true}\n'
      else
        printf '{"ok":false}\n'
      fi
      ;;
    *) printf '{"ok":false}\n' ;;
  esac
done
''');
    expect(Process.runSync('chmod', ['700', helper.path]).exitCode, 0);
    control = OxDesktopWindowControl(executable: helper.path);
    addTearDown(control.dispose);
    _file('first.json').writeAsStringSync(
      jsonEncode({
        'ok': true,
        'windows': [
          {'id': 11, 'title': _first, 'application': _app},
          {'id': 22, 'title': _second, 'application': _app},
        ],
      }),
    );
    _file('fresh.json').writeAsStringSync(
      jsonEncode({
        'ok': true,
        'windows': [
          {'id': 33, 'title': '', 'application': _fresh},
        ],
      }),
    );
    _file('empty.json').writeAsStringSync('{"ok":true,"windows":[]}');
    _file('unavailable.json').writeAsStringSync('{"ok":false}');
    setMode('first');
  }

  final root = Directory.systemTemp.createTempSync('ox-window-picker-');
  late final OxDesktopWindowControl control;

  File _file(String name) => File('${root.path}/$name');

  void setMode(String mode) => _file('mode.txt').writeAsStringSync('$mode\n');

  void allowErrorResponse() => _file('respond').createSync();

  List<String> get commands => _file('commands.txt').readAsLinesSync();
}

Finder _button(String label) => find.widgetWithText(OxButton, label);
Finder _row(String title) => find.widgetWithText(OxListTile, title);
Finder _statusText(String value) => find.descendant(
  of: find.byType(DesktopWindowStatus),
  matching: find.textContaining(value),
);

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pump();
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target);
  await tester.pump();
}

Future<void> _wait(WidgetTester tester, Finder target) async {
  for (var i = 0; i < 150 && target.evaluate().isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 12)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
  expect(target, findsOneWidget);
}

void _size(WidgetTester tester, Size size, {double scale = 1}) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

Future<void> _openPicker(WidgetTester tester, _WindowHelper helper) async {
  const tokens = OxThemes.paperInk;
  await tester.pumpWidget(
    MaterialApp(
      theme: OxThemes.toMaterialTheme(tokens),
      home: OxThemeScope(
        tokens: tokens,
        child: Scaffold(
          body: Column(
            children: [
              DesktopWindowStatus(
                control: helper.control,
                owner: _owner,
                agentName: _agent,
              ),
              DesktopWindowStatus(
                control: helper.control,
                owner: (agentId: _owner.agentId, sessionId: 'other-session'),
                agentName: _agent,
              ),
              Builder(
                builder: (context) => OxButton(
                  label: '共享窗口',
                  onPressed: () => OxSheet.show<void>(
                    context,
                    title: '共享窗口',
                    child: DesktopWindowPicker(
                      control: helper.control,
                      owner: _owner,
                      agentName: _agent,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await _tap(tester, _button('共享窗口'));
  await _wait(tester, _row(_first));
  await tester.pumpAndSettle();
}

void _expectFullText(WidgetTester tester, Finder text) {
  expect(text, findsOneWidget);
  expect(tester.renderObject<RenderParagraph>(text).didExceedMaxLines, isFalse);
}

void _expectSharedTitle() {
  expect(_statusText(_first), findsOneWidget);
  expect(_statusText(_second), findsNothing);
  expect(find.bySemanticsLabel(RegExp(RegExp.escape(_first))), findsOneWidget);
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final linux = TargetPlatformVariant.only(TargetPlatform.linux);
  setUpAll(() async {
    final changed = Completer<void>();
    void fontChanged() {
      if (!changed.isCompleted) changed.complete();
    }

    binding.systemFonts.addListener(fontChanged);
    try {
      await (FontLoader(paperFontFamily)
            ..addFont(rootBundle.load('assets/fonts/NotoSerifSC-Variable.ttf')))
          .load();
      await changed.future.timeout(const Duration(seconds: 10));
    } finally {
      binding.systemFonts.removeListener(fontChanged);
    }
  });

  testWidgets(
    '查看和填写后仍显示原共享窗口，接管后清除',
    (tester) async {
      _size(tester, const Size(440, 720));
      final helper = _WindowHelper();
      final control = helper.control;
      await _openPicker(tester, helper);
      await _tap(tester, _row(_first));
      await _wait(tester, _button('我来接管'));
      await tester.pumpAndSettle();
      _expectSharedTitle();
      expect(control.window?.id, 11);

      final snapshot = (await tester.runAsync(
        () => control.perform(_owner, {'action': 'snapshot'}, () {}),
      ))!;
      await tester.pumpAndSettle();
      expect(snapshot['title'], _first);
      expect(_statusText('查看窗口'), findsOneWidget);
      _expectSharedTitle();

      tester.view.physicalSize = const Size(1120, 720);
      await tester.pumpAndSettle();
      _expectSharedTitle();
      _expectFullText(tester, _statusText(_first));
      expect(_statusText('查看窗口'), findsOneWidget);
      final edited = (await tester.runAsync(
        () => control.perform(_owner, {
          'action': 'type',
          'snapshot': snapshot['snapshot'],
          'element': 3,
          'text': 'check totals',
        }, () {}),
      ))!;
      expect(edited['title'], _first);
      expect(control.owner, _owner);

      tester.view.physicalSize = const Size(320, 480);
      tester.platformDispatcher.textScaleFactorTestValue = 1.8;
      await tester.pumpAndSettle();
      _expectSharedTitle();
      _expectFullText(tester, _statusText(_first));
      _expectFullText(tester, _statusText(_edit));
      expect(find.bySemanticsLabel(RegExp(_edit)), findsOneWidget);
      expect(helper.commands, [
        'first: windows',
        'first: select 11',
        'first: snapshot',
        'first: type 3 12',
      ]);

      await _tap(tester, _button('我来接管'));
      await tester.pumpAndSettle();
      expect(control.window, isNull);
      expect(_statusText(_first), findsNothing);
      expect(_statusText(_edit), findsNothing);
      expect(_button('我来接管'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip: !Platform.isLinux,
    variant: linux,
  );

  testWidgets(
    '刷新失败时清除旧窗口，重试只允许新扫描的结果',
    (tester) async {
      _size(tester, const Size(320, 480), scale: 1.8);
      final helper = _WindowHelper();
      await _openPicker(tester, helper);
      final old = _row(_first);
      expect(tester.widget<OxListTile>(old).onTap, isNotNull);

      helper.setMode('unavailable');
      await _tap(tester, _button('刷新'));
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      for (final row in tester.widgetList<OxListTile>(old)) {
        expect(row.onTap, isNull);
      }
      helper.allowErrorResponse();
      await _wait(tester, find.text(_unavailable));
      await tester.pumpAndSettle();
      expect(old, findsNothing);
      expect(_row(_second), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp(RegExp.escape(_first))),
        findsNothing,
      );
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text('没有可共享的窗口'), findsNothing);
      expect(helper.control.window, isNull);
      expect(helper.commands, ['first: windows', 'unavailable: windows']);

      helper.setMode('empty');
      await _tap(tester, _button('重试'));
      await _wait(tester, find.text('没有可共享的窗口'));
      expect(find.text(_unavailable), findsNothing);
      expect(_button('重试'), findsNothing);
      helper.setMode('fresh');
      await _tap(tester, _button('刷新'));
      await _wait(tester, _row(_fresh));
      await tester.pumpAndSettle();
      expect(find.byType(OxListTile), findsOneWidget);
      await _tap(tester, _row(_fresh));
      await _wait(tester, _button('我来接管'));
      await tester.pumpAndSettle();
      expect(helper.control.window?.id, 33);
      expect(_statusText(_fresh), findsOneWidget);
      expect(helper.commands, [
        'first: windows',
        'unavailable: windows',
        'empty: windows',
        'fresh: windows',
        'fresh: select 33',
      ]);
      await _tap(tester, _button('我来接管'));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip: !Platform.isLinux,
    variant: linux,
  );

  testWidgets(
    '窄窗大字能区分同应用的长窗口名并选择第二个',
    (tester) async {
      _size(tester, const Size(320, 480), scale: 1.8);
      final helper = _WindowHelper();
      await _openPicker(tester, helper);
      for (final title in [_first, _second]) {
        final text = find.text(title);
        await tester.ensureVisible(text);
        await tester.pumpAndSettle();
        _expectFullText(tester, text);
        final paragraph = tester.renderObject<RenderParagraph>(text);
        expect(
          paragraph.getBoxesForSelection(
            TextSelection(
              baseOffset: _report.length,
              extentOffset: title.length,
            ),
          ),
          isNotEmpty,
        );
        expect(text.hitTestable(), findsOneWidget);
        expect(find.bySemanticsLabel('$title，$_app'), findsOneWidget);
      }
      await _tap(tester, _row(_second));
      await _wait(tester, _button('我来接管'));
      await tester.pumpAndSettle();
      expect(helper.control.window?.id, 22);
      expect(helper.commands.last, 'first: select 22');
      expect(_statusText(_first), findsNothing);
      expect(_statusText(_second), findsOneWidget);
      await _tap(tester, _button('我来接管'));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    skip: !Platform.isLinux,
    variant: linux,
  );
}
