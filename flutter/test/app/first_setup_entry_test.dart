import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_shell.dart';
import 'package:orionekox/core/services/ox_persistence_service.dart';
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/features/settings/harness_connection_page.dart';
import 'package:orionekox/features/settings/tutorial_page.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/agent/agent_workspace_page.dart';
import 'package:orionekox/features/onboarding/first_setup_page.dart';
import 'package:orionekox/features/data_security/permissions_page.dart';
import 'package:orionekox/features/providers/providers_page.dart';
import 'package:orionekox/features/terminal/container_manage_page.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';
import 'package:orionekox/main.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late File file;
  late OxPersistenceService storage;
  late OxAppProviders providers;
  late OxRouter router;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('ox-first-setup-');
    file = File('${dir.path}/orionekox_state.json');
    storage = OxPersistenceService(filePath: file.path);
    providers = OxAppProviders(persistence: storage);
    router = OxRouter();
  });
  tearDown(() {
    providers.dispose();
    router.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<void> launch(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    tester.platformDispatcher.textScaleFactorTestValue = 1.8;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      OxApp(persistence: storage, providers: providers, router: router),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    final target = find.text(text);
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> toConnection(WidgetTester tester) async {
    await tapText(tester, '现在配置');
    final consent = find.bySemanticsLabel('我已阅读开源协议与法律声明');
    expect(consent, findsOneWidget);
    expect(tester.getSemantics(consent).label, '我已阅读开源协议与法律声明');
    await tapText(tester, '我已阅读开源协议与法律声明');
    await tapText(tester, '继续');
    expect(find.text('权限申请与等级'), findsOneWidget);
    await tapText(tester, '继续');
  }

  testWidgets('首装可稍后，进入默认聊天，重新启动不会重新要求配置', (tester) async {
    await launch(tester);
    expect(find.byType(FirstSetupPage), findsOneWidget);
    expect(find.byType(OxShell), findsNothing);
    await tapText(tester, '稍后');
    expect(find.byType(OxShell), findsOneWidget);
    expect(router.tab, OxMainTab.chat);
    expect(
      (jsonDecode(file.readAsStringSync()) as Map)['onboardingCompleted'],
      isTrue,
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      OxApp(persistence: OxPersistenceService(filePath: file.path)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(FirstSetupPage), findsNothing);
    expect(find.byType(OxShell), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('新安装按五段配置权限、资料和工作区，完成后仍可从设置查阅教程', (tester) async {
    const permissions = MethodChannel('orionekox/chat_notifications');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var requested = 0;
    messenger.setMockMethodCallHandler(permissions, (call) async {
      if (call.method == 'requestPermission') {
        requested++;
        return 'allowed';
      }
      return call.method == 'permission' ? (requested == 0 ? 'ask' : 'allowed') : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(permissions, null));
    await launch(tester);
    await tapText(tester, '现在配置');
    expect(find.text('开源与法律声明'), findsOneWidget);
    expect(find.text('免责声明'), findsOneWidget);
    await tapText(tester, '开源许可');
    expect(find.text('开源许可'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is SelectableText &&
            widget.data?.trimLeft().startsWith(
                  'GNU AFFERO GENERAL PUBLIC LICENSE',
                ) ==
                true,
      ),
      findsOneWidget,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('我已阅读开源协议与法律声明'), findsOneWidget);
    await tapText(tester, '我已阅读开源协议与法律声明');
    await tapText(tester, '继续');
    expect(requested, 0);
    await tapText(tester, '通知');
    expect(requested, 1);
    final noticeRow = find.byWidgetPredicate(
      (widget) => widget is OxListTile && widget.title == '通知',
    );
    expect(tester.widget<OxListTile>(noticeRow).subtitle, '已授权');
    await tapText(tester, '工具权限等级');
    expect(find.byType(PermissionsPage), findsOneWidget);
    await tapText(tester, '工作区内完全');
    expect(providers.toolPermissionMode, OxToolPermissionMode.workspaceFull);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tapText(tester, '继续');
    expect(find.text('API Key'), findsOneWidget);
    expect(find.text('Ox Linux'), findsOneWidget);
    expect(find.text('设备'), findsOneWidget);
    await tapText(tester, '继续');
    await tapText(tester, '稍后配置模型');
    await tapText(tester, '个人资料');
    final nickname = find.descendant(
      of: find.byWidgetPredicate((w) => w is OxTextField && w.label == '昵称'),
      matching: find.byType(EditableText),
    );
    await tester.ensureVisible(nickname);
    await tester.enterText(nickname, '书房读者');
    await tapText(tester, '保存');
    expect(providers.userNickname, '书房读者');
    await tapText(tester, '工作区');
    expect(find.byType(WorkspacePage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tapText(tester, '继续');
    await tapText(tester, '使用教程');
    expect(find.byType(OxTutorialPage), findsOneWidget);
    await tapText(tester, '连接模型');
    expect(find.textContaining('Base URL'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tapText(tester, '完成并进入首页');
    expect(providers.onboardingCompleted, isTrue);
    expect(storage.loadSync()['firstSetupProgress'], isNull);

    router.switchTab(OxMainTab.settings);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('使用教程'), 280);
    await tapText(tester, '使用教程');
    expect(router.activeSubEntry?.subRoute, OxSubRouteId.guide);
    expect(find.byType(OxTutorialPage), findsOneWidget);
    String? copied;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String?;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.scrollUntilVisible(
      find.text('复制教程地址'),
      180,
      scrollable: find.descendant(
        of: find.byType(OxTutorialPage),
        matching: find.byType(Scrollable),
      ).first,
    );
    await tapText(tester, '复制教程地址');
    expect(copied, oxTutorialAppUrl);
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  for (final old in [
    {'defaultStartupRoot': 'life'},
    {'defaultStartupRoot': 'life', 'onboardingCompleted': false},
    {'defaultStartupRoot': 'life', 'onboardingCompleted': true},
  ]) {
    testWidgets('已有安装保留启动页与配置 ${old['onboardingCompleted']}', (tester) async {
      file.writeAsStringSync(jsonEncode(old));
      await launch(tester);
      expect(find.byType(FirstSetupPage), findsNothing);
      expect(router.tab, OxMainTab.life);
      expect(providers.defaultStartupRoot, 'life');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('从设备进入远程会话可返回同一条历史回复', (tester) async {
    file.writeAsStringSync(jsonEncode({
      'onboardingCompleted': true,
      'defaultStartupRoot': 'devices',
      'agentId': 'desk',
      'agents': [{'id': 'desk', 'name': '编目员'}],
      'activeChatSessionId': 'local',
      'chatSessions': [
        {'id': 'local', 'agentId': 'desk', 'title': '本机笔记'},
        {'id': 'desk_chat', 'agentId': 'desk', 'title': '校对索引'},
      ],
      'chatMessages': {
        'local': [
          {'id':'l', 'isUser':false, 'text':'较早的本机消息', 'backend':'codex'},
        ],
        'desk_chat': [
          {'id':'u', 'isUser':true, 'text':'索引在哪里？'},
          {
            'id':'a', 'turnId':'u', 'isUser':false, 'text':'书架在北窗旁。',
            'backend':'codex', 'remoteOrigin':'https://library.example:8765/bridge',
            'deliveryState':'sent', 'createdAtMs':123,
          },
        ],
      },
    }));
    await launch(tester);
    await tapText(tester, '远程会话');
    expect(find.text('Codex · library.example:8765'), findsOneWidget);
    expect(find.text('本机笔记'), findsNothing);
    expect(find.text('已完成'), findsOneWidget);
    await tapText(tester, '校对索引');
    expect(router.tab, OxMainTab.chat);
    expect(find.textContaining('书架在北窗旁。'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  for (final choice in [('设备', 'devices'), ('设置', 'settings')]) {
    testWidgets('可选${choice.$1}作为启动页，冷启动保留对应目的地', (tester) async {
      file.writeAsStringSync(jsonEncode({
        'onboardingCompleted': true, 'defaultStartupRoot': 'settings',
      }));
      await launch(tester);
      final row = find.byWidgetPredicate((w) => w is OxListTile && w.title == '默认起始页');
      expect(find.descendant(of: row, matching: find.text('设置')), findsOneWidget);
      await tapText(tester, '默认起始页');
      for (final title in ['对话', '终端', '应用', '设备', '设置']) {
        expect(find.text(title).hitTestable(), findsWidgets);
      }
      await tester.tap(find.text(choice.$1).hitTestable().last);
      await tester.pumpAndSettle();
      expect(providers.defaultStartupRoot, choice.$2);
      await providers.flushPersistence(throwOnError: true);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      providers.dispose();
      router.dispose();
      providers = OxAppProviders(persistence: storage);
      router = OxRouter();
      await launch(tester);
      expect(router.tab, OxMainTab.settings);
      expect(router.activeSubEntry?.subRoute,
          choice.$2 == 'devices' ? OxSubRouteId.crossPlatform : null);
    });
  }

  testWidgets('缺失总设置且保留记忆的旧安装进入原有主页', (tester) async {
    File('${file.path}.memory/memory.md')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('# Memory\n');
    await launch(tester);
    expect(find.byType(FirstSetupPage), findsNothing);
    expect(find.byType(OxShell), findsOneWidget);
  });

  testWidgets('仅保留 Harness 会话目录的旧安装进入原有主页', (tester) async {
    Directory('${dir.path}/oxharness').createSync();
    await launch(tester);
    expect(find.byType(OxShell), findsOneWidget);
    expect(find.byType(FirstSetupPage), findsNothing);
  });

  testWidgets('同包旧 Android 安装仅有原生偏好时直接进入主页', (tester) async {
    final files = Directory('${dir.path}/files')..createSync();
    File('${dir.path}/shared_prefs/orioneko_config.xml')
      ..parent.createSync()
      ..writeAsStringSync('<map />');
    await tester.pumpWidget(
      OxApp(
        persistence: OxPersistenceService(
          filePath: '${files.path}/orionekox_state.json',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(OxShell), findsOneWidget);
    expect(find.byType(FirstSetupPage), findsNothing);
  });

  testWidgets('新安装配置中断后保留已保存的 Provider 与稍后选项', (tester) async {
    await launch(tester);
    providers.upsertProvider(
      const OxProviderConfig(
        id: 'loopback',
        name: '本机模型',
        endpoint: 'http://127.0.0.1:1234/v1',
        models: ['local-paper'],
        selectedModel: 'local-paper',
        userAdded: true,
      ),
    );
    await tester.pumpWidget(const SizedBox());
    final resumed = OxAppProviders(
      persistence: OxPersistenceService(filePath: file.path),
    );
    addTearDown(resumed.dispose);
    await tester.pumpWidget(OxApp(providers: resumed));
    await tester.pumpAndSettle();
    expect(find.byType(FirstSetupPage), findsOneWidget);
    expect(resumed.visibleProviders.single.selectedModel, 'local-paper');
    await tapText(tester, '稍后');
    expect(find.byType(OxShell), findsOneWidget);
  });

  testWidgets('局域网模型 API 在进程重启后保留选择与配置位置', (tester) async {
    await launch(tester);
    await toConnection(tester);
    await tapText(tester, '设备');
    await tapText(tester, '继续');
    await tapText(tester, '模型 API');
    await tapText(tester, 'Provider');
    await tapText(tester, '添加 Provider');
    final customUrl = find.descendant(
      of: find.byWidgetPredicate(
        (w) => w is OxTextField && w.label == 'Base URL',
      ),
      matching: find.byType(EditableText),
    );
    expect(tester.widget<EditableText>(customUrl).controller.text, isEmpty);
    final disk = jsonDecode(file.readAsStringSync()) as Map;
    expect(disk['firstSetupProgress'], {
      'currentStep': 'credentials',
      'connectionMode': 'lanService',
      'acceptedOpenSource': true,
      'acceptedLegal': true,
      'lanModelApi': true,
    });
    await tester.pumpWidget(const SizedBox());
    final reopened = OxAppProviders(
      persistence: OxPersistenceService(filePath: file.path),
    );
    addTearDown(reopened.dispose);
    await tester.pumpWidget(OxApp(providers: reopened));
    await tester.pumpAndSettle();
    expect(find.text('Provider'), findsOneWidget);
    expect(find.text('已从上次中断位置恢复'), findsOneWidget);
    await tapText(tester, 'Harness Host');
    expect(find.text('配置 Host 连接'), findsOneWidget);
    expect(find.text('已从上次中断位置恢复'), findsNothing);
    await tapText(tester, '稍后');
    expect(find.byType(OxShell), findsOneWidget);
    expect(jsonDecode(file.readAsStringSync())['firstSetupProgress'], isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('从配置首页主动返回欢迎页后重启仍显示欢迎', (tester) async {
    await launch(tester);
    await tapText(tester, '现在配置');
    expect(
      jsonDecode(file.readAsStringSync())['firstSetupProgress'],
      isNotNull,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('现在配置'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      OxApp(persistence: OxPersistenceService(filePath: file.path)),
    );
    await tester.pumpAndSettle();
    expect(find.text('现在配置'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('引导位置损坏时重新选择，其他字段保留', (tester) async {
    file.writeAsStringSync(
      jsonEncode({
        'firstSetupPending': true,
        'firstSetupProgress': {'currentStep': [], 'connectionMode': 91},
        'defaultStartupRoot': 'life',
      }),
    );
    await launch(tester);
    expect(find.text('现在配置'), findsOneWidget);
    expect(providers.defaultStartupRoot, 'life');
    expect(tester.takeException(), isNull);
  });

  testWidgets('暂时不可写时仍可重试首次配置', (tester) async {
    await launch(tester);
    final target = Directory(file.path)..createSync();
    await tapText(tester, '稍后');
    expect(find.text('无法保存首次配置，请重试。'), findsOneWidget);
    expect(providers.onboardingCompleted, isFalse);
    target.deleteSync();
    await tapText(tester, '稍后');
    expect(find.byType(OxShell), findsOneWidget);
    expect(providers.onboardingCompleted, isTrue);
  });

  testWidgets('已有深链优先于新安装配置入口', (tester) async {
    router.openDeepLink('ox://settings/providers');
    await launch(tester);
    expect(find.byType(ProvidersPage), findsOneWidget);
    expect(find.byType(FirstSetupPage), findsNothing);
  });

  testWidgets('普通首次引导进入正式模型与 Agent 设置，拖回取消和提交，配置只保留同一 Agent', (tester) async {
    await launch(tester);
    await toConnection(tester);
    await tapText(tester, '继续');
    expect(
      tester.widget<OxButton>(find.widgetWithText(OxButton, '继续')).onPressed,
      isNull,
    );
    await tapText(tester, 'Provider');
    expect(find.byType(ProvidersPage), findsNothing);
    expect(find.text('添加并启用'), findsOneWidget);
    expect(find.text('默认模型'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(providers.visibleProviders, isEmpty);
    await tapText(tester, 'Provider');
    final servicePicker = find.descendant(
      of: find.byWidgetPredicate((w) => w is OxSelectField && w.label == 'Provider').last,
      matching: find.byType(OxListTile),
    );
    await tester.ensureVisible(servicePicker);
    await tester.tap(servicePicker);
    await tester.pumpAndSettle();
    final search = find.byWidgetPredicate(
      (w) => w is OxTextField && w.hint == '搜索 Provider',
    );
    await tester.enterText(
      find.descendant(of: search, matching: find.byType(EditableText)),
      '自定义',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(OxListTile, '自定义'));
    await tester.pumpAndSettle();
    Finder field(String label) =>
        find.byWidgetPredicate((w) => w is OxTextField && w.label == label);
    for (final (label, value) in [
      ('名称', '本机模型'),
      ('Base URL', 'http://127.0.0.1:1234/v1'),
    ]) {
      final input = find.descendant(
        of: field(label),
        matching: find.byType(EditableText),
      );
      await tester.ensureVisible(input);
      await tester.enterText(input, value);
      await tester.pumpAndSettle();
    }
    await tapText(tester, '手动添加');
    await tester.enterText(find.byType(EditableText).last, 'local-paper');
    await tapText(tester, '保存');
    await tapText(tester, '添加并启用');
    expect(providers.activeProvider!.selectedModel, 'local-paper');
    expect(find.text('本机模型 · local-paper'), findsOneWidget);
    expect(find.byType(ProvidersPage), findsNothing);
    expect(find.text('添加并启用'), findsNothing);

    await tapText(tester, 'Provider');
    expect(find.byType(ProvidersPage), findsOneWidget);
    await tester.timedDragFrom(
      const Offset(4, 301),
      const Offset(52, 0),
      const Duration(milliseconds: 520),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ProvidersPage), findsOneWidget);
    await tester.timedDragFrom(
      const Offset(4, 300),
      const Offset(292, 0),
      const Duration(milliseconds: 450),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ProvidersPage), findsNothing);
    await tapText(tester, '继续');
    await tapText(tester, providers.currentAgent.name);
    expect(find.byType(AgentWorkspacePage), findsOneWidget);
    await tester.timedDragFrom(
      const Offset(4, 301),
      const Offset(272, 0),
      const Duration(milliseconds: 378),
    );
    await tester.pumpAndSettle();
    await tapText(tester, '继续');
    await tapText(tester, '完成并进入首页');
    expect(find.byType(OxShell), findsOneWidget);
    expect(providers.onboardingCompleted, isTrue);
    expect(providers.agents, hasLength(1));
    expect(
      providers.resolveProviderForAgent(providers.currentAgent)!.selectedModel,
      'local-paper',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Linux 首装从本机 CLI 进入 Agent 配置，保存后可继续引导', (tester) async {
    await launch(tester);
    await toConnection(tester);
    await tapText(tester, 'Ox Linux');
    await tapText(tester, '继续');
    expect(find.text('现在安装'), findsNothing);
    expect(find.text('稍后连接'), findsOneWidget);
    await tapText(tester, '配置 Harness');
    expect(find.byType(HarnessConnectionPage), findsOneWidget);
    expect(find.text('桥接地址'), findsNothing);
    expect(find.text('Ubuntu 容器'), findsNothing);
    expect(find.byTooltip('选择本机工作目录'), findsOneWidget);
    await tapText(tester, '手动选择 CLI');
    final cliPicker = find.bySemanticsLabel('CLI');
    await tester.ensureVisible(cliPicker);
    await tester.tap(cliPicker);
    await tester.pumpAndSettle();
    await tapText(tester, 'OpenCode');
    await tapText(tester, '保存');
    expect(find.byType(HarnessConnectionPage), findsNothing);
    expect(providers.currentAgent.harness, 'opencode');
    expect(providers.currentAgent.harnessEndpoint, oxDesktopHarnessEndpoint);
    await tapText(tester, '继续');
    expect(find.text('Agent'), findsWidgets);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('Linux 从设置进入对应 Agent 的 Harness，点取消保留原连接', (tester) async {
    file.writeAsStringSync(jsonEncode({
      'onboardingCompleted': true, 'defaultStartupRoot': 'settings',
      'agentId': 'desk',
      'agents': [{'id': 'desk', 'name': '编目员', 'harness': 'api'}],
    }));
    await launch(tester);
    await tapText(tester, 'Agent');
    final card = find.ancestor(of: find.text('编目员').first, matching: find.byType(OxCard)).first;
    final button = find.descendant(of: card, matching: find.text('配置'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tapText(tester, 'Harness');
    expect(find.byType(HarnessConnectionPage), findsOneWidget);
    await tapText(tester, '本机 Linux');
    expect(find.byTooltip('选择本机工作目录'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('返回').first);
    await tester.pumpAndSettle();
    expect(providers.resolveAgent('desk').harness, 'api');
    expect(find.byType(AgentWorkspacePage), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  for (final useDevice in [true, false]) {
    testWidgets('保留已配置的 Responses 模型 · ${useDevice ? '设备' : '稍后安装'}', (tester) async {
      await launch(tester);
      await toConnection(tester);
      providers.upsertProvider(const OxProviderConfig(
        id: 'local', name: '书架', protocol: 'openai-responses',
        endpoint: 'http://127.0.0.1:1234/v1', models: ['reader'],
        selectedModel: 'reader', userAdded: true,
      ));
      await tapText(tester, useDevice ? '设备' : 'Ox Linux');
      await tapText(tester, '继续');
      if (useDevice) {
        await tapText(tester, '模型 API');
        await tapText(tester, '继续');
      } else {
        await tapText(tester, '稍后到设置安装');
      }
      await tapText(tester, '继续');
      expect(find.text('从这里开始'), findsOneWidget);
      expect(find.textContaining('书架 · reader'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  }

  testWidgets('本机 CLI 配置保留并显示 Ubuntu 的安装状态', (tester) async {
    await launch(tester);
    await toConnection(tester);
    providers.upsertAgent(providers.currentAgent.copyWith(
      harness: 'codex', harnessEndpoint: oxContainerHarnessEndpoint,
    ));
    await tapText(tester, 'Ox Linux');
    await tapText(tester, '继续');
    expect(find.text('codex · Ubuntu 待安装'), findsOneWidget);
    final next = find.byWidgetPredicate((w) => w is OxButton && w.label == '继续');
    expect(tester.widget<OxButton>(next).onPressed, isNull);
    await tapText(tester, '稍后到设置安装');
    await tapText(tester, '继续');
    expect(find.textContaining('codex · Ubuntu 待安装'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('重开原 Host 可以核对参数，更换 Host 从空表单开始', (tester) async {
    await launch(tester);
    await toConnection(tester);
    const address = 'https://reader.example.org/bridge';
    providers.upsertAgent(providers.currentAgent.copyWith(
      harness: 'codex', harnessEndpoint: address, harnessCwd: '/books',
      harnessModel: 'reader',
    ));
    await tapText(tester, '设备');
    await tapText(tester, '继续');
    await tapText(tester, '配置 Host 连接');
    List<String> fields() => tester.widgetList<EditableText>(
      find.byType(EditableText),
    ).map((w) => w.controller.text).toList();
    expect(fields(), contains(address));
    Future<void> showDirectory() async {
      final directory = find.byWidgetPredicate(
        (w) => w is OxTextField && w.label == '工作目录',
      );
      if (directory.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          directory, 280,
          scrollable: find.descendant(
            of: find.byType(CustomScrollView), matching: find.byType(Scrollable),
          ).first,
        );
        await tester.pumpAndSettle();
      }
      expect(directory, findsOneWidget);
    }
    await showDirectory();
    expect(fields(), contains('/books'));
    expect(fields(), contains('reader'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tapText(tester, '更换 Host');
    expect(fields(), isNot(contains(address)));
    await showDirectory();
    expect(fields(), isNot(contains('/books')));
    expect(fields(), isNot(contains('reader')));
    expect(providers.currentAgent.harnessEndpoint, address);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('容器选择复用安装页，返回后稍后安装不重复触发平台安装', (tester) async {
    const channel = MethodChannel('orionekox/container');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    int installs = 0;
    var ready = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'state':
          return ready ? 'ready' : 'none';
        case 'install':
          installs++;
          ready = true;
          return true;
        case 'errorText':
          return '';
        case 'isRunning':
          return false;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await launch(tester);
    await toConnection(tester);
    await tapText(tester, 'Ox Linux');
    await tapText(tester, '继续');
    expect(installs, 0);
    await tapText(tester, '稍后到设置安装');
    expect(installs, 0);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tapText(tester, '现在安装');
    expect(find.byType(ContainerManagePage), findsOneWidget);
    expect(installs, 1);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(installs, 1);
    expect(tester.takeException(), isNull);
  });
}
