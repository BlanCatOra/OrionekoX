import 'dart:async' show unawaited;
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/credentials/ox_credential_vault.dart';
import 'package:orionekox/core/services/harness/harness.dart';
import 'package:orionekox/core/services/ox_terminal_service.dart';
import 'package:orionekox/core/services/terminal_features/ox_terminal_history_store.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_horizontal_scroll_fade.dart';
import 'package:orionekox/core/widgets/ox_keyboard_action.dart';
import 'package:orionekox/core/design_tokens/ox_palette.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/terminal/ox_terminal_canvas.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';
import 'package:orionekox/features/terminal/terminal_history_page.dart';
import 'package:ox_glass/ox_glass.dart' show OxFloatingDock, OxGlassScope;
import 'package:url_launcher/url_launcher.dart';

class OxUbuntuCliLaunch {
  const OxUbuntuCliLaunch({
    required this.backend,
    required this.directory,
    this.login = false,
  }) : install = false;

  const OxUbuntuCliLaunch.install(this.backend)
    : directory = '',
      login = false,
      install = true;

  final String backend, directory;
  final bool login;
  final bool install;

  static const installLabels = {
    'codex': '安装 Codex 与 Python 3',
    'opencode': '安装 OpenCode',
    'claude': '安装 Claude Code',
    'grok': '安装 Grok Build',
    'pi': '安装 Pi',
    'agy': '安装 Antigravity',
  };

  static const _installPrefix = 'ox-container-install-';

  String? get installerShell => install && installLabels.containsKey(backend)
      ? '$_installPrefix$backend'
      : null;

  static bool isInstallerShell(String shell) =>
      shell.startsWith(_installPrefix) &&
      installLabels.containsKey(shell.substring(_installPrefix.length));

  static bool canOpen(String cli) =>
      cli != 'generic' &&
      cli != 'fake' &&
      oxHarnessBridgeBackends.contains(cli);
  static bool canLogin(String cli) => oxHarnessLoginArguments.containsKey(cli);

  String? get shellCommand {
    final arguments = login ? oxHarnessLoginArguments[backend] : '';
    if (install ||
        !canOpen(backend) ||
        arguments == null ||
        !directory.startsWith('/') ||
        directory.codeUnits.any((c) => c < 32 || c >= 127 && c <= 159)) {
      return null;
    }
    final quoted = directory.replaceAll("'", "'\"'\"'");
    final suffix = arguments.isEmpty ? '' : ' $arguments';
    final command = "cd -- '$quoted' && command $backend$suffix";
    // 给终端的一整行留出回车和行缓冲空间。
    return utf8.encode(command).length < 4095 ? command : null;
  }
}

class TerminalSessionPage extends StatefulWidget {
  const TerminalSessionPage({
    super.key,
    this.providers,
    this.controller,
    this.bridge,
    this.navigationOverlayVisible,
    this.v4ShellMode = false,
    this.ubuntu = false,
    this.ubuntuCli,
    this.onUbuntuInstallerReady,
    this.onReturnToOriginCard,
  });

  final OxAppProviders? providers;
  final OxTerminalController? controller;
  final OxTerminalBridge? bridge;
  final ValueListenable<bool>? navigationOverlayVisible;

  /// 是否作为 v4 外壳下的全黑沉浸式终端页运行（顶栏由外壳统一提供）。
  final bool v4ShellMode;
  final bool ubuntu;
  final OxUbuntuCliLaunch? ubuntuCli;
  final VoidCallback? onUbuntuInstallerReady;

  /// 从对话工具卡进入终端时的返回原卡片回调。
  final VoidCallback? onReturnToOriginCard;

  @override
  State<TerminalSessionPage> createState() => _TerminalSessionPageState();
}

class _TerminalSessionPageState extends State<TerminalSessionPage> {
  late final OxTerminalController _controller;
  late final bool _ownsController;
  bool _v4ExtraKeysExpanded = false;
  final _mainKeysScroll = ScrollController();
  final _keyboardFocusRequests = ValueNotifier(0);
  ({TextStyle style, TextScaler scaler, TextDirection direction})? _keyTextLayout;
  final _keyWidths = <String, double>{};
  OxPtySessionEntry? _installerSession;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller =
        widget.controller ??
        OxTerminalController(
          bridge: widget.bridge,
          defaultShell: widget.ubuntu ? 'ox-container' : '/system/bin/sh',
          onSessionEnded: (entry) => unawaited(_rememberSession(entry)),
        );
    if (_ownsController) {
      widget.providers?.addListener(_syncSettings);
      _syncSettings();
    }
    _controller.addListener(_reportInstallerReady);
    if (widget.ubuntu && _ownsController) {
      final cli = widget.ubuntuCli;
      if (cli == null) {
        _controller.openInitialSession(name: 'Ubuntu');
      } else {
        _openUbuntuCli(cli);
      }
    }
  }

  Future<void> _rememberSession(OxTerminalHistoryEntry entry) async {
    try {
      await widget.providers?.rememberTerminalSessions([entry]);
    } on Exception {
      if (mounted) OxToast.show(context, '终端历史未保存。', tone: OxToastTone.error);
    }
  }

  Future<void> _openUbuntuCli(OxUbuntuCliLaunch cli) async {
    final command = cli.shellCommand;
    final installer = cli.installerShell;
    if (command == null && installer == null) return;
    final label = oxHarnessLabel(cli.backend);
    final cliTitle = cli.login ? '$label 登录' : label;
    try {
      if (installer != null) {
        if (!await _controller.restoreRunning() || !mounted) return;
        final sessions = _controller.sessions;
        final running = sessions.indexWhere(
          (entry) =>
              entry.alive && OxUbuntuCliLaunch.isInstallerShell(entry.shell),
        );
        if (running >= 0) {
          _installerSession = sessions[running];
          _controller.switchSession(running);
          if (sessions[running].shell != installer) {
            OxToast.show(context, '正在运行 ${sessions[running].name}。');
          }
          return;
        }
      }
      final session = await _controller.createNewSession(
        name: installer == null
            ? cliTitle
            : OxUbuntuCliLaunch.installLabels[cli.backend],
        shell: installer,
        ubuntuStartupCommand: command,
      );
      if (installer != null && mounted) {
        _installerSession = session;
        _reportInstallerReady();
      }
    } on Exception {
      if (!mounted || ModalRoute.isCurrentOf(context) == false) return;
      OxToast.show(context, '未能在新终端启动 $label。', tone: OxToastTone.error);
    }
  }

  void _reportInstallerReady() {
    final session = _installerSession;
    if (session == null || session.exitCode == null) return;
    _installerSession = null;
    if (session.exitCode == 0) widget.onUbuntuInstallerReady?.call();
  }

  void _syncSettings() {
    final providers = widget.providers;
    if (providers == null) return;
    _controller.applySettings(
      fontSize: providers.terminalFontSize,
      cursor: providers.terminalCursor,
      scrollback: providers.terminalScrollback,
    );
  }

  @override
  void didUpdateWidget(TerminalSessionPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_ownsController && oldWidget.providers != widget.providers) {
      oldWidget.providers?.removeListener(_syncSettings);
      widget.providers?.addListener(_syncSettings);
      _syncSettings();
    }
  }

  @override
  void dispose() {
    _mainKeysScroll.dispose();
    _keyboardFocusRequests.dispose();
    _controller.removeListener(_reportInstallerReady);
    if (_ownsController) {
      widget.providers?.removeListener(_syncSettings);
      _controller.detach();
    }
    super.dispose();
  }

  List<OxTerminalShortcutItem> get _configuredShortcuts =>
      widget.providers?.terminalShortcuts ?? OxTerminalShortcutItem.defaults();

  bool get _isDesktopTerminal => const {
    TargetPlatform.linux,
    TargetPlatform.windows,
  }.contains(defaultTargetPlatform);

  bool get _canChangeIme =>
      defaultTargetPlatform == TargetPlatform.android &&
      (_controller.activeSession?.alive ?? false);
  String get _imeAction =>
      (_controller.activeSession?.directIme ?? false) ? '切换到候选词输入' : '切换到逐键输入';

  Future<void> _renameSessionDialog(OxPtySessionEntry session) async {
    final next = await OxDialog.prompt(
      context,
      title: '重命名终端',
      label: '输入终端会话名称',
      initialValue: session.name,
      confirmLabel: '保存',
    );
    if (!mounted || next == null) return;
    _controller.renameSession(_controller.sessions.indexOf(session), next);
  }

  Future<void> _closeV4Session(OxPtySessionEntry session) async {
    final active = _controller.activeSession;
    final inputEpoch = _controller.inputEpoch;
    if (!await _controller.closeSession(_controller.sessions.indexOf(session)) ||
        !mounted ||
        active == null ||
        identical(active, session) ||
        !_isDesktopTerminal) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !active.alive ||
          !identical(_controller.activeSession, active) ||
          _controller.inputEpoch != inputEpoch) {
        return;
      }
      _keyboardFocusRequests.value++;
    });
  }

  Future<void> _handlePasswordShortcut() async {
    final terminal = _controller.activeSession;
    if (terminal == null || !terminal.alive) return;
    bool isCurrent() => mounted && terminal.alive &&
        identical(terminal, _controller.activeSession);

    if (_controller.isPasswordActionAvailable) {
      await _controller.fillConfiguredSecret();
      return;
    }
    final vaultEntries = (widget.providers?.customVaultEntries ?? const [])
        .where((entry) => entry.secret.isNotEmpty && !isOxVaultWrapped(entry.secret))
        .toList();
    Future<void> enterPassword() async {
      if (!isCurrent()) return;
      final manual = await OxDialog.prompt(
        context,
        title: '输入终端密码',
        label: '密码',
        obscureText: true,
        confirmLabel: '发送',
      );
      if (isCurrent() && manual != null && manual.isNotEmpty) {
        await _controller.fillSecretText(manual);
      }
    }
    if (vaultEntries.isEmpty) {
      await enterPassword();
      return;
    }
    if (!isCurrent()) return;
    final picked = await OxSheet.show<({OxCustomVaultEntry? entry})>(
      context,
      title: '选择凭据填充',
      child: Builder(
        builder: (ctx) {
          final t = OxThemeScope.of(ctx);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final e in vaultEntries)
                OxListTile(
                  title: e.name,
                  subtitle: e.scope,
                  onTap: () => Navigator.of(ctx).pop((entry: e)),
                ),
              SizedBox(height: t.spacing.xs),
              OxButton(
                label: '临时输入一次密码',
                tone: OxButtonTone.secondary,
                expanded: true,
                onPressed: () => Navigator.of(ctx).pop((entry: null)),
              ),
            ],
          );
        },
      ),
    );
    if (!isCurrent() || picked == null) return;
    final entry = picked.entry;
    if (entry == null) {
      await enterPassword();
    } else if (widget.providers?.customVaultEntries.any((row) => identical(row, entry)) == true) {
      await _controller.fillSecretText(entry.secret);
    }
  }

  Future<void> _triggerShortcutItem(OxTerminalShortcutItem item) async {
    if (item.sequence != '__SECRET__' &&
        _controller.activeSession?.alive == true &&
        const {TargetPlatform.linux, TargetPlatform.windows}
            .contains(defaultTargetPlatform)) {
      _keyboardFocusRequests.value++;
    }
    if (item.sequence == '__CTRL__') {
      _controller.tapModifier('Ctrl');
      return;
    }
    if (item.sequence == '__ALT__') {
      _controller.tapModifier('Alt');
      return;
    }
    if (item.sequence == '__PASTE__') {
      await _controller.pasteFromClipboard();
      return;
    }
    if (item.sequence == '__SECRET__') {
      await _handlePasswordShortcut();
      return;
    }
    await _controller.sendCustomSequence(item.sequence);
  }

  bool _showsWallpaper(BuildContext context) =>
      OxGlobalWallpaperScope.isActive(context) &&
      widget.providers?.highContrast != true &&
      !MediaQuery.highContrastOf(context);

  @override
  Widget build(BuildContext context) {
    if (widget.v4ShellMode) {
      return _buildV4FullBleedTerminal(context);
    }

    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final merged = Listenable.merge(<Listenable?>[
      _controller,
      widget.providers,
    ]);

    return AnimatedBuilder(
      animation: merged,
      builder: (context, _) {
        final sessions = _controller.sessions;
        final current = _controller.activeSession;

        final wallpaper = _showsWallpaper(context);
        return Scaffold(
          backgroundColor: wallpaper ? Colors.transparent : t.colors.canvas,
          body: DecoratedBox(
            decoration: BoxDecoration(gradient: wallpaper ? null : t.canvasGradient),
            child: SafeArea(
              child: Column(
                children: [
                  _buildTopBar(t, current),
                  if (!_controller.isPlatformSupported) _buildPlatformNotice(t),
                  if (sessions.isNotEmpty) _buildSessionTabs(t, sessions),
                  if (current != null) _buildStatusRow(t, current),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: sp.pageHorizontal,
                        vertical: sp.xs,
                      ),
                      child: current == null
                          ? (_controller.needsPowerShell ? _buildPowerShellSetup(t) : _buildEmptyState(t))
                          : OxTerminalCanvas(
                              key: ValueKey<String>(
                                'tty_canvas_${current.id}_${_controller.inputEpoch}',
                              ),
                              wallpaperBehind: wallpaper,
                              navigationOverlayVisible: widget.navigationOverlayVisible,
                              keyboardFocusRequests: _keyboardFocusRequests,
                              controller: _controller,
                            ),
                    ),
                  ),
                  if (current != null) _buildShortcutDock(t, current),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildV4FullBleedTerminal(BuildContext context) {
    final t = OxThemeScope.of(context);
    final media = MediaQuery.of(context);
    final safeBottom = media.padding.bottom;
    final keyboardBottom = media.viewInsets.bottom;
    final effectiveBottom = keyboardBottom > safeBottom
        ? keyboardBottom
        : safeBottom;
    final merged = Listenable.merge(<Listenable?>[
      _controller,
      widget.providers,
    ]);

    return AnimatedBuilder(
      animation: merged,
      builder: (context, _) {
        final sessions = _controller.sessions;
        final current = _controller.activeSession;
        final occupiedBy = current?.occupiedByAgentName;
        final shortcuts = _configuredShortcuts
            .where((key) => key.enabled)
            .toList();

        final wallpaper = _showsWallpaper(context);
        return ColoredBox(
          color: wallpaper
              ? OxPalette.ptyCanvas.withValues(alpha: 0.70)
              : OxPalette.ptyCanvas,
          child: Padding(
            padding: EdgeInsets.only(bottom: effectiveBottom),
            child: LayoutBuilder(
              builder: (context, constraints) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (occupiedBy != null && occupiedBy.isNotEmpty)
                    _buildV4OccupancyBanner(t, occupiedBy),
                  if (sessions.length > 1)
                    _buildV4DarkSessionStrip(t, sessions),
                  Expanded(
                    key: const ValueKey('terminal-canvas'),
                    child: current == null
                        ? (_controller.needsPowerShell ? _buildPowerShellSetup(t) : _buildV4DarkEmptyState(t))
                        : ExcludeFocus(
                            excluding: _isDesktopTerminal &&
                                !current.alive &&
                                !current.starting,
                            child: RepaintBoundary(
                              child: OxTerminalCanvas(
                                key: ValueKey<String>(
                                  'tty_v4_${current.id}_${_controller.inputEpoch}',
                                ),
                                controller: _controller,
                                v4FullBleed: true,
                                wallpaperBehind: wallpaper,
                                navigationOverlayVisible:
                                    widget.navigationOverlayVisible,
                                keyboardFocusRequests: _keyboardFocusRequests,
                              ),
                            ),
                          ),
                  ),
                  if (widget.onReturnToOriginCard != null)
                    Padding(
                      padding: EdgeInsets.fromLTRB(t.spacing.pageHorizontal, 4, t.spacing.pageHorizontal, 6),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        widthFactor: 1,
                        heightFactor: 1,
                        child: _buildV4ReturnOriginPill(t),
                      ),
                    ),
                  if (_isDesktopTerminal && current != null && !current.alive)
                    _buildV4InactiveSessionFooter(t, current)
                  else if (shortcuts.isNotEmpty &&
                      (!_isDesktopTerminal || current?.alive == true))
                    Padding(
                      padding: EdgeInsets.fromLTRB(t.spacing.pageHorizontal, 2, t.spacing.pageHorizontal, 14),
                      child: _buildV4FloatingGlassKeys(
                        shortcuts,
                        maxExpandedHeight: (constraints.maxHeight * 0.35).clamp(
                          0.0,
                          144.0,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildV4InactiveSessionFooter(
    OxThemeTokens t,
    OxPtySessionEntry session,
  ) {
    final state = (session.starting, session.exitCode, session.errorMessage);
    final label = switch (state) {
      (true, _, _) => '正在启动终端',
      (_, final int code, _) when code >= 0 => '退出码 $code',
      (_, _, final String error) when session.pid < 0 => '终端启动失败。$error',
      _ => '终端已退出',
    };
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: t.spacing.pageHorizontal,
        vertical: t.spacing.sm,
      ),
      decoration: const BoxDecoration(
        color: OxPalette.ptyBarSurface,
        border: Border(top: BorderSide(color: OxPalette.ptyBorderSubtle)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: t.spacing.md,
        runSpacing: t.spacing.xs,
        children: [
          Semantics(
            liveRegion: true,
            excludeSemantics: true,
            label: session.exitCode != null && session.exitCode! >= 0
                ? '终端已退出，$label'
                : label,
            child: Text(
              label,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: t.typography.body.copyWith(color: OxPalette.ptyInkPrimary),
            ),
          ),
          if (session.pid > 0 || session.exitCode != null)
            OxThemeScope(
              tokens: t.copyWith(
                brightness: Brightness.dark,
                colors: t.colors.copyWith(
                  canvas: OxPalette.ptyBarSurface,
                  surfaceTinted: OxPalette.ptyInkPrimary.withValues(alpha: 0.07),
                  accent: OxPalette.ptyInkMuted,
                  accentInk: OxPalette.ptyInkPrimary,
                ),
              ),
              child: OxButton(
                label: '关闭会话',
                tone: OxButtonTone.tintedCapsule,
                size: OxButtonSize.compact,
                onPressed: () => unawaited(_closeV4Session(session)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildV4OccupancyBanner(OxThemeTokens t, String agentName) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: const BoxDecoration(
        color: Color(0xFF17221B),
        border: Border(bottom: BorderSide(color: Color(0x334ADE80))),
      ),
      child: Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: const BoxDecoration(
              color: Color(0xFF4ADE80),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '当前由 $agentName 占用中',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.typography.mono.copyWith(
                fontSize: t.typography.sp(11.5, max: 15.5),
                fontWeight: FontWeight.w600,
                color: const Color(0xFFBBF7D0),
              ),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _controller.setActiveOccupiedBy(null),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              child: Text(
                '释放',
                style: t.typography.mono.copyWith(
                  fontSize: t.typography.sp(11.5, max: 15.5),
                  color: const Color(0xFF86EFAC),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildV4DarkSessionStrip(
    OxThemeTokens t,
    List<OxPtySessionEntry> sessions,
  ) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: t.spacing.pageHorizontal, vertical: 6),
      decoration: const BoxDecoration(
        color: Color(0xFF111210),
        border: Border(bottom: BorderSide(color: Color(0x17FFFFFF))),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final session in sessions) ...[
              if (!identical(session, sessions.first)) const SizedBox(width: 6),
              _V4SessionTabChip(
                key: ValueKey(session.id),
                name: session.name,
                label:
                    '${session.name}${session.occupiedByAgentName != null ? ' · ${session.occupiedByAgentName}' : ''}${session.alive ? '' : ' · 已退出'}',
                folder: defaultTargetPlatform == TargetPlatform.linux ? session.cwd : '',
                selected: identical(session, _controller.activeSession),
                onTap: () => _controller.switchSession(_controller.sessions.indexOf(session)),
                onLongPress: () => _renameSessionDialog(session),
                onClose: () => unawaited(_closeV4Session(session)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildV4DarkEmptyState(OxThemeTokens t) {
    final supported = _controller.isPlatformSupported;
    const quickHints = <String>['Esc', 'Ctrl', 'Tab', '↑', '↓'];
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 16, 22, 84),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFF121412),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0x24FFFFFF)),
              boxShadow: const <BoxShadow>[
                BoxShadow(
                  color: Color(0x52000000),
                  blurRadius: 24,
                  offset: Offset(0, 10),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  decoration: const BoxDecoration(
                    color: Color(0xFF171A17),
                    border: Border(
                      bottom: BorderSide(color: Color(0x18FFFFFF)),
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: supported
                              ? const Color(0xFF4ADE80)
                              : const Color(0xFFF59E0B),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          supported
                              ? 'LOCAL PTY · STANDBY'
                              : 'LOCAL PTY · UNAVAILABLE',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.typography.mono.copyWith(
                            fontSize: t.typography.sp(10.5, max: 14.5),
                            letterSpacing: 0.9,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFFA6A39B),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'UTF-8',
                        style: t.typography.mono.copyWith(
                          fontSize: t.typography.sp(10.5, max: 14.5),
                          color: const Color(0xFF7D7B74),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        supported
                            ? (_controller.attachError ?? '暂无活动终端会话')
                            : '当前环境无原生 PTY 桥接',
                        style: t.typography.mono.copyWith(
                          fontSize: t.typography.sp(15.5, max: 21.4),
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFFEEECE4),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        supported
                            ? (_controller.attachError == null
                                  ? '创建本地 Shell 后，轻点终端画布即可使用系统输入法。'
                                  : '点下方按钮重新读取终端。')
                            : _controller.unsupportedReason,
                        style: t.typography.mono.copyWith(
                          fontSize: t.typography.sp(12.5, max: 17.2),
                          height: 1.58,
                          color: const Color(0xFFA8A49B),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final keyLabel in quickHints)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3.5,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF1C201C),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: const Color(0x26FFFFFF),
                                ),
                              ),
                              child: Text(
                                keyLabel,
                                style: t.typography.mono.copyWith(
                                  fontSize: t.typography.sp(11, max: 15.2),
                                  color: const Color(0xFFC8C5BC),
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (supported) ...[
                        const SizedBox(height: 18),
                        OxKeyboardAction(
                          onActivate: _isDesktopTerminal
                              ? _controller.createNewSession
                              : null,
                          surfaceColor: t.colors.accent,
                          borderRadius: BorderRadius.circular(11),
                          child: Semantics(
                            button: true,
                            label: '创建本地终端会话',
                            child: OxPressScale(
                              onTap: _controller.createNewSession,
                              child: Container(
                                width: double.infinity,
                                constraints: const BoxConstraints(minHeight: 44),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 10,
                                ),
                                decoration: BoxDecoration(
                                  color: t.colors.accent,
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  '+ 创建本地 Shell 会话',
                                  style: t.typography.body.copyWith(
                                    fontSize: t.typography.sp(13.5, max: 18.6),
                                    fontWeight: FontWeight.w600,
                                    color: t.colors.accentOn,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildV4ReturnOriginPill(OxThemeTokens t) {
    final pill = Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xE030281E),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0xFF6D5A47)),
      ),
      child: Text(
        '‹ 回到工具卡',
        style: t.typography.resolvedBodyReading.copyWith(
          fontSize: t.typography.sp(13.5, max: 18.6),
          height: 1.2,
          color: const Color(0xFFF2DFCC),
        ),
      ),
    );

    return Semantics(
      button: true,
      label: '回到工具卡',
      child: OxPressScale(
        onTap: widget.onReturnToOriginCard,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            boxShadow: const [
              BoxShadow(
                color: Color(0x66000000),
                blurRadius: 18,
                offset: Offset(0, 5),
              ),
            ],
          ),
          child: OxGlassScope.allowsBlur(context)
              ? ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: BackdropFilter(
                    filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                    child: pill,
                  ),
                )
              : pill,
        ),
      ),
    );
  }

  Widget _buildV4FloatingGlassKeys(
    List<OxTerminalShortcutItem> shortcuts, {
    required double maxExpandedHeight,
  }) {
    final ctrlLocked = _controller.ctrlState == OxModifierState.locked;
    final altLocked = _controller.altState == OxModifierState.locked;
    final motion = OxMotionScope.of(context);
    final primaryKeys = shortcuts.where((k) => k.primary).toList();
    final expandedKeys = shortcuts.where((k) => !k.primary).toList();

    _V4DarkKeyButton buildKey(OxTerminalShortcutItem item) {
      final isCtrl = item.sequence == '__CTRL__';
      final isAlt = item.sequence == '__ALT__';
      final label = isCtrl
          ? (ctrlLocked ? 'Ctrl·锁' : item.label)
          : isAlt
          ? (altLocked ? 'Alt·锁' : item.label)
          : item.label;
      return _V4DarkKeyButton(
        label: label,
        tooltip: item.label,
        modifier: switch (item.sequence) {
          '__CTRL__' => _controller.ctrlState,
          '__ALT__' => _controller.altState,
          _ => null,
        },
        onTap: () => _triggerShortcutItem(item),
      );
    }

    final expandedButtons = <_V4DarkKeyButton>[
      ...expandedKeys.map(buildKey),
      if (_canChangeIme)
        _V4DarkKeyButton(
          label: (_controller.activeSession?.directIme ?? false) ? '候选' : '逐键',
          tooltip: _imeAction,
          semanticLabel: _imeAction,
          onTap: _controller.toggleDirectIme,
        ),
    ];
    final keyLayout = (
      style: _V4DarkKeyButton.labelStyle(OxThemeScope.of(context)),
      scaler: MediaQuery.textScalerOf(context),
      direction: Directionality.of(context),
    );
    if (_keyTextLayout != keyLayout) {
      _keyTextLayout = keyLayout;
      _keyWidths.clear();
    }
    double minimumWidth(String label) => _keyWidths.putIfAbsent(label, () {
      final text = TextPainter(
        text: TextSpan(text: label, style: keyLayout.style),
        textDirection: keyLayout.direction,
        textScaler: keyLayout.scaler,
        maxLines: 1,
      )..layout();
      final width = math.max(44.0, text.width.ceilToDouble() + 18);
      text.dispose();
      return width;
    });

    final toggleLabel = _v4ExtraKeysExpanded ? '收起' : '更多';
    final toggleWidth = math.max(minimumWidth('收起'), minimumWidth('更多'));

    Widget keyRow(List<Widget> keys, double Function(int) widthOf) => Row(
      children: [
        for (final (index, key) in keys.indexed) ...[
          if (index > 0) const SizedBox(width: 4),
          SizedBox(width: widthOf(index), child: key),
        ],
      ],
    );

    return OxFloatingDock(
      padding: const EdgeInsets.all(4),
      borderRadius: BorderRadius.circular(14),
      backgroundColor: const Color(0xBC1C1D1C),
      borderColor: const Color(0x24FFFFFF),
      topHighlightColor: Colors.transparent,
      blurSigma: 10,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final mainKeys = primaryKeys.map(buildKey).toList();
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              OxAnimatedSize(
                duration: motion.scale(OxMotionSpec.inPageMoveDuration),
                curve: OxMotionSpec.inPageMoveCurve,
                alignment: Alignment.bottomCenter,
                child: (_v4ExtraKeysExpanded && expandedButtons.isNotEmpty)
                    ? ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: maxExpandedHeight,
                        ),
                        child: SingleChildScrollView(
                          key: const ValueKey('terminal-expanded-keys'),
                          primary: false,
                          padding: const EdgeInsets.only(bottom: 4),
                          child: SizedBox(
                            width: constraints.maxWidth,
                            child: Wrap(
                              spacing: 4,
                              runSpacing: 4,
                              children: [
                                for (final key in expandedButtons)
                                  SizedBox(
                                    width: math.min(minimumWidth(key.label), constraints.maxWidth),
                                    child: key,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
              Row(
                children: [
                  Expanded(
                    child: mainKeys.isEmpty
                        ? const SizedBox.shrink()
                        : LayoutBuilder(
                            builder: (context, constraints) {
                              final widths = [
                                for (final key in mainKeys)
                                  math.min(
                                    minimumWidth(key.label),
                                    constraints.maxWidth,
                                  ),
                              ];
                              final rowWidth =
                                  widths.reduce((a, b) => a + b) +
                                  (widths.length - 1) * 4;
                              if (rowWidth <= constraints.maxWidth) {
                                final extra =
                                    (constraints.maxWidth - rowWidth) /
                                    widths.length;
                                return keyRow(
                                  mainKeys,
                                  (i) => widths[i] + extra,
                                );
                              }
                              return OxHorizontalScrollFade(
                                controller: _mainKeysScroll,
                                child: SingleChildScrollView(
                                  key: const ValueKey('terminal-primary-keys'),
                                  controller: _mainKeysScroll,
                                  scrollDirection: Axis.horizontal,
                                  primary: false,
                                  child: keyRow(mainKeys, (i) => widths[i]),
                                ),
                              );
                            },
                          ),
                  ),
                  if (expandedButtons.isNotEmpty) ...[
                    if (primaryKeys.isNotEmpty) const SizedBox(width: 4),
                    SizedBox(
                      width: toggleWidth,
                      child: _V4DarkKeyButton(
                        label: toggleLabel,
                        semanticLabel: _v4ExtraKeysExpanded
                            ? '收起扩展快捷键'
                            : '展开扩展快捷键',
                        tooltip: '展开或收起扩展快捷键栏',
                        subtleActive: _v4ExtraKeysExpanded,
                        onTap: () => setState(
                          () => _v4ExtraKeysExpanded = !_v4ExtraKeysExpanded,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildTopBar(OxThemeTokens t, OxPtySessionEntry? current) {
    final sp = t.spacing;
    final c = t.colors;
    final subtitle = current == null
        ? (_controller.isPlatformSupported
              ? '本地 PTY 就绪 · 点击新建会话'
              : '桌面端无原生 PTY 桥接')
        : '${current.shell} · PID ${current.pid > 0 ? current.pid : '-'}';

    return Container(
      height: sp.topBarHeight,
      padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          if (widget.ubuntu)
            IconButton(
              tooltip: '返回',
              icon: const Icon(Icons.chevron_left_rounded),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.ubuntu ? 'Ubuntu 终端' : '终端与工作空间',
                  style: t.typography.topBarTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  subtitle,
                  style: t.typography.topBarSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          if (widget.providers != null)
            OxIconButton(
              icon: Icons.history_rounded,
              tooltip: '终端历史',
              semanticLabel: '终端历史',
              onPressed: () => Navigator.of(context).push<void>(
                OxPageRoute<void>(builder: (_) => TerminalHistoryPage(
                  providers: widget.providers,
                  controller: _controller,
                )),
              ),
            ),
          OxButton(
            label: '新会话',
            icon: Icons.add_rounded,
            tone: OxButtonTone.tintedCapsule,
            size: OxButtonSize.compact,
            onPressed: _controller.isPlatformSupported
                ? () => _controller.createNewSession()
                : null,
          ),
        ],
      ),
    );
  }

  Widget _buildPlatformNotice(OxThemeTokens t) {
    final sp = t.spacing;
    return Container(
      width: double.infinity,
      margin: EdgeInsets.fromLTRB(
        sp.pageHorizontal,
        sp.xs,
        sp.pageHorizontal,
        0,
      ),
      padding: EdgeInsets.symmetric(horizontal: sp.md, vertical: sp.sm),
      decoration: BoxDecoration(
        color: t.colors.surfaceSubtle,
        borderRadius: t.radius.cardBorderRadius,
        border: Border.all(color: t.colors.border),
      ),
      child: Row(
        children: [
          const OxBadge(label: '能力状态', tone: OxBadgeTone.neutral),
          SizedBox(width: sp.sm),
          Expanded(
            child: Text(
              _controller.unsupportedReason,
              style: t.typography.bodyMuted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSessionTabs(OxThemeTokens t, List<OxPtySessionEntry> sessions) {
    final sp = t.spacing;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(
        sp.pageHorizontal,
        sp.xs,
        sp.pageHorizontal,
        0,
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: List<Widget>.generate(sessions.length, (i) {
            final s = sessions[i];
            final active = i == _controller.activeIndex;
            return Padding(
              padding: EdgeInsets.only(right: sp.xs),
              child: OxButton(
                label: '${s.name}${s.alive || s.starting ? '' : ' (已退出)'}',
                tone: active ? OxButtonTone.primary : OxButtonTone.secondary,
                onPressed: () => _controller.switchSession(i),
              ),
            );
          }),
        ),
      ),
    );
  }

  Widget _buildStatusRow(OxThemeTokens t, OxPtySessionEntry current) {
    final sp = t.spacing;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        sp.pageHorizontal,
        sp.xs,
        sp.pageHorizontal,
        0,
      ),
      child: Wrap(
        spacing: sp.xs,
        runSpacing: sp.xs,
        children: [
          OxBadge(
            label: switch ((current.starting, current.alive, current.exitCode)) {
              (true, _, _) => '正在启动',
              (_, true, _) => 'PTY 运行中',
              (_, _, final int code) when code >= 0 => '已退出 ($code)',
              _ => '已退出',
            },
            tone: current.alive ? OxBadgeTone.success : OxBadgeTone.warning,
          ),
          if (widget.ubuntu && !current.starting)
            OxButton(
              label: current.alive ? '结束会话' : '关闭标签',
              tone: current.alive ? OxButtonTone.danger : OxButtonTone.ghost,
              onPressed: current.alive
                  ? _controller.stopActiveSession
                  : () => _controller.closeSession(_controller.activeIndex),
            ),
          if (current.occupiedByAgentName != null &&
              current.occupiedByAgentName!.isNotEmpty)
            OxBadge(
              label: '${current.occupiedByAgentName} 占用中',
              tone: OxBadgeTone.accent,
            ),
          if (_controller.displayPaused)
            const OxBadge(label: '显示已暂停', tone: OxBadgeTone.warning),
          if (_controller.ctrlState != OxModifierState.off)
            OxBadge(
              label: _controller.ctrlState == OxModifierState.locked
                  ? 'CTRL 锁定'
                  : 'CTRL 单次',
              tone: OxBadgeTone.accent,
            ),
          if (_controller.altState != OxModifierState.off)
            OxBadge(
              label: _controller.altState == OxModifierState.locked
                  ? 'ALT 锁定'
                  : 'ALT 单次',
              tone: OxBadgeTone.accent,
            ),
          if (current.errorMessage != null)
            OxBadge(label: current.errorMessage!, tone: OxBadgeTone.danger),
        ],
      ),
    );
  }

  Widget _buildPowerShellSetup(OxThemeTokens t) {
    Future<void> openGuide() async {
      final opened = await launchUrl(
        Uri.parse('https://learn.microsoft.com/powershell/scripting/install/install-powershell-on-windows#install-the-msi-package'),
        mode: LaunchMode.externalApplication,
      );
      if (!opened && mounted) OxToast.show(context, '无法打开安装指南');
    }

    return Center(
      child: SingleChildScrollView(
        padding: EdgeInsets.all(t.spacing.pageHorizontal),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: OxCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('安装 PowerShell 7', style: t.typography.sectionTitle),
                SizedBox(height: t.spacing.xs),
                Text('选择本机架构的安装包，安装后打开终端。', style: t.typography.bodyMuted),
                SizedBox(height: t.spacing.lg),
                Wrap(
                  spacing: t.spacing.sm,
                  runSpacing: t.spacing.sm,
                  children: [
                    OxButton(label: '安装指南', onPressed: openGuide),
                    OxButton(
                      label: '重新打开终端',
                      tone: OxButtonTone.secondary,
                      onPressed: _controller.openInitialSession,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(OxThemeTokens t) {
    if (!_controller.isPlatformSupported) {
      return Center(
        child: OxCard(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('当前环境不支持原生 PTY', style: t.typography.sectionTitle),
              SizedBox(height: t.spacing.xs),
              Text(
                _controller.unsupportedReason,
                style: t.typography.bodyMuted,
              ),
            ],
          ),
        ),
      );
    }
    return Center(
      child: OxEmptyState(
        title: '暂无终端会话',
        actionHint:
            _controller.attachError ?? '点击「+ 新会话」创建真实本地终端会话，点击终端屏幕直接唤起输入法。',
        actionLabel: '创建本地 Shell',
        onAction: () => _controller.createNewSession(),
      ),
    );
  }

  Widget _buildShortcutDock(OxThemeTokens t, OxPtySessionEntry current) {
    final sp = t.spacing;
    final c = t.colors;
    final configured = _configuredShortcuts.where((k) => k.enabled).toList();
    final primaryKeys = configured.where((k) => k.primary).toList();
    final expandedKeys = configured.where((k) => !k.primary).toList();

    return Container(
      padding: EdgeInsets.fromLTRB(
        sp.pageHorizontal,
        sp.xs,
        sp.pageHorizontal,
        sp.sm,
      ),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final item in primaryKeys)
                        Padding(
                          padding: EdgeInsets.only(right: sp.xs),
                          child: _buildShortcutItemCap(item),
                        ),
                    ],
                  ),
                ),
              ),
              OxButton(
                label: _controller.shortcutCollapsed ? '展开' : '收起',
                tone: OxButtonTone.ghost,
                onPressed: _controller.toggleShortcutCollapsed,
              ),
            ],
          ),
          if (!_controller.shortcutCollapsed) ...[
            SizedBox(height: sp.xs),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final item in expandedKeys)
                    Padding(
                      padding: EdgeInsets.only(right: sp.xs),
                      child: _buildShortcutItemCap(item),
                    ),
                  if (_canChangeIme)
                    OxButton(
                      label: _imeAction,
                      tone: OxButtonTone.secondary,
                      onPressed: _controller.toggleDirectIme,
                    ),
                  OxButton(
                    label: _controller.displayPaused ? '恢复' : '暂停',
                    tone: OxButtonTone.ghost,
                    onPressed: _controller.toggleDisplayPaused,
                  ),
                  if (!widget.ubuntu && current.alive)
                    OxButton(
                      label: '停止',
                      tone: OxButtonTone.danger,
                      onPressed: _controller.stopActiveSession,
                    ),
                  if (!widget.ubuntu)
                    OxButton(
                      label: '关闭',
                      tone: OxButtonTone.ghost,
                      onPressed: () =>
                          _controller.closeSession(_controller.activeIndex),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildShortcutItemCap(OxTerminalShortcutItem item) {
    if (item.sequence == '__CTRL__') {
      final active = _controller.ctrlState != OxModifierState.off;
      return OxButton(
        label: _controller.ctrlState == OxModifierState.locked
            ? 'Ctrl·锁'
            : item.label,
        tone: active ? OxButtonTone.primary : OxButtonTone.secondary,
        onPressed: () => _triggerShortcutItem(item),
      );
    }
    if (item.sequence == '__ALT__') {
      final active = _controller.altState != OxModifierState.off;
      return OxButton(
        label: _controller.altState == OxModifierState.locked
            ? 'Alt·锁'
            : item.label,
        tone: active ? OxButtonTone.primary : OxButtonTone.secondary,
        onPressed: () => _triggerShortcutItem(item),
      );
    }
    return OxButton(
      label: item.label,
      tone: OxButtonTone.secondary,
      onPressed: () => _triggerShortcutItem(item),
    );
  }
}

class _V4DarkKeyButton extends StatelessWidget {
  const _V4DarkKeyButton({
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.semanticLabel,
    this.modifier,
    this.subtleActive = false,
  });

  final String label;
  final String tooltip;
  final VoidCallback onTap;
  final String? semanticLabel;
  final OxModifierState? modifier;
  final bool subtleActive;

  static TextStyle labelStyle(OxThemeTokens theme) => theme.typography.mono
      .copyWith(inherit: false, fontSize: theme.typography.sp(12.5, max: 17.2), height: 1.15);

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final latched = modifier != null && modifier != OxModifierState.off;
    final bg = latched
        ? const Color(0xFF9E4F33)
        : (subtleActive ? const Color(0x28FFFFFF) : const Color(0x12FFFFFF));
    final fg = (latched || subtleActive)
        ? const Color(0xFFFFFFFF)
        : const Color(0xFFECE8DF);

    return Semantics(
      container: true,
      excludeSemantics: true,
      button: true,
      toggled: modifier == null ? null : latched,
      value: switch (modifier) {
        OxModifierState.oneshot => '仅下一次',
        OxModifierState.locked => '锁定',
        _ => null,
      },
      label: semanticLabel ?? tooltip,
      onTap: onTap,
      child: OxFluidTooltip(
        message: tooltip,
        child: OxPressScale(
          pressedScale: 0.94,
          onTap: onTap,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(8),
            ),
            alignment: Alignment.center,
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: labelStyle(t).copyWith(color: fg),
            ),
          ),
        ),
      ),
    );
  }
}

class _V4SessionTabChip extends StatelessWidget {
  const _V4SessionTabChip({
    super.key,
    required this.name,
    required this.label,
    required this.folder,
    required this.selected,
    required this.onTap,
    required this.onClose,
    this.onLongPress,
  });

  final String name, label, folder;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onClose;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
      decoration: BoxDecoration(
        color: selected ? const Color(0xFF28241E) : const Color(0x14FFFFFF),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: selected ? const Color(0xFF8C543A) : const Color(0x1FFFFFFF),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            button: true,
            selected: selected,
            child: OxKeyboardAction(
              onActivate: onTap,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                onLongPress: onLongPress,
                child: Tooltip(
                  message: folder,
                  excludeFromSemantics: true,
                  triggerMode: TooltipTriggerMode.manual,
                  child: Text(
                    label,
                    style: t.typography.mono.copyWith(
                      fontSize: t.typography.sp(11.5, max: 15.9),
                      color: selected
                          ? const Color(0xFFF2E5D5)
                          : const Color(0xFFB4AEA3),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Semantics(
            button: true,
            label: '关闭终端 $name',
            child: OxKeyboardAction(
              onActivate: onClose,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onClose,
                child: const Padding(
                  padding: EdgeInsets.all(2),
                  child: Icon(Icons.close, size: 13, color: Color(0xFF9A948A)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
