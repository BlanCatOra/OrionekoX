import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/phone_display/ox_phone_display_service.dart';
import 'package:orionekox/features/phone_display/ox_phone_display_page.dart';

void main() {
  testWidgets('副屏有键盘能力时显示入口，输入失败可保留草稿重试', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 760);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final semantics = tester.ensureSemantics();

    const channel = MethodChannel(OxPhoneDisplayService.channelName);
    const draft = 'Draft 42!';
    var enabled = false;
    var agentOwns = false;
    var hasFocusedInput = false;
    final writes = <Object?>[];
    final keyPresses = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'status':
          return {
            'supported': true,
            'connection': 'ready',
            'textInputAvailable': enabled,
            'session': {
              'id': 'sample-display',
              'displayId': 7,
              'width': 720,
              'height': 1280,
              'owner': agentOwns ? 'agent' : 'user',
              'controlEpoch': agentOwns ? 9 : 8,
              if (agentOwns) 'agentId': 'reader',
              'label': '绘图笔记',
            },
          };
        case 'capture':
          return null;
        case 'pressKey':
          keyPresses.add(call.arguments);
          return null;
        case 'typeText':
          if (!hasFocusedInput) {
            throw PlatformException(
              code: 'text_target_unavailable',
              message: '请先在副屏点选输入框。',
            );
          }
          writes.add(call.arguments);
          return null;
        default:
          fail('未预期的副屏调用 ${call.method}');
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final providers = OxAppProviders();
    addTearDown(providers.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: OxPhoneDisplayPage(providers: providers),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    final textAction = find.byTooltip('输入文字');
    final deleteKey = find.byTooltip('退格');
    expect(textAction, findsNothing);
    expect(deleteKey, findsNothing);
    enabled = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(writes, isEmpty);

    await tap(textAction);
    final field = find.byType(EditableText);
    await tester.enterText(field, draft);
    await tester.pumpAndSettle();
    await tap(find.text('输入'));
    expect(find.text('请先在副屏点选输入框。'), findsOneWidget);
    expect(tester.widget<EditableText>(field).controller.text, draft);
    await tap(find.bySemanticsLabel('关闭面板'));

    hasFocusedInput = true;
    await tap(textAction);
    expect(tester.widget<EditableText>(field).controller.text, draft);
    await tap(find.text('输入'));
    expect(find.text('输入到副屏'), findsNothing);
    expect(writes.single, {
      'sessionId': 'sample-display',
      'controlEpoch': 8,
      'text': draft,
    });
    await tap(textAction);
    expect(tester.widget<EditableText>(field).controller.text, isEmpty);
    await tap(find.bySemanticsLabel('关闭面板'));
    await tap(deleteKey);
    expect(keyPresses.single, {
      'sessionId': 'sample-display',
      'controlEpoch': 8,
      'key': 'backspace',
    });
    agentOwns = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(deleteKey, findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    semantics.dispose();
  });
}
