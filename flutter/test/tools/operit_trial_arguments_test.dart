import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/features/tools/tool_execution_chain_page.dart';

void main() {
  testWidgets('从工具库查参数并修正输入，只有有效参数会提交给执行器', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(380, 780);
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('ox-operit-arguments-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final app = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    );
    addTearDown(app.dispose);
    final file = File('${dir.path}/pages.js')
      ..writeAsStringSync('''
/* METADATA
{"name":"pages","display_name":"页码工具","tools":[{"name":"doublePages","parameters":[{"name":"pages","type":"integer","required":true,"description":{"values":{"zh":"原稿页数"}}}]}]}
*/
exports.doublePages = ({pages}) => pages * 2;
''');
    await tester.runAsync(() async {
      final store = app.operitChatTools!.store;
      final draft = await store.prepare(
        OxPickedFile(
          path: file.path,
          name: 'pages.js',
          sizeBytes: file.lengthSync(),
        ),
      );
      await app.installOperitPackage(draft);
    });
    const channel = MethodChannel('orionekox/operit_script');
    final calls = <Object?>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'run');
      expect(call.arguments['tool'], 'doublePages');
      calls.add(jsonDecode(call.arguments['arguments'] as String));
      return '12';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Future<void> tap(String label) async {
      final target = find.text(label).last;
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Future<void> waitFor(String label) async {
      for (var i = 0; i < 80 && find.text(label).evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 8)),
        );
        await tester.pump(const Duration(milliseconds: 20));
      }
      expect(find.text(label), findsOneWidget);
    }

    await tester.pumpWidget(
      MaterialApp(home: ToolExecutionChainPage(providers: app)),
    );
    await tester.pumpAndSettle();
    await tap('MCP 与技能');
    await waitFor('页码工具');
    await tap('页码工具');
    await tap('试运行');
    await tap('参数说明（1）');
    expect(find.text('pages · integer · 必填'), findsOneWidget);
    expect(find.text('原稿页数'), findsOneWidget);
    await tap('运行');
    expect(find.text('缺少参数：pages'), findsOneWidget);

    final field = find.byType(EditableText).last;
    await tester.enterText(field, '{\n"pages":}');
    await tap('运行');
    expect(find.textContaining('JSON 第 2 行'), findsOneWidget);
    expect(tester.widget<EditableText>(field).controller.text, '{\n"pages":}');
    await tester.enterText(field, '{"pages":"6"}');
    await tap('运行');
    expect(find.text('参数「pages」需要整数'), findsOneWidget);
    expect(calls, isEmpty);
    await tap('取消');
    expect(calls, isEmpty);
    await tap('试运行');
    expect(tester.widget<EditableText>(field).controller.text, '{}');
    await tester.enterText(field, '{"pages":6}');
    await tap('运行');
    await waitFor('工具结果');
    expect(find.text('12'), findsOneWidget);
    expect(calls, [
      {'pages': 6},
    ]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
