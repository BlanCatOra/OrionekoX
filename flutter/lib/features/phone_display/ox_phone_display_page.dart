import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable, listEquals;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/phone_display/ox_phone_display_service.dart';
import 'package:orionekox/core/services/tools/ox_phone_display_tools.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_page_scaffold.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';
import 'package:orionekox/features/chat/chat_runtime_state.dart';
import 'package:ox_glass/ox_glass.dart';

part 'ox_phone_display_app_picker.dart';
part 'ox_phone_display_preview.dart';
part 'ox_phone_display_text_input.dart';

typedef _PhoneDisplayGestureTrace = ({
  OxPhoneDisplayAgentGesture event,
  List<Offset> primary,
  List<Offset> secondary,
});

class OxPhoneDisplayPage extends StatefulWidget {
  const OxPhoneDisplayPage({
    super.key,
    required this.providers,
    this.chat,
    this.onOpenConversation,
  });

  final OxAppProviders providers;
  final OxChatRuntimeController? chat;
  final ValueChanged<OxPhoneDisplayConversation>? onOpenConversation;

  static String? handoffRestriction(
    OxAppProviders providers,
    OxChatSessionMeta? conversation,
  ) {
    if (conversation == null) return '请先打开要授权的对话。';
    final agent = providers.activeAgentById(conversation.agentId);
    if (agent == null) return '请选择一个可用的 Agent。';
    if (conversation.usesDesktopSettings ||
        conversation.desktopProjectRoute != null ||
        providers.agentUsesHarness(agent)) {
      return '请选择使用本机工具的对话。';
    }
    if (!agent.allowsAppToolCalls ||
        !providers.builtinToolsEnabled ||
        !providers
            .toolsForAgent(agent, sessionId: conversation.id)
            .any(
              (tool) =>
                  tool.name == OxPhoneDisplayTools.spec.name &&
                  tool.source == OxPhoneDisplayTools.spec.source,
            )) {
      return '当前 Agent 的手机副屏工具不可用。';
    }
    return null;
  }

  @override
  State<OxPhoneDisplayPage> createState() => _OxPhoneDisplayPageState();
}

enum _DisplayAction {
  connect,
  start,
  handoff,
  takeover,
  rotate,
  switchApp,
  monitor,
  stop,
}

class _OxPhoneDisplayPageState extends State<OxPhoneDisplayPage>
    with WidgetsBindingObserver {
  static const _service = OxPhoneDisplayService();
  static const _frameInterval = Duration(milliseconds: 400);
  static const _statusInterval = Duration(milliseconds: 1500);
  static const _maxFrameBytes = 2 * 1024 * 1024;
  static const _maxFrameEdge = 1280;

  final _frame = ValueNotifier<ui.Image?>(null);
  final _agentGesture = ValueNotifier<_PhoneDisplayGestureTrace?>(null);
  late final StreamSubscription<OxPhoneDisplayAgentGesture> _agentGestures;
  final _clock = Stopwatch()..start();
  Uint8List? _lastFrameBytes;
  OxPhoneDisplayStatus? _status;
  String? _statusProblem;
  String? _actionProblem;
  String? _previewProblem;
  _DisplayAction? _action;
  bool _openingPicker = false;
  bool _openingTextInput = false;
  bool _confirmingHandoff = false;
  bool _sendingInput = false;
  bool _expandedPreview = false;
  int _latestGestureOperation = 0;
  OxPopGuardController? _previewPopGuard;
  String _textDraft = '';

  bool _routeVisible = false;
  late bool _resumed;
  bool _reading = false;
  bool _statusRequested = true;
  int _pollGeneration = 0;
  Duration _lastStatusCheck = Duration.zero;
  Timer? _pollTimer;

  bool get _visible => _routeVisible && _resumed;

  @override
  void initState() {
    super.initState();
    _agentGestures = _service.agentGestures.listen(_showAgentGesture);
    final binding = WidgetsBinding.instance;
    _resumed =
        (binding.lifecycleState ?? AppLifecycleState.resumed) ==
        AppLifecycleState.resumed;
    binding.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isCurrent = ModalRoute.isCurrentOf(context) ?? true;
    final isTicking = TickerMode.valuesOf(context).enabled;
    final guard = OxPopGuardScope.maybeOf(context);
    if (guard != _previewPopGuard) {
      _previewPopGuard?.unregister(_handlePreviewBack);
      _previewPopGuard = guard;
      if (_expandedPreview) guard?.register(_handlePreviewBack);
    }
    final visible = isCurrent && isTicking;
    if (_routeVisible == visible) return;
    _routeVisible = visible;
    _updatePolling();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (resumed == _resumed) return;
    _resumed = resumed;
    _updatePolling();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _previewPopGuard?.unregister(_handlePreviewBack);
    _pollTimer?.cancel();
    unawaited(_agentGestures.cancel());
    _agentGesture.dispose();
    _frame.value?.dispose();
    _frame.dispose();
    super.dispose();
  }

  void _setExpandedPreview(bool expanded) {
    if (_expandedPreview == expanded) return;
    _agentGesture.value = null;
    setState(() => _expandedPreview = expanded);
    if (expanded) {
      _previewPopGuard?.register(_handlePreviewBack);
    } else {
      _previewPopGuard?.unregister(_handlePreviewBack);
    }
  }

  Future<bool> _handlePreviewBack() async {
    if (!_expandedPreview || !_visible) return true;
    _setExpandedPreview(false);
    return false;
  }

  void _updatePolling() {
    _pollGeneration++;
    _cancelPollTimer();
    if (_visible) {
      _requestStatus();
    } else {
      _replaceFrame(null);
    }
  }

  void _cancelPollTimer() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  void _requestStatus([Duration delay = Duration.zero]) {
    _statusRequested = true;
    _cancelPollTimer();
    _schedulePoll(delay);
  }

  void _schedulePoll(Duration delay) {
    if (!mounted ||
        !_visible ||
        _action != null ||
        _reading ||
        _pollTimer != null) {
      return;
    }
    _pollTimer = Timer(delay, () {
      _pollTimer = null;
      unawaited(_poll());
    });
  }

  bool _acceptPoll(int generation) =>
      mounted && _visible && generation == _pollGeneration;

  Future<void> _poll() async {
    final generation = _pollGeneration;
    _reading = true;
    var nextDelay = _statusInterval;
    try {
      if (_statusRequested ||
          _clock.elapsed - _lastStatusCheck >= _statusInterval) {
        _statusRequested = false;
        _lastStatusCheck = _clock.elapsed;
        try {
          final status = await _service.status();
          if (!_acceptPoll(generation)) return;
          _applyStatus(status);
        } catch (error) {
          if (_acceptPoll(generation)) {
            _replaceFrame(null);
            setState(() => _statusProblem = _displayError(error, '无法读取副屏状态。'));
          }
          return;
        }
      }
      final session = _status?.session;
      if (session == null ||
          session.changing ||
          !session.hasForegroundApp ||
          _status?.connection != OxPhoneDisplayConnection.ready) {
        return;
      }
      if (await _refreshFrame(session, generation)) nextDelay = _frameInterval;
    } finally {
      _reading = false;
      if (_statusRequested) {
        _schedulePoll(Duration.zero);
      } else if (_status?.session != null ||
          _status?.connection == OxPhoneDisplayConnection.connecting) {
        _schedulePoll(nextDelay);
      }
    }
  }

  void _applyStatus(OxPhoneDisplayStatus status) {
    final previous = _status?.session;
    final next = status.session;
    final controlChanged =
        previous?.id != next?.id ||
        previous?.controlEpoch != next?.controlEpoch;
    if (controlChanged) _latestGestureOperation = 0;
    final geometryChanged =
        previous?.width != next?.width || previous?.height != next?.height;
    final rotated =
        geometryChanged &&
        previous != null &&
        next != null &&
        next.id == previous.id &&
        next.owner == OxPhoneDisplayOwner.user &&
        previous.owner == OxPhoneDisplayOwner.user &&
        next.controlEpoch == previous.controlEpoch + 1;
    final resetFrame =
        status.connection != OxPhoneDisplayConnection.ready ||
        next?.changing == true ||
        previous?.component != next?.component ||
        previous?.foregroundEpoch != next?.foregroundEpoch ||
        controlChanged ||
        geometryChanged;
    if (resetFrame) _replaceFrame(null);
    if (_expandedPreview &&
        (previous?.id != next?.id ||
            (next?.hasForegroundApp != true && next?.changing != true) ||
            status.connection != OxPhoneDisplayConnection.ready)) {
      _setExpandedPreview(false);
    }
    setState(() {
      _status = status;
      _statusProblem = null;
      if (controlChanged && !rotated) _textDraft = '';
      if (resetFrame) _previewProblem = null;
    });
  }

  Future<bool> _refreshFrame(
    OxPhoneDisplaySession session,
    int generation,
  ) async {
    try {
      final bytes = await _service.capture(
        session.id,
        foregroundEpoch: session.foregroundEpoch,
      );
      if (!_acceptPoll(generation)) return false;
      if (bytes == null || bytes.isEmpty) {
        _replaceFrame(null);
        return false;
      }
      if (bytes.length > _maxFrameBytes) {
        throw const FormatException('副屏画面超出预览大小上限。');
      }
      if (listEquals(_lastFrameBytes, bytes)) return true;
      final landscape = session.landscape;
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: landscape ? _maxFrameEdge : null,
        targetHeight: landscape ? null : _maxFrameEdge,
        allowUpscaling: false,
      );
      try {
        if (!_acceptPoll(generation)) return false;
        final frame = (await codec.getNextFrame()).image;
        if (!_acceptPoll(generation)) {
          frame.dispose();
          return false;
        }
        _lastFrameBytes = bytes;
        _replaceFrame(frame);
        if (_previewProblem != null) setState(() => _previewProblem = null);
        return true;
      } finally {
        codec.dispose();
      }
    } catch (error) {
      if (_acceptPoll(generation)) {
        _replaceFrame(null);
        if (error is PlatformException && error.code == 'foreground_changed') {
          _requestStatus();
          return false;
        }
        final problem = _displayError(error, '暂时无法读取副屏画面。');
        if (problem != _previewProblem) {
          setState(() => _previewProblem = problem);
        }
      }
      return false;
    }
  }

  void _replaceFrame(ui.Image? frame) {
    final previous = _frame.value;
    if (frame == null) {
      _lastFrameBytes = null;
      _agentGesture.value = null;
    }
    _frame.value = frame;
    previous?.dispose();
  }

  void _showAgentGesture(OxPhoneDisplayAgentGesture gesture) {
    final session = _status?.session;
    if (!_visible ||
        _frame.value == null ||
        session == null ||
        session.owner != OxPhoneDisplayOwner.agent ||
        session.changing ||
        session.id != gesture.sessionId ||
        session.controlEpoch != gesture.controlEpoch ||
        session.foregroundEpoch != gesture.foregroundEpoch ||
        gesture.operationId < _latestGestureOperation) {
      return;
    }
    _latestGestureOperation = gesture.operationId;
    final trace = _agentGesture.value;
    final previous = trace?.event.operationId == gesture.operationId
        ? trace
        : null;
    if (gesture.phase == 'cancelled') {
      if (previous != null) _agentGesture.value = null;
      return;
    }
    if (previous?.event.phase == 'completed') return;
    final completedSwipe =
        gesture.phase == 'completed' && gesture.kind == 'swipe';
    List<Offset> addPoint(List<Offset> path, Offset point) =>
        path.lastOrNull == point ? path : [...path, point];
    final primary =
        previous?.primary ??
        (completedSwipe ? [gesture.points.first] : const <Offset>[]);
    final secondary = previous?.secondary ?? const <Offset>[];
    _agentGesture.value = (
      event: gesture,
      primary: addPoint(
        primary,
        completedSwipe ? gesture.points.last : gesture.points.first,
      ),
      secondary: gesture.kind == 'pinch' && gesture.points.length == 2
          ? addPoint(secondary, gesture.points.last)
          : secondary,
    );
  }

  Future<void> _runAction(
    _DisplayAction action,
    Future<OxPhoneDisplayStatus> Function() perform,
  ) async {
    if (_action != null) return;
    _agentGesture.value = null;
    _pollGeneration++;
    _cancelPollTimer();
    if (action == _DisplayAction.switchApp) _replaceFrame(null);
    setState(() {
      _action = action;
      _actionProblem = null;
    });
    try {
      final status = await perform();
      if (mounted) _applyStatus(status);
    } catch (error) {
      if (mounted) {
        setState(() => _actionProblem = _displayError(error, '请检查连接后重试。'));
      }
    } finally {
      if (mounted) {
        setState(() => _action = null);
        _requestStatus();
      }
    }
  }

  Future<void> _connect() => _runAction(_DisplayAction.connect, () async {
    await _service.requestPermission();
    return _service.status();
  });

  Future<void> _pickApp([OxPhoneDisplaySession? source]) async {
    if (_openingPicker || _action != null || _sendingInput) return;
    if (source != null && !_canTouch(source)) return;
    _openingPicker = true;
    try {
      final app = await OxSheet.show<OxPhoneDisplayApp>(
        context,
        title: source == null ? '选择应用' : '切换副屏应用',
        bodyHandlesScroll: true,
        child: _PhoneDisplayAppPicker(
          loadApps: _service.listApps,
          loadIcon: _service.appIcon,
          selectedComponent: source?.component,
          openedComponents:
              source?.openedApps.map((app) => app.component).toSet() ??
              const {},
        ),
      );
      if (!mounted || app == null || _sendingInput) return;
      final current = _status?.session;
      if (source == null) {
        if (current != null) return;
        await _runAction(
          _DisplayAction.start,
          () => _service.start(app.component),
        );
      } else if (current != null &&
          current.id == source.id &&
          current.controlEpoch == source.controlEpoch &&
          _canTouch(current)) {
        await _runAction(
          _DisplayAction.switchApp,
          () => _service.switchApp(
            current.id,
            controlEpoch: current.controlEpoch,
            component: app.component,
          ),
        );
      }
    } finally {
      _openingPicker = false;
    }
  }

  OxChatSessionMeta? get _currentConversation {
    final chat = widget.chat;
    final current = chat?.activeSession;
    return current?.id == chat?.activeSessionId ? current : null;
  }

  Future<void> _handoff(OxPhoneDisplaySession session) async {
    final current = _currentConversation;
    if (current == null ||
        OxPhoneDisplayPage.handoffRestriction(widget.providers, current) !=
            null ||
        _confirmingHandoff ||
        _action != null) {
      return;
    }
    final conversation = (agentId: current.agentId, sessionId: current.id);
    final agent = widget.providers.activeAgentById(conversation.agentId)!;
    _confirmingHandoff = true;
    try {
      final allowSwitch = await _confirmHandoff(
        current.title,
        agent.name,
        session,
      );
      if (!mounted || allowSwitch == null) return;
      final selected = _currentConversation;
      if (selected?.id != conversation.sessionId ||
          selected?.agentId != conversation.agentId ||
          OxPhoneDisplayPage.handoffRestriction(widget.providers, selected) !=
              null ||
          _status?.session?.id != session.id ||
          _status?.session?.controlEpoch != session.controlEpoch) {
        OxToast.show(context, '对话或副屏已变化。请重新授权。');
        return;
      }
      await _runAction(
        _DisplayAction.handoff,
        () => _service.setOwner(
          session.id,
          OxPhoneDisplayOwner.agent,
          controlEpoch: session.controlEpoch,
          conversation: conversation,
          allowAppSwitch: allowSwitch,
        ),
      );
    } finally {
      _confirmingHandoff = false;
    }
  }

  Future<bool?> _confirmHandoff(
    String conversationTitle,
    String agentName,
    OxPhoneDisplaySession session,
  ) async {
    const title = '授权副屏操作';
    final message =
        '允许「$conversationTitle」中的 $agentName 查看和操作手机副屏。查看时，画面会发送给该对话使用的模型。';
    if (_status?.switchAppAvailable != true || session.openedApps.length < 2) {
      final confirmed = await OxDialog.confirm(
        context,
        title: title,
        message: message,
        confirmLabel: '授权',
      );
      return confirmed ? false : null;
    }

    var allowSwitch = false;
    return OxSheet.show<bool>(
      context,
      title: title,
      child: StatefulBuilder(
        builder: (sheet, update) {
          final tokens = OxThemeScope.of(sheet);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(message, style: tokens.typography.bodyMuted),
              SizedBox(height: tokens.spacing.md),
              OxListTile(
                title: '允许切换已打开的应用',
                subtitle: session.openedApps.map((app) => app.label).join('、'),
                trailing: OxSwitch(
                  value: allowSwitch,
                  semanticLabel: '允许切换已打开的应用',
                  onChanged: (value) => update(() => allowSwitch = value),
                ),
              ),
              SizedBox(height: tokens.spacing.md),
              OxButton(
                label: '授权',
                onPressed: () => Navigator.of(sheet).pop(allowSwitch),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _takeover(OxPhoneDisplaySession session) => _runAction(
    _DisplayAction.takeover,
    () => _service.setOwner(
      session.id,
      OxPhoneDisplayOwner.user,
      controlEpoch: session.ownerEpoch ?? session.controlEpoch,
    ),
  );

  Future<void> _rotate(OxPhoneDisplaySession session) async {
    if (!_canTouch(session) || _sendingInput) return;
    await _runAction(
      _DisplayAction.rotate,
      () => _service.rotate(session.id, controlEpoch: session.controlEpoch),
    );
  }

  Future<void> _openMonitor(OxPhoneDisplaySession session) =>
      _runAction(_DisplayAction.monitor, () async {
        await _service.openMonitor(session.id);
        return _service.status();
      });

  Future<void> _stop(OxPhoneDisplaySession session) =>
      _runAction(_DisplayAction.stop, () async {
        await _service.stop(session.id);
        return _service.status();
      });

  Future<void> _openTextInput(
    BuildContext trigger,
    OxPhoneDisplaySession session,
  ) async {
    if (_openingTextInput ||
        !_canTouch(session) ||
        _sendingInput ||
        _status?.textInputAvailable != true) {
      return;
    }
    _openingTextInput = true;
    try {
      final dispatched = await OxSheet.show<int>(
        context,
        title: '输入到副屏',
        trigger: trigger,
        child: _PhoneDisplayTextInput(
          draft: _textDraft,
          onChanged: (text) => _textDraft = text,
          send: (text) async {
            final current = _status?.session;
            if (!mounted ||
                !_resumed ||
                _sendingInput ||
                current == null ||
                current.id != session.id ||
                current.controlEpoch != session.controlEpoch ||
                current.foregroundEpoch != session.foregroundEpoch ||
                !_canTouch(current)) {
              throw PlatformException(
                code: 'owner_changed',
                message: '副屏会话已变更。请回到预览重新操作。',
              );
            }
            _sendingInput = true;
            try {
              await _service.typeText(
                session.id,
                text: text,
                controlEpoch: session.controlEpoch,
                foregroundEpoch: session.foregroundEpoch,
              );
              _textDraft = '';
            } finally {
              _sendingInput = false;
            }
          },
        ),
      );
      if (dispatched != null && mounted && _resumed) {
        OxToast.show(context, '已派发 $dispatched 个字符的按键。请核对副屏输入框。');
      }
    } finally {
      _openingTextInput = false;
      if (mounted) _requestStatus();
    }
  }

  Future<void> _input(
    OxPhoneDisplaySession session,
    Future<void> Function() send,
  ) async {
    final current = _status?.session;
    if (!_visible ||
        _sendingInput ||
        current == null ||
        !current.hasForegroundApp ||
        !_canTouch(current) ||
        current.id != session.id ||
        current.controlEpoch != session.controlEpoch ||
        current.foregroundEpoch != session.foregroundEpoch) {
      return;
    }
    _sendingInput = true;
    try {
      await send();
    } catch (error) {
      if (mounted && _visible) {
        if (error is PlatformException && error.code == 'foreground_changed') {
          _replaceFrame(null);
        } else {
          OxToast.show(
            context,
            _displayError(error, '副屏未收到此次操作。'),
            tone: OxToastTone.error,
          );
        }
      }
    } finally {
      _sendingInput = false;
      if (mounted && _visible) {
        _requestStatus(const Duration(milliseconds: 48));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final spacing = OxThemeScope.of(context).spacing;
    final session = _status?.session;
    final canTouchPreview =
        session != null && session.hasForegroundApp && _canTouch(session);
    final showPreview =
        session?.hasForegroundApp == true ||
        session?.changing == true ||
        _action == _DisplayAction.switchApp;
    final rotationLabel = session?.landscape == true ? '切换为竖屏' : '切换为横屏';
    if (_expandedPreview && session != null && showPreview) {
      return _buildExpandedPreview(session, canTouchPreview);
    }
    final actions = [
      if (session != null && session.hasForegroundApp)
        OxIconButton(
          icon: Icons.fullscreen_rounded,
          semanticLabel: '全屏预览副屏',
          tooltip: '全屏预览副屏',
          onPressed: !session.changing && _statusProblem == null
              ? () => _setExpandedPreview(true)
              : null,
        ),
      if (session != null &&
          session.hasForegroundApp &&
          _status?.monitorAvailable == true)
        OxIconButton(
          icon: Icons.picture_in_picture_alt_outlined,
          semanticLabel: '在小窗查看副屏',
          tooltip: '在小窗查看副屏',
          onPressed: _action == null && _statusProblem == null
              ? () => unawaited(_openMonitor(session))
              : null,
        ),
      if (session != null &&
          session.hasForegroundApp &&
          session.owner == OxPhoneDisplayOwner.user)
        OxIconButton(
          icon: Icons.screen_rotation_outlined,
          semanticLabel: rotationLabel,
          tooltip: rotationLabel,
          onPressed: canTouchPreview ? () => unawaited(_rotate(session)) : null,
        ),
    ];
    return OxPageScaffold(
      title: '手机副屏',
      trailing: actions.isEmpty
          ? null
          : Row(mainAxisSize: MainAxisSize.min, children: actions),
      children: [
        if (_actionProblem case final problem?) ...[
          OxStatusBanner(
            title: '副屏操作失败',
            message: problem,
            tone: OxStatusTone.error,
          ),
          SizedBox(height: spacing.md),
        ],
        if (_statusProblem case final problem?) ...[
          OxStatusBanner(
            title: '副屏状态不可用',
            message: problem,
            tone: OxStatusTone.warning,
            actionLabel: '刷新状态',
            onAction: _requestStatus,
          ),
          SizedBox(height: spacing.md),
        ],
        if (session != null) ...[
          ListenableBuilder(
            listenable: widget.providers,
            builder: (context, _) => _sessionControls(context, session),
          ),
          OxAnimatedSize(
            duration: OxMotionSpec.expandCollapseDuration,
            curve: OxMotionSpec.expandCollapseCurve,
            child: showPreview
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(height: spacing.lg),
                      _buildPreview(session, canTouch: canTouchPreview),
                      OxCollapsible(
                        expanded:
                            (canTouchPreview ||
                                _action == _DisplayAction.rotate ||
                                _action == _DisplayAction.switchApp ||
                                (_action == _DisplayAction.monitor &&
                                    session.owner ==
                                        OxPhoneDisplayOwner.user)) &&
                            _status?.textInputAvailable == true,
                        child: Padding(
                          padding: EdgeInsets.only(top: spacing.md),
                          child: _buildShortcuts(
                            session,
                            available: canTouchPreview,
                          ),
                        ),
                      ),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        ] else if (_statusProblem == null)
          _setupContent(),
      ],
    );
  }

  Widget _buildPreview(
    OxPhoneDisplaySession session, {
    required bool canTouch,
    bool fillAvailable = false,
  }) => _PhoneDisplayPreview(
    key: ValueKey((session.id, session.foregroundEpoch)),
    session: session,
    frame: _frame,
    agentGesture: _agentGesture,
    agentName:
        widget.providers.activeAgentById(session.agentId ?? '')?.name ??
        'Agent',
    problem: _action == _DisplayAction.switchApp || session.changing
        ? '正在切换副屏应用'
        : _statusProblem == null
        ? _previewProblem
        : '副屏预览已暂停',
    reserveShortcuts: _status?.textInputAvailable == true,
    fillAvailable: fillAvailable,
    onTap: !canTouch
        ? null
        : (point) => unawaited(
            _input(
              session,
              () => _service.tap(
                session.id,
                x: point.dx,
                y: point.dy,
                controlEpoch: session.controlEpoch,
                foregroundEpoch: session.foregroundEpoch,
              ),
            ),
          ),
    onLongPress: !canTouch
        ? null
        : (point) => unawaited(
            _input(
              session,
              () => _service.longPress(
                session.id,
                x: point.dx,
                y: point.dy,
                controlEpoch: session.controlEpoch,
                foregroundEpoch: session.foregroundEpoch,
              ),
            ),
          ),
    onSwipe: !canTouch
        ? null
        : (from, to) => unawaited(
            _input(
              session,
              () => _service.swipe(
                session.id,
                x: from.dx,
                y: from.dy,
                toX: to.dx,
                toY: to.dy,
                controlEpoch: session.controlEpoch,
                foregroundEpoch: session.foregroundEpoch,
              ),
            ),
          ),
    onPinch: !canTouch
        ? null
        : (from, to) => unawaited(
            _input(
              session,
              () => _service.pinch(
                session.id,
                from: from,
                to: to,
                controlEpoch: session.controlEpoch,
                foregroundEpoch: session.foregroundEpoch,
              ),
            ),
          ),
  );

  Widget _buildShortcuts(
    OxPhoneDisplaySession session, {
    required bool available,
  }) => _PhoneDisplayKeys(
    onPress: available && _status?.textInputAvailable == true
        ? (key) => unawaited(
            _input(
              session,
              () => _service.pressKey(
                session.id,
                key: key,
                controlEpoch: session.controlEpoch,
                foregroundEpoch: session.foregroundEpoch,
              ),
            ),
          )
        : null,
  );

  Widget _textInputButton(
    OxPhoneDisplaySession session, {
    required bool available,
  }) => Builder(
    builder: (trigger) => OxIconButton(
      icon: Icons.keyboard_alt_outlined,
      semanticLabel: '输入文字',
      tooltip: '输入文字',
      tone: OxIconButtonTone.bordered,
      onPressed: available
          ? () => unawaited(_openTextInput(trigger, session))
          : null,
    ),
  );

  Widget _displayBackButton(
    OxPhoneDisplaySession session, {
    required bool available,
  }) => OxIconButton(
    icon: Icons.arrow_back_rounded,
    semanticLabel: '副屏返回',
    tooltip: '副屏返回',
    tone: OxIconButtonTone.bordered,
    onPressed: !available
        ? null
        : () => unawaited(
            _input(
              session,
              () => _service.pressBack(
                session.id,
                controlEpoch: session.controlEpoch,
                foregroundEpoch: session.foregroundEpoch,
              ),
            ),
          ),
  );

  Widget _buildExpandedPreview(OxPhoneDisplaySession session, bool canTouch) {
    final t = OxThemeScope.of(context);
    final spacing = t.spacing;
    final canType = _status?.textInputAvailable == true;
    final body = Scaffold(
      backgroundColor: t.colors.canvas,
      resizeToAvoidBottomInset: false,
      body: SafeArea(
        minimum: EdgeInsets.fromLTRB(
          spacing.sm,
          spacing.xs,
          spacing.sm,
          spacing.sm,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                OxIconButton(
                  icon: Icons.fullscreen_exit_rounded,
                  semanticLabel: '退出全屏预览',
                  tooltip: '退出全屏预览',
                  onPressed: () => _setExpandedPreview(false),
                ),
                SizedBox(width: spacing.xs),
                Expanded(
                  child: OxInlineTextMorph(
                    text: session.label,
                    style: t.typography.sectionTitle,
                    maxLines: 1,
                  ),
                ),
                if (session.owner == OxPhoneDisplayOwner.agent)
                  OxButton(
                    label: '我来接管',
                    size: OxButtonSize.compact,
                    busy: _action == _DisplayAction.takeover,
                    onPressed: _action == null && _statusProblem == null
                        ? () => unawaited(_takeover(session))
                        : null,
                  )
                else ...[
                  if (canType) _textInputButton(session, available: canTouch),
                  _displayBackButton(session, available: canTouch),
                ],
              ],
            ),
            if (_actionProblem case final problem?)
              OxStatusBanner(
                title: '副屏操作失败',
                message: problem,
                tone: OxStatusTone.error,
              ),
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: spacing.xs),
                child: OxSpringReveal(
                  offsetY: 4,
                  initialScale: 0.995,
                  child: _buildPreview(
                    session,
                    canTouch: canTouch,
                    fillAvailable: true,
                  ),
                ),
              ),
            ),
            if (canType && session.owner == OxPhoneDisplayOwner.user)
              _buildShortcuts(session, available: canTouch),
          ],
        ),
      ),
    );
    if (_previewPopGuard != null) return body;
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_handlePreviewBack());
      },
      child: body,
    );
  }

  bool _canTouch(OxPhoneDisplaySession session) =>
      session.owner == OxPhoneDisplayOwner.user &&
      !session.changing &&
      _action == null &&
      _status?.connection == OxPhoneDisplayConnection.ready &&
      _statusProblem == null;

  Widget _sessionControls(BuildContext context, OxPhoneDisplaySession session) {
    final tokens = OxThemeScope.of(context);
    final agentOwns = session.owner == OxPhoneDisplayOwner.agent;
    final authorized = !agentOwns || session.chatSessionId == null
        ? null
        : widget.chat?.sessions
              .where(
                (chat) =>
                    chat.id == session.chatSessionId &&
                    chat.agentId == session.agentId,
              )
              .firstOrNull;
    final returnTarget = authorized == null
        ? null
        : (agentId: authorized.agentId, sessionId: authorized.id);
    final restriction = agentOwns
        ? switch ((session.chatSessionId, authorized)) {
            (null, _) => '请接管后回到目标对话，重新授权手机副屏。',
            (_, null) when widget.chat != null => '授权对话已不可用。请接管后重新授权。',
            _ => null,
          }
        : OxPhoneDisplayPage.handoffRestriction(
            widget.providers,
            _currentConversation,
          );
    final activeAction = _action;
    final ownership = switch ((agentOwns, session.chatSessionId, authorized)) {
      (false, _, _) => '由你控制',
      (true, null, _) => '待重新授权',
      (true, _, final chat?) => '已授权「${chat.title}」',
      _ => '由 Agent 控制',
    };

    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: OxInlineTextMorph(
                  text: session.label,
                  style: tokens.typography.sectionTitle,
                  maxLines: 2,
                ),
              ),
              if (!agentOwns &&
                  session.hasForegroundApp &&
                  _status?.switchAppAvailable == true)
                OxIconButton(
                  icon: Icons.apps_rounded,
                  semanticLabel: '切换副屏应用',
                  tooltip: '切换副屏应用',
                  onPressed: _canTouch(session)
                      ? () => unawaited(_pickApp(session))
                      : null,
                ),
            ],
          ),
          SizedBox(height: tokens.spacing.xs),
          Semantics(
            liveRegion: true,
            child: Text(ownership, style: tokens.typography.bodyMuted),
          ),
          SizedBox(height: tokens.spacing.sm),
          Wrap(
            spacing: tokens.spacing.sm,
            runSpacing: tokens.spacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (agentOwns)
                OxButton(
                  label: '我来接管',
                  size: OxButtonSize.compact,
                  busy: activeAction == _DisplayAction.takeover,
                  onPressed: activeAction == null
                      ? () => unawaited(_takeover(session))
                      : null,
                )
              else if (session.hasForegroundApp)
                OxButton(
                  label: '授权当前对话',
                  size: OxButtonSize.compact,
                  busy: activeAction == _DisplayAction.handoff,
                  onPressed: _canTouch(session) && restriction == null
                      ? () => unawaited(_handoff(session))
                      : null,
                )
              else if (_status?.switchAppAvailable == true)
                OxButton(
                  label: '选择应用',
                  size: OxButtonSize.compact,
                  onPressed: _canTouch(session)
                      ? () => unawaited(_pickApp(session))
                      : null,
                ),
              if (returnTarget != null && widget.onOpenConversation != null)
                OxButton(
                  label: '回到授权对话',
                  size: OxButtonSize.compact,
                  tone: OxButtonTone.secondary,
                  onPressed: activeAction == null
                      ? () => widget.onOpenConversation?.call(returnTarget)
                      : null,
                ),
              if (!agentOwns && session.hasForegroundApp) ...[
                if (_status?.textInputAvailable == true)
                  _textInputButton(session, available: _canTouch(session)),
                _displayBackButton(session, available: _canTouch(session)),
              ],
              OxButton(
                label: '结束副屏',
                size: OxButtonSize.compact,
                tone: OxButtonTone.danger,
                busy: activeAction == _DisplayAction.stop,
                onPressed: activeAction == null
                    ? () => unawaited(_stop(session))
                    : null,
              ),
            ],
          ),
          if (restriction case final note?) ...[
            SizedBox(height: tokens.spacing.xs),
            Text(note, style: tokens.typography.bodyMuted),
          ],
        ],
      ),
    );
  }

  Widget _setupContent() {
    final status = _status;
    if (_action == _DisplayAction.start) {
      return const OxLoadingState(title: '正在打开副屏');
    }
    if (_action == _DisplayAction.connect) {
      return const OxLoadingState(title: '正在连接副屏');
    }
    if (status == null) return const OxLoadingState(title: '正在检查副屏');
    if (!status.supported) {
      return OxStatusBanner(title: '设备暂不支持手机副屏', message: status.message);
    }
    return switch (status.connection) {
      OxPhoneDisplayConnection.unavailable => OxEmptyState(
        title: '副屏未连接',
        actionHint: status.message ?? '启动 Shizuku 后，检查连接。',
        actionLabel: '连接副屏',
        icon: Icons.link_off_rounded,
        onAction: () => unawaited(_connect()),
      ),
      OxPhoneDisplayConnection.permission => OxEmptyState(
        title: '授权 Shizuku',
        actionHint: status.message ?? '创建和操作副屏需要 Shizuku 授权。',
        actionLabel: '请求授权',
        icon: Icons.lock_outline_rounded,
        onAction: () => unawaited(_connect()),
      ),
      OxPhoneDisplayConnection.connecting => const OxLoadingState(
        title: '正在连接 Shizuku',
      ),
      OxPhoneDisplayConnection.ready when status.message != null =>
        OxStatusBanner(
          title: '副屏暂不可用',
          message: status.message,
          actionLabel: '刷新状态',
          onAction: _requestStatus,
        ),
      OxPhoneDisplayConnection.ready => OxCard(
        child: Builder(builder: (context) {
          final theme = OxThemeScope.of(context);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('启动副屏', style: theme.typography.cardTitle),
              SizedBox(height: theme.spacing.md),
              OxButton(
                label: '启动空白副屏',
                expanded: true,
                onPressed: () => _runAction(_DisplayAction.start, () => _service.start('')),
              ),
              SizedBox(height: theme.spacing.sm),
              OxButton(
                label: '选择应用',
                tone: OxButtonTone.secondary,
                expanded: true,
                onPressed: () => unawaited(_pickApp()),
              ),
            ],
          );
        }),
      ),
    };
  }
}

String _displayError(Object error, String fallback) {
  if (error is PlatformException && (error.message?.isNotEmpty ?? false)) {
    return error.message!;
  }
  return fallback;
}
