import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/features/data_security/android_permission_panel.dart';

void main() {
  testWidgets('无法弹出麦克风授权框时可选择稍后或打开系统设置', (tester) async {
    final app = OxAppProviders();
    addTearDown(app.dispose);
    const channel = MethodChannel('orionekox/lifecycle');
    final messenger = tester.binding.defaultBinaryMessenger;
    bool allowed = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'permissionState':
          return {'microphone': allowed};
        case 'requestDevicePermission':
          expect(call.arguments, 'microphone');
          throw PlatformException(code: 'permission_settings');
        case 'openPermissionSetting':
          expect(call.arguments, 'app');
          allowed = true;
          return true;
        default:
          throw MissingPluginException();
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(MaterialApp(
      home: OxThemeHost(controller: app.themeController, child: const Scaffold(
        body: SingleChildScrollView(child: OxAndroidPermissionPanel()),
      )),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('语音对话'), findsOneWidget);
    for (final label in ['稍后', '打开设置']) {
      await tester.tap(find.text('麦克风'));
      await tester.pumpAndSettle();
      expect(find.text('开启麦克风权限'), findsOneWidget);
      expect(allowed, isFalse);
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(allowed, isTrue);
    final row = find.byWidgetPredicate((w) => w is OxListTile && w.title == '麦克风');
    expect(tester.widget<OxListTile>(row).subtitle, '已授权');
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('Android 权限面板在未授权时展示各项功能说明与回复审批用途', (tester) async {
    final app = OxAppProviders();
    addTearDown(app.dispose);
    const channel = MethodChannel('orionekox/lifecycle');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'permissionState':
          return <String, Object?>{
            'microphone': false,
            'photos': false,
            'sharedStorage': false,
          };
        default:
          return null;
      }
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(MaterialApp(
      home: OxThemeHost(controller: app.themeController, child: const Scaffold(
        body: SingleChildScrollView(child: OxAndroidPermissionPanel()),
      )),
    ));
    await tester.pumpAndSettle();
    expect(find.text('回复与审批'), findsOneWidget);
    expect(find.text('语音对话 · 未授权'), findsOneWidget);
    expect(find.text('浏览相册 · 未授权'), findsOneWidget);
    expect(find.text('查找本机文件 · 未授权'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
