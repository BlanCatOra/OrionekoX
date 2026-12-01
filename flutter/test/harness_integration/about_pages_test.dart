import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/settings/ox_app_version.dart';
import 'package:orionekox/core/services/settings/ox_release_check.dart';
import 'package:orionekox/core/services/settings/ox_diagnostics_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/about/feedback_logs_page.dart';
import 'package:orionekox/features/about/update_check_page.dart';

void main() {
  late Directory dir;
  late OxAppProviders providers;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('about_');
    providers = OxAppProviders(
      persistence: OxPersistenceService(filePath: '${dir.path}/state.json'),
    );
  });

  tearDown(() async {
    providers.dispose();
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  Future<void> pump(WidgetTester tester, Widget page) async {
    await tester.pumpWidget(
      MaterialApp(
        home: OxThemeHost(
          controller: providers.themeController,
          child: Builder(builder: (context) => page),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 200));
  }

  group('版本常量', () {
    test('与 pubspec 一致', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final version = RegExp(r'^version:\s*([^\s+]+)', multiLine: true)
          .firstMatch(pubspec)
          ?.group(1);
      expect(version, isNotNull);
      expect(oxAndroidVersion, version);
      expect(oxAppVersionLabel, 'v$oxAppVersion');
    });

    test('诊断服务注入真实版本', () {
      expect(providers.diagnosticsService.appVersion, oxAppVersion);
    });
  });

  group('检查更新页', () {
    testWidgets('显示真实版本而非写死值', (tester) async {
      await pump(tester, const UpdateCheckPage());
      expect(find.textContaining(oxAppVersionLabel), findsWidgets);
      // 旧的写死版本不能出现。
      expect(find.textContaining('v0.9.4'), findsNothing);
    });

    testWidgets('用户发起检查后显示结果，可在发布页打开新版本', (tester) async {
      final pending = Completer<OxPublishedVersion?>();
      await pump(tester, UpdateCheckPage(check: () => pending.future));
      expect(find.text('所有版本'), findsOneWidget);
      await tester.tap(find.text('立即检查'));
      await tester.pump();
      expect(find.text('检查中…'), findsOneWidget);
      pending.complete(const OxPublishedVersion('desktop-v99.0.0', '99.0.0'));
      await tester.pumpAndSettle();
      expect(find.text('可更新至 v99.0.0'), findsOneWidget);
      expect(find.text('查看新版'), findsOneWidget);
    });

    testWidgets('查询失败后可重试并打开发布页', (tester) async {
      var attempts = 0;
      await pump(tester, UpdateCheckPage(check: () async {
        if (attempts++ == 0) throw const HttpException('unavailable');
        return OxPublishedVersion('v$oxAppVersion', oxAppVersion);
      }));
      await tester.tap(find.text('立即检查'));
      await tester.pumpAndSettle();
      expect(find.text('暂时无法读取发布列表'), findsOneWidget);
      await tester.tap(find.text('立即检查'));
      await tester.pumpAndSettle();
      expect(find.text('当前已是最新版本'), findsOneWidget);
    });


  });

  group('反馈与日志页', () {
    testWidgets('未传 providers 时禁用并说明', (tester) async {
      await pump(tester, const FeedbackLogsPage());
      expect(find.textContaining('未接入诊断服务'), findsOneWidget);
      final button = tester.widget<OxButton>(
        find.widgetWithText(OxButton, '打包脱敏日志并反馈'),
      );
      expect(button.onPressed, isNull);
    });

    testWidgets('点击后生成真实诊断报告', (tester) async {
      await pump(
        tester,
        FeedbackLogsPage(
          providers: providers,
          runDiagnostics: () async => const <OxDiagnosticItem>[
            OxDiagnosticItem(
              id: 'version',
              title: '应用版本',
              detail: '2.7.0',
              status: OxDiagnosticStatus.ok,
            ),
          ],
        ),
      );
      await tester.tap(find.text('打包脱敏日志并反馈'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('脱敏报告'), findsOneWidget);
      expect(find.textContaining('诊断结果'), findsOneWidget);
      expect(find.textContaining('不含对话内容与密钥'), findsOneWidget);
      // 不能假装已发送。
      expect(find.textContaining('已发送'), findsNothing);
    });

    testWidgets('问题描述进入报告', (tester) async {
      await pump(
        tester,
        FeedbackLogsPage(
          providers: providers,
          runDiagnostics: () async => const <OxDiagnosticItem>[],
        ),
      );
      await tester.enterText(find.byType(TextField).first, '打开设置页白屏');
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('打包脱敏日志并反馈'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('打开设置页白屏'), findsWidgets);
    });
  });
}
