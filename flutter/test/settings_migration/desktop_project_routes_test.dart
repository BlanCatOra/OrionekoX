import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/harness/harness_desktop_host.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/settings/desktop_project_routes_page.dart';
import 'package:orionekox/main.dart';

class _DesktopProviders extends OxAppProviders {
  _DesktopProviders(this.desktopHarnessHost, {super.persistence});

  @override
  final OxDesktopHarnessHost desktopHarnessHost;
}

class _LocalHttpOverrides extends HttpOverrides {}

void main() {
  late Directory root, project, configHome;
  late File claudeProfile;
  late OxDesktopHarnessHost host;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('ox-project-routes-');
    project = await Directory('${root.path}/project').create();
    configHome = await Directory('${root.path}/config').create();
    final claudeProfiles = await Directory(
      '${configHome.path}/orionekox/harness-profiles/claude',
    ).create(recursive: true);
    claudeProfile = await File('${claudeProfiles.path}/work.json')
        .writeAsString('{"env":{"FIXTURE_MODE":"work-settings"}}');
    final bin = await Directory('${root.path}/bin').create();
    final cli = await File('${bin.path}/claude')
        .writeAsString('''#!/usr/bin/python3
import json, sys
from pathlib import Path
if '--version' in sys.argv:
    print('1.2.3')
    sys.exit()
sid = sys.argv[sys.argv.index('--session-id') + 1]
settings = Path(sys.argv[sys.argv.index('--settings') + 1])
result = json.loads(settings.read_text())['env']['FIXTURE_MODE']
print(json.dumps({'type': 'system', 'subtype': 'init', 'session_id': sid}))
print(json.dumps({'type': 'result', 'session_id': sid, 'result': result, 'is_error': False}))
''');
    final chmod = await Process.run('/usr/bin/chmod', ['700', cli.path]);
    expect(chmod.exitCode, 0);
    host = OxDesktopHarnessHost(
      dataDirectory: Directory('${root.path}/service'),
      bridgePath: File('../tools/ox-harness-bridge.py').absolute.path,
      python: '/usr/bin/python3',
      environment: {
        'HOME': root.path,
        'XDG_CONFIG_HOME': configHome.path,
        'CODEX_HOME': '${root.path}/codex',
        'CLAUDE_CONFIG_DIR': '${root.path}/claude',
        'PATH': bin.path,
      },
    );
  });
  tearDown(() async {
    await host.close();
    await root.delete(recursive: true);
  });

  void narrowWindow(WidgetTester tester) {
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
    addTearDown(() => messenger.setMockMethodCallHandler(terminalEvents, null));
  }

  Future<void> waitFor(WidgetTester tester, bool Function() done) async {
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

  Finder selectField(String label) => find.byWidgetPredicate(
    (widget) => widget is OxSelectField && widget.label == label,
  );

  Finder draftField(String label) => find.descendant(
    of: find.byWidgetPredicate((w) => w is OxTextField && w.label == label),
    matching: find.byType(TextField),
  );

  Future<void> choose(WidgetTester tester, Finder field, String option) async {
    await tester.ensureVisible(field);
    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(find.text(option).last);
    await tester.pumpAndSettle();
  }

  testWidgets(
    '桌面聊天菜单保存 Provider 配置并用于新会话',
    (tester) async {
      narrowWindow(tester);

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
      Future<void> menu(String label) async {
        await tester.tap(find.bySemanticsLabel('更多操作'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
      }

      await menu('管理项目路由');
      await waitFor(tester, () => find.text('暂无项目路由').evaluate().isNotEmpty);
      await tester.tap(find.text('新增路由'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, '例如 review'), '审阅');
      await tester.enterText(
        find.widgetWithText(TextField, '留空使用 CLI 默认模型'),
        'review-model',
      );
      final profile = selectField('Provider 配置');
      await waitFor(
        tester,
        () => tester.widget<OxSelectField>(profile).options.containsKey('work'),
      );
      await choose(tester, profile, 'work');
      final backend = selectField('执行后端');
      await choose(tester, backend, 'Codex');
      await waitFor(
        tester,
        () => tester.widget<OxSelectField>(profile).onChanged != null,
      );
      expect(tester.widget<OxSelectField>(profile).value, 'official');
      expect(tester.widget<OxSelectField>(profile).options, {
        'official': 'CLI 默认',
      });
      await choose(tester, backend, 'Claude Code');
      await waitFor(
        tester,
        () => tester.widget<OxSelectField>(profile).options.containsKey('work'),
      );
      expect(tester.widget<OxSelectField>(profile).value, 'official');
      await choose(tester, profile, 'work');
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
        tester,
        () => find.text('无法访问项目路由，请检查本机存储与目录权限。').evaluate().isNotEmpty,
      );
      expect(find.text('审阅'), findsOneWidget);
      expect(find.text('review-model'), findsOneWidget);
      expect(tester.widget<OxSwitch>(find.byType(OxSwitch)).value, isTrue);
      expect(tester.widget<OxSelectField>(profile).value, 'work');
      routesFile.deleteSync();
      await tester.tap(find.widgetWithText(OxButton, '保存'));
      await waitFor(tester, () => find.text('项目默认').evaluate().isNotEmpty);
      expect(find.text('审阅'), findsOneWidget);
      final menuPage = tester.element(find.text('审阅'));
      Navigator.of(menuPage).pop();
      await tester.pumpAndSettle();
      await menu('新对话');
      await waitFor(
        tester,
        () => chat.activeSession.desktopProjectRoute?.name == '审阅',
      );
      expect(chat.activeEffectiveModel, 'review-model');
      expect(chat.activeSession.agentId, 'project');
      expect(chat.activeSession.desktopProjectRoute?.profile, 'work');
      final sent = await tester.runAsync(
        () => HttpOverrides.runWithHttpOverrides(
          () => chat.sendMessageWithActiveConfig('检查配置'),
          _LocalHttpOverrides(),
        ),
      );
      expect(sent, isTrue, reason: chat.lastErrorMessage);
      await waitFor(
        tester,
        () => chat.messages.last.deliveryState != 'streaming',
      );
      expect(
        chat.messages.last.deliveryState,
        'sent',
        reason: chat.lastErrorMessage,
      );
      expect(chat.messages.last.text, 'work-settings');

      await tester.runAsync(
        () => host.saveProjectRoute(
          project.path,
          const OxDesktopProjectRoute(name: 'write', backend: 'opencode'),
          makeDefault: true,
        ),
      );
      await menu('按项目路由新建');
      await waitFor(tester, () => find.text('write').evaluate().isNotEmpty);
      final previous = chat.activeSessionId;
      await tester.tap(find.text('审阅'));
      await waitFor(tester, () => chat.activeSessionId != previous);
      expect(chat.activeSession.desktopProjectRoute?.name, '审阅');
      expect(chat.activeEffectiveModel, 'review-model');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
    skip: !Platform.isLinux,
    variant: const TargetPlatformVariant({TargetPlatform.linux}),
  );

  testWidgets(
    '项目路由重新检测 Kiro 版本，保留草稿并可在登录后用于新会话',
    (tester) => HttpOverrides.runWithHttpOverrides(() async {
      narrowWindow(tester);
      final login = File('${root.path}/bin/kiro_login');
      final version = File('${root.path}/bin/kiro-version')
        ..writeAsStringSync('2.35.0');
      final cli = File('${root.path}/bin/kiro-cli')
        ..writeAsStringSync('''#!/usr/bin/python3
import sys
from pathlib import Path
if sys.argv[1:] == ['--version']:
    print('kiro-cli', Path(__file__).with_name('kiro-version').read_text().strip())
elif sys.argv[1:] == ['whoami', '--format', 'json']:
    if Path(__file__).with_name('kiro_login').is_file():
        print('{"accountType":"managed"}')
    else:
        print('{"account":null}')
        sys.exit(1)
else:
    sys.exit(2)
''');
      final chmod = await tester.runAsync(
        () => Process.run('/usr/bin/chmod', ['700', cli.path]),
      );
      expect(chmod?.exitCode, 0);
      final theme = OxThemeController();
      addTearDown(theme.dispose);
      OxDesktopProjectRouteChoice? choice;
      await tester.pumpWidget(
        OxThemeHost(
          controller: theme,
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  Future<void> open({bool pick = false}) async {
                    choice = await Navigator.of(context)
                        .push<OxDesktopProjectRouteChoice>(
                          MaterialPageRoute(
                            builder: (_) => OxDesktopProjectRoutesPage(
                              host: host,
                              directory: project.path,
                              initialBackend: 'claude',
                              pickForSession: pick,
                            ),
                          ),
                        );
                  }

                  return Column(
                    children: [
                      TextButton(onPressed: open, child: const Text('管理路由')),
                      TextButton(
                        onPressed: () => open(pick: true),
                        child: const Text('选择路由'),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('管理路由'));
      await waitFor(tester, () => find.text('暂无项目路由').evaluate().isNotEmpty);
      await tester.tap(find.text('新增路由'));
      final backend = selectField('执行后端');
      final outdated = find.textContaining('Kiro CLI 2.35.0 版本不受支持。');
      final loginInstructions = find.textContaining('kiro-cli login');
      await waitFor(tester, () => outdated.evaluate().isNotEmpty);
      expect(find.textContaining('更新至 2.36.0'), findsOneWidget);
      expect(tester.widget<OxSelectField>(backend).options['kiro'], isNull);
      await choose(tester, backend, 'Codex');
      expect(find.text('主机未发现 Codex。'), findsOneWidget);
      expect(outdated, findsNothing);
      await choose(tester, backend, 'Claude Code');
      expect(outdated, findsOneWidget);

      final name = draftField('路由名称');
      final model = draftField('模型');
      await tester.ensureVisible(name);
      await tester.enterText(name, 'kiro-review');
      await tester.ensureVisible(model);
      await tester.enterText(model, 'review-model');

      Future<void> detect(String installedVersion, bool Function() done) async {
        version.writeAsStringSync(installedVersion);
        final refresh = find.widgetWithText(OxButton, '重新检测');
        await tester.ensureVisible(refresh);
        await tester.tap(refresh);
        await waitFor(tester, done);
      }

      login.writeAsStringSync('ready');
      await detect(
        '2.36.0',
        () => tester.widget<OxSelectField>(backend).options.containsKey('kiro'),
      );
      expect(outdated, findsNothing);
      expect(loginInstructions, findsNothing);
      expect(tester.widget<OxSelectField>(backend).options['kiro'], 'Kiro CLI');
      expect(tester.widget<OxSelectField>(backend).value, 'claude');
      expect(tester.widget<TextField>(name).controller!.text, 'kiro-review');
      expect(tester.widget<TextField>(model).controller!.text, 'review-model');

      await detect('2.35.0', () => outdated.evaluate().isNotEmpty);
      expect(tester.widget<OxSelectField>(backend).options['kiro'], isNull);
      login.deleteSync();
      await detect(
        '2.36.0',
        () =>
            tester.widget<OxSelectField>(backend).optionSubtitles['kiro'] ==
            '待登录',
      );
      final selector = tester.widget<OxSelectField>(backend);
      expect(selector.options.keys.take(2), ['claude', 'kiro']);
      expect(selector.optionSubtitles['codex'], '未发现');
      expect(loginInstructions, findsNothing);
      await choose(tester, backend, 'Kiro CLI');
      expect(loginInstructions, findsOneWidget);
      expect(selectField('Provider 配置'), findsNothing);
      expect(tester.widget<TextField>(model).controller!.text, 'review-model');
      await tester.tap(find.widgetWithText(OxButton, '保存配置'));
      final row = find.widgetWithText(OxListTile, 'kiro-review');
      await waitFor(tester, () => row.evaluate().isNotEmpty);
      expect(find.text('路由已保存。使用前请处理 CLI 问题。'), findsOneWidget);
      final saved = await tester.runAsync(
        () => host.resolveProjectRoute(project.path, name: 'kiro-review'),
      );
      expect(saved?.backend, 'kiro');
      expect(saved?.model, 'review-model');
      expect(saved?.profile, 'official');

      version.writeAsStringSync('2.35.0');
      await tester.ensureVisible(row);
      await tester.tap(row);
      await waitFor(tester, () => outdated.evaluate().isNotEmpty);
      expect(tester.widget<OxSelectField>(backend).value, 'kiro');
      expect(tester.widget<OxSelectField>(backend).options['kiro'], 'Kiro CLI');
      expect(find.widgetWithText(OxButton, '保存配置'), findsOneWidget);
      expect(tester.widget<TextField>(model).controller!.text, 'review-model');
      Navigator.of(tester.element(backend)).pop();
      await tester.pumpAndSettle();

      version.writeAsStringSync('2.36.0');
      Navigator.of(tester.element(row)).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('选择路由'));
      await waitFor(tester, () => row.evaluate().isNotEmpty);
      expect(tester.widget<OxListTile>(row).onTap, isNull);
      expect(loginInstructions, findsOneWidget);
      login.writeAsStringSync('ready');
      await tester.ensureVisible(find.text('刷新路由'));
      await tester.tap(find.text('刷新路由'));
      await waitFor(
        tester,
        () =>
            row.evaluate().isNotEmpty &&
            tester.widget<OxListTile>(row).onTap != null,
      );
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(choice, (name: 'kiro-review', directory: project.path));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }, _LocalHttpOverrides()),
    skip: !Platform.isLinux,
    variant: const TargetPlatformVariant({TargetPlatform.linux}),
  );

  testWidgets(
    'Provider 配置列表读取失败可重试并修复已移除的选择',
    (tester) async {
      narrowWindow(tester);
      await tester.runAsync(
        () => host.saveProjectRoute(
          project.path,
          const OxDesktopProjectRoute(
            name: 'review',
            backend: 'claude',
            profile: 'work',
          ),
        ),
      );
      final profiles = claudeProfile.parent;
      profiles.deleteSync(recursive: true);
      final obstruction = File(profiles.path)..writeAsStringSync('fixture');
      final theme = OxThemeController();
      addTearDown(theme.dispose);
      await tester.pumpWidget(
        OxThemeHost(
          controller: theme,
          child: MaterialApp(
            home: OxDesktopProjectRoutesPage(
              host: host,
              directory: project.path,
              initialBackend: 'claude',
            ),
          ),
        ),
      );
      await waitFor(tester, () => find.text('review').evaluate().isNotEmpty);
      await tester.tap(find.text('review'));
      final retry = find.widgetWithText(OxButton, '重试');
      await waitFor(tester, () => retry.evaluate().isNotEmpty);
      expect(find.text('无法读取本机 Provider 配置，请检查配置目录权限。'), findsOneWidget);
      final profile = selectField('Provider 配置');
      expect(tester.widget<OxSelectField>(profile).value, 'work');
      obstruction.deleteSync();
      profiles.createSync();
      claudeProfile.writeAsStringSync('{}');
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      await waitFor(
        tester,
        () => tester.widget<OxSelectField>(profile).options.containsKey('work'),
      );
      expect(tester.widget<OxSelectField>(profile).value, 'work');
      claudeProfile.deleteSync();
      final save = find.widgetWithText(OxButton, '保存');
      await tester.tap(save);
      final warning = find.text('当前 Provider 配置不可用');
      await waitFor(tester, () => warning.evaluate().isNotEmpty);
      expect(tester.widget<OxButton>(save).onPressed, isNull);
      await choose(tester, profile, 'CLI 默认');
      expect(warning, findsNothing);
      await tester.tap(save);
      await waitFor(tester, () => find.text('编辑项目路由').evaluate().isEmpty);
      final saved = await tester.runAsync(
        () => host.listProjectRoutes(project.path),
      );
      expect(saved?.routes.single.profile, 'official');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
    skip: !Platform.isLinux,
    variant: const TargetPlatformVariant({TargetPlatform.linux}),
  );

  test('旧 Host 未提供配置列表时仍可用 CLI 默认编辑项目路由', () async {
    final script = File('${root.path}/legacy-host.py');
    script.writeAsStringSync('''
import json, sys
from pathlib import Path
Path(sys.argv[sys.argv.index('--token-file') + 1]).write_text('test-token')
route = {'name': 'review', 'backend': 'claude', 'model': ''}
print(json.dumps({'port': 8765}), flush=True)
for line in sys.stdin:
    request = json.loads(line)
    reply = {'id': request['id'], 'ok': True}
    if request['action'] == 'route.list':
        reply.update(routes=[route], default=None)
    elif request['action'] == 'route.profiles' and request['backend'] == 'claude':
        reply.update(ok=False, code='invalid_route')
    elif request['action'] == 'route.resolve':
        if 'provider_profiles' in request:
            reply.update(ok=False, code='invalid_route')
        else:
            reply.update(route=route)
    elif request['action'] == 'route.set' and request['profile'] == 'official':
        route['model'] = request['model']
    else:
        reply.update(ok=False, code='invalid_action')
    print(json.dumps(reply), flush=True)
''');
    final environment = host.environment;
    await host.close();
    host = OxDesktopHarnessHost(
      dataDirectory: Directory('${root.path}/legacy'),
      bridgePath: script.path,
      python: '/usr/bin/python3',
      environment: environment,
    );
    final route = (await host.listProjectRoutes(project.path)).routes.single;
    expect(route.profile, 'official');
    for (final backend in ['claude', 'opencode']) {
      expect(await host.listProjectProviderProfiles(project.path, backend), [
        (id: 'official', label: 'CLI 默认', source: 'native-default'),
      ]);
    }
    await host.saveProjectRoute(
      project.path,
      OxDesktopProjectRoute(
        name: route.name,
        backend: route.backend,
        model: 'review-model',
        profile: route.profile,
      ),
    );
    expect(
      (await host.listProjectRoutes(project.path)).routes.single.model,
      'review-model',
    );
    final resolved = await host.resolveProjectRoute(
      project.path,
      name: route.name,
    );
    expect(resolved?.name, route.name);
    expect(resolved?.model, 'review-model');
    expect(resolved?.profile, 'official');
  }, skip: !Platform.isLinux);
}
