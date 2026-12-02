import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/services/harness/harness_desktop_host.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/main.dart';

class _DesktopProviders extends OxAppProviders {
  _DesktopProviders(this.desktopHarnessHost, {super.persistence});

  @override
  final OxDesktopHarnessHost desktopHarnessHost;
}

void main() {
  late Directory root, project;
  late OxDesktopHarnessHost host;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('ox-project-routes-');
    project = await Directory('${root.path}/project').create();
    host = OxDesktopHarnessHost(
      dataDirectory: Directory('${root.path}/service'),
      bridgePath: File('../tools/ox-harness-bridge.py').absolute.path,
      python: '/usr/bin/python3',
      environment: {'HOME': root.path},
    );
  });
  tearDown(() async {
    await host.close();
    await root.delete(recursive: true);
  });

  testWidgets(
    '桌面聊天菜单可保存项目路由并应用到新会话',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(480, 660);
      tester.platformDispatcher.textScaleFactorTestValue = 1.25;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const terminalEvents = MethodChannel('orionekox/terminal_events');
      messenger.setMockMethodCallHandler(terminalEvents, (_) async => null);
      addTearDown(
        () => messenger.setMockMethodCallHandler(terminalEvents, null),
      );

      final store = OxPersistenceService(
        filePath: '${root.path}/widget-chat.json',
      );
      store.saveSync({
        'onboardingCompleted': true,
        'activeChatSessionId': 'workbench',
        'chatSessions': [
          {'id': 'workbench', 'agentId': 'project', 'title': '工作台'},
        ],
      });
      final providers = _DesktopProviders(host, persistence: store)
        ..restoreFromDisk();
      providers.upsertAgent(
        OxAgentSummary(
          id: 'project',
          name: '项目助理',
          harness: 'claude',
          harnessEndpoint: oxDesktopHarnessEndpoint,
          harnessCwd: project.path,
        ),
      );
      providers.setAgent('project');
      final router = OxRouter();
      addTearDown(providers.dispose);
      addTearDown(router.dispose);

      await tester.pumpWidget(
        OxApp(persistence: store, providers: providers, router: router),
      );
      await tester.pumpAndSettle();
      final chat = tester
          .widget<ChatWorkbenchPage>(find.byType(ChatWorkbenchPage))
          .runtime!;
      Future<void> waitFor(bool Function() done) async {
        await tester.runAsync(() async {
          final deadline = DateTime.now().add(const Duration(seconds: 8));
          while (!done() && DateTime.now().isBefore(deadline)) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
            await tester.pump(const Duration(milliseconds: 20));
          }
        });
        expect(done(), isTrue);
        await tester.pumpAndSettle();
      }

      Future<void> menu(String label) async {
        await tester.tap(find.bySemanticsLabel('更多操作'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
      }

      await menu('管理项目路由');
      await waitFor(() => find.text('暂无项目路由').evaluate().isNotEmpty);
      await tester.tap(find.text('新增路由'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, '例如 review'), '审阅');
      await tester.enterText(
        find.widgetWithText(TextField, '留空使用 CLI 默认模型'),
        'review-model',
      );
      await tester.ensureVisible(find.byType(OxSwitch));
      await tester.tap(find.byType(OxSwitch));
      await tester.pump();
      final projectState = Directory('${host.dataDirectory.path}/hosts')
          .listSync()
          .single;
      final routesFile = File('${projectState.path}/project-routes.json');
      routesFile.writeAsStringSync('{invalid');
      await tester.tap(find.widgetWithText(OxButton, '保存'));
      await waitFor(
        () => find.text('无法访问项目路由，请检查本机存储与目录权限。').evaluate().isNotEmpty,
      );
      expect(find.text('审阅'), findsOneWidget);
      expect(find.text('review-model'), findsOneWidget);
      expect(tester.widget<OxSwitch>(find.byType(OxSwitch)).value, isTrue);
      routesFile.deleteSync();
      await tester.tap(find.widgetWithText(OxButton, '保存'));
      await waitFor(() => find.text('项目默认').evaluate().isNotEmpty);
      expect(find.text('审阅'), findsOneWidget);
      final menuPage = tester.element(find.text('审阅'));
      Navigator.of(menuPage).pop();
      await tester.pumpAndSettle();
      await menu('新对话');
      await waitFor(() => chat.activeSession.desktopProjectRoute?.name == '审阅');
      expect(chat.activeEffectiveModel, 'review-model');
      expect(chat.activeSession.agentId, 'project');

      await tester.runAsync(
        () => host.saveProjectRoute(
          project.path,
          const OxDesktopProjectRoute(name: 'write', backend: 'opencode'),
          makeDefault: true,
        ),
      );
      await menu('按项目路由新建');
      await waitFor(() => find.text('write').evaluate().isNotEmpty);
      final previous = chat.activeSessionId;
      await tester.tap(find.text('审阅'));
      await waitFor(() => chat.activeSessionId != previous);
      expect(chat.activeSession.desktopProjectRoute?.name, '审阅');
      expect(chat.activeEffectiveModel, 'review-model');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
    skip: !Platform.isLinux,
    variant: const TargetPlatformVariant({TargetPlatform.linux}),
  );
}
