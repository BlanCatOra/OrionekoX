import 'package:material_ui/material_ui.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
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
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final profile = OxSpeechSettings.profileForAgent(
      widget.providers,
      widget.agent,
    );
    _providerId = profile.providerId;
    _stt = TextEditingController(text: profile.sttModel);
    _tts = TextEditingController(text: profile.ttsModel);
    _voice = TextEditingController(text: profile.voice);
  }

  @override
  void dispose() {
    _stt.dispose();
    _tts.dispose();
    _voice.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final profile = OxAgentVoiceProfile(
      providerId: _providerId,
      sttModel: _stt.text.trim(),
      ttsModel: _tts.text.trim(),
      voice: _voice.text.trim(),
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
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              agent?.name ?? widget.agent.name,
              style: theme.typography.sectionTitle,
            ),
            SizedBox(height: theme.spacing.md),
            Text('语音服务商', style: theme.typography.label),
            DropdownButton<String>(
              value: selected?.id,
              isExpanded: true,
              hint: Text(_providerId.isEmpty ? '选择语音服务商' : '原服务商不可用，请重新选择'),
              items: [
                for (final provider in candidates)
                  DropdownMenuItem(
                    value: provider.id,
                    child: Text(
                      provider.isConfigured
                          ? provider.name
                          : '${provider.name} · 待配置',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: _saving || candidates.isEmpty
                  ? null
                  : (id) {
                      if (id == null) return;
                      setState(() {
                        _providerId = id;
                        _error = null;
                      });
                    },
            ),
            if (!candidates.any((provider) => provider.isConfigured) ||
                selected?.isConfigured == false)
              Text(
                '在「设置 → Provider」配置支持语音的 OpenAI 兼容服务商。',
                style: theme.typography.bodyMuted,
              ),
            for (final (label, controller) in [
              ('转写模型', _stt),
              ('合成模型', _tts),
              ('音色', _voice),
            ])
              Padding(
                padding: EdgeInsets.only(top: theme.spacing.sm),
                child: OxTextField(
                  label: label,
                  controller: controller,
                  enabled: !_saving,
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
                  onPressed: _saving || selected == null || agent == null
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
