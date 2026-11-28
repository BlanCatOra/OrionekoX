import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/ox_providers.dart';
import '../../core/design_tokens/ox_theme_scope.dart';
import '../../core/services/ox_voice_chain_service.dart';
import '../../core/services/voice/ox_local_speech.dart';
import '../../core/services/voice/ox_voice_http.dart';
import '../../core/widgets/ox_page_scaffold.dart';
import '../../core/widgets/ox_motion.dart';
import '../../core/services/voice/ox_voice_pcm.dart';
import '../../core/widgets/ox_widgets.dart';
import 'chat_runtime_state.dart';
import 'ox_voice_conversation.dart';
import 'voice_profile_sheet.dart';

class VoiceCallPage extends StatefulWidget {
  const VoiceCallPage({
    super.key,
    required this.providers,
    required this.chat,
    this.conversation,
    this.startOnFocus = false,
    this.onReturnToCaller,
  });
  final OxAppProviders providers;
  final OxChatRuntimeController chat;
  final OxVoiceConversation? conversation;
  final bool startOnFocus;
  final Future<void> Function()? onReturnToCaller;
  @override
  State<VoiceCallPage> createState() => _VoiceCallPageState();
}

class _VoiceCallPageState extends State<VoiceCallPage>
    with WidgetsBindingObserver {
  late final OxVoiceConversation call;
  bool _startPending = false;
  bool _startScheduled = false;
  bool _leaving = false;
  bool _continuous = false;
  late bool _localTranscription;
  int? _pendingReplyRevision;
  Object? _manualRestart;
  OxVoiceTurnEnd? _lastTurnEnd;
  ModalRoute<dynamic>? _route;
  Animation<double>? _routeAnimation;
  ({String? unavailable, String? busy})? _chatStatus;
  @override
  void initState() {
    super.initState();
    call =
        widget.conversation ??
        OxVoiceConversation(widget.chat, widget.providers);
    _startPending = widget.startOnFocus;
    _localTranscription = call.localTranscription;
    _chatStatus = (unavailable: call.chatUnavailable, busy: call.chatBusy);
    _lastTurnEnd = call.lastTurnEnd;
    call.addListener(_onVoiceChanged);
    widget.chat.addListener(_refreshChatStatus);
    widget.providers.addListener(_onProvidersChanged);
    WidgetsBinding.instance.addObserver(this);
    OxLocalSpeech.modelChanges.addListener(_onLocalModelChanged);
    _reloadLocalSpeech();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  bool get _foreground =>
      mounted &&
      !_leaving &&
      _route?.isCurrent == true &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  void _clearAutoStart() {
    _continuous = false;
    _pendingReplyRevision = null;
    _startPending = false;
    _manualRestart = null;
  }

  void _setContinuous(bool enabled) {
    setState(() {
      _continuous = enabled;
      _pendingReplyRevision = null;
    });
  }

  void _onVoiceChanged() {
    final end = call.lastTurnEnd;
    if (end != _lastTurnEnd) {
      _lastTurnEnd = end;
      if (end?.replyRevision case final revision?) {
        if (_continuous) _continueAfterReply(revision);
      } else if (_manualRestart == null) {
        _clearAutoStart();
      }
    }
    _refresh();
  }

  void _continueAfterReply(int revision) {
    _pendingReplyRevision = revision;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      if (!mounted || _pendingReplyRevision != revision) return;
      _pendingReplyRevision = null;
      bool canRecord() =>
          _continuous &&
          _foreground &&
          call.ownsSession &&
          widget.chat.requestRevision == revision;
      if (!canRecord() || call.chatBusy != null) {
        _setContinuous(false);
        return;
      }
      unawaited(_start(canRecord: canRecord));
    });
    binding.ensureVisualUpdate();
  }

  void _onProvidersChanged() {
    if (!call.ownsSession) _clearAutoStart();
    if (_localTranscription != call.localTranscription) {
      _localTranscription = call.localTranscription;
      _reloadLocalSpeech();
    }
    _refresh();
  }

  void _reloadLocalSpeech() {
    if (_localTranscription) unawaited(call.refreshLocalSpeech());
  }

  void _onLocalModelChanged() {
    if (_localTranscription && call.active) {
      unawaited(call.cancel('本机转写模型已更改。'));
    }
    _reloadLocalSpeech();
  }

  void _refreshChatStatus() {
    final wasContinuous = _continuous;
    if (!call.ownsSession) _clearAutoStart();
    final status = (unavailable: call.chatUnavailable, busy: call.chatBusy);
    if (status == _chatStatus && wasContinuous == _continuous) return;
    _chatStatus = status;
    _refresh();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    if (_routeAnimation != _route?.animation) {
      _routeAnimation?.removeStatusListener(_onRouteAnimation);
      _routeAnimation = _route?.animation;
      _routeAnimation?.addStatusListener(_onRouteAnimation);
    }
    if (_route?.isCurrent == false) {
      _clearAutoStart();
      if (call.active) {
        scheduleMicrotask(() {
          if (mounted) unawaited(call.cancel('已离开语音页，语音已停止。'));
        });
      }
    }
    _scheduleStartOnFocus();
  }

  void _onRouteAnimation(AnimationStatus status) {
    if (status == AnimationStatus.completed) _scheduleStartOnFocus();
  }

  void _scheduleStartOnFocus() {
    if (!_startPending || _startScheduled) return;
    _startScheduled = true;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      _startScheduled = false;
      if (!_startPending ||
          !_foreground ||
          (_routeAnimation != null &&
              _routeAnimation!.status != AnimationStatus.completed)) {
        return;
      }
      _startPending = false;
      unawaited(_start());
    });
    binding.ensureVisualUpdate();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _reloadLocalSpeech();
      _scheduleStartOnFocus();
      return;
    }
    // Android 的麦克风授权对话框也会使窗口暂时失焦。保留已主动发起的单次授权。
    final waitingForPermission =
        state == AppLifecycleState.inactive && call.opening && !_continuous;
    _clearAutoStart();
    if (!waitingForPermission) unawaited(call.cancel('应用已失去焦点，语音已停止。'));
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    OxLocalSpeech.modelChanges.removeListener(_onLocalModelChanged);
    _routeAnimation?.removeStatusListener(_onRouteAnimation);
    widget.chat.removeListener(_refreshChatStatus);
    widget.providers.removeListener(_onProvidersChanged);
    call.removeListener(_onVoiceChanged);
    call.dispose();
    super.dispose();
  }

  String? _speechDestination(OxSpeechSettings? config) {
    try {
      return config?.destination;
    } on FormatException {
      return null;
    }
  }

  Future<void> _start({bool Function()? canRecord}) async {
    _pendingReplyRevision = null;
    final config = OxSpeechSettings.forAgent(widget.providers, call.agent);
    final destination = _speechDestination(config);
    final local = call.localTranscription;
    if (!mounted ||
        _leaving ||
        call.chatUnavailable != null ||
        call.chatBusy != null ||
        (!local && destination == null)) {
      if (mounted && canRecord != null) _setContinuous(false);
      return;
    }
    await call.start(
      destination == null ? null : config,
      canRecord: local
          ? () => _foreground && canRecord?.call() != false
          : canRecord,
    );
  }

  Future<void> _interruptAndStart() async {
    if (_manualRestart != null) return;
    final restart = _manualRestart = Object();
    await call.cancel();
    if (!identical(_manualRestart, restart)) return;
    _manualRestart = null;
    if (_foreground) await _start();
  }

  void _stop() {
    setState(_clearAutoStart);
    unawaited(call.cancel());
  }

  Future<void> _leaveAssistant({required bool returnToCaller}) async {
    if (_leaving) return;
    setState(() {
      _leaving = true;
      _clearAutoStart();
    });
    await call.cancel();
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    Navigator.of(context).pop();
    if (returnToCaller) await widget.onReturnToCaller?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = OxThemeScope.of(context);
    final config = OxSpeechSettings.forAgent(widget.providers, call.agent);
    final destination = _speechDestination(config);
    final local = _localTranscription;
    final localStatus = call.localSpeechStatus;
    final localIssue = !local
        ? null
        : localStatus == null
        ? '正在检查本机转写'
        : localStatus.issue;
    final unavailable = call.chatUnavailable;
    final busy = call.active ? null : call.chatBusy;
    final ready =
        !_leaving &&
        unavailable == null &&
        busy == null &&
        (local ? localIssue == null : destination != null);

    final recording = !call.opening && call.phase == OxVoicePhase.recording;
    final assistant = widget.chat.agentLabelOf(call.agent);
    final session = widget.chat.sessions
        .where((s) => s.id == call.session)
        .firstOrNull;
    final agent = widget.providers.activeAgentById(call.agent);
    final avatar = agent?.avatar ?? '';
    final color = theme.colors;
    final space = theme.spacing;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final height = MediaQuery.sizeOf(context).height;
    final compact = height < 560 || scale > 1.35;
    final motion = OxMotionScope.of(context);
    final reduced = motion.isReduced || MediaQuery.disableAnimationsOf(context);
    final approval = _leaving ? null : call.toolApproval;
    final setupDetail =
        unavailable ??
        busy ??
        switch ((local, config, destination)) {
          (false, null, _) => '请在「语音档案」中选择已配置的语音服务商。',
          (false, _, null) => '请检查语音服务商的接口地址。',
          _ => null,
        };
    final retry = call.audioInterrupted || call.phase == OxVoicePhase.failed;
    final status = switch (call.phase) {
      _ when call.opening => '正在打开麦克风',
      _ when !call.active && localIssue != null => localIssue,
      _ when call.notice.isNotEmpty => call.notice,
      OxVoicePhase.idle =>
        busy != null
            ? '会话忙碌'
            : ready
            ? '准备就绪'
            : '等待配置',
      _ => call.statusLabel,
    };
    final canReturnToCaller = widget.onReturnToCaller != null;
    final page = Scaffold(
      body: SafeArea(
        child: OxPageScaffold(
          title: '语音对话',
          onBack: canReturnToCaller
              ? () => unawaited(_leaveAssistant(returnToCaller: true))
              : () => Navigator.maybePop(context),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 540),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: compact
                          ? space.sm
                          : (height * .055).clamp(18.0, 52.0),
                    ),
                    Center(
                      child: SizedBox.square(
                        dimension: compact ? 76 : 96,
                        child: Center(
                          child: AnimatedContainer(
                            duration: reduced
                                ? Duration.zero
                                : motion.expandDuration,
                            padding: EdgeInsets.all(call.active ? 6 : 3),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: call.active
                                    ? color.accent
                                    : color.border,
                              ),
                              color: call.active
                                  ? color.accentSoft
                                  : Colors.transparent,
                            ),
                            child: OxAvatar(
                              name: assistant,
                              avatarSpec: avatar,
                              circular: true,
                              size: compact ? 62 : 82,
                              isAssistant: true,
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(height: space.md),
                    Text(
                      assistant,
                      textAlign: TextAlign.center,
                      style:
                          (theme.typography.pageTitle ??
                                  theme.typography.sectionTitle)
                              .copyWith(fontSize: compact ? 26 : 30),
                    ),
                    if (session != null &&
                        session.title.trim().isNotEmpty &&
                        session.title != assistant)
                      Text(
                        session.title,
                        textAlign: TextAlign.center,
                        style: theme.typography.bodyMuted,
                      ),
                    SizedBox(height: space.md),
                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 32),
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        runAlignment: WrapAlignment.center,
                        spacing: space.sm,
                        children: [
                          Semantics(
                            container: true,
                            excludeSemantics: true,
                            liveRegion: true,
                            label: status,
                            child: AnimatedSwitcher(
                              duration: reduced
                                  ? Duration.zero
                                  : motion.microDuration,
                              switchInCurve: OxMotionSpec.microCurve,
                              layoutBuilder: (current, _) =>
                                  current ?? const SizedBox.shrink(),
                              child: Text(
                                status,
                                key: ValueKey(status),
                                textAlign: TextAlign.center,
                                style: theme.typography.label.copyWith(
                                  color: retry
                                      ? color.danger
                                      : color.inkPrimary,
                                ),
                              ),
                            ),
                          ),
                          if (recording)
                            _VoiceMeter(call: call, reduced: reduced),
                        ],
                      ),
                    ),
                    SizedBox(height: space.md),
                    if (approval != null) ...[
                      _VoiceToolApprovalCard(
                        key: ValueKey(approval.id),
                        approval: approval,
                        onDecision: (decision) {
                          if (_foreground) approval.decide(decision);
                        },
                      ),
                      SizedBox(height: space.md),
                    ],
                    Center(
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: space.xs,
                        runSpacing: space.xs,
                        children: [
                          if (!call.active)
                            OxButton(
                              label: retry ? '重新说话' : '开始录音',
                              icon: Icons.mic_none_rounded,
                              onPressed: ready ? _start : null,
                            )
                          else ...[
                            if (recording)
                              OxButton(
                                label: '结束录音并发送',
                                icon: Icons.arrow_upward_rounded,
                                onPressed: call.finish,
                              )
                            else if (!call.opening)
                              OxButton(
                                label: '打断并说话',
                                icon: Icons.mic_none_rounded,
                                onPressed: ready ? _interruptAndStart : null,
                              ),
                            OxButton(
                              label: '停止语音',
                              tone: OxButtonTone.ghost,
                              onPressed: _stop,
                            ),
                          ],
                        ],
                      ),
                    ),
                    Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: space.sm,
                      children: [
                        ExcludeSemantics(
                          child: Text('连续对话', style: theme.typography.label),
                        ),
                        Semantics(
                          container: true,
                          child: OxSwitch(
                            value: _continuous,
                            semanticLabel: '连续对话',
                            onChanged: _leaving || !call.ownsSession
                                ? null
                                : _setContinuous,
                          ),
                        ),
                      ],
                    ),
                    if (!call.active &&
                        call.phase == OxVoicePhase.idle &&
                        call.notice.isEmpty &&
                        setupDetail != null)
                      Padding(
                        padding: EdgeInsets.only(top: space.sm),
                        child: Text(
                          setupDetail,
                          textAlign: TextAlign.center,
                          style: theme.typography.bodyMuted,
                        ),
                      ),
                    if (canReturnToCaller) ...[
                      SizedBox(height: space.md),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: space.sm,
                        runSpacing: space.sm,
                        children: [
                          OxButton(
                            label: '收起助手',
                            tone: OxButtonTone.secondary,
                            onPressed: _leaving
                                ? null
                                : () => _leaveAssistant(returnToCaller: true),
                          ),
                          OxButton(
                            label: '继续聊天',
                            tone: OxButtonTone.ghost,
                            onPressed: _leaving
                                ? null
                                : () => _leaveAssistant(returnToCaller: false),
                          ),
                        ],
                      ),
                    ],
                    SizedBox(height: compact ? space.lg : space.xl),
                    if (call.heard.isNotEmpty || call.replyText.isNotEmpty) ...[
                      if (call.heard.isNotEmpty)
                        _Transcript(speaker: '我', text: call.heard),
                      if (call.replyText.isNotEmpty)
                        _Transcript(speaker: assistant, text: call.replyText),
                      SizedBox(height: space.md),
                    ],
                    Divider(height: 1, color: color.border),
                    OxListTile(
                      title: '语音档案',
                      showDivider: false,
                      horizontalPadding: 0,
                      subtitle: local
                          ? '本机转写'
                          : destination == null
                          ? null
                          : '${config!.provider.name} · $destination',
                      trailing: Icon(
                        Icons.tune_rounded,
                        color: color.inkSecondary,
                      ),
                      onTap: call.active || _leaving || agent == null
                          ? null
                          : () => showOxVoiceProfile(
                              context,
                              widget.providers,
                              call.agent,
                            ),
                    ),
                    if (!call.active &&
                        !call.opening &&
                        (local ? localIssue == null : destination != null)) ...[
                      Text(
                        '录音停顿约一秒后，转写文字会发到此会话。',
                        style: theme.typography.bodyMuted,
                      ),
                      if (call.audio.inputDescription case final description?)
                        Text(description, style: theme.typography.bodyMuted),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return PopScope<void>(
      canPop: !canReturnToCaller,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && !_leaving) {
          _leaving = true;
          _clearAutoStart();
          unawaited(call.cancel());
        } else if (!didPop && canReturnToCaller) {
          unawaited(_leaveAssistant(returnToCaller: true));
        }
      },
      child: page,
    );
  }
}

class _VoiceToolApprovalCard extends StatelessWidget {
  const _VoiceToolApprovalCard({
    super.key,
    required this.approval,
    required this.onDecision,
  });

  final OxVoiceToolApproval approval;
  final ValueChanged<OxApprovalStatus> onDecision;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final space = t.spacing;
    final feedback = approval.error ?? (approval.submitting ? '正在提交…' : null);
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            approval.title,
            style: t.typography.label.copyWith(fontWeight: FontWeight.w600),
          ),
          if (approval.detail.isNotEmpty) ...[
            SizedBox(height: space.sm),
            DecoratedBox(
              decoration: BoxDecoration(
                color: c.surfaceSubtle,
                borderRadius: t.radius.controlBorderRadius,
              ),
              child: Padding(
                padding: EdgeInsets.all(space.sm),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: space.xxl * 4),
                  child: SingleChildScrollView(
                    primary: false,
                    child: SelectableText(
                      approval.detail,
                      style: t.typography.mono,
                    ),
                  ),
                ),
              ),
            ),
          ],
          if (feedback != null) ...[
            SizedBox(height: space.sm),
            Semantics(
              liveRegion: true,
              child: Text(
                feedback,
                style: t.typography.bodyMuted.copyWith(
                  color: approval.error == null ? c.contentSecondary : c.danger,
                ),
              ),
            ),
          ],
          SizedBox(height: space.sm),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: space.sm,
            runSpacing: space.xs,
            children: [
              OxButton(
                label: '拒绝',
                icon: Icons.close_rounded,
                tone: OxButtonTone.secondary,
                size: OxButtonSize.compact,
                onPressed: approval.submitting
                    ? null
                    : () => onDecision(OxApprovalStatus.rejected),
              ),
              OxButton(
                label: '允许一次',
                icon: Icons.check_rounded,
                size: OxButtonSize.compact,
                onPressed: approval.submitting
                    ? null
                    : () => onDecision(OxApprovalStatus.approved),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Transcript extends StatelessWidget {
  const _Transcript({required this.speaker, required this.text});
  final String speaker, text;
  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: t.spacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            speaker,
            style: t.typography.label.copyWith(color: t.colors.inkSecondary),
          ),
          SizedBox(height: t.spacing.xs),
          SelectableText(text, style: t.typography.body),
        ],
      ),
    );
  }
}

class _VoiceMeter extends StatelessWidget {
  const _VoiceMeter({required this.call, required this.reduced});
  final OxVoiceConversation call;
  final bool reduced;
  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return ValueListenableBuilder<(int, List<double>)>(
      valueListenable: call.meter,
      builder: (_, snapshot, _) {
        final (ms, levels) = snapshot;
        final seconds = ms ~/ 1000;
        final time =
            '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
        return Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: t.spacing.sm,
          children: [
            if (!reduced)
              ExcludeSemantics(
                child: SizedBox(
                  height: 26,
                  width: 112,
                  child: OxLevelGlow(
                    level: _displayAmplitude(levels.lastOrNull ?? 0),
                    color: t.colors.accent,
                    child: CustomPaint(
                      key: const ValueKey('voice-input-levels'),
                      painter: _VoiceLevels(levels, t.colors.accent),
                    ),
                  ),
                ),
              ),
            Text(
              time,
              style: t.typography.label.copyWith(color: t.colors.inkSecondary),
            ),
          ],
        );
      },
    );
  }
}

// 把 -60 dB 到满量程映射到 0 至 1。
double _displayAmplitude(double level) => level <= .001
    ? 0.0
    : (1 + math.log(level) / (3 * math.ln10)).clamp(0.0, 1.0);

class _VoiceLevels extends CustomPainter {
  const _VoiceLevels(this.levels, this.color);
  final List<double> levels;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    const count = OxVoiceCapture.meterBars;
    for (var i = 0; i < count; i++) {
      final index = i - (count - levels.length);
      final level = index < 0 ? 0.0 : levels[index];
      final amplitude = _displayAmplitude(level);
      final half = .25 + amplitude * (size.height - 3) / 2;
      final x = (i + .5) * size.width / count;
      canvas.drawLine(
        Offset(x, size.height / 2 - half),
        Offset(x, size.height / 2 + half),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_VoiceLevels old) =>
      old.levels != levels || old.color != color;
}
