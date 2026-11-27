import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/features/cross_platform/remote_watch_sheet.dart';
import 'package:orionekox/features/cross_platform/remote_watch_reader.dart';
import 'package:orionekox/features/cross_platform/remote_watch_reading.dart';

void main() {
  testWidgets('接收端明确选择本机远端 Agent，变更连接后重选，打开界面不读取剪贴板', (tester) async {
    final pv = OxAppProviders();
    addTearDown(pv.dispose);
    final calls = <String>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      calls.add(call.method);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    pv.upsertAgent(
      const OxAgentSummary(
        id: 'container',
        name: '设备内的容器',
        harness: 'claude',
        harnessEndpoint: oxContainerHarnessEndpoint,
      ),
    );
    await tester.pumpWidget(
      OxThemeScope(
        tokens: OxThemes.paperInk,
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: OxRemoteWatchSheet(providers: pv),
            ),
          ),
        ),
      ),
    );
    expect(find.textContaining('请先在 Agent'), findsOneWidget);
    const owner = OxAgentSummary(
      id: 'selected',
      name: '书房主机',
      harness: 'claude',
      harnessEndpoint: 'http://127.0.0.1:4321',
      harnessToken: 'local-fixture',
    );
    pv.upsertAgent(owner);
    await tester.pumpAndSettle();
    expect(find.text('设备内的容器'), findsNothing);
    OxButton start() => tester.widget(find.widgetWithText(OxButton, '开始观看'));
    expect(start().onPressed, isNull);
    await tester.enterText(find.byType(EditableText), 'ABCDEFG');
    expect(start().onPressed, isNull);
    await tester.tap(find.text('书房主机'));
    await tester.pumpAndSettle();
    expect(start().onPressed, isNotNull);
    await tester.tap(find.text('开始观看'));
    await tester.pumpAndSettle();
    expect(find.textContaining('请输入 12 位观看码'), findsOneWidget);
    pv.upsertAgent(owner.copyWith(harnessToken: 'replacement'));
    await tester.pumpAndSettle();
    expect(start().onPressed, isNull);
    expect(find.textContaining('请重新选择远端 Agent'), findsOneWidget);
    expect(calls, isNot(contains('Clipboard.getData')));
  });

  testWidgets('结束后可将最终正文单独保存，取消后能重新选择文件', (tester) async {
    final reader = _ReadingFixture();
    addTearDown(reader.dispose);
    final replies = <Completer<bool>>[];
    final writes = <Map<Object?, Object?>>[];
    const picker = MethodChannel('orionekox/file_picker');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(picker, (call) async {
      expect(call.method, 'saveWorkspaceText');
      writes.add(call.arguments as Map<Object?, Object?>);
      final reply = Completer<bool>();
      replies.add(reply);
      return reply.future;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(picker, null));
    await tester.pumpWidget(OxThemeScope(
      tokens: OxThemes.paperInk,
      child: MaterialApp(home: Scaffold(body: OxRemoteWatchReading(
        reader: reader, owner: '主机', onExit: () {},
      ))),
    ));
    expect(find.text('导出正文'), findsNothing);
    const text = '# 笔记\n\n茶与 café 🍵\n';
    reader.completed = true;
    reader.replace(text);
    await tester.pump();
    expect(writes, isEmpty);
    final button = find.widgetWithText(OxButton, '导出正文');
    await tester.tap(button);
    await tester.pump();
    expect(tester.widget<OxButton>(button).onPressed, isNull);
    expect(utf8.decode(writes.single['bytes'] as List<int>), text);
    expect(writes.single['name'], endsWith('.md'));
    replies.single.complete(false);
    await tester.pumpAndSettle();
    expect(find.text('正文已导出'), findsNothing);
    await tester.tap(button);
    await tester.pump();
    replies.last.complete(true);
    await tester.pump();
    expect(writes, hasLength(2));
    expect(find.text('正文已导出'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('停在末尾时跟随输出，上翻后可以自行回到最新', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 600);
    addTearDown(tester.view.reset);
    final reader = _ReadingFixture();
    addTearDown(reader.dispose);
    await tester.pumpWidget(OxThemeScope(
      tokens: OxThemes.paperInk,
      child: MaterialApp(home: Scaffold(body: OxRemoteWatchReading(
        reader: reader, owner: '主机', onExit: () {},
      ))),
    ));
    final field = tester.widget<TextField>(find.byType(TextField));
    final scroll = field.scrollController!;
    scroll.jumpTo(scroll.position.maxScrollExtent);
    final initialEnd = scroll.offset;
    reader.replace('${reader.answer}\n${'下一行\n' * 60}');
    await tester.pumpAndSettle();
    expect(scroll.offset, greaterThan(initialEnd));
    expect(scroll.position.extentAfter, 0);
    expect(find.text('回到最新'), findsNothing);
    scroll.jumpTo(80);
    reader.append();
    await tester.pumpAndSettle();
    expect(scroll.offset, 80);
    await tester.tap(find.text('回到最新'));
    await tester.pumpAndSettle();
    expect(scroll.position.extentAfter, 0);
    expect(find.text('回到最新'), findsNothing);
    reader.append();
    await tester.pumpAndSettle();
    expect(scroll.position.extentAfter, 0);
    reader.replace('一行文字');
    await tester.pumpAndSettle();
    field.controller!.selection = const TextSelection(baseOffset: 0, extentOffset: 2);
    reader.append();
    await tester.pumpAndSettle();
    expect(find.text('回到最新'), findsNothing);
    expect(field.controller!.selection.textInside(reader.answer), '一行');
  });

  testWidgets('长回复在新事件到达时保留阅读位置和选区', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 600);
    addTearDown(tester.view.reset);

    final reader = _ReadingFixture();
    addTearDown(reader.dispose);
    await tester.pumpWidget(
      OxThemeScope(
        tokens: OxThemes.paperInk,
        child: MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(16),
              child: OxRemoteWatchReading(
                reader: reader,
                owner: '主机',
                onExit: () {},
              ),
            ),
          ),
        ),
      ),
    );
    final field = tester.widget<TextField>(find.byType(TextField));
    final controller = field.controller!;
    const selection = TextSelection(baseOffset: 120, extentOffset: 130);
    controller.selection = selection;
    field.scrollController!.jumpTo(120);
    reader.append();
    await tester.pump();
    expect(controller.selection, selection);
    expect(field.scrollController!.offset, 120);
    expect(find.text('完成 · lookup'), findsOneWidget);
    expect(find.text('继续连接').hitTestable(), findsOneWidget);
    expect(find.text('退出观看').hitTestable(), findsOneWidget);
    await tester.tap(find.text('公开思考'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(2));
    expect(controller.selection, selection);
    reader.replace('最终正文');
    await tester.pump();
    expect(controller.text, '最终正文');
    expect(controller.selection, const TextSelection.collapsed(offset: 4));
    expect(tester.takeException(), isNull);
  });
}

class _ReadingFixture extends OxRemoteWatchReader {
  _ReadingFixture()
    : super(
        OxHarnessService(),
        const OxHarnessConnectionConfig(
          harness: 'codex',
          endpoint: 'http://localhost',
        ),
        'ABCDEFGH2345',
      ) {
    activities.add('调用 · lookup');
  }

  String _reply = List.filled(120, '这是原来的回复段落。').join('\n');
  @override
  String get answer => _reply;
  @override
  bool get hasThinking => true;
  @override
  String get thinking => '公开思考的原文';

  void append() {
    _reply += '\n追加的内容';
    activities.add('完成 · lookup');
    canRetry = true;
    notifyListeners();
  }

  void replace(String value) {
    _reply = value;
    notifyListeners();
  }
}
