import 'dart:async' show Timer, unawaited;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_assistant_activation_inbox.dart';
import 'package:orionekox/app/ox_lifecycle.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/app/ox_router.dart';
import 'package:orionekox/app/ox_v4_drawer.dart';
import 'package:orionekox/core/design_tokens/ox_palette.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/agents/ox_agent_presence.dart';
import 'package:orionekox/core/services/chat_features/ox_reply_split.dart';
import 'package:orionekox/core/services/diary/ox_agent_diary_store.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart' show OxToolContext;
import 'package:orionekox/features/desktop/desktop_browser_page.dart';
import 'package:orionekox/features/desktop/desktop_browser_split.dart';
import 'package:orionekox/features/desktop/desktop_window_picker.dart';
import 'package:orionekox/core/services/harness/harness.dart'
    show OxGuiActivityStatus;
import 'package:orionekox/core/services/harness/harness_types.dart';
import 'package:orionekox/core/services/harness/ox_gui_activity_monitor.dart';
import 'package:orionekox/core/services/terminal_features/ox_terminal_history_store.dart';
import 'package:orionekox/core/services/memory/ox_memory_store.dart';
import 'package:orionekox/features/settings/user_profile_sheet.dart';
import 'package:orionekox/features/settings/desktop_project_routes_page.dart';
import 'package:orionekox/features/settings/network_proxy_page.dart';
import 'package:orionekox/core/services/settings/ox_app_version.dart';
import 'package:orionekox/core/services/settings/ox_device_discovery.dart';
import 'package:orionekox/core/services/settings/ox_display_service.dart';
import 'package:orionekox/core/services/settings/ox_system_assistant.dart';
import 'package:orionekox/core/widgets/ox_image_tint.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_search_field.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/about/about_page.dart';
import 'package:orionekox/features/about/accessibility_page.dart';
import 'package:orionekox/features/about/feedback_logs_page.dart';
import 'package:orionekox/features/about/shortcuts_page.dart';
import 'package:orionekox/features/about/update_check_page.dart';
import 'package:orionekox/features/agent/agent_detail_page.dart';
import 'package:orionekox/features/agent/agent_activity_status.dart';
import 'package:orionekox/features/agent/agent_stats_page.dart';
import 'package:orionekox/features/agent/agent_template_page.dart';
import 'package:orionekox/features/agent/agent_today_page.dart';
import 'package:orionekox/features/agent/agent_workspace_page.dart';
import 'package:orionekox/features/agent/persona_editor_page.dart';
import 'package:orionekox/features/assessments/ox_assessment_page.dart';
import 'package:orionekox/features/agent_diary/agent_diary_page.dart';
import 'package:orionekox/features/appearance/appearance_center_page.dart';
import 'package:orionekox/features/appearance/font_settings_page.dart';
import 'package:orionekox/features/appearance/motion_settings_page.dart';
import 'package:orionekox/features/appearance/theme_editor_page.dart';
import 'package:orionekox/features/appearance/theme_presets_page.dart';
import 'package:orionekox/features/appearance/wallpaper_page.dart';
import 'package:orionekox/features/backup/backup_page.dart';
import 'package:orionekox/features/chat/attachments_page.dart';
import 'package:orionekox/features/chat/chat_find_page.dart';
import 'package:orionekox/features/chat/chat_export_sheet.dart';
import 'package:orionekox/features/chat/incoming_share_sheet.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/chat_workbench_page.dart';
import 'package:orionekox/features/chat/legacy_group_history_page.dart';
import 'package:orionekox/features/chat/group_chat_controller.dart';
import 'package:orionekox/features/chat/group_chat_page.dart';
import 'package:orionekox/features/chat/message_branches_page.dart';
import 'package:orionekox/features/chat/message_detail_page.dart';
import 'package:orionekox/features/chat/quote_forward_page.dart';
import 'package:orionekox/features/chat/session_list_page.dart';
import 'package:orionekox/features/chat/session_settings_page.dart';
import 'package:orionekox/features/chat/voice_call_page.dart';
import 'package:orionekox/features/collection/collection_page.dart';
import 'package:orionekox/features/context_governance/context_governance_page.dart';
import 'package:orionekox/features/cross_platform/cross_platform_page.dart';
import 'package:orionekox/features/cross_platform/remote_conversations.dart';
import 'package:orionekox/features/cross_platform/remote_watch_sheet.dart';
import 'package:orionekox/features/cross_platform/desktop_continuation_sheet.dart';
import 'package:orionekox/features/cross_platform/desktop_gui_handoff_sheet.dart';
import 'package:orionekox/features/cross_platform/native_history_difference_sheet.dart';
import 'package:orionekox/features/cross_platform/native_conversation_browser.dart';
import 'package:orionekox/features/chat/transcript_import_sheet.dart';
import 'package:orionekox/features/cross_platform/ox_v4_devices_page.dart';
import 'package:orionekox/features/data_security/credentials_page.dart';
import 'package:orionekox/features/data_security/danger_zone_page.dart';
import 'package:orionekox/features/data_security/data_overview_page.dart';
import 'package:orionekox/features/data_security/data_security_hub_page.dart';
import 'package:orionekox/features/data_security/permissions_page.dart';
import 'package:orionekox/features/data_security/privacy_settings_page.dart';
import 'package:orionekox/features/dev_gallery/component_gallery_page.dart';
import 'package:orionekox/features/dev_gallery/state_gallery_page.dart';
import 'package:orionekox/features/diagnostics/diagnostics_page.dart';
import 'package:orionekox/features/integrations/automation_rules_page.dart';
import 'package:orionekox/features/integrations/workflow_runtime.dart';
import 'package:orionekox/core/services/workflows/ox_workflow_store.dart';
import 'package:orionekox/features/integrations/external_connections_page.dart';
import 'package:orionekox/features/integrations/mcp_servers_page.dart';
import 'package:orionekox/features/integrations/skills_manage_page.dart';
import 'package:orionekox/features/life/life_hub_page.dart';
import 'package:orionekox/features/life/ox_v4_apps_desk_page.dart';
import 'package:orionekox/features/life/ox_desk_note_editor.dart';
import 'package:orionekox/features/memory/memory_diff_page.dart';
import 'package:orionekox/features/memory/memory_source_page.dart';
import 'package:orionekox/features/memory/memory_timeline_page.dart';
import 'package:orionekox/features/memory/memory_workbench_page.dart';
import 'package:orionekox/features/phone_display/ox_phone_display_page.dart';
import 'package:orionekox/features/memory/recall_test_page.dart';
import 'package:orionekox/features/notifications/notifications_page.dart';
import 'package:orionekox/features/chat/chat_task_notifications.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart';
import 'package:orionekox/features/providers/providers_page.dart';
import 'package:orionekox/features/search/search_page.dart';
import 'package:orionekox/features/settings/searchable_settings.dart';
import 'package:orionekox/features/settings/tutorial_page.dart';
import 'package:orionekox/features/settings/system_assistant_page.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/features/terminal/ox_terminal_canvas.dart';
import 'package:orionekox/features/terminal/ox_terminal_controller.dart';
import 'package:orionekox/features/terminal/terminal_background_page.dart';
import 'package:orionekox/features/terminal/terminal_history_page.dart';
import 'package:orionekox/features/terminal/terminal_session_page.dart';
import 'package:orionekox/features/terminal/terminal_settings_page.dart';
import 'package:orionekox/features/tools/tool_execution_chain_page.dart';
import 'package:orionekox/features/tools/tools_page.dart';
import 'package:orionekox/features/tools/chat_plugin_menu.dart';
import 'package:orionekox/core/services/tools/ox_operit_linux_trial.dart';
import 'package:orionekox/core/services/tools/ox_operit_package_store.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';
import 'package:ox_glass/ox_glass.dart' show OxFrostedSheetSurface, OxGlassReveal;

class OxShell extends StatefulWidget {
  const OxShell({
    super.key,
    required this.router,
    required this.providers,
    this.onSaveSnapshot,
    this.workflows,
    this.onRestoreSnapshot,
  });

  final OxRouter router;
  final OxAppProviders providers;
  final OxWorkflowRuntime? workflows;
  final void Function(Map<String, String> snapshot)? onSaveSnapshot;
  final Map<String, String>? Function()? onRestoreSnapshot;

  @override
  State<OxShell> createState() => OxShellState();
}

class OxShellState extends State<OxShell> with TickerProviderStateMixin {
  late final OxLifecycleCoordinator _lifecycle;
  late final OxChatRuntimeController _chatRuntime;
  OxSessionGrouping _historyGrouping = OxSessionGrouping.time;
  late final OxGroupChatController _groupChats;
  late final OxChatTaskNotifications _replyNotifications;
  OxIncomingShareInbox? _incomingShares;
  OxAssistantActivationInbox? _assistantActivations;
  String? _assistantDisplayName;
  String? _assistantInputTarget;
  bool _assistantInputScheduled = false;
  OxWorkflowRuntime? _workflows;
  String? _workflowOpenError;
  OxChatTaskRef? _pendingReplyTask;
  bool _replyNavigationScheduled = false;
  late final OxTerminalController _terminalController;
  late final AnimationController _drawerCtrl;
  late final AnimationController _subRouteCtrl;
  late final AnimationController _destFadeCtrl;
  late final AnimationController _moreMenuCtrl;

  final GlobalKey<OxV4DevicesPageState> _devicesPageKey =
      GlobalKey<OxV4DevicesPageState>();
  final _chatPageKey = GlobalKey<ChatWorkbenchPageState>();
  final _desktopReplyReading = OxDesktopReplyReadingState();
  OxToolContext? _desktopBrowserOwner;
  VoidCallback? _browserMenuReturnFocus;
  VoidCallback? _browserReturnFocus;
  final OxPopGuardController _popGuardCtrl = OxPopGuardController();
  final _drawerTitleFocus = FocusNode(debugLabel: 'OrionekoX');
  final _drawerFocus = FocusScopeNode(debugLabel: '主导航');
  final ValueNotifier<bool> _navOverlayVisible = ValueNotifier(false);
  final ValueNotifier<bool> _chatAttachmentTrayOpen = ValueNotifier(false);
  final ValueNotifier<bool> _runningFromRoot = ValueNotifier(false);
  Timer? _terminalReplyRetryTimer;
  String? _terminalReplyRetryAttempt;
  int _terminalReplyRetryDelay = 3;
  bool _terminalReplyRetrying = false;
  bool _moreMenuOpen = false;
  bool _choosingTerminalFolder = false;
  bool _creatingChat = false;
  bool _desktopSheetOpen = false;
  final _desktopGuiSharing = OxDesktopGuiSharing();
  Future<List<OxInstalledOperitPackage>>? _chatMenuPackages;
  bool _drawerRequestedOpen = false;
  FocusNode? _drawerReturnFocus;
  double _drawerDragProgress = 0.0;
  bool _devicesInPairMode = false;
  int _focusChatEpoch = 0;
  double _dragStartX = 0.0;
  double _dragStartProgress = 0.0;
  bool _draggingDrawer = false;
  bool _draggingBack = false;
  late OxV4NavDestination _lastDest;
  late bool _lastToolTerminal;
  late bool _wasOverlaySecondary;
  late int _previousRouteDepth;
  int _overlayDirection = 0;
  OxRouteEntry? _previousRouteEntry;
  Widget? _cachedOverlayWidget;
  bool _cachedSearchExpansion = false;
  (OxRouteEntry, OxSearchOrigin)? _searchExpansion;
  OxRouteEntry? _searchKeyboardEntry;
  final _searchInputResume = Expando<Object>();
  final _searchHistory = Expando<PageStorageBucket>();
  final _searchRestoresReading = Expando<bool>();
  final _sessionSettingsNames = Expando<OxSessionSettingsNameDraft>();
  final _toolLogFocus = Expando<OxToolLogTarget>();
  final _memoryQuery = Expando<String>();
  final _memoryResults = Expando<({String agent, String query, double offset})>();
  final _memoryLibraryViews =
      Expando<({String agent, OxMemoryLibraryView view})>();
  final _memoryTabOrigin = Object();
  final _memoryAgentChoice = Expando<String>();
  final _memoryRouteOwner = Expando<String>();
  FocusNode? _trackedEditableFocus;
  bool _imeDismissedForFocus = false;
  double _lastBottomViewInset = 0;
  DateTime? _lastRootBackAt;
  final ValueNotifier<int> _imeBackRevision = ValueNotifier<int>(0);

  static bool _isEditableFocus(FocusNode? node) {
    if (node == null || !node.hasFocus) return false;
    final ctx = node.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText ||
        ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  void _onPrimaryFocusChanged() {
    final focus = FocusManager.instance.primaryFocus;
    if (_isEditableFocus(focus)) {
      if (!identical(focus, _trackedEditableFocus)) {
        _trackedEditableFocus = focus;
        _imeDismissedForFocus = false;
        _lastBottomViewInset = 0.0;
        _imeBackRevision.value++;
      }
    } else if (_trackedEditableFocus != null || _imeDismissedForFocus) {
      _trackedEditableFocus = null;
      _imeDismissedForFocus = false;
      _imeBackRevision.value++;
    }
  }

  @override
  void initState() {
    super.initState();
    widget.providers.ensureBuiltinTools();
    unawaited(
      OxDisplayService.setPreferredRefreshRate(
        widget.providers.preferredRefreshRate,
      ),
    );
    _chatRuntime = widget.workflows?.chat ?? OxChatRuntimeController(
      appProviders: widget.providers,
      persistence: widget.providers.persistence,
      seedInitialDemo: false,
    );
    if (OxSystemAssistant.isAndroid) _chatRuntime.attachAssistantReply();
    _groupChats = OxGroupChatController(widget.providers);
    _openWorkflows();
    _chatRuntime.addListener(_updateRunningFromRoot);
    _chatRuntime.addListener(_checkBrowserOwner);
    _chatRuntime.addListener(_checkMemoryVisit);
    widget.providers.addListener(_checkMemoryVisit);
    FocusManager.instance.addEarlyKeyEventHandler(_handleNavigationKey);
    FocusManager.instance.addListener(_onPrimaryFocusChanged);
    _chatAttachmentTrayOpen.addListener(_syncAttachmentTrayEscape);
    _popGuardCtrl.addListener(_scheduleReplyNavigation);
    _replyNotifications = OxChatTaskNotifications(
      _chatRuntime,
      widget.providers,
      _openReplyTask,
      hasContactNotice: (task) => _workflows?.hasContactNotice(task) == true,
    )..attach();
    if (!kIsWeb && {TargetPlatform.android, TargetPlatform.linux}.contains(defaultTargetPlatform)) {
      _incomingShares = OxIncomingShareInbox(
        canReview: () => mounted && ModalRoute.isCurrentOf(context) != false && !_popGuardCtrl.hasGuards,
        review: _reviewSystemShare,
        onDraftDeferred: () => OxToast.show(
          context, '可在「设置 → Android 助手」继续处理草稿',
        ),
        onError: () => OxToast.show(context, '无法读取待处理的分享，请重新打开应用。'),
      )..attach();
      _popGuardCtrl.addListener(_scheduleSystemShare);
    }
    _terminalController = OxTerminalController(
      archiveUntrackedSessions: true,
      onSessionEnded: (entry) => unawaited(_rememberTerminalHistory([entry])),
    );
    unawaited(_terminalController.restoreRunning());
    TerminalBackgroundPage.attach(() {
      if (mounted) unawaited(TerminalBackgroundPage.show(context));
    });
    _syncTerminalSettings();
    widget.providers.addListener(_syncTerminalSettings);
    widget.router.addListener(_handleRouterChanged);

    _drawerCtrl = AnimationController(vsync: this)
      ..addListener(_updateDrawerProgress);
    _wasOverlaySecondary = _isOverlaySecondaryView;
    _previousRouteDepth = widget.router.currentDepth;
    _previousRouteEntry = widget.router.activeSubEntry;
    _subRouteCtrl = AnimationController.unbounded(
      vsync: this,
      value: _wasOverlaySecondary ? 1.0 : 0.0,
    );
    _destFadeCtrl = AnimationController(
      vsync: this,
      duration: OxMotionSpec.moveDuration,
      value: 1.0,
    );
    _moreMenuCtrl = AnimationController.unbounded(
      vsync: this,
      value: 0.0,
    )..addListener(_updateNavOverlayVisibility);
    _lastDest = _activeDestination;
    _lastToolTerminal = _isTerminalFromToolCard;

    _lifecycle = OxLifecycleCoordinator(
      router: widget.router,
      providers: widget.providers,
      onSaveSnapshot: widget.onSaveSnapshot,
      onRestoreSnapshot: widget.onRestoreSnapshot,
      onBackground: () {
        _chatRuntime.checkpointActiveReply();
        _groupChats.checkpoint();
      },
      onForegroundChanged: (foreground) {
        widget.providers.guiActivity.setForeground(foreground);
        if (foreground) {
          _terminalReplyRetryDelay = 3;
          unawaited(_retryTerminalReply());
        } else {
          _terminalReplyRetryTimer?.cancel();
          _terminalReplyRetryTimer = null;
        }
      },
    );
    _lifecycle.attach();
    widget.providers.guiActivity.setForeground(_lifecycle.inForeground);
    _chatRuntime.addListener(_scheduleTerminalReplyRetry);
    _scheduleTerminalReplyRetry();
    if (OxSystemAssistant.isAndroid) {
      widget.providers.addListener(_syncAssistantDisplayName);
      _syncAssistantDisplayName();
      _assistantActivations = OxAssistantActivationInbox(onActivate: _openSystemAssistant)
        ..attach();
    }
  }

  void _syncTerminalSettings() {
    _terminalController.applySettings(
      fontSize: widget.providers.terminalFontSize,
      cursor: widget.providers.terminalCursor,
      scrollback: widget.providers.terminalScrollback,
    );
  }

  void _handleRouterChanged() {
    if (!mounted) return;
    if (!_isChatRoot) {
      _assistantInputTarget = null;
      _browserMenuReturnFocus = null;
      _browserReturnFocus = null;
      widget.providers.desktopWindowControl?.release();
    }
    if (widget.router.activeSubEntry?.subRoute != OxSubRouteId.crossPlatform) {
      _devicesInPairMode = false;
    }
    if (!_isChatRoot) _chatAttachmentTrayOpen.value = false;
    final motion = _effectiveMotion;
    final reduce = !motion.enabled || motion.reduceMotion;

    final overlayNow = _isOverlaySecondaryView;
    final entry = widget.router.activeSubEntry;
    final previousEntry = _previousRouteEntry;
    final depth = widget.router.currentDepth;
    final routeChanged =
        !identical(entry, previousEntry) || depth != _previousRouteDepth;
    if (routeChanged) {
      _overlayDirection = depth.compareTo(_previousRouteDepth);
      _previousRouteEntry = entry;
      _previousRouteDepth = depth;
    }

    final destNow = _activeDestination;
    final toolNow = _isTerminalFromToolCard;
    final destinationChanged =
        destNow != _lastDest || toolNow != _lastToolTerminal;

    if (!overlayNow &&
        !_wasOverlaySecondary &&
        (routeChanged || destinationChanged)) {
      Tooltip.dismissAllToolTips();
    }
    if (!overlayNow && destinationChanged) {
      _lastDest = destNow;
      _lastToolTerminal = toolNow;
      if (reduce) {
        _destFadeCtrl.value = 1.0;
      } else {
        _destFadeCtrl.duration = motion.scale(OxMotionSpec.moveDuration);
        _destFadeCtrl.forward(from: 0.0);
      }
    }

    if (overlayNow == _wasOverlaySecondary) return;
    _wasOverlaySecondary = overlayNow;
    final target = overlayNow ? 1.0 : 0.0;
    if (!motion.enabled) {
      _subRouteCtrl.value = target;
      if (!overlayNow && widget.router.memoryVisit == null) {
        _cachedOverlayWidget = null;
      }
      return;
    }
    final searchTransition = entry?.subRoute == OxSubRouteId.search ||
        previousEntry?.subRoute == OxSubRouteId.search;
    final transition = motion.reduceMotion || searchTransition
        ? _subRouteCtrl.animateTo(
            target,
            duration: overlayNow
                ? motion.pageTransitionDuration
                : motion.pageReturnDuration,
            curve: motion.reduceMotion
                ? Curves.linear
                : OxMotionSpec.pageTransitionCurve,
          )
        : _subRouteCtrl.animateWith(
            ScrollSpringSimulation(
              motion.scaleSpring(OxMotionSpec.softSpring),
              _subRouteCtrl.value.clamp(0.0, 1.0),
              target,
              0.0,
            ),
          );
    if (!overlayNow) {
      transition.whenCompleteOrCancel(() {
        if (mounted &&
            !_isOverlaySecondaryView &&
            widget.router.memoryVisit == null &&
            _subRouteCtrl.value <= 0.001) {
          setState(() => _cachedOverlayWidget = null);
        }
      });
    }
  }

  @override
  void dispose() {
    _chatRuntime.removeListener(_checkBrowserOwner);
    widget.providers.guiActivity.setForeground(false);
    widget.router.removeListener(_handleRouterChanged);
    widget.providers.removeListener(_syncTerminalSettings);
    _drawerCtrl.dispose();
    _drawerTitleFocus.dispose();
    _drawerFocus.dispose();
    _subRouteCtrl.dispose();
    _destFadeCtrl.dispose();
    _moreMenuCtrl.dispose();
    _navOverlayVisible.dispose();
    _chatAttachmentTrayOpen.removeListener(_syncAttachmentTrayEscape);
    FocusManager.instance.removeLateKeyEventHandler(_handleAttachmentTrayEscape);
    _chatAttachmentTrayOpen.dispose();
    _workflows?.dispose();
    _incomingShares?.dispose();
    _assistantActivations?.dispose();
    widget.providers.removeListener(_syncAssistantDisplayName);
    _popGuardCtrl.removeListener(_scheduleSystemShare);
    _replyNotifications.dispose();
    _terminalReplyRetryTimer?.cancel();
    _chatRuntime.removeListener(_scheduleTerminalReplyRetry);
    _popGuardCtrl.removeListener(_scheduleReplyNavigation);
    _popGuardCtrl.dispose();
    _chatRuntime.removeListener(_updateRunningFromRoot);
    _chatRuntime.removeListener(_checkMemoryVisit);
    widget.providers.removeListener(_checkMemoryVisit);
    FocusManager.instance.removeEarlyKeyEventHandler(_handleNavigationKey);
    FocusManager.instance.removeListener(_onPrimaryFocusChanged);
    _imeBackRevision.dispose();
    _runningFromRoot.dispose();
    _desktopGuiSharing.dispose();
    TerminalBackgroundPage.detach();
    _terminalController.detach();
    _chatRuntime.flushDraftNow(bestEffort: true);
    _groupChats.dispose();
    _chatRuntime.dispose();
    _lifecycle.detach();
    super.dispose();
  }

  OxMotionConfig get _effectiveMotion {
    final motion = widget.providers.motion;
    return MediaQuery.maybeDisableAnimationsOf(context) == true
        ? motion.copyWith(reduceMotion: true)
        : motion;
  }

  void _updateRunningFromRoot() {
    _runningFromRoot.value = _chatRuntime.phase == OxStreamPhase.streaming ||
        _chatRuntime.phase == OxStreamPhase.reconnecting;
  }

  Widget _switchOverlayPage(BuildContext context, OxMotionConfig motion) {
    final current = _cachedOverlayWidget!;
    final direction = _overlayDirection *
        (Directionality.of(context) == TextDirection.rtl ? -1 : 1);
    final lateral = direction != 0;
    return AnimatedSwitcher(
      duration: lateral
          ? motion.pageTransitionDuration
          : motion.scale(OxMotionSpec.exitDuration),
      reverseDuration: lateral
          ? motion.pageReturnDuration
          : motion.scale(OxMotionSpec.exitDuration),
      switchInCurve: OxMotionSpec.pageTransitionCurve,
      switchOutCurve: OxMotionSpec.standardCurve,
      layoutBuilder: (active, previous) => Stack(
        fit: StackFit.expand,
        children: [
          for (final page in previous)
            ExcludeSemantics(
              child: ExcludeFocus(
                child: IgnorePointer(
                  child: TickerMode(
                    enabled: false,
                    child: TooltipVisibility(visible: false, child: page),
                  ),
                ),
              ),
            ),
          ?active,
        ],
      ),
      transitionBuilder: (page, progress) {
        final incoming = page.key == current.key;
        final offset = direction * (incoming ? 0.18 : -0.10);
        final slide = Tween<Offset>(
          begin: Offset(offset, 0),
          end: Offset.zero,
        ).animate(progress);
        return FadeTransition(
          opacity: progress,
          child: SlideTransition(position: slide, child: page),
        );
      },
      child: current,
    );
  }

  OxToolContext _desktopToolOwner() => (
    agentId: _chatRuntime.activeSession.agentId,
    sessionId: _chatRuntime.activeSessionId,
  );

  Future<bool> _openChatWebLink(Uri uri) async {
    final browser = widget.providers.desktopBrowser;
    if (browser == null || !_isChatRoot || browser.agentControls) return false;
    final owner = _desktopToolOwner();
    final returnFocus = _chatPageKey.currentState?.rememberComposerFocus();
    bool isCurrent() => mounted && _isChatRoot && _desktopToolOwner() == owner;
    try {
      await browser.open(owner);
    } on Exception {
      return !isCurrent();
    }
    if (!isCurrent() || browser.scope != owner) return true;
    if (browser.agentControls) return false;
    _showDesktopBrowser(owner, returnFocus);
    try {
      final address = uri.toString();
      final same = browser.tabs.where((tab) => tab.url == address).firstOrNull;
      if (same != null) {
        await browser.selectTab(same.id);
      } else {
        if (browser.activeTab?.url != 'about:blank') await browser.newTab();
        if (isCurrent() && _desktopBrowserOwner == owner) {
          await browser.openUrl(address);
        }
      }
    } on Exception {
      if (mounted && isCurrent() && _desktopBrowserOwner == owner) {
        OxToast.show(
          context,
          '无法加载网页，请检查地址和网络。',
          tone: OxToastTone.error,
        );
      }
    }
    return true;
  }

  void _showDesktopBrowser(OxToolContext owner, VoidCallback? returnFocus) {
    setState(() {
      if (_desktopBrowserOwner != owner || returnFocus != null) {
        _browserReturnFocus = returnFocus;
      }
      _desktopBrowserOwner = owner;
    });
  }

  void _hideDesktopBrowser(OxToolContext owner) {
    if (_desktopBrowserOwner != owner) return;
    final returnFocus = _browserReturnFocus;
    widget.providers.desktopBrowser?.setAgentControl(false);
    setState(() {
      _desktopBrowserOwner = null;
      _browserReturnFocus = null;
    });
    if (returnFocus == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !_isChatRoot ||
          _desktopToolOwner() != owner ||
          _desktopBrowserOwner != null ||
          _desktopSheetOpen ||
          _navOverlayVisible.value ||
          _chatAttachmentTrayOpen.value ||
          ModalRoute.isCurrentOf(context) != true) {
        return;
      }
      // 浏览器焦点释放后，保留已移到其他可见控件的焦点。
      final focus = FocusManager.instance.primaryFocus;
      if (focus != null &&
          focus is! FocusScopeNode &&
          focus.context?.mounted == true) {
        return;
      }
      returnFocus();
    });
  }

  void _checkBrowserOwner() {
    final browser = widget.providers.desktopBrowser;
    final owner = _desktopToolOwner();
    final windows = widget.providers.desktopWindowControl;
    if (windows?.owner case final scope? when scope != owner) windows!.release();
    if (browser?.scope case final scope? when scope != owner) {
      unawaited(browser!.close().catchError((Object _) {}));
    }
    if (mounted && _desktopBrowserOwner != null && _desktopBrowserOwner != owner) {
      setState(() {
        _desktopBrowserOwner = null;
        _browserReturnFocus = null;
      });
    }
  }

  Widget _withDesktopBrowser(Widget chat, {required bool canShow}) {
    final windows = widget.providers.desktopWindowControl;
    final browser = widget.providers.desktopBrowser;
    if (browser == null && windows == null) return chat;

    final chatOwner = _desktopToolOwner();
    final owner = canShow ? _desktopBrowserOwner : null;
    final agent = widget.providers.resolveAgent(chatOwner.agentId);
    return DesktopBrowserSplit(
      chat: windows == null
          ? chat
          : Column(
              children: [
                if (canShow)
                  DesktopWindowStatus(
                    control: windows,
                    owner: chatOwner,
                    agentName: agent.name,
                  )
                else
                  const SizedBox.shrink(),
                Expanded(child: chat),
              ],
            ),
      browser: browser != null && owner != null
          ? DesktopBrowserPage(
              key: ValueKey(owner),
              browser: browser,
              owner: owner,
              agentName: agent.name,
              canHandOff: !widget.providers.agentUsesHarness(agent) &&
                  agent.allowsAppToolCalls,
              onClose: () => _hideDesktopBrowser(owner),
            )
          : null,
    );
  }

  void _scheduleTerminalReplyRetry() {
    final attempt = _lifecycle.inForeground
        ? _chatRuntime.terminalReplyRecoveryAttempt
        : null;
    if (attempt == null || attempt != _terminalReplyRetryAttempt) {
      _terminalReplyRetryTimer?.cancel();
      _terminalReplyRetryTimer = null;
    }
    if (attempt == null ||
        _terminalReplyRetrying ||
        _terminalReplyRetryTimer != null) {
      return;
    }
    if (attempt != _terminalReplyRetryAttempt) {
      _terminalReplyRetryAttempt = attempt;
      _terminalReplyRetryDelay = 3;
    }
    _terminalReplyRetryTimer = Timer(
      Duration(seconds: _terminalReplyRetryDelay),
      () {
        _terminalReplyRetryTimer = null;
        if (!mounted ||
            !_lifecycle.inForeground ||
            _chatRuntime.terminalReplyRecoveryAttempt != attempt) {
          return;
        }
        _terminalReplyRetryDelay = math.min(30, _terminalReplyRetryDelay * 2);
        unawaited(_retryTerminalReply());
      },
    );
  }

  Future<void> _retryTerminalReply() async {
    if (_terminalReplyRetrying || !_lifecycle.inForeground) return;
    _terminalReplyRetrying = true;
    try {
      await _chatRuntime.resumeTerminalReplyOnForeground(
        canResume: () => mounted && _lifecycle.inForeground,
      );
    } finally {
      _terminalReplyRetrying = false;
      if (mounted) _scheduleTerminalReplyRetry();
    }
  }

  bool get _isDrawerVisible =>
      _drawerRequestedOpen || _draggingDrawer || _drawerCtrl.isAnimating;
  bool get _isMoreMenuVisible => _moreMenuOpen || _moreMenuCtrl.value > 0.001;
  bool get _isChatRoot =>
      widget.router.tab == OxMainTab.chat && !widget.router.hasSubRoute;

  void _updateNavOverlayVisibility() {
    _navOverlayVisible.value = _isDrawerVisible || _isMoreMenuVisible;
    _scheduleAssistantInputFocus();
  }

  void _openMoreMenu() {
    if (_moreMenuOpen) return;
    _browserMenuReturnFocus = _isChatRoot && widget.providers.desktopBrowser != null
        ? _chatPageKey.currentState?.rememberComposerFocus()
        : null;
    _chatMenuPackages = _activeDestination == OxV4NavDestination.chat &&
            !kIsWeb &&
            (defaultTargetPlatform == TargetPlatform.android ||
                defaultTargetPlatform == TargetPlatform.linux &&
                    OxOperitLinuxTrial.installed)
        ? widget.providers.operitChatTools?.store.list()
        : null;
    setState(() => _moreMenuOpen = true);
    _updateNavOverlayVisibility();
    FocusManager.instance.primaryFocus?.unfocus();
    final motion = _effectiveMotion;
    OxHaptics.trigger(OxHapticKind.tap, enabled: motion.hapticsEnabled);
    if (!motion.physicsEnabled) {
      _moreMenuCtrl.value = 1.0;
    } else {
      _moreMenuCtrl.animateWith(
        ScrollSpringSimulation(
          motion.scaleSpring(OxMotionSpec.tactileSpring),
          _moreMenuCtrl.value.clamp(0.0, 1.0),
          1.0,
          _moreMenuCtrl.velocity,
        ),
      );
    }
  }

  void _closeMoreMenu() {
    if (!_moreMenuOpen) return;
    _browserMenuReturnFocus = null;
    setState(() => _moreMenuOpen = false);
    _updateNavOverlayVisibility();
    final motion = _effectiveMotion;
    if (!motion.physicsEnabled) {
      _moreMenuCtrl.value = 0.0;
    } else {
      _moreMenuCtrl.animateBack(
        0.0,
        duration: motion.scale(OxMotionSpec.exitDuration),
        curve: OxMotionSpec.exitCurve,
      );
    }
  }

  void _openDrawer() {
    _drawerReturnFocus = _drawerTitleFocus;
    _closeMoreMenu();
    _settleDrawer(open: true, velocity: _drawerCtrl.velocity);
  }

  void _closeDrawer({bool restoreFocus = true}) {
    if (!restoreFocus) _drawerReturnFocus = null;
    if (!_drawerRequestedOpen && !_draggingDrawer) return;
    _settleDrawer(open: false, velocity: _drawerCtrl.velocity);
  }

  void _settleDrawer({required bool open, required double velocity}) {
    if (open && !_drawerRequestedOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _drawerRequestedOpen &&
            ModalRoute.isCurrentOf(context) == true) {
          _drawerFocus.requestFocus();
        }
      });
    }
    _drawerRequestedOpen = open;
    _draggingDrawer = false;
    final motion = _effectiveMotion;
    final target = open ? 1.0 : 0.0;
    if (!motion.physicsEnabled || (_drawerCtrl.value - target).abs() < 0.001) {
      _drawerCtrl.value = target;
      return;
    }
    if (open) {
      final spring = ScrollSpringSimulation(
        motion.scaleSpring(OxMotionSpec.softSpring),
        _drawerCtrl.value,
        target,
        velocity.clamp(-6.0, 6.0),
      );
      _drawerCtrl.animateWith(spring);
    } else {
      final remaining = _drawerCtrl.value.clamp(0.0, 1.0);
      final speedBoost = (-velocity).clamp(0.0, 6.0);
      final baseMs = (190 * remaining.clamp(0.45, 1.0) - speedBoost * 12)
          .clamp(115.0, 190.0)
          .round();
      _drawerCtrl.animateBack(
        0.0,
        duration: motion.scale(Duration(milliseconds: baseMs)),
        curve: Curves.easeOutCubic,
      );
    }
    _updateDrawerProgress();
  }

  void _updateDrawerProgress() {
    final previousFocus = _drawerReturnFocus;
    if (!_isDrawerVisible && previousFocus != null) {
      _drawerReturnFocus = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            _navOverlayVisible.value ||
            ModalRoute.isCurrentOf(context) != true) {
          return;
        }
        for (final node in [previousFocus, _drawerTitleFocus]) {
          if (node.parent != null &&
              node.context?.mounted == true &&
              node.canRequestFocus) {
            node.requestFocus();
            break;
          }
        }
      });
    }
    _updateNavOverlayVisibility();
  }

  void _beginDrawerDrag(DragStartDetails _) {
    if (!_isDrawerVisible) {
      _drawerReturnFocus = FocusManager.instance.primaryFocus;
      _closeMoreMenu();
    }
    _draggingDrawer = true;
    _drawerDragProgress = _drawerCtrl.value;
    _drawerCtrl.stop();
    _updateNavOverlayVisibility();
  }

  void _updateDrawerDrag(DragUpdateDetails details, double drawerWidth) {
    if (!_draggingDrawer) return;
    final delta = details.primaryDelta ?? 0;
    _drawerDragProgress = (_drawerDragProgress + delta / drawerWidth).clamp(
      0.0,
      1.0,
    );
    if (_effectiveMotion.physicsEnabled) _drawerCtrl.value = _drawerDragProgress;
  }

  void _endDrawerDrag(DragEndDetails details, double drawerWidth) {
    if (!_draggingDrawer) return;
    final velocity = details.primaryVelocity ?? 0;
    final open = velocity.abs() >= OxMotionSpec.swipeCommitVelocity
        ? velocity > 0
        : _drawerDragProgress >= OxMotionSpec.swipeCommitFraction;
    _settleDrawer(open: open, velocity: velocity / drawerWidth);
  }

  void _cancelDrawerDrag() {
    if (_draggingDrawer) {
      _settleDrawer(open: _drawerRequestedOpen, velocity: 0);
    }
  }

  void _beginEdgeDrag(DragStartDetails details) {
    _draggingBack =
        widget.router.memoryVisit != null ||
        _isTerminalFromToolCard ||
        _isDevicesPairSubView ||
        _isOverlaySecondaryView;
    if (_draggingBack) {
      _dragStartX = details.globalPosition.dx;
      _dragStartProgress = _subRouteCtrl.value.clamp(0.0, 1.0);
      _subRouteCtrl.stop();
    } else {
      _beginDrawerDrag(details);
    }
  }

  void _updateEdgeDrag(
    DragUpdateDetails details,
    double screenWidth,
    double drawerWidth,
  ) {
    final delta = details.globalPosition.dx - _dragStartX;
    if (_draggingBack && widget.router.memoryVisit != null && _effectiveMotion.physicsEnabled) {
      _subRouteCtrl.value = (_dragStartProgress + delta / screenWidth).clamp(0.0, 1.0);
    } else if (_draggingBack &&
        _isOverlaySecondaryView &&
        _effectiveMotion.physicsEnabled) {
      _subRouteCtrl.value = (_dragStartProgress - delta / screenWidth).clamp(
        0.0,
        1.0,
      );
    } else if (_draggingDrawer) {
      _updateDrawerDrag(details, drawerWidth);
    }
  }

  Future<void> _endEdgeDrag(
    DragEndDetails details,
    double screenWidth,
    double drawerWidth,
  ) async {
    if (_draggingDrawer) {
      _endDrawerDrag(details, drawerWidth);
      return;
    }
    if (!_draggingBack) return;
    final velocity = details.primaryVelocity ?? 0;
    _draggingBack = false;
    final delta = details.globalPosition.dx - _dragStartX;
    final shouldPop =
        delta > screenWidth * OxMotionSpec.swipeCommitFraction ||
        velocity > OxMotionSpec.swipeCommitVelocity;
    if (shouldPop && await _popFromShellGuarded()) return;
    if (mounted && widget.router.memoryVisit != null) {
      _springBackOverlay(target: 0, normalizedVelocity: velocity / screenWidth);
    } else if (mounted && _isOverlaySecondaryView) {
      _springBackOverlay(normalizedVelocity: shouldPop ? 0 : -velocity / screenWidth);
    }
  }

  void _cancelEdgeDrag() {
    if (_draggingBack && widget.router.memoryVisit != null) {
      _springBackOverlay(target: 0);
    } else if (_draggingBack && _isOverlaySecondaryView) {
      _springBackOverlay();
    }
    _cancelDrawerDrag();
    _draggingBack = false;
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

  bool get _isPairingFromChat =>
      _isDevicesPairSubView && widget.router.activeSubEntry?.params['origin'] == 'toolPair';

  bool get _usesV4TopBar {
    final activeSub = widget.router.activeSubEntry;
    if (activeSub == null) {
      return widget.router.tab != OxMainTab.memory &&
          widget.router.tab != OxMainTab.workspace;
    }
    return activeSub.subRoute == OxSubRouteId.terminal ||
        (activeSub.subRoute == OxSubRouteId.crossPlatform &&
            activeSub.params['v4'] == 'devices');
  }

  /// 是否处于自带独立顶栏的全屏覆盖二级页（含深链直接落入 memory/workspace 标签）。
  bool get _isOverlaySecondaryView => !_usesV4TopBar;

  String? get _desktopSearchShortcut => kIsWeb
      ? null
      : switch (defaultTargetPlatform) {
          TargetPlatform.macOS => '⌘K',
          TargetPlatform.linux || TargetPlatform.windows => 'Ctrl+K',
          _ => null,
        };

  Future<bool> _popFromShellGuarded() async {
    if (_popGuardCtrl.hasGuards) {
      final allowed = await _popGuardCtrl.confirmCanPop();
      if (!allowed || !mounted) return false;
    }
    _popFromShell();
    return true;
  }

  void _springBackOverlay({double target = 1.0, double normalizedVelocity = 0.0}) {
    final motion = _effectiveMotion;
    if (!motion.physicsEnabled) {
      _subRouteCtrl.value = target;
      return;
    }
    _subRouteCtrl.animateWith(
      ScrollSpringSimulation(
        motion.scaleSpring(OxMotionSpec.softSpring),
        _subRouteCtrl.value.clamp(0.0, 1.0),
        target,
        normalizedVelocity.clamp(-4.0, 4.0),
      ),
    );
  }

  void _popFromShell() {
    if (_isDevicesPairSubView && !_isPairingFromChat) {
      _devicesPageKey.currentState?.exitPairView();
      return;
    }
    if (_isTerminalFromToolCard) {
      _returnFromToolTerminal();
      return;
    }
    if (!widget.router.pop() &&
        (widget.router.tab == OxMainTab.memory ||
            widget.router.tab == OxMainTab.workspace)) {
      widget.router.switchTab(OxMainTab.chat);
    }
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

  void _selectDestination(
    OxV4NavDestination dest, {
    bool openInitialTerminal = true,
  }) {
    _closeDrawer(restoreFocus: false);
    _closeMoreMenu();
    if (dest != OxV4NavDestination.devices && _devicesInPairMode) {
      _devicesInPairMode = false;
    }
    switch (dest) {
      case OxV4NavDestination.chat:
        widget.router.switchTab(OxMainTab.chat);
        widget.router.popToRootOfTab();
      case OxV4NavDestination.terminal:
        if (openInitialTerminal &&
            _terminalController.sessions.isEmpty &&
            _terminalController.isPlatformSupported) {
          unawaited(_terminalController.openInitialSession());
        }
        if (widget.router.activeSubEntry?.subRoute == OxSubRouteId.terminal &&
            !_isTerminalFromToolCard) {
          return;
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
    _closeDrawer(restoreFocus: false);
    _closeMoreMenu();
    if (_activeDestination == OxV4NavDestination.devices &&
        _devicesPageKey.currentState != null) {
      _devicesPageKey.currentState!.enterPairView();
      return;
    }
    widget.router.switchTab(OxMainTab.settings);
    widget.router.popToRootOfTab();
    _devicesInPairMode = true;
    widget.router.pushSubRoute(
      OxSubRouteId.crossPlatform,
      onTab: OxMainTab.settings,
      params: const <String, String>{'v4': 'devices', 'mode': 'pair'},
    );
  }

  void _openToolPairing(String endpoint) {
    _devicesInPairMode = true;
    widget.router.pushSubRoute(
      OxSubRouteId.crossPlatform,
      onTab: OxMainTab.chat,
      params: {
        'v4': 'devices',
        'origin': 'toolPair',
        'mode': 'pair',
        'pairEndpoint': endpoint,
      },
    );
  }

  void _openWorkflows() {
    try {
      widget.providers.ensureWorkflowBackupRestored();
      final workflows = widget.workflows ?? OxWorkflowRuntime(
        OxWorkflowStore.open(widget.providers.persistence?.filePath),
        _chatRuntime,
      );
      _workflows = workflows;
      _workflowOpenError = null;
      workflows.automation.openChat = _openReplyTask;
      unawaited(workflows.initialize().then((_) {
        if (mounted) return workflows.automation.attach(foreground: true);
      }));
    } catch (error) {
      _workflowOpenError = '无法打开工作流存储：$error';
    }
  }

  void _scheduleSystemShare() => _incomingShares?.schedule();

  void _syncAssistantDisplayName() {
    final binding = widget.providers.systemAssistantBinding;
    final name = binding == null
        ? ''
        : widget.providers.activeAgentById(binding.agent)?.name ?? '';
    if (name == _assistantDisplayName) return;
    _assistantDisplayName = name;
    unawaited(OxSystemAssistant.setDisplayName(name));
  }

  void _openSystemAssistantSettings() {
    widget.router.pushSubRoute(
      OxSubRouteId.systemAssistant,
      onTab: OxMainTab.settings,
    );
  }

  void _openSystemAssistant(OxAssistantActivation activation) {
    if (!mounted) return;
    if (ModalRoute.of(context)?.isCurrent == false || _popGuardCtrl.hasGuards) {
      OxToast.show(context, '请先完成当前操作，再打开 Android 助手。');
      return;
    }

    final destination = _chatRuntime.systemAssistantDestination(
      sessionId: activation.sessionId,
    );
    if (destination == null) {
      _openSystemAssistantSettings();
      OxToast.show(context, '助手的 Agent 或会话已不可用，请重新选择。');
      return;
    }
    final agent = destination.agent;
    final target = destination.session;

    final String sessionId;
    try {
      if (target == null) {
        _chatRuntime.createSession('助手对话', agentId: agent);
        sessionId = _chatRuntime.activeSessionId;
      } else {
        sessionId = target.id;
      }
      _selectChatSession(sessionId);
      if (destination.saveSession) {
        _chatRuntime.flushDraftNow();
        widget.providers.setSystemAssistantBinding((agent: agent, session: sessionId));
      }
    } on Exception {
      OxToast.show(context, '无法打开助手会话，请检查应用存储后重试。', tone: OxToastTone.error);
      return;
    }
    _chatAttachmentTrayOpen.value = false;
    if (activation.mode == OxAssistantActivationMode.text) {
      _assistantInputTarget = sessionId;
      _scheduleAssistantInputFocus();
    } else {
      _assistantInputTarget = null;
      final startOnFocus = const {
        'voiceInteraction', 'assistIntent', 'quickSettings', 'volumeShortcut',
        'localWakeNotification', 'preview',
      }
          .contains(activation.source);
      unawaited(Navigator.of(context).push<void>(OxPageRoute(
        motionConfig: OxMotionScope.of(context),
        builder: (_) => VoiceCallPage(
          providers: widget.providers,
          chat: _chatRuntime,
          startOnFocus: startOnFocus,
          onReturnToCaller: startOnFocus && activation.canReturnToCaller
              ? () async {
                  final returned = await OxSystemAssistant.returnToCaller(activation.id);
                  if (!returned && mounted) OxToast.show(context, '无法切回之前的应用。');
                }
              : null,
        ),
      )));
    }
  }

  void _scheduleAssistantInputFocus() {
    if (_assistantInputTarget == null ||
        _assistantInputScheduled ||
        _navOverlayVisible.value) {
      return;
    }
    _assistantInputScheduled = true;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      _assistantInputScheduled = false;
      final target = _assistantInputTarget;
      _assistantInputTarget = null;
      if (target == null ||
          !mounted ||
          !_isChatRoot ||
          !OxAssistantActivationInbox.inForeground ||
          ModalRoute.of(context)?.isCurrent == false ||
          _popGuardCtrl.hasGuards) {
        return;
      }
      _chatPageKey.currentState?.focusAssistantInput(target);
    });
    binding.ensureVisualUpdate();
  }

  Future<bool?> _reviewAssistantDraft(OxIncomingShare share) async {
    final chat = _chatRuntime;
    String? visible(String id) => _chatPageKey.currentState?.visibleDraft(id);
    final review = share.needsDraftReview;
    final destination = review && share.assistantSessionId == null
        ? null
        : chat.systemAssistantDestination(sessionId: share.assistantSessionId);
    OxShareDestination? target;
    String? error;
    if (destination != null) {
      try {
        final session = destination.session ??
            chat.createSession('助手对话', agentId: destination.agent, select: false);
        target = (session: session, agent: destination.agent);
      } on Exception {
        error = '无法新建助手会话，请检查存储空间或选择其他会话。';
      }
    }

    OxShareReview? result;
    if (!review && target != null) {
      final id = target.session.id;
      final original = visible(id) ?? chat.savedDraftOf(id);
      final canLeave = (visible(chat.activeSessionId)?.length ?? 0) <=
          OxChatRuntimeController.maxDraftChars;
      if (original.isEmpty && (id == chat.activeSessionId || canLeave)) {
        error = chat.appendSystemShare(
          id: share.id,
          session: target.session,
          agent: target.agent,
          text: share.text,
          visibleDraft: original,
        );
        if (error == null) {
          result = (target: target, keepFile: false, openChat: true);
        }
      }
    }
    if (result == null) {
      var discarded = false;
      result = await OxSheet.show<OxShareReview>(
        context,
        title: '助手草稿',
        child: OxIncomingShareSheet(
          share: share,
          runtime: chat,
          editorDraft: visible,
          assistantTarget: target,
          initialError: error,
          onDiscardDraft: () => discarded = true,
        ),
      );
      if (result == null) return discarded ? false : null;
    }
    if (!mounted) return false;
    final saved = result.target;
    final id = saved.session.id;
    if (!chat.canReceiveShare(saved.session) || saved.session.agentId != saved.agent) {
      return false;
    }
    try {
      if (destination?.saveSession == true && saved == target &&
          widget.providers.systemAssistantBinding == (agent: saved.agent, session: null)) {
        widget.providers.setSystemAssistantBinding((agent: saved.agent, session: id));
      }
      if (result.openChat) {
        _selectChatSession(id);
        _chatPageKey.currentState?.refreshSharedDraft(id);
        _chatAttachmentTrayOpen.value = false;
        _assistantInputTarget = id;
        _scheduleAssistantInputFocus();
      } else {
        OxToast.show(context, '已加入「${saved.session.title}」草稿');
      }
    } on Exception {
      OxToast.show(context, '草稿已保存，请打开「${saved.session.title}」继续编辑。');
    }
    return false;
  }

  Future<bool?> _reviewSystemShare(OxIncomingShare share) async {
    if (_chatRuntime.hasAcceptedShare(share.id)) return true;
    if (share.isAssistantDraft) return _reviewAssistantDraft(share);
    final binding = widget.providers.systemAssistantBinding;
    final assistantSession = share.isAssistantScreen && binding != null
        ? _chatRuntime.sessions
              .where(
                (session) =>
                    session.id == binding.session &&
                    session.agentId == binding.agent &&
                    !session.usesDesktopSettings &&
                    _chatRuntime.canReceiveShare(session),
              )
              .firstOrNull
        : null;
    final result = await OxSheet.show<OxShareReview>(
      context,
      title: share.isRecoveredAttachment
          ? '确认所选附件'
          : share.isAssistantScreen ? '问屏' : '接收系统分享',
      child: OxIncomingShareSheet(
        share: share,
        runtime: _chatRuntime,
        editorDraft: (id) => _chatPageKey.currentState?.visibleDraft(id),
        assistantTarget: assistantSession == null
            ? null
            : (session: assistantSession, agent: assistantSession.agentId),
      ),
    );
    if (mounted &&
        result != null &&
        _chatRuntime.canReceiveShare(result.target.session) &&
        result.target.session.agentId == result.target.agent) {
      final id = result.target.session.id;
      if (result.openChat) {
        _selectChatSession(id);
        _chatPageKey.currentState?.refreshSharedDraft(id);
      } else {
        OxToast.show(context, '已加入「${result.target.session.title}」草稿');
      }
    }
    return result?.keepFile == true;
  }

  Future<void> _shareTerminalScreen(OxTerminalHistoryEntry entry, String text) async {
    final target = await chooseOxDraftDestination(context, _chatRuntime);
    if (!mounted || target == null) return;
    if (!widget.providers.terminalHistory.entries.any((record) =>
        record.id == entry.id && record.output == entry.output &&
        record.isScreen == entry.isScreen && record.command == entry.command)) {
      OxToast.show(context, '这份终端记录已更改或移除');
      return;
    }
    final id = target.session.id;
    final error = _chatRuntime.appendLocalText(
      session: target.session, agent: target.agent, text: text,
      visibleDraft: _chatPageKey.currentState?.visibleDraft(id),
    );
    if (error != null) {
      OxToast.show(context, error, tone: OxToastTone.error);
      return;
    }
    _selectChatSession(id);
    _chatPageKey.currentState?.refreshSharedDraft(id);
  }

  void _openReplyTask(OxChatTaskRef task) {
    if (!mounted ||
        (_chatRuntime.notificationMessage(task) == null &&
            _groupChats.groupForTask(task) == null)) {
      return;
    }
    _pendingReplyTask = task;
    _scheduleReplyNavigation();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ModalRoute.isCurrentOf(context);
    _scheduleSystemShare();
    _scheduleReplyNavigation();
  }

  void _scheduleReplyNavigation() {
    if (_pendingReplyTask == null || _replyNavigationScheduled) return;
    _replyNavigationScheduled = true;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      _replyNavigationScheduled = false;
      if (!mounted || ModalRoute.isCurrentOf(context) == false ||
          _popGuardCtrl.hasGuards) {
        return;
      }
      final task = _pendingReplyTask;
      _pendingReplyTask = null;
      if (task != null) _showReplyTask(task);
    });
    binding.ensureVisualUpdate();
  }

  void _showReplyTask(OxChatTaskRef task) {
    final group = _groupChats.groupForTask(task);
    if (group != null) {
      widget.router.pushSubRoute(
        OxSubRouteId.groupChat, onTab: OxMainTab.chat, targetId: group,
      );
      return;
    }
    if (_chatRuntime.notificationMessage(task) == null) return;
    _selectChatSession(task.session);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _chatRuntime.activeSessionId == task.session &&
          _chatRuntime.notificationMessage(task) != null) {
        _chatRuntime.revealMessage(task.message);
      }
    });
  }

  void _selectChatSession(String id) {
    _chatRuntime.switchSession(id);
    final sessionAgent = _chatRuntime.activeSession.agentId;
    if (sessionAgent.isNotEmpty) {
      widget.providers.setAgent(sessionAgent);
    }
    _selectDestination(OxV4NavDestination.chat);
  }

  OxAgentDiaryShareScope? _diaryShareScopeForSession(
    String agentId,
    OxChatSessionMeta session,
  ) {
    if (session.agentId != agentId || session.usesDesktopSettings) return null;
    return widget.providers.diaryShareScope(
      agentId,
      session.id,
      modelOverride: session.modelOverride,
    );
  }

  List<OxDiaryConversationChoice> _diaryConversationChoices(String agentId) {
    final providers = widget.providers;
    final agent = providers.activeAgentById(agentId);
    final provider = agent == null
        ? null
        : providers.resolveProviderForAgent(agent);
    if (provider == null) return const [];

    final activeId = _chatRuntime.activeSessionId;
    final choices = <OxDiaryConversationChoice>[];
    final titleCounts = <String, int>{};
    for (final session in _chatRuntime.sessions) {
      final scope = _diaryShareScopeForSession(agentId, session);
      if (scope == null) continue;
      final choice = (
        scope: scope,
        title: session.title,
        providerLabel: provider.name,
      );
      titleCounts.update(session.title, (count) => count + 1, ifAbsent: () => 1);
      if (session.id == activeId) {
        choices.insert(0, choice);
      } else {
        choices.add(choice);
      }
    }
    return [
      for (final choice in choices)
        if (titleCounts[choice.title] == 1)
          choice
        else
          (
            scope: choice.scope,
            title: '${choice.title} · ${choice.scope.sessionId == activeId ? '当前会话' : choice.scope.sessionId}',
            providerLabel: choice.providerLabel,
          ),
    ];
  }

  OxDiaryConversationSharing _diarySharingFor(
    OxRouteEntry origin,
    String agentId,
  ) => OxDiaryConversationSharing(
    choices: (owner) => mounted &&
            widget.router.activeSubEntry == origin &&
            owner == agentId
        ? _diaryConversationChoices(owner)
        : const [],
    openConversation: (sessionId) =>
        _openDiaryConversation(origin, agentId, sessionId),
    requestAccess: (sessionId, entryId, createdAtMs) {
      final date = DateTime.fromMillisecondsSinceEpoch(createdAtMs);
      final minutes = date.minute.toString().padLeft(2, '0');
      _openDiaryConversation(origin, agentId, sessionId,
        draft: '我想看看 ${date.month} 月 ${date.day} 日 ${date.hour}:$minutes 的私密日记。'
            '你愿意公开这篇吗？\n日记标识 $entryId',
      );
    },
  );

  void _openDiaryConversation(
    OxRouteEntry origin,
    String agentId,
    String sessionId, {
    String? draft,
  }) {
    if (!mounted || widget.router.activeSubEntry != origin) return;
    final session = _chatRuntime.sessions
        .where((row) => row.id == sessionId)
        .firstOrNull;
    if (session == null || _diaryShareScopeForSession(agentId, session) == null) {
      OxToast.show(context, '目标会话已不可用。');
      return;
    }
    if (_popGuardCtrl.hasGuards) {
      OxToast.show(context, '请先完成当前编辑，再打开会话。');
      return;
    }
    final shellRoute = ModalRoute.of(context);
    if (shellRoute == null || !shellRoute.isActive) return;
    Navigator.of(context).popUntil(
      (route) => identical(route, shellRoute) ||
          route.popDisposition != RoutePopDisposition.pop ||
          route.willHandlePopInternally,
    );
    if (!shellRoute.isCurrent) {
      OxToast.show(context, '请先完成当前操作，再打开会话。');
      return;
    }
    if (widget.router.tab != OxMainTab.chat) widget.router.popToRootOfTab();
    _selectChatSession(sessionId);
    setState(() => _focusChatEpoch++);
    if (draft != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _chatRuntime.activeSessionId != sessionId) return;
        final page = _chatPageKey.currentState;
        if (page == null) return;
        final error = page.appendPromptToDraft(sessionId, agentId, draft);
        if (error != null) OxToast.show(context, error);
      });
    }
  }

  Widget buildPhoneDisplayPage({VoidCallback? dismissPreview}) =>
      OxPhoneDisplayPage(
        providers: widget.providers,
        chat: _chatRuntime,
        onOpenConversation: (conversation) {
          final valid = _chatRuntime.sessions.any(
            (session) =>
                session.id == conversation.sessionId &&
                session.agentId == conversation.agentId,
          );
          if (!valid ||
              widget.providers.activeAgentById(conversation.agentId) == null) {
            OxToast.show(context, '授权对话已不可用。');
            return;
          }
          if (_popGuardCtrl.hasGuards) {
            OxToast.show(context, '请先完成当前操作，再打开授权对话。');
            return;
          }
          _selectChatSession(conversation.sessionId);
          dismissPreview?.call();
        },
      );

  void _selectAgent(String agentId) {
    final matching = _chatRuntime.recentSessions.where((s) => s.agentId == agentId);
    if (matching.isNotEmpty) {
      _selectChatSession(matching.first.id);
    } else {
      unawaited(_createChatForAgent(agentId, title: '新对话'));
    }
  }

  void _createNewChat() => unawaited(_createChatForAgent(widget.providers.currentAgentId));

  Future<void> _createChatForAgent(
    String agentId, {
    String title = '新会话',
    OxDesktopProjectRouteChoice? route,
  }) async {
    if (_creatingChat) return;
    _creatingChat = true;
    final router = widget.router;
    final tab = router.tab;
    final entry = router.activeSubEntry;
    final selection = widget.providers.currentAgentId;
    bool current() => mounted && identical(widget.router, router) &&
        router.tab == tab && identical(router.activeSubEntry, entry) &&
        widget.providers.currentAgentId == selection &&
        ModalRoute.of(context)?.isCurrent != false;
    try {
      final session = await _chatRuntime.createInteractiveSession(
        title,
        agentId: agentId,
        routeName: route?.name,
        expectedProjectDirectory: route?.directory,
        stillCurrent: current,
      );
      if (mounted && session != null && _chatRuntime.activeSessionId == session.id) {
        _selectDestination(OxV4NavDestination.chat);
      }
    } on OxHarnessException catch (error) {
      if (mounted && current()) OxToast.show(context, error.message, tone: OxToastTone.error);
    } on Exception {
      if (mounted && current()) OxToast.show(context, '无法创建会话，请检查应用存储后重试。', tone: OxToastTone.error);
    } finally {
      _creatingChat = false;
    }
  }

  void _selectTerminalSession(int index) {
    _terminalController.switchSession(index);
    _selectDestination(OxV4NavDestination.terminal);
  }

  Future<void> _createNewTerminal() async {
    _selectDestination(OxV4NavDestination.terminal, openInitialTerminal: false);
    if (_terminalController.isPlatformSupported) {
      await _terminalController.createNewSession();
    }
  }

  OxAgentSummary? get _chatProjectAgent {
    if (!const {TargetPlatform.linux, TargetPlatform.windows}.contains(defaultTargetPlatform)) {
      return null;
    }
    final owner = _chatRuntime.activeSession.agentId;
    final agent = widget.providers.currentAgent;
    return agent.id == owner && widget.providers.agentUsesHarness(agent) &&
        agent.harnessEndpoint == oxDesktopHarnessEndpoint ? agent : null;
  }

  Future<void> _openProjectRoutes(OxAgentSummary agent, {bool pickForSession = false}) async {
    final host = widget.providers.desktopHarnessHost;
    if (host == null) return;
    final selection = _chatRuntime.sessionSelectionRevision;
    final route = await oxPushPage<OxDesktopProjectRouteChoice>(
      context,
      OxDesktopProjectRoutesPage(
        host: host,
        directory: agent.harnessCwd,
        initialBackend: agent.harness,
        pickForSession: pickForSession,
      ),
    );
    if (!mounted || route == null ||
        _chatRuntime.sessionSelectionRevision != selection ||
        _chatProjectAgent?.id != agent.id ||
        _chatProjectAgent?.harnessCwd != agent.harnessCwd) {
      return;
    }
    await _createChatForAgent(agent.id, route: route);
  }

  Future<void> _openTerminalInFolder({OxAgentSummary? project}) async {
    if (_choosingTerminalFolder) return;
    final router = widget.router;
    final route = router.activeSubEntry;
    final tab = router.tab;
    final selection = _chatRuntime.sessionSelectionRevision;
    final origin = _activeDestination;
    var leftRoute = false;
    void trackRoute() {
      if (!identical(router.activeSubEntry, route) || router.tab != tab) leftRoute = true;
    }
    bool current() => !leftRoute && identical(widget.router, router) &&
        _activeDestination == origin &&
        (project == null || _chatRuntime.sessionSelectionRevision == selection &&
          _chatProjectAgent?.id == project.id && _chatProjectAgent?.harnessCwd == project.harnessCwd);
    _choosingTerminalFolder = true;
    router.addListener(trackRoute);
    String? folder;
    try {
      folder = project == null
          ? await OxFilePickerService.pickDesktopArchive(directory: true)
          : await widget.providers.desktopHarnessProject(project);
      if (folder == null || !mounted || !current()) return;
      if (!await _terminalController.restoreRunning()) {
        if (mounted && current()) OxToast.show(context, '无法读取本机终端会话，请重试。', tone: OxToastTone.error);
        return;
      }
      if (!mounted || !current()) return;
      final parts = Uri.directory(folder).pathSegments.where((s) => s.isNotEmpty).toList();
      var first = math.max(0, parts.length - 2);
      var name = parts.isEmpty ? '/' : parts.sublist(first).join('/');
      final names = _terminalController.sessions.map((session) => session.name).toSet();
      while (first > 0 && names.contains(name)) {
        name = parts.sublist(--first).join('/');
      }
      final entry = await _terminalController.createNewSession(name: name, cwd: folder);
      if (project != null && entry != null && mounted && current()) {
        _selectDestination(OxV4NavDestination.terminal, openInitialTerminal: false);
      }
    } on Exception catch (error) {
      if (!mounted || !current()) return;
      final message = switch (error) {
        PlatformException(code: 'PTY_DIRECTORY') => '无法进入所选文件夹，请检查目录是否存在及访问权限。',
        OxHarnessException(:final message) => message,
        _ when project == null && folder == null => '无法打开本机文件夹选择器。',
        _ => '未能在所选文件夹启动终端。',
      };
      OxToast.show(context, message, tone: OxToastTone.error);
    } finally {
      router.removeListener(trackRoute);
      _choosingTerminalFolder = false;
    }
  }

  Future<void> _saveTerminalScreen(OxPtySessionEntry session) async {
    if (!identical(_terminalController.activeSession, session)) return;
    final text = session.frame?.extractPlainText().replaceFirst(RegExp(r'\n+$'), '') ?? '';
    if (text.trim().isEmpty) {
      OxToast.show(context, '当前画面为空');
      return;
    }
    try {
      await widget.providers.saveTerminalScreen(sessionId: session.id, title: session.name, text: text);
      if (mounted) OxToast.show(context, '画面已保存到终端历史');
    } on Exception {
      if (mounted) OxToast.show(context, '画面保存失败，请重试', tone: OxToastTone.error);
    }
  }

  Future<void> _rememberTerminalHistory(List<OxTerminalHistoryEntry> entries) async {
    try {
      await widget.providers.rememberTerminalSessions(entries);
    } on Exception {
      if (mounted) OxToast.show(context, '终端历史未保存。', tone: OxToastTone.error);
    }
  }

  Future<void> _renameActiveTerminalSession() async {
    final active = _terminalController.activeSession;
    if (active == null) return;
    final next = await OxDialog.prompt(
      context,
      title: '重命名终端',
      label: '输入终端会话名称',
      initialValue: active.name,
      confirmLabel: '保存',
    );
    if (!mounted || next == null) return;
    _terminalController.renameActiveSession(next);
  }

  void _openChatAgentProfile(String agentId) {
    final inThisChat = _chatRuntime.activeSession.agentId == agentId ||
        _chatRuntime.messages.any((message) => message.cardGreeting?.agentId == agentId);
    if (!inThisChat || widget.providers.activeAgentById(agentId) == null) {
      OxToast.show(context, '这段会话的 Agent 资料已不可用。');
      return;
    }
    widget.router.pushSubRoute(OxSubRouteId.agentDetail, targetId: agentId);
  }

  void _openMessageToolLogs(String messageId, String sessionId) {
    final session = _chatRuntime.activeSession;
    if (session.id != sessionId) return;
    widget.router.pushSubRoute(
      OxSubRouteId.chatToolLogs,
      onTab: OxMainTab.chat,
      targetId: messageId,
      params: {'sessionId': sessionId, 'agentId': session.agentId},
    );
  }

  VoidCallback? _followUpDetailsAction(String ruleId, OxChatTaskRef origin) {
    final workflows = _workflows;
    if (workflows == null) return null;

    bool canOpen() {
      if (_chatRuntime.activeSessionId != origin.session) return false;
      final message = _chatRuntime.notificationMessage(origin);
      if (message == null ||
          !message.toolChain.any(
            (trace) =>
                trace.followUpRuleId == ruleId &&
                trace.resolvedOutcome == OxToolCallOutcome.success,
          )) {
        return false;
      }
      final rule = workflows.store.rule(ruleId, includeDeleted: true);
      return rule?.followUp != null &&
          rule!.agent == origin.agent &&
          rule.session == origin.session;
    }

    if (!canOpen()) return null;
    return () {
      if (!mounted) return;
      if (!canOpen()) {
        OxToast.show(context, '跟进计划不可用。');
        return;
      }
      unawaited(
        AutomationRulesPage.showRuleDetails(
          context,
          runtime: workflows,
          agentId: origin.agent,
          originSessionId: origin.session,
          ruleId: ruleId,
          openChat: _openReplyTask,
        ),
      );
    };
  }

  void _openTerminalFromToolCard(String messageId, String sessionId) {
    final sourceSession = _chatRuntime.sessions
        .where((session) => session.id == sessionId)
        .firstOrNull;
    final activeAgentName = widget.providers.resolveAgent(
      sourceSession?.agentId ?? _chatRuntime.activeSession.agentId,
    ).name;
    if (_terminalController.sessions.isEmpty &&
        _terminalController.isPlatformSupported) {
      unawaited(
        _terminalController.openInitialSession().then((entry) {
          if (entry != null) {
            _terminalController.setSessionOccupiedBy(entry.id, activeAgentName);
          }
        }),
      );
    } else {
      _terminalController.setActiveOccupiedBy(activeAgentName);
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
        widget.providers.themeController,
      ]),
      builder: (context, _) {
        return OxMotionScope(
          config: widget.providers.motion,
          child: OxThemeHost(
            controller: widget.providers.themeController,
            fontScale: widget.providers.fontScale,
            bodyLineHeight: widget.providers.bodyLineHeightOverride,
            highContrast: widget.providers.highContrast,
            child: Builder(
              builder: (themedContext) {
                final t = OxThemeScope.of(themedContext);
                final width = MediaQuery.sizeOf(themedContext).width;
                final topPadding = MediaQuery.viewPaddingOf(themedContext).top;
                final isWide =
                    width >= OxV4DrawerPanel.wideBreakpoint;
                final activeSub = widget.router.activeSubEntry;
                final isDarkTerminal =
                    activeSub?.subRoute == OxSubRouteId.terminal;
                final overlaySecondary = _isOverlaySecondaryView;
                final baseSub = switch (activeSub) {
                  final entry? when !overlaySecondary => entry,
                  final entry? when entry.params['view'] == 'remoteChats' =>
                    widget.router.stackFor(entry.tab).reversed
                        .where((route) => route.params['v4'] == 'devices')
                        .firstOrNull,
                  _ => null,
                };
                final rootSubActive = baseSub != null;
                final rootIndex = switch (widget.router.tab) {
                  OxMainTab.life => 1,
                  OxMainTab.settings => 2,
                  _ => 0,
                };
                final chatOwnsTopBar = !rootSubActive && rootIndex == 0;
                final topBarPadding = EdgeInsets.only(
                  top: topPadding + ChatWorkbenchPage.navigationHeight,
                );
                final drawerMaxW = OxV4DrawerPanel.widthFor(width);
                final topAnchoredDrawer = OxV4DrawerPanel.usesTopAnchoredRail(
                  width,
                );
                final screenW = width <= 0 ? 400.0 : width;
                final shellCanPop = widget.router.hasSubRoute ||
                    _isDevicesPairSubView ||
                    overlaySecondary ||
                    widget.router.canPop;

                if (overlaySecondary) {
                  _cachedSearchExpansion =
                      activeSub != null && identical(activeSub, _searchExpansion?.$1);
                  final nextKey =
                      activeSub?.toUri() ?? 'tab://${widget.router.tab.name}';
                  _cachedOverlayWidget = KeyedSubtree(
                    key: ValueKey<String>(nextKey),
                    child: activeSub != null
                        ? _buildSubRoutePage(themedContext, activeSub)
                        : (widget.router.tab == OxMainTab.memory
                            ? _memoryWorkbench()
                            : WorkspacePage(providers: widget.providers)),
                  );
                } else if (widget.router.memoryVisit == null &&
                    _subRouteCtrl.value <= 0.001 &&
                    !_subRouteCtrl.isAnimating &&
                    _cachedOverlayWidget != null) {
                  _cachedOverlayWidget = null;
                }

                return ListenableBuilder(
                  listenable: Listenable.merge([
                    _navOverlayVisible,
                    _chatAttachmentTrayOpen,
                    _runningFromRoot,
                    _chatRuntime.layoutChanges,
                    _imeBackRevision,
                    widget.providers,
                  ]),
                  builder: (context, child) {
                    final overlayVisible = _navOverlayVisible.value;
                    final trayVisible =
                        _isChatRoot && _chatAttachmentTrayOpen.value;
                    final isAndroid = !kIsWeb &&
                        defaultTargetPlatform == TargetPlatform.android;
                    final selectingMessages = isAndroid &&
                        _isChatRoot && _chatRuntime.multiSelect;
                    final backgroundTurn = isAndroid &&
                        _runningFromRoot.value && !shellCanPop;
                    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
                    if (bottomInset > 0) {
                      _imeDismissedForFocus = false;
                    } else if (_lastBottomViewInset > 0 && bottomInset == 0) {
                      _imeDismissedForFocus = true;
                    }
                    _lastBottomViewInset = bottomInset;
                    final editableFocused =
                        _isEditableFocus(FocusManager.instance.primaryFocus);
                    final keyboardActive = isAndroid &&
                        (bottomInset > 0 ||
                            (editableFocused && !_imeDismissedForFocus));
                    final doubleBackGuard = isAndroid &&
                        !shellCanPop &&
                        widget.providers.doubleBackToExit;
                    return PopScope<Object?>(
                      canPop: !overlayVisible &&
                          !trayVisible &&
                          !selectingMessages &&
                          !shellCanPop &&
                          !backgroundTurn &&
                          !keyboardActive &&
                          !doubleBackGuard,
                      onPopInvokedWithResult: (didPop, _) {
                        if (didPop) return;
                        if (_isDrawerVisible) {
                          _closeDrawer();
                          return;
                        }
                        if (_isMoreMenuVisible) {
                          _closeMoreMenu();
                          return;
                        }
                        if (_isChatRoot && _chatAttachmentTrayOpen.value) {
                          if (_chatPageKey.currentState case final page?) {
                            page.dismissAttachmentTray();
                          } else {
                            _chatAttachmentTrayOpen.value = false;
                          }
                          return;
                        }
                        if (isAndroid && _isChatRoot && _chatRuntime.multiSelect) {
                          _chatRuntime.clearMultiSelect();
                          return;
                        }
                        if (keyboardActive) {
                          _imeDismissedForFocus = true;
                          _imeBackRevision.value++;
                          FocusManager.instance.primaryFocus?.unfocus();
                          unawaited(
                            SystemChannels.textInput.invokeMethod<void>(
                              'TextInput.hide',
                            ),
                          );
                          unawaited(OxLifecycleCoordinator.hideAndroidKeyboard());
                          return;
                        }
                        if (!shellCanPop) {
                          if (doubleBackGuard) {
                            final now = DateTime.now();
                            if (_lastRootBackAt != null &&
                                now.difference(_lastRootBackAt!) <=
                                    const Duration(seconds: 2)) {
                              _lastRootBackAt = null;
                              unawaited(
                                OxLifecycleCoordinator.moveAndroidTaskToBack(),
                              );
                            } else {
                              _lastRootBackAt = now;
                              OxToast.show(context, '再按一次返回桌面');
                            }
                            return;
                          }
                          if (backgroundTurn) {
                            unawaited(
                              OxLifecycleCoordinator.moveAndroidTaskToBack(),
                            );
                            return;
                          }
                        }
                        unawaited(_popFromShellGuarded());
                      },
                      child: child!,
                    );
                  },
                  child: OxPopGuardScope(
                    controller: _popGuardCtrl,
                    child: OxShellPopScope(
                      canPop: widget.router.hasSubRoute ||
                          _isDevicesPairSubView ||
                          overlaySecondary,
                      onPop: _popFromShell,
                    child: AnnotatedRegion<SystemUiOverlayStyle>(
                      value: SystemUiOverlayStyle(
                        statusBarColor: const Color(0x00000000),
                        statusBarIconBrightness:
                            (!overlaySecondary && isDarkTerminal) ||
                                    t.brightness == Brightness.dark
                                ? Brightness.light
                                : Brightness.dark,
                        statusBarBrightness:
                            (!overlaySecondary && isDarkTerminal) ||
                                    t.brightness == Brightness.dark
                                ? Brightness.dark
                                : Brightness.light,
                        systemNavigationBarColor: const Color(0x00000000),
                        systemNavigationBarDividerColor:
                            const Color(0x00000000),
                        systemNavigationBarContrastEnforced: false,
                        systemNavigationBarIconBrightness:
                            (!overlaySecondary && isDarkTerminal) ||
                                    t.brightness == Brightness.dark
                                ? Brightness.light
                                : Brightness.dark,
                      ),
                      child: Builder(
                        builder: (_) {
                          final committedCfg =
                              widget.providers.themeController.committedConfig;
                          final prefs = widget.providers;
                          final wpAllowed = prefs.wallpaperScope != 'chat' ||
                              (_activeDestination == OxV4NavDestination.chat &&
                                  !overlaySecondary);
                          final wpPath = wpAllowed ? prefs.customWallpaperPath : '';
                          final wpPreset = wpAllowed ? prefs.wallpaperPreset : '纯色无图';
                          final wpIntensity = wpAllowed
                              ? prefs.effectiveBackgroundIntensity(_currentPageWallpaperKey)
                              : 0.0;
                          final wpBlur = wpAllowed ? prefs.wallpaperBlurRadius : 0.0;
                          final wpDim = wpAllowed
                              ? (committedCfg?.wallpaperDim ?? 0.0)
                              : 0.0;
                          return OxPaperBackdrop(
                            intensity: wpIntensity,
                            preset: wpPreset,
                            customImagePath: wpPath,
                            blurRadius: wpBlur,
                            dimOpacity: wpDim,
                            showBotanical: !isDarkTerminal,
                            baseColor: isDarkTerminal ? OxPalette.ptyCanvas : null,
                            child: _placeDesktopToast(
                              themedContext,
                              t,
                              drawerMaxW,
                              Scaffold(
                          backgroundColor: const Color(0x00000000),
                          resizeToAvoidBottomInset: false,
                          extendBodyBehindAppBar: true,
                          body: Stack(
                            children: [
                              AnimatedBuilder(
                                animation: Listenable.merge(<Listenable>[
                                  _navOverlayVisible,
                                  _drawerCtrl,
                                  _moreMenuCtrl,
                                  _subRouteCtrl,
                                ]),
                                builder: (context, rootChild) {
                                  final modalOpen = _navOverlayVisible.value;
                                  final tooltipsVisible =
                                      TooltipVisibility.of(context);
                                  final motion = OxMotionScope.of(context);
                                  final p = _subRouteCtrl.value.clamp(0.0, 1.0);
                                  // _subRouteCtrl 已由物理弹簧或 1:1 跟手拖动直接驱动，禁止再叠加二次缓动。
                                  final double visualP = p;
                                  final drawerP = _drawerCtrl.value;
                                  final searchExpansion = motion.physicsEnabled &&
                                      _cachedOverlayWidget != null &&
                                      _cachedSearchExpansion;
                                  final morphingSearch = searchExpansion &&
                                      _searchExpansion?.$2.keepsToolbarPosition != true;
                                  final fadeOnly =
                                      !motion.physicsEnabled || morphingSearch;
                                  const handoff = OxPageScaffold.contentFadeHandoff;
                                  final sourceOpacity = fadeOnly
                                      ? 1.0 - (p / handoff).clamp(0.0, 1.0)
                                      : 1.0;
                                  final overlayOpacity = morphingSearch
                                      ? 1.0
                                      : ((p - handoff) / (1.0 - handoff)).clamp(0.0, 1.0);
                                  final clipsSource = !fadeOnly && p > 0.001;
                                  final overlaySettled =
                                      overlaySecondary && p >= 0.999;
                                  final showOverlay =
                                      overlaySecondary || p > 0.001;
                                  final double drawerShiftX =
                                      (motion.physicsEnabled && !topAnchoredDrawer)
                                          ? drawerMaxW * 0.055 * drawerP
                                          : 0.0;
                                  final sourcePage = ClipRect(
                                    clipBehavior: clipsSource
                                        ? Clip.hardEdge
                                        : Clip.none,
                                    clipper: clipsSource
                                        ? _SourcePageClip(1.0 - visualP)
                                        : null,
                                    child: Opacity(
                                      opacity: sourceOpacity,
                                      child: Transform.translate(
                                        offset: fadeOnly
                                            ? Offset.zero
                                            : Offset(-screenW * 0.20 * visualP, 0),
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            rootChild!,
                                            if (visualP > 0.001)
                                              IgnorePointer(
                                                child: ColoredBox(
                                                  color: t.colors.surfaceOverlay.withValues(
                                                    alpha: 0.24 * visualP,
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                  return ExcludeFocus(
                                    excluding: modalOpen,
                                    child: ExcludeSemantics(
                                      excluding: modalOpen,
                                      child: Transform.translate(
                                        offset: Offset(drawerShiftX, 0),
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            Offstage(
                                              offstage: overlaySettled,
                                              child: ExcludeSemantics(
                                                excluding: overlaySecondary,
                                                child: IgnorePointer(
                                                  ignoring: overlaySecondary,
                                                  child: ExcludeFocus(
                                                    excluding:
                                                        overlaySecondary,
                                                    child: TickerMode(
                                                      enabled:
                                                          !overlaySecondary,
                                                      child: TooltipVisibility(
                                                        visible:
                                                            !overlaySecondary &&
                                                            tooltipsVisible,
                                                        child: OxMotionScope(
                                                          config: overlaySecondary
                                                              ? motion.copyWith(
                                                                  reduceMotion:
                                                                      true,
                                                                )
                                                              : motion,
                                                          child: sourcePage,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                            if ((showOverlay || widget.router.memoryVisit != null) &&
                                                _cachedOverlayWidget != null)
                                              Positioned.fill(
                                                child: _keepMemoryOrigin(
                                                  visible: showOverlay,
                                                  active: overlaySecondary,
                                                  modalOpen: modalOpen,
                                                  tooltipsVisible: tooltipsVisible,
                                                  child: fadeOnly || searchExpansion
                                                      ? Transform.translate(
                                                          offset: fadeOnly
                                                              ? Offset.zero
                                                              : Offset(screenW * (1.0 - visualP), 0),
                                                          child: Opacity(
                                                            opacity: fadeOnly ? overlayOpacity : 1.0,
                                                            child: _cachedOverlayWidget!,
                                                          ),
                                                        )
                                                      : Transform.translate(
                                                          offset: Offset(
                                                            screenW *
                                                                (1.0 -
                                                                    visualP),
                                                            0,
                                                          ),
                                                          child:
                                                              RepaintBoundary(
                                                            child:
                                                                DecoratedBox(
                                                              decoration: (visualP >
                                                                          0.001 &&
                                                                      visualP <
                                                                          0.999)
                                                                  ? BoxDecoration(
                                                                      boxShadow: [
                                                                        BoxShadow(
                                                                          color:
                                                                              t.colors.shadowColor,
                                                                          blurRadius:
                                                                              28,
                                                                          offset:
                                                                              const Offset(-8, 0),
                                                                        ),
                                                                      ],
                                                                    )
                                                                  : const BoxDecoration(),
                                                              child: _switchOverlayPage(
                                                                context,
                                                                motion,
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    Positioned.fill(
                                      child: AnimatedBuilder(
                                        animation: _destFadeCtrl,
                                        builder: (context, bodyChild) {
                                          final rawV =
                                              _destFadeCtrl.value.clamp(
                                            0.0,
                                            1.0,
                                          );
                                          final v = const Cubic(
                                            0.22,
                                            1.0,
                                            0.36,
                                            1.0,
                                          ).transform(rawV);
                                          final isToolPortal =
                                              _lastToolTerminal ||
                                                  _activeDestination ==
                                                      OxV4NavDestination
                                                          .terminal;
                                          final scale = isToolPortal
                                              ? (0.952 + 0.048 * v)
                                              : 1.0;
                                          return Transform.translate(
                                            offset: Offset(
                                              0,
                                              (isToolPortal ? 11.0 : 5.0) *
                                                  (1.0 - v),
                                            ),
                                            child: Transform.scale(
                                              scale: scale,
                                              child: bodyChild,
                                            ),
                                          );
                                        },
                                        child: RepaintBoundary(
                                          child: Stack(
                                            fit: StackFit.expand,
                                            children: [
                                              Offstage(
                                                offstage: rootSubActive,
                                                child: TickerMode(
                                                  enabled: !rootSubActive,
                                                  child: ExcludeFocus(
                                                    excluding: rootSubActive,
                                                    child: IndexedStack(
                                                      index: rootIndex,
                                                      children: [
                                                        OxMotionScope(
                                                          config: (rootIndex != 0 ||
                                                                  rootSubActive ||
                                                                  overlaySecondary)
                                                              ? widget.providers
                                                                    .motion
                                                                    .copyWith(
                                                                      reduceMotion:
                                                                          true,
                                                                    )
                                                              : widget.providers
                                                                    .motion,
                                                          child: _withDesktopBrowser(
                                                            canShow: activeSub == null &&
                                                                _activeDestination == OxV4NavDestination.chat,
                                                            ChatWorkbenchPage(
                                                          key: _chatPageKey,
                                                          openWebLink: _openChatWebLink,
                                                          chatVisible: activeSub == null && !_desktopSheetOpen &&
                                                              !_drawerRequestedOpen && !_moreMenuOpen &&
                                                              _activeDestination == OxV4NavDestination.chat,
                                                          providers:
                                                              widget.providers,
                                                          runtime: _chatRuntime,
                                                          desktopContinuation: !_desktopSheetOpen && !rootSubActive &&
                                                                  _activeDestination == OxV4NavDestination.chat
                                                              ? OxDesktopContinuationReceiver(
                                                                  chat: _chatRuntime,
                                                                  providers: widget.providers,
                                                                  review: _reviewDesktopContinuation,
                                                                  desktopFocus: _replyNotifications.desktopFocus,
                                                                  reading: _desktopReplyReading,
                                                                )
                                                              : null,
                                                          attachmentTrayOpen:
                                                              _chatAttachmentTrayOpen,
                                                          showTopBar: false,
                                                          navigationLeadingWidth:
                                                              widget.router.memoryVisit == null
                                                                  ? 104
                                                                  : 148,
                                                          navigationMinLeadingWidth:
                                                              widget.router.memoryVisit == null
                                                                  ? 44
                                                                  : 88,
                                                          navigationActivityChanges:
                                                              _agentActivityChanges,
                                                          buildNavigation: (
                                                            context, {
                                                            required width,
                                                          }) {
                                                            final activity = _agentActivityBuilder(context);
                                                            return (
                                                              hasActivity: activity != null,
                                                              build: ({required double leadingWidth,
                                                                required double titleWidth}) => _buildV4TopBar(
                                                                context,
                                                                t,
                                                                isWide: isWide,
                                                                isDarkTerminal: false,
                                                                chatLayout: (
                                                                  width: width,
                                                                  leadingWidth: leadingWidth,
                                                                  titleWidth: titleWidth,
                                                                ),
                                                                chatActivity: activity,
                                                              ),
                                                            );
                                                          },
                                                          focusInputEpoch:
                                                              _focusChatEpoch,
                                                          onOpenProviders: () =>
                                                              widget.router
                                                                  .pushSubRoute(
                                                            OxSubRouteId
                                                                .providers,
                                                          ),
                                                          onOpenAgentProfile: _openChatAgentProfile,
                                                          onOpenConversationSearch: (origin) => _openSearch(
                                                            origin,
                                                            session: _chatRuntime.activeSessionId,
                                                          ),
                                                          onOpenQuotedMessage: _openQuotedMessage,
                                                          onOpenTerminalFromToolCard:
                                                              _openTerminalFromToolCard,
                                                          followUpDetailsAction:
                                                              _followUpDetailsAction,
                                                          toolCardOriginMessageId: _isTerminalFromToolCard
                                                              ? activeSub?.params['messageId']
                                                              : activeSub?.subRoute == OxSubRouteId.chatToolLogs &&
                                                                  activeSub?.params['origin'] != 'toolHistory'
                                                              ? activeSub?.targetId
                                                              : null,
                                                          onPairDevice: _openToolPairing,
                                                          onOpenDevices: () =>
                                                              widget.router
                                                                  .pushSubRoute(
                                                            OxSubRouteId
                                                                .crossPlatform,
                                                            onTab:
                                                                OxMainTab.chat,
                                                            params: const <
                                                                String, String>{
                                                              'v4': 'devices',
                                                              'origin': 'chat',
                                                            },
                                                          ),
                                                          onOpenContextGov: () =>
                                                              widget.router
                                                                  .pushSubRoute(
                                                            OxSubRouteId
                                                                .contextGovernance,
                                                          ),
                                                          onOpenToolChain: _openMessageToolLogs,
                                                          onOpenSessionSettings:
                                                              () =>
                                                                  widget.router
                                                                      .pushSubRoute(
                                                            OxSubRouteId
                                                                .chatSessionSettings,
                                                          ),
                                                          ),
                                                        ),
                                                        ),
                                                        Padding(
                                                          padding: topBarPadding,
                                                          child: OxV4AppsDeskPage(
                                                            chat: _chatRuntime,
                                                            providers: widget.providers,
                                                            onOpenTerminal: () =>
                                                                _selectDestination(
                                                              OxV4NavDestination.terminal,
                                                            ),
                                                            onOpenChat: () =>
                                                                _selectDestination(
                                                              OxV4NavDestination.chat,
                                                            ),
                                                            onOpenMemory: () =>
                                                                widget.router.pushSubRoute(
                                                              OxSubRouteId.memoryWorkbench,
                                                            ),
                                                          ),
                                                        ),
                                                        Padding(
                                                          padding: topBarPadding,
                                                          child: _buildSettingsHub(
                                                            themedContext,
                                                            t,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                ),
                                              ),
                                              if (baseSub != null)
                                                KeyedSubtree(
                                                  key: ValueKey<String>(
                                                    baseSub.toUri(),
                                                  ),
                                                  child: Padding(
                                                    padding: topBarPadding,
                                                    child: _buildSubRoutePage(
                                                      themedContext,
                                                      baseSub,
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    if (!chatOwnsTopBar)
                                      Positioned(
                                        left: 0,
                                        right: 0,
                                        top: 0,
                                        child: Builder(
                                          builder: (context) => _buildV4TopBar(
                                            context,
                                            t,
                                            isWide: isWide,
                                            isDarkTerminal: isDarkTerminal,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              AnimatedBuilder(
                                animation: _moreMenuCtrl,
                                builder: (context, child) {
                                  if (!_isMoreMenuVisible) {
                                    return const SizedBox.shrink();
                                  }
                                  return _buildMoreMenuOverlay(context, t, child!);
                                },
                                child: Builder(
                                  builder: (context) => _buildMoreMenuCard(
                                    context,
                                    t,
                                    isDarkTerminal: isDarkTerminal,
                                  ),
                                ),
                              ),
                              if (!isWide)
                                Positioned(
                                  left: 0,
                                  top: topPadding + 54,
                                  bottom: 0,
                                  width: overlaySecondary ? 44 : 68,
                                  child: GestureDetector(
                                    behavior: HitTestBehavior.translucent,
                                    excludeFromSemantics: true,
                                    onHorizontalDragStart: _beginEdgeDrag,
                                    onHorizontalDragUpdate: (details) =>
                                        _updateEdgeDrag(
                                          details,
                                          screenW,
                                          drawerMaxW,
                                        ),
                                    onHorizontalDragEnd: (details) =>
                                        _endEdgeDrag(
                                          details,
                                          screenW,
                                          drawerMaxW,
                                        ),
                                    onHorizontalDragCancel: _cancelEdgeDrag,
                                  ),
                                ),
                              _buildDrawerOverlay(t, drawerMaxW),
                            ],
                          ),
                        ),
                            ),
                      );
                        },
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

  Widget _placeDesktopToast(
    BuildContext context,
    OxThemeTokens t,
    double drawerWidth,
    Widget child,
  ) {
    if (!OxToast.usesDesktopPlacement) return child;
    final media = MediaQuery.of(context);
    final theme = SnackBarTheme.of(context);
    final width = math.max(0.0, media.size.width - media.padding.horizontal);
    final gap = math.min(t.spacing.pageHorizontal, width / 8);
    final drawerEdge = math.max(0.0, drawerWidth - media.padding.left);
    final besideDrawer = width - drawerEdge - 2.0 * gap >= 280;
    final left = math.max(
      besideDrawer ? drawerEdge + gap : gap,
      width - gap - 440,
    );
    final safeBottom = media.viewPadding.bottom;
    final keyboard = math.max(0.0, media.viewInsets.bottom - safeBottom);
    final bottom =
        (theme.insetPadding?.bottom ?? 14.0) + (safeBottom > 0 ? 4.0 : 0.0);
    // 窄窗口为抽屉底部两行留出空间，开合时提示保持在同一位置。
    final labelSize = (t.typography.body.fontSize ?? 15) * 0.93;
    final rowHeight = math.max(
      t.components.buttonMinHeight,
      media.textScaler.scale(labelSize.clamp(11.5, 22.0)) * 1.25 + 24,
    );
    final availableHeight = media.size.height - safeBottom - keyboard;
    final reserved = besideDrawer
        ? 0.0
        : math.min(2.0 * rowHeight + 24.0, math.max(0.0, availableHeight - 112));
    return SnackBarTheme(
      data: theme.copyWith(
        insetPadding: EdgeInsets.fromLTRB(
          left,
          0,
          gap,
          bottom + keyboard + reserved,
        ),
      ),
      child: child,
    );
  }

  Widget _buildDrawerOverlay(OxThemeTokens t, double width) {
    return AnimatedBuilder(
      animation: Listenable.merge([_drawerCtrl, _navOverlayVisible]),
      builder: (context, panel) {
        if (!_isDrawerVisible) return const SizedBox.shrink();
        final progress = _drawerCtrl.value;
        return Positioned.fill(
          child: IgnorePointer(
            ignoring: !_drawerRequestedOpen && !_draggingDrawer,
            child: GestureDetector(
              excludeFromSemantics: true,
              onHorizontalDragStart: _beginDrawerDrag,
              onHorizontalDragUpdate: (details) =>
                  _updateDrawerDrag(details, width),
              onHorizontalDragEnd: (details) => _endDrawerDrag(details, width),
              onHorizontalDragCancel: _cancelDrawerDrag,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ModalBarrier(
                    color: t.colors.surfaceOverlay.withValues(
                      alpha: progress *
                          (t.brightness == Brightness.dark ? 0.57 : 0.38),
                    ),
                    barrierSemanticsDismissible: false,
                    onDismiss: _closeDrawer,
                  ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Transform.translate(
                      offset: Offset(-width * (1 - progress), 0),
                      child: IgnorePointer(
                        ignoring: !_drawerRequestedOpen,
                        child: ExcludeSemantics(
                          excluding: !_drawerRequestedOpen,
                          child: FocusScope(
                            node: _drawerFocus,
                            canRequestFocus: _drawerRequestedOpen,
                            descendantsAreFocusable: _drawerRequestedOpen,
                            includeSemantics: false,
                            onKeyEvent: (_, event) {
                              if (event is KeyDownEvent &&
                                  event.logicalKey == LogicalKeyboardKey.escape) {
                                _closeDrawer();
                                return KeyEventResult.handled;
                              }
                              return KeyEventResult.ignored;
                            },
                            child: panel!,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
      child: Semantics(
        scopesRoute: true,
        namesRoute: true,
        explicitChildNodes: true,
        label: '主导航',
        onDismiss: _closeDrawer,
        child: OxV4DrawerPanel(
          activeDestination: _activeDestination,
          chatRuntime: _chatRuntime,
          terminalController: _terminalController,
          providers: widget.providers,
          onSelectAgent: _selectAgent,
          onManageAgents: () {
            _closeDrawer(restoreFocus: false);
            widget.router.pushSubRoute(OxSubRouteId.agentWorkspace);
          },
          onOpenGroups: () {
            _groupChats.refresh();
            _closeDrawer(restoreFocus: false);
            widget.router.pushSubRoute(OxSubRouteId.groupChat, onTab: OxMainTab.chat);
          },
          onOpenLegacyGroups: (query) {
            _closeDrawer(restoreFocus: false);
            widget.router.pushSubRoute(
              OxSubRouteId.legacyGroupHistory,
              onTab: OxMainTab.chat,
              params: {if (query.isNotEmpty) 'query': query},
            );
          },
          onSelectDestination: _selectDestination,
          onSelectChatSession: _selectChatSession,
          onCreateNewChat: _createNewChat,
          onSelectTerminalSession: _selectTerminalSession,
          onCreateNewTerminal: _createNewTerminal,
          onClose: _closeDrawer,
        ),
      ),
    );
  }

  String _agentScheduleLabel(
    BuildContext context,
    OxWorkflowTodaySchedule schedule,
    DateTime now,
  ) {
    final at = schedule.scheduledAt.toLocal();
    final labels = MaterialLocalizations.of(context);
    final time = labels.formatTimeOfDay(
      TimeOfDay.fromDateTime(at),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    if (schedule.isFollowUp) {
      final date = DateUtils.isSameDay(at, now)
          ? ''
          : '${labels.formatShortMonthDay(at)} ';
      return '下次检查 $date$time · ${schedule.name}';
    }
    final when = DateUtils.isSameDay(at, now)
        ? time
        : labels.formatShortMonthDay(at);
    return '$when ${schedule.name}';
  }

  Listenable get _agentActivityChanges => Listenable.merge([
    widget.providers.agentPresence,
    widget.providers.guiActivity,
    _workflows,
  ]);

  Widget Function(double)? _agentActivityBuilder(BuildContext context) {
    final agentId = _chatRuntime.activeSession.agentId;
    if (widget.providers.activeAgentById(agentId) == null) {
      return null;
    }

    Widget Function(double) status(
      String title,
      IconData icon, {
      String? semanticLabel,
      bool fitTitle = true,
      bool running = false,
    }) => (maxWidth) => ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: OxFadeSlideIn(
        key: ValueKey((agentId, title, icon)),
        child: AgentActivityStatus(
          title: title,
          icon: icon,
          fitTitle: fitTitle,
          semanticLabel: semanticLabel,
          running: running,
          compact: maxWidth < 76,
          foregroundColor: OxThemeScope.of(context).colors.canvasInk,
          onTap: () => widget.router.pushSubRoute(
            OxSubRouteId.agentToday,
            targetId: agentId,
            onTab: OxMainTab.chat,
          ),
        ),
      ),
    );

    Widget Function(double) taskStatus(
      String title,
      String phase,
      IconData icon, {
      required bool running,
    }) {
      final subject = title.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (subject.isEmpty ||
          OxChatRuntimeController.isUntitledSession(subject)) {
        return status(phase, icon, running: running);
      }
      return status(
        subject,
        icon,
        semanticLabel: '$subject · $phase',
        fitTitle: false,
        running: running,
      );
    }

    final presence = widget.providers.agentPresence;
    final remotes = presence.remoteTasksFor(agentId);
    final remoteApprovals = remotes.where(
      (task) => task.phase == OxAgentRemotePhase.awaitingApproval,
    );
    Widget Function(double) remoteStatus(OxAgentRemoteTask task) {
      final phase = oxAgentRemoteTaskLabel(task);
      final icon = oxAgentRemotePhaseIcon(task.phase, stage: task.stage);
      return task.phase == OxAgentRemotePhase.running
          ? taskStatus(task.sessionTitle, phase, icon, running: true)
          : status(phase, icon);
    }

    final request = presence.requestsFor(agentId).firstOrNull;
    if (request != null) {
      final remote = request.kind == OxAgentRequestKind.approval
          ? remoteApprovals
                .where((task) => task.task == request.task)
                .firstOrNull
          : null;
      return remote == null
          ? status(
              oxAgentRequestLabel(request),
              oxAgentRequestIcon(request.kind),
              fitTitle: request.subject == null,
            )
          : remoteStatus(remote);
    }
    if (remoteApprovals.firstOrNull case final remote?) {
      return remoteStatus(remote);
    }

    final sharedSources = widget.providers.guiActivity.sourcesFor(agentId);
    final shared = [
      for (final source in sharedSources)
        if (source.state == OxGuiActivitySourceState.live)
          for (final turn in source.turns) (source: source, turn: turn),
    ];
    final sharedApprovals = shared.where(
      (row) => row.turn.status == OxGuiActivityStatus.waitingForApproval,
    );
    if (sharedApprovals.where((row) => row.turn.canApprove).firstOrNull
        case final approval?) {
      final (label, icon) = oxAgentSharedTaskStatus(
        OxGuiActivitySourceState.live,
        approval.turn,
      );
      return status(label, icon);
    }

    if (presence.activitiesFor(agentId).firstOrNull case final activity?) {
      return status(
        activity.label,
        oxAgentActivityIcon(activity.kind),
        fitTitle: activity.reading == null,
        running: true,
      );
    }

    final now = DateTime.now();
    final workflows = _workflows?.todayOverview(agentId, now: now);
    Widget Function(double) workflowStatus(OxWorkflowTodayRun run) => taskStatus(
      run.name,
      run.isFollowUp
          ? oxFollowUpCheckStatusLabel(run.status)
          : run.status.label,
      run.isFollowUp ? Icons.update_rounded : Icons.play_circle_outline,
      running: run.status == OxWorkflowStatus.running,
    );

    if (workflows?.active
            .where((run) => run.status == OxWorkflowStatus.running)
            .firstOrNull
        case final run?) {
      return workflowStatus(run);
    }
    if (presence.conversationTasksFor(agentId).firstOrNull
        case final task?) {
      return taskStatus(
        task.sessionTitle,
        oxAgentConversationTaskLabel(task),
        oxAgentConversationSourceIcon(task.source, stage: task.stage),
        running:
            task.stage != null ||
            task.source == OxAgentConversationSource.ubuntu,
      );
    }
    final currentRemote = remotes
        .where((task) => task.phase == OxAgentRemotePhase.running)
        .firstOrNull;
    if (currentRemote != null) return remoteStatus(currentRemote);

    final sharedTask = shared
        .where(
          (row) =>
              row.turn.status == OxGuiActivityStatus.running ||
              row.turn.status == OxGuiActivityStatus.stopping,
        )
        .firstOrNull;
    if (sharedTask != null) {
      final (label, icon) = oxAgentSharedTaskStatus(
        OxGuiActivitySourceState.live,
        sharedTask.turn,
      );
      return taskStatus(
        sharedTask.source.title,
        label,
        icon,
        running: sharedTask.turn.status == OxGuiActivityStatus.running,
      );
    }
    if (workflows?.current case final run?) {
      return workflowStatus(run);
    }
    if (workflows?.next case final next?) {
      return status(
        _agentScheduleLabel(context, next, now),
        Icons.schedule_rounded,
        fitTitle: false,
      );
    }
    if (remotes.firstOrNull case final remote?) return remoteStatus(remote);
    if (sharedApprovals.firstOrNull case final approval?) {
      final (label, icon) = oxAgentSharedTaskStatus(
        OxGuiActivitySourceState.live,
        approval.turn,
      );
      return status(label, icon);
    }
    if (sharedSources.any(
      (source) =>
          source.state == OxGuiActivitySourceState.offline &&
          source.lastSyncedAt != null,
    )) {
      final (label, icon) = oxAgentSharedTaskStatus(
        OxGuiActivitySourceState.offline,
        null,
      );
      return status(label, icon);
    }
    return null;
  }

  Widget _buildV4TopBar(
    BuildContext context,
    OxThemeTokens t, {
    required bool isWide,
    required bool isDarkTerminal,
    ({double width, double leadingWidth, double titleWidth})? chatLayout,
    Widget Function(double)? chatActivity,
  }) {
    final c = t.colors;
    final topInset = MediaQuery.paddingOf(context).top;
    final isLight = t.brightness == Brightness.light;

    final sp = t.spacing;
    final terminalWallpaper = isDarkTerminal &&
        OxGlobalWallpaperScope.isActive(context) &&
        !widget.providers.highContrast && !MediaQuery.highContrastOf(context);
    final borderColor = isDarkTerminal
        ? OxPalette.ptyBorderSubtle
        : c.borderDefault.withValues(alpha: 0.72);
    final fgColor = isDarkTerminal ? OxPalette.ptyInkPrimary : c.contentOnCanvas;
    final mutedFg =
        isDarkTerminal ? OxPalette.ptyInkMuted : c.contentSecondary;

    Widget leftControl;
    if (_isDevicesPairSubView) {
      leftControl = Semantics(
        button: true,
        label: _isPairingFromChat ? '返回对话' : '返回设备页',
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: _popFromShell,
          child: Container(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 64),
            alignment: Alignment.centerLeft,
            child: Text(
              _isPairingFromChat ? '‹ 对话' : '‹ 设备',
              style: t.typography.body.copyWith(
                fontSize: t.typography.sp(15.5, max: 19.0),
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
            alignment: Alignment.centerLeft,
            child: Text(
              '‹ 对话',
              style: t.typography.body.copyWith(
                fontSize: t.typography.sp(15.5, max: 19.0),
                fontWeight: FontWeight.w500,
                color: fgColor,
              ),
            ),
          ),
        ),
      );
    } else {
      final desktopNavigation = _desktopSearchShortcut != null;
      leftControl = Semantics(
        container: true,
        button: true,
        label: '打开 OrionekoX 导航面板',
        child: Tooltip(
          message: '打开导航',
          excludeFromSemantics: true,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              focusNode: _drawerTitleFocus,
              borderRadius: t.radius.controlBorderRadius,
              focusColor: fgColor.withValues(alpha: 0.15),
              onTap: _openDrawer,
              child: ExcludeSemantics(
                child: Container(
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                  padding: const EdgeInsets.only(right: 12),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'OrionekoX',
                      maxLines: 1,
                      style: t.typography.topBarTitle.copyWith(
                        fontSize: t.typography.sp(18.0, max: 21.5),
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.35,
                        color: fgColor,
                        decoration: desktopNavigation
                            ? TextDecoration.underline
                            : null,
                        decorationColor: desktopNavigation
                            ? fgColor.withValues(alpha: 0.68)
                            : null,
                        decorationThickness: desktopNavigation ? 0.8 : null,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final visit = widget.router.memoryVisit;
    if (visit != null) {
      final backToMemory = Semantics(
        container: true,
        excludeSemantics: true,
        button: true,
        label: '返回${visit.returnLabel}',
        onTap: _popFromShell,
        child: Tooltip(
          message: '返回${visit.returnLabel}',
          excludeFromSemantics: true,
          child: InkWell(
            onTap: _popFromShell,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.arrow_back_rounded, size: 21, color: fgColor),
                  if (isWide) ...[
                    SizedBox(width: sp.xs),
                    Flexible(child: Text(visit.returnLabel, style: t.typography.label)),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
      leftControl = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          backToMemory,
          if (isWide) SizedBox(width: sp.lg),
          Flexible(child: leftControl),
        ],
      );
    }

    final double rightPad = math.max(4.0, sp.pageHorizontal - 13.0);
    final navigationWidth = chatLayout?.leadingWidth ??
        (visit == null ? 104.0 : 148.0);
    final activityWidth = math.min(
      210.0,
      math.max(
        0.0,
        (chatLayout?.width ?? MediaQuery.sizeOf(context).width) -
            sp.pageHorizontal -
            rightPad -
            2 * 44.0 -
            navigationWidth -
            (chatLayout?.titleWidth ?? 0),
      ),
    );
    final bool seamlessCanvasBar = !isDarkTerminal;
    final canvas = OxImageTint.surface(
      context,
      c.canvas,
      ink: fgColor,
      opacity: isLight ? 0.86 : 0.66,
    );
    final bar = Container(
      height: ChatWorkbenchPage.navigationHeight + topInset,
      padding: EdgeInsets.fromLTRB(sp.pageHorizontal, topInset, rightPad, 0),
      decoration: chatLayout != null
          ? null
          : seamlessCanvasBar
          ? BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  canvas.withValues(alpha: isLight ? 0.96 : 0.88),
                  canvas.withValues(alpha: isLight ? 0.86 : 0.66),
                  canvas.withValues(alpha: 0.0),
                ],
                stops: const <double>[0.0, 0.74, 1.0],
              ),
            )
          : BoxDecoration(
              color: terminalWallpaper
                  ? OxPalette.ptyBarSurface.withValues(alpha: 0.78)
                  : OxPalette.ptyBarSurface,
              border: Border(
                bottom: BorderSide(color: borderColor, width: 0.8),
              ),
            ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Row(
            children: [
              if (isDarkTerminal)
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) => Row(
                      children: [
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: math.min(
                              constraints.maxWidth,
                              math.max(44.0, constraints.maxWidth * 0.51),
                            ),
                          ),
                          child: leftControl,
                        ),
                        Expanded(
                          child: _buildTerminalTitle(t, fgColor, mutedFg),
                        ),
                      ],
                    ),
                  ),
                )
              else if (chatLayout != null) ...[
                SizedBox(
                  width: chatLayout.leadingWidth,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: leftControl,
                  ),
                ),
                SizedBox(width: chatLayout.titleWidth),
                const Spacer(),
              ] else
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: leftControl,
                  ),
                ),
              if (_activeDestination == OxV4NavDestination.chat &&
                  activityWidth >= 44)
                if (chatLayout != null)
                  ?chatActivity?.call(activityWidth)
                else
                  ListenableBuilder(
                    listenable: _agentActivityChanges,
                    builder: (context, _) => _agentActivityBuilder(context)
                            ?.call(activityWidth) ??
                        const SizedBox.shrink(),
                  ),
              if (_activeDestination == OxV4NavDestination.settings ||
                  _activeDestination == OxV4NavDestination.chat)
                Semantics(
                  button: true,
                  label: '全局搜索',
                  child: Tooltip(
                    message: switch (_desktopSearchShortcut) {
                      final shortcut? => '全局搜索 ($shortcut)',
                      null => '全局搜索',
                    },
                    excludeFromSemantics: true,
                    child: Builder(
                      builder: (anchor) => InkWell(
                        borderRadius: BorderRadius.circular(22),
                        onTap: () => _openGlobalSearch(anchor),
                        child: SizedBox(
                          width: 44,
                          height: 44,
                          child: Center(
                            child: AnimatedBuilder(
                              animation: _subRouteCtrl,
                              child: Icon(
                                Icons.search_rounded,
                                size: 21,
                                color: fgColor.withValues(alpha: 0.78),
                              ),
                              builder: (context, icon) => Opacity(
                                opacity: _cachedSearchExpansion &&
                                        _cachedOverlayWidget != null &&
                                        _subRouteCtrl.value > 0.04
                                    ? 0
                                    : 1,
                                child: icon,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              if (_activeDestination != OxV4NavDestination.settings &&
                  _activeDestination != OxV4NavDestination.apps)
                Semantics(
                  button: true,
                  label: '更多操作',
                  child: TextFieldTapRegion(
                    enabled: _isChatRoot && widget.providers.desktopBrowser != null,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(22),
                      onTap: _moreMenuOpen ? _closeMoreMenu : _openMoreMenu,
                      child: SizedBox(
                        width: 44,
                        height: 44,
                        child: Center(
                          child: Transform.translate(
                            offset: const Offset(0, 1),
                            child: Icon(
                              Icons.more_horiz_rounded,
                              size: 22,
                              color: isDarkTerminal
                                  ? fgColor
                                  : fgColor.withValues(alpha: 0.78),
                            ),
                          ),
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

    return RepaintBoundary(child: bar);
  }

  Widget _buildTerminalTitle(OxThemeTokens t, Color fgColor, Color mutedFg) {
    final fontSize = t.typography.sp(13.0, max: 16.0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final scaler = MediaQuery.textScalerOf(context);
        final width = constraints.maxWidth;
        final compact = width < math.max(132.0, scaler.scale(fontSize) * 5.5);
        final badgeWidth = width * 0.36;
        return Center(
          child: ListenableBuilder(
            listenable: _terminalController,
            builder: (context, _) {
              final active = _terminalController.activeSession;
              final title = active?.name ?? '终端';
              final occupied = active?.occupiedByAgentName;
              final occupancy = occupied == null || occupied.isEmpty
                  ? null
                  : '$occupied 占用';
              final description = occupancy == null
                  ? title
                  : '$title，$occupancy';
              final onRename = active == null
                  ? null
                  : _renameActiveTerminalSession;
              return Semantics(
                container: true,
                excludeSemantics: true,
                button: onRename != null,
                label: onRename == null
                    ? description
                    : '终端会话 $description，重命名',
                onTap: onRename,
                child: Tooltip(
                  message: onRename == null ? '' : description,
                  excludeFromSemantics: true,
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkWell(
                      borderRadius: t.radius.controlBorderRadius,
                      focusColor: fgColor.withValues(alpha: 0.15),
                      onTap: onRename,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: 44,
                          minHeight: 44,
                        ),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: compact ? 4 : 8,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: t.typography.topBarSubtitle.copyWith(
                                    fontSize: fontSize,
                                    color: fgColor.withValues(alpha: 0.90),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (onRename != null && !compact) ...[
                                const SizedBox(width: 4),
                                Icon(
                                  Icons.edit_outlined,
                                  size: 13,
                                  color: mutedFg.withValues(alpha: 0.8),
                                ),
                              ],
                              if (occupancy != null &&
                                  badgeWidth >= scaler.scale(10) * 2 + 8) ...[
                                const SizedBox(width: 6),
                                Container(
                                  constraints: BoxConstraints(
                                    maxWidth: badgeWidth,
                                  ),
                                  padding: EdgeInsets.symmetric(
                                    horizontal: compact ? 3 : 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0x2E4ADE80),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: const Color(0x554ADE80),
                                    ),
                                  ),
                                  child: Text(
                                    compact ? '占用' : occupancy,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: t.typography.mono.copyWith(
                                      fontSize: 10,
                                      color: const Color(0xFFBBF7D0),
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }

  void _openGlobalSearch(BuildContext anchor) => _openSearch(
    _effectiveMotion.physicsEnabled ? OxSearchOrigin.capture(anchor) : null,
  );

  void _openSearch(
    OxSearchOrigin? origin, {
    String? session,
    bool returnToResults = false,
  }) {
    final restoreReading = _isChatRoot && widget.router.memoryVisit == null
        ? _chatPageKey.currentState?.rememberReadingPosition()
        : null;
    widget.router.pushSubRoute(
      OxSubRouteId.search,
      params: {'conversation': ?session},
      returnToResults: returnToResults,
      onPop: restoreReading,
    );
    final entry = widget.router.activeSubEntry;
    if (entry != null && entry.subRoute == OxSubRouteId.search) {
      if (restoreReading != null) _searchRestoresReading[entry] = true;
      _searchKeyboardEntry = entry;
      if (_effectiveMotion.physicsEnabled && origin != null) {
        _searchExpansion = (entry, origin);
      }
    }
  }

  void _resumeGlobalSearchInput(OxRouteEntry entry, String agent) {
    if (!mounted ||
        _desktopSearchShortcut == null ||
        entry.params.containsKey('conversation') ||
        !identical(widget.router.activeSubEntry, entry) ||
        widget.providers.currentAgentId != agent) {
      return;
    }
    setState(() => _searchInputResume[entry] = Object());
  }

  Widget _buildMoreMenuCard(
    BuildContext context,
    OxThemeTokens t, {
    required bool isDarkTerminal,
  }) {
    final c = t.colors;
    final media = MediaQuery.of(context);
    final dest = _activeDestination;

    final menuBg = isDarkTerminal
        ? OxPalette.ptyPopoverSurface
        : c.surfaceElevated;
    final menuBorder = isDarkTerminal ? OxPalette.ptyBorder : c.borderDefault;
    final itemFg = isDarkTerminal ? OxPalette.ptyInkPrimary : c.contentPrimary;

    final items = <Widget>[];
    if (dest == OxV4NavDestination.chat) {
      final browserReturnFocus = _browserMenuReturnFocus;
      final project = _chatProjectAgent;
      final agentId = _chatRuntime.activeSession.agentId;
      final nativeConfig = _chatRuntime.localNativeHistoryConfig;
      final cli = oxBrowsableNativeClis[nativeConfig?.harness];
      final historyTarget = _chatRuntime.nativeHistoryTarget;
      final syncLabel = historyTarget?.endpoint == oxContainerHarnessEndpoint
          ? '同步 Ubuntu 终端消息'
          : '同步电脑消息';
      items.addAll([
        _popoverMenuItem(
          t,
          '新对话',
          '+',
          itemFg,
          _createNewChat,
          icon: Icons.add_comment_outlined,
        ),
        if (project != null && _terminalController.isPlatformSupported)
          _popoverMenuItem(t, '在项目中打开终端', '', itemFg,
            () => _openTerminalInFolder(project: project), icon: Icons.terminal_rounded),
        if (project != null && widget.providers.desktopHarnessHost != null) ...[
          _popoverMenuItem(t, '按项目路由新建', '', itemFg,
            () => _openProjectRoutes(project, pickForSession: true), icon: Icons.add_circle_outline_rounded),
          _popoverMenuItem(t, '管理项目路由', '', itemFg,
            () => _openProjectRoutes(project), icon: Icons.route_outlined),
        ],
        if (nativeConfig != null && cli != null)
          _popoverMenuItem(
            t,
            nativeConfig.usesContainer ? '浏览 Ubuntu $cli 会话' : '浏览本机 $cli 会话',
            '',
            itemFg,
            () => _openLocalNativeHistory(agentId, nativeConfig, cli),
            icon: Icons.history_rounded,
          ),
        _popoverMenuItem(t, '会话设置', '', itemFg, () {
          widget.router.pushSubRoute(OxSubRouteId.chatSessionSettings);
        }, icon: Icons.tune_rounded),
        _popoverMenuItem(t, '语音对话', '', itemFg, () {
          FocusManager.instance.primaryFocus?.unfocus();
          _chatPageKey.currentState?.dismissAttachmentTray(restoreKeyboard: false);
          oxPushPage<void>(this.context, VoiceCallPage(providers: widget.providers, chat: _chatRuntime));
        }, icon: Icons.graphic_eq_rounded),
        if (!_chatRuntime.activeSession.usesDesktopSettings)
          _popoverMenuItem(t, '生成图片', '', itemFg, () {
            _chatPageKey.currentState?.openImageGeneration();
          }, icon: Icons.auto_awesome_outlined),
        if (_chatRuntime.messages.any((message) => message.attachments.isNotEmpty))
          _popoverMenuItem(t, '已发送的附件', '', itemFg, () {
            widget.router.pushSubRoute(
              OxSubRouteId.chatAttachments,
              targetId: _chatRuntime.activeSessionId,
              params: {'agent': agentId},
            );
          }, icon: Icons.attach_file_rounded),
        if (OxPhoneDisplayPage.handoffRestriction(
              widget.providers,
              _chatRuntime.activeSession,
            ) == null)
          _popoverMenuItem(
            t,
            '手机副屏',
            '',
            itemFg,
            () => widget.router.pushSubRoute(OxSubRouteId.phoneDisplay),
            icon: Icons.smartphone_rounded,
          ),
        FutureBuilder<List<OxInstalledOperitPackage>>(
          future: _chatMenuPackages,
          builder: (_, snapshot) {
            final archives = snapshot.data?.where(
              (p) => p.filename.toLowerCase().endsWith('.toolpkg'),
            ).toList() ?? const <OxInstalledOperitPackage>[];
            final owner = _chatRuntime.activeSession.agentId;
            final hasMcpPlugins = widget.providers.currentAgentId == owner &&
                (widget.providers.mcpChatTools.promptServers(owner).isNotEmpty ||
                    widget.providers.mcpChatTools.resourceServers(owner).isNotEmpty);
            final hasSkills = widget.providers.skillStore.enabledDocuments.isNotEmpty;
            if (!hasMcpPlugins && !hasSkills && archives.isEmpty) return const SizedBox.shrink();
            return _popoverMenuItem(t, '聊天插件', '', itemFg, () {
              showChatPluginMenu(context, _chatRuntime, archives, (session, agent, text) {
                final page = _chatPageKey.currentState;
                if (page == null || _activeDestination != OxV4NavDestination.chat ||
                    widget.router.hasSubRoute) {
                  return '当前会话已关闭';
                }
                return page.appendPromptToDraft(session, agent, text);
              });
            }, icon: Icons.extension_outlined);
          },
        ),
        _popoverMenuItem(t, 'Agent 资料', '', itemFg, () {
          _openChatAgentProfile(_chatRuntime.activeSession.agentId);
        }, icon: Icons.person_outline_rounded),
        if (widget.providers.desktopWindowControl case final control?)
          if (!_chatRuntime.activeAgentUsesHarness &&
              widget.providers.resolveAgent(_chatRuntime.activeSession.agentId).allowsAppToolCalls)
            _popoverMenuItem(t, '共享窗口', '', itemFg, () {
              final owner = _desktopToolOwner();
              OxSheet.show<void>(context, title: '共享窗口', child: DesktopWindowPicker(
                control: control, owner: owner, agentName: widget.providers.resolveAgent(owner.agentId).name,
              ));
            }, icon: Icons.desktop_windows_outlined),
        if (widget.providers.desktopBrowser != null)
          _popoverMenuItem(
            t,
            '浏览器',
            '',
            itemFg,
            () => _showDesktopBrowser(_desktopToolOwner(), browserReturnFocus),
            icon: Icons.language_rounded,
          ),
        if (_chatRuntime.desktopTarget case final target?)
          _popoverMenuItem(t, '在电脑上继续', '', itemFg,
            () => _reviewDesktopContinuation(target), icon: Icons.computer_rounded),
        if (_chatRuntime.localDesktopTarget case final target?)
          _popoverMenuItem(t, '在手机上继续', '', itemFg,
            () => _reviewDesktopGuiHandoff(target), icon: Icons.phone_android_rounded),
        if (historyTarget != null)
          _popoverMenuItem(t, _chatRuntime.syncingNativeHistory ? '正在$syncLabel' : syncLabel,
            '', itemFg, () => _syncNativeHistory(historyTarget), icon: Icons.sync_rounded),
        if (_chatRuntime.currentWatchReply case final reply?)
          _popoverMenuItem(t, '本轮观看码', '', itemFg, () {
            unawaited(showTurnWatchCode(context, _chatRuntime, _chatRuntime.activeSessionId, reply));
          }, icon: Icons.visibility_outlined),
        _popoverMenuItem(t, '导出对话', '', itemFg, () {
          unawaited(OxChatExportSheet.show(context, _chatRuntime.captureTranscript()));
        }, icon: Icons.ios_share_rounded),
        _popoverMenuItem(t, '上下文压缩', '', itemFg, () {
          widget.router.pushSubRoute(OxSubRouteId.contextGovernance);
        }, icon: Icons.compress_rounded),
        Builder(
          builder: (anchor) => _popoverMenuItem(
            t, '查找聊天记录', '', itemFg, () {
              _chatPageKey.currentState?.findInConversation(
                origin: OxSearchOrigin.capture(anchor, leadingExtent: 40),
              );
            }, icon: Icons.search_rounded,
          ),
        ),
        _popoverMenuItem(t, '会话历史', '', itemFg, () {
          widget.router.pushSubRoute(OxSubRouteId.chatSessions);
        }, icon: Icons.history_rounded),
      ]);
    } else if (dest == OxV4NavDestination.terminal) {
      items.addAll([
        if (_terminalController.isPlatformSupported)
          _popoverMenuItem(
            t,
            '新终端会话',
            '+',
            itemFg,
            _createNewTerminal,
            icon: Icons.add_rounded,
          ),
        if (const {TargetPlatform.linux, TargetPlatform.windows}.contains(defaultTargetPlatform) &&
            _terminalController.isPlatformSupported)
          _popoverMenuItem(t, '在本机文件夹中新建', '', itemFg,
            _openTerminalInFolder, icon: Icons.create_new_folder_outlined),
        if (_terminalController.activeSession != null)
          _popoverMenuItem(
            t,
            '重命名终端',
            '',
            itemFg,
            _renameActiveTerminalSession,
            icon: Icons.edit_outlined,
          ),
        _popoverMenuItem(t, '终端设置', '', itemFg, () {
          widget.router.pushSubRoute(OxSubRouteId.terminalSettings);
        }, icon: Icons.tune_rounded),
        if (_terminalController.activeSession case final session? when session.frame != null)
          _popoverMenuItem(t, '保存当前画面', '', itemFg,
            () => _saveTerminalScreen(session), icon: Icons.bookmark_add_outlined),
        _popoverMenuItem(t, '终端历史', '', itemFg, () {
          widget.router.pushSubRoute(OxSubRouteId.terminalHistory);
        }, icon: Icons.history_rounded),
      ]);
    } else if (dest == OxV4NavDestination.devices) {
      items.addAll([
        _popoverMenuItem(
          t,
          '输入 6 位码配对',
          '',
          itemFg,
          _openDevicePairing,
          icon: Icons.phonelink_setup_rounded,
        ),
        _popoverMenuItem(t, '跨端与导出', '', itemFg, () {
          widget.router.pushSubRoute(OxSubRouteId.crossPlatform);
        }, icon: Icons.devices_rounded),
        _popoverMenuItem(t, '连接状态', '', itemFg, () {
          _openConnectionInspector(context);
        }, icon: Icons.wifi_tethering_rounded),
      ]);
    } else {
      items.addAll([
        _popoverMenuItem(
          t,
          '全局搜索',
          '',
          itemFg,
          () => _openSearch(null),
          icon: Icons.search_rounded,
        ),
      ]);
    }

    final radius = t.radius.cardBorderRadius;
    final usableHeight =
        media.size.height -
        media.padding.top -
        64 -
        math.max(media.viewInsets.bottom, media.padding.bottom);
    final usableWidth =
        media.size.width -
        t.spacing.pageHorizontal * 2 -
        media.viewPadding.horizontal;
    return OxFrostedSheetSurface(
      borderRadius: radius,
      borderColor: menuBorder,
      tintColor: c.glassTint.withValues(alpha: c.glassTint.a * 0.94),
      fallbackColor: menuBg,
      highlightColor: c.glassHighlight,
      shadowColor: c.shadowColor,
      blurSigma: isDarkTerminal ? 0 : math.min(12, t.glass.blurSigma),
      topOnlyBorder: false,
      child: Material(
        type: MaterialType.transparency,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: math.max(0, usableHeight),
            maxWidth: math.max(0, usableWidth),
          ),
          child: SizedBox(
            width: (196 * t.typography.scaleFactor).clamp(196, 256),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(6),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: items,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMoreMenuOverlay(BuildContext context, OxThemeTokens t, Widget menu) {
    final media = MediaQuery.of(context);
    final rawP = _moreMenuCtrl.value;
    final clampedP = rawP.clamp(0.0, 1.0);
    final menuScale = (0.94 + 0.06 * rawP).clamp(0.94, 1.01);

    return Positioned.fill(
      child: IgnorePointer(
        ignoring: !_moreMenuOpen,
        child: Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _closeMoreMenu,
                excludeFromSemantics: true,
                child: ColoredBox(
                  color: t.colors.surfaceOverlay.withValues(
                    alpha: 0.14 * clampedP,
                  ),
                ),
              ),
            ),
            Positioned(
              top: media.padding.top + 52,
              right: t.spacing.pageHorizontal + media.viewPadding.right,
              child: Semantics(
                scopesRoute: true,
                namesRoute: true,
                explicitChildNodes: true,
                label: '更多操作',
                onDismiss: _moreMenuOpen ? _closeMoreMenu : null,
                child: Transform.translate(
                  offset: Offset(0, -6 * (1 - clampedP)),
                  child: Transform.scale(
                    alignment: Alignment.topRight,
                    scale: menuScale,
                    child: OxGlassReveal(
                      progress: clampedP,
                      child: menu,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openLocalNativeHistory(
    String agentId,
    OxHarnessConnectionConfig config,
    String cli,
  ) async {
    final chat = _chatRuntime;
    final binding = config.memoryBinding;
    bool sameSource() => chat.activeSession.agentId == agentId &&
        chat.localNativeHistoryConfig?.memoryBinding == binding;
    if (_desktopSheetOpen || !sameSource()) return;
    final providers = widget.providers;
    final router = widget.router;
    final session = chat.activeSessionId;
    final current = ValueNotifier(true);
    void invalidateIfChanged() {
      if (!current.value) return;
      if (!mounted || !sameSource() || router.hasSubRoute ||
          _activeDestination != OxV4NavDestination.chat || chat.activeSessionId != session) {
        current.value = false;
      }
    }

    chat.addListener(invalidateIfChanged);
    providers.addListener(invalidateIfChanged);
    router.addListener(invalidateIfChanged);
    setState(() => _desktopSheetOpen = true);
    String? destination;
    try {
      destination = await OxSheet.show<String>(
        context,
        title: config.usesContainer ? 'Ubuntu $cli 会话' : '本机 $cli 会话',
        bodyHandlesScroll: true,
        child: ValueListenableBuilder<bool>(
          valueListenable: current,
          builder: (sheetContext, available, _) => SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            child: available
                ? OxNativeConversationBrowser(
                    agentId: agentId,
                    cliName: cli,
                    chat: chat,
                    backLabel: '返回聊天',
                    sourceAvailable: current,
                    onBack: () => Navigator.of(sheetContext).pop(),
                  )
                : Text('当前会话或 Agent 已更改。', style: OxThemeScope.of(sheetContext).typography.body),
          ),
        ),
      );
      if (!current.value) destination = null;
    } finally {
      chat.removeListener(invalidateIfChanged);
      providers.removeListener(invalidateIfChanged);
      router.removeListener(invalidateIfChanged);
      current.dispose();
      if (mounted) setState(() => _desktopSheetOpen = false);
    }
    if (mounted && destination != null) _selectChatSession(destination);
  }

  Future<void> _syncNativeHistory(OxDesktopTarget target) async {
    if (_chatRuntime.syncingNativeHistory || _desktopSheetOpen) return;
    bool visible() => _activeDestination == OxV4NavDestination.chat &&
        !widget.router.hasSubRoute && _chatRuntime.nativeHistoryTarget == target;
    try {
      final result = await _chatRuntime.syncNativeHistory(target, call: OxHarnessCall());
      if (!mounted || !visible()) return;
      final ubuntu = target.endpoint == oxContainerHarnessEndpoint;
      final source = ubuntu ? 'Ubuntu 终端' : '电脑';
      final added = ubuntu
          ? '已接收 ${result.added} 条 Ubuntu 消息'
          : '已接收 ${result.added} 条电脑消息';
      final notice = switch ((result.added, result.awaitingReply)) {
        (0, false) => '已同步至最新',
        (0, true) => '$source还有提问正在等待回复',
        (_, false) => added,
        (_, true) => '已同步 ${result.added} 条，末条待回复',
      };
      OxToast.show(context, notice);
    } on OxNativeHistoryDifference catch (difference) {
      if (mounted && visible()) await _reviewNativeDifference(difference, visible);
    } on OxHarnessCancelledException {
      // 切换时由新页面显示对应会话。
    } on OxHarnessException catch (error) {
      if (mounted && visible()) OxToast.show(context, error.message);
    }
  }

  Future<void> _reviewNativeDifference(
    OxNativeHistoryDifference difference, bool Function() visible,
  ) async {
    final current = ValueNotifier(true);
    final call = OxHarnessCall(), chat = _chatRuntime;
    final providers = widget.providers, router = widget.router;
    String? openCopy;
    void changed() {
      if (current.value && (!mounted || !visible() || !chat.isNativeDifferenceCurrent(difference))) {
        current.value = false;
        call.cancel();
      }
    }
    chat.addListener(changed);
    providers.addListener(changed);
    router.addListener(changed);
    setState(() => _desktopSheetOpen = true);
    try {
      final save = await showNativeHistoryDifference(context, difference, current);
      if (save != true || !mounted || !current.value) return;
      final prepared = chat.prepareNativeDifferenceCopy(difference);
      final copy = await showTranscriptImport(
        context, runtime: chat, providers: providers, initialAgentId: difference.target.agent,
        documents: [prepared.document], verifyCopy: () => prepared.verify(call),
        sourceAvailable: current,
      );
      if (mounted && current.value) openCopy = copy?.id;
    } on OxHarnessCancelledException {
      return;
    } on OxHarnessException catch (error) {
      if (mounted && current.value) OxToast.show(context, error.message);
    } on FormatException catch (error) {
      if (mounted && current.value) OxToast.show(context, error.message);
    } catch (_) {
      if (mounted && current.value) OxToast.show(context, '读取或保存会话失败，请重试。');
    } finally {
      chat.removeListener(changed);
      providers.removeListener(changed);
      router.removeListener(changed);
      call.cancel();
      current.dispose();
      if (mounted) setState(() => _desktopSheetOpen = false);
    }
    if (openCopy != null && mounted) _selectChatSession(openCopy);
  }

  Future<void> _reviewDesktopContinuation(OxDesktopTarget target) async {
    if (_desktopSheetOpen || _chatRuntime.desktopTarget != target) return;
    setState(() => _desktopSheetOpen = true);
    try {
      await showDesktopContinuation(context, _chatRuntime, target);
    } finally {
      if (mounted) setState(() => _desktopSheetOpen = false);
    }
  }

  Future<void> _reviewDesktopGuiHandoff(OxDesktopTarget target) async {
    if (_desktopSheetOpen || _chatRuntime.localDesktopTarget != target) return;
    setState(() => _desktopSheetOpen = true);
    try {
      await showDesktopGuiHandoff(
        context,
        _chatRuntime,
        target,
        _desktopGuiSharing,
      );
    } finally {
      if (mounted) setState(() => _desktopSheetOpen = false);
    }
  }

  Widget _popoverMenuItem(
    OxThemeTokens t,
    String label,
    String trailing,
    Color fg,
    VoidCallback onTap, {
    IconData? icon,
  }) {
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () {
          _closeMoreMenu();
          onTap();
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: fg.withValues(alpha: 0.78)),
                const SizedBox(width: 9),
              ],
              Expanded(
                child: Text(
                  label,
                  style: t.typography.body.copyWith(color: fg),
                ),
              ),
              if (trailing.isNotEmpty)
                Text(
                  trailing,
                  style: t.typography.bodyMuted.copyWith(color: fg),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _settingsSectionHeader(OxThemeTokens t, String label) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
      child: Text(
        label,
        style: t.typography.label.copyWith(
          color: t.colors.contentSecondary,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.35,
        ),
      ),
    );
  }

  Widget _trailingValueText(OxThemeTokens t, String value) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 132),
      child: Text(
        value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: t.typography.bodyMuted.copyWith(
          fontWeight: FontWeight.w500,
          color: t.colors.contentSecondary,
        ),
      ),
    );
  }

  Widget _settingsIcon(OxThemeTokens t, IconData icon) {
    return Icon(icon, size: 20, color: t.colors.inkMuted);
  }

  Widget _buildSettingsHub(BuildContext context, OxThemeTokens t) {
    final sp = t.spacing;
    final motion = widget.providers.motion;
    final activeProvider = widget.providers.activeProvider;
    final providerReady = widget.providers.hasConfiguredProvider;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Stack(
      children: [
        ListView(
          padding: EdgeInsets.fromLTRB(
            sp.pageHorizontal,
            14,
            sp.pageHorizontal,
            bottomInset + 40,
          ),
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                '设置',
                style: t.typography.resolvedPageTitle.copyWith(
                  fontSize: t.typography.sp(26, max: 36),
                  fontWeight: FontWeight.w600,
                  height: 1.2,
                ),
              ),
            ),
            OxFadeSlideIn(
              key: const ValueKey<String>('settings_profile_card'),
              delay: Duration.zero,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 20),
                child: Builder(
                  builder: (profileContext) => OxCard(
                    onTap: () => _openUserProfileSheet(profileContext),
                    semanticLabel: '个人资料：${widget.providers.userNickname}，点击编辑头像与昵称',
                    child: Row(
                      children: [
                        OxAvatar(
                          name: widget.providers.userNickname,
                          avatarSpec: widget.providers.userAvatar,
                          size: 50,
                          circular: true,
                          showActiveRing: true,
                        ),
                        SizedBox(width: sp.md),
                        Expanded(
                          child: Text(
                            widget.providers.userNickname,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.typography.cardTitle,
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: t.colors.contentSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          OxFadeSlideIn(
            key: const ValueKey<String>('settings_group_0'),
            delay: Duration.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _settingsSectionHeader(t, '偏好'),
                OxCard(
                  chamfered: false,
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      OxListTile(
                        leading: _settingsIcon(t, Icons.palette_outlined),
                        title: OxSearchSetting.appearance.title,
                        trailing: _trailingValueText(
                          t,
                          widget.providers.themeController.value.label,
                        ),
                        showChevron: true,
                        onTap: () => widget.router
                            .pushSubRoute(OxSubRouteId.appearanceHub),
                      ),
                      OxListTile(
                        leading: _settingsIcon(t, Icons.wallpaper_outlined),
                        title: OxSearchSetting.wallpaper.title,
                        showChevron: true,
                        onTap: () => widget.router
                            .pushSubRoute(OxSubRouteId.appearanceWallpaper),
                      ),
                      OxListTile(
                        leading: _settingsIcon(t, Icons.home_outlined),
                        title: OxSearchSetting.startup.title,
                        trailing: _trailingValueText(
                          t,
                          OxV4NavDestination.labelForStartupKey(
                            widget.providers.defaultStartupRoot,
                          ),
                        ),
                        showChevron: true,
                        onTap: () => _openStartupRootSheet(context),
                      ),
                      OxListTile(
                        leading: _settingsIcon(t, Icons.animation_rounded),
                        title: OxSearchSetting.motion.title,
                        onTap: () => widget.router
                            .pushSubRoute(OxSubRouteId.appearanceMotion),
                        trailing: OxSwitch(
                          value: motion.reduceMotion,
                          semanticLabel: '减弱动效',
                          onChanged: (v) {
                            final saved = widget.providers.updateMotion(
                              motion.copyWith(reduceMotion: v),
                            );
                            if (!saved) OxToast.show(context, '动效设置保存失败');
                          },
                        ),
                      ),
                      if (OxSystemAssistant.isAndroid)
                        OxListTile(
                          leading:
                              _settingsIcon(t, Icons.keyboard_return_rounded),
                          title: OxSearchSetting.doubleBackToExit.title,
                          subtitle: '在首页连续按两次返回键再退回桌面，防止误触',
                          trailing: OxSwitch(
                            value: widget.providers.doubleBackToExit,
                            semanticLabel: '返回两次回到桌面',
                            onChanged: widget.providers.updateDoubleBackToExit,
                          ),
                        ),
                      OxListTile(
                        leading: _settingsIcon(t, Icons.shield_outlined),
                        title: '日志导出自动脱敏',
                        showDivider: false,
                        trailing: OxSwitch(
                          value: widget.providers.redactLogs,
                          semanticLabel: '日志导出自动脱敏',
                          onChanged: widget.providers.updateRedactLogs,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          OxFadeSlideIn(
            key: const ValueKey<String>('settings_group_1'),
            delay: OxMotionSpec.staggerStep,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _settingsSectionHeader(t, '模型与 Agent'),
                OxCard(
                  chamfered: false,
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      OxListTile(
                        leading: _settingsIcon(t, Icons.key_outlined),
                        title: OxSearchSetting.providers.title,
                        subtitle: providerReady && activeProvider != null
                            ? '${activeProvider.name} · ${activeProvider.selectedModel}'
                            : null,
                        trailing: OxBadge(
                          label: providerReady ? '已就绪' : '待配置',
                          tone: providerReady
                              ? OxBadgeTone.success
                              : OxBadgeTone.warning,
                        ),
                        showChevron: true,
                        onTap: () =>
                            widget.router.pushSubRoute(OxSubRouteId.providers),
                      ),
                      OxListTile(
                        leading: _settingsIcon(t, Icons.smart_toy_outlined),
                        title: OxSearchSetting.agents.title,
                        trailing: _trailingValueText(
                          t,
                          widget.providers.currentAgent.name,
                        ),
                        showChevron: true,
                        onTap: () => widget.router
                            .pushSubRoute(OxSubRouteId.agentWorkspace),
                      ),
                      OxListTile(
                        leading: _settingsIcon(t, Icons.description_outlined),
                        title: OxSearchSetting.persona.title,
                        showChevron: true,
                        onTap: () => widget.router
                            .pushSubRoute(OxSubRouteId.agentPersona),
                      ),
                      OxListTile(
                        leading: _settingsIcon(t, Icons.segment_rounded),
                        title: '默认切句',
                        trailing: _trailingValueText(
                          t,
                          widget.providers.replyMode.label,
                        ),
                        showChevron: true,
                        onTap: () => _pickDefaultReplyMode(context),
                      ),
                      OxListTile(
                        leading: _settingsIcon(t, Icons.extension_outlined),
                        title: OxSearchSetting.tools.title,
                        showChevron: true,
                        onTap: () =>
                            widget.router.pushSubRoute(OxSubRouteId.toolChain),
                      ),
                      OxListTile(
                        leading: _settingsIcon(t, Icons.tune_rounded),
                        title: OxSearchSetting.context.title,
                        showChevron: true,
                        showDivider: false,
                        onTap: () => widget.router
                            .pushSubRoute(OxSubRouteId.contextGovernance),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          OxFadeSlideIn(
            key: const ValueKey<String>('settings_group_2'),
            delay: OxMotionSpec.staggerStep * 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _settingsSectionHeader(t, '工作空间与数据'),
                OxCard(
                  chamfered: false,
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      OxListTile(
                        leading: _settingsIcon(t, Icons.auto_stories_outlined),
                        title: OxSearchSetting.memory.title,
                        showChevron: true,
                        onTap: () => widget.router
                            .pushSubRoute(OxSubRouteId.memoryWorkbench),
                      ),
                      OxListTile(
                        leading: _settingsIcon(t, Icons.folder_outlined),
                        title: OxSearchSetting.workspace.title,
                        showChevron: true,
                        onTap: () => widget.router
                            .pushSubRoute(OxSubRouteId.workspaceFiles),
                      ),
                      OxListTile(
                        leading: _settingsIcon(t, Icons.terminal_rounded),
                        title: OxSearchSetting.terminal.title,
                        showChevron: true,
                        onTap: () => widget.router
                            .pushSubRoute(OxSubRouteId.terminalSettings),
                      ),
                      OxListTile(
                        leading: _settingsIcon(t, Icons.bolt_outlined),
                        title: OxSearchSetting.automation.title,
                        showChevron: true,
                        onTap: () => widget.router
                            .pushSubRoute(OxSubRouteId.automationRules),
                      ),
                      OxListTile(
                        leading:
                            _settingsIcon(t, Icons.admin_panel_settings_outlined),
                        title: OxSearchSetting.permissions.title,
                        showChevron: true,
                        onTap: () => widget.router
                            .pushSubRoute(OxSubRouteId.permissions),
                      ),
                      if (OxSystemAssistant.isAndroid)
                        OxListTile(
                          leading: _settingsIcon(t, Icons.picture_in_picture_alt_outlined),
                          title: OxSearchSetting.phoneDisplay.title,
                          showChevron: true,
                          onTap: () => widget.router.pushSubRoute(OxSubRouteId.phoneDisplay),
                        ),
                      OxListTile(
                        leading: _settingsIcon(t, Icons.storage_outlined),
                        title: OxSearchSetting.data.title,
                        showChevron: true,
                        showDivider: false,
                        onTap: () => widget.router
                            .pushSubRoute(OxSubRouteId.dataSecurityHub),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 22),
          OxFadeSlideIn(
            key: const ValueKey<String>('settings_group_3'),
            delay: OxMotionSpec.staggerStep * 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _settingsSectionHeader(t, '系统'),
                OxCard(
                  chamfered: false,
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      OxListTile(
                        leading: _settingsIcon(t, Icons.menu_book_outlined),
                        title: OxSearchSetting.guide.title,
                        showChevron: true,
                        onTap: () => widget.router.pushSubRoute(OxSubRouteId.guide),
                      ),
                      OxListTile(
                        leading: _settingsIcon(t, Icons.hub_outlined),
                        title: OxSearchSetting.networkProxy.title,
                        showChevron: true,
                        onTap: () => widget.router
                            .pushSubRoute(OxSubRouteId.networkProxy),
                      ),
                      OxListTile(
                        leading: _settingsIcon(t, Icons.fact_check_outlined),
                        title: OxSearchSetting.assessments.title,
                        showChevron: true,
                        onTap: () => widget.router.pushSubRoute(OxSubRouteId.assessments),
                      ),
                      if (OxSystemAssistant.isAndroid)
                        OxListTile(
                          leading: _settingsIcon(t, Icons.assistant_outlined),
                          title: OxSearchSetting.systemAssistant.title,
                          showChevron: true,
                          onTap: _openSystemAssistantSettings,
                        ),
                      OxListTile(
                        leading: _settingsIcon(t, Icons.notifications_none_rounded),
                        title: OxSearchSetting.notifications.title,
                        showChevron: true,
                        onTap: () => widget.router
                            .pushSubRoute(OxSubRouteId.notifications),
                      ),
                      OxListTile(
                        leading: _settingsIcon(t, Icons.accessibility_new_rounded),
                        title: OxSearchSetting.accessibility.title,
                        showChevron: true,
                        onTap: () => widget.router
                            .pushSubRoute(OxSubRouteId.accessibility),
                      ),
                      OxListTile(
                        leading: _settingsIcon(t, Icons.bug_report_outlined),
                        title: OxSearchSetting.diagnostics.title,
                        showChevron: true,
                        onTap: () => widget.router
                            .pushSubRoute(OxSubRouteId.diagnostics),
                      ),
                      OxListTile(
                        leading: _settingsIcon(t, Icons.info_outline_rounded),
                        title: OxSearchSetting.about.title,
                        trailing: _trailingValueText(t, oxAppVersionLabel),
                        showChevron: true,
                        showDivider: false,
                        onTap: () =>
                            widget.router.pushSubRoute(OxSubRouteId.about),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: bottomInset + 6,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    t.colors.canvas.withValues(alpha: 0.0),
                    t.colors.canvas,
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _openUserProfileSheet(BuildContext context) =>
      OxUserProfileSheet.show(context, widget.providers, trigger: context);

  ({String agent, String query, double offset})? _recallViewFor(Object origin, {String? agent}) {
    final saved = _memoryResults[origin];
    return saved?.agent == (agent ?? widget.providers.currentAgentId) ? saved : null;
  }

  void _openRecallMatch(OxMemoryRecord record, String query, double offset, {String? libraryAgent}) {
    final origin = widget.router.activeSubEntry ?? _memoryTabOrigin;
    _memoryResults[origin] = (agent: record.agentId, query: query, offset: offset);
    _openMemorySource(record, query: query, fromResults: true, libraryAgent: libraryAgent);
  }

  Widget _memoryWorkbench([OxRouteEntry? entry]) {
    final origin = entry ?? _memoryTabOrigin;
    final choice = _memoryAgentChoice[origin];
    final libraryAgent = choice != null && widget.providers.activeAgentById(choice) != null
        ? choice
        : null;
    final agent = libraryAgent ?? widget.providers.currentAgentId;
    final saved = _memoryLibraryViews[origin];
    final recall = _recallViewFor(origin, agent: agent);
    return MemoryWorkbenchPage(
      libraryAgentId: libraryAgent,
      onAgentSelected: (next) {
        if (_memoryAgentChoice[origin] == next) return;
        setState(() {
          _memoryAgentChoice[origin] = next;
          _memoryLibraryViews[origin] = null;
          _memoryResults[origin] = null;
        });
      },
      initialLibraryView: saved?.agent == agent ? saved?.view : null,
      onLibraryViewChanged: (view) {
        _memoryLibraryViews[origin] = (agent: agent, view: view);
        _memoryResults[origin] = null;
      },
      onOpenLibraryMatch: (record, query) =>
          _openMemorySource(record, query: query, libraryAgent: libraryAgent),
      initialQuery: recall?.query ?? '',
      initialScrollOffset: recall?.offset ?? 0,
      onOpenMatch: (record, query, offset) =>
          _openRecallMatch(record, query, offset, libraryAgent: libraryAgent),
      providers: widget.providers,
      runtime: _chatRuntime,
      sourceAvailable: _chatRuntime.memorySourceAvailable,
      chatTitles: _chatRuntime.memoryChatTitles,
      dreamingChatSource: _chatRuntime.dreamingChatSource,
      onOpenChat: (agent, session, message) =>
          _revealMemoryMessage(agent, session, message, '整理'),
      onOpenSource: (record) => _openMemorySource(record, libraryAgent: libraryAgent),
      onOpenTimeline: () {
        widget.router.pushSubRoute(OxSubRouteId.memoryTimeline);
        final target = widget.router.activeSubEntry;
        if (target != null && libraryAgent != null) _memoryRouteOwner[target] = libraryAgent;
      },
    );
  }

  void _openMemorySource(
    OxMemoryRecord record, {
    String query = '',
    bool fromResults = false,
    String? libraryAgent,
  }) {
    if (record.agentId != (libraryAgent ?? widget.providers.currentAgentId) ||
        (libraryAgent != null && widget.providers.activeAgentById(libraryAgent) == null)) {
      return;
    }
    widget.router.pushSubRoute(
      OxSubRouteId.memorySource,
      targetId: record.id,
      params: {
        'agent': record.agentId, 'layer': record.layer.key,
        if (widget.router.activeSubEntry?.subRoute == OxSubRouteId.chatToolLogs) 'origin': 'toolLog',
      },
      returnToResults: fromResults,
    );
    final entry = widget.router.activeSubEntry;
    if (entry != null) {
      if (query.isNotEmpty) _memoryQuery[entry] = query;
      if (libraryAgent != null) _memoryRouteOwner[entry] = libraryAgent;
    }
  }

  Widget _keepMemoryOrigin({
    required bool visible,
    required bool active,
    required bool modalOpen,
    required bool tooltipsVisible,
    required Widget child,
  }) {
    return Visibility(
      visible: visible,
      maintainState: true,
      child: ExcludeFocus(
        excluding: modalOpen || !active,
        child: ExcludeSemantics(
          excluding: !active,
          child: IgnorePointer(
            ignoring: !active,
            child: TooltipVisibility(
              visible: active && tooltipsVisible,
              child: child,
            ),
          ),
        ),
      ),
    );
  }

  void _checkMemoryVisit() {
    final visit = widget.router.memoryVisit;
    if (visit != null &&
        (_chatRuntime.activeSessionId != visit.sessionId ||
            _chatRuntime.activeSession.agentId != visit.agentId ||
            widget.providers.currentAgentId != visit.agentId ||
            widget.providers.activeAgentById(visit.agentId) == null)) {
      widget.router.discardMemoryVisit();
    }
  }

  bool get _attachmentTrayTakesEscape =>
      _desktopSearchShortcut != null &&
      _isChatRoot &&
      _chatAttachmentTrayOpen.value &&
      !_navOverlayVisible.value &&
      !_desktopSheetOpen;

  void _syncAttachmentTrayEscape() {
    final focus = FocusManager.instance;
    if (_desktopSearchShortcut != null && _chatAttachmentTrayOpen.value) {
      focus.addLateKeyEventHandler(_handleAttachmentTrayEscape);
    } else {
      focus.removeLateKeyEventHandler(_handleAttachmentTrayEscape);
    }
  }

  KeyEventResult _handleAttachmentTrayEscape(KeyEvent event) {
    const escape = SingleActivator(
      LogicalKeyboardKey.escape,
      includeRepeats: false,
    );
    if (!escape.accepts(event, HardwareKeyboard.instance) ||
        !_attachmentTrayTakesEscape ||
        ModalRoute.isCurrentOf(context) != true) {
      return KeyEventResult.ignored;
    }
    return _chatPageKey.currentState?.dismissAttachmentTrayFromKeyboard() == true
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  KeyEventResult _handleNavigationKey(KeyEvent event) {
    if (event is! KeyDownEvent || ModalRoute.isCurrentOf(context) != true) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final keyboard = HardwareKeyboard.instance;
    if (key == LogicalKeyboardKey.escape && _isDrawerVisible) {
      _closeDrawer();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape && _attachmentTrayTakesEscape) {
      // 先让输入控件和顶层浮层处理 Escape。
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.keyK && _desktopSearchShortcut != null) {
      final primaryModifier = defaultTargetPlatform == TargetPlatform.macOS
          ? keyboard.isMetaPressed && !keyboard.isControlPressed
          : keyboard.isControlPressed && !keyboard.isMetaPressed;
      if (!primaryModifier ||
          keyboard.isAltPressed ||
          keyboard.isShiftPressed ||
          _activeDestination == OxV4NavDestination.terminal ||
          _navOverlayVisible.value ||
          _isDevicesPairSubView ||
          (_isChatRoot && _chatAttachmentTrayOpen.value) ||
          widget.router.memoryVisit != null ||
          _popGuardCtrl.hasGuards) {
        return KeyEventResult.ignored;
      }
      if (widget.router.activeSubEntry?.subRoute != OxSubRouteId.search) {
        _openSearch(null, returnToResults: true);
      }
      return KeyEventResult.handled;
    }

    final desktopBack = _desktopSearchShortcut != null &&
        (widget.router.hasSubRoute ||
            _isDevicesPairSubView ||
            _isMoreMenuVisible ||
            !_isChatRoot && widget.router.canPop);
    final backKey = key == LogicalKeyboardKey.escape ||
        key == LogicalKeyboardKey.arrowLeft && keyboard.isAltPressed;
    if (desktopBack &&
        backKey &&
        !_isMoreMenuVisible &&
        _activeDestination == OxV4NavDestination.terminal &&
        OxTerminalCanvas.hasActiveInputFocus) {
      return KeyEventResult.ignored;
    }
    if (!desktopBack && widget.router.memoryVisit == null &&
        !_isPairingFromChat &&
        (widget.router.activeSubEntry?.subRoute != OxSubRouteId.chatToolLogs &&
            widget.router.activeSubEntry?.params['origin'] != 'toolLog')) {
      return KeyEventResult.ignored;
    }
    if (!backKey) return KeyEventResult.ignored;
    unawaited(Navigator.of(context).maybePop());
    return KeyEventResult.handled;
  }

  void _openQuotedMessage(String message) {
    if (!_isChatRoot) return;
    if (widget.router.memoryVisit != null) {
      _chatRuntime.revealMessage(message);
    } else {
      final owner = _chatRuntime.activeSession;
      _revealMemoryMessage(owner.agentId, owner.id, message, '原位置');
    }
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _revealMemoryMessage(String agent, String session, String message, String returnLabel) {
    bool ownsSource() => widget.providers.currentAgentId == agent &&
        widget.providers.activeAgentById(agent) != null &&
        _chatRuntime.sessions.any((s) => s.id == session && s.agentId == agent) &&
        _chatRuntime.messagesOf(session).any((row) => row.id == message);
    if (widget.router.memoryVisit != null || !ownsSource()) return;
    final before = _chatRuntime.activeSessionId;
    final restoreReading = _chatPageKey.currentState?.rememberReadingPosition();
    _chatRuntime.switchSession(session);
    final visit = widget.router.visitMemoryChat(
      agentId: agent, sessionId: session, returnLabel: returnLabel,
      onReturn: () {
        if (!mounted ||
            widget.providers.currentAgentId != agent ||
            _chatRuntime.activeSessionId != session ||
            !_chatRuntime.sessions.any((s) => s.id == before && s.agentId == agent)) {
          return;
        }
        _chatRuntime.switchSession(before);
        restoreReading?.call();
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(widget.router.memoryVisit, visit) && ownsSource()) {
        _chatRuntime.revealMessage(message);
      }
    });
  }

  void _openChatResult(
    OxSessionHistoryTarget hit, {
    required OxSubRouteId originRoute,
    required String returnLabel,
  }) {
    final router = widget.router;
    final entry = router.activeSubEntry;
    if (router.memoryVisit != null ||
        entry == null ||
        entry.subRoute != originRoute) {
      return;
    }
    if (widget.providers.activeAgentById(hit.agentId) == null ||
        !hit.matches(_chatRuntime, widget.providers)) {
      OxToast.show(context, '原消息或所属智能体已变化，请重新查看。');
      return;
    }
    final origin = _chatRuntime.activeSession;
    final originAgent = origin.agentId;
    final searchAgent = widget.providers.currentAgentId;
    // 从聊天页打开的搜索，在退出搜索时恢复入口处的阅读位置。
    final restoreReading = _searchRestoresReading[entry] == true
        ? null
        : _chatPageKey.currentState?.rememberReadingPosition();
    if (_searchExpansion case (final searchEntry, final origin)
        when identical(entry, searchEntry)) {
      origin.keepToolbarPosition();
    }
    FocusManager.instance.primaryFocus?.unfocus();
    _chatRuntime.switchSession(hit.sessionId);
    final visit = router.visitMemoryChat(
      agentId: hit.agentId,
      sessionId: hit.sessionId,
      returnLabel: returnLabel,
      onReturn: () {
        if (!mounted) return;
        if (originRoute == OxSubRouteId.search &&
            identical(router.activeSubEntry, entry)) {
          // 恢复保留的结果页，避免用会话根页重新播放进场。
          _subRouteCtrl.value = 1.0;
        }
        if (_chatRuntime.activeSessionId != hit.sessionId ||
            widget.providers.activeAgentById(originAgent) == null ||
            !_chatRuntime.sessions.any((s) => s.id == origin.id && s.agentId == originAgent)) {
          return;
        }
        _chatRuntime.switchSession(origin.id);
        restoreReading?.call();
        if (originRoute == OxSubRouteId.search) {
          _resumeGlobalSearchInput(entry, searchAgent);
        }
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !identical(router.memoryVisit, visit)) return;
      if (hit.matches(_chatRuntime, widget.providers)) {
        if (hit.messageId.isNotEmpty) {
          _chatRuntime.revealMessage(hit.messageId, query: hit.query);
        }
      } else {
        router.pop();
        OxToast.show(context, '原消息已变化，请查看更新后的搜索结果。');
      }
    });
  }

  Widget _buildSubRoutePage(BuildContext context, OxRouteEntry entry) {
    switch (entry.subRoute!) {
      case OxSubRouteId.providers:
        return ProvidersPage(providersState: widget.providers);
      case OxSubRouteId.memoryWorkbench:
        return _memoryWorkbench(entry);
      case OxSubRouteId.toolSettings:
        return ToolsPage(
          providers: widget.providers,
          selected: (
            name: entry.targetId ?? '',
            source: entry.params['source'] ?? '',
            server: entry.params['server'] ?? '',
            remoteName: entry.params['remoteName'] ?? '',
          ),
        );
      case OxSubRouteId.workspaceFiles:
        return WorkspacePage(providers: widget.providers);
      case OxSubRouteId.dataOverview:
        return DataOverviewPage(
          providers: widget.providers,
          runtime: _chatRuntime,
        );
      case OxSubRouteId.themePresets:
        return ThemePresetsPage(
          controller: widget.providers.themeController,
          providers: widget.providers,
        );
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
        final nameDraft = _sessionSettingsNames[entry] ??=
            OxSessionSettingsNameDraft(_chatRuntime.activeSessionId);
        return SessionSettingsPage(
          key: ObjectKey(entry),
          providers: widget.providers,
          runtime: _chatRuntime,
          nameDraft: nameDraft,
          workflows: _workflows,
          onOpenProviders: () =>
              widget.router.pushSubRoute(OxSubRouteId.providers),
        );
      case OxSubRouteId.chatSessions:
        return SessionListPage(
          initialGrouping: _historyGrouping,
          onGroupingChanged: (grouping) => _historyGrouping = grouping,
          runtime: _chatRuntime,
          providers: widget.providers,
          onOpenSearchResult: (hit) => _openChatResult(
            hit,
            originRoute: OxSubRouteId.chatSessions,
            returnLabel: '会话历史',
          ),
          onOpenSession: (id) {
            _chatRuntime.switchSession(id);
            widget.router.switchTab(OxMainTab.chat);
            widget.router.popToRootOfTab();
          },
        );
      case OxSubRouteId.chatAttachments:
        return AttachmentsPage(
          runtime: _chatRuntime,
          editorDraft: (id) => _chatPageKey.currentState?.visibleDraft(id),
          onDraftChanged: (id) => _chatPageKey.currentState?.refreshSharedDraft(id),
          sessionId: entry.targetId,
          agentId: entry.params['agent'],
          onBack: widget.router.pop,
          onOpenMessage: (agent, session, message) =>
              _revealMemoryMessage(agent, session, message, '会话附件'),
        );
      case OxSubRouteId.memoryTimeline:
        final owner = _memoryRouteOwner[entry];
        return MemoryTimelinePage(
          key: PageStorageKey((OxSubRouteId.memoryTimeline, owner ?? widget.providers.currentAgentId)),
          providers: widget.providers,
          libraryAgentId: owner,
          chatTitles: _chatRuntime.memoryChatTitles,
          onOpenSource: (record) =>
              _openMemorySource(record, fromResults: true, libraryAgent: owner),
        );
      case OxSubRouteId.memoryDiff:
        return MemoryDiffPage(
          providers: widget.providers, memoryId: entry.targetId,
          agentId: entry.params['agent'], layer: entry.params['layer'],
          runtime: _chatRuntime,
          onOpenMessage: (agent, session, message) =>
              _revealMemoryMessage(agent, session, message, '记忆版本'),
        );
      case OxSubRouteId.memoryRecall:
        final recall = _recallViewFor(entry);
        return RecallTestPage(
          runtime: _chatRuntime,
          chatTitles: _chatRuntime.memoryChatTitles,
          initialQuery: recall?.query ?? '', initialScrollOffset: recall?.offset ?? 0,
          onOpenMatch: _openRecallMatch,
          providers: widget.providers, onOpenSource: _openMemorySource,
        );
      case OxSubRouteId.memorySource:
        final owner = _memoryRouteOwner[entry];
        return MemorySourcePage(
          query: _memoryQuery[entry] ?? '',
          providers: widget.providers, runtime: _chatRuntime,
          memoryId: entry.targetId, agentId: entry.params['agent'], layer: entry.params['layer'],
          libraryAgentId: owner,
          onOpenMessage: (agent, session, message) =>
              _revealMemoryMessage(agent, session, message, '记忆来源'),
          onOpenVersions: (record) => MemoryDiffPage.showRecord(
            context,
            widget.providers,
            record,
            libraryAgentId: owner,
            runtime: _chatRuntime,
            onOpenMessage: (agent, session, message) =>
                _revealMemoryMessage(agent, session, message, '记忆来源'),
          ),
        );
      case OxSubRouteId.contextGovernance:
        return ContextGovernancePage(runtime: _chatRuntime);
      case OxSubRouteId.chatToolLogs:
        final focus = _toolLogFocus[entry];
        if (entry.params['origin'] == 'toolHistory' && focus == null) {
          return const OxPageScaffold(title: '工具调用记录', children: [Text('请返回调用记录重新选择。')]);
        }
        return MessageToolLogsPage(
          runtime: _chatRuntime,
          providers: widget.providers,
          agentId: entry.params['agentId'] ?? '',
          sessionId: entry.params['sessionId'] ?? '',
          messageId: entry.targetId ?? '',
          focusCall: focus,
          onOpenMemory: (record, target) {
            if (widget.router.activeSubEntry != entry || target.findMessage(_chatRuntime) == null) return;
            _toolLogFocus[entry] = target;
            _openMemorySource(record, fromResults: true);
          },
        );
      case OxSubRouteId.toolChain:
        return ToolExecutionChainPage(
          providers: widget.providers,
          runtime: _chatRuntime,
          history: _searchHistory[entry] ??= PageStorageBucket(),
          onOpenCall: (target) {
            if (widget.router.activeSubEntry != entry || target.findMessage(_chatRuntime) == null) return;
            widget.router.pushSubRoute(OxSubRouteId.chatToolLogs, targetId: target.message,
              params: {'sessionId': target.session, 'agentId': target.agent, 'origin': 'toolHistory'},
              returnToResults: true);
            final opened = widget.router.activeSubEntry;
            if (opened != null) _toolLogFocus[opened] = target;
          },
        );
      case OxSubRouteId.agentWorkspace:
        return AgentWorkspacePage(
          providers: widget.providers,
          runtime: _chatRuntime,
          workflows: _workflows,
          openWorkflowChat: _openReplyTask,
          openArchiveSession: _selectChatSession,
          diarySharing: (agentId) => _diarySharingFor(entry, agentId),
        );
      case OxSubRouteId.agentDetail:
        return AgentDetailPage(
          providers: widget.providers,
          agentId: entry.targetId ?? widget.providers.currentAgentId,
          runtime: _chatRuntime,
          workflows: _workflows,
          openWorkflowChat: _openReplyTask,
          diarySharing: (agentId) => _diarySharingFor(entry, agentId),
        );
      case OxSubRouteId.agentToday:
        final agentId = entry.targetId ?? widget.providers.currentAgentId;
        return AgentTodayPage(
          providers: widget.providers,
          agentId: agentId,
          workflows: _workflows,
          openChat: _openReplyTask,
          diarySharing: _diarySharingFor(entry, agentId),
        );
      case OxSubRouteId.groupChat:
        final id = entry.targetId;
        return id != null
          ? OxGroupChatPage(
              key: ValueKey(entry),
              controller: _groupChats,
              groupId: id,
              openArchive: (groupId) => widget.router.pushSubRoute(
                OxSubRouteId.legacyGroupHistory, targetId: groupId,
              ),
            )
          : OxGroupChatListPage(
              controller: _groupChats,
              onOpen: (groupId) => widget.router.pushSubRoute(
                OxSubRouteId.groupChat, targetId: groupId,
              ),
            );
      case OxSubRouteId.legacyGroupHistory:
        return LegacyGroupHistoryPage(
          key: ValueKey(entry),
          providers: widget.providers,
          history: _searchHistory[entry] ??= PageStorageBucket(),
          groupId: entry.targetId,
          initialQuery: entry.params['query'] ?? '',
          onContinueGroup: (context, group) async {
            _groupChats.refresh();
            if (_groupChats.loadingError case final error?) {
              OxToast.show(context, error);
              return;
            }
            final current = _groupChats.store.byId(group.id) ??
                await showOxGroupEditor(context, _groupChats, legacy: group);
            if (context.mounted && current != null) {
              widget.router.pushSubRoute(OxSubRouteId.groupChat, targetId: current.id);
            }
          },
          onOpenGroup: (id, query) => widget.router.pushSubRoute(
            OxSubRouteId.legacyGroupHistory,
            targetId: id,
            params: {if (query.isNotEmpty) 'query': query},
          ),
        );
      case OxSubRouteId.agentPersona:
        return PersonaEditorPage(
          providers: widget.providers,
          sourceAvailable: _chatRuntime.memorySourceAvailable,
        );
      case OxSubRouteId.agentQuiz:
      case OxSubRouteId.assessments:
        return OxAssessmentPage(
          store: widget.providers.assessmentStore,
          providers: widget.providers,
        );
      case OxSubRouteId.agentStats:
        return AgentStatsPage(
          providers: widget.providers,
          runtime: _chatRuntime,
        );
      case OxSubRouteId.lifeCollection:
        return CollectionPage(providers: widget.providers);
      case OxSubRouteId.appearanceHub:
      case OxSubRouteId.appearanceCenter:
        return AppearanceCenterPage(
          themeController: widget.providers.themeController,
          providers: widget.providers,
          initialFontScale: widget.providers.themeFontScale,
          preferredRefreshRate: widget.providers.preferredRefreshRate,
          onMotionChanged: widget.providers.updateMotion,
          onRefreshRateChanged: (hz) async {
            final applied = await OxDisplayService.setPreferredRefreshRate(hz);
            if (mounted && applied) widget.providers.setPreferredRefreshRate(hz);
          },
          onConfigCommitted: widget.providers.applySkinWallpaper,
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
        return PermissionsPage(
          providers: widget.providers,
          onOpenPhoneDisplay: () => widget.router.pushSubRoute(
            OxSubRouteId.phoneDisplay,
          ),
        );
      case OxSubRouteId.phoneDisplay:
        return buildPhoneDisplayPage();
      case OxSubRouteId.credentials:
        return CredentialsPage(providers: widget.providers);
      case OxSubRouteId.dangerZone:
        return DangerZonePage(runtime: _chatRuntime);
      case OxSubRouteId.crossPlatform:
        if (entry.params['view'] == 'remoteChats') {
          return OxPageScaffold(
            title: '远程会话',
            children: [
              OxRemoteConversations(
                runtime: _chatRuntime,
                providers: widget.providers,
                onOpen: _showReplyTask,
                onOpenSession: _selectChatSession,
              ),
            ],
          );
        }
        if (entry.params['v4'] == 'devices') {
          return OxV4DevicesPage(
            key: _devicesPageKey,
            providers: widget.providers,
            terminalController: _terminalController,
            discovery: OxDeviceDiscoveryService(),
            initialPairMode: entry.params['mode'] == 'pair',
            initialPairEndpoint: entry.params['pairEndpoint'],
            onOpenRemoteChats: () => widget.router.pushSubRoute(
              OxSubRouteId.crossPlatform,
              targetId: 'remote-sessions',
              returnToResults: true,
              params: const {'view': 'remoteChats'},
            ),
            onPairModeChanged: (inPair) {
              if (mounted && _devicesInPairMode != inPair) {
                setState(() => _devicesInPairMode = inPair);
              }
            },
          );
        }
        return CrossPlatformPage(
          providers: widget.providers,
          chatRuntime: _chatRuntime,
          onOpenConversation: _showReplyTask,
          onOpenSession: _selectChatSession,
          discovery: OxDeviceDiscoveryService(),
          desktopSearchShortcut: _desktopSearchShortcut,
        );
      case OxSubRouteId.diagnostics:
        return DiagnosticsPage(
          providers: widget.providers,
          onOpenDeepLink: widget.router.openDeepLink,
        );
      case OxSubRouteId.mcpServers:
        return McpServersPage(providers: widget.providers);
      case OxSubRouteId.skillsManage:
        return SkillsManagePage(providers: widget.providers);
      case OxSubRouteId.about:
        return const AboutPage();
      case OxSubRouteId.guide:
        return OxTutorialPage(
          openSettings: (route) => widget.router.pushSubRoute(
            route,
            params: route == OxSubRouteId.crossPlatform
                ? const {'v4': 'devices'}
                : const {},
          ),
        );
      case OxSubRouteId.agentTemplate:
        return AgentTemplatePage(providers: widget.providers);
      case OxSubRouteId.appearanceThemeEditor:
        return ThemeEditorPage(providers: widget.providers);
      case OxSubRouteId.appearanceWallpaper:
        return WallpaperPage(providers: widget.providers);
      case OxSubRouteId.appearanceFont:
        return FontSettingsPage(providers: widget.providers);
      case OxSubRouteId.appearanceMotion:
        return MotionSettingsPage(providers: widget.providers);
      case OxSubRouteId.automationRules:
        if (_workflows case final workflows?) {
          return AutomationRulesPage(runtime: workflows, openChat: _openReplyTask);
        }
        return OxPageScaffold(title: '自动化规则', children: [
          Text(_workflowOpenError ?? '工作流存储尚未就绪。'),
          OxButton(label:'重试', onPressed:()=>setState(_openWorkflows)),
        ]);
      case OxSubRouteId.externalConnections:
        return ExternalConnectionsPage(providers: widget.providers);
      case OxSubRouteId.networkProxy:
        return NetworkProxyPage(providers: widget.providers);
      case OxSubRouteId.terminal:
        return TerminalSessionPage(
          providers: widget.providers,
          controller: _terminalController,
          navigationOverlayVisible: _navOverlayVisible,
          v4ShellMode: true,
          onReturnToOriginCard:
              _isTerminalFromToolCard ? _returnFromToolTerminal : null,
        );
      case OxSubRouteId.terminalSettings:
        return TerminalSettingsPage(
          providers: widget.providers,
          controller: _terminalController,
          onOpenHistory: () => widget.router.pushSubRoute(OxSubRouteId.terminalHistory, returnToResults: true),
        );
      case OxSubRouteId.terminalHistory:
        return TerminalHistoryPage(
          providers: widget.providers,
          controller: _terminalController,
          onShareScreen: _shareTerminalScreen,
        );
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
      case OxSubRouteId.notifications:
        return NotificationsPage(
          providers: widget.providers,
          onOpenTask: _openReplyTask,
          canOpenTask: (task) => _chatRuntime.notificationMessage(task) != null,
        );
      case OxSubRouteId.systemAssistant:
        return SystemAssistantPage(
          key: ValueKey(entry),
          providers: widget.providers,
          chat: _chatRuntime,
          initialSection: OxSearchSetting.assistantSectionOf(entry.params),
          draftInbox: _incomingShares,
        );
      case OxSubRouteId.search:
        final origin = identical(_searchExpansion?.$1, entry)
            ? _searchExpansion?.$2
            : null;
        final focusOnOpen = identical(_searchKeyboardEntry, entry);
        void exit() {
          if (identical(widget.router.activeSubEntry, entry)) {
            unawaited(_popFromShellGuarded());
          }
        }

        if (entry.params['conversation'] case final session?) {
          return ChatFindPage(
            key: ValueKey(entry),
            runtime: _chatRuntime,
            session: session,
            initialQuery: _chatRuntime.conversationSearchQuery(session),
            authorOf: (message) =>
                _chatPageKey.currentState?.conversationSearchAuthor(message) ??
                message.sourceAuthorLabel ?? '',
            onQuery: (query) {
              if (identical(widget.router.activeSubEntry, entry)) {
                _chatRuntime.updateConversationSearchQuery(session, query);
              }
            },
            origin: origin,
            transition: origin == null ? null : _subRouteCtrl,
            focusOnOpen: focusOnOpen,
            autofocusBlocked: _navOverlayVisible,
            onExit: exit,
            onOpenResult: (messageId, query) {
              if (!identical(widget.router.activeSubEntry, entry) ||
                  _chatRuntime.activeSessionId != session) {
                return;
              }
              _openChatResult(
                (
                  agentId: _chatRuntime.activeSession.agentId,
                  sessionId: session,
                  messageId: messageId,
                  query: query,
                ),
                originRoute: OxSubRouteId.search,
                returnLabel: '搜索结果',
              );
            },
          );
        }
        return SearchPage(
          key: ValueKey((entry, widget.providers.currentAgentId)),
          history: _searchHistory[entry] ??= PageStorageBucket(),
          inputResume: _searchInputResume[entry],
          providers: widget.providers,
          runtime: _chatRuntime,
          origin: origin,
          transition: origin == null ? null : _subRouteCtrl,
          focusOnOpen: focusOnOpen,
          autofocusBlocked: _navOverlayVisible,
          onExit: exit,
          onNavigateHit: (hit) {
            if (!identical(widget.router.activeSubEntry, entry)) return;
            switch (hit.scope) {
              case SearchScope.session:
                _openChatResult(
                  (
                    agentId: hit.agentId,
                    sessionId: hit.sessionId,
                    messageId: hit.messageId,
                    query: hit.query,
                  ),
                  originRoute: OxSubRouteId.search,
                  returnLabel: '搜索结果',
                );
              case SearchScope.agent:
                if (widget.providers.activeAgentById(hit.agentId) != null) {
                  FocusManager.instance.primaryFocus?.unfocus();
                  widget.router.pushSubRoute(
                    OxSubRouteId.agentDetail,
                    targetId: hit.agentId,
                    returnToResults: true,
                  );
                }
              case SearchScope.memory:
                final record = hit.memory;
                if (record != null) _openMemorySource(record, query: hit.query, fromResults: true);
              case SearchScope.file:
                final file = hit.workspace;
                if (file != null) {
                  final agent = widget.providers.currentAgentId;
                  FocusManager.instance.primaryFocus?.unfocus();
                  unawaited(
                    Navigator.of(context)
                        .push<void>(
                          MaterialPageRoute(
                            builder: (_) => WorkspacePage(
                              providers: widget.providers,
                              searchHit: file,
                              agentId: file.file.ownerId.isEmpty
                                  ? null
                                  : file.file.ownerId,
                            ),
                          ),
                        )
                        .then((_) => _resumeGlobalSearchInput(entry, agent)),
                  );
                } else if (hit.deskNoteId case final id?) {
                  final agent = widget.providers.currentAgentId;
                  FocusManager.instance.primaryFocus?.unfocus();
                  unawaited(showOxDeskNoteEditor(context, widget.providers, id).then((_) {
                    if (!mounted || !identical(widget.router.activeSubEntry, entry)) return;
                    setState(() {});
                    _resumeGlobalSearchInput(entry, agent);
                  }));
                } else {
                  widget.router.switchTab(OxMainTab.life);
                  widget.router.popToRootOfTab();
                }
              case SearchScope.tool:
                if (hit.tool case final tool?) {
                  FocusManager.instance.primaryFocus?.unfocus();
                  widget.router.pushSubRoute(
                    OxSubRouteId.toolSettings,
                    targetId: tool.name,
                    params: {
                      'source': tool.source.name,
                      if (tool.server.isNotEmpty) 'server': tool.server,
                      if (tool.remoteName.isNotEmpty) 'remoteName': tool.remoteName,
                    },
                    returnToResults: true,
                  );
                }
              case SearchScope.settings:
                final setting = hit.setting;
                final route = setting?.route;
                if (setting == OxSearchSetting.startup) {
                  unawaited(_openStartupRootSheet(context));
                } else if (setting == OxSearchSetting.doubleBackToExit) {
                  widget.router.pop();
                  widget.router.switchTab(OxMainTab.settings);
                } else if (setting != null && route != null) {
                  if (setting.isAssistantSection) {
                    FocusManager.instance.primaryFocus?.unfocus();
                  }
                  widget.router.pushSubRoute(
                    route,
                    params: setting.routeParams,
                    returnToResults: true,
                  );
                }
              case SearchScope.all:
                widget.router.pop();
            }
          },
        );
      case OxSubRouteId.lifeHub:
        return LifeHubPage(providers: widget.providers);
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

  Future<void> _pickDefaultReplyMode(BuildContext context) async {
    final providers = widget.providers;
    final next = await showOxSearchPicker(
      context,
      title: '默认切句',
      choices: {for (final mode in OxReplyMode.values) mode.name: mode.label},
      selectedId: providers.replyMode.name,
      searchHint: null,
      emptyLabel: '没有可选方式',
      showIdentifiers: false,
    );
    if (next != null && mounted) {
      providers.updateReplyMode(OxReplyMode.fromName(next));
    }
  }

  Future<void> _openStartupRootSheet(BuildContext context) async {
    final current = widget.providers.defaultStartupRoot;
    final options = [
      for (final dest in OxV4NavDestination.values)
        (key: dest.startupKey, label: dest.label),
      if (current == 'memory' || current == 'workspace')
        (key: current, label: OxV4NavDestination.labelForStartupKey(current)),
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
              showDivider: i < options.length - 1,
              trailing: current == options[i].key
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

}

class _SourcePageClip extends CustomClipper<Rect> {
  const _SourcePageClip(this.visibleWidth);

  final double visibleWidth;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width * visibleWidth, size.height);

  @override
  bool shouldReclip(_SourcePageClip oldClipper) =>
      oldClipper.visibleWidth != visibleWidth;
}
