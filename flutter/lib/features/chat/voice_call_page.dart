import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/ox_providers.dart';
import '../../core/design_tokens/ox_theme_scope.dart';
import '../../core/services/ox_voice_chain_service.dart';
import '../../core/services/voice/ox_voice_http.dart';
import '../../core/widgets/ox_page_scaffold.dart';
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
      if (ready) await call.start(config);
    }

    final status = call.opening
        ? '正在等待麦克风'
        : call.phase == OxVoicePhase.recording
        ? '正在录音 · ${(call.recordedMs / 1000).toStringAsFixed(1)} 秒'
        : call.statusLabel;
    final assistant = widget.chat.agentLabelOf(call.agent);
    return Scaffold(
      body: SafeArea(
        child: OxPageScaffold(
          title: '语音对话',
          onBack: () => Navigator.maybePop(context),
          children: [
            OxCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(assistant, style: theme.typography.sectionTitle),
                  Text(
                    widget.chat.sessions
                            .where((s) => s.id == call.session)
                            .firstOrNull
                            ?.title ??
                        '会话已关闭',
                    style: theme.typography.bodyMuted,
                  ),
                  const SizedBox(height: 12),
                  Text(status, style: theme.typography.body),
                  if (call.phase == OxVoicePhase.recording &&
                      call.audio.inputDescription != null)
                    Text(
                      call.audio.inputDescription!,
                      style: theme.typography.bodyMuted,
                    ),
                  if (call.notice.isNotEmpty &&
                      call.phase != OxVoicePhase.failed)
                    Text(call.notice, style: theme.typography.bodyMuted),
                  if (call.heard.isNotEmpty)
                    Text('我：${call.heard}', style: theme.typography.body),
                  if (call.spoken.isNotEmpty)
                    Text(
                      '$assistant：${call.spoken}',
                      style: theme.typography.body,
                    ),
                ],
              ),
            ),
            OxCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (unavailable != null)
                    Text(unavailable, style: theme.typography.body)
                  else if (config == null)
                    Text(
                      '请先在「模型与服务商」配置支持音频接口的 OpenAI 兼容服务商。',
                      style: theme.typography.body,
                    )
                  else if (destination == null)
                    Text('请检查语音服务商的接口地址。', style: theme.typography.body)
                  else
                    Text(
                      '开始后，录音将发送到 $destination 转写。停顿约一秒会发送文字到当前会话，回复由该语音服务合成并播放。',
                      style: theme.typography.body,
                    ),
                  const SizedBox(height: 8),
                  if (!call.active)
                    OxButton(label: '开始录音', onPressed: ready ? start : null)
                  else ...[
                    if (call.phase == OxVoicePhase.recording && !call.opening)
                      OxButton(label: '结束录音并发送', onPressed: call.finish)
                    else if (!call.opening)
                      OxButton(
                        label: '打断并说话',
                        onPressed: ready
                            ? () async {
                                await call.cancel();
                                if (mounted) await start();
                              }
                            : null,
                      ),
                    OxButton(
                      label: '停止语音',
                      tone: OxButtonTone.secondary,
                      onPressed: call.cancel,
                    ),
                  ],
                ],
              ),
            ),
            if (candidates.isNotEmpty)
              OxCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (candidates.length > 1)
                      DropdownButton<String>(
                        value: candidates.any((p) => p.id == _provider)
                            ? _provider
                            : null,
                        isExpanded: true,
                        hint: const Text('选择语音服务商'),
                        items: [
                          for (final p in candidates)
                            DropdownMenuItem(value: p.id, child: Text(p.name)),
                        ],
                        onChanged: call.active
                            ? null
                            : (id) => setState(() => _provider = id),
                      )
                    else
                      Text(
                        '语音服务商 · ${provider?.name ?? candidates.single.name}',
                        style: theme.typography.body,
                      ),
                    OxButton(
                      label: _edit ? '收起本次语音参数' : '本次语音参数',
                      tone: OxButtonTone.secondary,
                      onPressed: call.active
                          ? null
                          : () => setState(() => _edit = !_edit),
                    ),
                    if (_edit) ...[
                      for (final row in [
                        ('转写模型', _stt),
                        ('合成模型', _tts),
                        ('音色', _voice),
                      ])
                        TextField(
                          controller: row.$2,
                          enabled: !call.active,
                          onChanged: (_) => _refresh(),
                          decoration: InputDecoration(labelText: row.$1),
                        ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
