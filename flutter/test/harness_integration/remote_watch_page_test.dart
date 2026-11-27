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
