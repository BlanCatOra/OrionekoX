import 'dart:async' show unawaited;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_lifecycle.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_v4_drawer.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_themes.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/settings/ox_device_discovery.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/about/about_page.dart';
import 'package:orionekox/features/about/accessibility_page.dart';
import 'package:orionekox/features/about/feedback_logs_page.dart';
import 'package:orionekox/features/about/shortcuts_page.dart';
import 'package:orionekox/features/about/update_check_page.dart';
import 'package:orionekox/features/agent/agent_detail_page.dart';
import 'package:orionekox/features/agent/agent_stats_page.dart';
import 'package:orionekox/features/agent/agent_template_page.dart';
import 'package:orionekox/features/agent/agent_workspace_page.dart';
import 'package:orionekox/features/agent/persona_editor_page.dart';
import 'package:orionekox/features/agent/personality_quiz_page.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';
import 'package:orionekox/features/appearance/font_settings_page.dart';
import 'package:orionekox/features/appearance/motion_settings_page.dart';
import 'package:orionekox/features/appearance/theme_editor_page.dart';
import 'package:orionekox/features/appearance/wallpaper_page.dart';
import 'package:orionekox/features/backup/backup_page.dart';
import 'package:orionekox/features/chat/attachments_page.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/message_branches_page.dart';
import 'package:orionekox/features/chat/message_detail_page.dart';
import 'package:orionekox/features/chat/quote_forward_page.dart';
import 'package:orionekox/features/chat/session_list_page.dart';
import 'package:orionekox/features/chat/session_settings_page.dart';
import 'package:orionekox/features/collection/collection_page.dart';
import 'package:orionekox/features/context_governance/context_governance_page.dart';
import 'package:orionekox/features/cross_platform/cross_platform_page.dart';
import 'package:orionekox/features/cross_platform/ox_v4_devices_page.dart';
import 'package:orionekox/features/data_security/credentials_page.dart';
import 'package:orionekox/features/data_security/danger_zone_page.dart';
import 'package:orionekox/features/data_security/data_security_hub_page.dart';
import 'package:orionekox/features/data_security/permissions_page.dart';
import 'package:orionekox/features/data_security/privacy_settings_page.dart';
import 'package:orionekox/features/dev_gallery/component_gallery_page.dart';
import 'package:orionekox/features/dev_gallery/state_gallery_page.dart';
import 'package:orionekox/features/diagnostics/diagnostics_page.dart';
import 'package:orionekox/features/integrations/automation_rules_page.dart';
import 'package:orionekox/features/integrations/external_connections_page.dart';
import 'package:orionekox/features/integrations/mcp_servers_page.dart';
import 'package:orionekox/features/integrations/skills_manage_page.dart';
import 'package:orionekox/features/life/ox_v4_apps_desk_page.dart';
import 'package:orionekox/features/memory/memory_diff_page.dart';
import 'package:orionekox/features/memory/memory_source_page.dart';
import 'package:orionekox/features/memory/memory_timeline_page.dart';
import 'package:orionekox/features/memory/memory_workbench_page.dart';
import 'package:orionekox/features/memory/recall_test_page.dart';
import 'package:orionekox/features/notifications/notifications_page.dart';
import 'package:orionekox/features/onboarding/onboarding_variants_page.dart';
import 'package:orionekox/features/search/search_page.dart';
import 'package:orionekox/features/terminal/container_manage_page.dart';
import 'package:orionekox/features/terminal/file_transfer_page.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';
import 'package:orionekox/features/terminal/terminal_history_page.dart';
import 'package:orionekox/features/terminal/terminal_session_page.dart';
import 'package:orionekox/features/terminal/terminal_settings_page.dart';
import 'package:orionekox/features/tools/tool_execution_chain_page.dart';
import 'package:orionekox/features/tools/tools_page.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';
import 'package:ox_glass/ox_glass.dart' show oxGlassEnabled;

class OxShell extends StatefulWidget {
  const OxShell({
    super.key,
    required this.router,
    required this.providers,
    this.onSaveSnapshot,
    this.onRestoreSnapshot,
  });

  final OxRouter router;
  final OxAppProviders providers;
  final void Function(Map<String, String> snapshot)? onSaveSnapshot;
  final Map<String, String>? Function()? onRestoreSnapshot;

  @override
  State<OxShell> createState() => _OxShellState();
}

class _OxShellState extends State<OxShell> with SingleTickerProviderStateMixin {
  late final OxLifecycleCoordinator _lifecycle;
  late final OxChatRuntimeController _chatRuntime;
  late final OxTerminalController _terminalController;
  late final AnimationController _drawerCtrl;
  final TextEditingController _deepLinkCtrl = TextEditingController(
    text: 'ox://memory/recall',
  );

  final GlobalKey<OxV4DevicesPageState> _devicesPageKey =
      GlobalKey<OxV4DevicesPageState>();
  bool _moreMenuOpen = false;
  bool _showAdvancedSettings = false;
  bool _devicesInPairMode = false;
  int _focusChatEpoch = 0;
  double _dragStartX = 0.0;
  bool _draggingDrawer = false;
  bool _draggingBack = false;

  @override
  void initState() {
    super.initState();
    _chatRuntime = OxChatRuntimeController(
      appProviders: widget.providers,
      persistence: widget.providers.persistence,
      seedInitialDemo: false,
    );
    _terminalController = OxTerminalController();
    _syncTerminalSettings();
    widget.providers.addListener(_syncTerminalSettings);

    _drawerCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: 0.0,
    );

    _lifecycle = OxLifecycleCoordinator(
      router: widget.router,
      providers: widget.providers,
      onSaveSnapshot: widget.onSaveSnapshot,
      onRestoreSnapshot: widget.onRestoreSnapshot,
    )..attach();
  }

  void _syncTerminalSettings() {
    _terminalController.setFontSize(widget.providers.terminalFontSize);
    _terminalController.setCursorStyle(
      widget.providers.terminalCursor == 'bar'
          ? OxTerminalCursorStyle.bar
          : OxTerminalCursorStyle.block,
    );
  }

  @override
  void dispose() {
    widget.providers.removeListener(_syncTerminalSettings);
    _drawerCtrl.dispose();
    _terminalController.dispose();
    _chatRuntime.flushDraftNow();
    _chatRuntime.dispose();
    _lifecycle.detach();
    _deepLinkCtrl.dispose();
    super.dispose();
  }

  bool get _isDrawerVisible => _drawerCtrl.value > 0.01;

  void _openDrawer() {
    if (_moreMenuOpen) setState(() => _moreMenuOpen = false);
    final motion = widget.providers.motion;
    if (!motion.enabled || motion.reduceMotion) {
      _drawerCtrl.value = 1.0;
    } else {
      _drawerCtrl.duration = motion.scale(const Duration(milliseconds: 280));
      _drawerCtrl.animateTo(1.0, curve: Curves.easeOutCubic);
    }
  }

  void _closeDrawer() {
    final motion = widget.providers.motion;
    if (!motion.enabled || motion.reduceMotion) {
      _drawerCtrl.value = 0.0;
    } else {
      _drawerCtrl.duration = motion.scale(const Duration(milliseconds: 240));
      _drawerCtrl.animateTo(0.0, curve: Curves.easeOutCubic);
    }
  }

  OxV4NavDestination get _activeDestination {
    final activeSub = widget.router.activeSubEntry;
    if (activeSub?.subRoute == OxSubRouteId.terminal) {
      return OxV4NavDestination.terminal;
    }
    if (activeSub?.subRoute == OxSubRouteId.crossPlatform) {
      return OxV4NavDestination.devices;
    }
    switch (widget.router.tab) {
      case OxMainTab.life:
        return OxV4NavDestination.apps;
      case OxMainTab.settings:
        return OxV4NavDestination.settings;
      case OxMainTab.chat:
      case OxMainTab.memory:
      case OxMainTab.workspace:
        return OxV4NavDestination.chat;
    }
  }

  bool get _isTerminalFromToolCard {
    final activeSub = widget.router.activeSubEntry;
    return activeSub?.subRoute == OxSubRouteId.terminal &&
        activeSub?.params['origin'] == 'toolCard';
  }

  bool get _isDevicesPairSubView {
    final activeSub = widget.router.activeSubEntry;
    return activeSub?.subRoute == OxSubRouteId.crossPlatform &&
        activeSub?.params['v4'] == 'devices' &&
        _devicesInPairMode;
  }

  bool get _usesV4TopBar {
    final activeSub = widget.router.activeSubEntry;
    if (activeSub == null) return true;
    return activeSub.subRoute == OxSubRouteId.terminal ||
        (activeSub.subRoute == OxSubRouteId.crossPlatform &&
            activeSub.params['v4'] == 'devices');
  }

  String get _currentPageWallpaperKey {
    switch (_activeDestination) {
      case OxV4NavDestination.chat:
        return 'chat';
      case OxV4NavDestination.terminal:
        return 'terminal';
      case OxV4NavDestination.apps:
        return 'apps';
      case OxV4NavDestination.devices:
        return 'devices';
      case OxV4NavDestination.settings:
        return 'settings';
    }
  }

  void _selectDestination(OxV4NavDestination dest) {
    _closeDrawer();
    if (_moreMenuOpen) setState(() => _moreMenuOpen = false);
    if (dest != OxV4NavDestination.devices && _devicesInPairMode) {
      _devicesInPairMode = false;
    }
    switch (dest) {
      case OxV4NavDestination.chat:
        widget.router.switchTab(OxMainTab.chat);
        widget.router.popToRootOfTab();
      case OxV4NavDestination.terminal:
        if (_terminalController.sessions.isEmpty &&
            _terminalController.isPlatformSupported) {
          unawaited(_terminalController.createNewSession());
        }
        widget.router.switchTab(OxMainTab.chat);
        widget.router.popToRootOfTab();
        widget.router.pushSubRoute(
          OxSubRouteId.terminal,
          onTab: OxMainTab.chat,
          params: const <String, String>{'origin': 'rail'},
        );
      case OxV4NavDestination.apps:
        widget.router.switchTab(OxMainTab.life);
        widget.router.popToRootOfTab();
      case OxV4NavDestination.devices:
        widget.router.switchTab(OxMainTab.settings);
        widget.router.popToRootOfTab();
        widget.router.pushSubRoute(
          OxSubRouteId.crossPlatform,
          onTab: OxMainTab.settings,
          params: const <String, String>{'v4': 'devices'},
        );
      case OxV4NavDestination.settings:
        widget.router.switchTab(OxMainTab.settings);
        widget.router.popToRootOfTab();
    }
  }

  void _openDevicePairing() {
    _closeDrawer();
    if (_moreMenuOpen) setState(() => _moreMenuOpen = false);
    if (_activeDestination == OxV4NavDestination.devices &&
        _devicesPageKey.currentState != null) {
      _devicesPageKey.currentState!.enterPairView();
      return;
    }
    _devicesInPairMode = true;
    widget.router.switchTab(OxMainTab.settings);
    widget.router.popToRootOfTab();
    widget.router.pushSubRoute(
      OxSubRouteId.crossPlatform,
      onTab: OxMainTab.settings,
      params: const <String, String>{'v4': 'devices', 'mode': 'pair'},
    );
  }

  void _selectChatSession(String id) {
    _chatRuntime.switchSession(id);
    _selectDestination(OxV4NavDestination.chat);
  }

  void _createNewChat() {
    _chatRuntime.createSession('新对话');
    _selectDestination(OxV4NavDestination.chat);
    setState(() => _focusChatEpoch += 1);
  }

  void _selectTerminalSession(int index) {
    _terminalController.switchSession(index);
    _selectDestination(OxV4NavDestination.terminal);
  }

  Future<void> _createNewTerminal() async {
    _selectDestination(OxV4NavDestination.terminal);
    if (_terminalController.isPlatformSupported) {
      await _terminalController.createNewSession();
    }
  }

  void _openTerminalFromToolCard(String messageId, String sessionId) {
    if (_terminalController.sessions.isEmpty &&
        _terminalController.isPlatformSupported) {
      unawaited(_terminalController.createNewSession());
    }
    widget.router.pushSubRoute(
      OxSubRouteId.terminal,
      onTab: OxMainTab.chat,
      targetId: messageId,
      params: <String, String>{
        'origin': 'toolCard',
        'messageId': messageId,
        'sessionId': sessionId,
      },
    );
  }

  void _returnFromToolTerminal() {
    final activeSub = widget.router.activeSubEntry;
    final msgId = activeSub?.params['messageId'];
    final sessionId = activeSub?.params['sessionId'];
    if (sessionId != null && sessionId.isNotEmpty) {
      _chatRuntime.switchSession(sessionId);
    }
    widget.router.pop();
    if (msgId != null && msgId.isNotEmpty) {
      _chatRuntime.highlightMessage(msgId);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge(<Listenable>[
        widget.router,
        widget.providers,
        _terminalController,
        _chatRuntime,
      ]),
      builder: (context, _) {
        return OxMotionScope(
          config: widget.providers.motion,
          child: OxThemeHost(
            controller: widget.providers.themeController,
            fontScale: widget.providers.fontScale,
            highContrast: widget.providers.highContrast,
            child: Builder(
              builder: (themedContext) {
                final t = OxThemeScope.of(themedContext);
                final media = MediaQuery.of(themedContext);
                final isWide = media.size.width >= 840;
                final activeSub = widget.router.activeSubEntry;
                final isDarkTerminal =
                    activeSub?.subRoute == OxSubRouteId.terminal;
                final drawerMaxW = math.min(media.size.width - 28.0, 365.0);

                return PopScope(
                  canPop: !_isDrawerVisible &&
                      !_moreMenuOpen &&
                      !_isDevicesPairSubView &&
                      !widget.router.canPop,
                  onPopInvokedWithResult: (didPop, _) {
                    if (didPop) return;
                    if (_moreMenuOpen) {
                      setState(() => _moreMenuOpen = false);
                      return;
                    }
                    if (_isDrawerVisible) {
                      _closeDrawer();
                      return;
                    }
                    if (_isDevicesPairSubView) {
                      _devicesPageKey.currentState?.exitPairView();
                      return;
                    }
                    if (_isTerminalFromToolCard) {
                      _returnFromToolTerminal();
                      return;
                    }
                    widget.router.pop();
                  },
                  child: OxShellPopScope(
                    canPop: widget.router.hasSubRoute || _isDevicesPairSubView,
                    onPop: () {
                      if (_isDevicesPairSubView) {
                        _devicesPageKey.currentState?.exitPairView();
                      } else if (_isTerminalFromToolCard) {
                        _returnFromToolTerminal();
                      } else {
                        widget.router.pop();
                      }
                    },
                    child: AnnotatedRegion<SystemUiOverlayStyle>(
                      value: SystemUiOverlayStyle(
                        statusBarColor: const Color(0x00000000),
                        statusBarIconBrightness:
                            (isDarkTerminal || t.brightness == Brightness.dark)
                                ? Brightness.light
                                : Brightness.dark,
                        statusBarBrightness:
                            (isDarkTerminal || t.brightness == Brightness.dark)
                                ? Brightness.dark
                                : Brightness.light,
                        systemNavigationBarColor: const Color(0x00000000),
                        systemNavigationBarDividerColor:
                            const Color(0x00000000),
                        systemNavigationBarContrastEnforced: false,
                        systemNavigationBarIconBrightness:
                            (isDarkTerminal || t.brightness == Brightness.dark)
                                ? Brightness.light
                                : Brightness.dark,
                      ),
                      child: OxPaperBackdrop(
                        intensity: widget.providers.effectiveBackgroundIntensity(
                          _currentPageWallpaperKey,
                        ),
                        preset: widget.providers.wallpaperPreset,
                        customImagePath: widget.providers.customWallpaperPath,
                        blurRadius: widget.providers.wallpaperBlurRadius,
                        showBotanical: !isDarkTerminal,
                        child: Scaffold(
                        backgroundColor: const Color(0x00000000),
                        extendBodyBehindAppBar: true,
                        body: Stack(
                          children: [
                            Row(
                              children: [
                                if (isWide) _buildWideSideRail(themedContext, t),
                                Expanded(
                                  child: Column(
                                    children: [
                                      if (_usesV4TopBar)
                                        _buildV4TopBar(
                                          themedContext,
                                          t,
                                          isWide: isWide,
                                          isDarkTerminal: isDarkTerminal,
                                        ),
                                      Expanded(
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            Offstage(
                                              offstage: activeSub != null,
                                              child: TickerMode(
                                                enabled: activeSub == null,
                                                child: ExcludeFocus(
                                                  excluding: activeSub != null,
                                                  child: IndexedStack(
                                                    index:
                                                        widget.router.tab.index,
                                                    children: [
                                                      ChatWorkbenchPage(
                                                        providers:
                                                            widget.providers,
                                                        runtime: _chatRuntime,
                                                        showTopBar: false,
                                                        focusInputEpoch:
                                                            _focusChatEpoch,
                                                        onOpenTerminalFromToolCard:
                                                            _openTerminalFromToolCard,
                                                        onOpenDevices: () =>
                                                            _selectDestination(
                                                          OxV4NavDestination
                                                              .devices,
                                                        ),
                                                        onOpenContextGov: () =>
                                                            widget.router
                                                                .pushSubRoute(
                                                          OxSubRouteId
                                                              .contextGovernance,
                                                        ),
                                                        onOpenToolChain: () =>
                                                            widget.router
                                                                .pushSubRoute(
                                                          OxSubRouteId.toolChain,
                                                        ),
                                                        onOpenSessionSettings:
                                                            () => widget.router
                                                                .pushSubRoute(
                                                          OxSubRouteId
                                                              .chatSessionSettings,
                                                        ),
                                                      ),
                                                      MemoryWorkbenchPage(
                                                        providers:
                                                            widget.providers,
                                                      ),
                                                      OxV4AppsDeskPage(
                                                        providers:
                                                            widget.providers,
                                                        onOpenTerminal: () =>
                                                            _selectDestination(
                                                          OxV4NavDestination
                                                              .terminal,
                                                        ),
                                                        onOpenChat: () =>
                                                            _selectDestination(
                                                          OxV4NavDestination
                                                              .chat,
                                                        ),
                                                        onOpenMemory: () {
                                                          widget.router
                                                              .switchTab(
                                                            OxMainTab.memory,
                                                          );
                                                          widget.router
                                                              .popToRootOfTab();
                                                        },
                                                      ),
                                                      WorkspacePage(
                                                        providers:
                                                            widget.providers,
                                                      ),
                                                      _buildSettingsHub(
                                                        themedContext,
                                                        t,
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                            if (activeSub != null)
                                              AnimatedSwitcher(
                                                duration: widget
                                                    .providers.motion
                                                    .scale(
                                                  const Duration(
                                                    milliseconds: 180,
                                                  ),
                                                ),
                                                child: KeyedSubtree(
                                                  key: ValueKey<String>(
                                                    activeSub.toUri(),
                                                  ),
                                                  child: _buildSubRoutePage(
                                                    themedContext,
                                                    activeSub,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            if (_moreMenuOpen)
                              _buildMoreMenuOverlay(
                                themedContext,
                                t,
                                isDarkTerminal: isDarkTerminal,
                              ),
                            if (!isWide)
                              Positioned(
                                left: 0,
                                top: media.padding.top + 54,
                                bottom: 0,
                                width: 26,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.translucent,
                                  onHorizontalDragStart: (d) {
                                    _dragStartX = d.globalPosition.dx;
                                    if (_isTerminalFromToolCard ||
                                        _isDevicesPairSubView ||
                                        (activeSub != null && !_usesV4TopBar)) {
                                      _draggingBack = true;
                                      _draggingDrawer = false;
                                    } else {
                                      _draggingDrawer = true;
                                      _draggingBack = false;
                                    }
                                  },
                                  onHorizontalDragUpdate: (d) {
                                    if (_draggingDrawer) {
                                      final delta =
                                          (d.globalPosition.dx - _dragStartX) /
                                              drawerMaxW;
                                      _drawerCtrl.value = delta.clamp(0.0, 1.0);
                                    }
                                  },
                                  onHorizontalDragEnd: (d) {
                                    if (_draggingBack) {
                                      _draggingBack = false;
                                      if ((d.primaryVelocity ?? 0) > 220) {
                                        if (_isDevicesPairSubView) {
                                          _devicesPageKey.currentState
                                              ?.exitPairView();
                                        } else if (_isTerminalFromToolCard) {
                                          _returnFromToolTerminal();
                                        } else {
                                          widget.router.pop();
                                        }
                                      }
                                      return;
                                    }
                                    if (_draggingDrawer) {
                                      _draggingDrawer = false;
                                      final v = d.primaryVelocity ?? 0;
                                      if (v > 280 || _drawerCtrl.value > 0.35) {
                                        _openDrawer();
                                      } else {
                                        _closeDrawer();
                                      }
                                    }
                                  },
                                ),
                              ),
                            AnimatedBuilder(
                              animation: _drawerCtrl,
                              builder: (context, _) {
                                if (_drawerCtrl.value <= 0.001) {
                                  return const SizedBox.shrink();
                                }
                                final progress = _drawerCtrl.value;
                                return Positioned.fill(
                                  child: GestureDetector(
                                    onHorizontalDragUpdate: (d) {
                                      final next =
                                          _drawerCtrl.value +
                                              (d.primaryDelta ?? 0) /
                                                  drawerMaxW;
                                      _drawerCtrl.value = next.clamp(0.0, 1.0);
                                    },
                                    onHorizontalDragEnd: (d) {
                                      final v = d.primaryVelocity ?? 0;
                                      if (v < -280 ||
                                          _drawerCtrl.value < 0.65) {
                                        _closeDrawer();
                                      } else {
                                        _openDrawer();
                                      }
                                    },
                                    child: Stack(
                                      children: [
                                        Positioned.fill(
                                          child: GestureDetector(
                                            behavior: HitTestBehavior.opaque,
                                            onTap: _closeDrawer,
                                            child: ColoredBox(
                                              color: Color.fromRGBO(
                                                28,
                                                22,
                                                16,
                                                0.28 * progress,
                                              ),
                                            ),
                                          ),
                                        ),
                                        Transform.translate(
                                          offset: Offset(
                                            -drawerMaxW * (1.0 - progress),
                                            0,
                                          ),
                                          child: Semantics(
                                            scopesRoute: true,
                                            namesRoute: true,
                                            explicitChildNodes: true,
                                            label: '主导航',
                                            child: OxV4DrawerPanel(
                                              activeDestination:
                                                  _activeDestination,
                                              chatRuntime: _chatRuntime,
                                              terminalController:
                                                  _terminalController,
                                              onSelectDestination:
                                                  _selectDestination,
                                              onSelectChatSession:
                                                  _selectChatSession,
                                              onCreateNewChat: _createNewChat,
                                              onSelectTerminalSession:
                                                  _selectTerminalSession,
                                              onCreateNewTerminal:
                                                  _createNewTerminal,
                                              onClose: _closeDrawer,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildV4TopBar(
    BuildContext context,
    OxThemeTokens t, {
    required bool isWide,
    required bool isDarkTerminal,
  }) {
    final c = t.colors;
    final topInset = MediaQuery.paddingOf(context).top;
    final isPaper = t.id == 'paper_ink';

    final bgColor = isDarkTerminal
        ? const Color(0xFF0E0F0D)
        : (isPaper
            ? const Color(0xD6FBF9F3)
            : (t.glass.blurSigma > 0 ? c.glassTint : c.surface));
    final borderColor =
        isDarkTerminal ? const Color(0x14FFFFFF) : c.border;
    final fgColor = isDarkTerminal ? const Color(0xFFE8E5DC) : c.inkPrimary;
    final mutedFg = isDarkTerminal ? const Color(0xFFC2BAAA) : c.inkSecondary;

    final activeTtyTitle =
        _terminalController.activeSession?.name ?? '终端';

    Widget leftControl;
    if (_isDevicesPairSubView) {
      leftControl = Semantics(
        button: true,
        label: '返回设备页',
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _devicesPageKey.currentState?.exitPairView(),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 64),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            alignment: Alignment.centerLeft,
            child: Text(
              '‹ 设备',
              style: t.typography.body.copyWith(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: fgColor,
              ),
            ),
          ),
        ),
      );
    } else if (_isTerminalFromToolCard) {
      leftControl = Semantics(
        button: true,
        label: '返回对话原卡片',
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: _returnFromToolTerminal,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 64),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '‹ 对话',
                  style: t.typography.body.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w500,
                    color: fgColor,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } else if (!isWide) {
      leftControl = Semantics(
        button: true,
        label: '打开 OrionekoX 导航面板',
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: _openDrawer,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 2),
            alignment: Alignment.centerLeft,
            child: Text(
              'OrionekoX',
              style: t.typography.topBarTitle.copyWith(
                fontFamily: displayFontFamily,
                fontFamilyFallback: serifCjkFallback,
                fontSize: 23,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.9,
                color: fgColor,
              ),
            ),
          ),
        ),
      );
    } else {
      leftControl = Semantics(
        button: true,
        label: '展开会话抽屉',
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: _openDrawer,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 6),
            alignment: Alignment.centerLeft,
            child: Text(
              _destinationTitle(_activeDestination),
              style: t.typography.topBarTitle.copyWith(
                fontSize: 17,
                color: fgColor,
              ),
            ),
          ),
        ),
      );
    }

    final bar = Container(
      height: 54 + topInset,
      padding: EdgeInsets.fromLTRB(16, topInset, 12, 0),
      decoration: BoxDecoration(
        color: bgColor,
        border: Border(bottom: BorderSide(color: borderColor)),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (isDarkTerminal)
            IgnorePointer(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 108),
                child: Text(
                  activeTtyTitle,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: t.typography.resolvedBodyReading.copyWith(
                    fontSize: 12.5,
                    color: mutedFg,
                  ),
                ),
              ),
            ),
          Row(
            children: [
              leftControl,
              const Spacer(),
              Semantics(
                button: true,
                label: '更多操作',
                child: InkWell(
                  borderRadius: BorderRadius.circular(22),
                  onTap: () => setState(() => _moreMenuOpen = !_moreMenuOpen),
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Center(
                      child: OxIcon(
                        OxIconGlyph.more,
                        size: 20,
                        color: fgColor,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    if (!isDarkTerminal && oxGlassEnabled && t.glass.blurSigma > 0) {
      return ClipRect(
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14),
          child: bar,
        ),
      );
    }
    return bar;
  }

  Widget _buildMoreMenuOverlay(
    BuildContext context,
    OxThemeTokens t, {
    required bool isDarkTerminal,
  }) {
    final c = t.colors;
    final topInset = MediaQuery.paddingOf(context).top;
    final dest = _activeDestination;
    final isPaper = t.id == 'paper_ink';

    final menuBg = isDarkTerminal
        ? const Color(0xEB1E201D)
        : (isPaper ? const Color(0xEBFCF9F2) : c.surfaceElevated);
    final menuBorder = isDarkTerminal ? const Color(0x26FFFFFF) : c.border;
    final itemFg = isDarkTerminal ? const Color(0xFFE8E5DC) : c.inkPrimary;

    final items = <Widget>[];
    if (dest == OxV4NavDestination.chat) {
      items.addAll([
        _popoverMenuItem(t, '新对话', '+', itemFg, _createNewChat),
        _popoverMenuItem(t, '配对新设备', '', itemFg, _openDevicePairing),
        _popoverMenuItem(t, '会话列表', '', itemFg, () {
          widget.router.pushSubRoute(OxSubRouteId.chatSessions);
        }),
        _popoverMenuItem(t, '会话设置', '', itemFg, () {
          widget.router.pushSubRoute(OxSubRouteId.chatSessionSettings);
        }),
        _popoverMenuItem(t, '上下文治理', '', itemFg, () {
          widget.router.pushSubRoute(OxSubRouteId.contextGovernance);
        }),
        _popoverMenuItem(t, '工具与执行链', '', itemFg, () {
          widget.router.pushSubRoute(OxSubRouteId.toolChain);
        }),
      ]);
    } else if (dest == OxV4NavDestination.terminal) {
      items.addAll([
        if (_terminalController.isPlatformSupported)
          _popoverMenuItem(t, '新终端会话', '+', itemFg, _createNewTerminal),
        _popoverMenuItem(t, '终端设置', '', itemFg, () {
          widget.router.pushSubRoute(OxSubRouteId.terminalSettings);
        }),
        _popoverMenuItem(t, '终端历史', '', itemFg, () {
          widget.router.pushSubRoute(OxSubRouteId.terminalHistory);
        }),
        _popoverMenuItem(t, '文件传输', '', itemFg, () {
          widget.router.pushSubRoute(OxSubRouteId.fileTransfer);
        }),
        _popoverMenuItem(t, '容器管理', '', itemFg, () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ContainerManagePage(providers: widget.providers),
            ),
          );
        }),
      ]);
    } else if (dest == OxV4NavDestination.apps) {
      items.addAll([
        _popoverMenuItem(t, '配对新设备', '', itemFg, _openDevicePairing),
        _popoverMenuItem(t, '我的收藏', '', itemFg, () {
          widget.router.pushSubRoute(OxSubRouteId.lifeCollection);
        }),
        _popoverMenuItem(t, '记忆系统', '', itemFg, () {
          widget.router.switchTab(OxMainTab.memory);
          widget.router.popToRootOfTab();
        }),
        _popoverMenuItem(t, '工作区文件', '', itemFg, () {
          widget.router.switchTab(OxMainTab.workspace);
          widget.router.popToRootOfTab();
        }),
      ]);
    } else if (dest == OxV4NavDestination.devices) {
      items.addAll([
        _popoverMenuItem(t, '输入 6 位码配对', '', itemFg, _openDevicePairing),
        _popoverMenuItem(t, '跨端与导出工作台', '', itemFg, () {
          widget.router.pushSubRoute(OxSubRouteId.crossPlatform);
        }),
        _popoverMenuItem(t, '外部连接', '', itemFg, () {
          widget.router.pushSubRoute(OxSubRouteId.externalConnections);
        }),
        _popoverMenuItem(t, '全局连接状态', '', itemFg, () {
          _openConnectionInspector(context);
        }),
      ]);
    } else {
      items.addAll([
        _popoverMenuItem(t, '外观中心', '', itemFg, () {
          widget.router.pushSubRoute(OxSubRouteId.appearanceCenter);
        }),
        _popoverMenuItem(t, '诊断信息', '', itemFg, () {
          widget.router.pushSubRoute(OxSubRouteId.diagnostics);
        }),
      ]);
    }

    items.add(
      Divider(height: 8, color: menuBorder),
    );
    items.add(
      _popoverMenuItem(
        t,
        '全局搜索',
        '',
        itemFg,
        () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => SearchPage(
              providers: widget.providers,
              runtime: _chatRuntime,
            ),
          ),
        ),
      ),
    );
    items.add(
      _popoverMenuItem(
        t,
        '切换主题 (${_themeLabel(widget.providers.themeController.value)})',
        '',
        itemFg,
        _cycleTheme,
      ),
    );

    final card = Container(
      width: 196,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: menuBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: menuBorder),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: items,
      ),
    );

    final elevatedPopover = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(14),
        boxShadow: const [
          BoxShadow(
            color: Color(0x221C1712),
            blurRadius: 30,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: oxGlassEnabled
          ? ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: BackdropFilter(
                filter: ui.ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                child: card,
              ),
            )
          : card,
    );

    return Positioned.fill(
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => setState(() => _moreMenuOpen = false),
              child: const SizedBox.expand(),
            ),
          ),
          Positioned(
            top: topInset + 50,
            right: 12,
            child: elevatedPopover,
          ),
        ],
      ),
    );
  }

  Widget _popoverMenuItem(
    OxThemeTokens t,
    String label,
    String trailing,
    Color fg,
    VoidCallback onTap,
  ) {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          setState(() => _moreMenuOpen = false);
          onTap();
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: t.typography.body.copyWith(
                    fontSize: 13.5,
                    color: fg,
                  ),
                ),
              ),
              if (trailing.isNotEmpty)
                Text(
                  trailing,
                  style: t.typography.bodyMuted.copyWith(
                    fontSize: 13.5,
                    color: fg,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWideSideRail(BuildContext context, OxThemeTokens t) {
    final c = t.colors;
    final isPaper = t.id == 'paper_ink';
    final railBg = isPaper ? const Color(0xFFF0E8DA) : c.surface;
    final activeDest = _activeDestination;

    const entries = <({OxV4NavDestination dest, String label, OxIconGlyph icon})>[
      (dest: OxV4NavDestination.chat, label: '对话', icon: OxIconGlyph.navChat),
      (dest: OxV4NavDestination.terminal, label: '终端', icon: OxIconGlyph.navTerminal),
      (dest: OxV4NavDestination.apps, label: '应用', icon: OxIconGlyph.navWorkspace),
      (dest: OxV4NavDestination.devices, label: '设备', icon: OxIconGlyph.navDevices),
      (dest: OxV4NavDestination.settings, label: '设置', icon: OxIconGlyph.navSettings),
    ];

    return Container(
      width: 72,
      decoration: BoxDecoration(
        color: railBg,
        border: Border(right: BorderSide(color: c.border)),
      ),
      child: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 12),
            Semantics(
              button: true,
              label: '展开会话抽屉',
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: _openDrawer,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                  child: Text(
                    'Ox',
                    style: t.typography.topBarTitle.copyWith(
                      fontFamily: displayFontFamily,
                      fontFamilyFallback: serifCjkFallback,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: c.inkPrimary,
                    ),
                  ),
                ),
              ),
            ),
            const Spacer(),
            for (var i = 0; i < entries.length; i++) ...[
              if (i == 3)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Container(
                    width: 32,
                    height: 1,
                    color: c.borderStrong.withValues(alpha: 0.45),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 8),
                child: Material(
                  color: activeDest == entries[i].dest
                      ? (isPaper ? const Color(0xFFF8E9DB) : c.accentSoft)
                      : const Color(0x00000000),
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => _selectDestination(entries[i].dest),
                    child: SizedBox(
                      width: 56,
                      height: 54,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          OxIcon(
                            entries[i].icon,
                            size: 18,
                            color: activeDest == entries[i].dest
                                ? c.accent
                                : c.inkSecondary,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            entries[i].label,
                            style: t.typography.label.copyWith(
                              fontSize: 11,
                              color: activeDest == entries[i].dest
                                  ? c.accent
                                  : c.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Widget _buildSettingsHub(BuildContext context, OxThemeTokens t) {
    final sp = t.spacing;
    final c = t.colors;
    final motion = widget.providers.motion;
    final reduceMotion = !motion.enabled || motion.reduceMotion;

    return SafeArea(
      top: false,
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          18,
          12,
          18,
          sp.xl + 20,
        ),
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Text(
              '设置',
              style: t.typography.resolvedPageTitle.copyWith(
                fontSize: 22,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          OxCard(
            chamfered: false,
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                OxListTile(
                  title: '默认起始页',
                  subtitle:
                      '当前：${_startupRootLabel(widget.providers.defaultStartupRoot)}',
                  trailing: OxButton(
                    label: '选择',
                    tone: OxButtonTone.tintedCapsule,
                    onPressed: () => _openStartupRootSheet(context),
                  ),
                  onTap: () => _openStartupRootSheet(context),
                ),
                OxListTile(
                  title: '减弱动效',
                  subtitle: '停用胶囊形变、模糊过渡与棱纹扫描动画',
                  trailing: Switch(
                    value: reduceMotion,
                    onChanged: (v) {
                      widget.providers.updateMotion(
                        motion.copyWith(reduceMotion: v, enabled: true),
                      );
                    },
                  ),
                ),
                OxListTile(
                  title: '外观主题',
                  subtitle: '当前：${_themeLabel(widget.providers.themeController.value)}',
                  trailing: OxButton(
                    label: '切换',
                    tone: OxButtonTone.tintedCapsule,
                    onPressed: _cycleTheme,
                  ),
                  onTap: () =>
                      widget.router.pushSubRoute(OxSubRouteId.appearanceCenter),
                ),
                OxListTile(
                  title: '日志导出自动脱敏',
                  subtitle: '仅在本地工作区保留凭据与索引',
                  showDivider: false,
                  trailing: Switch(
                    value: widget.providers.redactLogs,
                    onChanged: widget.providers.updateRedactLogs,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          OxCard(
            chamfered: false,
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                OxListTile(
                  title: 'Agent 与人设工作区',
                  subtitle: '模型配置、agents.md / memory.md / soul.md',
                  onTap: () =>
                      widget.router.pushSubRoute(OxSubRouteId.agentWorkspace),
                ),
                OxListTile(
                  title: '当前 Agent 与 Harness 桥接',
                  subtitle: widget.providers.currentAgent.name,
                  onTap: () =>
                      widget.router.pushSubRoute(OxSubRouteId.agentDetail),
                ),
                OxListTile(
                  title: '设备配对与局域网协同',
                  subtitle: widget.providers.wirelessPairing.hasTarget
                      ? widget.providers.wirelessPairing.target
                      : '管理主机与 6 位码配对',
                  onTap: () => _selectDestination(OxV4NavDestination.devices),
                ),
                OxListTile(
                  title: '工具、MCP 与执行链',
                  subtitle: '工具权限矩阵与 MCP 服务管理',
                  onTap: () =>
                      widget.router.pushSubRoute(OxSubRouteId.toolChain),
                ),
                OxListTile(
                  title: '上下文治理',
                  subtitle: '请求快照、Token 预算与压缩',
                  showDivider: false,
                  onTap: () =>
                      widget.router.pushSubRoute(OxSubRouteId.contextGovernance),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          OxCard(
            chamfered: false,
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                OxListTile(
                  title: '外观、字体与壁纸',
                  subtitle: '主题编辑器、字体缩放、壁纸与动效参数',
                  onTap: () =>
                      widget.router.pushSubRoute(OxSubRouteId.appearanceHub),
                ),
                OxListTile(
                  title: '记忆系统',
                  subtitle: 'Markdown 事实源与 SQLite FTS 索引',
                  onTap: () {
                    widget.router.switchTab(OxMainTab.memory);
                    widget.router.popToRootOfTab();
                  },
                ),
                OxListTile(
                  title: '工作区与资料',
                  subtitle: '文件对象、差异与附件状态',
                  onTap: () {
                    widget.router.switchTab(OxMainTab.workspace);
                    widget.router.popToRootOfTab();
                  },
                ),
                OxListTile(
                  title: '终端与容器设置',
                  subtitle: '字号、光标、历史、文件传输与容器管理',
                  onTap: () =>
                      widget.router.pushSubRoute(OxSubRouteId.terminalSettings),
                ),
                OxListTile(
                  title: '数据、备份与安全',
                  subtitle: '加密备份导出、凭据库、隐私与诊断',
                  onTap: () =>
                      widget.router.pushSubRoute(OxSubRouteId.dataSecurityHub),
                ),
                OxListTile(
                  title: '自动化与外部连接',
                  subtitle: '触发规则、Webhook 与外部服务',
                  onTap: () =>
                      widget.router.pushSubRoute(OxSubRouteId.automationRules),
                ),
                OxListTile(
                  title: '关于与系统工具',
                  subtitle: '通知、全局搜索、首用引导、无障碍与快捷键',
                  showDivider: false,
                  onTap: () =>
                      widget.router.pushSubRoute(OxSubRouteId.about),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          OxCard(
            chamfered: false,
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                OxListTile(
                  title: '更多系统页面与调试入口',
                  subtitle: _showAdvancedSettings ? '点击收起' : '深链跳转、全部外观子页、日志与画廊',
                  showDivider: _showAdvancedSettings,
                  trailing: OxIcon(
                    _showAdvancedSettings
                        ? OxIconGlyph.chevronDown
                        : OxIconGlyph.chevronRight,
                    size: 16,
                    color: c.inkMuted,
                  ),
                  onTap: () => setState(
                    () => _showAdvancedSettings = !_showAdvancedSettings,
                  ),
                ),
                if (_showAdvancedSettings) ...[
                  Padding(
                    padding: EdgeInsets.all(sp.md),
                    child: Row(
                      children: [
                        Expanded(
                          child: OxTextField(
                            controller: _deepLinkCtrl,
                            hint: 'ox://chat/s9 或 ox://settings/appearance',
                            mono: true,
                          ),
                        ),
                        SizedBox(width: sp.sm),
                        OxButton(
                          label: '打开',
                          onPressed: () =>
                              widget.router.openDeepLink(_deepLinkCtrl.text),
                        ),
                      ],
                    ),
                  ),
                  OxListTile(
                    title: '通知与语音链',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            NotificationsPage(providers: widget.providers),
                      ),
                    ),
                  ),
                  OxListTile(
                    title: '全局搜索',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => SearchPage(
                          providers: widget.providers,
                          runtime: _chatRuntime,
                        ),
                      ),
                    ),
                  ),
                  OxListTile(
                    title: '首用引导',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            OnboardingVariantsPage(providers: widget.providers),
                      ),
                    ),
                  ),
                  OxListTile(
                    title: '容器与终端',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            ContainerManagePage(providers: widget.providers),
                      ),
                    ),
                  ),
                  OxListTile(
                    title: '工具与 MCP 列表',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => ToolsPage(providers: widget.providers),
                      ),
                    ),
                  ),
                  OxListTile(
                    title: '主题编辑器',
                    onTap: () => widget.router
                        .pushSubRoute(OxSubRouteId.appearanceThemeEditor),
                  ),
                  OxListTile(
                    title: '壁纸',
                    onTap: () => widget.router
                        .pushSubRoute(OxSubRouteId.appearanceWallpaper),
                  ),
                  OxListTile(
                    title: '字体',
                    onTap: () =>
                        widget.router.pushSubRoute(OxSubRouteId.appearanceFont),
                  ),
                  OxListTile(
                    title: '动效',
                    onTap: () => widget.router
                        .pushSubRoute(OxSubRouteId.appearanceMotion),
                  ),
                  OxListTile(
                    title: 'Agent 模板',
                    onTap: () =>
                        widget.router.pushSubRoute(OxSubRouteId.agentTemplate),
                  ),
                  OxListTile(
                    title: '外部连接',
                    onTap: () => widget.router
                        .pushSubRoute(OxSubRouteId.externalConnections),
                  ),
                  OxListTile(
                    title: '终端历史',
                    onTap: () => widget.router
                        .pushSubRoute(OxSubRouteId.terminalHistory),
                  ),
                  OxListTile(
                    title: '文件传输',
                    onTap: () =>
                        widget.router.pushSubRoute(OxSubRouteId.fileTransfer),
                  ),
                  OxListTile(
                    title: '无障碍',
                    onTap: () =>
                        widget.router.pushSubRoute(OxSubRouteId.accessibility),
                  ),
                  OxListTile(
                    title: '快捷键',
                    onTap: () =>
                        widget.router.pushSubRoute(OxSubRouteId.shortcuts),
                  ),
                  OxListTile(
                    title: '检查更新',
                    onTap: () =>
                        widget.router.pushSubRoute(OxSubRouteId.updateCheck),
                  ),
                  OxListTile(
                    title: '反馈与日志',
                    onTap: () =>
                        widget.router.pushSubRoute(OxSubRouteId.feedbackLogs),
                  ),
                  OxListTile(
                    title: '组件画廊',
                    onTap: () => widget.router
                        .pushSubRoute(OxSubRouteId.componentGallery),
                  ),
                  OxListTile(
                    title: '状态画廊',
                    showDivider: false,
                    onTap: () =>
                        widget.router.pushSubRoute(OxSubRouteId.stateGallery),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSubRoutePage(BuildContext context, OxRouteEntry entry) {
    switch (entry.subRoute!) {
      case OxSubRouteId.chatDetail:
        return MessageDetailPage(
          runtime: _chatRuntime,
          messageId: _chatRuntime.highlightedMessageId ??
              (_chatRuntime.messages.isEmpty
                  ? null
                  : _chatRuntime.messages.last.id),
        );
      case OxSubRouteId.chatBranches:
        return MessageBranchesPage(
          runtime: _chatRuntime,
          messageId: _chatRuntime.highlightedMessageId ??
              (_chatRuntime.messages.isEmpty
                  ? null
                  : _chatRuntime.messages.last.id),
        );
      case OxSubRouteId.chatQuote:
        return QuoteForwardPage(runtime: _chatRuntime);
      case OxSubRouteId.chatSessionSettings:
        return SessionSettingsPage(
          providers: widget.providers,
          runtime: _chatRuntime,
        );
      case OxSubRouteId.chatSessions:
        return SessionListPage(
          runtime: _chatRuntime,
          onOpenSession: (id) {
            _chatRuntime.switchSession(id);
            widget.router.switchTab(OxMainTab.chat);
            widget.router.popToRootOfTab();
          },
        );
      case OxSubRouteId.chatAttachments:
        return AttachmentsPage(runtime: _chatRuntime);
      case OxSubRouteId.memoryTimeline:
        return MemoryTimelinePage(providers: widget.providers);
      case OxSubRouteId.memoryDiff:
        return MemoryDiffPage(providers: widget.providers);
      case OxSubRouteId.memoryRecall:
        return RecallTestPage(providers: widget.providers);
      case OxSubRouteId.memorySource:
        return MemorySourcePage(providers: widget.providers);
      case OxSubRouteId.contextGovernance:
        return ContextGovernancePage(runtime: _chatRuntime);
      case OxSubRouteId.toolChain:
        return ToolExecutionChainPage(
          providers: widget.providers,
          runtime: _chatRuntime,
        );
      case OxSubRouteId.agentWorkspace:
        return AgentWorkspacePage(providers: widget.providers);
      case OxSubRouteId.agentDetail:
        return AgentDetailPage(
          providers: widget.providers,
          agentId: widget.providers.currentAgentId,
          runtime: _chatRuntime,
        );
      case OxSubRouteId.agentPersona:
        return PersonaEditorPage(providers: widget.providers);
      case OxSubRouteId.agentQuiz:
        return PersonalityQuizPage(providers: widget.providers);
      case OxSubRouteId.agentStats:
        return AgentStatsPage(
          providers: widget.providers,
          runtime: _chatRuntime,
        );
      case OxSubRouteId.lifeCollection:
        return CollectionPage(providers: widget.providers);
      case OxSubRouteId.appearanceHub:
        return AppearanceCenterPage(
          themeController: widget.providers.themeController,
          initialFontScale: widget.providers.fontScale,
          onMotionChanged: widget.providers.updateMotion,
          onFontScaleChanged: widget.providers.updateFontScale,
        );
      case OxSubRouteId.dataSecurityHub:
        return DataSecurityHubPage(
          providers: widget.providers,
          runtime: _chatRuntime,
        );
      case OxSubRouteId.backup:
        return BackupPage(providers: widget.providers);
      case OxSubRouteId.privacy:
        return PrivacySettingsPage(providers: widget.providers);
      case OxSubRouteId.permissions:
        return PermissionsPage(providers: widget.providers);
      case OxSubRouteId.credentials:
        return CredentialsPage(providers: widget.providers);
      case OxSubRouteId.dangerZone:
        return DangerZonePage(runtime: _chatRuntime);
      case OxSubRouteId.crossPlatform:
        if (entry.params['v4'] == 'devices') {
          return OxV4DevicesPage(
            key: _devicesPageKey,
            providers: widget.providers,
            terminalController: _terminalController,
            discovery: OxDeviceDiscoveryService(),
            initialPairMode: entry.params['mode'] == 'pair',
            onPairModeChanged: (inPair) {
              if (mounted && _devicesInPairMode != inPair) {
                setState(() => _devicesInPairMode = inPair);
              }
            },
          );
        }
        return CrossPlatformPage(
          providers: widget.providers,
          discovery: OxDeviceDiscoveryService(),
        );
      case OxSubRouteId.diagnostics:
        return DiagnosticsPage(providers: widget.providers);
      case OxSubRouteId.mcpServers:
        return McpServersPage(providers: widget.providers);
      case OxSubRouteId.skillsManage:
        return SkillsManagePage(providers: widget.providers);
      case OxSubRouteId.about:
        return const AboutPage();
      case OxSubRouteId.agentTemplate:
        return AgentTemplatePage(providers: widget.providers);
      case OxSubRouteId.appearanceCenter:
        return AppearanceCenterPage(
          themeController: widget.providers.themeController,
          onMotionChanged: widget.providers.updateMotion,
        );
      case OxSubRouteId.appearanceThemeEditor:
        return ThemeEditorPage(providers: widget.providers);
      case OxSubRouteId.appearanceWallpaper:
        return WallpaperPage(providers: widget.providers);
      case OxSubRouteId.appearanceFont:
        return FontSettingsPage(providers: widget.providers);
      case OxSubRouteId.appearanceMotion:
        return MotionSettingsPage(providers: widget.providers);
      case OxSubRouteId.automationRules:
        return const AutomationRulesPage();
      case OxSubRouteId.externalConnections:
        return ExternalConnectionsPage(providers: widget.providers);
      case OxSubRouteId.terminal:
        return TerminalSessionPage(
          providers: widget.providers,
          controller: _terminalController,
          v4ShellMode: true,
          onReturnToOriginCard:
              _isTerminalFromToolCard ? _returnFromToolTerminal : null,
        );
      case OxSubRouteId.terminalSettings:
        return TerminalSettingsPage(
          providers: widget.providers,
          controller: _terminalController,
        );
      case OxSubRouteId.terminalHistory:
        return TerminalHistoryPage(providers: widget.providers);
      case OxSubRouteId.fileTransfer:
        return FileTransferPage(providers: widget.providers);
      case OxSubRouteId.accessibility:
        return AccessibilityPage(providers: widget.providers);
      case OxSubRouteId.shortcuts:
        return const ShortcutsPage();
      case OxSubRouteId.updateCheck:
        return const UpdateCheckPage();
      case OxSubRouteId.feedbackLogs:
        return FeedbackLogsPage(providers: widget.providers);
      case OxSubRouteId.componentGallery:
        return const OxComponentGalleryPage();
      case OxSubRouteId.stateGallery:
        return const OxStateGalleryPage();
    }
  }

  Future<void> _openConnectionInspector(BuildContext context) async {
    final conn = widget.providers.connections;
    await OxSheet.show<void>(
      context,
      title: '全局连接与状态',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          OxListTile(
            title: '模型服务',
            subtitle: conn.modelService.name,
            trailing: OxBadge(
              label: conn.modelService == OxLinkHealth.connected ? '在线' : '离线',
              tone: conn.modelService == OxLinkHealth.connected
                  ? OxBadgeTone.success
                  : OxBadgeTone.warning,
            ),
          ),
          OxListTile(
            title: '本地容器运行时',
            subtitle: conn.containerRuntime.name,
          ),
          OxListTile(
            title: '局域网与无线配对',
            subtitle: widget.providers.wirelessPairing.hasTarget
                ? widget.providers.wirelessPairing.target
                : conn.lanHost.name,
            showDivider: false,
          ),
        ],
      ),
    );
  }

  Future<void> _openStartupRootSheet(BuildContext context) async {
    const options = <({String key, String label, String subtitle})>[
      (key: 'chat', label: '对话', subtitle: '打开应用时直接进入主对话页'),
      (key: 'life', label: '应用', subtitle: '打开应用时进入小组件桌面'),
      (key: 'terminal', label: '终端', subtitle: '打开应用时进入本机终端会话'),
      (key: 'devices', label: '设备', subtitle: '打开应用时进入设备与局域网管理'),
      (key: 'settings', label: '设置', subtitle: '打开应用时进入系统设置'),
    ];
    await OxSheet.show<void>(
      context,
      title: '默认起始页',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < options.length; i++)
            OxListTile(
              title: options[i].label,
              subtitle: options[i].subtitle,
              showDivider: i < options.length - 1,
              trailing: widget.providers.defaultStartupRoot == options[i].key
                  ? const OxBadge(label: '当前', tone: OxBadgeTone.accent)
                  : null,
              onTap: () {
                widget.providers.setDefaultStartupRoot(options[i].key);
                Navigator.of(context).pop();
              },
            ),
        ],
      ),
    );
  }

  String _startupRootLabel(String key) {
    switch (key) {
      case 'life':
        return '应用';
      case 'terminal':
        return '终端';
      case 'devices':
        return '设备';
      case 'settings':
        return '设置';
      case 'chat':
      default:
        return '对话';
    }
  }

  void _cycleTheme() {
    final values = OxThemeVariant.values;
    final next =
        (widget.providers.themeController.value.index + 1) % values.length;
    widget.providers.themeController.select(values[next]);
  }

  String _themeLabel(OxThemeVariant v) {
    switch (v) {
      case OxThemeVariant.paperInk:
        return '纸墨';
      case OxThemeVariant.obsidianGlass:
        return '深空';
      case OxThemeVariant.terminalMono:
        return '终端';
    }
  }

  String _destinationTitle(OxV4NavDestination dest) {
    switch (dest) {
      case OxV4NavDestination.chat:
        return '对话';
      case OxV4NavDestination.terminal:
        return '终端';
      case OxV4NavDestination.apps:
        return '应用';
      case OxV4NavDestination.devices:
        return '设备';
      case OxV4NavDestination.settings:
        return '设置';
    }
  }
}
