import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/providers/ox_provider_probe.dart';
import 'package:orionekox/core/services/voice/ox_local_speech.dart';
import 'package:orionekox/core/services/voice/ox_voice_audio.dart';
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
  late OxSpeechProtocol _protocol;
  String? _lastProvider;
  final _drafts =
      <String, ({OxAgentVoiceProfile profile, Set<TextEditingController> manual})>{};
  late bool _localTranscription;
  late int _pauseMs, _waitSeconds;
  bool _providerPicked = false;
  OxLocalSpeechStatus? _localStatus;
  bool _changingModel = false;
  OxProviderProbe? _probe;
  OxProviderProbeResult? _catalog;
  OxVoiceHttp? _voiceCatalogRequest;
  Map<String, String> _voiceCatalog = const {};
  OxVoiceHttp? _sampleRequest;
  OxVoiceSample? _sample;
  bool _stoppingSample = false;
  final _manual = <TextEditingController>{};
  String? _error;
  bool _saving = false;
  bool get _busy =>
      _saving ||
      _changingModel ||
      _sampleRequest != null ||
      _voiceCatalogRequest != null;

  @override
  void initState() {
    super.initState();
    final profile = OxSpeechSettings.profileForAgent(
      widget.providers,
      widget.agent,
    );
    _providerId = profile.providerId;
    _protocol = profile.speechProtocol;
    _providerPicked = widget.agent.voiceProfile != null;
    _localTranscription = profile.localTranscription;
    _pauseMs = profile.pauseMs;
    _waitSeconds = profile.waitSeconds;
    _stt = TextEditingController(text: profile.sttModel);
    _tts = TextEditingController(text: profile.ttsModel);
    _voice = TextEditingController(text: profile.voice);
    final provider = _selectedProvider;
    if (provider != null &&
        widget.agent.voiceProfile == null &&
        _effectiveProtocol(provider) == OxSpeechProtocol.deepSeek) {
      _stt.text = OxSpeechSettings.deepSeekAsr;
      _tts.text = OxSpeechSettings.deepSeekTts;
    }
    _loadModelStatus();
  }

  @override
  void dispose() {
    _probe?.cancel();
    _sampleRequest?.close();
    _voiceCatalogRequest?.close();
    if (_sample case final playing?)
      unawaited(playing.stop().onError((_, _) {}));
    _stt.dispose();
    _tts.dispose();
    _voice.dispose();
    super.dispose();
  }

  OxProviderConfig? get _selectedProvider =>
      widget.providers.providers.where((p) => p.id == _providerId).firstOrNull;

  OxSpeechProtocol? _effectiveProtocol(OxProviderConfig provider) =>
      OxSpeechSettings.resolveProtocol(provider, _protocol);

  void _selectProvider(String id) {
    if (_busy || id == _providerId) return;
    if (_providerId.isNotEmpty) {
      _lastProvider = _providerId;
      _drafts[_providerId] = (
        profile: OxAgentVoiceProfile(
          providerId: _providerId,
          speechProtocol: _protocol,
          sttModel: _stt.text,
          ttsModel: _tts.text,
          voice: _voice.text,
        ),
        manual: {..._manual},
      );
    }
    _providerId = id;
    final draft = _drafts[id];
    _protocol = draft?.profile.speechProtocol ?? OxSpeechProtocol.automatic;
    _resetSpeechFields();
    if (draft != null) {
      _stt.text = draft.profile.sttModel;
      _tts.text = draft.profile.ttsModel;
      _voice.text = draft.profile.voice;
      _manual.addAll(draft.manual);
    }
  }

  void _resetSpeechFields() {
    _probe?.cancel();
    _probe = null;
    _catalog = null;
    _voiceCatalog = const {};
    final provider = _selectedProvider;
    final deepSeek =
        provider != null &&
        _effectiveProtocol(provider) == OxSpeechProtocol.deepSeek;
    _stt.text = deepSeek ? OxSpeechSettings.deepSeekAsr : '';
    _tts.text = deepSeek ? OxSpeechSettings.deepSeekTts : '';
    _voice.clear();
    _manual.clear();
    _error = null;
  }

  Future<void> _pullModels(OxProviderConfig provider) async {
    if (_probe != null || _busy) return;
    final probe = OxProviderProbe();
    setState(() {
      _probe = probe;
      _error = null;
    });
    try {
      final result = await probe.run(
        protocolId: provider.protocol,
        endpoint: provider.endpoint,
        apiKey: provider.apiKey,
        authType: provider.authType,
        authHeaderName: provider.authHeaderName,
        customHeaders: provider.customHeaders,
        timeout: Duration(seconds: provider.timeoutSec.clamp(5, 20)),
        includeAllModels: true,
      );
      if (!mounted ||
          !identical(_probe, probe) ||
          _selectedProvider?.hasSameChatDestination(provider) != true)
        return;
      setState(() {
        if (result.ok) {
          _catalog = result;
        } else {
          _error = result.detail;
        }
      });
    } finally {
      probe.cancel();
      if (mounted && identical(_probe, probe)) setState(() => _probe = null);
    }
  }

  Future<void> _preview(OxProviderConfig provider) async {
    if (_busy || _tts.text.trim().isEmpty || _voice.text.trim().isEmpty) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final transport = OxVoiceHttp();
    final playback = OxVoiceSample();
    final speech = OxSpeechSettings(
      provider,
      ttsModel: _tts.text.trim(),
      voice: _voice.text.trim(),
      protocol: _protocol,
    );
    setState(() {
      _sampleRequest = transport;
      _sample = playback;
      _error = null;
    });
    try {
      final audio = await transport.synthesize(speech, '你好，很高兴在这里见到你。');
      if (!mounted ||
          !identical(_sample, playback) ||
          _selectedProvider?.hasSameChatDestination(provider) != true ||
          ModalRoute.of(context)?.isCurrent != true)
        return;
      await playback.play(audio);
    } catch (error) {
      if (!mounted || !identical(_sample, playback) || _stoppingSample) return;
      setState(
        () => _error = switch (error) {
          FormatException(:final message) => message,
          PlatformException(:final message?) => message,
          _ => '试听失败，请检查语音服务。',
        },
      );
    } finally {
      transport.close();
      await playback.stop().onError((_, _) {});
      if (!_stoppingSample) _finishPreview(playback);
    }
  }

  Future<void> _stopPreview() async {
    final playback = _sample;
    if (playback == null || _stoppingSample) return;
    setState(() => _stoppingSample = true);
    _sampleRequest?.close();
    try {
      await playback.stop();
      _finishPreview(playback, notice: '已停止试听。');
    } catch (_) {
      _finishPreview(playback, notice: '停止试听失败，请重试。');
    }
  }

  void _finishPreview(OxVoiceSample playback, {String? notice}) {
    if (!mounted || !identical(_sample, playback)) return;
    setState(() {
      _sample = null;
      _sampleRequest = null;
      _stoppingSample = false;
      if (notice != null) _error = notice;
    });
  }

  Future<void> _pullVoices(OxProviderConfig provider) async {
    if (_busy) return;
    final transport = OxVoiceHttp();
    setState(() {
      _voiceCatalogRequest = transport;
      _error = null;
    });
    bool isCurrent() =>
        mounted &&
        identical(_voiceCatalogRequest, transport) &&
        provider.hasSameChatDestination(_selectedProvider);
    try {
      final voices = await transport.listGeminiVoices(
        OxSpeechSettings(provider, protocol: _protocol),
      );
      if (isCurrent()) setState(() => _voiceCatalog = voices);
    } on Exception catch (error) {
      if (isCurrent()) {
        setState(
          () => _error = error is FormatException
              ? error.message
              : '无法读取音色目录，请检查连接。',
        );
      }
    } finally {
      transport.close();
      if (mounted && identical(_voiceCatalogRequest, transport)) {
        setState(() => _voiceCatalogRequest = null);
      }
    }
  }

  Map<String, String> _models(
    OxProviderConfig? provider, {
    required bool transcription,
  }) {
    if (provider == null) return const {};
    final info = _catalog?.modelInfo ?? provider.modelCatalog;
    return {
      for (final id in (_catalog?.models ?? provider.models))
        if (OxSpeechSettings.matchesModel(
          id,
          info[id],
          transcription: transcription,
          protocol: _effectiveProtocol(provider) ?? OxSpeechProtocol.openai,
        ))
          id: info[id]?.name ?? id,
    };
  }

  Map<String, String> _voices(OxProviderConfig? provider) {
    if (provider == null) return const {};
    if (_effectiveProtocol(provider) == OxSpeechProtocol.deepSeek)
      return OxSpeechSettings.deepSeekVoices;
    if (_voiceCatalog.isNotEmpty) return _voiceCatalog;
    final model = _tts.text.trim();
    final metadata =
        (_catalog?.modelInfo ?? provider.modelCatalog)[model]?.voiceIds;
    if (metadata != null) return {for (final id in metadata) id: id};
    final endpoint = Uri.tryParse(provider.endpoint);
    if (_effectiveProtocol(provider) == OxSpeechProtocol.gemini &&
        endpoint?.host == 'generativelanguage.googleapis.com' &&
        endpoint?.scheme == 'https') {
      return {
        for (final name in const ['Kore', 'Aoede', 'Charon', 'Puck'])
          name: name,
      };
    }
    if (endpoint?.host == 'api.openai.com' &&
        endpoint?.scheme == 'https' &&
        model.startsWith('gpt-4o-mini-tts')) {
      return {
        for (final voice in const [
          'alloy',
          'ash',
          'ballad',
          'coral',
          'echo',
          'fable',
          'nova',
          'onyx',
          'sage',
          'shimmer',
          'verse',
          'marin',
          'cedar',
        ])
          voice: voice,
      };
    }
    return const {};
  }

  Widget _setting(
    String label,
    TextEditingController controller,
    Map<String, String> options, {
    required bool allowManual,
  }) {
    const manual = '\u0000manual';
    if (allowManual && (options.isEmpty || _manual.contains(controller))) {
      return OxTextField(
        label: label,
        controller: controller,
        enabled: !_busy,
        textInputAction: TextInputAction.done,
        onChanged: (_) => setState(() {}),
      );
    }
    return OxSelectField(
      label: label,
      options: {...options, if (allowManual) manual: '填写标识'},
      value: controller.text,
      searchHint: options.length > 6 ? '搜索$label' : null,
      onChanged: _busy
          ? null
          : (value) => setState(() {
              if (value == manual) {
                _manual.add(controller);
              } else {
                controller.text = value;
                if (controller == _tts) {
                  _voice.clear();
                  _manual.remove(_voice);
                }
              }
              _error = null;
            }),
    );
  }

  Future<void> _loadModelStatus() async {
    final status = await OxLocalSpeech.status();
    if (mounted) setState(() => _localStatus = status);
  }

  void _setLocalTranscription(bool enabled) {
    setState(() {
      _localTranscription = enabled;
      if (enabled && !_providerPicked) {
        final provider = _selectedProvider;
        final deepSeek = provider != null &&
            _effectiveProtocol(provider) == OxSpeechProtocol.deepSeek;
        final untouched = _protocol == OxSpeechProtocol.automatic &&
            _voice.text.isEmpty &&
            _stt.text == (deepSeek ? OxSpeechSettings.deepSeekAsr : '') &&
            _tts.text == (deepSeek ? OxSpeechSettings.deepSeekTts : '');
        if (untouched) _selectProvider('');
      } else if (!enabled && _providerId.isEmpty) {
        final last = _lastProvider;
        if (last != null && widget.providers.providers.any((p) => p.id == last)) {
          _selectProvider(last);
        }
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
      pauseMs: _pauseMs,
      waitSeconds: _waitSeconds,
      speechProtocol: _protocol,
    );
    if (!profile.isComplete) {
      setState(() => _error = '请选择转写模型、合成模型和音色。');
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
        final candidates = widget.providers.providers;
        final selected = candidates
            .where((provider) => provider.id == _providerId)
            .firstOrNull;
        final modelStatus = _localStatus;
        final resolvedProtocol = selected == null
            ? null
            : _effectiveProtocol(selected);
        final deepSeek = resolvedProtocol == OxSpeechProtocol.deepSeek;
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
            OxSelectField(
              label: '语音 Provider',
              options: {
                if (_localTranscription) '': '仅本机转写',
                for (final provider in candidates)
                  provider.id: provider.hasConfiguredEndpoint
                      ? provider.name
                      : '${provider.name} · 待配置',
              },
              value: selected?.id ?? (_localTranscription ? '' : null),
              searchHint: candidates.length > 6 ? '搜索 Provider' : null,
              onChanged: _busy
                  ? null
                  : (id) => setState(() {
                      _selectProvider(id);
                      _providerPicked = true;
                    }),
            ),
            if (!_localTranscription &&
                (!candidates.any(
                      (provider) => provider.hasConfiguredEndpoint,
                    ) ||
                    selected?.hasConfiguredEndpoint == false))
              Text(
                '请先在 Provider 设置中配置语音服务。',
                style: theme.typography.bodyMuted,
              ),
            if (selected != null) ...[
              SizedBox(height: theme.spacing.md),
              OxSelectField(
                label: '语音协议',
                options: {
                  for (final protocol in OxSpeechProtocol.values)
                    if (protocol != OxSpeechProtocol.automatic ||
                        OxSpeechSettings.defaultProtocol(selected) != null)
                      protocol.name: protocol == OxSpeechProtocol.automatic
                          ? '自动 · ${OxSpeechSettings.defaultProtocol(selected)!.label}'
                          : protocol.label,
                },
                value: resolvedProtocol == null ? null : _protocol.name,
                onChanged: _busy
                    ? null
                    : (value) => setState(() {
                        final next = OxSpeechProtocol.values.byName(value);
                        if (_protocol == next) return;
                        final before = resolvedProtocol;
                        _protocol = next;
                        if (before != _effectiveProtocol(selected))
                          _resetSpeechFields();
                      }),
              ),
            ],
            if (selected?.hasConfiguredEndpoint == true &&
                resolvedProtocol != null &&
                !deepSeek) ...[
              SizedBox(height: theme.spacing.sm),
              OxButton(
                label: '拉取语音模型',
                tone: OxButtonTone.secondary,
                busy: _probe != null,
                onPressed: _busy ? null : () => _pullModels(selected!),
              ),
            ],
            if (selected != null && resolvedProtocol != null) ...[
              if (!deepSeek && !_localTranscription) ...[
                SizedBox(height: theme.spacing.md),
                _setting(
                  '转写模型',
                  _stt,
                  _models(selected, transcription: true),
                  allowManual: true,
                ),
              ],
              if (!deepSeek) ...[
                SizedBox(height: theme.spacing.md),
                _setting(
                  '合成模型',
                  _tts,
                  _models(selected, transcription: false),
                  allowManual: true,
                ),
              ],
              SizedBox(height: theme.spacing.md),
              _setting(
                '音色',
                _voice,
                _voices(selected),
                allowManual:
                    !deepSeek || !OxSpeechSettings.isDeepSeek(selected),
              ),
              SizedBox(height: theme.spacing.sm),
              if (resolvedProtocol == OxSpeechProtocol.gemini &&
                  selected.hasConfiguredEndpoint) ...[
                OxButton(
                  label: '拉取音色',
                  tone: OxButtonTone.secondary,
                  busy: _voiceCatalogRequest != null,
                  onPressed: _busy ? null : () => _pullVoices(selected),
                ),
                SizedBox(height: theme.spacing.sm),
              ],
              if (_sample != null)
                OxButton(
                  label: _stoppingSample ? '正在停止试听' : '停止试听',
                  tone: OxButtonTone.secondary,
                  busy: _stoppingSample,
                  onPressed: _stoppingSample ? null : _stopPreview,
                )
              else
                OxButton(
                  label: '试听音色',
                  tone: OxButtonTone.secondary,
                  onPressed:
                      !_busy &&
                          selected.hasConfiguredEndpoint &&
                          _tts.text.trim().isNotEmpty &&
                          _voice.text.trim().isNotEmpty
                      ? () => _preview(selected)
                      : null,
                ),
            ],
            SizedBox(height: theme.spacing.md),
            OxSelectField(
              label: '停顿后发送',
              options: {
                for (final ms in OxAgentVoiceProfile.pauseChoices)
                  '$ms': ms == 0
                      ? '手动发送'
                      : '${ms < 1000 ? ms / 1000 : ms ~/ 1000} 秒',
              },
              value: '$_pauseMs',
              onChanged: _busy ? null : (v) => setState(() => _pauseMs = int.parse(v)),
            ),
            SizedBox(height: theme.spacing.sm),
            OxSelectField(
              label: '等待开口',
              options: {
                for (final s in OxAgentVoiceProfile.waitChoices) '$s': '$s 秒',
              },
              value: '$_waitSeconds',
              onChanged: _busy ? null : (v) => setState(() => _waitSeconds = int.parse(v)),
            ),
            if (_error case final message?)
              Semantics(
                liveRegion: true,
                child: Text(message, style: theme.typography.bodyMuted),
              ),
            SizedBox(height: theme.spacing.md),
            OxButton(
              label: _saving ? '正在保存' : '保存语音档案',
              onPressed:
                  _busy ||
                      (!_localTranscription &&
                          (selected == null || resolvedProtocol == null)) ||
                      agent == null
                  ? null
                  : _save,
            ),
          ],
        );
      },
    );
  }
}
