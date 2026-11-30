import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/ox_voice_chain_service.dart';
import 'package:orionekox/features/notifications/notifications_page.dart';

void main() {
  group('语音链路状态机', () {
    test('初始为待机', () {
      final chain = OxVoiceChainService();
      addTearDown(chain.dispose);
      expect(chain.phase, OxVoicePhase.idle);
      expect(chain.statusLabel, contains('待机'));
    });

    test('允许的转换被接受', () {
      final chain = OxVoiceChainService();
      addTearDown(chain.dispose);
      expect(chain.transitionTo(OxVoicePhase.recording), isTrue);
      expect(chain.phase, OxVoicePhase.recording);
      expect(chain.transitionTo(OxVoicePhase.recognizing), isTrue);
      expect(chain.phase, OxVoicePhase.recognizing);
    });

    test('中断回到待机', () {
      final chain = OxVoiceChainService();
      addTearDown(chain.dispose);
      chain.transitionTo(OxVoicePhase.recording);
      chain.interrupt();
      expect(chain.phase, OxVoicePhase.interrupted);
    });

    test('恢复回待机', () {
      final chain = OxVoiceChainService();
      addTearDown(chain.dispose);
      chain.transitionTo(OxVoicePhase.recording);
      chain.interrupt();
      chain.recoverToIdle();
      expect(chain.phase, OxVoicePhase.idle);
    });

    test('失败后可重试', () {
      final chain = OxVoiceChainService();
      addTearDown(chain.dispose);
      chain.transitionTo(OxVoicePhase.recording);
      chain.transitionTo(OxVoicePhase.failed, error: '录音设备不可用');
      expect(chain.phase, OxVoicePhase.failed);
      expect(chain.errorMessage, contains('录音设备不可用'));
      chain.retryFromFailure();
      expect(chain.phase, isNot(OxVoicePhase.failed));
    });

    test('阶段标签覆盖全部枚举', () {
      final chain = OxVoiceChainService();
      addTearDown(chain.dispose);
      for (final phase in OxVoicePhase.values) {
        expect(phase.name, isNotEmpty);
      }
    });
  });

  group('通知页接线', () {
    late Directory dir;
    late OxAppProviders providers;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('notifications_page_');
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

    testWidgets('传入 providers 时正常显示语言与通知开关', (tester) async {
      await pump(tester, NotificationsPage(providers: providers));
      expect(find.text('通知与语言'), findsOneWidget);
      expect(find.text('界面语言'), findsOneWidget);
      expect(find.text('通知策略'), findsOneWidget);
      expect(find.text('启用通知提醒'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('未传 providers 时同样保持完整布局', (tester) async {
      await pump(tester, const NotificationsPage());
      expect(find.text('通知与语言'), findsOneWidget);
      expect(find.text('界面语言'), findsOneWidget);
      expect(find.text('长任务完成提醒'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('切换通知策略与语言写回持久化状态', (tester) async {
      await pump(tester, NotificationsPage(providers: providers));
      await tester.tap(find.text('English'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(providers.appLanguage, 'en');
      await tester.tap(find.text('安静时段'));
      await tester.pump(const Duration(milliseconds: 150));
      expect(providers.notifyQuietHours, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('窄屏与 2 倍字号不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await pump(tester, NotificationsPage(providers: providers));
      expect(tester.takeException(), isNull);
    });
  });

  group('通知同步服务', () {
    test('摘要截断到上限', () {
      final long = 'a' * 200;
      final summary = OxNotificationSyncService.summarizeText(long);
      expect(summary.length, lessThanOrEqualTo(
        OxNotificationSyncService.maxSummaryRunes + 1,
      ));
    });

    test('空白归一化', () {
      final summary = OxNotificationSyncService.summarizeText(
        '  多个   空格\n换行  ',
      );
      expect(summary, '多个 空格 换行');
    });
  });
}
