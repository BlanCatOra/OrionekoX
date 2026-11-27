import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/ox_providers.dart';
import '../../core/design_tokens/ox_theme_scope.dart';
import '../../core/services/ox_voice_chain_service.dart';
import '../../core/services/voice/ox_voice_http.dart';
import '../../core/widgets/ox_page_scaffold.dart';
import '../../core/widgets/ox_motion.dart';
import '../../core/services/voice/ox_voice_pcm.dart';
import '../../core/widgets/ox_widgets.dart';
import 'chat_runtime_state.dart';
import 'ox_voice_conversation.dart';

class VoiceCallPage extends StatefulWidget {
  const VoiceCallPage({
    super.key,
    required this.providers,
    required this.chat,
    this.conversation,
  });
  final OxAppProviders providers;
  final OxChatRuntimeController chat;
  final OxVoiceConversation? conversation;
  @override
  State<VoiceCallPage> createState() => _VoiceCallPageState();
}

class _VoiceCallPageState extends State<VoiceCallPage>
    with WidgetsBindingObserver {
  late final OxVoiceConversation call;
  final _stt = TextEditingController(text: 'whisper-1'),
      _tts = TextEditingController(text: 'gpt-4o-mini-tts');
  final _voice = TextEditingController(text: 'alloy');
  String? _provider;
  bool _edit = false;
  List<OxProviderConfig> get available =>
      widget.providers.providers.where(OxSpeechSettings.supports).toList();
  @override
  void initState() {
    super.initState();
    call =
        widget.conversation ??
        OxVoiceConversation(widget.chat, widget.providers);
    final agent = widget.providers.activeAgentById(call.agent);
    final chatProvider = agent == null
        ? null
        : widget.providers.resolveProviderForAgent(agent);
    _provider = available.any((p) => p.id == chatProvider?.id)
        ? chatProvider?.id
        : available.firstOrNull?.id;
    call.addListener(_refresh);
    widget.providers.addListener(_refresh);
    WidgetsBinding.instance.addObserver(this);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(call.cancel('应用已离开前台，语音已停止。'));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.providers.removeListener(_refresh);
    call.removeListener(_refresh);
    call.dispose();
    _stt.dispose();
    _tts.dispose();
    _voice.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = OxThemeScope.of(context);
    final candidates = available;
    final provider = candidates.where((p) => p.id == _provider).firstOrNull;
    final config = provider == null
        ? null
        : OxSpeechSettings(
            provider,
            sttModel: _stt.text.trim(),
            ttsModel: _tts.text.trim(),
            voice: _voice.text.trim(),
          );
    String? destination;
    if (config != null) {
      try {
        destination = config.destination;
      } on FormatException {
        /* Shown as unavailable below. */
      }
    }
    final unavailable = call.chatUnavailable;
    final ready =
        unavailable == null &&
        config != null &&
        destination != null &&
        _stt.text.trim().isNotEmpty &&
        _tts.text.trim().isNotEmpty &&
        _voice.text.trim().isNotEmpty;
    Future<void> start() async {
      if (!ready) return;
      if (_edit) setState(() => _edit = false);
      await call.start(config);
    }

    final recording = !call.opening && call.phase == OxVoicePhase.recording;
    final assistant = widget.chat.agentLabelOf(call.agent);
    final session = widget.chat.sessions
        .where((s) => s.id == call.session)
        .firstOrNull;
    final avatar = widget.providers.activeAgentById(call.agent)?.avatar ?? '';
    final color = theme.colors;
    final space = theme.spacing;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final height = MediaQuery.sizeOf(context).height;
    final compact = height < 560 || scale > 1.35;
    final motion = OxMotionScope.of(context);
    final reduced = motion.isReduced || MediaQuery.disableAnimationsOf(context);
    final status = call.opening
        ? '正在打开麦克风'
        : switch (call.phase) {
            OxVoicePhase.idle => ready ? '准备就绪' : '等待配置',
            OxVoicePhase.failed => '语音已停止',
            OxVoicePhase.interrupted => '已停止',
            _ => call.statusLabel,
          };
    final detail =
        unavailable ??
        (config == null
            ? '请先选择支持语音的 OpenAI 兼容服务商。'
            : destination == null
            ? '请检查语音服务商的接口地址。'
            : null);
    return Scaffold(
      body: SafeArea(
        child: OxPageScaffold(
          title: '语音对话',
          onBack: () => Navigator.maybePop(context),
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
                            liveRegion: true,
                            child: AnimatedSwitcher(
                              duration: reduced
                                  ? Duration.zero
                                  : motion.microDuration,
                              child: Text(
                                status,
                                key: ValueKey(status),
                                textAlign: TextAlign.center,
                                style: theme.typography.label.copyWith(
                                  color: call.phase == OxVoicePhase.failed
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
                    Center(
                      child: Wrap(
                        alignment: WrapAlignment.center,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: space.xs,
                        runSpacing: space.xs,
                        children: [
                          if (!call.active)
                            OxButton(
                              label: '开始录音',
                              icon: Icons.mic_none_rounded,
                              onPressed: ready ? start : null,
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
                                onPressed: ready
                                    ? () async {
                                        await call.cancel();
                                        if (mounted) await start();
                                      }
                                    : null,
                              ),
                            OxButton(
                              label: '停止语音',
                              tone: OxButtonTone.ghost,
                              onPressed: call.cancel,
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (call.notice.isNotEmpty || detail != null)
                      Padding(
                        padding: EdgeInsets.only(top: space.sm),
                        child: Text(
                          call.notice.isNotEmpty ? call.notice : detail!,
                          textAlign: TextAlign.center,
                          style: theme.typography.bodyMuted,
                        ),
                      ),
                    SizedBox(height: compact ? space.lg : space.xl),
                    if (call.heard.isNotEmpty || call.spoken.isNotEmpty) ...[
                      if (call.heard.isNotEmpty)
                        _Transcript(speaker: '我', text: call.heard),
                      if (call.spoken.isNotEmpty)
                        _Transcript(speaker: assistant, text: call.spoken),
                      SizedBox(height: space.md),
                    ],
                    if (candidates.isNotEmpty) ...[
                      Divider(height: 1, color: color.border),
                      OxListTile(
                        title: provider?.name ?? '选择语音服务商',
                        showDivider: false,
                        horizontalPadding: 0,
                        subtitle: destination == null
                            ? null
                            : '转写与朗读 · $destination',
                        trailing: Icon(
                          Icons.tune_rounded,
                          color: color.inkSecondary,
                        ),
                        onTap: call.active
                            ? null
                            : () => setState(() => _edit = !_edit),
                      ),
                      if (!call.active &&
                          !call.opening &&
                          !_edit &&
                          destination != null)
                        Text(
                          '录音停顿约一秒后，转写文字会发到此会话。',
                          style: theme.typography.bodyMuted,
                        ),
                      if (_edit)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (candidates.length > 1 || provider == null)
                              DropdownButton<String>(
                                value: provider?.id,
                                isExpanded: true,
                                hint: const Text('选择语音服务商'),
                                items: [
                                  for (final p in candidates)
                                    DropdownMenuItem(
                                      value: p.id,
                                      child: Text(p.name),
                                    ),
                                ],
                                onChanged: call.active
                                    ? null
                                    : (id) => setState(() => _provider = id),
                              ),
                            for (final row in [
                              ('转写模型', _stt),
                              ('合成模型', _tts),
                              ('音色', _voice),
                            ])
                              Padding(
                                padding: EdgeInsets.only(bottom: space.sm),
                                child: OxTextField(
                                  label: row.$1,
                                  controller: row.$2,
                                  enabled: !call.active,
                                  onChanged: (_) => _refresh(),
                                ),
                              ),
                            if (call.audio.inputDescription != null)
                              Text(
                                call.audio.inputDescription!,
                                style: theme.typography.bodyMuted,
                              ),
                          ],
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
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
                  child: CustomPaint(
                    key: const ValueKey('voice-input-levels'),
                    painter: _VoiceLevels(levels, t.colors.accent),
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
      // 以满量程为 0 dB，显示 -60 dB 到 0 dB 的实测录音电平。
      final amplitude = level <= .001
          ? 0.0
          : (1 + math.log(level) / (3 * math.ln10)).clamp(0.0, 1.0);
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
