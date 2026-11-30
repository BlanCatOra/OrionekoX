import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/voice/ox_local_speech.dart';
import 'package:orionekox/core/services/voice/ox_voice_http.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

Future<void> showOxVoiceProfile(
  BuildContext context,
  OxAppProviders providers,
  String agentId,
) async {
  final agent = providers.activeAgentById(agentId);
  if (agent == null) return;
  await OxSheet.show<void>(
    context,
    title: '语音档案',
    child: _VoiceProfileEditor(providers: providers, agent: agent),
  );
}

class _VoiceProfileEditor extends StatefulWidget {
  const _VoiceProfileEditor({required this.providers, required this.agent});

  final OxAppProviders providers;
  final OxAgentSummary agent;

  @override
  State<_VoiceProfileEditor> createState() => _VoiceProfileEditorState();
}

class _VoiceProfileEditorState extends State<_VoiceProfileEditor> {
  late final TextEditingController _stt, _tts, _voice;
  late String _providerId;
  late final String? _suggestedProvider;
  late bool _localTranscription;
  bool _providerPicked = false;
  OxLocalSpeechStatus? _localStatus;
  bool _changingModel = false;
  String? _error;
  bool _saving = false;
  bool get _busy => _saving || _changingModel;

  @override
  void initState() {
    super.initState();
    final profile = OxSpeechSettings.profileForAgent(
      widget.providers,
      widget.agent,
    );
    _providerId = profile.providerId;
    _suggestedProvider = widget.agent.voiceProfile == null ? _providerId : null;
    _localTranscription = profile.localTranscription;
    _stt = TextEditingController(text: profile.sttModel);
    _tts = TextEditingController(text: profile.ttsModel);
    _voice = TextEditingController(text: profile.voice);
    _loadModelStatus();
  }

  @override
  void dispose() {
    _stt.dispose();
    _tts.dispose();
    _voice.dispose();
    super.dispose();
  }

  Future<void> _loadModelStatus() async {
    final status = await OxLocalSpeech.status();
    if (mounted) setState(() => _localStatus = status);
  }

  void _setLocalTranscription(bool enabled) {
    setState(() {
      _localTranscription = enabled;
      final suggested = _suggestedProvider;
      if (!_providerPicked && suggested != null) {
        _providerId = enabled ? '' : suggested;
      }
      _error = null;
    });
  }

  Future<void> _changeModel() async {
    if (_busy || _localStatus?.supported != true) return;
    setState(() {
      _changingModel = true;
      _error = null;
    });
    try {
      if (_localStatus!.installed) {
        await OxLocalSpeech.removeModel();
      } else {
        await OxLocalSpeech.importModel();
      }
    } catch (error) {
      if (mounted) setState(() => _error = OxLocalSpeech.describeError(error));
    } finally {
      if (mounted) {
        await _loadModelStatus();
        if (mounted) setState(() => _changingModel = false);
      }
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    final profile = OxAgentVoiceProfile(
      providerId: _providerId,
      sttModel: _stt.text.trim(),
      ttsModel: _tts.text.trim(),
      voice: _voice.text.trim(),
      localTranscription: _localTranscription,
    );
    if (!profile.isComplete) {
      setState(() => _error = '请填写转写模型、合成模型和音色。');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final saved = await widget.providers.saveAgentVoiceProfile(
      widget.agent.id,
      profile,
      previous: widget.agent.voiceProfile,
    );
    if (!mounted) return;
    if (saved && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _saving = false;
      if (!saved) _error = '无法保存语音档案，请重新打开后重试。';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = OxThemeScope.of(context);
    return ListenableBuilder(
      listenable: widget.providers,
      builder: (context, _) {
        final agent = widget.providers.activeAgentById(widget.agent.id);
        final candidates = widget.providers.providers
            .where(OxSpeechSettings.acceptsProvider)
            .toList();
        final selected = candidates
            .where((provider) => provider.id == _providerId)
            .firstOrNull;
        final modelStatus = _localStatus;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              agent?.name ?? widget.agent.name,
              style: theme.typography.sectionTitle,
            ),
            SizedBox(height: theme.spacing.md),
            if (modelStatus?.supported == true || _localTranscription)
              Row(
                children: [
                  Expanded(
                    child: ExcludeSemantics(
                      child: Text('本机转写', style: theme.typography.body),
                    ),
                  ),
                  OxSwitch(
                    value: _localTranscription,
                    semanticLabel: '本机转写',
                    onChanged: _busy ? null : _setLocalTranscription,
                  ),
                ],
              ),
            if (_localTranscription) ...[
              if (modelStatus?.supported == true)
                Wrap(
                  spacing: theme.spacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      modelStatus!.installed
                          ? 'SenseVoiceSmall 已安装'
                          : 'SenseVoiceSmall 待导入',
                      style: theme.typography.bodyMuted,
                    ),
                    OxButton(
                      label: _changingModel
                          ? '正在处理'
                          : modelStatus.installed
                          ? '移除模型'
                          : '导入模型文件夹',
                      tone: OxButtonTone.secondary,
                      onPressed: _busy ? null : _changeModel,
                    ),
                  ],
                )
              else
                Text(
                  modelStatus?.issue ?? '正在检查本机转写',
                  style: theme.typography.bodyMuted,
                ),
              SizedBox(height: theme.spacing.sm),
            ],
            OxCard(
              padding: EdgeInsets.zero,
              child: OxListTile(
                title: '语音 Provider',
                subtitle: selected?.name ??
                    (_localTranscription && _providerId.isEmpty
                        ? '仅本机转写'
                        : '选择 Provider'),
                showDivider: false,
                showChevron: !_busy,
                onTap: _busy || (!_localTranscription && candidates.isEmpty)
                    ? null
                    : () async {
                        final id = await showOxSearchPicker(
                          context,
                          title: '选择语音 Provider',
                          choices: {
                            if (_localTranscription) '': '仅本机转写',
                            for (final provider in candidates)
                              provider.id: provider.isConfigured
                                  ? provider.name
                                  : '${provider.name} · 待配置',
                          },
                          selectedId: _providerId,
                          searchHint: '搜索 Provider',
                          emptyLabel: '没有匹配的 Provider',
                          showIdentifiers: false,
                        );
                        if (!mounted || id == null || _busy) return;
                        setState(() {
                          _providerId = id;
                          _providerPicked = true;
                          _error = null;
                        });
                      },
              ),
            ),
            if (!_localTranscription &&
                (!candidates.any((provider) => provider.isConfigured) ||
                    selected?.isConfigured == false))
              Text(
                '在「设置 → Provider」配置支持语音的 OpenAI 兼容服务商。',
                style: theme.typography.bodyMuted,
              ),
            for (final (label, controller) in [
              if (!_localTranscription) ('转写模型', _stt),
              if (!_localTranscription || _providerId.isNotEmpty) ...[
                (_localTranscription ? '合成模型（可选）' : '合成模型', _tts),
                ('音色', _voice),
              ],
            ])
              Padding(
                padding: EdgeInsets.only(top: theme.spacing.sm),
                child: OxTextField(
                  label: label,
                  controller: controller,
                  enabled: !_busy,
                ),
              ),
            if (_error case final message?)
              Semantics(
                liveRegion: true,
                child: Text(message, style: theme.typography.bodyMuted),
              ),
            SizedBox(height: theme.spacing.md),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: theme.spacing.sm,
              runSpacing: theme.spacing.sm,
              children: [
                OxButton(
                  label: '取消',
                  tone: OxButtonTone.secondary,
                  onPressed: _saving ? null : () => Navigator.of(context).pop(),
                ),
                OxButton(
                  label: _saving ? '正在保存' : '保存语音档案',
                  onPressed:
                      _busy ||
                          (!_localTranscription && selected == null) ||
                          agent == null
                      ? null
                      : _save,
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
