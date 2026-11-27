import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/widgets/ox_button.dart';
import 'package:orionekox/features/cross_platform/remote_watch_sheet.dart';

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
}
