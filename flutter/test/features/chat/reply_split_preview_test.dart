import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_text_field.dart';
import 'package:orionekox/features/agent/waifu_rules_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';

String _rules(String mode) =>
    '```ox-waifu\n${jsonEncode({'version': 1, 'mode': mode, 'punctuation': 'preserve', 'timing': 'typing', 'typing_ms_per_char': 10, 'min_delay_ms': 0, 'max_segments': 2})}\n```';

Widget _page(OxAppProviders app) => OxMotionScope(
  config: const OxMotionConfig(reduceMotion: true),
  child: OxThemeScope(
    tokens: OxThemes.paperInk,
    child: MaterialApp(
      home: WaifuRulesPage(providers: app, agent: app.resolveAgent('ox')),
    ),
  ),
);

Finder _field(String name) => find.descendant(
  of: find.widgetWithText(OxTextField, name),
  matching: find.byType(EditableText),
);

Future<void> _openPreview(WidgetTester tester) async {
  final open = find.bySemanticsLabel('预览当前草稿').first;
  await tester.ensureVisible(open);
  await tester.tap(open);
  await tester.pumpAndSettle();
}

Future<void> _openDocument(WidgetTester tester) async {
  final button = find.text('编辑规则');
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> _generate(WidgetTester tester, String heading) async {
  await tester.pump();
  final button = find.text('生成预览');
  await tester.ensureVisible(button);
  expect(
    tester.widget<OxButton>(find.widgetWithText(OxButton, '生成预览')).onPressed,
    isNotNull,
  );
  await tester.runAsync(() => tester.tap(button));
  for (var i = 0; i < 100 && find.text(heading).evaluate().isEmpty; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  expect(find.text(heading), findsOneWidget);
}

void main() {
  testWidgets('逐句节奏可预览、调整和保存，错误间隔不改动文档', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final folder = Directory.systemTemp.createTempSync('live-rules-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final app = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${folder.path}/ox.json'),
    )..updateReplyMode(OxReplyMode.short);
    addTearDown(app.dispose);
    final before = app.waifuStore.read('ox');
    await tester.pumpWidget(_page(app));
    Future<void> tap(String text) async {
      final button = find.text(text).last;
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
    }
    await tap('切句设置');
    expect(find.text('边生成边显示'), findsOneWidget);
    expect(find.textContaining('间隔 ').evaluate(), isNotEmpty);
    await tap('从容');
    await tap('间隔与段数');
    await tester.enterText(_field('最长间隔（ms）'), '5');
    await tap('应用');
    expect(find.textContaining('有效间隔范围'), findsOneWidget);
    expect(app.waifuStore.read('ox'), before);
    await tap('自然');
    await tap('应用');
    expect(app.waifuStore.read('ox'), before);
    await tap('保存');
    final toast = tester.widget<SnackBar>(find.byType(SnackBar));
    expect(toast.backgroundColor, OxThemes.paperInk.colors.surfaceElevated);
    final saved = app.waifuStore.resolve('ox', app.replyMode);
    expect(saved.live, isTrue);
    expect(saved.minMs, 250);
    expect(saved.maxMs, 3000);
  });

  testWidgets('当前草稿继承全局模式并使用自己的时长，保留试写文本且不写入配置或会话', (tester) async {
    tester.view.physicalSize = const Size(375, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final folder = Directory.systemTemp.createTempSync('ox-rule-preview-');
    addTearDown(() => folder.deleteSync(recursive: true));
    final state = File('${folder.path}/ox.json');
    final store = OxPersistenceService(filePath: state.path);
    final app = OxAppProviders(persistence: store)
      ..updateReplyMode(OxReplyMode.longform);
    final original = _rules('off');
    app.waifuStore.save('ox', original, previous: null);
    final chat = OxChatRuntimeController(
      appProviders: app,
      persistence: store,
      seedInitialDemo: false,
      resumeHarness: false,
    );
    addTearDown(app.dispose);
    addTearDown(chat.dispose);
    chat.saveDraft('未发送的会话草稿');
    chat.flushDraftNow();
    final saved = state.readAsBytesSync();
    final session = chat.activeSessionId;
    await tester.pumpWidget(_page(app));
    await _openDocument(tester);
    await tester.enterText(_field('waifu.md'), _rules('inherit'));
    await _openPreview(tester);
    expect(find.text('当前草稿 · 按行切分'), findsOneWidget);
    expect(
      tester.widget<OxButton>(find.widgetWithText(OxButton, '生成预览')).onPressed,
      isNull,
    );
    const text = '甲。😀！尾。';
    await tester.enterText(_field('待切回复'), text);
    await _generate(tester, '本次共 2 段 · 从回复完成时起算');
    expect(find.text('第 1 段 · +0 毫秒'), findsOneWidget);
    expect(find.text('第 2 段 · +40 毫秒'), findsOneWidget);
    expect(
      tester
          .widgetList<SelectableText>(find.byType(SelectableText))
          .map((w) => w.data),
      ['甲。', '😀！尾。'],
    );

    const jsonReply = '{"答":"甲。乙。"}';
    await tester.enterText(_field('待切回复'), jsonReply);
    await tester.pump();
    expect(find.textContaining('本次共'), findsNothing);
    await _generate(tester, '整段显示');
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      jsonReply,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(
      tester.widget<EditableText>(_field('waifu.md')).controller.text,
      _rules('inherit'),
    );

    await tester.enterText(_field('waifu.md'), _rules('off'));
    await _openPreview(tester);
    expect(
      tester.widget<EditableText>(_field('待切回复')).controller.text,
      jsonReply,
    );
    expect(find.text('当前草稿 · 关闭'), findsOneWidget);
    await tester.enterText(_field('待切回复'), text);
    await _generate(tester, '整段显示');
    expect(
      tester.widget<SelectableText>(find.byType(SelectableText)).data,
      text,
    );
    expect(chat.activeSessionId, session);
    expect(chat.currentDraft, '未发送的会话草稿');
    expect(chat.messages, isEmpty);
    expect(app.waifuStore.read('ox'), original);
    expect(state.readAsBytesSync(), saved);
  });

  testWidgets('无效草稿在编辑器定位原字段和 JSON 语法错误，修正即可预览', (tester) async {
    final app = OxAppProviders();
    addTearDown(app.dispose);
    await tester.pumpWidget(_page(app));
    await _openDocument(tester);
    const draft =
        '# 备注 🌿\r\n~~~ox-waifu\r\n{\r\n  "version": 1,\r\n  "max_segments": 0\r\n}\r\n~~~';
    final editor = _field('waifu.md');
    Future<void> check(String raw, String message, int offset) async {
      await tester.enterText(editor, raw);
      await _openPreview(tester);
      expect(find.textContaining(message), findsOneWidget);
      expect(find.text('切句预览'), findsNothing);
      final input = tester.widget<EditableText>(editor);
      expect(input.focusNode.hasFocus, isTrue);
      expect(input.controller.selection.baseOffset, offset);
      expect(input.controller.text, raw);
    }

    await check(
      draft,
      '第 5 行，第 3 列：max_segments',
      draft.indexOf('"max_segments"'),
    );
    final malformed = draft.replaceFirst(': 0', ': ]');
    await check(
      malformed,
      '第 5 行，第 19 列：围栏内容需要是有效的 JSON',
      malformed.indexOf(']'),
    );
    await tester.enterText(editor, draft.replaceFirst(': 0', ': 2'));
    await _openPreview(tester);
    expect(find.text('切句预览'), findsOneWidget);
    expect(app.waifuStore.read('ox'), isNull);
  });
}
