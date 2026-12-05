import 'dart:async' show Completer, Timer, unawaited;
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, listEquals, setEquals, TargetPlatform, Uint8List;
import 'package:flutter/rendering.dart'
    show FlexParentData, RenderAbstractViewport, ScrollDirection;
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter/services.dart';
import 'package:orionekox/features/providers/provider_web_settings.dart';
import 'package:orionekox/features/agent/agent_sampling_fields.dart';
import 'package:orionekox/features/chat/widgets/first_request_parameters.dart';
import 'package:orionekox/features/chat/widgets/ox_attachment_name.dart';
import 'package:orionekox/features/chat/widgets/first_request_memory.dart';
import 'package:orionekox/features/chat/widgets/first_request_profile.dart';
import 'package:orionekox/features/chat/widgets/sent_prompt_preview_sheet.dart';
import 'package:orionekox/features/agent/character_book_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_contrast_audit.dart';
import 'package:orionekox/core/design_tokens/ox_skin_projection.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/attachments/ox_music_invitation.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/core/services/ox_file_picker_service.dart';
import 'package:orionekox/core/services/ox_notification_sync_service.dart';
import 'package:orionekox/core/services/attachments/ox_attachment_bytes.dart';
import 'package:orionekox/core/services/attachments/ox_clipboard_image.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_documents.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_store.dart';
import 'package:orionekox/core/services/harness/harness_digest.dart';
import 'package:orionekox/core/services/harness/harness_types.dart' show OxHarnessException;
import 'package:orionekox/core/services/tools/ox_agent_activity_tool.dart';
import 'package:orionekox/core/services/tools/ox_chat_effect_tool.dart';
import 'package:orionekox/core/services/tools/ox_workspace_publish.dart';
import 'package:orionekox/core/widgets/ox_approval_panel.dart';
import 'package:orionekox/core/widgets/ox_batch_selection_bar.dart';
import 'package:orionekox/core/widgets/ox_keyboard_action.dart';
import 'package:orionekox/features/chat/incoming_share_sheet.dart';
import 'package:orionekox/features/settings/user_profile_sheet.dart';
import 'package:orionekox/core/widgets/ox_text_passage.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_search_field.dart';
import 'package:orionekox/core/widgets/ox_toolbar_surface.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/core/services/memory/ox_core_memory.dart';
import 'package:orionekox/features/agent/character_card_greetings_sheet.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:orionekox/features/chat/ox_chat_optical_metrics.dart';
import 'package:orionekox/features/chat/chat_export_sheet.dart';
import 'package:orionekox/features/chat/chat_find_page.dart';
import 'package:orionekox/features/chat/widgets/chat_rename_dialog.dart';
import 'package:orionekox/features/cross_platform/terminal_reconnect_sheet.dart';
import 'package:orionekox/features/chat/widgets/ox_chat_attachment_preview.dart';
import 'package:orionekox/features/chat/widgets/ox_chat_effect_layer.dart';
import 'package:orionekox/features/chat/widgets/ox_chat_reaction_picker.dart';
import 'package:orionekox/features/chat/widgets/ox_chat_search_match.dart';
import 'package:orionekox/features/chat/widgets/ox_chat_turn_status.dart';
import 'package:orionekox/features/chat/widgets/ox_image_generation.dart';
import 'package:orionekox/features/chat/widgets/ox_live_markdown.dart';
import 'package:orionekox/features/chat/widgets/ox_music_invitation_card.dart';
import 'package:orionekox/features/chat/widgets/ox_music_playback_panel.dart';
import 'package:orionekox/features/chat/widgets/ox_plan_ask_card.dart';
import 'package:orionekox/features/chat/widgets/ox_plan_block.dart';
import 'package:orionekox/features/chat/widgets/ox_reply_selection.dart';
import 'package:orionekox/features/chat/widgets/ox_lunar_horizon_watermark.dart';
import 'package:orionekox/features/chat/widgets/ox_thinking_card.dart';
import 'package:orionekox/features/chat/widgets/ox_scheduled_reply.dart';
import 'package:orionekox/features/chat/widgets/ox_tool_call_card.dart';
import 'package:orionekox/features/chat/widgets/ox_user_question_card.dart';
import 'package:orionekox/features/integrations/mcp_connection_card.dart';
import 'package:orionekox/features/integrations/mcp_elicitation_sheet.dart';
import 'package:orionekox/features/integrations/authorization_card.dart';
import 'package:orionekox/features/agent_accounts/agent_accounts_page.dart';
import 'package:orionekox/core/services/ox_mcp_elicitation.dart';
import 'package:orionekox/core/services/tools/ox_credential_request_tool.dart';
import 'package:orionekox/features/integrations/mcp_connection_sheet.dart';
import 'package:orionekox/features/memory/memory_editor_sheet.dart';
import 'package:orionekox/features/settings/harness_connection_page.dart';
import 'package:orionekox/features/workspace/workspace_page.dart';
import 'package:ox_chat/ox_chat.dart';
import 'package:ox_glass/ox_glass.dart'
    show OxPaperNoiseOverlay, OxRefractiveBackdrop, OxGlassScope;

enum _ChatConnectionSetup { provider, localHarness }

/// 上下文水位：只有已知窗口且占用达 75% 才提示，平时不出现、不占位。
({int tokens, int budget, double ratio})? contextPressureOf(
  int tokens,
  int? budget,
) {
  if (budget == null || budget <= 0 || tokens <= 0) return null;
  final ratio = tokens / budget;
  if (ratio < 0.75) return null;
  return (tokens: tokens, budget: budget, ratio: ratio);
}

class ChatWorkbenchPage extends StatefulWidget {
  const ChatWorkbenchPage({
    super.key,
    required this.providers,
    this.runtime,
    this.attachmentTrayOpen,
    this.desktopContinuation,
    this.filePicker,
    this.openWebLink,
    this.onOpenProviders,
    this.onOpenContextGov,
    this.onOpenToolChain,
    this.onOpenSessionSettings,
    this.onOpenAgentProfile,
    this.onOpenConversationSearch,
    this.onOpenQuotedMessage,
    this.onOpenTerminalFromToolCard,
    this.followUpDetailsAction,
    this.toolCardOriginMessageId,
    this.onOpenDevices,
    this.onPairDevice,
    this.showTopBar = true,
    this.buildNavigation,
    this.navigationActivityChanges,
    this.navigationLeadingWidth = 104,
    this.navigationMinLeadingWidth = 44,
    this.chatVisible = true,
    this.focusInputEpoch = 0,
  });

  final OxAppProviders providers;
  final OxChatRuntimeController? runtime;

  /// 聊天页与壳层共用的托盘可见状态，用于处理系统返回。
  final ValueNotifier<bool>? attachmentTrayOpen;

  final Widget? desktopContinuation;
  final OxFilePickerService? filePicker;
  final Future<bool> Function(Uri)? openWebLink;
  final VoidCallback? onOpenProviders;
  final VoidCallback? onOpenContextGov;
  final void Function(String messageId, String sessionId)? onOpenToolChain;
  final VoidCallback? onOpenSessionSettings;
  final ValueChanged<String>? onOpenAgentProfile;
  final ValueChanged<OxSearchOrigin?>? onOpenConversationSearch;
  final ValueChanged<String>? onOpenQuotedMessage;
  final void Function(String messageId, String sessionId)?
      onOpenTerminalFromToolCard;
  final VoidCallback? Function(String ruleId, OxChatTaskRef origin)?
  followUpDetailsAction;
  final String? toolCardOriginMessageId;
  final VoidCallback? onOpenDevices;
  final ValueChanged<String>? onPairDevice;
  final bool showTopBar;
  final ({
    bool hasActivity,
    Widget Function({required double leadingWidth, required double titleWidth})
    build,
  }) Function(BuildContext context, {required double width})? buildNavigation;
  final Listenable? navigationActivityChanges;
  final double navigationLeadingWidth;
  final double navigationMinLeadingWidth;
  final bool chatVisible;
  final int focusInputEpoch;

  static const navigationHeight = 54.0;

  @override
  State<ChatWorkbenchPage> createState() => ChatWorkbenchPageState();
}

class _ChatRowKey extends ValueKey<String> {
  const _ChatRowKey(super.value, this.index);

  final int index;
}

class _ChatScrollHeading {
  const _ChatScrollHeading({
    required this.title,
    required this.left,
    required this.width,
    required this.height,
    required this.style,
    required this.iconColor,
  });

  final String title;
  final double left;
  final double width;
  final double height;
  final TextStyle style;
  final Color iconColor;
}

enum _ChatScrollMode { following, reading, returning }

class _LatestReplyScrollActivity extends ScrollActivity {
  _LatestReplyScrollActivity(
    ScrollPositionWithSingleContext position,
    this._spring, {
    required this.canContinue,
  }) : _target = position.maxScrollExtent,
       super(position) {
    _simulation = _springTo(position, _target);
    _ticker = position.context.vsync.createTicker(_tick);
  }

  final bool Function() canContinue;
  final SpringDescription _spring;
  final _completion = Completer<bool>();
  late final Ticker _ticker;
  late ScrollSpringSimulation _simulation;
  double _target;
  double _seconds = 0;
  double _velocity = 0;
  Duration _lastTick = Duration.zero;
  bool _arrived = false;

  Future<bool> get done => _completion.future;
  void start() => _ticker.start();

  @override
  bool get shouldIgnorePointer => true;

  @override
  bool get isScrolling => true;

  @override
  double get velocity => _velocity;

  ScrollSpringSimulation _springTo(ScrollPosition position, double target) =>
      ScrollSpringSimulation(
        _spring,
        position.pixels,
        target,
        _velocity,
        tolerance: position.physics.toleranceFor(position),
      );

  void _tick(Duration elapsed) {
    if (!canContinue()) {
      delegate.goIdle();
      return;
    }
    final position = delegate as ScrollPositionWithSingleContext;
    final target = position.maxScrollExtent;
    if (target != _target) {
      // 新内容改变末尾位置时，以当前位移和速度延续滚动。
      _simulation = _springTo(position, target);
      _target = target;
      _seconds = 0;
    }
    _seconds += (elapsed - _lastTick).inMicroseconds / 1000000;
    _lastTick = elapsed;
    final next = _simulation.x(_seconds).clamp(position.minScrollExtent, target);
    _velocity = _simulation.dx(_seconds);
    if (delegate.setPixels(next) != 0) {
      delegate.goIdle();
    } else if (next == target) {
      _arrived = true;
      delegate.goIdle();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _completion.complete(_arrived);
    super.dispose();
  }
}

class _LatestReplyScrollPhysics extends ScrollPhysics {
  const _LatestReplyScrollPhysics({
    required this.followsLatest,
    required this.readingCorrection,
    super.parent,
  });

  final bool Function() followsLatest;
  final double Function() readingCorrection;

  @override
  _LatestReplyScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      _LatestReplyScrollPhysics(
        followsLatest: followsLatest,
        readingCorrection: readingCorrection,
        parent: buildParent(ancestor),
      );

  @override
  double adjustPositionForNewDimensions({
    required ScrollMetrics oldPosition,
    required ScrollMetrics newPosition,
    required bool isScrolling,
    required double velocity,
  }) {
    if (!isScrolling &&
        oldPosition.viewportDimension == newPosition.viewportDimension) {
      final delta = readingCorrection();
      if (delta != 0) {
        return (newPosition.pixels + delta).clamp(
          newPosition.minScrollExtent,
          newPosition.maxScrollExtent,
        );
      }
    }
    if (!isScrolling &&
        oldPosition.extentAfter <= 0.5 &&
        !oldPosition.outOfRange &&
        newPosition.maxScrollExtent.isFinite &&
        followsLatest()) {
      return newPosition.maxScrollExtent;
    }
    return super.adjustPositionForNewDimensions(
      oldPosition: oldPosition,
      newPosition: newPosition,
      isScrolling: isScrolling,
      velocity: velocity,
    );
  }
}

typedef _PickedAttachmentBatch = ({
  OxChatAttachment? replace,
  OxFilePickerService picker,
  List<OxChatAttachment> attachments,
});

typedef _DraftItemsLayout = ({
  OxChatSessionMeta owner,
  int selection,
  OxThemeTokens theme,
  TextScaler textScaler,
  double pixelRatio,
  double width,
  bool compact,
});

class ChatWorkbenchPageState extends State<ChatWorkbenchPage>
    with WidgetsBindingObserver {
  static const _latestTolerance = 0.5;
  static const _composerSidePadding = 6.0;
  static const _composerVerticalPadding = 5.0;
  static const _attachmentControlSize = 44.0;
  static const _attachmentControlDiameter = 36.0;
  static const _attachmentPanelBorderWidth = 0.9;
  static const _attachmentPanelHorizontal = 14 + _attachmentPanelBorderWidth;
  static const _attachmentPanelVertical = 18 + _attachmentPanelBorderWidth;
  static const _attachmentPanelBottom = 14.0;
  static const _attachmentColumnGap = 10.0;
  static const _attachmentRowGap = 12.0;
  late final OxChatRuntimeController _runtime;
  late final bool _ownsRuntime;
  final ScrollController _scrollCtrl = ScrollController(keepScrollOffset: false);
  final _laidOutScrollOffset = ValueNotifier(0.0);
  final FocusNode _inputFocusNode = FocusNode();
  final GlobalKey _composerLayoutKey = GlobalKey();
  final GlobalKey _attachmentTrayLayoutKey = GlobalKey();
  late final TextEditingController _inputCtrl;
  bool _showCompositionSendHint = false;
  String? _countedDraft;
  int _visibleDraftLength = 0;

  int _countDraft(String text) {
    if (_countedDraft != text) {
      _countedDraft = text;
      _visibleDraftLength = text.trim().characters.length;
    }
    return _visibleDraftLength;
  }

  late final VoidCallback _detachChatEffects;
  late final AppLifecycleListener _chatEffectLifecycle;
  ModalRoute<dynamic>? _chatEffectRoute;
  OxMotionConfig _chatEffectMotion = const OxMotionConfig();
  int _chatEffectViewRevision = 0;
  ({OxChatEffect effect, Duration duration, int selection, String agent})? _activeChatEffect;
  final Set<String> _expandedThinking = <String>{};
  final Set<String> _expandedToolCards = <String>{};
  final Set<String> _initialMessageIds = <String>{};

  /// 归档会话触顶分页：一次只取一页，滚回顶部再取。
  bool _loadingOlderHistory = false;

  /// 超长回复折叠阈值（字符）与已展开的回复。
  static const int _longReplyThreshold = 1800;
  final Set<String> _expandedLongReplies = <String>{};

  void _onScrollForOlderHistory() {
    if (!mounted || _loadingOlderHistory) return;
    final position = _scrollCtrl.positions.singleOrNull;
    if (position == null || !position.hasContentDimensions) return;
    if (position.pixels > 160) return;
    _loadOlderHistory();
  }

  /// 把更早一页接到热窗前，并保持当前阅读位置不跳动。
  void _loadOlderHistory() {
    if (_loadingOlderHistory || !mounted) return;
    final session = _runtime.activeSessionId;
    if (!_runtime.hasOlderHistory(session)) return;
    final position = _scrollCtrl.positions.singleOrNull;
    final beforeExtent = position?.hasContentDimensions == true
        ? position!.maxScrollExtent
        : null;
    final beforePixels = position?.pixels ?? 0;
    _loadingOlderHistory = true;
    final loaded = _runtime.loadOlderHistory(session);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _loadingOlderHistory = false;
      final current = _scrollCtrl.positions.singleOrNull;
      if (loaded == 0 || current == null || !current.hasContentDimensions) {
        return;
      }
      if (beforeExtent != null && _runtime.activeSessionId == session) {
        final grown = current.maxScrollExtent - beforeExtent;
        if (grown > 0.5) {
          current.jumpTo(
            (beforePixels + grown).clamp(
              current.minScrollExtent,
              current.maxScrollExtent,
            ),
          );
        }
      }
      if (_runtime.hasOlderHistory(session) && current.pixels <= 0.5) {
        _onScrollForOlderHistory();
      }
    });
  }
  bool _composerFocused = false;
  final _composerControls = ValueNotifier<int>(0);
  late final _editorChanges = Listenable.merge([_composerControls, _inputCtrl]);
  OxChatSessionMeta? _attachmentPickOwner;
  final _failedAttachmentBatches = <OxChatSessionMeta, _PickedAttachmentBatch>{};
  ({String message, VoidCallback retry, OxChatAttachment? replace})? _attachmentError;
  Map<OxChatAttachment, String> _invalidDraftFiles = {};
  int _draftFileCheck = 0;
  int _pasteEpoch = 0;
  bool _standaloneTrayOpen = false;
  int _trayRevision = 0;
  double _trayHeight = 0;
  bool _replacingKeyboard = false;
  bool _resumeKeyboardAfterTray = false;
  ({FocusNode node, int sessionRevision})? _attachmentTrayReturnFocus;
  Timer? _keyboardHandoff;
  double _heldTrayHeight = 0;
  double _observedKeyboardInset = 0;
  ({String session, int selection, int tray})? _keyboardAfterPicker;
  _ChatScrollMode _scrollMode = _ChatScrollMode.following;
  bool _scrollFollowScheduled = false;
  ({OxChatMessage message, BuildContext context})? _latestReplyBody;
  ({RenderBox box, double top})? _readingBody;
  bool _composerMeasurementScheduled = false;
  double _composerExtent = 78.0;
  int _scrollReturnEpoch = 0;
  String? _lastLiveSessionId;
  String _boundSessionId = '';
  final _draftInvitationChanges = ValueNotifier<List<OxMusicInvitation>>(
    const [],
  );
  List<OxMusicInvitation> get _draftInvitations => _draftInvitationChanges.value;
  ({
    _DraftItemsLayout layout,
    List<OxChatAttachment> attachments,
    List<OxMusicInvitation> invitations,
    OxThemeTokens tokens,
    Widget child,
  })? _draftItemsCache;
  String? _assistantInputSession;
  int _lastRevealEpoch = 0;
  int? _positionedSearchMatchEpoch;
  int _readingViewportRevision = 0;
  EdgeInsets _lastMessageListPadding = EdgeInsets.zero;
  double? _pendingBranchAnchorTop;
  static final _settledMessageChanges = Listenable.merge(const []);
  ({String session, String message, int index})? _searchAnchor;
  ({
    String messageId,
    String sessionId,
    String agentId,
    double pixels,
    int revealEpoch,
    double alignment,
    double? viewportOffset,
    BuildContext? card,
    bool wasFollowing,
  })? _toolCardOrigin;
  OxChatQuotePreview? get _pendingQuote => _runtime.currentQuote;
  bool get _readingHistory => _scrollMode == _ChatScrollMode.reading;

  bool get _attachmentTrayOpen =>
      widget.attachmentTrayOpen?.value ?? _standaloneTrayOpen;

  set _attachmentTrayOpen(bool open) {
    if (open == _attachmentTrayOpen) return;
    final tray = widget.attachmentTrayOpen;
    if (tray == null) {
      _standaloneTrayOpen = open;
      _handleTrayChange();
    } else {
      tray.value = open;
    }
  }

  bool get _requestInFlight =>
      _runtime.preparingSendSession != null ||
      _runtime.phase == OxStreamPhase.streaming ||
      _runtime.phase == OxStreamPhase.reconnecting;

  bool get _canSendComposer =>
      !_requestInFlight &&
      !_pickingThisSession &&
      !_runtime.isCompacting &&
      _assistantInputBlockReason == null &&
      !_runtime.hasParkedTerminalReply &&
      (_inputCtrl.text.trim().isNotEmpty ||
          _draftInvitations.isNotEmpty ||
          _runtime.pendingAttachments.isNotEmpty) &&
      (_invalidDraftFiles.isEmpty ||
          !_runtime.pendingAttachments.any(_invalidDraftFiles.containsKey)) &&
      _runtime.pendingApiAttachmentIssues.isEmpty;

  bool get _composerIsComposing {
    final editing = _inputCtrl.value;
    return editing.isComposingRangeValid && !editing.composing.isCollapsed;
  }

  String? get _sendShortcut => switch (defaultTargetPlatform) {
    TargetPlatform.linux || TargetPlatform.windows => 'Ctrl+Enter',
    TargetPlatform.macOS => '⌘+Enter',
    _ => null,
  };

  bool get _streamingThisSession =>
      _requestInFlight &&
      _runtime.streamingSessionId == _runtime.activeSessionId;

  bool get _preparingThisSession =>
      _runtime.preparingSendSession == _runtime.activeSessionId;

  bool get _pickingThisSession =>
      identical(_attachmentPickOwner, _runtime.activeSession);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ownsRuntime = widget.runtime == null;
    _runtime = widget.runtime ??
        OxChatRuntimeController(
          appProviders: widget.providers,
          persistence: widget.providers.persistence,
          seedInitialDemo: false,
        );
    _boundSessionId = _runtime.activeSessionId;
    _checkRestoredAttachments();
    _lastRevealEpoch = _runtime.messageRevealEpoch;
    _initialMessageIds.addAll(_runtime.messages.map((m) => m.id));
    _inputCtrl = TextEditingController()..addListener(_onComposerEditingChanged);
    refreshSharedDraft(_boundSessionId);
    _runtime.addListener(_onRuntimeTick);
    _scrollCtrl.addListener(_onScrollForOlderHistory);
    _runtime.layoutChanges.addListener(_rememberVisibleReplyBody);
    _detachChatEffects = _runtime.attachChatEffectViewport(_captureChatEffect);
    _chatEffectLifecycle = AppLifecycleListener(onStateChange: (state) {
      if (!mounted) return;
      if (state == AppLifecycleState.resumed) {
        _checkRestoredAttachments();
        _restoreKeyboardAfterPicker();
      } else {
        setState(_clearChatEffect);
      }
    });
    widget.attachmentTrayOpen?.addListener(_handleTrayChange);
    _inputFocusNode.addListener(_handleFocusChange);
    _scheduleComposerMeasurement();
    if (_runtime.messages.isNotEmpty) _scheduleFollowLatest();
  }

  /// 记录可见消息及其在视口中的纵坐标。跨会话后惰性列表的总高度可能重新估算。
  ({String id, int index, double top})? _readingRow(
    ScrollPosition position, {
    String? messageId,
  }) {
    final messages = _runtime.messages;
    ({String id, int index, double top})? row;
    void inspect(Element element) {
      final key = element.widget.key;
      if (key is! _ChatRowKey) {
        element.visitChildElements(inspect);
        return;
      }
      final box = element.findRenderObject();
      if ((messageId != null && key.value != messageId) ||
          key.index >= messages.length ||
          messages[key.index].id != key.value ||
          box is! RenderBox || !box.hasSize) {
        return;
      }
      final viewport = RenderAbstractViewport.maybeOf(box);
      if (viewport == null) return;
      final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
      if (messageId == null &&
          (top + box.size.height <= 0 || top >= position.viewportDimension)) {
        return;
      }
      if (row == null || top.abs() < row!.top.abs()) {
        row = (id: key.value, index: key.index, top: top);
      }
    }

    position.context.notificationContext?.visitChildElements(inspect);
    return row;
  }

  VoidCallback? rememberReadingPosition() {
    if (!_scrollCtrl.hasClients) return null;
    final position = _scrollCtrl.position;
    if (!position.hasContentDimensions) return null;
    final session = _runtime.activeSessionId;
    final pixels = position.pixels;
    final wasFollowing = _scrollMode == _ChatScrollMode.following;
    final row = wasFollowing ? null : _readingRow(position);
    final previousAnchor = _searchAnchor;
    final highlighted = _runtime.highlightedMessageId;
    final input = _inputCtrl.value;
    return () {
      if (!mounted || _runtime.activeSessionId != session) return;
      final changedSession = _boundSessionId != session;
      final sameViewport = !changedSession &&
          identical(_scrollCtrl.positions.singleOrNull, position) &&
          _searchAnchor == previousAnchor;
      _syncDraftInputOnSessionChange();
      if (changedSession && input.text == _inputCtrl.text) _inputCtrl.value = input;
      final restoreRow = !sameViewport &&
          row != null &&
          _runtime.messages.any((m) => m.id == row.id);
      setState(() {
        _searchAnchor = restoreRow
            ? (session: session, message: row.id, index: row.index)
            : previousAnchor;
        _scrollMode = wasFollowing
            ? _ChatScrollMode.following
            : _ChatScrollMode.reading;
        if (!sameViewport) _readingViewportRevision++;
      });
      _runtime.highlightMessage(highlighted);
      if (wasFollowing) {
        _scheduleFollowLatest();
        return;
      }
      final revision = _readingViewportRevision;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted ||
            _runtime.activeSessionId != session ||
            _readingViewportRevision != revision ||
            !_scrollCtrl.hasClients) {
          return;
        }
        final current = _scrollCtrl.position;
        if (!current.hasContentDimensions) return;
        final anchoredRow = restoreRow
            ? _readingRow(current, messageId: row.id)
            : null;
        final target = anchoredRow == null
            ? pixels
            : current.pixels + anchoredRow.top - row!.top;
        final offset = target.clamp(current.minScrollExtent, current.maxScrollExtent);
        if ((current.pixels - offset).abs() > 0.5) current.jumpTo(offset);
      });
    };
  }

  void _handleTrayChange() {
    if (!_attachmentTrayOpen) _attachmentTrayReturnFocus = null;
    _trayRevision++;
    _composerControls.value++;
  }

  bool get _canPresentChatEffect {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return mounted &&
        widget.chatVisible &&
        !_runtime.multiSelect &&
        _scrollMode == _ChatScrollMode.following &&
        _chatEffectRoute?.isCurrent != false &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed) &&
        !_chatEffectMotion.isReduced &&
        _chatEffectMotion.durationScale.isFinite &&
        _chatEffectMotion.durationScale > 0;
  }

  void _clearChatEffect() {
    _chatEffectViewRevision++;
    _activeChatEffect = null;
  }

  OxChatEffectPresenter? _captureChatEffect() {
    if (!_canPresentChatEffect) return null;
    final revision = _chatEffectViewRevision;
    return (effect) {
      if (revision != _chatEffectViewRevision || !_canPresentChatEffect) {
        return OxChatEffectStatus.skipped;
      }
      final ms = (effect.duration.inMilliseconds * _chatEffectMotion.durationScale)
          .clamp(1, OxChatEffectTool.maxDurationMs)
          .round();
      setState(() => _activeChatEffect = (
        effect: effect,
        duration: Duration(milliseconds: ms),
        selection: _runtime.sessionSelectionRevision,
        agent: _runtime.activeSession.agentId,
      ));
      return OxChatEffectStatus.shown;
    };
  }

  // 在消息重新布局前，记录视口顶部正在阅读的正文。
  void _rememberVisibleReplyBody() {
    _readingBody = null;
    if (!_readingHistory || !widget.chatVisible) return;
    final marker = _latestReplyBody;
    if (marker == null ||
        !marker.context.mounted ||
        !identical(marker.message, _runtime.messages.lastOrNull)) {
      return;
    }
    final position = _scrollCtrl.positions.singleOrNull;
    if (position == null || position.isScrollingNotifier.value) return;
    final box = marker.context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final data = box.parentData;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (data is! FlexParentData || viewport == null) return;
    final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
    if (top <= 0 && top + box.size.height > 0) {
      _readingBody = (box: box, top: data.offset.dy);
    }
  }

  // 视口接受新尺寸时同步补偿上方工具卡的高度变化，本帧的正文即可留在原处。
  double _readingBodyCorrection() {
    final saved = _readingBody;
    if (!_readingHistory || saved == null || !saved.box.attached) return 0;
    final data = saved.box.parentData;
    if (data is! FlexParentData) return 0;
    final top = data.offset.dy;
    _readingBody = (box: saved.box, top: top);
    return top - saved.top;
  }

  void _onRuntimeTick() {
    for (final owner in _failedAttachmentBatches.keys.toList()) {
      if (!_runtime.sessions.contains(owner)) _discardAttachmentBatch(owner);
    }
    final sessionId = _runtime.activeSessionId;
    if (sessionId != _boundSessionId) {
      _attachmentError = null;
      _pasteEpoch++;
      _clearChatEffect();
      _keyboardAfterPicker = null;
    }
    if ((sessionId != _boundSessionId || _runtime.pendingUserQuestion != null) &&
        (_attachmentTrayOpen || _keyboardHandoff != null)) {
      _cancelKeyboardHandoff();
      if (_attachmentTrayOpen) setState(() => _attachmentTrayOpen = false);
    }
    if (_lastRevealEpoch != _runtime.messageRevealEpoch) {
      _lastRevealEpoch = _runtime.messageRevealEpoch;
      final message = _runtime.highlightedMessageId;
      final index = _runtime.messages.indexWhere((row) => row.id == message);
      if (message != null && index >= 0) {
        if (_runtime.messageRevealPreferContext) {
          final preferredTop = _pendingBranchAnchorTop;
          _pendingBranchAnchorTop = null;
          _revealBranchInContext(
            sessionId: sessionId,
            messageId: message,
            index: index,
            preferredTop: preferredTop,
          );
          return;
        }
        _pendingBranchAnchorTop = null;
        setState(() {
          _searchAnchor = (session: sessionId, message: message, index: index);
          _readingViewportRevision++;
          _scrollMode = _ChatScrollMode.reading;
          _initialMessageIds.addAll(_runtime.messages.map((row) => row.id));
        });
        return;
      }
    }
    final live = _streamingThisSession;
    final shouldFollow = live || _lastLiveSessionId == sessionId;
    _lastLiveSessionId = live ? sessionId : null;
    if (shouldFollow) _scheduleFollowLatest();
  }

  ({double top, double bottom})? _rowViewportBounds(
    ScrollPosition position,
    String messageId,
  ) {
    final messages = _runtime.messages;
    ({double top, double bottom})? bounds;
    void inspect(Element element) {
      if (bounds != null) return;
      final key = element.widget.key;
      if (key is! _ChatRowKey) {
        element.visitChildElements(inspect);
        return;
      }
      final box = element.findRenderObject();
      if (key.value != messageId ||
          key.index >= messages.length ||
          messages[key.index].id != key.value ||
          box is! RenderBox ||
          !box.hasSize) {
        return;
      }
      final viewport = RenderAbstractViewport.maybeOf(box);
      if (viewport == null) return;
      final top = box.localToGlobal(Offset.zero, ancestor: viewport).dy;
      bounds = (top: top, bottom: top + box.size.height);
    }

    position.context.notificationContext?.visitChildElements(inspect);
    return bounds;
  }

  void _revealBranchInContext({
    required String sessionId,
    required String messageId,
    required int index,
    required double? preferredTop,
  }) {
    final isTail = index == _runtime.messages.length - 1;
    setState(() {
      _initialMessageIds.addAll(_runtime.messages.map((row) => row.id));
      if (isTail) {
        _searchAnchor = null;
        _scrollMode = _ChatScrollMode.following;
      } else {
        _searchAnchor = (session: sessionId, message: messageId, index: index);
        _readingViewportRevision++;
        _scrollMode = _ChatScrollMode.reading;
      }
    });
    final revision = _readingViewportRevision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          _runtime.activeSessionId != sessionId ||
          !_scrollCtrl.hasClients) {
        return;
      }
      final pos = _scrollCtrl.position;
      if (!pos.hasContentDimensions) return;
      final topPad = _lastMessageListPadding.top;
      final bottomPad = _lastMessageListPadding.bottom;
      final viewportH = pos.viewportDimension;
      if (isTail) {
        if ((pos.pixels - pos.maxScrollExtent).abs() > 0.5) {
          pos.jumpTo(pos.maxScrollExtent);
        }
        final targetBounds = _rowViewportBounds(pos, messageId);
        if (targetBounds != null && targetBounds.top < topPad) {
          final clamped = (pos.pixels + targetBounds.top - topPad).clamp(
            pos.minScrollExtent,
            pos.maxScrollExtent,
          );
          if ((pos.pixels - clamped).abs() > 0.5) pos.jumpTo(clamped);
        }
        return;
      }
      if (_readingViewportRevision != revision) return;
      final targetBounds = _rowViewportBounds(pos, messageId);
      if (targetBounds == null) return;
      final readingHeight = math.max(1.0, viewportH - topPad - bottomPad);
      final targetHeight = targetBounds.bottom - targetBounds.top;
      final double desiredTop;
      if (targetHeight >= readingHeight) {
        desiredTop = topPad;
      } else {
        final maxTop = math.max(topPad, viewportH - bottomPad - 120.0);
        desiredTop = (preferredTop ?? (topPad + 96.0)).clamp(topPad, maxTop);
      }
      var targetPixels = pos.pixels + (targetBounds.top - desiredTop);
      final lastMessage = _runtime.messages.lastOrNull;
      if (lastMessage != null) {
        final lastBounds = _rowViewportBounds(pos, lastMessage.id);
        if (lastBounds != null) {
          final contentBottom = lastBounds.bottom + bottomPad;
          if (contentBottom < viewportH) {
            targetPixels = math.min(
              targetPixels,
              pos.pixels - (viewportH - contentBottom),
            );
          }
        }
      }
      final clamped = targetPixels.clamp(pos.minScrollExtent, pos.maxScrollExtent);
      if ((pos.pixels - clamped).abs() > 0.5) {
        pos.jumpTo(clamped);
      }
    });
  }

  void _scheduleFollowLatest() {
    if (!_canFollowLatest || _scrollFollowScheduled) return;
    _scrollFollowScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollFollowScheduled = false;
      if (!_canFollowLatest ||
          _runtime.activeSessionId != _boundSessionId ||
          !_scrollCtrl.hasClients) {
        return;
      }
      final pos = _scrollCtrl.position;
      if (pos.hasContentDimensions &&
          !pos.isScrollingNotifier.value &&
          pos.extentAfter > _latestTolerance) {
        _scrollCtrl.jumpTo(pos.maxScrollExtent);
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool get _canFollowLatest =>
      mounted &&
      widget.chatVisible &&
      _scrollMode == _ChatScrollMode.following &&
      widget.toolCardOriginMessageId == null;

  void _scheduleComposerMeasurement() {
    if (_composerMeasurementScheduled) return;
    _composerMeasurementScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _composerMeasurementScheduled = false;
      if (!mounted) return;
      final height = _composerLayoutKey.currentContext?.size?.height;
      if (height == null || (height - _composerExtent).abs() < 0.5) return;
      setState(() => _composerExtent = height);
      _scheduleFollowLatest();
    });
  }

  @override
  void didUpdateWidget(covariant ChatWorkbenchPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chatVisible && !widget.chatVisible) {
      _pasteEpoch++;
      _clearChatEffect();
    }
    if (oldWidget.attachmentTrayOpen != widget.attachmentTrayOpen) {
      oldWidget.attachmentTrayOpen?.removeListener(_handleTrayChange);
      _standaloneTrayOpen =
          oldWidget.attachmentTrayOpen?.value ?? _standaloneTrayOpen;
      widget.attachmentTrayOpen?.addListener(_handleTrayChange);
    }
    if (oldWidget.toolCardOriginMessageId != null &&
        widget.toolCardOriginMessageId == null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _restoreToolCardOrigin(oldWidget.toolCardOriginMessageId!),
      );
    }
    if (!oldWidget.chatVisible && widget.chatVisible) {
      _checkRestoredAttachments();
      _scheduleFollowLatest();
    }
    if (!widget.chatVisible) _keyboardAfterPicker = null;
    if (widget.focusInputEpoch != oldWidget.focusInputEpoch &&
        widget.focusInputEpoch > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _inputFocusNode.requestFocus();
        }
      });
    }
  }

  double? _toolCardLayoutOffset(BuildContext? card, double alignment) {
    if (card == null || !card.mounted) return null;
    final render = card.findRenderObject();
    if (render == null || !render.attached) return null;
    return RenderAbstractViewport.maybeOf(render)
        ?.getOffsetToReveal(render, alignment)
        .offset;
  }

  void _openFromToolCard(
    String messageId,
    void Function(String, String)? open, {
    BuildContext? card,
    double alignment = 0,
  }) {
    if (open == null) return;
    final sessionId = _runtime.activeSessionId;
    if (_scrollCtrl.hasClients) {
      final pixels = _scrollCtrl.position.pixels;
      final layoutOffset = _toolCardLayoutOffset(card, alignment);
      _toolCardOrigin = (
        messageId: messageId,
        sessionId: sessionId,
        agentId: _runtime.activeSession.agentId,
        pixels: pixels,
        revealEpoch: _runtime.messageRevealEpoch,
        alignment: alignment,
        viewportOffset: layoutOffset == null ? null : layoutOffset - pixels,
        card: card,
        wasFollowing: _scrollMode == _ChatScrollMode.following,
      );
      _setScrollMode(_ChatScrollMode.reading);
    }
    open(messageId, sessionId);
  }

  void _restoreToolCardOrigin(String messageId) {
    if (!mounted || widget.toolCardOriginMessageId != null) return;
    final origin = _toolCardOrigin;
    _toolCardOrigin = null;
    if (origin == null ||
        origin.sessionId != _runtime.activeSessionId ||
        origin.agentId != _runtime.activeSession.agentId ||
        origin.messageId != messageId ||
        origin.revealEpoch != _runtime.messageRevealEpoch ||
        !_scrollCtrl.hasClients) {
      return;
    }
    final position = _scrollCtrl.position;
    if (!position.hasContentDimensions) return;
    final currentCard = _toolCardLayoutOffset(origin.card, origin.alignment);
    final viewportOffset = origin.viewportOffset;
    final target = (currentCard != null && viewportOffset != null
            ? currentCard - viewportOffset
            : origin.pixels)
        .clamp(position.minScrollExtent, position.maxScrollExtent);
    if ((target - position.pixels).abs() > 0.5) position.jumpTo(target);
    if (origin.wasFollowing && position.extentAfter <= _latestTolerance) {
      _setScrollMode(_ChatScrollMode.following);
      _scheduleFollowLatest();
    }
  }

  void _cancelKeyboardHandoff() {
    _keyboardHandoff?.cancel();
    _keyboardHandoff = null;
    _heldTrayHeight = 0;
  }

  void _awaitKeyboard(Duration timeout) {
    _keyboardHandoff?.cancel();
    _keyboardHandoff = Timer(timeout, () {
      if (!mounted) return;
      _cancelKeyboardHandoff();
      _composerControls.value++;
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _chatEffectRoute = ModalRoute.of(context);
    _chatEffectMotion = OxMotionScope.of(context);
    if (!_canPresentChatEffect) _clearChatEffect();
  }

  @override
  void didChangeMetrics() {
    if (!mounted || _keyboardHandoff == null) return;
    final view = View.of(context);
    final inset = view.viewInsets.bottom / view.devicePixelRatio;
    final previous = _observedKeyboardInset;
    if (inset == previous) return;
    _observedKeyboardInset = inset;
    // 快速切回输入框时，旧键盘可能仍在执行收起动画。
    if (inset < previous) return;
    final covered = inset - view.viewPadding.bottom / view.devicePixelRatio;
    if (covered >= _heldTrayHeight - 1) {
      _cancelKeyboardHandoff();
      _composerControls.value++;
    } else {
      _awaitKeyboard(const Duration(milliseconds: 220));
    }
  }

  void _handleFocusChange() {
    final hasFocus = _inputFocusNode.hasFocus;
    if (!hasFocus) _pasteEpoch++;
    if (!mounted) return;
    if (_composerFocused != hasFocus) {
      _composerFocused = hasFocus;
      if (!hasFocus) _cancelKeyboardHandoff();
      _composerControls.value++;
    }
    if (hasFocus && _attachmentTrayOpen) {
      _closeAttachmentTray(toKeyboard: true);
    }
  }

  void dismissAttachmentTray({bool restoreKeyboard = true}) {
    _closeAttachmentTray(toKeyboard: restoreKeyboard && _resumeKeyboardAfterTray);
  }

  bool dismissAttachmentTrayFromKeyboard() {
    if (!widget.chatVisible ||
        !_attachmentTrayOpen ||
        _pickingThisSession ||
        View.of(context).viewInsets.bottom > 0) {
      return false;
    }
    final editor = FocusManager.instance.primaryFocus?.context
        ?.findAncestorStateOfType<EditableTextState>();
    final editing = editor?.widget.controller.value;
    if (editing != null &&
        editing.isComposingRangeValid &&
        !editing.composing.isCollapsed) {
      return false;
    }

    final restore = _attachmentTrayReturnFocus;
    dismissAttachmentTray();
    if (restore != null &&
        restore.sessionRevision == _runtime.sessionSelectionRevision &&
        restore.node.context?.mounted == true &&
        restore.node.canRequestFocus) {
      restore.node.requestFocus();
    }
    return true;
  }

  void _closeAttachmentTray({required bool toKeyboard}) {
    if (!_attachmentTrayOpen) return;
    final platform = Theme.of(context).platform;
    final height = _attachmentTrayLayoutKey.currentContext?.size?.height ?? 0;
    if (toKeyboard && height > 0 &&
        (platform == TargetPlatform.android || platform == TargetPlatform.iOS)) {
      final view = View.of(context);
      _heldTrayHeight = height;
      _observedKeyboardInset = view.viewInsets.bottom / view.devicePixelRatio;
      // 从已显示的软键盘切回时，为慢速输入法保留原来的高度。
      _awaitKeyboard(Duration(milliseconds: _resumeKeyboardAfterTray ? 760 : 450));
    }
    _resumeKeyboardAfterTray = false;
    _attachmentError = null;
    _attachmentTrayOpen = false;
    if (toKeyboard) _inputFocusNode.requestFocus();
  }

  void _toggleAttachmentTray() {
    final motion = OxMotionScope.of(context);
    OxHaptics.trigger(OxHapticKind.select, enabled: motion.hapticsEnabled);
    if (_attachmentTrayOpen) {
      dismissAttachmentTray();
      return;
    }
    final view = View.of(context);
    final keyboard = view.viewInsets.bottom / view.devicePixelRatio;
    final returningToTray = _keyboardHandoff != null;
    _cancelKeyboardHandoff();
    _resumeKeyboardAfterTray = keyboard > 0 || returningToTray;
    if (keyboard > 0 && !returningToTray) {
      _trayHeight = math.max(
        0,
        keyboard - view.viewPadding.bottom / view.devicePixelRatio,
      );
    }
    if (!returningToTray) _replacingKeyboard = keyboard > 0;
    final focus = FocusManager.instance.primaryFocus;
    if (_sendShortcut != null && focus != null && focus is! FocusScopeNode) {
      _attachmentTrayReturnFocus = (
        node: focus,
        sessionRevision: _runtime.sessionSelectionRevision,
      );
    }
    _inputFocusNode.unfocus();
    _attachmentError = null;
    _attachmentTrayOpen = true;
  }

  void _restoreKeyboardAfterPicker() {
    final pending = _keyboardAfterPicker;
    final state = WidgetsBinding.instance.lifecycleState;
    if (pending == null || (state != null && state != AppLifecycleState.resumed)) {
      return;
    }
    _keyboardAfterPicker = null;
    if (widget.chatVisible &&
        _attachmentTrayOpen &&
        _trayRevision == pending.tray &&
        _runtime.activeSessionId == pending.session &&
        _runtime.sessionSelectionRevision == pending.selection &&
        _runtime.pendingUserQuestion == null &&
        ModalRoute.of(context)?.isCurrent != false) {
      _closeAttachmentTray(toKeyboard: true);
    }
  }

  Future<void> _pickImageAttachment() => _pickAttachment(imagesOnly: true);

  Future<void> _addMusicInvitation() async {
    final owner = _runtime.activeSession;
    final route = ModalRoute.of(context);
    final invitation = await OxSheet.show<OxMusicInvitation>(
      context,
      title: '网易云一起听',
      child: OxModalControllers(
        create: () => [TextEditingController()],
        builder: (context, controllers) {
          final t = OxThemeScope.of(context);
          final controller = controllers.single;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (Platform.isAndroid) ...[
                const OxMusicPlaybackPanel(showQueue: false),
                SizedBox(height: t.spacing.md),
              ],
              OxTextField(
                controller: controller,
                label: '邀请链接',
                hint: '粘贴网易云音乐分享',
                maxLines: 3,
              ),
              SizedBox(height: t.spacing.md),
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: controller,
                builder: (_, value, _) {
                  final invite = OxMusicInvitation.fromShare(value.text);
                  return OxButton(
                    label: '加入草稿',
                    onPressed: invite == null ? null : () => Navigator.of(context).pop(invite),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
    if (!mounted ||
        invitation == null ||
        route?.isCurrent == false ||
        !identical(owner, _runtime.activeSession)) {
      return;
    }
    final error = appendPromptToDraft(owner.id, owner.agentId, invitation.message);
    if (error == null) {
      dismissAttachmentTray(restoreKeyboard: false);
    } else {
      OxToast.show(context, error);
    }
  }

  void _setScrollMode(_ChatScrollMode mode) {
    if (_scrollMode != mode) {
      setState(() {
        _scrollMode = mode;
        if (mode != _ChatScrollMode.following) _clearChatEffect();
      });
    }
  }

  void _handleScroll(ScrollNotification notification) {
    if (notification.depth != 0) return;
    if (notification is ScrollStartNotification) _readingBody = null;
    final direction = _scrollCtrl.positions.singleOrNull?.userScrollDirection;
    if (direction == null) return;
    if (notification is ScrollUpdateNotification &&
        direction == ScrollDirection.forward &&
        notification.metrics.extentAfter > _latestTolerance) {
      _setScrollMode(_ChatScrollMode.reading);
    } else if (notification is ScrollEndNotification &&
        (direction != ScrollDirection.idle ||
            notification.dragDetails != null)) {
      if (direction == ScrollDirection.reverse &&
          notification.metrics.extentAfter <= _latestTolerance) {
        _setScrollMode(_ChatScrollMode.following);
      }
      _scheduleFollowLatest();
    }
  }

  Future<void> _scrollToLatest() async {
    if (!_readingHistory || !_scrollCtrl.hasClients) return;
    final position = _scrollCtrl.position as ScrollPositionWithSingleContext;
    if (!position.hasContentDimensions) return;
    final motion = OxMotionScope.of(context);
    final target = position.maxScrollExtent;
    if (!motion.enabled ||
        motion.reduceMotion ||
        position.extentAfter <= _latestTolerance) {
      _setScrollMode(_ChatScrollMode.following);
      position.jumpTo(target);
      _scheduleFollowLatest();
      return;
    }

    final session = _runtime.activeSessionId;
    final epoch = ++_scrollReturnEpoch;
    _setScrollMode(_ChatScrollMode.returning);
    bool sameReturn() =>
        mounted &&
        _scrollMode == _ChatScrollMode.returning &&
        epoch == _scrollReturnEpoch &&
        _runtime.activeSessionId == session;
    final activity = _LatestReplyScrollActivity(
      position,
      motion.scaleSpring(OxMotionSpec.settleSpring),
      canContinue: () => sameReturn() && widget.chatVisible,
    );
    position.beginActivity(activity);
    activity.start();
    final arrived = await activity.done;
    if (!sameReturn()) return;
    _setScrollMode(
      arrived ? _ChatScrollMode.following : _ChatScrollMode.reading,
    );
    _scheduleFollowLatest();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelKeyboardHandoff();
    _detachChatEffects();
    _chatEffectLifecycle.dispose();
    _runtime.layoutChanges.removeListener(_rememberVisibleReplyBody);
    _runtime.removeListener(_onRuntimeTick);
    widget.attachmentTrayOpen?.removeListener(_handleTrayChange);
    _inputFocusNode.removeListener(_handleFocusChange);
    for (final owner in _failedAttachmentBatches.keys.toList()) {
      _discardAttachmentBatch(owner);
    }
    _runtime.flushDraftNow(bestEffort: true);
    if (_ownsRuntime) {
      _runtime.dispose();
    }
    _scrollCtrl.removeListener(_onScrollForOlderHistory);
    _scrollCtrl.dispose();
    _laidOutScrollOffset.dispose();
    _composerControls.dispose();
    _inputFocusNode.dispose();
    _inputCtrl.dispose();
    _draftInvitationChanges.dispose();
    super.dispose();
  }

  String? appendPromptToDraft(String sessionId, String agentId, String text) {
    if (!mounted || _boundSessionId != sessionId || _runtime.activeSessionId != sessionId ||
        _runtime.activeSession.agentId != agentId || widget.providers.currentAgentId != agentId) {
      return '当前会话已更改';
    }
    final error = _runtime.appendLocalText(
      session: _runtime.activeSession,
      agent: agentId,
      text: text,
      visibleDraft: _draftText,
    );
    if (error != null) return error;
    refreshSharedDraft(sessionId);
    return null;
  }

  void _syncDraftInputOnSessionChange() {
    if (_boundSessionId == _runtime.activeSessionId) return;
    _boundSessionId = _runtime.activeSessionId;
    _checkRestoredAttachments();
    _latestReplyBody = null;
    _readingBody = null;
    if (_assistantInputSession != _boundSessionId) _assistantInputSession = null;
    if (_searchAnchor?.session != _boundSessionId) _searchAnchor = null;
    _scrollMode = _searchAnchor == null
        ? _ChatScrollMode.following
        : _ChatScrollMode.reading;
    if (_runtime.messages.isNotEmpty) _scheduleFollowLatest();
    _initialMessageIds
      ..clear()
      ..addAll(_runtime.messages.map((m) => m.id));
    refreshSharedDraft(_boundSessionId);
  }

  String get _draftText =>
      OxMusicInvitation.composeMessage(_inputCtrl.text, _draftInvitations);

  String? visibleDraft(String session) =>
      _boundSessionId == session ? _draftText : null;

  VoidCallback? rememberComposerFocus() {
    if (!widget.chatVisible || !_inputFocusNode.hasPrimaryFocus) return null;
    final selection = _runtime.sessionSelectionRevision;
    return () {
      if (mounted &&
          widget.chatVisible &&
          _runtime.sessionSelectionRevision == selection &&
          _inputFocusNode.canRequestFocus) {
        _inputFocusNode.requestFocus();
      }
    };
  }

  String? get _assistantInputBlockReason => _assistantInputSession == _runtime.activeSessionId
      ? _runtime.inputBusyReason(_runtime.activeSessionId)
      : null;

  void focusAssistantInput(String session) {
    if (!mounted || session != _runtime.activeSessionId) return;
    setState(() => _assistantInputSession = session);
    _inputFocusNode.requestFocus();
  }

  void refreshSharedDraft(String session) {
    if (_boundSessionId != session || _runtime.activeSessionId != session) return;
    final draft = OxMusicInvitation.splitMessage(_runtime.currentDraft);
    _draftInvitationChanges.value = draft.invitations;
    _inputCtrl.value = TextEditingValue(
      text: draft.text,
      selection: TextSelection.collapsed(offset: draft.text.length),
    );
  }

  void _removeDraftInvitation(
    OxMusicInvitation invitation, {
    required OxChatSessionMeta owner,
    required int selection,
  }) {
    if (!mounted ||
        !widget.chatVisible ||
        _boundSessionId != owner.id ||
        !identical(_runtime.activeSession, owner) ||
        _runtime.sessionSelectionRevision != selection ||
        !_draftInvitations.contains(invitation)) {
      return;
    }
    _draftInvitationChanges.value = [..._draftInvitations]..remove(invitation);
    _runtime.saveDraft(_draftText);
  }

  Future<void> findInConversation({OxSearchOrigin? origin}) async {
    if (widget.onOpenConversationSearch case final open?) {
      open(origin);
      return;
    }
    final session = _runtime.activeSessionId;
    final id = await Navigator.of(context).push(
      ChatFindRoute(
        motion: OxMotionScope.of(context),
        builder: (routeContext) => ChatFindPage(
          runtime: _runtime,
          session: session,
          initialQuery: _runtime.conversationSearchQuery(session),
          origin: origin,
          onQuery: (query) {
            if (mounted && ModalRoute.isCurrentOf(routeContext) != false) {
              _runtime.updateConversationSearchQuery(session, query);
            }
          },
          authorOf: conversationSearchAuthor,
        ),
      ),
    );
    if (mounted && id != null && _runtime.activeSessionId == session) _runtime.revealMessage(id);
  }

  String conversationSearchAuthor(OxChatMessage message) => message.isUser
      ? message.sourceAuthorLabel ?? widget.providers.userNickname
      : _messageAgent(message).name;

  OxAgentSummary _messageAgent(OxChatMessage message) {
    final author = message.sourceAuthorLabel;
    if (author != null) return OxAgentSummary(id: '', name: author, archived: true);
    final source = message.cardGreeting;
    if (source == null) {
      final id = _runtime.activeSession.agentId;
      return widget.providers.agentById(id) ??
          OxAgentSummary(id: id, name: id, archived: true);
    }
    if (message.fromTranscript) {
      return OxAgentSummary(id: source.agentId, name: source.name, archived: true);
    }
    return widget.providers.activeAgentById(source.agentId) ??
        OxAgentSummary(id: source.agentId, name: source.name, archived: true);
  }

  void _setPendingQuote(OxChatMessage m, {String? selectedText}) {
    final error = _runtime.selectQuote(m, selectedText: selectedText);
    if (error != null) {
      OxToast.show(context, error);
    } else {
      _inputFocusNode.requestFocus();
    }
  }

  Future<void> _openReplySelection(OxChatMessage message) async {
    final revision = _runtime.sessionSelectionRevision;
    final original = message.text;
    final content = message.visibleTextAt(DateTime.now().millisecondsSinceEpoch);
    if (content.trim().isEmpty) return;
    _inputFocusNode.unfocus();
    final quote = await OxSheet.show<String>(
      context,
      title: '选择文本',
      bodyHandlesScroll: true,
      child: OxReplySelection(text: content),
    );
    if (!mounted || quote == null || !widget.chatVisible || _runtime.multiSelect ||
        revision != _runtime.sessionSelectionRevision || message.text != original) {
      return;
    }
    _setPendingQuote(message, selectedText: quote);
  }

  final _recentReaction = Expando<String>();

  Future<void> _chooseMessageReaction(OxChatMessage message, int? segment) async {
    if (_runtime.multiSelect || !widget.chatVisible) return;
    final revision = _runtime.sessionSelectionRevision;
    final original = message.text;
    final parts = message.replySegments;
    final reaction = message.reactionAt(segment);
    unawaited(HapticFeedback.selectionClick());
    final selected = await OxSheet.show<String>(
      context,
      title: '表情回应',
      bodyHandlesScroll: true,
      child: OxChatReactionPicker(
        selected: reaction,
        recent: _recentReaction[_runtime.activeSession],
      ),
    );
    if (!mounted || selected == null || !widget.chatVisible ||
        _runtime.multiSelect || !identical(parts, message.replySegments) ||
        message.reactionAt(segment) != reaction ||
        revision != _runtime.sessionSelectionRevision || original != message.text) {
      return;
    }
    final error = _runtime.toggleMessageReaction(message, selected, segment: segment);
    if (error != null) {
      OxToast.show(context, error);
    } else if (selected != reaction &&
        (selected == '👏' || selected == '🎉' ||
            !oxChatReactionGroups['常用']!.containsKey(selected))) {
      _recentReaction[_runtime.activeSession] = selected;
    }
  }

  void _patMessageAvatar(OxChatMessage message) {
    unawaited(HapticFeedback.lightImpact());
    final name = message.isUser ? widget.providers.userNickname : _messageAgent(message).name;
    final error = _runtime.recordChatPat(message);
    OxToast.show(context, error ?? '拍了拍 $name');
  }

  void _onComposerEditingChanged() {
    if (_showCompositionSendHint && !_composerIsComposing) {
      _showCompositionSendHint = false;
    }
  }

  Future<void> _handleSend() async {
    if (_composerIsComposing) {
      if (widget.chatVisible && !_showCompositionSendHint) {
        setState(() => _showCompositionSendHint = true);
      }
      return;
    }
    _pasteEpoch++;
    final session = _runtime.activeSessionId;
    if (_boundSessionId != session || !_canSendComposer) {
      return;
    }
    final raw = _draftText;
    await _runtime.sendComposerDraft(raw, onAccepted: () {
      if (!mounted ||
          _runtime.activeSessionId != session ||
          visibleDraft(session) != raw) {
        return;
      }
      if (widget.chatVisible) {
        unawaited(_scrollToLatest());
      }
      if (_runtime.currentDraft != raw) {
        setState(() => refreshSharedDraft(session));
      }
    });
  }

  bool get _useLinuxPaste =>
      defaultTargetPlatform == TargetPlatform.linux && Platform.isLinux;

  Future<void> _pasteClipboard(
    EditableTextState field,
    SelectionChangedCause cause,
  ) async {
    final epoch = _pasteEpoch;
    final owner = _runtime.activeSession;
    final agent = owner.agentId;
    bool current() =>
        mounted &&
        field.mounted &&
        field.widget.focusNode.hasFocus &&
        widget.chatVisible &&
        (ModalRoute.of(context)?.isCurrent ?? true) &&
        epoch == _pasteEpoch &&
        identical(owner, _runtime.activeSession) &&
        _runtime.canReceiveShare(owner) &&
        owner.agentId == agent &&
        widget.providers.currentAgentId == agent;
    if (!current()) return;
    OxClipboardImage? staged;
    try {
      const channel = MethodChannel('orionekox/incoming_share');
      final data = await channel.invokeMapMethod<Object?, Object?>(
        'readChatClipboard',
        OxFilePickerService.maxAttachmentBytes,
      );
      if (!current() || data == null) return;
      if (data['text'] case final String text) {
        final before = field.textEditingValue;
        final selection = before.selection;
        if (text.isEmpty || !selection.isValid) return;
        final collapsed = before.copyWith(
          selection: TextSelection.collapsed(offset: selection.end),
        );
        field.userUpdateTextEditingValue(
          collapsed.replaced(selection, text),
          cause,
        );
        field.bringIntoView(field.textEditingValue.selection.extent);
        return;
      }
      final List<OxChatAttachment> files;
      final id = DateTime.now().microsecondsSinceEpoch.toString();
      if (data['png'] case final Uint8List bytes) {
        staged = await OxClipboardImage.stage(
          bytes,
          widget.providers.persistence?.filePath,
        );
        if (!current()) return;
        final image = staged;
        if (_runtime.pendingAttachments.any(
          (item) =>
              item.sha256 == image.digest &&
              item.path.startsWith('${image.file.parent.parent.path}/') &&
              item.kind == OxAttachmentKind.image &&
              File(item.path).statSync().size == image.bytes,
        )) {
          return;
        }
        files = [
          OxChatAttachment.local(
            id: 'paste_$id',
            name: '截图.png',
            path: image.file.path,
            bytes: image.bytes,
            mime: 'image/png',
            sha256: image.digest,
          ),
        ];
      } else if (data['paths'] is List) {
        final share = await OxIncomingShare.load({...data, 'id': id});
        if (!current()) return;
        if (share.error case final error?) throw FormatException(error);
        if (!share.hasReadableFiles) {
          throw const FormatException('文件已更改，请重新复制。');
        }
        files = share.attachments;
      } else {
        return;
      }
      final error = _runtime.appendLocalAttachments(
        session: owner,
        attachments: files,
        visibleDraft: _draftText,
      );
      if (error != null) throw FormatException(error);
      staged = null;
    } on Exception catch (error) {
      if (mounted && current()) {
        OxToast.show(context, switch (error) {
          FormatException(:final message) => message,
          PlatformException(:final message?) => message,
          _ => '粘贴失败，请重新复制或检查存储空间。',
        });
      }
    } finally {
      try {
        await staged?.discard();
      } on FileSystemException {
        if (mounted && current()) {
          OxToast.show(context, '无法清理这次粘贴的临时图片。');
        }
      }
    }
  }

  Widget _pasteMenu(BuildContext context, EditableTextState field) {
    final items = [...field.contextMenuButtonItems];
    final paste = ContextMenuButtonItem(
      type: ContextMenuButtonType.paste,
      onPressed: () {
        field.hideToolbar();
        unawaited(_pasteClipboard(field, SelectionChangedCause.toolbar));
      },
    );
    final index = items.indexWhere(
      (item) => item.type == ContextMenuButtonType.paste,
    );
    if (index < 0) {
      items.add(paste);
    } else {
      items[index] = paste;
    }
    return AdaptiveTextSelectionToolbar.buttonItems(
      anchors: field.contextMenuAnchors,
      buttonItems: items,
    );
  }

  Widget _composerPasteActions(TextField field) {
    if (!_useLinuxPaste) return field;
    return Actions(
      actions: {
        PasteTextIntent: CallbackAction<PasteTextIntent>(
          onInvoke: (intent) {
            final state = _inputFocusNode.context
                ?.findAncestorStateOfType<EditableTextState>();
            if (state != null) unawaited(_pasteClipboard(state, intent.cause));
            return null;
          },
        ),
      },
      child: field,
    );
  }

  Widget _composerKeyboardActions(TextField field) {
    final child = _composerPasteActions(field);
    if (_sendShortcut == null) return child;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) {
        final keyboard = HardwareKeyboard.instance;
        final mac = defaultTargetPlatform == TargetPlatform.macOS;
        final primary = mac ? keyboard.isMetaPressed : keyboard.isControlPressed;
        final other = mac ? keyboard.isControlPressed : keyboard.isMetaPressed;
        if (!widget.chatVisible || !primary || other ||
            keyboard.isAltPressed || keyboard.isShiftPressed ||
            (event.logicalKey != LogicalKeyboardKey.enter &&
                event.logicalKey != LogicalKeyboardKey.numpadEnter) ||
            _composerIsComposing) {
          return KeyEventResult.ignored;
        }
        if (event is KeyDownEvent && _canSendComposer) unawaited(_handleSend());
        return KeyEventResult.handled;
      },
      child: child,
    );
  }

  // 只在重开或返回会话后探测缓存。完整摘要仍在选择和发送时核验。
  void _checkRestoredAttachments() {
    if (!widget.chatVisible) return;
    final check = ++_draftFileCheck;
    final owner = _runtime.activeSession;
    final files = _runtime.pendingAttachments;
    if (files.isEmpty && _invalidDraftFiles.isEmpty) return;
    bool current() => mounted && widget.chatVisible &&
        check == _draftFileCheck && identical(_runtime.activeSession, owner);

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final issues = <OxChatAttachment, String>{};
      for (final item in files) {
        if (!current()) return;
        final issue = await checkLocalAttachment(path: item.path, expectedBytes: item.bytes);
        if (issue != null) issues[item] = issue;
      }
      if (!current()) return;
      final pending = _runtime.pendingAttachments;
      issues.removeWhere((item, _) => !pending.contains(item));
      if (issues.isEmpty && _invalidDraftFiles.isEmpty) return;
      setState(() {
        _invalidDraftFiles = issues;
        _draftItemsCache = null;
      });
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _pickAttachment({
    bool imagesOnly = false,
    bool camera = false,
    OxChatAttachment? replace,
  }) async {
    final owner = _runtime.activeSession;
    if (_attachmentPickOwner != null || _failedAttachmentBatches.containsKey(owner)) {
      return;
    }
    final selection = _runtime.sessionSelectionRevision;
    final tray = _trayRevision;
    final resumeKeyboard = _resumeKeyboardAfterTray;
    final picker =
        widget.filePicker ?? OxFilePickerService(chatAttachment: replace == null && !camera);
    bool canUpdateTray() =>
        mounted &&
        widget.chatVisible &&
        identical(owner, _runtime.activeSession) &&
        selection == _runtime.sessionSelectionRevision &&
        tray == _trayRevision &&
        (_attachmentTrayOpen || replace != null) &&
        ModalRoute.of(context)?.isCurrent != false;
    void showError(String message) {
      if (!canUpdateTray()) return;
      setState(() => _attachmentError = (
        message: message,
        replace: replace,
        retry: () {
          if (canUpdateTray()) {
            unawaited(_pickAttachment(imagesOnly: imagesOnly, camera: camera, replace: replace));
          }
        },
      ));
    }

    setState(() {
      _attachmentPickOwner = owner;
      _attachmentError = null;
    });
    var copies = const <OxPickedFile>[];
    var keepCopies = false;
    try {
      final result = camera ? await picker.capturePhoto() : imagesOnly
          ? await picker.pickImages(allowMultiple: replace == null)
          : await picker.pickFiles(allowMultiple: replace == null);
      copies = result.files;
      if (!mounted) return;

      final files = result.files;
      final selected =
          result.outcome == OxPickOutcome.selected && files.isNotEmpty;
      if (selected) {
        final prefix = imagesOnly ? 'img' : 'att';
        final timestamp = DateTime.now().microsecondsSinceEpoch;
        final attachments = <OxChatAttachment>[];
        for (final (index, file) in files.indexed) {
          final digest = await file.fingerprint();
          if (!mounted || !_runtime.sessions.contains(owner)) return;
          attachments.add(OxChatAttachment.local(
            id: '${prefix}_${timestamp}_$index',
            name: file.name,
            kind: imagesOnly ? OxAttachmentKind.image : null,
            path: file.path,
            bytes: file.sizeBytes,
            mime: file.mime,
            sha256: digest,
          ));
        }
        final batch = (picker: picker, attachments: attachments, replace: replace);
        final saved = _saveAttachmentBatch(owner, batch);
        keepCopies = saved || _failedAttachmentBatches[owner] == batch;
        if (!saved) {
          if (!keepCopies && replace != null) showError('请选择一份尚未添加的附件。');
          return;
        }
      }
      if (!canUpdateTray()) return;
      if (result.message case final String error) {
        showError(error);
      } else if (_attachmentTrayOpen && resumeKeyboard &&
          (selected || result.outcome == OxPickOutcome.cancelled)) {
        _keyboardAfterPicker = (
          session: owner.id,
          selection: selection,
          tray: tray,
        );
        _restoreKeyboardAfterPicker();
      } else if (selected) {
        dismissAttachmentTray(restoreKeyboard: false);
      }
    } on Exception catch (error) {
      showError(error is FormatException ? error.message : '无法读取所选附件，请重新选择。');
    } finally {
      if (!keepCopies) {
        _releasePickedCopies(picker, copies.map((file) => file.path));
      }
      if (mounted) setState(() => _attachmentPickOwner = null);
    }
  }

  bool _saveAttachmentBatch(
    OxChatSessionMeta owner,
    _PickedAttachmentBatch batch,
  ) {
    final bool saved;
    try {
      saved = _runtime.addPendingAttachments(
        batch.attachments,
        session: owner,
        replace: batch.replace,
      );
    } catch (_) {
      if (mounted && _runtime.sessions.contains(owner)) {
        setState(() => _failedAttachmentBatches[owner] = batch);
      }
      return false;
    }
    if (mounted && _failedAttachmentBatches[owner] == batch) {
      if (saved) {
        setState(() => _failedAttachmentBatches.remove(owner));
      } else {
        setState(() => _discardAttachmentBatch(owner));
        if (identical(owner, _runtime.activeSession)) {
          OxToast.show(context, '草稿附件已更改，请重新选择。');
        }
      }
    }
    return saved;
  }

  Future<void> _retryAttachmentBatch(
    OxChatSessionMeta owner,
    _PickedAttachmentBatch batch,
  ) async {
    if (_attachmentPickOwner != null ||
        _failedAttachmentBatches[owner] != batch ||
        !identical(owner, _runtime.activeSession)) {
      return;
    }
    setState(() => _attachmentPickOwner = owner);
    try {
      for (final attachment in batch.attachments) {
        final digest = await OxPickedFile(
          path: attachment.path,
          name: attachment.name,
          sizeBytes: attachment.bytes,
        ).fingerprint();
        if (!mounted || _failedAttachmentBatches[owner] != batch) return;
        if (digest != attachment.sha256) {
          throw const FormatException('所选文件已更改，请重新选择。');
        }
      }
      if (_saveAttachmentBatch(owner, batch) && mounted &&
          identical(owner, _runtime.activeSession)) {
        dismissAttachmentTray();
      }
    } on Exception catch (error) {
      if (!mounted || _failedAttachmentBatches[owner] != batch) return;
      setState(() => _discardAttachmentBatch(owner));
      if (widget.chatVisible && identical(owner, _runtime.activeSession)) {
        OxToast.show(
          context,
          error is FormatException ? error.message : '无法读取所选附件，请重新选择。',
        );
      }
    } finally {
      if (mounted) setState(() => _attachmentPickOwner = null);
    }
  }

  void _discardAttachmentBatch(OxChatSessionMeta owner) {
    final batch = _failedAttachmentBatches.remove(owner);
    if (batch != null) {
      _releasePickedCopies(batch.picker, batch.attachments.map((file) => file.path));
    }
  }

  void _releasePickedCopies(OxFilePickerService picker, Iterable<String> paths) {
    if (paths.isEmpty || defaultTargetPlatform != TargetPlatform.android) return;
    unawaited(
      picker.releaseAttachmentCopies(_runtime.unreferencedPickedAttachments(paths)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final composerReserve = _composerExtent + sp.md;
    final bodySize = t.typography.resolvedBodyReading.fontSize ?? 16.0;
    final scaledSize = MediaQuery.textScalerOf(context).scale(bodySize);
    // 默认一行约 46 个全角字，大字号在宽窗格内可以用更多空间。
    final readingWidth = (scaledSize * 46).clamp(640.0, 920.0).toDouble();
    Widget buildContent(BuildContext _, BoxConstraints viewport) => AnimatedBuilder(
      animation: Listenable.merge([
        _runtime.layoutChanges,
        widget.providers,
        widget.providers.themeController,
        widget.providers.operitPromptPipeline?.grants,
      ]),
      builder: (context, _) {
        _syncDraftInputOnSessionChange();
        final effect = _activeChatEffect;
        if (effect != null &&
            (!_canPresentChatEffect ||
                effect.selection != _runtime.sessionSelectionRevision ||
                effect.agent != _runtime.activeSession.agentId ||
                effect.agent != widget.providers.currentAgentId)) {
          _clearChatEffect();
        }
        final msgs = _runtime.messages;
        final buildNavigation = widget.buildNavigation;
        final hasNavigation = buildNavigation != null;
        final isSelecting = _runtime.multiSelect;
        final pinNavigation = hasNavigation && !isSelecting;
        final inset = MediaQuery.viewPaddingOf(context).top;
        const navHeight = ChatWorkbenchPage.navigationHeight;
        const controlWidth = 44.0;
        final topReserve = pinNavigation ? inset + navHeight : 0.0;
        final rightPad = math.max(4.0, sp.pageHorizontal - 13);
        final room = math.max(
          0.0,
          viewport.maxWidth - sp.pageHorizontal - rightPad - 2 * controlWidth,
        );
        final heading = pinNavigation &&
                msgs.isNotEmpty &&
                room >= widget.navigationMinLeadingWidth + 2 * controlWidth
            ? _measureScrollHeading(context, t, viewport.maxWidth, readingWidth)
            : null;

        Widget navigation(
          Widget Function(Widget bar, double leading, double title) wrap,
        ) {
          Widget buildChrome(BuildContext context) {
            final bar = buildNavigation!(context, width: viewport.maxWidth);
            // 只有显示活动时才为它预留触区，空闲时留给会话名。
            final activityMinimum = heading != null && bar.hasActivity
                ? controlWidth
                : 0.0;
            final titleMinimum = heading == null ? 55.0 : 64.0;
            final leading = math.min(
              math.min(room, widget.navigationLeadingWidth),
              math.max(
                widget.navigationMinLeadingWidth,
                room - activityMinimum - titleMinimum,
              ),
            );
            final available = room - leading;
            final activity = bar.hasActivity
                ? (available - 108).clamp(controlWidth, 76.0)
                : 0.0;
            final title = heading == null
                ? 0.0
                : math.min(200.0, available - activity);
            return wrap(
              bar.build(leadingWidth: leading, titleWidth: title),
              leading,
              title,
            );
          }

          final changes = widget.navigationActivityChanges;
          if (changes == null) return buildChrome(context);
          return ListenableBuilder(
            listenable: changes,
            builder: (context, _) => buildChrome(context),
          );
        }

        Widget? emptyContent;
        final pinnedNavigation = <bool, Widget>{};
        final body = Column(
          children: [
            if (widget.showTopBar) _buildTopBar(t),
            if (isSelecting && hasNavigation)
              navigation(
                (bar, _, _) => OxToolbarSurface(scrolledUnder: false, child: bar),
              ),
            if (isSelecting) _buildBatchBar(t),
            Expanded(
              child: Stack(
                children: [
                  if (t.id == 'orrery_astral') ...<Widget>[
                    Positioned.fill(
                      child: OxPaperNoiseOverlay(
                        opacity: 0.032,
                        grainColor: c.contentPrimary,
                        density: 180,
                      ),
                    ),
                    if (msgs.isEmpty)
                      Positioned.fill(
                        child: OxLunarHorizonWatermark(
                          inkColor: c.contentPrimary,
                          opacity: 0.065,
                        ),
                      ),
                  ],
                  Positioned.fill(
                    child: Builder(
                      builder: (context) => _buildReadingBackdrop(context, t),
                    ),
                  ),
                  Positioned.fill(
                    child: RepaintBoundary(
                      child: NotificationListener<Notification>(
                        onNotification: (notification) {
                          if (notification is ScrollMetricsNotification &&
                              notification.depth == 0) {
                            _laidOutScrollOffset.value =
                                notification.metrics.extentBefore;
                            if (msgs.isNotEmpty) _scheduleFollowLatest();
                          } else if (msgs.isNotEmpty &&
                              notification is ScrollNotification) {
                            _handleScroll(notification);
                          }
                          return false;
                        },
                        child: msgs.isEmpty
                          ? LayoutBuilder(
                              builder: (ctx, constraints) {
                                final reserved = math.min(
                                  composerReserve,
                                  constraints.maxHeight,
                                );
                                return Padding(
                                  padding: EdgeInsets.only(bottom: reserved),
                                  child: SingleChildScrollView(
                                    controller: _scrollCtrl,
                                    keyboardDismissBehavior:
                                        ScrollViewKeyboardDismissBehavior.onDrag,
                                    padding: EdgeInsets.fromLTRB(
                                      sp.pageHorizontal,
                                      topReserve,
                                      sp.pageHorizontal,
                                      0,
                                    ),
                                    child: ConstrainedBox(
                                      constraints: BoxConstraints(
                                        minHeight: math.max(
                                          0.0,
                                          constraints.maxHeight -
                                              reserved - topReserve,
                                        ),
                                      ),
                                      child: emptyContent ??= Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          _buildThreadHeader(
                                            t,
                                            hasMessages: false,
                                          ),
                                          Padding(
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 16,
                                            ),
                                            child: _buildEmptyHeroBlock(t),
                                          ),
                                          Padding(
                                            padding: const EdgeInsets.only(
                                              bottom: 6,
                                            ),
                                            child: _onReadingAxis(
                                              readingWidth,
                                              _buildEmptyQuickActions(t),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            )
                          : _buildMessageList(
                              t,
                              msgs,
                              readingWidth,
                              EdgeInsets.fromLTRB(
                                sp.pageHorizontal,
                                topReserve,
                                sp.pageHorizontal,
                                composerReserve,
                              ),
                              heading: heading,
                            ),
                      ),
                    ),
                  ),
                  if (_activeChatEffect case final playback?)
                    Positioned(
                      left: 0,
                      top: 0,
                      right: 0,
                      bottom: composerReserve,
                      child: OxChatEffectLayer(
                        key: ObjectKey(playback.effect),
                        effect: playback.effect,
                        duration: playback.duration,
                        onFinished: () {
                          if (identical(_activeChatEffect?.effect, playback.effect)) {
                            setState(() => _activeChatEffect = null);
                          }
                        },
                      ),
                    ),
                  Positioned.fill(
                    child: _buildComposerOverlay(t, readingWidth, topReserve),
                  ),
                  if (pinNavigation)
                    Positioned.fill(
                      key: const ValueKey('chat-navigation'),
                      child: LayoutBuilder(
                        builder: (context, area) {
                          final composerSpace = _composerSpace(
                            context, t, area, topReserve,
                          );
                          final compact = composerSpace.compactAttachments;
                          return pinnedNavigation[compact] ??= navigation(
                            (bar, leading, title) => _buildPinnedNavigation(
                              bar,
                              heading: heading,
                              compactLeft: sp.pageHorizontal + leading + 4,
                              compactWidth: title - 8,
                              inset: inset,
                              compactAttachments: compact,
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
            ListenableBuilder(
              listenable: _composerControls,
              // Retain the picker while IME insets animate. When collapsed
              // its builder is not mounted at all.
              child: ListenableBuilder(
                listenable: _composerControls,
                builder: (_, _) => _buildAttachmentTrayPanel(t),
              ),
              builder: (context, panel) => _buildInputAccessory(
                t, readingWidth, context, viewport, panel!,
              ),
            ),
          ],
        );

        if (!widget.showTopBar) {
          return body;
        }

        return Scaffold(
          backgroundColor: c.canvas,
          resizeToAvoidBottomInset: false,
          body: OxPaperBackdrop(
            intensity: widget.providers.effectiveBackgroundIntensity('chat'),
            preset: widget.providers.wallpaperPreset,
            customImagePath: widget.providers.customWallpaperPath,
            blurRadius: widget.providers.wallpaperBlurRadius,
            child: SafeArea(bottom: false, child: body),
          ),
        );
      },
    );
    final content = LayoutBuilder(builder: buildContent);
    if (widget.attachmentTrayOpen != null) return content;
    return ListenableBuilder(
      listenable: _composerControls,
      child: content,
      builder: (context, child) => PopScope<Object?>(
        canPop: !_attachmentTrayOpen,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) dismissAttachmentTray();
        },
        child: child!,
      ),
    );
  }

  Future<void> _renameThread() async {
    final owner = _runtime.activeSession;
    final renamed = await showChatRenameDialog(
      context,
      _runtime.sessionLibraryTitle(owner),
    );
    if (renamed == null || !mounted ||
        owner.id != _runtime.activeSessionId) {
      return;
    }
    _runtime.renameActiveSession(renamed);
    OxToast.show(context, '会话标题已更新', tone: OxToastTone.success);
  }

  _ChatScrollHeading _measureScrollHeading(
    BuildContext context,
    OxThemeTokens t,
    double viewport,
    double readingWidth,
  ) {
    final title = _runtime.sessionLibraryTitle(_runtime.activeSession);
    final width = math.min(
      readingWidth,
      math.max(1.0, viewport - 2 * t.spacing.pageHorizontal),
    );
    final style = t.typography.resolvedPageTitle.copyWith(
      fontSize: t.typography.sp(25, max: 34),
      color: t.colors.contentOnCanvas,
      fontWeight: FontWeight.w700,
      height: 1.2,
      letterSpacing: -0.45,
    );
    final painter = TextPainter(
      text: TextSpan(text: title, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 2,
      ellipsis: '…',
    )..layout(maxWidth: math.max(1.0, width - 24));
    final height = math.max(44.0, painter.height + 4);
    painter.dispose();
    return _ChatScrollHeading(
      title: title,
      left: (viewport - width) / 2,
      width: width,
      height: height,
      style: style,
      iconColor: t.colors.canvasInk ?? t.colors.contentSecondary,
    );
  }

  Widget _buildPinnedNavigation(
    Widget navigation, {
    required _ChatScrollHeading? heading,
    required double compactLeft,
    required double compactWidth,
    required double inset,
    required bool compactAttachments,
  }) {
    final surfaceSize = SizedBox(
      height: inset + ChatWorkbenchPage.navigationHeight,
    );
    final surface = compactAttachments
        ? AbsorbPointer(child: surfaceSize)
        : surfaceSize;
    Widget toolbar(bool scrolled, double visibility) => OxToolbarSurface(
      scrolledUnder: scrolled,
      dividerVisibility: heading == null ? null : visibility,
      child: surface,
    );
    final topBar = toolbar(false, 0);
    final glassBar = toolbar(true, 1);
    final crossingBar = toolbar(true, 0);
    final collapseExtent = (heading?.height ?? 0) + 18;

    // 玻璃背景留在标题下方，顶栏控件保持最前层。
    Widget layout(Widget surface, double offset) => Stack(
      children: [
        Positioned(top: 0, left: 0, right: 0, child: surface),
        if (heading != null)
          _buildScrollingTitle(
            heading,
            compactLeft: compactLeft,
            compactWidth: compactWidth,
            inset: inset,
            offset: offset,
          ),
        Positioned(top: 0, left: 0, right: 0, child: navigation),
      ],
    );

    // 标题到位后保留同一布局，滚动时玻璃继续采样下方的内容。
    final expanded = layout(topBar, 0);
    final compact = layout(glassBar, collapseExtent);
    return ListenableBuilder(
      listenable: Listenable.merge([_scrollCtrl, _laidOutScrollOffset]),
      builder: (context, _) {
        final position = _scrollCtrl.positions.singleOrNull;
        final offset = position?.hasContentDimensions == true
            ? position!.extentBefore
            : _laidOutScrollOffset.value;
        if (heading == null) return offset > 2 ? compact : expanded;
        if (compactAttachments) {
          return layout(offset > 2 ? glassBar : topBar, collapseExtent);
        }
        if (offset >= collapseExtent) return compact;
        if (offset <= 0) return expanded;
        final edge = const Interval(0.92, 1, curve: Curves.easeOut).transform(
          (offset / collapseExtent).clamp(0.0, 1.0),
        );
        return layout(
          offset <= 2 ? topBar : (edge == 0 ? crossingBar : toolbar(true, edge)),
          offset,
        );
      },
    );
  }

  Widget _buildScrollingTitle(
    _ChatScrollHeading heading, {
    required double compactLeft,
    required double compactWidth,
    required double inset,
    required double offset,
  }) {
    const navHeight = ChatWorkbenchPage.navigationHeight;
    const touchExtent = 44.0;
    final progress = (offset / (heading.height + 18)).clamp(0.0, 1.0);
    final start = ui.lerpDouble(heading.left, compactLeft, progress)!;
    final top = inset + ui.lerpDouble(
      navHeight + 12,
      (navHeight - touchExtent) / 2,
      progress,
    )!;
    final width = ui.lerpDouble(heading.width, compactWidth, progress)!;
    final height = ui.lerpDouble(heading.height, touchExtent, progress)!;
    final compactSize = OxThemeScope.of(context).typography.sp(14, max: 18);
    final size = ui.lerpDouble(heading.style.fontSize, compactSize, progress);
    return PositionedDirectional(
      start: start,
      top: top,
      width: width,
      height: height,
      child: Semantics(
        header: true,
        button: true,
        label: '会话标题：${heading.title}，点击重命名',
        onTap: _renameThread,
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _renameThread,
          child: ClipRect(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    heading.title,
                    maxLines: progress < 0.56 ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: heading.style.copyWith(fontSize: size),
                  ),
                ),
                if (progress < 0.55)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(start: 6),
                    child: Icon(
                      Icons.edit_outlined,
                      size: 15,
                      color: heading.iconColor.withValues(
                        alpha: 0.72 * (1 - progress / 0.55),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildThreadHeader(
    OxThemeTokens t, {
    required bool hasMessages,
    _ChatScrollHeading? heading,
  }) {
    final c = t.colors;
    final showProviderSetup = !_runtime.activeAgentUsesHarness &&
        !widget.providers.hasConfiguredProvider;
    final modelLabel = widget.providers.showChatHeaderModel
        ? _runtime.activeModelLabel
        : '';

    Future<void> onTitleTap() async {
      if (hasMessages) {
        await _renameThread();
      } else {
        if (widget.onOpenSessionSettings != null) {
          widget.onOpenSessionSettings!();
        } else {
          await _openSessionSheet();
        }
      }
    }

    final double titleScale = (t.typography.body.fontSize ?? 15.0) / 15.0;
    final double titleFontSize =
        ((hasMessages ? 21.0 : 26.0) * titleScale.clamp(0.90, 1.25));

    final model = modelLabel.isNotEmpty && !showProviderSetup
        ? Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              modelLabel,
              style: t.typography.mono.copyWith(
                fontSize: t.typography.sp(11.5, max: 15.0),
                color: c.canvasInk ?? c.contentSecondary,
              ),
            ),
          )
        : null;

    final activeTitle = _runtime.sessionLibraryTitle(_runtime.activeSession);
    final Widget titleWidget = Semantics(
      button: true,
      label: '会话标题：$activeTitle，点击${hasMessages ? '重命名' : '打开会话设置'}',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTitleTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      activeTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: t.typography.resolvedPageTitle.copyWith(
                        fontSize: titleFontSize,
                        height: 1.22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.45,
                        color: c.contentOnCanvas,
                      ),
                    ),
                  ),
                  if (hasMessages) ...[
                    const SizedBox(width: 6),
                    Icon(
                      Icons.edit_outlined,
                      size: 14.5,
                      color: (c.canvasInk ?? c.inkMuted).withValues(alpha: 0.72),
                    ),
                  ],
                ],
              ),
              ?model,
            ],
          ),
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: EdgeInsets.fromLTRB(
            0,
            hasMessages ? 12 : 14,
            0,
            hasMessages ? 12 : 8,
          ),
          margin: EdgeInsets.only(bottom: hasMessages ? 14 : 6),
          decoration: hasMessages
              ? BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: c.border.withValues(alpha: 0.48),
                      width: 0.6,
                    ),
                  ),
                )
              : null,
          child: heading == null
              ? titleWidget
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [SizedBox(height: heading.height), ?model],
                ),
        ),
        OxAnimatedSize(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_runtime.harnessMemoryNotice.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    _runtime.harnessMemoryNotice,
                    style: t.typography.bodyMuted,
                  ),
                ),
              if (_runtime.threadErrorMessage case final String error)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _buildErrorBanner(
                    t,
                    error,
                    showProviderAction: !_runtime.activeAgentUsesHarness &&
                        (hasMessages || !showProviderSetup),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyHeroBlock(OxThemeTokens t) {
    final c = t.colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OxStaggeredTitleReveal(
          transitionKey: _runtime.activeSession.id,
          lines: const <String>['当前会话暂无消息'],
          textAlign: TextAlign.center,
          style: t.typography.cardTitle.copyWith(
            fontWeight: FontWeight.w500,
            color: c.contentSecondary,
          ),
        ),
      ],
    );
  }

  Future<void> _openEmptyChatModelSetup(VoidCallback openProviders) async {
    final providers = widget.providers;
    if (providers.desktopHarnessHost == null) {
      openProviders();
      return;
    }
    if (ModalRoute.isCurrentOf(context) != true) return;
    final sessionId = _runtime.activeSessionId;
    final agentId = _runtime.activeSession.agentId;
    final choice = await OxSheet.show<_ChatConnectionSetup>(
      context,
      title: '选择连接方式',
      child: Builder(
        builder: (sheet) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            OxListTile(
              title: 'Provider',
              leading: const Icon(Icons.vpn_key_outlined),
              showChevron: true,
              onTap: () => Navigator.pop(sheet, _ChatConnectionSetup.provider),
            ),
            OxListTile(
              title: '本机 CLI',
              leading: const Icon(Icons.terminal_rounded),
              showChevron: true,
              showDivider: false,
              onTap: () =>
                  Navigator.pop(sheet, _ChatConnectionSetup.localHarness),
            ),
          ],
        ),
      ),
    );
    if (!mounted ||
        choice == null ||
        _runtime.activeSessionId != sessionId ||
        _runtime.activeSession.agentId != agentId) {
      return;
    }
    if (choice == _ChatConnectionSetup.provider) {
      openProviders();
    } else {
      await oxPushPage<bool>(
        context,
        HarnessConnectionPage(
          providers: providers,
          agentId: agentId,
          preferLocal: true,
        ),
      );
    }
  }

  Widget _buildEmptyQuickActions(OxThemeTokens t) {
    final openProviders = !_runtime.activeAgentUsesHarness &&
            !widget.providers.hasConfiguredProvider &&
            _runtime.composerModelSetupError == null
        ? widget.onOpenProviders
        : null;
    final openDevices = widget.onOpenDevices;
    if (openProviders == null && openDevices == null) {
      return const SizedBox.shrink();
    }

    final sp = t.spacing;
    return LayoutBuilder(
      builder: (context, constraints) {
        final labelSize = MediaQuery.textScalerOf(context).scale(
          t.typography.body.fontSize ?? 15,
        );
        final buttonMinWidth = labelSize * 4 + sp.lg * 2 + 24;
        final sideBySide = openProviders != null &&
            openDevices != null &&
            constraints.maxWidth >= buttonMinWidth * 2 + sp.sm;
        final buttonWidth = sideBySide
            ? (constraints.maxWidth - sp.sm) / 2
            : openProviders != null
                ? constraints.maxWidth
                : null;

        return Wrap(
          alignment: WrapAlignment.end,
          spacing: sp.sm,
          runSpacing: sp.xs,
          children: [
            if (openProviders != null)
              SizedBox(
                width: buttonWidth,
                child: OxButton(
                  label: '配置模型',
                  icon: Icons.vpn_key_outlined,
                  expanded: true,
                  onPressed: () => _openEmptyChatModelSetup(openProviders),
                ),
              ),
            if (openDevices != null)
              SizedBox(
                width: buttonWidth,
                child: OxButton(
                  label: '设备配对',
                  icon: Icons.devices_outlined,
                  tone: OxButtonTone.secondary,
                  expanded: buttonWidth != null,
                  onPressed: openDevices,
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildTopBar(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final currentLabel = _runtime.activeModelLabel;
    final modelLabel = currentLabel.isEmpty ? '未配置模型' : currentLabel;
    return Container(
      constraints: BoxConstraints(minHeight: sp.topBarHeight),
      padding: EdgeInsets.symmetric(
        horizontal: sp.pageHorizontal,
        vertical: sp.xs,
      ),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _openSessionSheet,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _runtime.sessionLibraryTitle(_runtime.activeSession),
                    style: t.typography.topBarTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    widget.providers.showChatHeaderModel
                        ? '${_runtime.activeAgentLabel} · $modelLabel'
                        : _runtime.activeAgentLabel,
                    style: t.typography.topBarSubtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          ),
          if (widget.onOpenSessionSettings != null)
            OxButton(
              label: '设置',
              tone: OxButtonTone.ghost,
              size: OxButtonSize.compact,
              onPressed: widget.onOpenSessionSettings,
            ),
          OxButton(
            label: '上下文',
            tone: OxButtonTone.ghost,
            size: OxButtonSize.compact,
            onPressed: widget.onOpenContextGov,
          ),
          Builder(
            builder: (anchor) => OxButton(
              label: '搜索',
              tone: OxButtonTone.ghost,
              size: OxButtonSize.compact,
              onPressed: () => findInConversation(
                origin: OxSearchOrigin.capture(anchor),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner(
    OxThemeTokens t,
    String errorText, {
    required bool showProviderAction,
    bool showSessionModelAction = false,
  }) {
    final sp = t.spacing;
    final canResend = !_requestInFlight &&
        _runtime.retryableFailedMessage != null;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: sp.md,
        vertical: sp.sm,
      ),
      decoration: BoxDecoration(
        color: t.colors.statusError.withValues(alpha: 0.09),
        borderRadius: t.radius.controlBorderRadius,
        border: Border.all(
          color: t.colors.statusError.withValues(alpha: 0.34),
          width: t.components.borderThin,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            errorText,
            style: t.typography.bodyMuted.copyWith(
              color: t.colors.statusError,
            ),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: sp.xs,
            runSpacing: sp.xs,
            children: [
              if (canResend)
                OxButton(
                  label: '重新发送',
                  tone: OxButtonTone.tintedCapsule,
                  size: OxButtonSize.compact,
                  onPressed: _runtime.resendFailedMessage,
                ),
              if (showSessionModelAction)
                OxButton(
                  label: '会话设置',
                  tone: OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: widget.onOpenSessionSettings ?? _openSessionSheet,
                )
              else if (showProviderAction && widget.onOpenProviders != null)
                OxButton(
                  label: '配置模型',
                  tone: OxButtonTone.secondary,
                  size: OxButtonSize.compact,
                  onPressed: widget.onOpenProviders,
                ),
              OxButton(
                label: '关闭',
                tone: OxButtonTone.ghost,
                size: OxButtonSize.compact,
                onPressed: () {
                  _runtime.lastErrorMessage = null;
                  setState(() {});
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  // 页边距由窗格负责，短消息和输入框也占据同一条居中的阅读轴。
  Widget _onReadingAxis(double width, Widget child) => Align(
    alignment: Alignment.topCenter,
    heightFactor: 1,
    child: SizedBox(width: width, child: child),
  );

  Widget _buildReadingBackdrop(BuildContext context, OxThemeTokens t) {
    if (!OxGlobalWallpaperScope.showsPhoto(context)) {
      return const SizedBox.shrink();
    }
    final c = t.colors;
    final paper = c.readingSurface.withAlpha(255);
    var tint = paper;
    if (!widget.providers.highContrast && !MediaQuery.highContrastOf(context)) {
      final extreme =
          OxContrastAudit.relativeLuminance(paper) >
              OxContrastAudit.relativeLuminance(c.contentPrimary)
          ? Colors.black
          : Colors.white;
      var lower = 0.0;
      var upper = 1.0;
      // 按照片最暗或最亮的像素求维持正文对比度的最低不透明度。
      for (var step = 0; step < 9; step++) {
        final opacity = (lower + upper) / 2;
        final background = OxContrastAudit.alphaComposite(
          paper.withValues(alpha: opacity),
          extreme,
        );
        if (OxContrastAudit.contrastRatio(c.contentPrimary, background) >=
                4.6 &&
            OxContrastAudit.contrastRatio(c.contentSecondary, background) >=
                3.2) {
          upper = opacity;
        } else {
          lower = opacity;
        }
      }
      tint = paper.withValues(alpha: upper);
    }

    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final height = math.max(1.0, constraints.maxHeight);
          final fade = math.min(28.0 / height, 0.25);
          return DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [1 - fade, 1],
                colors: [tint, tint.withAlpha(0)],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildMessageList(
    OxThemeTokens tokens,
    List<OxChatMessage> messages,
    double readingWidth,
    EdgeInsets padding, {
    _ChatScrollHeading? heading,
  }) {
    _lastMessageListPadding = padding;
    final owner = (
      sessionId: _runtime.activeSessionId,
      agentId: _runtime.activeSession.agentId,
    );
    final anchor = _searchAnchor;
    final query = widget.chatVisible && anchor?.session == owner.sessionId
        ? _runtime.messageRevealQuery
        : null;
    final revealEpoch = _runtime.messageRevealEpoch;
    Map<String, int>? positionsById;
    int? messagePosition(Key key) {
      if (key is! _ChatRowKey) return null;
      if (key.index < messages.length && messages[key.index].id == key.value) {
        return key.index + 1;
      }
      positionsById ??= {
        for (final (index, row) in messages.indexed) row.id: index + 1,
      };
      return positionsById![key.value];
    }

    Widget messageAt(BuildContext context, int index) {
      if (index == 0) {
        final older = !_runtime.multiSelect && _runtime.hasOlderHistory(owner.sessionId);
        return RepaintBoundary(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _onReadingAxis(
                readingWidth,
                _buildThreadHeader(tokens, hasMessages: true, heading: heading),
              ),
              if (older) _buildOlderHistoryRow(context, owner.sessionId),
            ],
          ),
        );
      }
      final message = messages[index - 1];
      // Keep the original index for history and search. The scheduling
      // instruction is visible only when the user explicitly locates it.
      if (message.isUser && message.inputSource == OxChatInputSource.workflow &&
          index < messages.length && messages[index].isContactReply &&
          messages[index].turnId == message.id &&
          !_runtime.multiSelect && message.id != _runtime.highlightedMessageId &&
          message.id != anchor?.message) {
        return SizedBox.shrink(key: _ChatRowKey(message.id, index - 1));
      }
      final previous = index > 1 ? messages[index - 2] : null;
      final sameSender = previous?.isUser == message.isUser &&
          previous?.inputSource != OxChatInputSource.workflow &&
          previous?.cardGreeting?.agentId == message.cardGreeting?.agentId &&
          previous?.sourceAuthorLabel == message.sourceAuthorLabel &&
          (message.isUser || previous?.modelLabel == message.modelLabel);
      final item = ListenableBuilder(
        listenable: identical(_runtime.activeStreamingReply, message)
            ? _runtime.replyDeltas
            : _settledMessageChanges,
        builder: (_, _) => _buildMessageItem(
          tokens,
          message,
          owner: owner,
          showSenderHeader: !sameSender,
          searchMatch: query != null && message.id == anchor?.message
              ? (query: query, insets: padding, epoch: revealEpoch)
              : null,
        ),
      );
      final gap = switch (widget.providers.chatDensity) {
        'compact' => 10.0,
        'relaxed' => 22.0,
        _ => 16.0,
      };
      return RepaintBoundary(
        key: _ChatRowKey(message.id, index - 1),
        child: Padding(
          padding: EdgeInsets.only(bottom: gap),
          child: _onReadingAxis(
            readingWidth,
            _initialMessageIds.contains(message.id)
                ? item
                : _ChatMessageEntrance(
                    key: ValueKey<String>('enter_${message.id}'),
                    child: item,
                  ),
          ),
        ),
      );
    }

    final anchorIndex = anchor == null
        ? -1
        : (anchor.index < messages.length &&
                  messages[anchor.index].id == anchor.message
              ? anchor.index
              : messages.indexWhere((message) => message.id == anchor.message));
    if (anchorIndex < 0) {
      return ListView.builder(
        controller: _scrollCtrl,
        addRepaintBoundaries: false,
        physics: _LatestReplyScrollPhysics(
          followsLatest: () => _canFollowLatest,
          readingCorrection: _readingBodyCorrection,
        ),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: padding,
        itemCount: messages.length + 1,
        itemBuilder: messageAt,
        findChildIndexCallback: messagePosition,
      );
    }

    // 零偏移处的命中行从顶栏下方开始，上下文连续排列。
    const targetSliver = ValueKey('search-target');
    return LayoutBuilder(
      builder: (_, constraints) => CustomScrollView(
        key: ValueKey((_boundSessionId, _readingViewportRevision)),
        controller: _scrollCtrl,
        physics: _LatestReplyScrollPhysics(
          followsLatest: () => _canFollowLatest,
          readingCorrection: _readingBodyCorrection,
        ),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        center: targetSliver,
        anchor: constraints.maxHeight <= padding.top
            ? 1.0
            : padding.top / constraints.maxHeight,
        semanticChildCount: messages.length + 1,
        slivers: [
          SliverPadding(
            padding: padding.copyWith(bottom: 0),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) => messageAt(context, anchorIndex - index),
                childCount: anchorIndex + 1,
                addRepaintBoundaries: false,
                semanticIndexCallback: (_, index) => anchorIndex - index,
                findChildIndexCallback: (key) {
                  final index = messagePosition(key);
                  return index != null && index <= anchorIndex
                      ? anchorIndex - index
                      : null;
                },
              ),
            ),
          ),
          SliverPadding(
            key: targetSliver,
            padding: padding.copyWith(top: 0),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) => messageAt(context, anchorIndex + 1 + index),
                childCount: messages.length - anchorIndex,
                addRepaintBoundaries: false,
                semanticIndexOffset: anchorIndex + 1,
                findChildIndexCallback: (key) {
                  final index = messagePosition(key);
                  return index != null && index > anchorIndex
                      ? index - anchorIndex - 1
                      : null;
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 归档会话顶部的“更早消息”入口。滚到顶部也会自动加载一页。
  Widget _buildOlderHistoryRow(BuildContext context, String sessionId) {
    final remaining = _runtime.olderHistoryCount(sessionId);
    final label = _loadingOlderHistory
        ? '正在载入更早的消息…'
        : remaining > 0
        ? '载入更早的消息（还有 $remaining 条）'
        : '载入更早的消息';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Center(
        child: TextButton(
          onPressed: _loadingOlderHistory ? null : _loadOlderHistory,
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
            textStyle: Theme.of(context).textTheme.labelMedium,
          ),
          child: Text(label),
        ),
      ),
    );
  }

  Future<void> _confirmDeleteMessages([OxChatMessage? single]) async {
    final runtime = _runtime;
    final session = runtime.activeSession;
    final agent = session.agentId;
    final ids = single == null ? runtime.selectedIds.toSet() : {single.id};
    Set<OxChatMessage> selected() =>
        runtime.messages.where((m) => ids.contains(m.id)).toSet();
    final targets = selected();
    if (ids.isEmpty || targets.length != ids.length ||
        (single != null && !targets.contains(single))) return;
    final stops = runtime.replyStoppedByDeleting(ids);
    final subject = single == null ? '已选中的 ${ids.length} 条消息' : '该条消息';
    final confirmed = await OxDialog.confirm(
      context,
      title: single == null ? '删除已选消息' : '删除消息',
      message: stops == null
          ? '将永久删除$subject，此操作不可恢复。'
          : '将结束本轮生成，并永久删除$subject。此操作不可恢复。',
      confirmLabel: '确认删除',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    final now = _runtime.replyStoppedByDeleting(ids);
    if (!identical(runtime, _runtime) ||
        !identical(session, runtime.activeSession) ||
        session.agentId != agent ||
        (now != null && now != stops) ||
        !setEquals(selected(), targets) ||
        (single == null &&
            (!runtime.multiSelect || !setEquals(runtime.selectedIds, ids)))) {
      OxToast.show(context, '对话或选择已变化，请重新选择。', tone: OxToastTone.error);
      return;
    }
    if (single == null) {
      runtime.deleteSelected();
    } else {
      runtime.deleteMessage(single.id);
    }
    OxToast.show(
      context,
      single == null ? '已删除 ${ids.length} 条消息' : '已删除消息',
      tone: OxToastTone.success,
    );
  }

  Widget _buildBatchBar(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: sp.sm, vertical: sp.xs),
      color: Color.alphaBlend(c.accentSoft, c.surfaceElevated.withAlpha(255)),
      child: OxBatchSelectionBar(
        selectionLabel: '已选 ${_runtime.selectedIds.length} 条',
        labelPadding: EdgeInsets.symmetric(horizontal: sp.md),
        actions: [
          OxButton(
            label: '全选',
            tone: OxButtonTone.ghost,
            size: OxButtonSize.compact,
            onPressed: _runtime.selectAll,
          ),
          OxButton(
            label: '导出',
            tone: OxButtonTone.secondary,
            size: OxButtonSize.compact,
            onPressed: _runtime.selectedIds.isEmpty
                ? null
                : () => _openExportSheet(selectedOnly: true),
          ),
          OxButton(
            label: '删除',
            tone: OxButtonTone.danger,
            size: OxButtonSize.compact,
            onPressed: _runtime.selectedIds.isEmpty
                ? null
                : () => _confirmDeleteMessages(),
          ),
          OxButton(
            label: '退出',
            tone: OxButtonTone.ghost,
            size: OxButtonSize.compact,
            onPressed: _runtime.clearMultiSelect,
          ),
        ],
      ),
    );
  }

  Widget _buildMessageItem(
    OxThemeTokens t,
    OxChatMessage m, {
    required ({String sessionId, String agentId}) owner,
    bool showSenderHeader = true,
    ({String query, EdgeInsets insets, int epoch})? searchMatch,
  }) {
    final c = t.colors;
    final sp = t.spacing;
    final selected = _runtime.selectedIds.contains(m.id);
    final isHighlighted = _runtime.highlightedMessageId == m.id;
    if (m.isUser && m.inputSource == OxChatInputSource.workflow) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: OxCard(
          padding: EdgeInsets.symmetric(
            horizontal: t.spacing.sm,
            vertical: t.spacing.xs,
          ),
          highlighted: selected || isHighlighted,
          onLongPress: () => _openMessageActionsSheet(m),
          onTap: _runtime.multiSelect
              ? () => _runtime.toggleSelect(m.id)
              : () => OxSheet.show<void>(
                  context,
                  title: '工作流任务',
                  bodyHandlesScroll: true,
                  child: OxExcerptReader(
                    text: m.text,
                    style: t.typography.body,
                    searchLabel: '查找执行指令',
                  ),
                ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.bolt_outlined, size: 18, color: c.brandPrimary),
              SizedBox(width: t.spacing.xs),
              Text('工作流任务', style: t.typography.label),
              const Icon(Icons.chevron_right_rounded, size: 16),
            ],
          ),
        ),
      );
    }
    final avatarsEnabled = widget.providers.showChatAvatars;
    final showAvatars = avatarsEnabled && showSenderHeader;
    final timestamp = widget.providers.showChatTimestamps
        ? m.timestampLabel
        : '';
    final recordedSource =
        !avatarsEnabled &&
            m.fromTranscript &&
            m.transcriptAuthor?.trim().isNotEmpty == true
        ? m.sourceAuthorLabel
        : null;
    final bubbleStyle = widget.providers.chatBubbleStyle;
    final activeAgent = _messageAgent(m);
    final userNick = m.sourceAuthorLabel ?? widget.providers.userNickname;
    final userAvatar = m.transcriptAuthor == null
        ? widget.providers.userAvatar
        : '';
    final avatarSize = widget.providers.chatAvatarSize.toDouble();
    final avatarRoundness = widget.providers.chatAvatarRoundness;
    final canPat =
        !_runtime.multiSelect && widget.chatVisible && !m.fromTranscript;
    final double bodySize = t.typography.body.fontSize ?? 15.0;
    final double metaSize = (bodySize * 0.78).clamp(11.0, 16.0);
    Widget messageTime() => Text(
      timestamp,
      style: t.typography.mono.copyWith(
        fontSize: (metaSize * 0.90).clamp(10.0, 14.0),
        color: c.contentSecondary,
      ),
    );
    Widget? compactMetadata;
    if (!avatarsEnabled) {
      if (showSenderHeader && recordedSource != null) {
        compactMetadata = ExcludeSemantics(
          child: Wrap(
            alignment: m.isUser ? WrapAlignment.end : WrapAlignment.start,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: sp.xs,
            runSpacing: sp.xs,
            children: [
              if (m.isUser && timestamp.isNotEmpty) messageTime(),
              Text(
                recordedSource,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: t.typography.label.copyWith(
                  fontSize: metaSize,
                  color: c.contentSecondary,
                ),
              ),
              if (!m.isUser && timestamp.isNotEmpty) messageTime(),
            ],
          ),
        );
      } else if (timestamp.isNotEmpty) {
        final time = messageTime();
        compactMetadata = recordedSource == null
            ? time
            : ExcludeSemantics(child: time);
      }
    }

    Widget withRecordedSource(Widget body) => recordedSource == null
        ? body
        : Semantics(
            container: true,
            explicitChildNodes: true,
            label: timestamp.isEmpty
                ? recordedSource
                : '$recordedSource，$timestamp',
            child: body,
          );

    final controller = widget.providers.themeController;
    final themeAppearance = controller.appearanceFor(t.brightness);
    final themeBubble = OxSkinProjection.chatBubble(
      config: themeAppearance,
      document: controller.committedDocument,
      tokens: t,
      outgoing: m.isUser,
    );
    final baseBubble = OxSkinProjection.defaultChatBubble(
      tokens: t,
      style: bubbleStyle,
      outgoing: m.isUser,
      skin: themeBubble,
    );
    final bubbleInk = OxSkinProjection.legacyBubbleInk(
      config: themeAppearance,
      document: controller.committedDocument,
      tokens: t,
      fill: baseBubble.color,
    );
    final bubbleStyleFields =
        controller.committedDocument?.components['bubble'];
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final resolvedRadius = baseBubble.borderRadius?.resolve(
      Directionality.of(context),
    );
    final double topStartRadius = (isRtl
            ? resolvedRadius?.topRight.x
            : resolvedRadius?.topLeft.x) ??
        0.0;
    final double bottomStartRadius = (isRtl
            ? resolvedRadius?.bottomRight.x
            : resolvedRadius?.bottomLeft.x) ??
        0.0;
    final double topEndRadius = (isRtl
            ? resolvedRadius?.topLeft.x
            : resolvedRadius?.topRight.x) ??
        0.0;
    final double bottomEndRadius = (isRtl
            ? resolvedRadius?.bottomLeft.x
            : resolvedRadius?.bottomRight.x) ??
        0.0;
    final bodyReading = t.typography.resolvedBodyReading;
    final bodyFontSize = bodyReading.fontSize ?? 15.5;
    final bodyLineHeight = bodyReading.height ?? 1.55;
    final hasVisibleBubble = bubbleStyle != 'minimal' ||
        baseBubble.color != null ||
        baseBubble.border != null;
    final contentInset = hasVisibleBubble
        ? EdgeInsets.symmetric(horizontal: sp.md)
        : EdgeInsets.zero;
    Widget matchedBody(Widget child, {required Object content}) {
      final match = searchMatch;
      if (match == null) return child;
      return OxChatSearchMatch(
        key: ValueKey((m.id, match.epoch)),
        query: match.query,
        layoutKey: (
          content,
          t.typography.resolvedBodyReading,
          m.isUser ? null : t.typography.mono,
        ),
        insets: match.insets,
        color: c.accent.withValues(alpha: 0.25),
        takeReveal: () {
          if (!mounted ||
              !widget.chatVisible ||
              _runtime.activeSessionId != owner.sessionId ||
              _runtime.messageRevealEpoch != match.epoch ||
              _runtime.highlightedMessageId != m.id ||
              _runtime.messageRevealQuery != match.query ||
              _positionedSearchMatchEpoch == match.epoch) {
            return false;
          }
          _positionedSearchMatchEpoch = match.epoch;
          return true;
        },
        child: child,
      );
    }

    Widget paintBubble(Widget child) {
      final surface = DecoratedBox(
        decoration: selected || isHighlighted
            ? baseBubble.copyWith(
                color: c.selectionBg,
                border: Border.all(color: c.brandPrimary, width: 1.3),
              )
            : baseBubble,
        child: Padding(
          padding: hasVisibleBubble
              ? contentInset.add(EdgeInsets.symmetric(vertical: sp.sm + 2))
              : EdgeInsets.zero,
          child: child,
        ),
      );
      if (themeBubble == null ||
          bubbleStyle == 'minimal' ||
          selected ||
          isHighlighted ||
          bubbleStyleFields is! Map ||
          bubbleStyleFields['style'] != 'frosted' ||
          t.glass.blurSigma <= 0 ||
          !OxGlassScope.allowsBlur(context)) {
        return surface;
      }
      final blur = t.glass.blurSigma;
      return ClipRRect(
        borderRadius: baseBubble.borderRadius!.resolve(
          Directionality.of(context),
        ),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: surface,
        ),
      );
    }

    if (m.isUser) {
      final quote = m.sentQuote;
      final content = OxMusicInvitation.splitMessage(
        quote?.bodyOf(m.text) ?? m.text,
      );
      final userOptical = OxChatOpticalMetrics.resolve(
        hasVisibleBubble: hasVisibleBubble,
        topStartRadius: topEndRadius,
        bottomStartRadius: bottomEndRadius,
        contentHorizontalPadding: sp.md,
        avatarSize: avatarSize,
        avatarRoundness: avatarRoundness,
        bodyFontSize: bodyFontSize,
        bodyLineHeight: bodyLineHeight,
        baseSpacing: sp.sm,
        actionBarOpticalTopInset: 0.0,
        trimReplyTopHalfLeading: !hasVisibleBubble &&
            showAvatars &&
            quote == null &&
            OxChatOpticalMetrics.startsWithPlainText(content.text),
        trimReplyBottomHalfLeading: false,
      );
      final userHeader = showAvatars
          ? Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 2,
              children: [
                if (timestamp.isNotEmpty) messageTime(),
                Text(
                  userNick,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.typography.label.copyWith(
                    fontSize: metaSize,
                    fontWeight: FontWeight.w600,
                    color: c.contentSecondary,
                  ),
                ),
                _ChatMessageAvatar(
                  name: userNick,
                  avatar: userAvatar,
                  size: avatarSize,
                  roundness: avatarRoundness,
                  onPat: canPat ? () => _patMessageAvatar(m) : null,
                ),
              ],
            )
          : compactMetadata;
      final messageBody = GestureDetector(
        onLongPress: () => _openMessageActionsSheet(m),
        onTap: _runtime.multiSelect ? () => _runtime.toggleSelect(m.id) : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (userHeader != null) ...[
              if (showAvatars && userOptical.avatarStartOffset != 0.0)
                Transform.translate(
                  offset: Offset(
                    userOptical.avatarStartOffset * (isRtl ? 1.0 : -1.0),
                    0,
                  ),
                  child: userHeader,
                )
              else
                userHeader,
              SizedBox(height: userOptical.gapAboveReply),
            ],
            Align(
              alignment: Alignment.centerRight,
              child: ConstrainedBox(
                constraints: bubbleStyle == 'minimal'
                    ? const BoxConstraints(minWidth: double.infinity)
                    : BoxConstraints(
                        maxWidth: math.min(
                          MediaQuery.sizeOf(context).width * 0.85,
                          360,
                        ),
                      ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: sp.sm,
                  children: [
                    if (quote != null ||
                        content.text.isNotEmpty ||
                        m.attachments.isNotEmpty ||
                        content.invitations.isEmpty)
                      paintBubble(
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: sp.sm,
                          children: [
                            if (quote != null)
                              OxQuoteBanner(
                                excerpt: quote.excerpt,
                                author: quote.author,
                                surfaceColor: c.surfaceElevated,
                                borderColor: c.borderDefault,
                                accentColor: c.brandPrimary,
                                textColor: c.contentPrimary,
                                mutedColor: c.inkMuted,
                                labelStyle: t.typography.label,
                                bodyStyle: t.typography.bodyMuted,
                                maxLines: 2,
                                onTap: _quoteAction(quote.sourceMessageId),
                              ),
                            if (content.text.isNotEmpty ||
                                (quote == null && m.attachments.isEmpty))
                              matchedBody(
                                Text(
                                  content.text.isEmpty ? '…' : content.text,
                                  style: t.typography.resolvedBodyReading
                                      .copyWith(
                                        color: selected || isHighlighted
                                            ? c.contentPrimary
                                            : bubbleInk ?? c.contentPrimary,
                                      ),
                                ),
                                content: content.text,
                              ),
                            if (m.attachments.isNotEmpty)
                              _buildAttachmentsWrap(m),
                          ],
                        ),
                      ),
                    for (final invitation in content.invitations)
                      OxMusicInvitationCard(
                        highlighted: selected || isHighlighted,
                        showChevron: !_runtime.multiSelect,
                        onTap: _runtime.multiSelect
                            ? () => _runtime.toggleSelect(m.id)
                            : () => _openMusicInvitation(invitation),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
      return withRecordedSource(messageBody);
    }

    final thinkingOpen = _expandedThinking.contains(m.id);
    final toolOpen = _expandedToolCards.contains(m.id);
    final isStreaming = m.deliveryState == 'streaming';
    final parkedTerminalReply = _runtime.parkedTerminalReplyFor(m);
    final hasReply =
        !m.isImageGenerationReply &&
        (!m.holdsStreamingText || m.displaySegments.isNotEmpty) &&
        !m.awaitingSegmentCommit &&
        m.text.trim().isNotEmpty;
    final failedInput =
        identical(_runtime.messages.lastOrNull, m) &&
            (m.deliveryState == 'failed' || m.deliveryState == 'interrupted')
        ? _runtime.retryableFailedMessage
        : null;
    final resendImplementation =
        failedInput?.inputSource == OxChatInputSource.planImplementation &&
        failedInput?.id == m.turnId;
    final messageModel = widget.providers.showChatAgentModel
        ? m.modelLabel
        : '';
    final hasThinking = m.thinkingText.trim().isNotEmpty;
    final isThinkingActive = hasThinking && m.receivingThought;
    final approvalPending = m.approvalStatus == OxApprovalStatus.pending;
    final hasToolCard = OxToolCallCard.showsFor(m);
    final harnessApproval = _runtime.harnessApprovalFor(m.id);
    final approval = approvalPending ? _runtime.approvalFor(m.id) : null;
    final hostApprovalPanel = approval != null && approval.tool == null
        ? OxApprovalPanel(
            key: ValueKey(harnessApproval?.id ?? m.id),
            title: harnessApproval?.title,
            detail: harnessApproval?.detail ?? '',
            embedded: true,
            state: switch ((
              harnessApproval?.submitting,
              harnessApproval?.error,
            )) {
              (true, _) => OxApprovalPanelState.submitting,
              (_, String()) => OxApprovalPanelState.retry,
              _ => OxApprovalPanelState.waiting,
            },
            statusMessage: harnessApproval?.error,
            onApprove: () => approval.decide(OxApprovalStatus.approved),
            onReject: () => approval.decide(OxApprovalStatus.rejected),
          )
        : null;
    final replyInk = selected || isHighlighted
        ? c.contentPrimary
        : bubbleInk ?? c.contentPrimary;
    Widget replySurface(Widget body, {int? segment}) {
      // 超长回复默认折起，正文超过阈值才出现展开入口；流式与多选时不折。
      Widget foldBody(Widget child, int? seg) {
        if (isStreaming || _runtime.multiSelect) return child;
        final text = m.visibleTextAt(DateTime.now().millisecondsSinceEpoch);
        // 代码块有自己的折叠与分页，长正文才折。
        if (text.length < _longReplyThreshold || text.contains('```')) {
          return child;
        }
        final key = seg == null ? m.id : '${m.id}#$seg';
        final expanded = _expandedLongReplies.contains(key);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (expanded)
              child
            else
              SizedBox(
                height: 320,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.topLeft,
                    maxHeight: double.infinity,
                    child: child,
                  ),
                ),
              ),
            TextButton(
              onPressed: () => setState(() {
                if (expanded) {
                  _expandedLongReplies.remove(key);
                } else {
                  _expandedLongReplies.add(key);
                }
              }),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, 32),
                foregroundColor: c.contentSecondary,
                textStyle: t.typography.label,
              ),
              child: Text(expanded ? '收起' : '展开全文'),
            ),
          ],
        );
      }
      final sticker = isStreaming ? null : m.reactionAt(segment);
      final surface = paintBubble(
        sticker == null ? foldBody(body, segment) : ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 42),
          child: Padding(
            padding: EdgeInsets.only(bottom: (20.0 - sp.sm - 2).clamp(0.0, 20.0)),
            child: foldBody(body, segment),
          ),
        ),
      );
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: isStreaming || _runtime.multiSelect
            ? null
            : () => _chooseMessageReaction(m, segment),
        child: sticker == null
            ? surface
            : Stack(
                children: [
                  // The touch target straddles the border, clear of the last line.
                  Padding(
                    padding: const EdgeInsets.only(bottom: 28),
                    child: surface,
                  ),
                  PositionedDirectional(
                    end: 4,
                    bottom: 0,
                    child: OxReplyReaction(
                      emoji: sticker,
                      onTap: _runtime.multiSelect ? null : () => _chooseMessageReaction(m, segment),
                    ),
                  ),
                ],
              ),
      );
    }

    Widget replySlot(Widget child) => Builder(
      key: const ValueKey('reply-slot'),
      builder: (context) {
        if (hasReply && identical(m, _runtime.messages.lastOrNull)) {
          _latestReplyBody = (message: m, context: context);
        }
        return child;
      },
    );

    final versions = _runtime.versionsForReply(m);
    final artifacts = <String, (OxWorkspaceArtifactLink, bool)>{
      for (final trace in m.toolChain)
        if (trace.workspaceArtifact case final link?
            when trace.resolvedOutcome == OxToolCallOutcome.success)
          link.id: (link, trace.toolName == OxAgentActivityTool.shareName),
    };
    final mcpConnections = [
      for (final trace in m.toolChain)
        if (_runtime.mcpConnectionViewFor(m, trace) case final connection?)
          (trace.id, connection),
    ];
    final credentialCards = [
      for (final trace in m.toolChain)
        if (_runtime.credentialRequestViewFor(m, trace) case final request?)
          (trace.id, request),
    ];
    final mcpElicitationCards = [
      for (final trace in m.toolChain)
        if (_runtime.mcpElicitationViewFor(m, trace) case final request?)
          (trace.id, request),
    ];
    final metaTokens = <String>[
      if (widget.providers.showChatTokenStats && m.hasLatency)
        m.formatLatency(fractionDigits: 1),
      if (widget.providers.showChatTokenStats && m.hasOutputUsage)
        '${m.outputTokens} tok',
    ].join(' · ');
    final replyStatus = !hasReply || parkedTerminalReply != null
        ? _buildReplyStatus(t, m, parkedTerminalReply)
        : null;

    final hasPreReplyBlocks =
        hasThinking ||
        hasToolCard ||
        mcpConnections.isNotEmpty ||
        credentialCards.isNotEmpty ||
        mcpElicitationCards.isNotEmpty;
    final hasPostReplyBlocks =
        (hasReply && replyStatus != null) ||
        artifacts.isNotEmpty ||
        (hasReply && isStreaming && !_runtime.multiSelect) ||
        (!m.isImageGenerationReply && m.attachments.isNotEmpty) ||
        (m.cardGreeting != null &&
            !_runtime.multiSelect &&
            _pendingQuote == null);
    final hasReplySurface =
        m.isImageGenerationReply ||
        m.awaitingSegmentCommit ||
        hasReply ||
        replyStatus != null;
    final replyStartsPlain =
        hasReply &&
        !m.isImageGenerationReply &&
        !m.awaitingSegmentCommit &&
        m.displaySegments.isEmpty &&
        OxChatOpticalMetrics.startsWithPlainText(m.text);
    final replyEndsPlain =
        hasReply &&
        !m.isImageGenerationReply &&
        !m.awaitingSegmentCommit &&
        m.displaySegments.isEmpty &&
        OxChatOpticalMetrics.endsWithPlainText(m.text);
    final optical = OxChatOpticalMetrics.resolve(
      hasVisibleBubble: hasVisibleBubble,
      topStartRadius: topStartRadius,
      bottomStartRadius: bottomStartRadius,
      contentHorizontalPadding: sp.md,
      avatarSize: avatarSize,
      avatarRoundness: avatarRoundness,
      bodyFontSize: bodyFontSize,
      bodyLineHeight: bodyLineHeight,
      baseSpacing: sp.sm,
      actionBarOpticalTopInset:
          OxMessageActionBar.opticalTopInsetFor(t.typography.label),
      trimReplyTopHalfLeading:
          !hasVisibleBubble && showAvatars && !hasPreReplyBlocks && replyStartsPlain,
      trimReplyBottomHalfLeading:
          !hasVisibleBubble && !hasPostReplyBlocks && replyEndsPlain,
    );

    final avatarHeaderRow = showAvatars
        ? Row(
            children: [
              _ChatMessageAvatar(
                name: activeAgent.name,
                avatar: activeAgent.avatar,
                size: avatarSize,
                roundness: avatarRoundness,
                isAssistant: true,
                onPat: canPat && !activeAgent.archived
                    ? () => _patMessageAvatar(m)
                    : null,
              ),
              SizedBox(width: sp.sm),
              Expanded(
                child: Wrap(
                  spacing: sp.sm,
                  runSpacing: sp.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      activeAgent.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.typography.label.copyWith(
                        fontSize: (metaSize * 1.04).clamp(11.5, 17.0),
                        fontWeight: FontWeight.w600,
                        color: c.contentPrimary,
                      ),
                    ),
                    if (messageModel.isNotEmpty)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: c.surfaceSubtle,
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                            color: c.borderSubtle,
                            width: 0.7,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          child: Text(
                            messageModel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.typography.mono.copyWith(
                              fontSize: (metaSize * 0.84).clamp(9.5, 13.5),
                              color: c.contentSecondary,
                            ),
                          ),
                        ),
                      ),
                    if (timestamp.isNotEmpty) messageTime(),
                  ],
                ),
              ),
            ],
          )
        : null;

    final assistantHeader = avatarHeaderRow != null
        ? (optical.avatarStartOffset != 0.0
            ? Transform.translate(
                offset: Offset(
                  optical.avatarStartOffset * (isRtl ? -1.0 : 1.0),
                  0,
                ),
                child: avatarHeaderRow,
              )
            : avatarHeaderRow)
        : compactMetadata;

    final assistantChildren = <Widget>[
      if (assistantHeader != null) assistantHeader,
      if (hasThinking)
        OxThinkingCard(
          key: const ValueKey('reasoning'),
          thinkingText: m.thinkingText,
          expanded: thinkingOpen,
          isStreamingThinking: isThinkingActive,
          onToggle: () => setState(() {
            thinkingOpen
                ? _expandedThinking.remove(m.id)
                : _expandedThinking.add(m.id);
          }),
        ),
      if (hasToolCard)
        _buildToolCallCard(
          t,
          m,
          approval: approval?.tool == null ? null : approval,
          harnessApproval: hostApprovalPanel,
          expanded: toolOpen,
          highlighted: isHighlighted,
          onToggle: () => setState(() {
            toolOpen
                ? _expandedToolCards.remove(m.id)
                : _expandedToolCards.add(m.id);
          }),
        ),
      for (final (id, connection) in mcpConnections)
        _buildMcpConnectionCard(id, connection),
      for (final (id, request) in credentialCards)
        _buildCredentialRequestCard(id, request),
      for (final (id, request) in mcpElicitationCards)
        _buildMcpElicitationCard(id, request),
      if (hasReplySurface)
        replySlot(
          m.isImageGenerationReply
              ? IgnorePointer(
                  key: ValueKey('generated_image_${m.id}'),
                  ignoring: _runtime.multiSelect,
                  child: OxImageGenerationCard(
                    message: m,
                    motionVisible: widget.chatVisible,
                    onCancel: _streamingThisSession ? _runtime.stopStream : null,
                    onRetry: _requestInFlight
                        ? null
                        : () {
                            unawaited(
                              _runtime.retryImageGeneration(
                                m.id,
                                sessionId: _runtime.activeSessionId,
                              ),
                            );
                          },
                    onRegenerate: _requestInFlight
                        ? null
                        : () => _openImageGenerationSheet(source: m),
                  ),
                )
              : m.awaitingSegmentCommit
              ? OxChatTurnStatus(
                  label: '回复待保存',
                  icon: Icons.save_outlined,
                  motionVisible: widget.chatVisible,
                  action: (
                    label: '重试保存回复',
                    onPressed: _runtime.checkpointActiveReply,
                  ),
                )
              : hasReply
              ? matchedBody(
                  m.displaySegments.isNotEmpty
                      ? OxScheduledReply(
                          key: ValueKey('segments_${m.id}'),
                          segments: m.displaySegments,
                          waiting: (remaining) => _replyPacingStatus(
                            t, m, remaining,
                          ),
                          receiving: isStreaming,
                          onReveal: _scheduleFollowLatest,
                          buildSegment: (text, index) => replySurface(
                            _buildReply(
                              t,
                              m,
                              text,
                              streaming: false,
                              segmentIndex: index,
                              bodyColor: replyInk,
                            ),
                            segment: index,
                          ),
                        )
                      : replySurface(
                          _buildReply(
                            t,
                            m,
                            m.text,
                            streaming: isStreaming,
                            bodyColor: replyInk,
                          ),
                        ),
                  content: (m.text, m.displaySegments, isStreaming),
                )
              : Padding(padding: contentInset, child: replyStatus!),
        ),
      if (hasReply && replyStatus != null)
        Padding(padding: contentInset, child: replyStatus),
      for (final (link, shared) in artifacts.values)
        OxFadeSlideIn(
          key: ValueKey(('artifact', link.id)),
          child: OxCard(
            padding: EdgeInsets.zero,
            child: OxListTile(
              title: link.path,
              horizontalPadding: sp.md,
              leading: Icon(
                Icons.auto_stories_outlined,
                size: 20,
                color: c.brandPrimary,
              ),
              showChevron: true,
              showDivider: false,
              onTap: _runtime.multiSelect || !widget.chatVisible
                  ? null
                  : () => _openWorkspaceArtifact(
                      m,
                      link,
                      owner: owner,
                      shared: shared,
                    ),
            ),
          ),
        ),
      if (hasReply && isStreaming && !_runtime.multiSelect)
        OxButton(
          label: 'Markdown 预览',
          icon: Icons.article_outlined,
          tone: OxButtonTone.ghost,
          size: OxButtonSize.compact,
          onPressed: () => _openMarkdownPreview(m),
        ),
      if (!m.isImageGenerationReply && m.attachments.isNotEmpty)
        _buildAttachmentsWrap(m),
      if (m.cardGreeting != null &&
          !_runtime.multiSelect &&
          _pendingQuote == null)
        ListenableBuilder(
          listenable: _inputCtrl,
          builder: (context, _) => _runtime.cardGreetingChoices(m).isEmpty
              ? const SizedBox.shrink()
              : OxButton(
                  label: '更换开场白',
                  icon: Icons.swap_horiz_rounded,
                  size: OxButtonSize.compact,
                  tone: OxButtonTone.ghost,
                  onPressed: () => _chooseGreeting(m),
                ),
        ),
    ];

    final showActionBar = hasReply && !isStreaming;
    final actionBarWidget = showActionBar
        ? OxMessageActionBar(
            flushStart: true,
            opticalStartInset: optical.actionBarOpticalStartInset,
            textToCopy: '',
            showCopyAction: false,
            timestampLabel: avatarsEnabled && !showAvatars ? timestamp : '',
            statusLabel: parkedTerminalReply == null
                ? _replyEndLabel(m)
                : null,
            metaLabel: metaTokens.isNotEmpty ? metaTokens : null,
            foregroundColor: c.contentSecondary,
            successColor: c.statusSuccess,
            badgeBackgroundColor: c.contentPrimary,
            badgeTextColor: c.surface,
            labelStyle: t.typography.label,
            monoStyle: t.typography.mono,
            actions: _runtime.multiSelect
                ? const []
                : <OxMessageQuickAction>[
                  OxMessageQuickAction(
                    icon: Icons.select_all_rounded,
                    label: '选择文本',
                    onTap: () => _openReplySelection(m),
                    iconOnly: true,
                  ),
                  if (m.isModelHistory && parkedTerminalReply == null)
                    OxMessageQuickAction(
                      icon: Icons.refresh_rounded,
                      label: resendImplementation
                          ? '重新发送'
                          : _regenerateLabel(m, compact: true),
                      iconOnly: true,
                      onTap: _requestInFlight
                          ? null
                          : resendImplementation
                          ? _runtime.resendFailedMessage
                          : () => _runtime.regenerateMessage(m.id),
                    ),
                  OxMessageQuickAction(
                    icon: Icons.format_quote_rounded,
                    label: '引用',
                    onTap: () => _setPendingQuote(m),
                    iconOnly: true,
                  ),
                  if (versions.length > 1)
                    OxMessageQuickAction(
                      icon: Icons.compare_arrows_rounded,
                      label:
                          '${versions.indexWhere((v) => v.selected) + 1}/${versions.length}',
                      semanticLabel:
                          '分支 ${versions.indexWhere((v) => v.selected) + 1}/${versions.length}',
                      onTap: () => _openBranchesSheet(m),
                      iconOnly: false,
                    ),
                  OxMessageQuickAction(
                    icon: Icons.more_horiz_rounded,
                    label: '更多',
                    onTap: () => _openMessageActionsSheet(m),
                    iconOnly: true,
                  ),
                ],
          )
        : null;

    final spacedAssistantChildren = <Widget>[];
    for (var i = 0; i < assistantChildren.length; i++) {
      if (i > 0) {
        final double gap =
            (i == 1 && assistantHeader != null && !hasPreReplyBlocks && hasReplySurface)
                ? optical.gapAboveReply
                : sp.sm;
        spacedAssistantChildren.add(SizedBox(height: gap));
      }
      spacedAssistantChildren.add(assistantChildren[i]);
    }
    if (actionBarWidget != null) {
      if (spacedAssistantChildren.isNotEmpty) {
        final double gap = !hasPostReplyBlocks && hasReplySurface
            ? optical.gapBelowReply
            : sp.sm;
        if (gap > 0) {
          spacedAssistantChildren.add(SizedBox(height: gap));
        }
      }
      spacedAssistantChildren.add(
        optical.actionBarVerticalTranslate != 0.0
            ? Transform.translate(
                offset: Offset(0, optical.actionBarVerticalTranslate),
                child: actionBarWidget,
              )
            : actionBarWidget,
      );
    }

    final messageBody = GestureDetector(
      behavior: HitTestBehavior.translucent,
      onLongPress: () => _openMessageActionsSheet(m),
      onTap: _runtime.multiSelect ? () => _runtime.toggleSelect(m.id) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: spacedAssistantChildren,
      ),
    );
    return withRecordedSource(messageBody);
  }

  VoidCallback? _quoteAction(String sourceMessageId) {
    bool hasSource() =>
        !_runtime.multiSelect &&
        _runtime.messages.any((message) => message.id == sourceMessageId);
    if (!hasSource()) return null;
    final selection = _runtime.sessionSelectionRevision;
    return () {
      if (_runtime.sessionSelectionRevision != selection || !hasSource()) return;
      if (widget.onOpenQuotedMessage case final open?) {
        open(sourceMessageId);
      } else {
        _runtime.revealMessage(sourceMessageId);
      }
    };
  }

  static final _invalidWebTarget = RegExp(r'[\x00-\x1f\x7f\\]');

  static Uri? _webAddress(String target) {
    if (_invalidWebTarget.hasMatch(target)) return null;
    final uri = Uri.tryParse(target);
    if (uri == null || !uri.isScheme('https') && !uri.isScheme('http') ||
        uri.host.isEmpty || uri.userInfo.isNotEmpty) {
      return null;
    }
    return uri;
  }

  Future<void> _openMusicInvitation(OxMusicInvitation invitation) async {
    final link = invitation.uri.toString();
    if (!Platform.isAndroid) {
      await _openReplyLink(link);
      return;
    }
    await OxSheet.show<void>(
      context,
      title: OxMusicInvitation.title,
      child: Builder(
        builder: (sheet) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: OxThemeScope.of(sheet).spacing.md,
          children: [
            const OxMusicPlaybackPanel(),
            OxButton(
              label: '在网易云打开邀请',
              expanded: true,
              icon: Icons.open_in_new_rounded,
              onPressed: () => _openReplyLink(link, source: sheet),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openReplyLink(String target, {BuildContext? source}) async {
    final uri = _webAddress(target);
    if (uri == null || _runtime.multiSelect) return;
    final session = _runtime.activeSessionId;
    try {
      if (await widget.openWebLink?.call(uri) == true) return;
      if (!mounted || session != _runtime.activeSessionId) return;
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } on Exception {
      // 系统没有可用的网页处理程序时，仍可复制地址。
    }
    if (!mounted || session != _runtime.activeSessionId) return;
    final routeContext = source ?? context;
    if (!routeContext.mounted || ModalRoute.isCurrentOf(routeContext) == false) {
      return;
    }
    await OxSheet.show<void>(
      routeContext,
      title: '无法打开网页',
      child: Builder(builder: (sheet) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SelectableText(uri.toString()),
          SizedBox(height: OxThemeScope.of(sheet).spacing.md),
          OxButton(
            label: '复制网址',
            icon: Icons.copy_rounded,
            onPressed: () async {
              try {
                await Clipboard.setData(ClipboardData(text: uri.toString()));
              } on Exception {
                if (sheet.mounted) OxToast.show(sheet, '复制失败，请重试');
                return;
              }
              if (sheet.mounted) Navigator.pop(sheet);
            },
          ),
        ],
      )),
    );
  }

  Future<void> _openWorkspaceArtifact(
    OxChatMessage reply,
    OxWorkspaceArtifactLink link, {
    required ({String sessionId, String agentId}) owner,
    required bool shared,
  }) async {
    final providers = widget.providers;
    final revision = _runtime.sessionSelectionRevision;
    bool ownsReply() =>
        mounted &&
        widget.chatVisible &&
        !_runtime.multiSelect &&
        identical(widget.providers, providers) &&
        _runtime.sessionSelectionRevision == revision &&
        _runtime.activeSessionId == owner.sessionId &&
        _runtime.activeSession.agentId == owner.agentId &&
        _runtime.messages.contains(reply);
    if (!ownsReply()) return;

    VoidCallback? sourceAction(OxWorkspaceArtifactSource source) {
      if (!ownsReply() ||
          source.agentId != owner.agentId ||
          source.sessionId.isEmpty ||
          source.sessionId == owner.sessionId ||
          providers.activeAgentById(source.agentId) == null) {
        return null;
      }
      final reading = _runtime.locateMessageForReading(
        agentId: source.agentId,
        sessionId: source.sessionId,
        messageId: source.messageId,
      );
      if (reading == null ||
          reading.archived ||
          reading.message.isUser ||
          !reading.message.toolChain.any(
            (trace) =>
                trace.toolName == OxWorkspacePublish.name &&
                trace.resolvedOutcome == OxToolCallOutcome.success &&
                trace.workspaceArtifact?.id == link.id &&
                trace.workspaceArtifact?.path == link.path,
          )) {
        return null;
      }
      return () {
        _runtime.switchSession(source.sessionId);
        if (_runtime.activeSessionId == source.sessionId &&
            _runtime.activeSession.agentId == source.agentId &&
            _runtime.messages.contains(reading.message)) {
          _runtime.revealMessage(reading.message.id);
        }
      };
    }

    await showOxWorkspaceArtifact(
      context,
      providers: providers,
      path: link.path,
      publicationId: link.id,
      expectedAgentId: owner.agentId,
      sourceChanges: shared ? Listenable.merge([_runtime, providers]) : null,
      sourceAction: shared ? sourceAction : null,
    );
  }

  Future<void> _openMarkdownPreview(
    OxChatMessage message, {
    int? fenceOrdinal,
    ({String text, int index})? segment,
  }) async {
    if (_runtime.multiSelect) return;
    final providers = widget.providers;
    final workspace = providers.workspaceStore;
    final owner = _runtime.activeSession;
    final agent = owner.agentId;
    final revision = _runtime.sessionSelectionRevision;
    final replySegments = message.displaySegments;
    final wholeReply = !message.isUser && fenceOrdinal == null && segment == null;
    OxChatMessage? currentReply() {
      if (!mounted ||
          !identical(widget.providers, providers) ||
          _runtime.sessionSelectionRevision != revision ||
          _runtime.activeSessionId != owner.id ||
          _runtime.activeSession.agentId != agent) {
        return null;
      }
      return _runtime.messagesOf(owner.id)
          .where((row) => row.id == message.id).firstOrNull;
    }

    String? digestedMarkdown;
    late String digest;
    OxWorkspaceArtifactSource artifactSource(String markdown) {
      if (digestedMarkdown != markdown) {
        digest = OxHarnessDigest.sha256Hex(markdown);
        digestedMarkdown = markdown;
      }
      return (
        agentId: agent,
        sessionId: owner.id,
        messageId: message.id,
        digest: digest,
      );
    }

    bool canUseArtifact(String markdown) {
      final current = currentReply();
      return current != null &&
          widget.chatVisible &&
          current.approvalStatus != OxApprovalStatus.pending &&
          current.deliveryState == 'sent' &&
          current.text == markdown &&
          current.visibleTextAt(DateTime.now().millisecondsSinceEpoch) == markdown;
    }

    await showOxLiveMarkdown(
      context,
      listenable: Listenable.merge([_runtime, providers, if (wholeReply) workspace]),
      showPlanBlocks: fenceOrdinal == null,
      readSnapshot: () {
        final current = currentReply();
        if (current == null) return null;
        final now = DateTime.now().millisecondsSinceEpoch;
        if (segment != null &&
            (!identical(current.displaySegments, replySegments) ||
                current.displaySegments[segment.index].availableAt > now)) {
          return null;
        }
        final source = segment?.text ?? current.visibleTextAt(now);
        final fence = fenceOrdinal == null
            ? null
            : OxEditorialMarkdown.markdownFenceAt(source, fenceOrdinal);
        if (fenceOrdinal != null && fence == null) return null;
        final nextUpdate = segment == null
            ? current.displaySegments
                .where((item) => item.availableAt > now)
                .firstOrNull?.availableAt
            : null;
        final waitingForApproval =
            current.approvalStatus == OxApprovalStatus.pending;
        final reconnecting = wholeReply &&
            _runtime.phase == OxStreamPhase.reconnecting &&
            identical(_runtime.activeStreamingReply, current);
        final canSaveArtifact = wholeReply &&
            !waitingForApproval &&
            current.deliveryState == 'sent' &&
            nextUpdate == null &&
            source == current.text;
        return OxLiveMarkdownSnapshot(
          text: fence?.text ?? source,
          statusLabel: reconnecting ? _reconnectStatusLabel : null,
          nextUpdateAt: nextUpdate,
          canSaveArtifact: canSaveArtifact,
          artifactSaved: canSaveArtifact &&
              workspace.findArtifactBySource(artifactSource(source), source) != null,
          status: switch (current.deliveryState) {
            'streaming' when fence?.closed == true => OxLiveMarkdownStatus.done,
            'streaming' => OxLiveMarkdownStatus.generating,
            'interrupted' => OxLiveMarkdownStatus.interrupted,
            'failed' => OxLiveMarkdownStatus.failed,
            _ when waitingForApproval => OxLiveMarkdownStatus.waitingForApproval,
            _ => OxLiveMarkdownStatus.done,
          },
        );
      },
      canOpenLink: (target) => _webAddress(target) != null,
      onTapLink: (source, target) => _openReplyLink(target, source: source),
      onSaveArtifact: wholeReply
          ? (markdown) async {
              void checkCurrent() {
                if (!canUseArtifact(markdown)) {
                  throw const FormatException('原回复已更改，请重新打开预览');
                }
              }
              checkCurrent();
              final title =
                  owner.title.replaceAll(RegExp(r'[\x00-\x1f\x7f/\\]'), ' ').trim();
              final base = title.isEmpty
                  ? '对话作品'
                  : String.fromCharCodes(title.runes.take(64));
              final name = '$base.md';
              OxWorkspaceDocuments.validateVersion(name, markdown, bom: false);
              await providers.saveWorkspaceFile(
                OxWorkspaceFile(
                  path: name,
                  origin: OxWorkspaceOrigin.snapshotReadOnly,
                  content: markdown,
                  isArtifact: true,
                  artifactSource: artifactSource(markdown),
                ),
                newCopy: true,
                reuseArtifactSource: true,
                checkCurrent: checkCurrent,
              );
            }
          : null,
      onOpenArtifact: wholeReply
          ? (sheet, markdown) async {
              if (!canUseArtifact(markdown) ||
                  ModalRoute.of(sheet)?.isCurrent == false) {
                return;
              }
              final file = workspace.findArtifactBySource(
                artifactSource(markdown), markdown,
              );
              if (file == null) {
                OxToast.show(sheet, '这份作品已更改或移除。');
                return;
              }
              await showOxWorkspaceArtifact(
                sheet,
                providers: providers,
                path: file.path,
                ownerId: file.ownerId,
                expectedSource: file.artifactSource,
              );
            }
          : null,
    );
  }

  Widget _buildReply(
    OxThemeTokens t,
    OxChatMessage message,
    String text, {
    required bool streaming,
    int? segmentIndex,
    Color? bodyColor,
  }) {
    return OxEditorialMarkdown(
      key: const ValueKey('reply-text'),
      text: text,
      buildPlanQuestionnaire: (questions) {
        final handoff = streaming || !widget.chatVisible
            ? null
            : _runtime.planClarificationFor(message, questions);
        return SelectionContainer.disabled(
          child: OxPlanAskCard(
            key: ValueKey((message.id, _runtime.sessionSelectionRevision, questions.source)),
            questions: questions,
            streaming: streaming,
            onSubmit: handoff == null
                ? null
                : (answers, onConfirmed) =>
                    _confirmPlanClarification(handoff, questions, answers, onConfirmed),
          ),
        );
      },
      wrapPlanBlock: (body, markdown) {
        final handoff = streaming
            ? null
            : _runtime.planImplementationFor(message, markdown);
        return OxPlanBlock(
          body,
          onStart: handoff == null
              ? null
              : () => _confirmPlanImplementation(handoff),
        );
      },
      canOpenLink: (target) => _webAddress(target) != null,
      onTapLink: _runtime.multiSelect ? null : _openReplyLink,
      onOpenMarkdown: _runtime.multiSelect ? null : (ordinal) =>
          _openMarkdownPreview(
            message,
            fenceOrdinal: ordinal,
            segment: segmentIndex == null ? null : (text: text, index: segmentIndex),
          ),
      onOpenCode: (language, code) => OxSheet.show<void>(
        context,
        title: language,
        bodyHandlesScroll: true,
        child: OxExcerptReader(
          text: code,
          style: t.typography.mono,
          searchLabel: '查找代码',
          searchShortText: true,
        ),
      ),
      streaming: streaming,
      theme: buildOxReplyMarkdownTheme(t, bodyColor: bodyColor),
    );
  }

  Future<bool?> _confirmPlanClarification(
    OxChatPlanClarification handoff,
    OxPlanQuestionnaire questions,
    Map<String, String> answers,
    VoidCallback onConfirmed,
  ) async {
    bool isCurrent() => mounted && widget.chatVisible && handoff.isCurrent(_runtime);
    if (!isCurrent()) return false;
    final payload = questions.answerMessage(answers);
    if (payload == null) return false;
    final changes = Listenable.merge([
      _runtime, widget.providers, widget.providers.operitPromptPipeline?.grants,
    ]);
    var current = true;
    void checkTarget() => current = current && isCurrent();
    changes.addListener(checkTarget);
    final bool confirmed;
    try {
      confirmed = await OxDialog.confirm(
        context,
        title: '确认发送答复',
        message: payload,
        confirmLabel: '发送答复',
      );
    } finally {
      changes.removeListener(checkTarget);
    }
    if (!confirmed) return null;
    if (!current || !isCurrent()) return false;
    final revision = _runtime.sessionSelectionRevision;
    onConfirmed();
    final sent = await _runtime.submitPlanClarification(handoff, answers);
    if (sent && mounted && widget.chatVisible &&
        _runtime.sessionSelectionRevision == revision) {
      OxToast.show(context, '答复已发送', tone: OxToastTone.success);
    }
    return sent;
  }

  Future<void> _confirmPlanImplementation(OxChatPlanImplementation handoff) async {
    if (!widget.chatVisible || !handoff.isCurrent(_runtime)) return;
    final session = _runtime.activeSessionId;
    final changes = Listenable.merge([_runtime, widget.providers]);
    var current = true;
    void checkTarget() => current = current && handoff.isCurrent(_runtime);
    changes.addListener(checkTarget);
    final bool confirmed;
    try {
      confirmed = await OxDialog.confirm(
        context,
        title: '确认开始实施',
        message: '关闭本会话的计划提示，并发送卡片中的完整计划正文。输入框草稿会保留，工具调用沿用会话审批设置。',
        confirmLabel: '发送实施指令',
      );
    } finally {
      changes.removeListener(checkTarget);
    }
    if (!confirmed || !mounted || !widget.chatVisible) return;
    if (!current || !handoff.isCurrent(_runtime)) {
      OxToast.show(context, '会话或计划已更改，请重新确认。');
      return;
    }
    final accepted = await _runtime.startPlanImplementation(handoff);
    if (!accepted && mounted && _runtime.activeSessionId == session) {
      OxToast.show(context, _runtime.errorForSession(session) ?? '实施指令未发送。');
    }
  }

  Widget _replyPacingStatus(
    OxThemeTokens t, OxChatMessage reply, int remaining,
  ) {
    final receiving = reply.holdsStreamingText;
    if (remaining == 0 &&
        (_runtime.phase == OxStreamPhase.reconnecting ||
            reply.receivingThought ||
            reply.approvalStatus == OxApprovalStatus.pending ||
            reply.toolChain.any((s) => !s.resolvedOutcome.isTerminal))) {
      return const SizedBox.shrink();
    }
    return Wrap(
      spacing: t.spacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            remaining > 0 ? '还有 $remaining 段已收到' : '正在输入…',
            style: t.typography.bodyMuted,
          ),
        ),
        OxButton(
          label: receiving ? '连续显示' : '立即显示',
          size: OxButtonSize.compact,
          tone: OxButtonTone.ghost,
          onPressed: () {
            if (_runtime.revealReplyNow(reply)) _scheduleFollowLatest();
          },
        ),
      ],
    );
  }

  Widget? _buildReplyStatus(
    OxThemeTokens t,
    OxChatMessage message,
    OxParkedTerminalReply? parked,
  ) {
    if (parked != null) {
      return Column(
        key: const ValueKey('parked-terminal-reply'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              message.terminalStopLabel ?? '电脑回复待续收',
              style: t.typography.bodyMuted,
            ),
          ),
          if (!_runtime.multiSelect && !message.waitingForTerminalStop)
            OxButton(
              label: '继续接收',
              icon: Icons.sync_rounded,
              tone: OxButtonTone.secondary,
              size: OxButtonSize.compact,
              onPressed: () {
                if (!widget.chatVisible ||
                    !_runtime.isParkedTerminalReplyCurrent(parked)) {
                  return;
                }
                _inputFocusNode.unfocus();
                unawaited(showTerminalReconnect(
                  context,
                  widget.providers,
                  _runtime,
                  parked.session,
                  pending: parked,
                ));
              },
            ),
        ],
      );
    }
    if (message.holdsStreamingText && message.text.trim().isNotEmpty) {
      return _replyPacingStatus(t, message, 0);
    }
    final label = _replyEndLabel(message) ??
        (message.deliveryState == 'sent' &&
                message.approvalStatus != OxApprovalStatus.pending &&
                message.toolChain.isEmpty &&
                message.terminalActivity.isEmpty
            ? '未收到正文'
            : null);
    if (label == null) return null;
    final status = Text(label, style: t.typography.bodyMuted);
    final action = message.terminalWaitEnded || message.hostTurnInterrupted
        ? null
        : _emptyReplyRecovery(message);
    return KeyedSubtree(
      key: ValueKey(label),
      child: action == null
          ? status
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [status, const SizedBox(height: 4), action],
            ),
    );
  }

  String? _replyEndLabel(OxChatMessage message) {
    if (message.terminalWaitEnded) return '已结束本机等待';
    if (message.terminalStopLabel case final label?) return label;
    if ((message.hostTurnInterrupted || _runtime.activeSession.usesDesktopSettings) &&
        (message.deliveryState == 'interrupted' || message.deliveryState == 'failed') &&
        message.harnessError.isNotEmpty) {
      return message.harnessError;
    }
    return message.providerEndLabel ?? switch (message.deliveryState) {
        'interrupted' => '已停止生成',
        'failed' => '回复失败',
        _ => null,
      };
  }

  String _regenerateLabel(OxChatMessage message, {bool compact = false}) {
    if (_runtime.canResendTerminalReply(message)) return '重新发送';
    if (_runtime.activeSession.usesDesktopSettings) return '新建分支';
    return compact ? '重生成' : '重新生成';
  }

  Widget? _emptyReplyRecovery(OxChatMessage message) {
    if (_runtime.multiSelect ||
        _requestInFlight ||
        _runtime.isCompacting ||
        !message.isModelHistory) {
      return null;
    }
    final messages = _runtime.messages;
    final replyIndex = messages.indexOf(message);
    if (replyIndex <= 0) return null;
    final questionIndex = messages.lastIndexWhere(
      (row) => row.isUser && row.isModelHistory &&
          (message.turnId.isEmpty || row.id == message.turnId),
      replyIndex - 1,
    );
    if (questionIndex < 0) return null;
    final question = messages[questionIndex];
    if (question.inputSource == OxChatInputSource.desktopPet) return null;
    final session = _runtime.activeSessionId;
    final resend = identical(messages.lastOrNull, message) &&
        identical(_runtime.retryableFailedMessage, question);
    final terminalResend = _runtime.canResendTerminalReply(message);
    return OxButton(
      label: resend ? '重新发送' : _regenerateLabel(message),
      icon: Icons.refresh_rounded,
      tone: OxButtonTone.secondary,
      size: OxButtonSize.compact,
      onPressed: () async {
        if (!mounted ||
            _runtime.activeSessionId != session ||
            !_runtime.messages.contains(message) ||
            _requestInFlight) {
          return;
        }
        if (resend &&
            (!identical(_runtime.messages.lastOrNull, message) ||
                !identical(_runtime.retryableFailedMessage, question))) {
          return;
        }
        if (terminalResend && !_runtime.canResendTerminalReply(message)) return;
        final accepted = resend
            ? await _runtime.resendFailedMessage()
            : await _runtime.regenerateMessage(message.id);
        if (!accepted && mounted && _runtime.activeSessionId == session) {
          final reason = _runtime.lastErrorMessage;
          if (reason != null) OxToast.show(context, reason);
        }
      },
    );
  }

  Widget _buildMcpConnectionCard(String id, OxChatMcpConnectionView connection) {
    final request = connection.pending;
    final revision = _runtime.sessionSelectionRevision;
    final canAct = widget.chatVisible && !_runtime.multiSelect && request != null;
    final status = switch (connection.status) {
      OxChatMcpConnectionStatus.waiting => OxMcpConnectionCardStatus.waiting,
      OxChatMcpConnectionStatus.connecting => OxMcpConnectionCardStatus.connecting,
      OxChatMcpConnectionStatus.connected => OxMcpConnectionCardStatus.connected,
      OxChatMcpConnectionStatus.cancelled => OxMcpConnectionCardStatus.cancelled,
      OxChatMcpConnectionStatus.failed => OxMcpConnectionCardStatus.failed,
      OxChatMcpConnectionStatus.expired => OxMcpConnectionCardStatus.expired,
      OxChatMcpConnectionStatus.revoked => OxMcpConnectionCardStatus.revoked,
      OxChatMcpConnectionStatus.disabled => OxMcpConnectionCardStatus.disabled,
    };
    return OxMcpConnectionCard(
      key: ValueKey('mcp-connection-$id'),
      label: connection.name,
      status: status,
      detail: connection.detail,
      accountLabel: connection.accountLabel,
      workspaceLabel: connection.workspaceLabel,
      onConnect: !canAct || status != OxMcpConnectionCardStatus.waiting ? null : () {
        if (!mounted || !widget.chatVisible || ModalRoute.of(context)?.isCurrent == false) return;
        unawaited(_runtime.connectMcpFromChat(
          request,
          selectionRevision: revision,
          authorize: (stillCurrent) => showOxMcpConnectionSheet(
            context,
            app: widget.providers,
            agentId: request.agentId,
            preset: request.preset,
            connection: request.connection,
            stillCurrent: stillCurrent,
          ),
        ));
      },
      onCancel: !canAct ? null : () {
        _runtime.cancelMcpFromChat(request, selectionRevision: revision);
      },
    );
  }

  Widget _buildToolCallCard(
    OxThemeTokens t,
    OxChatMessage m, {
    required OxChatApproval? approval,
    required OxApprovalPanel? harnessApproval,
    required bool expanded,
    required bool highlighted,
    required VoidCallback onToggle,
  }) {
    final session = _runtime.activeSession;
    final origin = (
      agent: session.agentId,
      session: session.id,
      turn: m.turnId,
      message: m.id,
    );
    final followUpDetailsAction = widget.followUpDetailsAction;
    return Builder(
      key: const ValueKey('tool-card'),
      builder: (cardContext) => _OriginPulseWrapper(
        highlighted: highlighted,
        accent: t.colors.accent,
        child: OxToolCallCard(
          message: m,
          approval: approval,
          harnessApproval: harnessApproval,
          expanded: expanded,
          highlighted: highlighted,
          onToggle: onToggle,
          onWebLink: (url) => _openReplyLink(url),
          onConfigureWeb: () => _configureWeb(session.agentId),
          followUpDetailsAction: followUpDetailsAction == null
              ? null
              : (ruleId) => followUpDetailsAction(ruleId, origin),
          onOpenTerminal: widget.onOpenTerminalFromToolCard == null
              ? null
              : () => _openFromToolCard(m.id, widget.onOpenTerminalFromToolCard, card: cardContext),
          onOpenToolChain: widget.onOpenToolChain == null
              ? null
              : () => _openFromToolCard(
                    m.id, widget.onOpenToolChain, card: cardContext, alignment: 1,
                  ),
        ),
      ),
    );
  }

  Future<void> _configureWeb(String agentId) async {
    final providers = widget.providers;
    final agent = providers.activeAgentById(agentId);
    if (agent == null || providers.agentUsesHarness(agent)) return;
    final before = _runtime.apiProviderOf(_runtime.activeSession);
    if (before == null) return;
    final revision = _runtime.sessionSelectionRevision;
    final choice = await pickWebSettings(
      context, before.webPreference, before.endpoint,
      braveKey: before.braveSearchKey, chatKey: before.apiKey,
    );
    if (!mounted || choice == null || revision != _runtime.sessionSelectionRevision ||
        !widget.chatVisible || _runtime.multiSelect) return;
    final current = providers.activeAgentById(agentId);
    if (current == null || providers.agentUsesHarness(current) ||
        _runtime.apiProviderOf(_runtime.activeSession)?.id != before.id) return;
    final saved = await providers.setProviderWebSettings(
      before, choice.settings, braveSearchKey: choice.braveKey,
    );
    if (mounted && revision == _runtime.sessionSelectionRevision) {
      OxToast.show(context, saved ? '联网服务已更新' : '设置未保存，请重新选择');
    }
  }

  Widget _buildMcpElicitationCard(String id, OxChatMcpElicitationView view) {
    final request = view.pending;
    final revision = _runtime.sessionSelectionRevision;
    final owner = widget.providers.activeAgentById(_runtime.activeSession.agentId);
    final canAct = widget.chatVisible &&
        !_runtime.multiSelect &&
        request != null &&
        !request.presenting;
    final isUrl = view.mode == OxMcpElicitationMode.url;
    final label = switch ((view.status, isUrl)) {
      (OxChatMcpElicitationStatus.waiting, true) => '等你授权',
      (OxChatMcpElicitationStatus.answered, true) => '已继续',
      (final status, _) => status.label,
    };
    final icon = switch (view.status) {
      OxChatMcpElicitationStatus.waiting =>
        isUrl ? Icons.open_in_new_rounded : Icons.chat_bubble_outline_rounded,
      OxChatMcpElicitationStatus.answered => Icons.check_circle_outline,
      OxChatMcpElicitationStatus.declined ||
      OxChatMcpElicitationStatus.cancelled => Icons.close_rounded,
      OxChatMcpElicitationStatus.expired => Icons.timer_off_outlined,
    };
    return OxAuthorizationCard(
      key: ValueKey('mcp-elicitation-$id'),
      label: view.label,
      statusLabel: label,
      statusIcon: icon,
      actionLabel: isUrl ? '查看授权' : '答复',
      onAction: canAct && owner != null
          ? () {
              if (!mounted || !widget.chatVisible ||
                  ModalRoute.of(context)?.isCurrent == false) {
                return;
              }
              unawaited(_runtime.presentMcpElicitationFromChat(
                request,
                selectionRevision: revision,
                present: (stillCurrent) => showOxMcpElicitationSheet(
                  context,
                  request: request.request,
                  serverLabel: request.serverLabel,
                  toolLabel: request.toolLabel,
                  agentName: owner.name,
                  stillCurrent: () => mounted && widget.chatVisible && stillCurrent(),
                  requestChanges: _runtime,
                ),
              ));
            }
          : null,
      onCancel: canAct
          ? () => _runtime.cancelMcpElicitationFromChat(
                request,
                selectionRevision: revision,
              )
          : null,
    );
  }

  Widget _buildCredentialRequestCard(String id, OxChatCredentialRequestView view) {
    final request = view.pending;
    final owner = widget.providers.activeAgentById(_runtime.activeSession.agentId);
    final revision = _runtime.sessionSelectionRevision;
    final canAct = widget.chatVisible && !_runtime.multiSelect && owner != null;
    final canAuthorize = canAct &&
        request != null &&
        view.status == OxChatCredentialRequestStatus.waiting;
    bool current() =>
        mounted &&
        widget.chatVisible &&
        !_runtime.multiSelect &&
        _runtime.sessionSelectionRevision == revision &&
        ModalRoute.of(context)?.isCurrent != false;
    final icon = switch (view.status) {
      OxChatCredentialRequestStatus.waiting => Icons.key_outlined,
      OxChatCredentialRequestStatus.authorizing => Icons.sync_rounded,
      OxChatCredentialRequestStatus.authorized => Icons.check_circle_outline,
      OxChatCredentialRequestStatus.cancelled => Icons.close_rounded,
      OxChatCredentialRequestStatus.failed => Icons.error_outline_rounded,
      OxChatCredentialRequestStatus.expired => Icons.timer_off_outlined,
    };
    return OxAuthorizationCard(
      key: ValueKey('credential-request-$id'),
      label: OxCredentialRequestTool.serviceLabel,
      statusLabel: view.status.label,
      statusIcon: icon,
      detail: view.purpose.label,
      actionLabel: '选择凭据',
      onAction: canAuthorize
          ? () {
              if (!current()) return;
              unawaited(
                _runtime.authorizeCredentialFromChat(
                  request,
                  selectionRevision: revision,
                  authorize: (stillCurrent) => showOxCredentialRequestSheet(
                    context,
                    accounts: widget.providers.agentAccounts,
                    agentId: request.agentId,
                    agentName: owner.name,
                    sessionId: request.sessionId,
                    purpose: request.purpose,
                    stillCurrent: () => mounted && widget.chatVisible && stillCurrent(),
                    requestChanges: _runtime,
                  ),
                ),
              );
            }
          : null,
      onCancel: !canAct || request == null
          ? null
          : () => _runtime.cancelCredentialFromChat(
              request,
              selectionRevision: revision,
            ),
      actions: [
        if (canAct && view.status == OxChatCredentialRequestStatus.authorized)
          OxButton(
            label: '管理授权',
            tone: OxButtonTone.ghost,
            size: OxButtonSize.compact,
            onPressed: () {
              if (!current()) return;
              unawaited(
                showOxAgentAccounts(
                  context,
                  accounts: widget.providers.agentAccounts,
                  agentId: owner.id,
                  agentName: owner.name,
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _buildAttachmentsWrap(OxChatMessage message) {
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: message.attachments.map((att) {
        if (att.kind == OxAttachmentKind.image) {
          return OxExpandableImage(
            title: att.name,
            subtitle: att.sizeLabel,
            imagePath: att.path,
            expectedSha256: att.sha256,
            expectedBytes: att.bytes,
            width: 120,
            height: 82,
          );
        }
        return OxButton(
          label: att.name,
          semanticLabel: '预览已发送附件 ${att.name}',
          tone: OxButtonTone.secondary,
          size: OxButtonSize.compact,
          icon: att.kind == OxAttachmentKind.audio
              ? Icons.audiotrack_outlined
              : Icons.description_outlined,
          onPressed: _runtime.multiSelect
              ? null
              : () => showChatAttachmentPreview(
                  context,
                  att,
                  runtime: _runtime,
                  messageId: message.id,
                  editorDraft: visibleDraft,
                  onDraftChanged: refreshSharedDraft,
                ),
        );
      }).toList(),
    );
  }

  ({double height, bool compactAttachments}) _composerSpace(
    BuildContext context,
    OxThemeTokens t,
    BoxConstraints area,
    double topReserve,
  ) {
    final readingSpace = math.min(72.0, area.maxHeight / 3);
    final height = area.maxHeight - readingSpace;
    if (defaultTargetPlatform == TargetPlatform.android &&
        MediaQuery.orientationOf(context) == Orientation.landscape &&
        MediaQuery.viewInsetsOf(context).bottom > 0 &&
        _runtime.draftAttachmentCount(_runtime.activeSessionId) > 0) {
      final belowToolbar = math.max(0.0, area.maxHeight - topReserve);
      final normalHeight = math.min(height, belowToolbar);
      final body = t.typography.body;
      final lineHeight = MediaQuery.textScalerOf(context).scale(
            body.fontSize ?? 15,
          ) *
          (body.height ?? 1.4);
      // 独立附件行、两行输入与间距一起放不下时，将附件并到输入行。
      final compactAttachments =
          normalHeight < 114.0 + t.spacing.sm + 2 * lineHeight;
      return (
        height: compactAttachments ? belowToolbar : normalHeight,
        compactAttachments: compactAttachments,
      );
    }
    return (height: height, compactAttachments: false);
  }

  Widget _buildComposerOverlay(
    OxThemeTokens t,
    double readingWidth,
    double topReserve,
  ) {
    final question = widget.chatVisible && !_runtime.multiSelect
        ? _runtime.pendingUserQuestion
        : null;
    // 键盘逐帧改变可用高度时，只在输入行数、附件布局或宽度变化时重建内容。
    final editors = <(int, bool, double), Widget>{};
    return LayoutBuilder(
      builder: (context, area) {
        final space = _composerSpace(context, t, area, topReserve);
        final composerWidth = math.min(
          readingWidth,
          math.max(0.0, area.maxWidth - 2 * t.spacing.pageHorizontal),
        );
        final lines = space.height < 160 ? 2 : 5;
        final layout = (lines, space.compactAttachments, composerWidth);
        return Align(
          alignment: Alignment.bottomCenter,
          child: NotificationListener<SizeChangedLayoutNotification>(
            onNotification: (_) {
              _scheduleComposerMeasurement();
              return true;
            },
            child: SizeChangedLayoutNotifier(
              key: _composerLayoutKey,
              child: RepaintBoundary(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: space.height,
                  ),
                  child: SingleChildScrollView(
                    key: ValueKey(question),
                    primary: false,
                    reverse: question == null,
                    child: editors[layout] ??= question == null
                        ? ValueListenableBuilder<List<OxMusicInvitation>>(
                            valueListenable: _draftInvitationChanges,
                            builder: (context, invitations, _) =>
                                ListenableBuilder(
                                  listenable: _editorChanges,
                                  child: _buildDraftItems(
                                    t,
                                    context,
                                    composerWidth,
                                    invitations,
                                    compact: space.compactAttachments,
                                  ),
                                  builder: (context, draftItems) =>
                                      _buildFloatingComposerWrap(
                                        t,
                                        composerWidth,
                                        maxLines: lines,
                                        compactAttachments:
                                            space.compactAttachments,
                                        draftItems: draftItems,
                                      ),
                                ),
                          )
                        : _buildUserQuestionWrap(t, readingWidth, question),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _withReturnToLatest(OxThemeTokens t, Widget surface) => Row(
    crossAxisAlignment: CrossAxisAlignment.end,
    spacing: t.spacing.sm,
    children: [
      Expanded(child: surface),
      if (_readingHistory &&
          _runtime.messages.isNotEmpty &&
          !_runtime.multiSelect)
        Padding(
          padding: const EdgeInsets.only(bottom: _composerVerticalPadding),
          child: OxIconButton(
            key: const ValueKey('chat_scroll_to_latest_fab'),
            icon: Icons.vertical_align_bottom_rounded,
            semanticLabel: '回到最新',
            tooltip: '回到最新',
            tone: OxIconButtonTone.bordered,
            circular: true,
            onPressed: _scrollToLatest,
          ),
        ),
    ],
  );

  Widget _buildUserQuestionWrap(
    OxThemeTokens t,
    double readingWidth,
    OxPendingUserQuestion request,
  ) {
    final revision = _runtime.sessionSelectionRevision;
    bool isVisible() => mounted && widget.chatVisible &&
        !_runtime.multiSelect && revision == _runtime.sessionSelectionRevision &&
        identical(_runtime.pendingUserQuestion, request);
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: t.spacing.pageHorizontal,
        vertical: t.spacing.sm,
      ),
      child: _onReadingAxis(
        readingWidth,
        _withReturnToLatest(
          t,
          OxUserQuestionCard(
            key: ValueKey(request),
            questions: request.questions,
            initialDraft: request.draft,
            onDraftChanged: (draft) {
              if (isVisible()) request.saveDraft(draft);
            },
            onSubmit: (answers) => isVisible() && _runtime.answerUserQuestion(
              request,
              answers,
              selectionRevision: revision,
            ),
            onCancel: () {
              if (isVisible()) {
                _runtime.cancelUserQuestion(request, selectionRevision: revision);
              }
            },
            onStop: () {
              if (isVisible()) _runtime.stopStream();
            },
          ),
        ),
      ),
    );
  }

  String get _reconnectStatusLabel => _runtime.isHarnessReconnecting
      ? '正在重连远端…'
      : '连接已中断';

  Widget? _buildComposerStatus(OxChatMessage? reply) {
    final visible = widget.chatVisible;
    if (_preparingThisSession) {
      final projectRoute = _runtime.preparingProjectRoute;
      return OxChatTurnStatus(
        label: projectRoute ? '正在读取项目路由' : '正在读取附件',
        icon: projectRoute ? Icons.route_outlined : Icons.attach_file_rounded,
        motionVisible: visible,
      );
    }
    if (_requestInFlight && !_streamingThisSession) {
      final runningId = _runtime.preparingSendSession ?? _runtime.streamingSessionId;
      final session = _runtime.sessions.where((row) => row.id == runningId).firstOrNull;
      final agent = session == null
          ? null
          : widget.providers.activeAgentById(session.agentId);
      if (session == null || agent == null) return null;

      return OxChatTurnStatus(
        label: _runtime.preparingProjectRoute
            ? '正在读取项目路由'
            : _runtime.preparingAttachmentSession != null
                ? '正在发送附件'
                : _runtime.phase == OxStreamPhase.reconnecting
                    ? '正在重连'
                    : '正在生成回复',
        icon: Icons.more_horiz_rounded,
        detail: '${agent.name} · ${session.title}',
        motionVisible: visible,
        action: (
          label: '查看会话',
          onPressed: () {
            if (!widget.chatVisible ||
                !_requestInFlight ||
                (_runtime.preparingSendSession ?? _runtime.streamingSessionId) != session.id ||
                widget.providers.activeAgentById(session.agentId) == null) {
              return;
            }
            try {
              _runtime.switchSession(session.id);
            } on Exception {
              OxToast.show(context, '会话状态保存失败，请重试。');
            }
          },
        ),
      );
    }
    if (visible && !_requestInFlight && _showCompositionSendHint) {
      return const OxChatTurnStatus(
        label: '请先确认或取消输入法候选',
        icon: Icons.keyboard_outlined,
      );
    }
    if (!_streamingThisSession || reply?.isImageGenerationReply == true) {
      return null;
    }
    if (_runtime.phase == OxStreamPhase.reconnecting) {
      final harness = _runtime.isHarnessReconnecting;
      return OxChatTurnStatus(
        label: _reconnectStatusLabel,
        icon: harness ? Icons.sync_rounded : Icons.sync_problem_rounded,
        action: harness ? null : (label: '断线重连', onPressed: _runtime.reconnectStream),
        motionVisible: visible,
      );
    }
    if (reply?.memoryRecallProgress
        case (indexed: final indexed, total: final total)) {
      return OxChatTurnStatus(
        label: total > 0 ? '正在建立记忆索引' : '正在检索记忆',
        icon: Icons.manage_search_rounded,
        detail: total > 0 ? '$indexed / $total' : null,
        progress: total > 0 ? indexed / total : null,
        showTrack: total > 0,
        motionVisible: visible,
      );
    }
    if (reply?.harnessAttachmentProgress case final progress?) {
      return OxChatTurnStatus.harness(progress, motionVisible: visible);
    }
    if (reply?.providerAttachmentProgress
        case (sentBytes: final sent, totalBytes: final total)) {
      return OxChatTurnStatus.provider(
        sentBytes: sent,
        totalBytes: total,
        motionVisible: visible,
      );
    }
    if (reply != null &&
        (reply.awaitingSegmentCommit ||
            reply.text.trim().isNotEmpty ||
            (reply.receivingThought && reply.thinkingText.trim().isNotEmpty) ||
            reply.approvalStatus == OxApprovalStatus.pending ||
            reply.toolChain.any((step) => !step.resolvedOutcome.isTerminal))) {
      return null;
    }
    return OxChatTurnStatus(
      label: '等待回复',
      icon: Icons.more_horiz_rounded,
      motionVisible: visible,
    );
  }

  bool _usesComposerGlass(OxThemeTokens t) =>
      OxGlassScope.allowsBlur(context) &&
      t.glass.blurSigma > 0 &&
      !widget.providers.highContrast &&
      !MediaQuery.highContrastOf(context);

  /// 上下文水位：只在逼近窗口上限时出现，平时不占位。
  ///
  /// 未知窗口（没配模型上下文预算）时不显示，避免用一个假分母吓人。
  ({int tokens, int budget, double ratio})? _contextEstimate() {
    final budget = _runtime.activeContextCapacity;
    if (budget == null || budget <= 0) return null;
    final now = DateTime.now().millisecondsSinceEpoch;
    var tokens = 0;
    for (final row in _runtime.messages) {
      tokens += OxCoreMemory.estimateTokens(row.visibleTextAt(now));
    }
    return contextPressureOf(tokens, budget);
  }

  String _formatTokenCount(int value) => value >= 1000
      ? '${(value / 1000).toStringAsFixed(1)}k'
      : '$value';

  Future<void> _compactFromMeter() async {
    if (_runtime.isCompacting || _runtime.isGeneratingLocalSummary) return;
    final result = await _runtime.requestLocalSessionCompaction();
    if (!mounted) return;
    OxToast.show(context, result.message);
  }

  void _archiveAndNewFromMeter() {
    final session = _runtime.activeSession;
    if (session.isArchived) return;
    _runtime.organizeSessions([session], OxSessionAction.archive);
  }

  Widget? _buildContextMeter(OxThemeTokens t) {
    final estimate = _contextEstimate();
    if (estimate == null) return null;
    final c = t.colors;
    final tight = estimate.ratio >= 0.9;
    final percent = (estimate.ratio * 100).clamp(0, 100).round();
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        children: [
          Icon(
            tight ? Icons.error_outline_rounded : Icons.data_usage_rounded,
            size: 15,
            color: tight ? c.danger : c.contentSecondary,
          ),
          SizedBox(width: t.spacing.xs),
          Expanded(
            child: Text(
              '上下文已用 $percent%'
              '（≈${_formatTokenCount(estimate.tokens)} / '
              '${_formatTokenCount(estimate.budget)} tok）',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.typography.label.copyWith(
                color: tight ? c.danger : c.contentSecondary,
              ),
            ),
          ),
          TextButton(
            onPressed: _compactFromMeter,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.symmetric(horizontal: t.spacing.sm),
              minimumSize: const Size(0, 28),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('压缩前文'),
          ),
          TextButton(
            onPressed: _archiveAndNewFromMeter,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.symmetric(horizontal: t.spacing.sm),
              minimumSize: const Size(0, 28),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('归档并新开'),
          ),
        ],
      ),
    );
  }

  Widget _buildFloatingComposerWrap(
    OxThemeTokens t,
    double readingWidth, {
    required int maxLines,
    required bool compactAttachments,
    required Widget? draftItems,
  }) {
    final c = t.colors;
    final sp = t.spacing;
    final isLight = t.brightness == Brightness.light;
    final preparing = _preparingThisSession;
    final streaming = _streamingThisSession || preparing;
    final reply = _runtime.activeStreamingReply;
    final preparingLocally = preparing || reply?.memoryRecallProgress != null;
    final assistantBlock = _assistantInputBlockReason;
    final attachmentIssues = _runtime.pendingApiAttachmentIssues;
    const hint = '输入消息…';

    final liveGlass = _usesComposerGlass(t);
    final capsuleBg = liveGlass
        ? c.glassTint.withValues(alpha: c.glassTint.a * (isLight ? 0.80 : 0.86))
        : c.glassFallback.withAlpha(255);
    final platform = Theme.of(context).platform;
    final touch = platform == TargetPlatform.android || platform == TargetPlatform.iOS;
    final showFocus = !touch || widget.providers.highContrast ||
        MediaQuery.highContrastOf(context);
    final capsuleBorder = showFocus && _composerFocused
        ? c.brandPrimary.withValues(alpha: isLight ? 0.42 : 0.52)
        : (_readingHistory ? c.borderStrong : c.borderDefault);

    final bool isMultiline =
        _inputCtrl.text.contains('\n') || _inputCtrl.text.length > 36;
    final radius = isMultiline ? 22.0 : 28.0;
    final capsuleRadius = BorderRadius.circular(radius);

    final capsuleContent = AnimatedContainer(
      key: const ValueKey('chat_composer'),
      duration: OxMotionScope.of(context)
          .scale(const Duration(milliseconds: 180)),
      curve: Curves.easeOutCubic,
      constraints: BoxConstraints(minHeight: compactAttachments ? 48 : 54),
      padding: EdgeInsets.symmetric(
        horizontal: _composerSidePadding,
        vertical: compactAttachments ? 2 : _composerVerticalPadding,
      ),
      decoration: BoxDecoration(
        color: capsuleBg,
        borderRadius: capsuleRadius,
        border: Border.all(color: capsuleBorder, width: _composerBorderWidth),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          TextFieldTapRegion(
            child: Semantics(
              button: true,
              expanded: _attachmentTrayOpen,
              label: _attachmentTrayOpen ? '收起附件面板' : '添加附件',
              child: InkWell(
                borderRadius: BorderRadius.circular(22),
                onTap: _toggleAttachmentTray,
                child: SizedBox(
                  width: _attachmentControlSize,
                  height: _attachmentControlSize,
                  child: Center(
                    child: AnimatedContainer(
                      duration: OxMotionScope.of(context).microDuration,
                      curve: OxMotionSpec.enterCurve,
                      width: _attachmentControlDiameter,
                      height: _attachmentControlDiameter,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _attachmentTrayOpen
                            ? c.brandPrimary.withValues(
                                alpha: isLight ? 0.14 : 0.24,
                              )
                            : c.surfaceSubtle,
                        border: Border.all(
                          color: _attachmentTrayOpen
                              ? c.brandPrimary.withValues(alpha: 0.55)
                              : c.borderDefault,
                          width: 0.9,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: AnimatedRotation(
                        turns: _attachmentTrayOpen ? 0.125 : 0.0,
                        duration: OxMotionScope.of(context)
                            .scale(OxMotionSpec.enterDuration),
                        curve: OxMotionSpec.enterCurve,
                        child: Icon(
                          Icons.add_rounded,
                          size: 20,
                          color: _attachmentTrayOpen
                              ? c.brandPrimary
                              : c.contentPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _composerKeyboardActions(
              TextField(
                contextMenuBuilder: _useLinuxPaste
                    ? _pasteMenu
                    : const TextField().contextMenuBuilder,
                focusNode: _inputFocusNode,
                controller: _inputCtrl,
                onTap: () => _closeAttachmentTray(toKeyboard: true),
                minLines: 1,
                maxLines: maxLines,
                textInputAction: TextInputAction.newline,
                onChanged: (_) {
                  if (_boundSessionId == _runtime.activeSessionId) {
                    _runtime.saveDraft(_draftText);
                  }
                },
                onSubmitted: (_) {
                  _handleSend();
                },
                style: t.typography.body.copyWith(color: c.contentPrimary),
                decoration: InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  hintText: hint,
                  hintStyle: t.typography.bodyMuted.copyWith(
                    color: isLight
                        ? c.contentSecondary
                        : c.contentPrimary.withValues(alpha: 0.58),
                  ),
                  constraints: compactAttachments
                      ? const BoxConstraints(maxHeight: 46)
                      : null,
                  contentPadding: EdgeInsets.symmetric(
                    vertical: compactAttachments ? 6 : 11,
                  ),
                ),
              ),
            ),
          ),
          if (compactAttachments && draftItems != null) ...[
            SizedBox(width: sp.xs),
            draftItems,
          ],
          const SizedBox(width: 4),
          Builder(
            builder: (_) {
              final generatingSummary = _runtime.isGeneratingLocalSummary;
              final stopping = streaming || generatingSummary;
              final canSend = _canSendComposer;
              final VoidCallback? action = stopping
                  ? _runtime.stopStream
                  : (canSend ? _handleSend : null);
              final btnBg = stopping
                  ? c.statusError
                  : (canSend
                        ? c.brandPrimary
                        : Color.lerp(
                            c.surfaceMuted,
                            c.contentPrimary,
                            isLight ? 0.08 : 0.10,
                          )!);
              final iconFg = (stopping || canSend)
                  ? c.accentOn
                  : c.contentPrimary.withValues(alpha: isLight ? 0.68 : 0.72);
              final Border? btnBorder = (stopping || canSend)
                  ? null
                  : Border.all(
                      color: c.borderStrong.withValues(
                        alpha: isLight ? 0.56 : 0.58,
                      ),
                      width: 1.0,
                    );
              final label = generatingSummary
                  ? '取消摘要生成'
                  : preparingLocally
                  ? '停止发送'
                  : (streaming ? '停止生成' : '发送');
              final control = Semantics(
                button: true,
                enabled: action != null,
                label: label,
                onTap: action,
                child: OxKeyboardAction(
                  onActivate: action,
                  child: InkWell(
                    canRequestFocus: false,
                    excludeFromSemantics: true,
                    borderRadius: BorderRadius.circular(22),
                    onTap: action,
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: Center(
                        child: AnimatedContainer(
                          duration: OxMotionScope.of(context).microDuration,
                          curve: OxMotionSpec.microCurve,
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: btnBg,
                            border: btnBorder,
                          ),
                          alignment: Alignment.center,
                          child: AnimatedSwitcher(
                            duration: OxMotionScope.of(context)
                                .scale(OxMotionSpec.microDuration),
                            transitionBuilder: (child, anim) => ScaleTransition(
                              scale: anim,
                              child: FadeTransition(opacity: anim, child: child),
                            ),
                            child: stopping
                                ? Icon(
                                    Icons.stop_rounded,
                                    key: const ValueKey('stop'),
                                    size: 18,
                                    color: iconFg,
                                  )
                                : Icon(
                                    Icons.arrow_upward_rounded,
                                    key: const ValueKey('send'),
                                    size: 18,
                                    color: iconFg,
                                  ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
              final sendControl = stopping
                  ? control
                  : TextFieldTapRegion(child: control);
              if (_requestInFlight && !streaming) {
                return Tooltip(
                  message: _runtime.preparingProjectRoute
                      ? '其他会话正在读取项目路由'
                      : _runtime.preparingAttachmentSession != null
                          ? '其他会话正在发送附件'
                          : '其他会话正在生成',
                  child: sendControl,
                );
              }
              if (_sendShortcut case final shortcut?) {
                return Tooltip(
                  message: stopping ? label : '$label · $shortcut',
                  excludeFromSemantics: true,
                  child: sendControl,
                );
              }
              return sendControl;
            },
          ),
        ],
      ),
    );

    final blurSigma = math.min(t.glass.blurSigma, isLight ? 5.5 : 7.5);
    final blurredCapsule = liveGlass
        ? OxRefractiveBackdrop(
            radius: radius,
            blurSigma: blurSigma,
            child: capsuleContent,
          )
        : capsuleContent;

    final glassCapsule = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: capsuleRadius,
        boxShadow: [
          BoxShadow(
            color: c.shadowColor.withValues(
              alpha: _readingHistory ? 0.20 : 0.14,
            ),
            blurRadius: 24,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: blurredCapsule,
    );

    final followUpAction = _resolveFollowUpAction();
    final slashMatches = _matchingSlashCommands();
    final charCount = _countDraft(_inputCtrl.text);
    final quote = _pendingQuote;
    final owner = _runtime.activeSession;

    final composer = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: sp.sm,
      children: [
        if (_runtime.composerModelSetupError case final String error)
          Semantics(
            liveRegion: true,
            child: _buildErrorBanner(
              t,
              error,
              showProviderAction: true,
              showSessionModelAction: owner.providerOverride.isNotEmpty,
            ),
          ),
        if (_attachmentError case final error?
            when error.replace == null ? _attachmentTrayOpen
                : _runtime.pendingAttachments.contains(error.replace))
          Semantics(
            liveRegion: true,
            child: Wrap(
              spacing: sp.xs,
              runSpacing: sp.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(error.message, style: t.typography.bodyMuted.copyWith(color: c.statusError)),
                OxButton(
                  label: '重新选择',
                  size: OxButtonSize.compact,
                  tone: OxButtonTone.secondary,
                  onPressed: _attachmentPickOwner == null ? error.retry : null,
                ),
              ],
            ),
          ),
        if (_failedAttachmentBatches[owner] case final batch?) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              '所选附件未保存，请检查存储空间后重试。',
              style: t.typography.bodyMuted.copyWith(color: c.statusError),
            ),
          ),
          Wrap(
            spacing: sp.xs,
            runSpacing: sp.xs,
            children: [
              OxButton(
                label: '重试保存',
                tone: OxButtonTone.secondary,
                size: OxButtonSize.compact,
                onPressed: _attachmentPickOwner == null
                    ? () => _retryAttachmentBatch(owner, batch)
                    : null,
              ),
              OxButton(
                label: '放弃所选附件',
                tone: OxButtonTone.ghost,
                size: OxButtonSize.compact,
                onPressed: _attachmentPickOwner == null
                    ? () => setState(() => _discardAttachmentBatch(owner))
                    : null,
              ),
            ],
          ),
        ],
        if (assistantBlock != null)
          Semantics(
            liveRegion: true,
            child: Text(
              '$assistantBlock可先编辑草稿。',
              style: t.typography.bodyMuted,
            ),
          ),
        if (slashMatches.isNotEmpty) _buildSlashCommandTray(t, slashMatches),
        if (quote != null)
          OxQuoteBanner(
            excerpt: quote.excerpt,
            author: '引用 ${quote.author}',
            metaLabel: quote.timestamp,
            surfaceColor: c.surfaceElevated,
            borderColor: c.borderDefault,
            accentColor: c.brandPrimary,
            textColor: c.contentPrimary,
            mutedColor: c.inkMuted,
            labelStyle: t.typography.label,
            bodyStyle: t.typography.bodyMuted,
            maxLines: 2,
            onTap: _quoteAction(quote.sourceMessageId),
            onDismiss: () {
              final error = _runtime.dismissQuote();
              if (error != null) OxToast.show(context, error);
            },
          ),
        if (charCount > 120)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: c.glassFallback.withAlpha(255),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                child: Text(
                  '$charCount 字',
                  style: t.typography.mono.copyWith(
                    color: c.inkMuted,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (followUpAction != null)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: _buildFollowUpActionPill(t, followUpAction),
          ),
        for (final issue in attachmentIssues)
          if (!_invalidDraftFiles.containsKey(issue.attachment))
            _buildAttachmentDraftIssue(t, issue),
        if (!compactAttachments && draftItems != null) draftItems,
        if (_attachmentPickOwner != null &&
            (_pickingThisSession || _attachmentTrayOpen))
          OxChatTurnStatus(
            label: _pickingThisSession
                ? '正在读取附件，完成后可发送'
                : '正在为其他会话读取附件',
            icon: Icons.attach_file_rounded,
            motionVisible: widget.chatVisible,
          ),
        ?_buildComposerStatus(reply),
        ?_buildContextMeter(t),
        _withReturnToLatest(t, glassCapsule),
      ],
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        t.spacing.pageHorizontal,
        compactAttachments ? 0 : 10,
        t.spacing.pageHorizontal,
        compactAttachments ? 4 : 14,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ?widget.desktopContinuation,
          _onReadingAxis(readingWidth, composer),
        ],
      ),
    );
  }

  static const _composerBorderWidth = 1.0;

  Widget _buildInputAccessory(
    OxThemeTokens t,
    double readingWidth,
    BuildContext context,
    BoxConstraints viewport,
    Widget panel,
  ) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final safeBottom = MediaQuery.viewPaddingOf(context).bottom;
    final available = math.max(0.0, viewport.maxHeight - safeBottom);
    final grid = _attachmentGrid(
      t,
      viewport.maxWidth -
          2 * (t.spacing.pageHorizontal + _attachmentPanelHorizontal),
    );
    final contentHeight = grid.rows * grid.rowExtent +
        (grid.rows - 1) * _attachmentRowGap +
        2 * _attachmentPanelVertical + _attachmentPanelBottom;
    final preferred = math.min(math.max(140.0, contentHeight), available * 0.55);
    final retainedHeight = math.min(
      _trayHeight,
      available - math.min(96.0, available / 3),
    );
    final panelHeight = _replacingKeyboard
        ? math.max(preferred, retainedHeight)
        : preferred;
    final open = _attachmentTrayOpen;
    final c = t.colors;
    final useGlass = _usesComposerGlass(t) && keyboard == 0 && _keyboardHandoff == null;
    final light = t.brightness == Brightness.light;
    final tint = c.glassTint.withValues(
      alpha: c.glassTint.a * (light ? 0.86 : 0.90),
    );
    final blur = math.min(t.glass.blurSigma, light ? 9.0 : 11.0);
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: keyboard),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          t.spacing.pageHorizontal,
          0,
          t.spacing.pageHorizontal,
          safeBottom,
        ),
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: 1,
          child: OxCollapsible(
            key: _attachmentTrayLayoutKey,
            expanded: open || _keyboardHandoff != null,
            animateExpansion: !_replacingKeyboard,
            pauseTransition: _keyboardHandoff != null,
            transitionBuilder: (context, progress, child) => SizedBox(
              width: double.infinity,
              height: panelHeight,
              child: Padding(
                padding: const EdgeInsets.only(bottom: _attachmentPanelBottom),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final width = constraints.maxWidth;
                    final composerInset = math.max(
                      0.0,
                      (width - readingWidth) / 2,
                    );
                    final leading =
                        composerInset +
                        _composerSidePadding +
                        _composerBorderWidth +
                        _attachmentControlSize / 2;
                    final rtl = Directionality.of(context) == TextDirection.rtl;
                    return OxAnchoredReveal(
                      progress: progress,
                      originX: rtl ? width - leading : leading,
                      originDiameter: _attachmentControlDiameter,
                      borderRadius: t.radius.cardBorderRadius,
                      color: useGlass ? tint : c.glassFallback.withAlpha(255),
                      originColor: useGlass ? c.glassTint : c.surfaceSubtle,
                      border: BorderSide(
                        color: useGlass ? c.glassBorder : c.borderStrong,
                        width: _attachmentPanelBorderWidth,
                      ),
                      interactive: open,
                      backdropBuilder: useGlass
                          ? (_, corners, fraction) =>
                                OxRefractiveBackdrop.corners(
                                  borderRadius: corners,
                                  blurSigma: blur * fraction,
                                  strength: fraction,
                                  child: const SizedBox.expand(),
                                )
                          : null,
                      child: child,
                    );
                  },
                ),
              ),
            ),
            child: panel,
          ),
        ),
      ),
    );
  }

  ({int columns, int rows, double rowExtent}) _attachmentGrid(
    OxThemeTokens t,
    double width,
  ) {
    final style = t.typography.label;
    final fontSize = MediaQuery.textScalerOf(context).scale(style.fontSize ?? 14);
    final tileWidth = math.max(52.0, 4 * fontSize + 12);
    final count = Theme.of(context).platform == TargetPlatform.android ? 4 : 3;
    final fit = ((width + _attachmentColumnGap) /
            (tileWidth + _attachmentColumnGap))
        .floor()
        .clamp(1, count);
    final columns = count == 4 && fit == 3 ? 2 : fit;
    return (
      columns: columns,
      rows: (count + columns - 1) ~/ columns,
      rowExtent: 64 + fontSize * math.max(1.5, style.height ?? 1.5),
    );
  }

  Widget _buildAttachmentTrayPanel(OxThemeTokens t) {
    final c = t.colors;
    final pickerAvailable = _attachmentPickOwner == null &&
        !_failedAttachmentBatches.containsKey(_runtime.activeSession);
    final items = <({
      String label,
      IconData icon,
      Color tint,
      VoidCallback? onTap,
    })>[
      (
        label: '相册图片',
        icon: Icons.photo_library_outlined,
        tint: pickerAvailable ? c.brandPrimary : c.inkMuted,
        onTap: pickerAvailable ? _pickImageAttachment : null,
      ),
      if (Theme.of(context).platform == TargetPlatform.android)
        (
          label: '拍照',
          icon: Icons.photo_camera_outlined,
          tint: pickerAvailable ? c.brandPrimary : c.inkMuted,
          onTap: pickerAvailable
              ? () => _pickAttachment(imagesOnly: true, camera: true)
              : null,
        ),
      (
        label: '文件',
        icon: Icons.folder_open_outlined,
        tint: pickerAvailable ? c.statusInfo : c.inkMuted,
        onTap: pickerAvailable ? _pickAttachment : null,
      ),
      (
        label: '一起听',
        icon: Icons.headphones_rounded,
        tint: c.brandPrimary,
        onTap: _addMusicInvitation,
      ),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: _attachmentPanelHorizontal,
        vertical: _attachmentPanelVertical,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final grid = _attachmentGrid(t, constraints.maxWidth);
          return Center(
            child: GridView.count(
              primary: false,
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              crossAxisCount: grid.columns,
              mainAxisSpacing: _attachmentRowGap,
              crossAxisSpacing: _attachmentColumnGap,
              mainAxisExtent: grid.rowExtent,
              children: [
                for (final item in items)
                  OxPressScale(
                    pressedScale: 0.94,
                    onTap: item.onTap,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          decoration: BoxDecoration(
                            color: item.tint.withValues(
                              alpha: t.brightness == Brightness.dark
                                  ? 0.18
                                  : 0.10,
                            ),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: item.tint.withValues(alpha: 0.24),
                              width: 0.9,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Icon(item.icon, size: 24, color: item.tint),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.typography.label.copyWith(
                            color: item.onTap == null
                                ? c.inkMuted
                                : c.contentPrimary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  void openImageGeneration() => unawaited(_openImageGenerationSheet());

  Future<void> _openImageGenerationSheet({OxChatMessage? source}) async {
    final session = _runtime.activeSession;
    if (source != null && !_runtime.messages.contains(source)) return;
    if (session.usesDesktopSettings) {
      OxToast.show(context, '请在本机会话中生成图片');
      return;
    }
    if (_requestInFlight || _assistantInputBlockReason != null) {
      OxToast.show(context, _assistantInputBlockReason ?? '当前请求结束后可生成图片');
      return;
    }
    final revision = _runtime.sessionSelectionRevision;
    final agent = session.agentId;
    final providers = _runtime.imageGenerationProvidersFor(session.id);
    final originalRequest = source?.imageGenerationRequest;
    final previousRequest = originalRequest ??
        _runtime.messages.reversed
            .where((row) => row.isImageGenerationReply)
            .firstOrNull
            ?.imageGenerationRequest;
    setState(() => _attachmentTrayOpen = false);
    _inputFocusNode.unfocus();

    final openProviders = await OxSheet.show<bool>(
      context,
      title: '生成图片',
      child: providers.isEmpty
          ? Builder(
              builder: (sheet) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '请先配置支持图片生成的 Provider',
                    style: OxThemeScope.of(sheet).typography.body,
                  ),
                  if (widget.onOpenProviders != null)
                    OxButton(
                      label: '配置 Provider',
                      tone: OxButtonTone.secondary,
                      onPressed: () => Navigator.pop(sheet, true),
                    ),
                ],
              ),
            )
          : OxImageGenerationComposer(
              providers: providers,
              initialRequest: previousRequest,
              initialPrompt: originalRequest?.prompt,
              onGenerate: (request) async {
                if (!mounted || revision != _runtime.sessionSelectionRevision ||
                    _runtime.activeSessionId != session.id ||
                    _runtime.activeSession.agentId != agent) {
                  return '会话已切换，请重新打开生成面板';
                }
                final accepted = await _runtime.generateImage(
                  request, sessionId: session.id,
                );
                if (accepted) return null;
                return _runtime.activeSessionId == session.id
                    ? _runtime.lastErrorMessage ?? '无法开始生成，请重试'
                    : '会话已切换，请重新打开生成面板';
              },
            ),
    );
    if (mounted && openProviders == true) widget.onOpenProviders?.call();
  }

  List<({String cmd, String label, String desc, IconData icon})>
      _matchingSlashCommands() {
    final raw = _inputCtrl.text;
    if (_draftInvitations.isNotEmpty ||
        !raw.startsWith('/') ||
        raw.contains('\n') ||
        raw.contains(' ')) {
      return const [];
    }
    final q = raw.toLowerCase();
    const all = <({String cmd, String label, String desc, IconData icon})>[
      (
        cmd: '/new',
        label: '新建对话',
        desc: '开启一条干净的新会话',
        icon: Icons.add_comment_outlined,
      ),
      (
        cmd: '/model',
        label: '切换模型',
        desc: '快速更换当前助手或模型',
        icon: Icons.auto_awesome_outlined,
      ),
      (
        cmd: '/export',
        label: '导出 Markdown',
        desc: '复制当前对话完整记录',
        icon: Icons.ios_share_rounded,
      ),
      (
        cmd: '/compact',
        label: '压缩上下文',
        desc: '收拢较早的完整轮次',
        icon: Icons.compress_rounded,
      ),
      (
        cmd: '/settings',
        label: '会话设置',
        desc: '修改标题、工具权限与记忆范围',
        icon: Icons.tune_rounded,
      ),
      (
        cmd: '/profile',
        label: '个人形象',
        desc: '编辑你的昵称与对话头像',
        icon: Icons.face_retouching_natural_rounded,
      ),
    ];
    return all
        .where(
          (item) =>
              (item.cmd != '/compact' || _runtime.canRunHarnessCompact) &&
              (item.cmd.startsWith(q) ||
                  item.label.toLowerCase().contains(q.substring(1))),
        )
        .toList();
  }

  void _executeSlashCommand(String cmd) {
    unawaited(HapticFeedback.selectionClick());
    _inputCtrl.clear();
    _runtime.saveDraft('');
    setState(() {});
    switch (cmd) {
      case '/new':
        unawaited(_createInteractiveChat('新对话'));
      case '/model':
        unawaited(_openQuickModelSwitcherSheet());
      case '/export':
        unawaited(_copyChatMarkdown());
      case '/compact':
        unawaited(_compactActiveSession());
      case '/settings':
        if (widget.onOpenSessionSettings != null) {
          widget.onOpenSessionSettings!();
        } else {
          unawaited(_openSessionSheet());
        }
      case '/profile':
        unawaited(_openQuickProfileSheet());
    }
  }

  Future<void> _createInteractiveChat(String title, {BuildContext? sheet}) async {
    final source = sheet ?? context;
    final owner = ModalRoute.of(source);
    final runtime = _runtime;
    final agent = widget.providers.currentAgentId;
    bool current() => mounted && source.mounted &&
        identical(_runtime, runtime) &&
        widget.providers.currentAgentId == agent &&
        owner?.isCurrent != false;
    try {
      final session = await runtime.createInteractiveSession(
        title,
        agentId: agent,
        stillCurrent: current,
      );
      if (!mounted || session == null || !current() || runtime.activeSessionId != session.id) return;
      _syncDraftInputOnSessionChange();
      if (sheet != null && sheet.mounted) {
        Navigator.of(sheet).pop();
      } else {
        OxToast.show(context, '已开启新对话', tone: OxToastTone.info);
      }
    } on OxHarnessException catch (error) {
      if (mounted && current()) OxToast.show(context, error.message, tone: OxToastTone.error);
    } on Exception {
      if (mounted && current()) OxToast.show(context, '无法创建会话，请检查应用存储后重试。', tone: OxToastTone.error);
    }
  }

  Future<void> _compactActiveSession() async {
    final owner = _runtime;
    final revision = owner.sessionSelectionRevision;
    final message = owner.activeSession.usesDesktopSettings || owner.activeAgentUsesHarness
        ? await owner.runHarnessCompact()
        : (await owner.requestLocalSessionCompaction()).message;
    if (!mounted || _runtime != owner || owner.sessionSelectionRevision != revision) return;
    OxToast.show(context, message, tone: OxToastTone.info);
  }

  Widget _buildSlashCommandTray(
    OxThemeTokens t,
    List<({String cmd, String label, String desc, IconData icon})> items,
  ) {
    final c = t.colors;
    return Container(
      decoration: BoxDecoration(
        color: c.surfaceElevated,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.borderDefault),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: c.shadowColor.withValues(alpha: 0.18),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: () => _executeSlashCommand(items[i].cmd),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      Icon(items[i].icon, size: 17, color: c.accentInk),
                      const SizedBox(width: 10),
                      Text(
                        items[i].cmd,
                        style: t.typography.mono.copyWith(
                          fontWeight: FontWeight.w600,
                          color: c.accentInk,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${items[i].label} · ${items[i].desc}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.typography.bodyMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (i < items.length - 1)
              Divider(height: 1, color: c.borderSubtle),
          ],
        ],
      ),
    );
  }

  ({String label, VoidCallback onTap})? _resolveFollowUpAction() {
    final message = _runtime.messages.lastOrNull;
    if (message == null || message.isUser) return null;
    for (final trace in message.toolChain.reversed) {
      if (trace.resolvedOutcome != OxToolCallOutcome.failed ||
          !OxToolPresentation.canInspectTerminal(message, trace)) {
        continue;
      }
      final endpoint = message.backend.isEmpty
          ? OxToolPresentation.wirelessPairingTarget(trace)
          : null;
      if (endpoint != null && widget.onPairDevice != null) {
        return (
          label: '重新配对设备',
          onTap: () => widget.onPairDevice!(endpoint),
        );
      }
      if (widget.onOpenTerminalFromToolCard != null) {
        return (
          label: '在终端排查',
          onTap: () =>
              _openFromToolCard(message.id, widget.onOpenTerminalFromToolCard),
        );
      }
    }
    return null;
  }

  Widget _buildFollowUpActionPill(
    OxThemeTokens t,
    ({String label, VoidCallback onTap}) action,
  ) {
    final c = t.colors;
    final isLight = t.brightness == Brightness.light;
    final pill = Container(
      constraints: const BoxConstraints(minHeight: 42),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: isLight ? c.surfaceTinted : c.surfaceElevated,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: c.borderStrong,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            action.label,
            style: t.typography.label.copyWith(
              fontWeight: FontWeight.w500,
              color: c.accentInk,
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '›',
            style: t.typography.body.copyWith(
              color: c.accentInk,
            ),
          ),
        ],
      ),
    );

    return OxPressScale(
      onTap: action.onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          boxShadow: [
            BoxShadow(
              color: c.shadowColor,
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: (!isLight && OxGlassScope.allowsBlur(context) && t.glass.blurSigma > 0)
            ? ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: BackdropFilter(
                  filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                  child: pill,
                ),
              )
            : pill,
      ),
    );
  }

  Widget _buildAttachmentDraftIssue(
    OxThemeTokens t,
    OxChatAttachmentIssue issue,
  ) {
    final isTextLimit = issue.kind == OxChatAttachmentIssueKind.textLimit;
    return Semantics(
      liveRegion: true,
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: t.spacing.sm,
        children: [
          Text(
            '${issue.attachment.name}：${issue.message}',
            style: t.typography.bodyMuted.copyWith(color: t.colors.statusError),
          ),
          OxButton(
            label: isTextLimit ? '预览并摘录' : '切换模型',
            size: OxButtonSize.compact,
            tone: OxButtonTone.secondary,
            onPressed: isTextLimit
                ? () => _previewPendingAttachment(issue.attachment)
                : () => _openQuickModelSwitcherSheet(visionOnly: true),
          ),
        ],
      ),
    );
  }

  Future<void> _previewPendingAttachment(OxChatAttachment attachment) async {
    if (!_runtime.pendingAttachments.contains(attachment)) return;
    final resumeKeyboard =
        defaultTargetPlatform == TargetPlatform.android &&
        _inputFocusNode.hasPrimaryFocus &&
        View.of(context).viewInsets.bottom > 0;
    final owner = _runtime.activeSession;
    final agent = owner.agentId;
    final selectedAgent = _runtime.appProviders?.currentAgentId;
    final selectionRevision = _runtime.sessionSelectionRevision;
    final original = _inputCtrl.value;
    _inputFocusNode.unfocus();
    await showChatAttachmentPreview(
      context,
      attachment,
      runtime: _runtime,
      editorDraft: visibleDraft,
      onDraftChanged: refreshSharedDraft,
    );
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (!resumeKeyboard ||
        !mounted ||
        !widget.chatVisible ||
        !identical(_runtime.activeSession, owner) ||
        _runtime.sessionSelectionRevision != selectionRevision ||
        owner.agentId != agent ||
        _runtime.appProviders?.currentAgentId != selectedAgent ||
        _runtime.pendingUserQuestion != null ||
        !_inputFocusNode.canRequestFocus ||
        ModalRoute.of(context)?.isCurrent == false ||
        (lifecycle != null && lifecycle != AppLifecycleState.resumed)) {
      return;
    }
    if (_inputCtrl.text == original.text &&
        original.selection.isValid &&
        _inputCtrl.selection != original.selection) {
      _inputCtrl.selection = original.selection;
    }
    _inputFocusNode.requestFocus();
  }

  Widget? _buildDraftItems(
    OxThemeTokens t,
    BuildContext context,
    double readingWidth,
    List<OxMusicInvitation> invitations, {
    required bool compact,
  }) {
    final attachments = _runtime.pendingAttachments;
    if (attachments.isEmpty && invitations.isEmpty) {
      _draftItemsCache = null;
      return null;
    }

    final textScaler = MediaQuery.textScalerOf(context);
    final labelSize = t.typography.label.fontSize ?? 14;
    final labelScale = textScaler.scale(labelSize) / labelSize;
    final chipWidth = compact
        ? math.min(280.0, readingWidth * 0.40)
        : math.min(readingWidth, (readingWidth >= 600 ? 280 : 210) * labelScale);
    final layout = (
      owner: _runtime.activeSession,
      selection: _runtime.sessionSelectionRevision,
      theme: t,
      textScaler: textScaler,
      pixelRatio: MediaQuery.devicePixelRatioOf(context),
      width: chipWidth,
      compact: compact,
    );
    final cached = _draftItemsCache;
    if (cached != null &&
        cached.layout == layout &&
        cached.tokens == t &&
        listEquals(cached.attachments, attachments) &&
        listEquals(cached.invitations, invitations)) {
      return cached.child;
    }

    // 失效项放在可见端，保持发送时的原始顺序。
    final shown = _invalidDraftFiles.isEmpty ? attachments : [
      ...attachments.where(_invalidDraftFiles.containsKey),
      ...attachments.where((item) => !_invalidDraftFiles.containsKey(item)),
    ];
    const key = ValueKey('chat_draft_items');
    final strip = SingleChildScrollView(
      key: compact ? null : key,
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: t.spacing.sm,
        children: [
          for (final attachment in shown)
            _buildPendingAttachmentChip(
              t,
              attachment,
              chipWidth,
              compact: compact,
            ),
          for (final invitation in invitations)
            _buildDraftItemChip(
              t,
              title: OxMusicInvitation.title,
              detail: compact ? '' : OxMusicInvitation.source,
              maxWidth: chipWidth,
              leading: compact
                  ? null
                  : _buildDraftItemIcon(t, Icons.headphones_rounded),
              onRemove: () => _removeDraftInvitation(
                invitation,
                owner: layout.owner,
                selection: layout.selection,
              ),
            ),
        ],
      ),
    );
    final child = compact
        ? TextFieldTapRegion(
            key: key,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: chipWidth),
              child: strip,
            ),
          )
        : strip;
    // 输入高度变化也会重新布局工作台，复用同一附件行和滚动位置。
    _draftItemsCache = (
      layout: layout,
      attachments: attachments,
      invitations: invitations,
      tokens: t,
      child: child,
    );
    return child;
  }

  Widget _buildPendingAttachmentChip(
    OxThemeTokens t,
    OxChatAttachment att,
    double maxWidth, {
    required bool compact,
  }) {
    final runtime = _runtime;
    final revision = runtime.sessionSelectionRevision;
    bool current() => mounted && identical(_runtime, runtime) &&
        runtime.sessionSelectionRevision == revision &&
        runtime.pendingAttachments.contains(att);
    final path = att.path.trim();
    final issue = _invalidDraftFiles[att];
    final placeholder = compact
        ? null
        : _buildDraftItemIcon(t, switch (att.kind) {
            OxAttachmentKind.image => Icons.image_outlined,
            OxAttachmentKind.audio => Icons.audiotrack_outlined,
            _ => Icons.description_outlined,
          });
    final leading = issue != null && !compact
        ? Icon(Icons.error_outline, color: t.colors.statusError)
        : placeholder != null &&
            att.kind == OxAttachmentKind.image &&
            path.isNotEmpty
        ? ClipRRect(
            borderRadius: BorderRadius.circular(7),
            child: Image.file(
              File(path),
              width: 34,
              height: 34,
              cacheWidth: (34 * MediaQuery.devicePixelRatioOf(context)).ceil(),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => placeholder,
            ),
          )
        : placeholder;
    return Semantics(
      button: true,
      liveRegion: issue != null,
      label: issue == null ? '预览附件 ${att.name}' : '重新选择附件 ${att.name}',
      child: InkWell(
        borderRadius: t.radius.controlBorderRadius,
        onTap: () {
          if (!current()) return;
          if (issue == null) {
            _previewPendingAttachment(att);
          } else {
            _pickAttachment(imagesOnly: att.kind == OxAttachmentKind.image, replace: att);
          }
        },
        child: _buildDraftItemChip(
          t,
          title: att.name,
          fileName: true,
          invalid: issue != null,
          detail: issue != null ? '$issue · 重选' : compact ? '' : att.sizeLabel,
          maxWidth: maxWidth,
          leading: leading,
          onRemove: () {
            if (current()) runtime.removePendingAttachment(att.id);
          },
        ),
      ),
    );
  }

  Widget _buildDraftItemIcon(OxThemeTokens t, IconData icon) => Container(
    width: 32,
    height: 32,
    decoration: BoxDecoration(
      color: t.colors.surfaceMuted,
      borderRadius: BorderRadius.circular(7),
    ),
    alignment: Alignment.center,
    child: Icon(icon, size: 17, color: t.colors.contentSecondary),
  );

  Widget _buildDraftItemChip(
    OxThemeTokens t, {
    required String title,
    required String detail,
    required double maxWidth,
    required Widget? leading,
    required VoidCallback onRemove,
    bool fileName = false,
    bool invalid = false,
  }) {
    final c = t.colors;
    final titleStyle = t.typography.label.copyWith(
      color: c.contentPrimary,
      fontWeight: FontWeight.w500,
    );
    return Container(
      constraints: BoxConstraints(maxWidth: maxWidth),
      padding: leading == null
          ? const EdgeInsets.only(left: 8, right: 2)
          : const EdgeInsets.fromLTRB(6, 5, 4, 5),
      decoration: BoxDecoration(
        color: c.surfaceElevated,
        borderRadius: t.radius.controlBorderRadius,
        border: Border.all(color: invalid ? c.statusError : c.borderDefault, width: t.components.borderThin),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null) ...[leading, const SizedBox(width: 8)],
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (fileName)
                  OxAttachmentName(title, style: titleStyle)
                else
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: titleStyle),
                if (detail.isNotEmpty)
                  Text(
                    detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: invalid
                        ? t.typography.label.copyWith(color: c.statusError)
                        : t.typography.mono.copyWith(
                            fontSize: t.typography.sp(10.5, max: 14.5),
                            color: c.inkMuted,
                          ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 2),
          Semantics(
            button: true,
            label: '移除附件 $title',
            onTap: onRemove,
            child: TextFieldTapRegion(
              child: OxKeyboardAction(
                onActivate: onRemove,
                surfaceColor: c.surfaceElevated,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  onTap: onRemove,
                  canRequestFocus: false,
                  excludeFromSemantics: true,
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox.square(
                    dimension: 44,
                    child: Icon(Icons.close_rounded, size: 16, color: c.inkMuted),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openQuickProfileSheet([BuildContext? trigger]) =>
      OxUserProfileSheet.show(
        context,
        widget.providers,
        saveLabel: '保存资料',
        trigger: trigger,
      );

  Future<void> _openQuickModelSwitcherSheet({bool visionOnly = false}) async {
    await OxSheet.show<void>(
      context,
      title: visionOnly ? '切换到支持图片的模型' : '快速切换模型与推理参数',
      child: StatefulBuilder(
        builder: (ctx, setSheetState) {
          final t = OxThemeScope.of(ctx);
          final c = t.colors;
          final sp = t.spacing;
          final agents =
              widget.providers.agents.where((a) => !a.archived).toList();
          final session = _runtime.activeSession;
          final availableModels = <OxProviderConfig, List<String>>{};
          if (!session.usesDesktopSettings && !_runtime.activeAgentUsesHarness) {
            for (final provider in widget.providers.providers.where((p) => p.isConfigured)) {
              final offered = _runtime.sessionModelsOf(session, provider);
              final models = visionOnly
                  ? offered.where((model) => provider.capabilitiesForModel(model).supportsVision).toList()
                  : offered;
              if (models.isNotEmpty) availableModels[provider] = models;
            }
          }
          final activeAgent = widget.providers.resolveAgent(
            session.agentId,
          );
          final boundProvider = _runtime.apiProviderOf(session);
          final effectiveModel = _runtime.activeEffectiveModel;
          return ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 540),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('当前智能体', style: t.typography.label),
                  SizedBox(height: sp.xs + 2),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final ag in agents)
                        OxPressScale(
                          pressedScale: 0.95,
                          onTap: () {
                            _runtime.updateActiveSessionBinding(agentId: ag.id);
                            setSheetState(() {});
                          },
                          child: AnimatedContainer(
                            duration: OxMotionScope.of(ctx).microDuration,
                            padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
                            decoration: BoxDecoration(
                              color: ag.id == activeAgent.id
                                  ? c.surfaceTinted
                                  : c.surfaceElevated,
                              borderRadius: t.radius.controlBorderRadius,
                              border: Border.all(
                                color: ag.id == activeAgent.id
                                    ? c.brandPrimary
                                    : c.borderDefault,
                                width: ag.id == activeAgent.id ? 1.4 : 0.9,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                OxAvatar(
                                  name: ag.name,
                                  avatarSpec: ag.avatar,
                                  size: 22,
                                  isAssistant: true,
                                  circular: true,
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  ag.name,
                                  style: t.typography.label.copyWith(
                                    color: ag.id == activeAgent.id
                                        ? c.accentInk
                                        : c.contentPrimary,
                                    fontWeight: ag.id == activeAgent.id
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (boundProvider != null && _runtime.activeSession.desktopProjectRoute == null) ...[
                    SizedBox(height: sp.md),
                    if (!_runtime.activeAgentUsesHarness)
                      AgentSamplingFields(
                        agent: activeAgent,
                        provider: boundProvider,
                        model: effectiveModel,
                        showSlider: false,
                        onTemperature: (value) {
                          final current = widget.providers.activeAgentById(activeAgent.id);
                          if (current == null || _runtime.activeSession.agentId != current.id) {
                            return;
                          }
                          widget.providers.upsertAgent(
                            current.copyWith(temperature: value, inheritTemperature: value == null),
                          );
                          setSheetState(() {});
                        },
                      ),
                    if (boundProvider.supportsThinking ||
                        (effectiveModel.isNotEmpty &&
                            boundProvider
                                .capabilitiesForModel(effectiveModel)
                                .supportsThinking)) ...[
                      SizedBox(height: sp.md),
                      Text('思考强度', style: t.typography.label),
                      SizedBox(height: sp.xs + 2),
                      OxChoiceChipGroup<String>(
                        scrollable: false,
                        compact: true,
                        items: const <OxSegmentItem<String>>[
                          OxSegmentItem(value: 'auto', label: '自动'),
                          OxSegmentItem(value: 'none', label: '关闭'),
                          OxSegmentItem(value: 'low', label: '低'),
                          OxSegmentItem(value: 'medium', label: '中'),
                          OxSegmentItem(value: 'high', label: '高'),
                          OxSegmentItem(value: 'max', label: '最大'),
                        ],
                        selectedValue: effectiveModel.isNotEmpty
                            ? boundProvider.effectiveReasoningEffortFor(
                                effectiveModel,
                              )
                            : (boundProvider.reasoningEffort.isEmpty
                                  ? 'auto'
                                  : boundProvider.reasoningEffort),
                        onChanged: (effort) {
                          final updatedSettings =
                              Map<String, OxProviderModelSettings>.from(
                                boundProvider.modelSettings,
                              );
                          if (effectiveModel.isNotEmpty &&
                              updatedSettings.containsKey(effectiveModel)) {
                            final prev = updatedSettings[effectiveModel]!;
                            updatedSettings[effectiveModel] =
                                OxProviderModelSettings(
                                  contextTokens: prev.contextTokens,
                                  maxTokens: prev.maxTokens,
                                  thinkingLevel: effort,
                                  temperature: prev.temperature,
                                  topP: prev.topP,
                                  topK: prev.topK,
                                  presencePenalty: prev.presencePenalty,
                                  frequencyPenalty: prev.frequencyPenalty,
                                );
                          }
                          widget.providers.upsertProvider(
                            boundProvider.copyWith(
                              reasoningEffort: effort,
                              modelSettings: updatedSettings,
                            ),
                          );
                          setSheetState(() {});
                          const labels = <String, String>{
                            'auto': '自动',
                            'none': '关闭',
                            'low': '低',
                            'medium': '中',
                            'high': '高',
                            'max': '最大',
                          };
                          OxToast.show(
                            context,
                            '思考强度已设为 ${labels[effort] ?? effort}',
                            tone: OxToastTone.info,
                          );
                        },
                      ),
                    ],
                  ],
                  SizedBox(height: sp.md),
                  if (visionOnly && availableModels.isEmpty)
                    Text('暂无支持图片的模型。', style: t.typography.bodyMuted),
                  if (availableModels.isNotEmpty && _runtime.activeSession.desktopProjectRoute == null) ...[
                    if (!visionOnly)
                      Text('可用模型（点击立即切换）', style: t.typography.label),
                    SizedBox(height: sp.xs + 2),
                    for (final p in availableModels.keys) ...[
                      Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                p.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.typography.topBarSubtitle.copyWith(
                                  color: c.contentSecondary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            if (!visionOnly &&
                                (p.supportsThinking ||
                                    p.supportsVision ||
                                    p.supportsTools))
                              Text(
                                [
                                  if (p.supportsThinking) '思考',
                                  if (p.supportsVision) '视觉',
                                  if (p.supportsTools) '工具',
                                ].join(' · '),
                                style: t.typography.label.copyWith(
                                  color: c.inkMuted,
                                ),
                              ),
                          ],
                        ),
                      ),
                      OxChoiceChipGroup<String>(
                        items: availableModels[p]!
                            .map((m) => OxSegmentItem(value: m, label: m))
                            .toList(),
                        selectedValue: boundProvider?.id == p.id ? effectiveModel : '',
                        onChanged: (m) {
                          final error = _runtime.setSessionApiModel(
                            session,
                            providerId: p.id,
                            model: m,
                          );
                          if (error != null) {
                            OxToast.show(ctx, error, tone: OxToastTone.error);
                            return;
                          }
                          Navigator.of(ctx).pop();
                          OxToast.show(
                            context,
                            '此会话已切换至 ${p.name} · $m',
                            tone: OxToastTone.success,
                          );
                        },
                      ),
                      SizedBox(height: sp.sm),
                    ],
                  ],
                  SizedBox(height: sp.xs),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (widget.onOpenSessionSettings != null)
                        OxButton(
                          label: '会话设置',
                          icon: Icons.tune_rounded,
                          tone: OxButtonTone.secondary,
                          size: OxButtonSize.compact,
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            widget.onOpenSessionSettings!();
                          },
                        ),
                      if (widget.onOpenProviders != null)
                        OxButton(
                          label: visionOnly ? '模型与服务商' : '完整推理参数',
                          icon: Icons.settings_input_component_rounded,
                          tone: OxButtonTone.secondary,
                          size: OxButtonSize.compact,
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            widget.onOpenProviders!();
                          },
                        ),
                      OxButton(
                        label: '会话管理',
                        icon: Icons.forum_outlined,
                        tone: OxButtonTone.ghost,
                        size: OxButtonSize.compact,
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          _openSessionSheet();
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _saveMessageAsMemory(
    ({String agentId, String sessionId, String title}) origin,
    OxChatMessage message, {
    String? correctionText,
  }) async {
    final providers = widget.providers;
    final runtime = _runtime;
    String? validate() {
      if (!mounted ||
          !identical(widget.providers, providers) ||
          !identical(_runtime, runtime) ||
          runtime.activeSessionId != origin.sessionId ||
          providers.currentAgentId != origin.agentId ||
          providers.activeAgentById(origin.agentId) == null ||
          !runtime.sessions.any(
            (s) => s.id == origin.sessionId && s.agentId == origin.agentId,
          )) {
        return '来源会话或 Agent 已变更。请重新打开消息。';
      }
      if (correctionText != null) {
        final current = runtime.locateMessageForReading(
          agentId: origin.agentId,
          sessionId: origin.sessionId,
          messageId: message.id,
        )?.message;
        if (current == null) return '来源消息已删除或不可用。';
        final shown = current.visibleTextAt(DateTime.now().millisecondsSinceEpoch);
        if (current.deliveryState != 'sent' ||
            current.text != correctionText ||
            shown != correctionText) {
          return '来源消息已更改。请重新打开消息核对。';
        }
      } else if (!runtime
          .messagesOf(origin.sessionId)
          .any((row) => row.id == message.id)) {
        return '来源消息已删除。';
      }
      return null;
    }

    final issue = validate();
    if (issue != null) {
      OxToast.show(context, issue);
      return;
    }
    final visible =
        correctionText ??
        message.visibleTextAt(DateTime.now().millisecondsSinceEpoch);
    if (visible.trim().isEmpty) return;
    final source = (
      sessionId: origin.sessionId,
      messageId: message.id,
      title: origin.title,
      content: visible,
    );
    if (correctionText != null) {
      await showMessageMemoryRevision(
        context,
        providers: providers,
        agentId: origin.agentId,
        source: source,
        validate: validate,
      );
      return;
    }
    final saved = await showMemoryEditor(
      context,
      providers: providers,
      agentId: origin.agentId,
      source: source,
      validate: validate,
    );
    if (mounted && saved) {
      OxToast.show(context, '记忆已保存', tone: OxToastTone.success);
    }
  }

  Future<void> _chooseGreeting(OxChatMessage message) async {
    final session = _runtime.activeSessionId;
    final previous = message.text;
    final choices = _runtime.cardGreetingChoices(message);
    if (choices.isEmpty) return;
    final selected = await showCardGreetings(
      context,
      greetings: choices,
      selected: previous,
    );
    if (!mounted || selected == null || _runtime.activeSessionId != session) {
      return;
    }
    if (!_runtime.chooseCardGreeting(
      session,
      message,
      previous: previous,
      selected: selected,
    )) {
      OxToast.show(context, '这条开场白未更改');
    }
  }

  Future<void> _openMessageActionsSheet(OxChatMessage m) async {
    if (_runtime.multiSelect) return;
    final origin = (
      agentId: _runtime.activeSession.agentId,
      sessionId: _runtime.activeSessionId,
      title: _runtime.activeSession.title,
    );
    final visible = m.visibleTextAt(DateTime.now().millisecondsSinceEpoch);
    final canRead = visible.trim().isNotEmpty;
    final hasAgent = widget.providers.activeAgentById(origin.agentId) != null;
    final canReviseMemory =
        canRead &&
        hasAgent &&
        m.deliveryState == 'sent' &&
        m.isModelHistory &&
        !m.isLocalSummary &&
        visible == m.text;
    unawaited(HapticFeedback.mediumImpact());
    final t = OxThemeScope.of(context);
    final c = t.colors;
    await OxSheet.show<void>(
      context,
      title: m.isUser ? '消息操作' : '回复操作',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (canRead) OxListTile(
            leading: Icon(Icons.copy_rounded, size: 18, color: c.contentPrimary),
            title: visible == m.text ? '复制全文' : '复制已显示内容',
            onTap: () {
              Navigator.of(context).pop();
              final text = m.visibleTextAt(DateTime.now().millisecondsSinceEpoch);
              if (text.isEmpty) return;
              unawaited(Clipboard.setData(ClipboardData(text: text)));
              OxToast.show(context, '已复制消息内容', tone: OxToastTone.success);
            },
          ),
          if (canRead && !m.isUser)
            OxListTile(
              leading: Icon(Icons.article_outlined, size: 18, color: c.contentPrimary),
              title: 'Markdown 预览',
              onTap: () {
                Navigator.of(context).pop();
                _openMarkdownPreview(m);
              },
            ),
          OxListTile(
            leading: Icon(
              Icons.format_quote_rounded,
              size: 18,
              color: c.contentPrimary,
            ),
            title: '引用回复',
            onTap: () {
              Navigator.of(context).pop();
              _setPendingQuote(m);
            },
          ),
          if (canRead && hasAgent)
            OxListTile(
              leading: Icon(
                Icons.bookmark_add_outlined,
                size: 18,
                color: c.contentPrimary,
              ),
              title: '存为记忆',
              onTap: () {
                Navigator.of(context).pop();
                _saveMessageAsMemory(origin, m);
              },
            ),
          if (canReviseMemory)
            OxListTile(
              leading: Icon(
                Icons.edit_note_rounded,
                size: 18,
                color: c.contentPrimary,
              ),
              title: '用消息校订记忆',
              onTap: () {
                Navigator.of(context).pop();
                _saveMessageAsMemory(origin, m, correctionText: visible);
              },
            ),
          OxListTile(
            leading: Icon(
              Icons.info_outline_rounded,
              size: 18,
              color: c.contentPrimary,
            ),
            title: '查看消息详情',
            onTap: () {
              Navigator.of(context).pop();
              _openMessageDetailSheet(m);
            },
          ),
          if (!m.isUser && m.sentPromptSnapshot != null)
            OxListTile(
              leading: Icon(
                Icons.article_outlined,
                size: 18,
                color: c.brandPrimary,
              ),
              title: '查看完整提示词',
              onTap: () {
                Navigator.of(context).pop();
                showOxSentPromptSnapshot(context, m.sentPromptSnapshot!);
              },
            ),
          if (_runtime.canEditMessage(m))
            OxListTile(
              leading: Icon(
                Icons.edit_outlined,
                size: 18,
                color: c.contentPrimary,
              ),
              title: '编辑内容',
              onTap: () {
                Navigator.of(context).pop();
                _openEditMessageSheet(m);
              },
            ),
          if (!m.isUser && m.isModelHistory && _runtime.parkedTerminalReplyFor(m) == null)
            OxListTile(
              leading: Icon(
                Icons.refresh_rounded,
                size: 18,
                color: c.contentPrimary,
              ),
              title: _regenerateLabel(m),
              onTap: () {
                Navigator.of(context).pop();
                if (_runtime.activeSessionId == origin.sessionId) {
                  unawaited(_runtime.regenerateMessage(m.id));
                }
              },
            ),
          OxListTile(
            leading: Icon(
              Icons.checklist_rounded,
              size: 18,
              color: c.contentPrimary,
            ),
            title: '进入多选模式',
            onTap: () {
              Navigator.of(context).pop();
              if (_runtime.activeSessionId == origin.sessionId &&
                  _runtime.activeSession.agentId == origin.agentId &&
                  _runtime.messages.contains(m)) {
                _runtime.enterMultiSelect(m.id);
              }
            },
          ),
          OxListTile(
            leading: Icon(
              Icons.delete_outline_rounded,
              size: 18,
              color: c.danger,
            ),
            title: '删除消息',
            destructive: true,
            showDivider: false,
            onTap: () {
              Navigator.of(context).pop();
              if (_runtime.activeSessionId == origin.sessionId &&
                  _runtime.activeSession.agentId == origin.agentId) {
                unawaited(_confirmDeleteMessages(m));
              }
            },
          ),
        ],
      ),
    );
  }

  Future<void> _openSessionSheet() async {
    await OxSheet.show<void>(
      context,
      title: '会话、智能体与模型',
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(
            text: _runtime.sessionLibraryTitle(_runtime.activeSession),
          ),
        ],
        builder: (_, ctrls) {
          final renameCtrl = ctrls.first;
          return StatefulBuilder(
            builder: (ctx, setSheetState) {
              final t = OxThemeScope.of(ctx);
              final c = t.colors;
              final agents = widget.providers.agents;
              final recent = _runtime.recentSessions;
              final session = _runtime.activeSession;
              final activeAgent =
                  widget.providers.resolveAgent(session.agentId);
              final boundProvider =
                  _runtime.apiProviderOf(session) ?? widget.providers.resolveProviderForAgent(activeAgent);
              final availableModels = boundProvider?.isConfigured == true
                  ? _runtime.sessionModelsOf(session, boundProvider!)
                  : const <String>[];
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: OxTextField(
                          controller: renameCtrl,
                          label: '会话标题',
                        ),
                      ),
                      const SizedBox(width: 8),
                      OxButton(
                        label: '保存',
                        tone: OxButtonTone.primary,
                        onPressed: () {
                          _runtime.renameActiveSession(renameCtrl.text);
                          Navigator.of(ctx).pop();
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text('智能体', style: t.typography.label),
                  const SizedBox(height: 6),
                  OxChoiceChipGroup<String>(
                    items: agents
                        .map((ag) => OxSegmentItem(value: ag.id, label: ag.name))
                        .toList(),
                    selectedValue: _runtime.activeSession.agentId,
                    onChanged: (agId) {
                      _runtime.updateActiveSessionBinding(agentId: agId);
                      setSheetState(() {});
                    },
                  ),
                  if (!_runtime.activeAgentUsesHarness &&
                      !session.usesDesktopSettings &&
                      (availableModels.isNotEmpty || session.modelOverride.isNotEmpty)) ...[
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Text('会话模型', style: t.typography.label),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '切换后对下一条消息生效',
                            style: t.typography.topBarSubtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    OxChoiceChipGroup<String>(
                      items: <String>['', ...availableModels]
                          .map(
                            (m) => OxSegmentItem(
                              value: m,
                              label: m.isEmpty ? '跟随默认' : m,
                            ),
                          )
                          .toList(),
                      selectedValue: session.modelOverride,
                      onChanged: (m) {
                        final error = _runtime.setSessionApiModel(
                          session,
                          providerId: m.isEmpty ? '' : boundProvider!.id,
                          model: m,
                        );
                        if (error != null) {
                          OxToast.show(ctx, error, tone: OxToastTone.error);
                          return;
                        }
                        setSheetState(() {});
                        OxToast.show(
                          context,
                          m.isEmpty
                              ? '已恢复跟随默认模型，下一条消息起生效'
                              : '已切换为 ${boundProvider!.name} · $m，下一条消息起生效',
                          tone: OxToastTone.info,
                        );
                      },
                    ),
                  ],
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OxButton(
                        label: '新建会话',
                        size: OxButtonSize.compact,
                        onPressed: () => _createInteractiveChat(
                          '新对话 ${_runtime.sessions.length + 1}',
                          sheet: ctx,
                        ),
                      ),
                      if (widget.onOpenProviders != null)
                        OxButton(
                          label: '模型与服务商',
                          tone: OxButtonTone.secondary,
                          size: OxButtonSize.compact,
                          onPressed: () {
                            Navigator.of(ctx).pop();
                            widget.onOpenProviders!();
                          },
                        ),
                      OxButton(
                        label: '导出会话',
                        tone: OxButtonTone.secondary,
                        size: OxButtonSize.compact,
                        onPressed: () {
                          Navigator.of(ctx).pop();
                          _openExportSheet();
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text('近期对话', style: t.typography.label),
                  const SizedBox(height: 6),
                  Container(
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: c.surfaceSubtle.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: c.border),
                    ),
                    child: Column(
                      children: [
                        for (final (i, session) in recent.indexed) ...[
                          OxListTile(
                            title: _runtime.sessionLibraryTitle(session),
                            subtitle:
                                [if (session.isPinned) '已置顶', widget.providers.resolveAgent(session.agentId).name, _runtime.sessionLibraryTimeLabel(session)].where((s) => s.isNotEmpty).join(' · '),
                            selected: session.id ==
                                _runtime.activeSessionId,
                            showDivider: i < recent.length - 1,
                            trailing: session.id ==
                                    _runtime.activeSessionId
                                ? const OxBadge(
                                    label: '当前',
                                    tone: OxBadgeTone.accent,
                                  )
                                : (_runtime.librarySessions.length > 1
                                      ? OxButton(
                                          label: '删除',
                                          tone: OxButtonTone.ghost,
                                          size: OxButtonSize.compact,
                                          onPressed: () async {
                                            final targetSession = session;
                                            final targetTitle = _runtime
                                                .sessionLibraryTitle(
                                                  targetSession,
                                                );
                                            final confirmed = await OxDialog.confirm(
                                              ctx,
                                              title: '删除对话',
                                              message:
                                                  '将永久删除「$targetTitle」及全部消息记录，此操作不可恢复。',
                                              confirmLabel: '确认删除',
                                              destructive: true,
                                            );
                                            if (!confirmed || !mounted) return;
                                            _runtime.deleteSessionFamily(
                                              targetSession.id,
                                            );
                                            _syncDraftInputOnSessionChange();
                                            if (ctx.mounted) {
                                              Navigator.of(ctx).pop();
                                            }
                                            OxToast.show(
                                              context,
                                              '已删除对话「$targetTitle」',
                                              tone: OxToastTone.success,
                                            );
                                          },
                                        )
                                      : null),
                            onTap: () {
                              _runtime.switchSession(session.id);
                              _syncDraftInputOnSessionChange();
                              Navigator.of(ctx).pop();
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _openBranchesSheet(OxChatMessage m) async {
    if (_runtime.multiSelect) return;
    final owner = _runtime.activeSessionId;
    final versions = _runtime.replyVersions(m.id);
    if (versions.length < 2) return;
    final t = OxThemeScope.of(context);
    final c = t.colors;
    await OxSheet.show<void>(
      context,
      title: '回复版本',
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 460),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: List<Widget>.generate(versions.length, (i) {
              final version = versions[i];
              final active = version.selected;
              final text = version.text;
              return Padding(
                padding: EdgeInsets.only(bottom: t.spacing.sm),
                child: OxCard(
                  highlighted: active,
                  onTap: () {
                    _pendingBranchAnchorTop = _scrollCtrl.hasClients
                        ? _readingRow(_scrollCtrl.position, messageId: m.id)?.top
                        : null;
                    final switched = _runtime.selectReplyVersion(
                      owner,
                      m.id,
                      version,
                    );
                    Navigator.of(context).pop();
                    if (!switched) return;
                    OxToast.show(
                      context,
                      '已切换至版本 ${i + 1}',
                      tone: OxToastTone.info,
                    );
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '版本 ${i + 1} · ${text.length} 字',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.typography.cardTitle,
                            ),
                          ),
                          OxButton(
                            label: '复制',
                            tone: OxButtonTone.ghost,
                            size: OxButtonSize.compact,
                            onPressed: text.isEmpty
                                ? null
                                : () {
                                    unawaited(
                                      Clipboard.setData(
                                        ClipboardData(text: text),
                                      ),
                                    );
                                    OxToast.show(
                                      context,
                                      '已复制版本 ${i + 1}',
                                      tone: OxToastTone.success,
                                    );
                                  },
                          ),
                          const SizedBox(width: 4),
                          OxBadge(
                            label: active ? '当前使用' : '切换',
                            tone: active
                                ? OxBadgeTone.accent
                                : OxBadgeTone.neutral,
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: c.surfaceSubtle,
                          borderRadius: t.radius.controlBorderRadius,
                        ),
                        child: Text(
                          version.preview,
                          maxLines: 5,
                          overflow: TextOverflow.ellipsis,
                          style: t.typography.bodyMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }

  Future<void> _openMessageDetailSheet(OxChatMessage m) async {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final activeAgent = _messageAgent(m);
    final senderName = m.isUser
        ? (m.sourceAuthorLabel ?? widget.providers.userNickname)
        : activeAgent.name;
    final avatarSpec = m.isUser
        ? (m.transcriptAuthor == null ? widget.providers.userAvatar : '')
        : activeAgent.avatar;
    final latencyLabel = m.formatLatency();
    final sourceText = m.rawMarkdown.isEmpty ? m.text : m.rawMarkdown;
    await OxSheet.show<void>(
      context,
      title: '消息详情',
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 480),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  OxAvatar(
                    name: senderName,
                    avatarSpec: avatarSpec,
                    size: 32,
                    isAssistant: !m.isUser,
                  ),
                  SizedBox(width: sp.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          senderName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: t.typography.body.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (m.isCardGreeting || m.isContactReply ||
                            m.modelLabel.isNotEmpty ||
                            m.backend.isNotEmpty ||
                            m.timestampLabel.isNotEmpty)
                          Text(
                            [
                              if (m.isCardGreeting) '角色卡开场白',
                              if (m.isContactReply) '主动联系',
                              if (m.modelLabel.isNotEmpty)
                                m.modelLabel
                              else if (m.backend.isNotEmpty)
                                m.backend,
                              if (m.timestampLabel.isNotEmpty) m.timestampLabel,
                            ].join(' · '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: t.typography.mono.copyWith(
                              color: c.inkMuted,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              SizedBox(height: sp.md),
              Wrap(
                spacing: sp.sm,
                runSpacing: sp.sm,
                children: [
                  if (m.hasInputUsage)
                    OxBadge(label: '输入 ${m.inputTokens} tok'),
                  if (m.hasOutputUsage)
                    OxBadge(
                      label: '输出 ${m.outputTokens} tok',
                      tone: OxBadgeTone.accent,
                    ),
                  if (latencyLabel.isNotEmpty)
                    OxBadge(
                      label: '耗时 $latencyLabel',
                      tone: OxBadgeTone.success,
                    ),
                  if (m.thinkingText.trim().isNotEmpty)
                    OxBadge(
                      label: '思考 ${m.thinkingText.trim().length} 字',
                      tone: OxBadgeTone.neutral,
                    ),
                  if (!m.hasInputUsage &&
                      !m.hasOutputUsage &&
                      latencyLabel.isEmpty)
                    OxBadge(label: '字数 ${m.text.length}'),
                ],
              ),
              if (!m.isUser)
                ListenableBuilder(
                  listenable: _runtime,
                  builder: (_, _) => Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (m.firstRequest case final parameters?)
                        FirstRequestParameters(parameters),
                      if (m.hasPromptProfileDetails)
                        FirstRequestProfile(
                          m.firstPromptProfile,
                          operit: m.firstOperitPrompt,
                        ),
                    ],
                  ),
                ),
              if (!m.isUser && m.sentPromptSnapshot != null)
                SentPromptSnapshotTile(m.sentPromptSnapshot!),
              if (!m.isUser) FirstRequestMemory(_runtime, m),
              if (m.characterBookSources.isNotEmpty)
                CharacterBookSourcesTile(m.characterBookSources),
              SizedBox(height: sp.md),
              OxCard(
                padding: EdgeInsets.all(sp.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: sp.xs,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('原始 Markdown', style: t.typography.label),
                        ),
                        SizedBox(width: sp.sm),
                        OxButton(
                          label: '复制源码',
                          tone: OxButtonTone.ghost,
                          size: OxButtonSize.compact,
                          onPressed: () {
                            unawaited(
                              Clipboard.setData(
                                ClipboardData(text: sourceText),
                              ),
                            );
                            OxToast.show(
                              context,
                              '已复制原始 Markdown',
                              tone: OxToastTone.success,
                            );
                          },
                        ),
                      ],
                    ),
                    SelectableText(sourceText, style: t.typography.mono),
                  ],
                ),
              ),
              if (m.toolChain.isNotEmpty) ...[
                SizedBox(height: sp.md),
                Text(
                  '工具调用链（${m.toolChain.length} 次）',
                  style: t.typography.label,
                ),
                SizedBox(height: sp.sm),
                for (final tc in m.toolChain)
                  Builder(
                    builder: (_) {
                      final pres = OxToolPresentation.forTrace(tc);
                      final status = tc.resolvedOutcome;
                      return Container(
                        width: double.infinity,
                        margin: EdgeInsets.only(bottom: sp.sm),
                        padding: EdgeInsets.symmetric(
                          horizontal: sp.md,
                          vertical: sp.sm,
                        ),
                        decoration: BoxDecoration(
                          color: c.surfaceSubtle,
                          borderRadius: BorderRadius.circular(t.radius.sm),
                          border: Border.all(color: c.borderSubtle),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              pres.icon,
                              size: 16,
                              color: oxToolOutcomeColor(status, c),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${pres.detailTitle(tc.toolName)}${tc.durationMs > 0 ? ' · ${tc.durationMs}ms' : ''}',
                                    style: t.typography.body.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    status.label,
                                    style: t.typography.label.copyWith(
                                      color: oxToolOutcomeColor(status, c),
                                    ),
                                  ),
                                  if (tc.outputSummary.isNotEmpty)
                                    Text(
                                      tc.outputSummary,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: t.typography.bodyMuted,
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openEditMessageSheet(OxChatMessage m) async {
    if (!_runtime.messages.contains(m) || !_runtime.canEditMessage(m)) return;
    final session = _runtime.activeSessionId;
    final originalText = m.text;
    await OxSheet.show<void>(
      context,
      title: '编辑消息',
      child: OxModalControllers(
        create: () => <TextEditingController>[
          TextEditingController(text: originalText),
        ],
        builder: (sheetCtx, ctrls) {
          final ctrl = ctrls.first;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              OxTextField(controller: ctrl, maxLines: 4),
              const SizedBox(height: 12),
              OxButton(
                label: '保存修改',
                expanded: true,
                onPressed: () {
                  if (ctrl.text == originalText) {
                    Navigator.of(sheetCtx).pop();
                    return;
                  }
                  if (_runtime.activeSessionId != session ||
                      !_runtime.messages.contains(m) ||
                      !_runtime.canEditMessage(m) ||
                      m.text != originalText) {
                    OxToast.show(sheetCtx, '消息已更新，请重新打开后编辑。');
                    return;
                  }
                  _runtime.editMessage(m.id, ctrl.text);
                  Navigator.of(sheetCtx).pop();
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _copyChatMarkdown() async {
    final snapshot = _runtime.captureTranscript();
    if (snapshot.messages.isEmpty) {
      OxToast.show(context, '没有可导出的消息', tone: OxToastTone.info);
      return;
    }
    try {
      await Clipboard.setData(
        ClipboardData(text: snapshot.chunks(OxExportFormat.markdown).join()),
      );
      if (mounted) {
        OxToast.show(
          context,
          '已复制 ${snapshot.messages.length} 条消息（Markdown）',
          tone: OxToastTone.success,
        );
      }
    } on PlatformException {
      if (mounted) OxToast.show(context, '复制失败，请重试。', tone: OxToastTone.info);
    }
  }

  Future<void> _openExportSheet({bool selectedOnly = false}) =>
      OxChatExportSheet.show(
        context,
        _runtime.captureTranscript(selectedOnly: selectedOnly),
        selectedOnly: selectedOnly,
      );
}

class _ChatMessageAvatar extends StatefulWidget {
  const _ChatMessageAvatar({
    required this.name,
    required this.avatar,
    required this.size,
    required this.roundness,
    required this.onPat,
    this.isAssistant = false,
  });

  final String name;
  final String avatar;
  final double size;
  final double roundness;
  final bool isAssistant;
  final VoidCallback? onPat;

  @override
  State<_ChatMessageAvatar> createState() => _ChatMessageAvatarState();
}

class _ChatMessageAvatarState extends State<_ChatMessageAvatar>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(vsync: this);
  static final _turns = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0, end: 0.035), weight: 1),
    TweenSequenceItem(tween: Tween(begin: 0.035, end: -0.025), weight: 1),
    TweenSequenceItem(tween: Tween(begin: -0.025, end: 0), weight: 1),
  ]);

  void _pat() {
    final duration = OxMotionScope.of(context).scale(const Duration(milliseconds: 280));
    if (duration > Duration.zero) {
      _motion.duration = duration;
      _motion.forward(from: 0);
    }
    widget.onPat?.call();
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final avatar = OxAvatar(
      name: widget.name,
      avatarSpec: widget.avatar,
      size: widget.size,
      roundness: widget.roundness,
      isAssistant: widget.isAssistant,
    );
    if (widget.onPat == null) return avatar;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: '拍一拍 ${widget.name}',
      button: true,
      onTap: _pat,
      child: GestureDetector(
        excludeFromSemantics: true,
        behavior: HitTestBehavior.opaque,
        onDoubleTap: _pat,
        child: RotationTransition(turns: _motion.drive(_turns), child: avatar),
      ),
    );
  }
}

class _ChatMessageEntrance extends StatelessWidget {
  const _ChatMessageEntrance({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final duration = OxMotionScope.of(context)
        .scale(const Duration(milliseconds: 200));
    if (duration == Duration.zero) {
      return child;
    }
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (context, v, body) {
        if (v >= 0.999) return body!;
        return Opacity(
          opacity: v,
          child: Transform.translate(
            offset: Offset(0, 8.0 * (1.0 - v)),
            child: body,
          ),
        );
      },
      child: child,
    );
  }
}

/// 从终端返回对话原工具卡时播放双次柔光脉冲高亮（对应 v4 cardPulse）。
class _OriginPulseWrapper extends StatefulWidget {
  const _OriginPulseWrapper({
    required this.highlighted,
    required this.accent,
    required this.child,
  });

  final bool highlighted;
  final Color accent;
  final Widget child;

  @override
  State<_OriginPulseWrapper> createState() => _OriginPulseWrapperState();
}

class _OriginPulseWrapperState extends State<_OriginPulseWrapper>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
    if (widget.highlighted) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _trigger());
    }
  }

  @override
  void didUpdateWidget(_OriginPulseWrapper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.highlighted && !oldWidget.highlighted) {
      _trigger();
    }
  }

  void _trigger() {
    if (!mounted) return;
    final motion = OxMotionScope.of(context);
    if (!motion.enabled || motion.reduceMotion) return;
    _ctrl.duration = motion.scale(const Duration(milliseconds: 1100));
    _ctrl.forward(from: 0.0);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, childWidget) {
        final v = _ctrl.value;
        final wave = _ctrl.isAnimating ? math.sin(v * math.pi * 2).abs() : 0.0;
        final halo = widget.highlighted ? math.max(wave, 0.28) : 0.0;
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            boxShadow: halo <= 0.01
                ? null
                : [
                    BoxShadow(
                      color: widget.accent.withValues(alpha: 0.24 * halo),
                      blurRadius: 0,
                      spreadRadius: 2.2 * halo,
                    ),
                    BoxShadow(
                      color: widget.accent.withValues(alpha: 0.16 * halo),
                      blurRadius: 14 * halo,
                      spreadRadius: 1.0 * halo,
                    ),
                  ],
          ),
          child: childWidget,
        );
      },
      child: widget.child,
    );
  }
}
