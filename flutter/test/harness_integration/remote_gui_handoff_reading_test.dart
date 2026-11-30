import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/cross_platform/remote_gui_handoff_sheet.dart';
import 'package:ox_chat/ox_chat.dart';

const _shareId = 'oxg_1234567890abcdef1234567890abcdef';
const _shareTitle = '行程草案';
const _report = '''
## 资料核对

| 项目 | 结果 |
| --- | --- |
| 集合时间 | 已确认 |

```unrecognized-language-label-for-example
final minutes = 10;
final hours = 2;
final seconds = 30;
```

[参考地址](https://example.invalid/guide)
![参考图片](https://example.invalid/route.png)
''';

class _ReadingService extends OxHarnessService {
  final finished = Completer<String>();
  late void Function(String) emitText;
  late OxHarnessCall request;

  @override
  Future<List<OxGuiShare>> listGuiShares(
    OxHarnessConnectionConfig config, {
    required OxHarnessCall call,
  }) async => [
    OxGuiShare(
      id: _shareId,
      title: _shareTitle,
      harness: 'codex',
      model: 'fixture',
      receipt: 'R' * 43,
      after: 0,
      expiresIn: 600,
    ),
  ];

  @override
  Future<OxGuiHistoryPage> readGuiHistory(
    OxHarnessConnectionConfig config,
    OxGuiShare share, {
    required int after,
    required OxHarnessCall call,
  }) async => const OxGuiHistoryPage(
    after: 0,
    nextAfter: 0,
    retainedAfter: 0,
    hasMore: false,
    turns: [],
  );

  @override
  Future<String> continueGuiShare(
    OxHarnessConnectionConfig config,
    OxGuiShare share, {
    required int after,
    required String turnId,
    required String text,
    required OxHarnessCall call,
    required void Function(String) onText,
    void Function(OxHarnessEvent)? onEvent,
    OxHarnessAttachment? attachment,
  }) {
    request = call;
    emitText = onText;
    return finished.future;
  }
}

void main() {
  testWidgets('窄屏共享正文可复制代码和表格，选区暂停跟随，退出后清除正文', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 720);
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.textScaleFactorTestValue = 2;
    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    addTearDown(tester.view.reset);
    addTearDown(dispatcher.clearTextScaleFactorTestValue);
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    final service = _ReadingService();
    final providers = OxAppProviders(harnessService: service)
      ..upsertAgent(
        OxAgentSummary(
          id: 'reader',
          name: '行程助手',
          harness: 'codex',
          harnessEndpoint: 'http://example.invalid/project',
          harnessToken: 'oxdt_${'A' * 43}',
        ),
      );
    addTearDown(providers.dispose);
    final messenger = tester.binding.defaultBinaryMessenger;
    String? copied;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      OxThemeScope(
        tokens: OxThemes.paperInk,
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => OxRemoteGuiHandoffSheet.show(
                  context,
                  providers,
                  agentId: 'reader',
                  shareId: _shareId,
                ),
                child: const Text('打开共享聊天'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开共享聊天'));
    await tester.pumpAndSettle();
    expect(find.text(_shareTitle), findsOneWidget);
    const prompt = '**请核对行程**';
    final composer = find.descendant(
      of: find.byType(OxTextField),
      matching: find.byType(EditableText),
    );
    await tester.ensureVisible(composer);
    await tester.enterText(composer, prompt);
    await tester.pump();
    final send = find.byWidgetPredicate(
      (widget) => widget is OxIconButton && widget.semanticLabel == '发送',
    );
    await tester.ensureVisible(send);
    await tester.tap(send);
    await tester.pumpAndSettle();
    const introduction = '正在核对桌面的日程。';
    service.emitText(introduction);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp(introduction)), findsWidgets);
    service.emitText('\n\n$_report');
    await tester.pumpAndSettle();

    final reply = find.byType(OxEditorialMarkdown);
    final markdown = tester.widget<OxEditorialMarkdown>(reply);
    expect(markdown.text, '$introduction\n\n$_report');
    expect(markdown.onTapLink, isNull);
    expect(find.text(prompt), findsOneWidget);
    expect(find.text('资料核对'), findsOneWidget);
    expect(
      find.descendant(of: reply, matching: find.byType(Table)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: reply, matching: find.byType(Image)),
      findsNothing,
    );
    expect(find.text('打开全文'), findsNothing);
    final reference = find.textContaining('参考地址');
    expect(tester.getSemantics(reference).flagsCollection.isLink, isFalse);

    final timeline = tester.widget<ListView>(
      find.byKey(const ValueKey(_shareId)),
    );
    final position = timeline.controller!.position;
    expect(position.extentAfter, lessThan(2));
    final selection = find.ancestor(
      of: reply,
      matching: find.byType(SelectionArea),
    );
    final region = tester.state<SelectionAreaState>(selection).selectableRegion;
    region.selectAll();
    await tester.pump();
    final readingOffset = position.pixels;
    service.emitText('\n${List.filled(24, '继续核对后续资料。').join('\n\n')}');
    await tester.pumpAndSettle();
    expect(position.pixels, closeTo(readingOffset, 1));
    expect(position.extentAfter, greaterThan(100));
    expect(
      tester.state<SelectionAreaState>(selection).selectableRegion,
      same(region),
    );
    final toolbar = tester.widget<SelectionArea>(selection).contextMenuBuilder!(
      region.context,
      region,
    ) as AdaptiveTextSelectionToolbar;
    expect(toolbar.buttonItems!.map((item) => item.kind), [
      ContextMenuButtonKind.copy,
      ContextMenuButtonKind.selectAll,
    ]);
    toolbar.buttonItems!
        .firstWhere((item) => item.kind == ContextMenuButtonKind.copy)
        .onPressed!();
    await tester.pump();
    expect(copied, allOf(contains('集合时间'), contains('final minutes = 10;')));

    final latest = find.text('回到最新');
    await tester.tap(latest);
    await tester.pumpAndSettle();
    expect(position.extentAfter, lessThan(2));
    await tester.tap(find.bySemanticsLabel('关闭面板'));
    await tester.pumpAndSettle();
    expect(service.request.isCancelled, isTrue);
    service.emitText('迟到正文');
    service.finished.complete('迟到正文');
    await tester.pumpAndSettle();
    expect(find.textContaining('迟到正文'), findsNothing);
    expect(reply, findsNothing);
    expect(tester.takeException(), isNull);
  });
}
