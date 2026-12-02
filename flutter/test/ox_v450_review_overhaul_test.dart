import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/ox_terminal_service.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/features/agent/persona_editor_page.dart';
import 'package:orionekox/features/appearance/appearance_state.dart';
import 'package:orionekox/features/appearance/widgets/preset_manager_panel.dart';
import 'package:orionekox/features/appearance/widgets/shader_backdrop_panel.dart';
import 'package:orionekox/features/appearance/widgets/wallpaper_panel.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/cross_platform/ox_v4_devices_page.dart';
import 'package:orionekox/features/data_security/credentials_page.dart';
import 'package:orionekox/features/data_security/data_security_hub_page.dart';
import 'package:orionekox/features/data_security/permissions_page.dart';
import 'package:orionekox/features/life/ox_v4_apps_desk_page.dart';
import 'package:orionekox/features/memory/memory_workbench_page.dart';
import 'package:orionekox/features/notifications/notifications_page.dart';
import 'package:orionekox/features/providers/providers_page.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';
import 'package:orionekox/features/terminal/terminal_session_page.dart';
import 'package:orionekox/features/terminal/terminal_settings_page.dart';

void main() {
  Widget wrap(
    Widget child, {
    OxThemeTokens? tokens,
    OxThemeController? themeController,
  }) {
    final host = themeController != null
        ? OxThemeHost(controller: themeController, child: child)
        : OxThemeScope(tokens: tokens ?? OxThemes.paperInk, child: child);
    return OxMotionScope(
      config: const OxMotionConfig(reduceMotion: true),
      child: MaterialApp(home: host),
    );
  }

  group('v4.5.0 对话空态、附件托盘、会话重名去重与结构化压缩', () {
    testWidgets('未配置模型显示配置模型与设备配对，配置后自动隐藏配置模型，+ 展开附件托盘', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final providers = OxAppProviders();
      addTearDown(providers.dispose);
      final runtime = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      );
      addTearDown(runtime.dispose);

      await tester.pumpWidget(
        wrap(
          Scaffold(
            body: ChatWorkbenchPage(
              providers: providers,
              runtime: runtime,
              showTopBar: false,
              onOpenProviders: () {},
              onOpenDevices: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('配置模型'), findsOneWidget);
      expect(find.text('设备配对'), findsOneWidget);
      expect(find.text('代码审查'), findsNothing);

      // 配置有效 Provider 后，仅保留设备配对
      providers.upsertProvider(
        const OxProviderConfig(
          id: 'openai',
          name: 'OpenAI',
          endpoint: 'https://api.openai.com/v1',
          models: <String>['gpt-5.4'],
          selectedModel: 'gpt-5.4',
          apiKey: 'sk-v450-test',
        ),
      );
      providers.setActiveProvider('openai');
      await tester.pumpAndSettle();

      expect(find.text('配置模型'), findsNothing);
      expect(find.text('设备配对'), findsOneWidget);

      // 点击 + 展开附件托盘
      await tester.tap(find.bySemanticsLabel('添加附件'));
      await tester.pumpAndSettle();
      expect(find.text('相册图片'), findsOneWidget);
      expect(find.text('文件'), findsOneWidget);
      expect(find.text('拍照'), findsOneWidget);
      expect(find.text('一起听'), findsOneWidget);
      expect(find.text('压缩上下文'), findsNothing);
      expect(find.text('会话设置'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    test('会话重名自动递增，显式旧参数保留指定消息与六段交接摘要', () {
      final providers = OxAppProviders();
      addTearDown(providers.dispose);
      providers.updateCompactKeepRecent(3);

      final runtime = OxChatRuntimeController(
        appProviders: providers,
        seedInitialDemo: false,
      );
      addTearDown(runtime.dispose);

      runtime.createSession('新会话');
      runtime.createSession('新会话');
      final titles = runtime.sessions.map((s) => s.title).toList();
      expect(titles.toSet().length, equals(titles.length));
      expect(titles, contains('新会话 (2)'));

      for (var i = 0; i < 8; i++) {
        runtime.messages.add(
          OxChatMessage(
            id: 'msg_$i',
            isUser: i.isEven,
            text: i == 0
                ? '目标：完成 OrionekoX 4.5.0 架构重构与 lib/app/ox_shell.dart 优化'
                : '进展记录 #$i：确认了约束条件并更新 flutter/lib/features/chat/chat_runtime_state.dart',
          ),
        );
      }

      final res = runtime.compactLocalSessionHistory(keepRecent: 3);
      expect(res.ok, isTrue);
      expect(res.removedCount, equals(5));
      // 1 条结构化压缩摘要 + 3 条保留消息
      expect(runtime.messages.length, equals(4));
      final summary = runtime.messages.first.text;
      expect(summary, contains('### 1. 目标（Goal）'));
      expect(summary, contains('### 2. 约束与偏好（Constraints & Preferences）'));
      expect(summary, contains('### 3. 已完成进展（Progress）'));
      expect(summary, contains('### 4. 关键决策与上下文（Key Decisions & Critical Context）'));
      expect(summary, contains('### 5. 涉及工具与文件（Tool & File Operations）'));
      expect(summary, contains('### 6. 下一步（Next Steps）'));
    });
  });

  group('v4.5.0 Provider 极简空态、按需增删、无省略号与英文采样术语', () {
    testWidgets('冷启动 Provider 为空，支持新增、英文参数项、上游/自定义上限并可删至 0', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final providers = OxAppProviders();
      addTearDown(providers.dispose);
      expect(providers.visibleProviders, isEmpty);

      await tester.pumpWidget(wrap(ProvidersPage(providersState: providers)));
      await tester.pumpAndSettle();

      expect(find.text('Provider'), findsWidgets);
      expect(find.text('尚未添加 Provider'), findsOneWidget);

      // 按需添加一个 Provider
      providers.upsertProvider(
        const OxProviderConfig(
          id: 'anthropic',
          name: 'Anthropic',
          protocol: 'anthropic_messages',
          endpoint: 'https://api.anthropic.com/v1',
          models: <String>['claude-sonnet-4-6'],
          selectedModel: 'claude-sonnet-4-6',
          apiKey: 'sk-ant-test',
        ),
      );
      providers.setActiveProvider('anthropic');
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('协议与高级参数'),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('协议与高级参数'));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Temperature'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Temperature'), findsOneWidget);
      expect(find.text('Top P'), findsOneWidget);
      expect(find.text('上下文容量'), findsOneWidget);
      expect(find.text('最大输出'), findsOneWidget);

      // 支持彻底删至 0 个
      providers.removeProvider('anthropic');
      await tester.pumpAndSettle();
      expect(providers.visibleProviders, isEmpty);
      expect(find.text('尚未添加 Provider'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('v4.5.0 终端重命名、Agent 占用提示与自定义快捷键栏', () {
    testWidgets('TerminalSessionPage 默认 5 键主栏无 A-/A+，支持 Agent 占用横幅与重命名', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final providers = OxAppProviders();
      addTearDown(providers.dispose);
      final bridge = _StubTerminalBridge();
      addTearDown(bridge.dispose);
      final ctrl = OxTerminalController(bridge: bridge);
      addTearDown(ctrl.dispose);

      await ctrl.createNewSession(name: '默认终端');
      ctrl.renameActiveSession('构建环境');
      expect(ctrl.activeSession?.name, equals('构建环境'));

      ctrl.setActiveOccupiedBy('OX Agent');
      expect(ctrl.activeOccupiedByAgentName, equals('OX Agent'));

      await tester.pumpWidget(
        wrap(
          Scaffold(
            body: TerminalSessionPage(
              providers: providers,
              controller: ctrl,
              v4ShellMode: true,
            ),
          ),
          tokens: OxThemes.terminalMono,
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      // 主快捷键栏默认 5 键，且无旧 A-/A+ 缩放按钮
      expect(find.text('ESC'), findsOneWidget);
      expect(find.text('Ctrl'), findsOneWidget);
      expect(find.text('Tab'), findsOneWidget);
      expect(find.text('粘贴'), findsOneWidget);
      expect(find.text('密码'), findsOneWidget);
      expect(find.text('A-'), findsNothing);
      expect(find.text('A+'), findsNothing);

      // Agent 占用横幅可见且可一键释放
      expect(find.textContaining('OX Agent'), findsOneWidget);
      await tester.tap(find.text('释放'));
      await tester.pump(const Duration(milliseconds: 120));
      expect(ctrl.activeOccupiedByAgentName, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('TerminalShortcutsEditorPage 支持浏览并管理主栏与扩展栏按键', (tester) async {
      final providers = OxAppProviders();
      addTearDown(providers.dispose);

      await tester.pumpWidget(
        wrap(TerminalShortcutsEditorPage(providers: providers)),
      );
      await tester.pumpAndSettle();

      expect(find.text('终端快捷键'), findsOneWidget);
      expect(find.text('ESC'), findsWidgets);
      expect(find.text('密码'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  group('v4.5.0 应用桌面、设备/权限拆分、日夜主题与设置中心', () {
    testWidgets('应用桌面移除 OX.md 与组件预览冗余，日历支持周历/月历与今天跳转', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final providers = OxAppProviders();
      addTearDown(providers.dispose);

      await tester.pumpWidget(
        wrap(
          Scaffold(
            body: OxV4AppsDeskPage(
              providers: providers,
              initialDate: DateTime(2026, 11, 24),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 彻底移除 OX.md 与 2x2 预览网格
      expect(find.text('OX.md'), findsNothing);
      expect(find.text('查看 OX.md'), findsNothing);
      expect(find.text('可添加组件预览'), findsNothing);

      // 展开 + 添加日历并验证周历/月历切换，切到非今天日期后展示「今天」跳转按钮
      await tester.tap(find.bySemanticsLabel('添加桌面应用'));
      await tester.pumpAndSettle();
      expect(find.text('自定义添加'), findsNothing);
      await tester.tap(find.text('+ 日历'));
      await tester.pumpAndSettle();

      expect(find.text('月历'), findsOneWidget);
      await tester.tap(find.text('月历'));
      await tester.pumpAndSettle();
      expect(find.text('周历'), findsOneWidget);
      await tester.tap(find.text('23').first);
      await tester.pumpAndSettle();
      expect(find.text('今天'), findsOneWidget);
      await tester.tap(find.text('今天'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('设备页精简为本机在线，无线调试与 Shizuku 归位权限与系统通道页', (tester) async {
      final providers = OxAppProviders();
      addTearDown(providers.dispose);

      await tester.pumpWidget(
        wrap(Scaffold(body: OxV4DevicesPage(providers: providers))),
      );
      await tester.pumpAndSettle();

      expect(find.text('本机'), findsOneWidget);
      expect(find.text('在线'), findsOneWidget);
      expect(find.textContaining('无线调试配对'), findsNothing);
      expect(find.textContaining('Shizuku'), findsNothing);

      await tester.pumpWidget(wrap(PermissionsPage(providers: providers)));
      await tester.pumpAndSettle();

      expect(find.text('权限'), findsOneWidget);
      expect(find.textContaining('无线调试'), findsWidgets);
      expect(find.textContaining('Shizuku'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    test('纸墨支持日夜双变体、默认跟随系统且 NOAA 日出日落离线公式有效', () {
      final ctrl = OxThemeController(OxThemeVariant.paperInk);
      addTearDown(ctrl.dispose);

      expect(ctrl.brightnessMode, OxBrightnessMode.system);
      expect(OxThemes.paperInk.brightness, Brightness.light);
      expect(OxThemes.paperInkDark.brightness, Brightness.dark);

      final sun = OxSunSchedule.computeSunTimes(
        date: DateTime(2026, 6, 21),
        latitude: 39.9042,
        longitude: 116.4074,
      );
      expect(sun.sunrise.isBefore(sun.sunset), isTrue);
      const beijingUtcOffset = Duration(hours: 8);
      final beijingSunrise = sun.sunrise.toUtc().add(beijingUtcOffset);
      final beijingSunset = sun.sunset.toUtc().add(beijingUtcOffset);
      expect(beijingSunrise.day, 21);
      expect(beijingSunrise.hour, inInclusiveRange(4, 7));
      expect(beijingSunset.day, 21);
      expect(beijingSunset.hour, inInclusiveRange(18, 21));
    });

    testWidgets('外观工作室包含纸墨/日夜模式、4 张纯视觉壁纸卡与分段刷新率控制', (tester) async {
      final ctrl = OxThemeController(OxThemeVariant.paperInk);
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        wrap(
          Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: Column(
                children: [
                  PresetManagerPanel(
                    themeController: ctrl,
                    customPresets: const <OxAppearancePreset>[],
                    currentConfig: const OxAppearanceConfig(),
                    onSelectVariant: (_) {},
                    onApplyCustomPreset: (_) {},
                    onSaveAsCustomPreset: (_) {},
                    onDeleteCustomPreset: (_) {},
                    onImportJson: (_, _) => null,
                  ),
                  const SizedBox(height: 12),
                  WallpaperPanel(
                    config: const OxAppearanceConfig(),
                    onChanged: (_) {},
                  ),
                  const SizedBox(height: 12),
                  ShaderBackdropPanel(
                    config: const OxAppearanceConfig(),
                    onChanged: (_) {},
                  ),
                ],
              ),
            ),
          ),
          themeController: ctrl,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('浅色纸墨'), findsNothing);
      expect(find.text('纸墨'), findsWidgets);
      expect(find.text('日夜模式'), findsOneWidget);
      expect(find.text('日出日落'), findsOneWidget);

      const display = MethodChannel('orionekox/display');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(display, (_) async => [60, 120]);
      addTearDown(() => messenger.setMockMethodCallHandler(display, null));
      int? requestedHz;
      await tester.pumpWidget(
        wrap(
          Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: ShaderBackdropPanel(
                config: const OxAppearanceConfig(),
                onChanged: (_) {},
                onRefreshRateChanged: (hz) => requestedHz = hz,
              ),
            ),
          ),
          themeController: ctrl,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('90 Hz'), findsNothing);
      expect(find.text('120 Hz'), findsOneWidget);
      await tester.ensureVisible(find.text('120 Hz'));
      await tester.tap(find.text('120 Hz'));
      expect(requestedHz, 120);
      expect(tester.takeException(), isNull);
    });

    testWidgets('人设与资料、L0-L3 记忆、数据安全（无重复本地数据）、凭据保险库与通知语言均正常渲染', (
      tester,
    ) async {
      final providers = OxAppProviders();
      addTearDown(providers.dispose);

      // 1. 人设与资料（含 OX.md 与可插拔模块）
      await tester.pumpWidget(wrap(PersonaEditorPage(providers: providers)));
      await tester.pumpAndSettle();
      expect(find.text('人设与资料'), findsOneWidget);
      expect(find.text('OX.md'), findsOneWidget);

      // 2. 记忆 L0-L3 统一分层
      await tester.pumpWidget(
        wrap(MemoryWorkbenchPage(providers: providers)),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('L0'), findsWidgets);
      expect(find.textContaining('L1'), findsWidgets);
      expect(find.textContaining('L2'), findsWidgets);
      expect(find.textContaining('L3'), findsWidgets);

      // 3. 数据安全无冗余「本地数据」卡
      await tester.pumpWidget(wrap(DataSecurityHubPage(providers: providers)));
      await tester.pumpAndSettle();
      expect(find.text('本地数据'), findsNothing);

      // 4. 凭据保险库支持新增凭据
      await tester.pumpWidget(wrap(CredentialsPage(providers: providers)));
      await tester.pumpAndSettle();
      expect(find.text('添加凭据'), findsOneWidget);

      // 5. 通知与语言支持三档语言切换并写回
      await tester.pumpWidget(wrap(NotificationsPage(providers: providers)));
      await tester.pumpAndSettle();
      expect(find.text('通知与语言'), findsOneWidget);
      await tester.tap(find.text('English'));
      await tester.pumpAndSettle();
      expect(providers.appLanguage, equals('en'));
      expect(tester.takeException(), isNull);
    });
  });
}

class _StubTerminalBridge implements OxTerminalBridge {
  final StreamController<OxTerminalEvent> _events =
      StreamController<OxTerminalEvent>.broadcast();

  void dispose() {
    _events.close();
  }

  @override
  bool get isPlatformSupported => true;

  @override
  String get unsupportedReason => '';

  @override
  Stream<OxTerminalEvent> get events => _events.stream;

  @override
  Future<OxTerminalSpawnInfo> createSession({
    required String sessionId,
    String shell = '/system/bin/sh',
    String? cwd,
    String? ubuntuStartupCommand,
    int rows = 24,
    int columns = 80,
    int history = 5000,
  }) async {
    return OxTerminalSpawnInfo(
      sessionId: sessionId,
      pid: 4242,
      shell: shell,
      cwd: cwd ?? '/home',
    );
  }

  @override
  Future<void> writeText(String sessionId, String text) async {}

  @override
  Future<void> sendKey(
    String sessionId, {
    required int key,
    int modifiers = 0,
    bool unicode = false,
  }) async {}

  @override
  Future<void> pasteText(String sessionId, String text) async {}

  @override
  Future<void> resize(
    String sessionId, {
    required int rows,
    required int columns,
  }) async {}

  @override
  Future<OxTerminalFrame?> getFrame(String sessionId, {int scroll = 0}) async =>
      null;

  @override
  Future<bool> stopSession(String sessionId) async => true;

  @override
  Future<bool> closeSession(String sessionId) async => true;

  @override
  Future<String?> getCwd(String sessionId) async => '/home';

  @override
  Future<bool> isAlive(String sessionId) async => true;
}
