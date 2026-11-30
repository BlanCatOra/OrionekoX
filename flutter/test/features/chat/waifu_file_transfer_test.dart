import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';
import 'package:orionekox/core/services/agents/ox_waifu_store.dart';
import 'package:orionekox/core/widgets/ox_text_field.dart';
import 'package:orionekox/features/agent/agent_workspace_page.dart';
import 'package:orionekox/features/agent/waifu_rules_page.dart';

import 'reply_split_page_test.dart' show wrap;

const channel = MethodChannel('orionekox/file_picker');
const template = OxReplyRules.template;
final document =
    '\uFEFF# 记录 🌙\r\n${template.replaceFirst('"inherit"', '"longform"').replaceAll('\n', '\r\n')}';
final otherDocument = '# 独立规则\n$template';

Finder editor([String label = 'waifu.md']) => find.descendant(
  of: find.widgetWithText(OxTextField, label),
  matching: find.byType(EditableText),
);

String draft(WidgetTester tester) =>
    tester.widget<EditableText>(editor()).controller.text;

Future<void> tap(WidgetTester tester, String label) async {
  final item = find.text(label).last;
  await tester.ensureVisible(item);
  await tester.tap(item);
  await tester.pumpAndSettle();
}

void picker(
  WidgetTester tester,
  TargetPlatform platform,
  Future<Object?> Function(MethodCall) handler,
) {
  debugDefaultTargetPlatformOverride = platform;
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, handler);
  addTearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });
}

Future<void> showAgent(WidgetTester tester, OxAppProviders pv, String id) async {
  await tester.pumpWidget(
    wrap(WaifuRulesPage(providers: pv, agent: pv.resolveAgent(id))),
  );
  if (find.text('编辑 waifu.md').evaluate().isNotEmpty) {
    await tap(tester, '编辑 waifu.md');
  }
}

Future<void> waitFor(WidgetTester tester, bool Function() ready) async {
  for (int i = 0; i < 120 && !ready(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(ready(), isTrue);
}

Map<String, Object> file(String text) => {
  'name': '手写规则.MD',
  'bytes': utf8.encode(text),
};

void main() {
  test('外部改动仅增删 BOM 也保留磁盘原件和当前编辑', () {
    final dir = Directory.systemTemp.createTempSync('ox-waifu-owner-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final store = OxWaifuStore('${dir.path}/state.json');
    store.save('one', document, previous: null, compareDocument: true);
    final previous = store.readDocument('one');
    expect(previous, document);
    final changed = File('${dir.path}/oxworkspace/one/waifu.md');
    changed.writeAsBytesSync(utf8.encode(document.substring(1)));
    expect(
      () => store.save(
        'one',
        '$document 新内容',
        previous: previous,
        compareDocument: true,
      ),
      throwsA(isA<FormatException>()),
    );
    expect(
      () => store.inherit('one', previous: previous, compareDocument: true),
      throwsFormatException,
    );
    expect(changed.readAsBytesSync(), utf8.encode(document.substring(1)));
  });

  testWidgets('从 Agent 工作区导入、试切、微调与保存，按选择导出原件或草稿', (tester) async {
    final pv = OxAppProviders();
    addTearDown(pv.dispose);
    pv.waifuStore.save('ox', template, previous: null);
    pv.waifuStore.save('another', otherDocument, previous: null);
    Object? incoming;
    final exports = <Uint8List>[];
    var allowSave = true;
    picker(tester, TargetPlatform.android, (call) async {
      if (call.method == 'openWorkspaceText') return incoming;
      expect(call.method, 'saveWorkspaceText');
      expect(call.arguments['name'], 'waifu.md');
      if (allowSave) exports.add(call.arguments['bytes'] as Uint8List);
      return allowSave;
    });
    await tester.pumpWidget(wrap(AgentWorkspacePage(providers: pv)));
    await tap(tester, '切句规则');
    await tap(tester, '编辑 waifu.md');
    const edited = '# 正在编辑\n$template';
    await tester.enterText(editor(), edited);
    await tap(tester, '导入 waifu.md');
    expect(draft(tester), edited);
    incoming = file(document);
    await tap(tester, '导入 waifu.md');
    await tap(tester, '取消');
    expect(draft(tester), edited);
    await tap(tester, '导入 waifu.md');
    await tap(tester, '替换草稿');
    expect(draft(tester), document.substring(1));
    expect(pv.waifuStore.readDocument('ox'), template);
    await tester.tap(find.bySemanticsLabel('预览当前草稿').first);
    await tester.pumpAndSettle();
    expect(find.text('当前草稿 · 按行切分'), findsOneWidget);
    await tester.enterText(editor('待切回复'), '第一句。第二句。');
    await tester.pump();
    final generate = find.text('生成预览');
    await tester.ensureVisible(generate);
    await tester.runAsync(() => tester.tap(generate));
    await waitFor(
      tester,
      () => find.textContaining('本次共 2 段').evaluate().isNotEmpty,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.enterText(editor(), '${draft(tester)}\n新增备注');
    final expected = '$document\r\n新增备注';
    await tap(tester, '导出 waifu.md');
    await tap(tester, '已保存版本');
    expect(exports.single, utf8.encode(template));
    allowSave = false;
    await tap(tester, '导出 waifu.md');
    await tap(tester, '当前草稿');
    expect(exports, hasLength(1));
    allowSave = true;
    await tap(tester, '导出 waifu.md');
    await tap(tester, '当前草稿');
    expect(exports.last, utf8.encode(expected));
    expect(pv.waifuStore.readDocument('ox'), template);
    await tap(tester, '保存');
    expect(pv.waifuStore.readDocument('ox'), expected);
    expect(pv.waifuStore.readDocument('another'), otherDocument);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, '切句规则');
    await tap(tester, '编辑 waifu.md');
    expect(draft(tester), expected.substring(1));
    await tap(tester, '导出 waifu.md');
    expect(exports.last, utf8.encode(expected));
  });

  testWidgets('拒绝二进制、非 UTF-8、错误规则和超限原件，草稿与现有文件完整', (tester) async {
    final pv = OxAppProviders();
    addTearDown(pv.dispose);
    Map<String, Object>? incoming;
    picker(tester, TargetPlatform.android, (call) async => incoming);
    await showAgent(tester, pv, 'ox');
    const original = '# 修改中\n$template';
    await tester.enterText(editor(), original);
    final bytes = utf8.encode(template).length;
    for (final (data, error) in [
      (
        {
          'name': 'raw.md',
          'bytes': Uint8List.fromList([0xff]),
        },
        '请选择 UTF-8',
      ),
      (file('a\u0000b'), '二进制'),
      ({'name': 'rule.txt', 'bytes': utf8.encode(template)}, '请选择 Markdown'),
      (file(template.replaceAll('"inherit"', '"invalid"')), 'mode'),
      (
        file('\uFEFF$template${'a' * (OxReplyRules.maxBytes - bytes - 2)}'),
        '32 KB',
      ),
    ]) {
      incoming = data;
      await tap(tester, '导入 waifu.md');
      expect(find.textContaining(error).first, findsOneWidget);
      expect(draft(tester), original);
      expect(pv.waifuStore.readDocument('ox'), isNull);
    }
  });

  testWidgets('选择器返回时所属 Agent 已切换，丢弃迟到结果', (tester) async {
    final pv = OxAppProviders()
      ..upsertAgent(const OxAgentSummary(id: 'other', name: '另一位'));
    addTearDown(pv.dispose);
    pv.waifuStore.save('other', otherDocument, previous: null);
    var result = Completer<Object?>();
    picker(tester, TargetPlatform.android, (call) => result.future);
    await showAgent(tester, pv, 'ox');
    await tap(tester, '导入 waifu.md');
    pv.setAgent('other');
    pv.setAgent('ox');
    result.complete(file(document));
    await tester.pumpAndSettle();
    expect(draft(tester), template);
    result = Completer<Object?>();
    await tap(tester, '导入 waifu.md');
    await showAgent(tester, pv, 'other');
    result.complete(file(document));
    await tester.pumpAndSettle();
    expect(draft(tester), otherDocument);
    expect(pv.waifuStore.readDocument('ox'), isNull);
    expect(pv.waifuStore.readDocument('other'), otherDocument);
  });

  testWidgets('Linux 打开 Markdown 并通过系统保存路径写出一致的 UTF-8 原文', (tester) async {
    final dir = Directory.systemTemp.createTempSync('ox-waifu-documents-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final input = File('${dir.path}/notes.markdown')
      ..writeAsBytesSync(utf8.encode(document));
    final output = File('${dir.path}/export.md');
    final pv = OxAppProviders();
    addTearDown(pv.dispose);
    picker(tester, TargetPlatform.linux, (call) async {
      switch (call.method) {
        case 'pickFiles':
          expect(call.arguments['extensions'], ['md', 'markdown']);
          expect(call.arguments['allowMultiple'], isFalse);
          return [input.path];
        case 'saveFile':
          expect(call.arguments['suggestedName'], 'waifu.md');
          return output.path;
        case 'commitPreparedFile':
          File(call.arguments['stagedPath'] as String)
              .renameSync(call.arguments['path'] as String);
          return null;
      }
      throw UnsupportedError(call.method);
    });
    await showAgent(tester, pv, 'ox');
    Future<void> invoke(String label) async {
      final item = find.text(label);
      await tester.ensureVisible(item);
      await tester.runAsync(() => tester.tap(item));
    }

    await invoke('导入 waifu.md');
    await waitFor(tester, () => draft(tester) == document.substring(1));
    await invoke('导出 waifu.md');
    await waitFor(tester, output.existsSync);
    expect(output.readAsBytesSync(), input.readAsBytesSync());
    expect(pv.waifuStore.readDocument('ox'), isNull);
  });
}
