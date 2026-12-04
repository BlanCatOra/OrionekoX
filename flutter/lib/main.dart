import 'dart:async';
import 'dart:io' show Directory, File, FileSystemException, Platform;
import 'dart:ui' show AppExitResponse;

import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ox_glass/ox_glass.dart' show OxBackdropMode, OxGlassScope;

import 'app/ox_providers.dart';
import 'app/ox_router.dart';
import 'app/ox_shell.dart';
import 'core/design_tokens/ox_theme_scope.dart';
import 'core/design_tokens/ox_themes.dart';
import 'core/services/migration/ox_legacy_android_migration.dart';
import 'core/services/ox_persistence_service.dart';
import 'core/services/memory/ox_dreaming_scheduler.dart';
import 'core/services/network/ox_app_proxy_runtime.dart';
import 'core/services/phone_display/ox_phone_display_service.dart';
import 'core/services/settings/ox_frame_telemetry.dart';
import 'core/services/settings/ox_system_assistant.dart';
import 'core/widgets/ox_motion.dart';
import 'core/widgets/ox_linux_glass_host.dart';
import 'core/design_tokens/ox_appearance_types.dart';
import 'features/home_shell/variant_switcher.dart';
import 'features/chat/chat_runtime_state.dart';
import 'features/integrations/workflow_runtime.dart';
import 'core/services/workflows/ox_workflow_store.dart';
import 'features/onboarding/first_setup_page.dart';
import 'features/phone_display/ox_phone_display_page.dart';
import 'features/settings/tutorial_page.dart';

@pragma('vm:entry-point')
Future<void> dreamingWorker() async {
  WidgetsFlutterBinding.ensureInitialized();
  await oxRunDreamingWorker();
}

@pragma('vm:entry-point')
Future<void> workflowWorker() async {
  WidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('orionekox/workflows');
  final path = await channel.invokeMethod<String>('files');
  if (path == null) throw StateError('无法定位工作流存储。');
  final persistence = await _openAppPersistence(overrideFilePath: path);
  if (persistence.stateUnavailable) {
    unawaited(OxSystemAssistant.replyChannel.invokeMethod<void>('ready', false));
    channel.setMethodCallHandler((call) async {
      if (call.method == 'showUi') {
        runApp(_OxStateRecovery(
          key: ObjectKey(persistence),
          persistence: persistence,
          onRetry: workflowWorker,
        ));
      }
      if (call.method == 'runDue') return false;
      return null;
    });
    await channel.invokeMethod<void>('ready');
    return;
  }
  final providers = OxAppProviders(persistence: persistence)
    ..restoreFromDisk()
    ..ensureBuiltinTools();
  final chat = OxChatRuntimeController(
    appProviders: providers,
    seedInitialDemo: false,
    seedCardGreeting: false,
    resumeHarness: false,
  );
  providers.ensureWorkflowBackupRestored();
  final workflows = OxWorkflowRuntime(OxWorkflowStore.open(path), chat);
  await workflows.initialize(headless: true, readLegacy: () async => null);
  chat.attachAssistantReply();
  var visible = false;
  await workflows.automation.attach(
    foreground: false,
    display: () {
      if (visible) return;
      visible = true;
      runApp(OxApp(
        persistence: persistence,
        providers: providers,
        workflows: workflows,
      ));
    },
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  OxAppProxyRuntime.installHttpOverrides();
  OxFrameTelemetry.instance.attach();
  final persistence = await _openAppPersistence();
  runApp(
    persistence.stateUnavailable
        ? _OxStateRecovery(
            key: ObjectKey(persistence),
            persistence: persistence,
            onRetry: main,
          )
        : OxApp(persistence: persistence),
  );
}

Future<OxPersistenceService> _openAppPersistence({
  String? overrideFilePath,
}) async {
  final persistence = await OxPersistenceService.create(
    overrideFilePath: overrideFilePath,
  );
  if (persistence.stateUnavailable ||
      !Platform.isAndroid ||
      const String.fromEnvironment('OX_STATE_DIR').isNotEmpty) {
    return persistence;
  }
  final nativeDir = await OxPersistenceService.queryNativeFilesDir();
  if (nativeDir != null && File(persistence.filePath).parent.path == nativeDir) {
    try {
      await OxLegacyAndroidMigration(persistence).run(Directory(nativeDir));
    } on MissingPluginException {
      // 旧宿主将在支持迁移的版本启动后接续。
    } on PlatformException {
      // 源凭据或应用偏好暂不可用，保留现有状态并等待下次启动。
    } on FileSystemException {
      // 源文件读取或目标写入中断时，在下次启动继续。
    } on StateError {
      // 目标在导入期间更新，或凭据尚未落盘。
    }
  }
  return persistence;
}

class _OxStateRecovery extends StatefulWidget {
  const _OxStateRecovery({
    super.key,
    required this.persistence,
    required this.onRetry,
  });

  final OxPersistenceService persistence;
  final Future<void> Function() onRetry;

  @override
  State<_OxStateRecovery> createState() => _OxStateRecoveryState();
}

class _OxStateRecoveryState extends State<_OxStateRecovery> {
  bool _retrying = false;
  String? _error;
  late final _candidates = widget.persistence.stateRecoveryCandidates();

  Future<void> _retry([OxStateRecoveryCandidate? candidate]) async {
    setState(() {
      _retrying = true;
      _error = null;
    });
    try {
      if (candidate != null) widget.persistence.restoreStateCandidate(candidate);
      await widget.onRetry();
    } on StateError catch (error) {
      if (mounted) setState(() => _error = error.message.toString());
    } on FileSystemException {
      if (mounted) setState(() => _error = '恢复未完成，请检查资料目录的访问权限。');
    } finally {
      if (mounted) setState(() => _retrying = false);
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(24),
              children: [
                const Text('无法读取本机数据'),
                if (_candidates.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Text('选择要恢复的文件。恢复前会保留原有资料。'),
                  const SizedBox(height: 8),
                  for (final item in _candidates)
                    ListTile(
                      title: Text(item.name),
                      subtitle: Text(item.modified.toLocal().toString().split('.').first),
                      trailing: OutlinedButton(
                        onPressed: _retrying ? null : () => _retry(item),
                        child: const Text('恢复'),
                      ),
                    ),
                ],
                if (_error case final message?) ...[
                  const SizedBox(height: 12),
                  Text(message),
                ],
                const SizedBox(height: 16),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilledButton(
                    onPressed: _retrying ? null : () => _retry(),
                    child: const Text('重试'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// 应用根节点。
///
/// 新安装可选择配置模型或直接进入 OxShell。已有用户按启动页设置进入。
/// 传入 `--dart-define=OX_START=variants` 直接进入首页四版本画廊，
/// 用于视觉比对，不参与正常启动路径。
class OxApp extends StatefulWidget {
  const OxApp({
    super.key,
    this.persistence,
    this.providers,
    this.router,
    this.workflows,
  });

  static const String startMode =
      String.fromEnvironment('OX_START', defaultValue: 'shell');

  final OxPersistenceService? persistence;
  final OxAppProviders? providers;
  final OxRouter? router;
  final OxWorkflowRuntime? workflows;

  @override
  State<OxApp> createState() => _OxAppState();
}

class _OxAppState extends State<OxApp> with WidgetsBindingObserver {
  static const _tutorialLinks = MethodChannel('orionekox/tutorial_link');
  static const _phoneDisplay = OxPhoneDisplayService();
  static bool _licensesRegistered = false;
  final _navigatorKey = GlobalKey<NavigatorState>();
  final _shellKey = GlobalKey<OxShellState>();
  late final OxRouter _router;
  late final OxPersistenceService _persistence;
  late final OxAppProviders _providers;
  late final bool _ownsRouter;
  late final bool _ownsProviders;
  bool _tutorialLinkOpen = false;
  bool _phoneDisplayOpen = false;
  Timer? _brightnessTimer;
  DateTime? _brightnessDeadline;

  bool get _handlesAndroidLinks =>
      OxApp.startMode != 'variants' && OxSystemAssistant.isAndroid;

  @override
  void initState() {
    super.initState();
    if (!_licensesRegistered) {
      _licensesRegistered = true;
      LicenseRegistry.addLicense(() async* {
        const licenses = {
          'Noto Serif SC': 'assets/fonts/Noto-Serif-SC-OFL.txt',
          'IBM Plex Sans': 'assets/fonts/IBM-Plex-LICENSE.txt',
          'JetBrains Mono': 'assets/fonts/JetBrains-Mono-OFL.txt',
          'Flexoki': 'assets/licenses/Flexoki-MIT.txt',
          'Unicode Character Database': 'assets/licenses/Unicode-License-v3.txt',
        };
        for (final asset in licenses.entries) {
          yield LicenseEntryWithLineBreaks(
            [asset.key],
            await rootBundle.loadString(asset.value),
          );
        }
      });
    }
    WidgetsBinding.instance.addObserver(this);
    OxFrameTelemetry.instance.attach();
    _ownsRouter = widget.router == null;
    _ownsProviders = widget.providers == null;
    _router = widget.router ?? OxRouter();
    _persistence = widget.persistence ??
        (OxPersistenceService()..discardInterruptedWriteSync());
    _providers = widget.providers ?? OxAppProviders(persistence: _persistence);
    final fresh = _providers.persistence?.hasInstallationData == false;
    if (widget.workflows == null) _providers.restoreFromDisk();
    if (fresh &&
        !_providers.onboardingCompleted &&
        !_providers.hasConfiguredProvider) {
      _providers.beginFirstSetup();
    }
    unawaited(OxDreamingScheduler.restore(_providers.memoryStore));
    _applyStartupRoot();
    if (_handlesAndroidLinks) {
      _tutorialLinks.setMethodCallHandler((call) async {
        if (call.method == 'available') unawaited(_openPendingTutorial());
      });
      _phoneDisplay.setPreviewRequestHandler(
        () => unawaited(_openPendingPhoneDisplay()),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_openPendingTutorial());
        unawaited(_openPendingPhoneDisplay());
      });
    }
    // 启动清理上次运行遗留的附件暂存副本。失败不阻断启动。
    unawaited(_providers.cleanHarnessStaging());
  }

  Future<void> _openPendingTutorial() async {
    if (!mounted) return;
    final navigator = _navigatorKey.currentState;
    if (navigator == null) return;
    final bool? pending;
    try {
      pending = await _tutorialLinks.invokeMethod<bool>('takePending');
    } on MissingPluginException {
      return;
    }
    if (pending != true || !mounted || _tutorialLinkOpen) return;
    _tutorialLinkOpen = true;
    try {
      await navigator.push(
        OxSwipeBackRoute<void>(builder: (_) => const OxTutorialPage()),
      );
    } finally {
      _tutorialLinkOpen = false;
    }
  }

  Future<void> _openPendingPhoneDisplay() async {
    final navigator = _navigatorKey.currentState;
    if (!mounted || navigator == null) return;
    if (!await _phoneDisplay.takePendingPreview() ||
        !mounted ||
        !navigator.mounted ||
        _phoneDisplayOpen ||
        (!navigator.canPop() &&
            _router.activeSubEntry?.subRoute == OxSubRouteId.phoneDisplay)) {
      return;
    }
    _phoneDisplayOpen = true;
    try {
      await navigator.push(
        OxSwipeBackRoute<void>(
          builder: (preview) =>
              _shellKey.currentState?.buildPhoneDisplayPage(
                dismissPreview: () => Navigator.of(preview).pop(),
              ) ??
              OxPhoneDisplayPage(providers: _providers),
        ),
      );
    } finally {
      _phoneDisplayOpen = false;
    }
  }

  void _applyStartupRoot() {
    if (_router.lastDeepLink != null) return;
    final rootKey = _providers.defaultStartupRoot;
    if (rootKey == 'terminal') {
      _router.switchTab(OxMainTab.chat);
      _router.pushSubRoute(
        OxSubRouteId.terminal,
        onTab: OxMainTab.chat,
        params: const <String, String>{'origin': 'rail'},
      );
      return;
    }
    if (rootKey == 'devices') {
      _router.switchTab(OxMainTab.settings);
      _router.pushSubRoute(
        OxSubRouteId.crossPlatform,
        onTab: OxMainTab.settings,
        params: const <String, String>{'v4': 'devices'},
      );
      return;
    }
    final targetTab = OxMainTab.values.firstWhere(
      (t) => t.name == rootKey,
      orElse: () => OxMainTab.chat,
    );
    if (_router.tab != targetTab) {
      _router.switchTab(targetTab);
    }
  }

  @override
  void didChangePlatformBrightness() {
    if (_providers.themeController.brightnessMode == OxBrightnessMode.system) {
      setState(() {});
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _providers.themeController.brightnessMode == OxBrightnessMode.sunSchedule) {
      _brightnessDeadline = null;
      setState(() {});
    }
  }

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    await _providers.shutdownDesktopBrowser();
    return AppExitResponse.exit;
  }

  void _refreshBrightnessTimer() {
    final now = DateTime.now();
    final deadline = _providers.themeController.nextBrightnessChange(now);
    if (deadline == _brightnessDeadline) return;
    _brightnessDeadline = deadline;
    _brightnessTimer?.cancel();
    _brightnessTimer = deadline == null
        ? null
        : Timer(deadline.difference(now), () {
            _brightnessDeadline = null;
            if (mounted) setState(() {});
          });
  }

  @override
  void dispose() {
    _brightnessTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    if (_handlesAndroidLinks) {
      _tutorialLinks.setMethodCallHandler(null);
      _phoneDisplay.setPreviewRequestHandler(null);
    }
    if (_ownsRouter) {
      _router.dispose();
    }
    if (_ownsProviders) {
      _providers.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final startInShell = OxApp.startMode != 'variants';

    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        _providers,
        _providers.themeController,
        if (_providers.firstSetupPending) _router,
      ]),
      builder: (context, _) {
        _refreshBrightnessTimer();
        final tokens = _providers.themeController.resolveTokens(
          fontScale: _providers.fontScale,
          bodyLineHeight: _providers.bodyLineHeightOverride,
          highContrast: _providers.highContrast,
        );
        final materialTheme = OxThemes.toMaterialTheme(tokens);
        return OxMotionScope(
          config: _providers.motion,
          child: MaterialApp(
            title: 'OrionekoX',
            navigatorKey: _navigatorKey,
            debugShowCheckedModeBanner: false,
            theme: materialTheme,
            builder: (appContext, navigatorChild) {
              Widget content = navigatorChild ?? const SizedBox.shrink();
              final skin = _providers.themeController.committedConfig;
              final opaque = _providers.highContrast ||
                  MediaQuery.highContrastOf(appContext) ||
                  tokens.glass.blurSigma <= 0 ||
                  skin?.glassStrength == 0 ||
                  skin?.wallpaperBlur == 0 ||
                  skin?.glassTier == OxGlassPerformanceTier.offFallback;
              final reduce = !_providers.motion.physicsEnabled ||
                  MediaQuery.disableAnimationsOf(appContext) ||
                  skin?.glassTier == OxGlassPerformanceTier.balancedStatic;
              final mode = opaque
                  ? OxBackdropMode.opaque
                  : reduce ? OxBackdropMode.blur : OxBackdropMode.refractive;
              content = Platform.isLinux
                  ? OxLinuxGlassHost(mode: mode, child: content)
                  : OxGlassScope(mode: mode, child: content);
              return AnnotatedRegion<SystemUiOverlayStyle>(
                value: OxThemes.systemOverlayStyle(tokens),
                child: OxThemeScope(
                  tokens: tokens,
                  child: content,
                ),
              );
            },
            // 各变体页面用 InkWell 做点击反馈，需要 Material 祖先。
            home: Material(
              type: MaterialType.transparency,
              child: !startInShell
                  ? const HomeVariantSwitcher()
                  : _providers.firstSetupPending && _router.lastDeepLink == null
                  ? FirstSetupPage(providers: _providers)
                  : OxShell(
                      key: _shellKey,
                      router: _router,
                      providers: _providers,
                      workflows: widget.workflows,
                    ),
            ),
          ),
        );
      },
    );
  }
}
