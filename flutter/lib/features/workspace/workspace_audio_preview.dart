part of 'workspace_page.dart';

typedef _SpeechChoice = ({String id, String title, OxSpeechSettings? remote});

class _WorkspaceAudioPreview extends StatefulWidget {
  const _WorkspaceAudioPreview({
    super.key,
    required this.file,
    required this.providers,
    this.initialMs,
    this.query = '',
  });

  final OxWorkspaceFile file;
  final OxAppProviders providers;
  final int? initialMs;
  final String query;

  @override
  State<_WorkspaceAudioPreview> createState() => _WorkspaceAudioPreviewState();
}

class _WorkspaceAudioPreviewState extends State<_WorkspaceAudioPreview>
    with WidgetsBindingObserver {
  static const _localId = 'sensevoice-android';
  OxWorkspaceAudioIndexProgress? _audio;
  List<OxWorkspaceDocumentSection> _sections = [];
  OxWorkspaceAudioPlayback? _playback;
  Timer? _tick;
  VoidCallback? _checkTranscription;
  String? _error;
  int _positionMs = 0, _playGeneration = 0;
  int? _selectedMs, _scrubMs;
  bool _reading = true, _starting = false, _polling = false;
  bool _choosing = false, _transcribing = false;

  OxWorkspaceDocumentIndex get _index =>
      widget.providers.workspaceDocumentIndex!;

  bool get _current =>
      mounted &&
      identical(
        widget.providers.workspaceStore.byPath(
          widget.file.path,
          ownerId: widget.file.ownerId,
        ),
        widget.file,
      ) &&
      (widget.file.ownerId.isEmpty ||
          widget.providers.workspaceAgent(widget.file.ownerId) != null);

  bool get _foreground => switch (WidgetsBinding.instance.lifecycleState) {
    AppLifecycleState.paused ||
    AppLifecycleState.detached ||
    AppLifecycleState.hidden => false,
    _ => true,
  };

  String get _agentId => widget.file.ownerId.isEmpty
      ? widget.providers.currentAgentId
      : widget.file.ownerId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.providers.addListener(_configurationChanged);
    unawaited(_load(autoplay: widget.initialMs != null));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.paused &&
        state != AppLifecycleState.detached &&
        state != AppLifecycleState.hidden) {
      return;
    }
    _pause();
    if (_transcribing) _cancelTranscription();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.providers.removeListener(_configurationChanged);
    _index.cancelAudio(widget.file);
    _playGeneration++;
    _tick?.cancel();
    if (_playback case final player?) {
      unawaited(player.stop().onError((_, _) {}));
    }
    super.dispose();
  }

  void _checkFile() {
    if (!_current) throw const FormatException('工作区录音已变化。');
  }

  void _configurationChanged() {
    try {
      _checkTranscription?.call();
    } on FormatException {
      _cancelTranscription();
    }
  }

  Future<void> _load({bool autoplay = false}) async {
    String? failure;
    try {
      final preview = await _index.preview(widget.file);
      if (!_current) return;
      failure = preview.error;
      setState(() {
        _audio = preview.audio;
        _sections = preview.sections;
        if (autoplay) {
          _selectedMs = widget.initialMs;
          _positionMs = widget.initialMs!;
        }
      });
    } catch (_) {
      failure = '无法读取音频原件。';
    }
    if (!mounted || !_current) return;
    setState(() {
      _reading = false;
      _error = failure;
    });
    if (autoplay &&
        _audio != null &&
        ModalRoute.of(context)?.isCurrent != false) {
      await _playAt(_positionMs);
    }
  }

  void _pause() {
    _playGeneration++;
    final player = _playback;
    _playback = null;
    _tick?.cancel();
    if (mounted) setState(() => _starting = false);
    if (player != null) unawaited(player.stop().onError((_, _) {}));
  }

  Future<void> _playAt(int position) async {
    final audio = _audio;
    if (!_current || !_foreground || audio == null) return;
    final generation = ++_playGeneration;
    final previous = _playback;
    _playback = null;
    _tick?.cancel();
    final start = position.clamp(0, audio.durationMs - 1);
    setState(() {
      _positionMs = start;
      _starting = true;
      _error = null;
    });
    void checkCurrent() {
      _checkFile();
      if (generation != _playGeneration) {
        throw const FormatException('播放已停止。');
      }
    }

    try {
      await previous?.stop();
      checkCurrent();
      final handle = await _index.playAudio(
        widget.file,
        startMs: start,
        durationMs: audio.durationMs,
        checkCurrent: checkCurrent,
      );
      _playback = handle;
      _tick = Timer.periodic(
        const Duration(milliseconds: 250),
        (_) => unawaited(_samplePlayer(handle)),
      );
    } on FormatException catch (error) {
      if (_current && generation == _playGeneration) _error = error.message;
    } catch (_) {
      if (_current && generation == _playGeneration) _error = '无法播放这段音频。';
    } finally {
      if (_current && generation == _playGeneration) {
        setState(() => _starting = false);
      }
    }
  }

  Future<void> _samplePlayer(OxWorkspaceAudioPlayback handle) async {
    if (_polling || !identical(handle, _playback)) return;
    _polling = true;
    try {
      final status = await handle.status();
      if (!mounted || !identical(handle, _playback)) return;
      if (!_current || !status.playing) _pause();
      if (_current) setState(() => _positionMs = status.positionMs);
    } catch (_) {
      if (mounted && identical(handle, _playback)) {
        _pause();
        setState(() => _error = '音频播放已中断。');
      }
    } finally {
      _polling = false;
    }
  }

  _SpeechChoice? _serverChoice(String id) {
    final app = widget.providers;
    final profile = app.activeAgentById(id)?.voiceProfile;
    if (profile == null || profile.providerId.isEmpty) return null;
    final provider = app.providers
        .where(
          (item) =>
              item.id == profile.providerId && OxSpeechSettings.supports(item),
        )
        .firstOrNull;
    if (provider == null || profile.sttModel.trim().isEmpty) return null;
    final config = OxSpeechSettings(
      provider,
      sttModel: profile.sttModel.trim(),
    );
    final fingerprint = sha256.convert(
      utf8.encode(
        jsonEncode([
          provider.id,
          provider.protocol,
          provider.endpoint.trim(),
          config.sttModel,
        ]),
      ),
    );
    return (id: 'speech-$fingerprint', title: provider.name, remote: config);
  }

  Future<_SpeechChoice?> _chooseTranscriber(String agentId) async {
    final local = await OxLocalSpeech.status();
    if (!mounted || !_current) return null;
    final server = _serverChoice(agentId);
    final choices = <_SpeechChoice>[
      if (local.supported && local.installed && local.issue == null)
        (id: _localId, title: '本机 SenseVoice', remote: null),
      ?server,
    ];
    final engine = _audio?.engineId;
    final available = choices
        .where((choice) => engine == null || choice.id == engine)
        .toList();
    final canInstallLocal =
        local.supported &&
        !local.installed &&
        (engine == null || engine == _localId);
    if (available.isEmpty) {
      if (engine != null && !canInstallLocal) {
        throw FormatException('请恢复 ${_audio!.engineLabel} 后继续转写，或重新转写。');
      }
      await showOxVoiceProfile(context, widget.providers, agentId);
      return null;
    }
    if (available.length == 1 && !canInstallLocal) return available.single;
    var install = false;
    final selected = await OxSheet.show<_SpeechChoice>(
      context,
      title: '录音转写',
      child: Builder(
        builder: (sheet) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final choice in available)
              OxListTile(
                title: choice.title,
                leading: Icon(
                  choice.remote == null
                      ? Icons.phone_android
                      : Icons.cloud_outlined,
                ),
                onTap: () => Navigator.of(sheet).pop(choice),
              ),
            if (canInstallLocal)
              OxListTile(
                title: '安装本机模型',
                leading: const Icon(Icons.download_outlined),
                onTap: () {
                  install = true;
                  Navigator.of(sheet).pop();
                },
              ),
          ],
        ),
      ),
    );
    if (install && mounted && _current) {
      await showOxVoiceProfile(context, widget.providers, agentId);
    }
    return selected;
  }

  Future<void> _transcribe() async {
    if (_choosing || _transcribing) return;
    final agentId = _agentId;
    setState(() {
      _choosing = true;
      _error = null;
    });
    try {
      final choice = await _chooseTranscriber(agentId);
      if (!mounted || !_current || choice == null) return;
      final remote = choice.remote;
      if (remote != null) {
        final allowed = await OxDialog.confirm(
          context,
          title: '使用 ${choice.title} 转写',
          message: '这份录音的语音片段将发送到 ${remote.destination}。',
          confirmLabel: '开始转写',
        );
        if (!_current || !allowed) return;
      }
      void checkCurrent() {
        _checkFile();
        if (!_foreground) throw const FormatException('转写已停止。');
        if (remote != null) {
          final current = _serverChoice(agentId);
          if (_agentId != agentId ||
              current?.id != choice.id ||
              !identical(current?.remote?.provider, remote.provider)) {
            throw const FormatException('语音服务已变化，请重新确认。');
          }
        }
      }

      checkCurrent();
      setState(() {
        _choosing = false;
        _transcribing = true;
        _checkTranscription = checkCurrent;
      });
      await _index.transcribeAudio(
        widget.file,
        engineId: choice.id,
        transcriber: remote == null
            ? OxWorkspaceAudioTranscriber.local()
            : OxWorkspaceAudioTranscriber.remote(remote),
        checkCurrent: checkCurrent,
        onProgress: (progress, added) {
          if (!_current) return;
          setState(() {
            _audio = progress;
            _sections = [..._sections, ...added];
          });
        },
      );
    } on FormatException catch (error) {
      if (_current && (_choosing || _checkTranscription != null)) {
        _error = error.message;
      }
    } catch (_) {
      if (_current && (_choosing || _checkTranscription != null)) {
        _error = '录音转写未完成，请重试。';
      }
    } finally {
      if (_current) {
        setState(() {
          _choosing = false;
          _transcribing = false;
          _checkTranscription = null;
        });
      }
    }
  }

  void _cancelTranscription() {
    _checkTranscription = null;
    _index.cancelAudio(widget.file);
  }

  Future<void> _resetTranscript() async {
    final allowed = await OxDialog.confirm(
      context,
      title: '重新转写',
      message: '将清除这份录音已有的转写文字。',
      confirmLabel: '清除转写',
      destructive: true,
    );
    if (!_current || !allowed) return;
    try {
      await _index.resetAudio(widget.file);
      if (_current) await _load();
    } on FormatException catch (error) {
      if (_current) setState(() => _error = error.message);
    }
  }

  Future<void> _pickSegment() async {
    final selected = await OxSheet.show<int>(
      context,
      title: '转写片段',
      bodyHandlesScroll: true,
      child: ListView.builder(
        primary: false,
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        itemCount: _sections.length,
        itemBuilder: (sheet, i) {
          final item = _sections[i];
          final start = item.audio!.startMs;
          return OxListTile(
            title: formatWorkspaceAudioTime(start),
            subtitle: item.text,
            selected: start == _selectedMs,
            onTap: () => Navigator.of(sheet).pop(start),
          );
        },
      ),
    );
    if (_current && selected != null) {
      setState(() => _selectedMs = selected);
      await _playAt(selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final audio = _audio;
    if (audio == null) {
      return Text(
        _reading ? '正在打开音频' : _error ?? '此文件没有可播放的音轨。',
        style: t.typography.bodyMuted,
      );
    }
    final playing = _playback != null || _starting;
    final position = (_scrubMs ?? _positionMs).clamp(0, audio.durationMs);
    final section =
        _sections
            .where((item) => item.audio?.startMs == _selectedMs)
            .firstOrNull ??
        _sections.firstOrNull;
    final time = formatWorkspaceAudioTime(audio.durationMs);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            OxIconButton(
              icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              semanticLabel: playing ? '暂停播放' : '播放音频',
              tone: OxIconButtonTone.tinted,
              circular: true,
              onPressed: playing
                  ? _pause
                  : () => _playAt(position == audio.durationMs ? 0 : position),
            ),
            Expanded(
              child: Slider(
                value: position.toDouble(),
                max: audio.durationMs.toDouble(),
                activeColor: t.colors.accent,
                onChanged: (value) => setState(() => _scrubMs = value.round()),
                onChangeEnd: (value) {
                  final cursor = value.round();
                  setState(() {
                    _scrubMs = null;
                    _positionMs = cursor;
                  });
                  if (playing) unawaited(_playAt(cursor));
                },
                semanticFormatterCallback: (value) =>
                    formatWorkspaceAudioTime(value.round()),
              ),
            ),
            Text(
              '${formatWorkspaceAudioTime(position)} / $time',
              style: t.typography.timestamp ?? t.typography.label,
            ),
          ],
        ),
        SizedBox(height: t.spacing.sm),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: t.spacing.sm,
          runSpacing: t.spacing.xs,
          children: [
            if (!audio.complete)
              OxButton(
                label: _transcribing
                    ? '停止转写'
                    : audio.throughMs > 0
                    ? '继续转写'
                    : '转写录音',
                size: OxButtonSize.compact,
                tone: OxButtonTone.secondary,
                busy: _choosing,
                onPressed: _choosing
                    ? null
                    : _transcribing
                    ? _cancelTranscription
                    : _transcribe,
              ),
            if (audio.throughMs > 0 || _transcribing)
              Text(
                audio.complete
                    ? '转写完成'
                    : '已转写 ${formatWorkspaceAudioTime(audio.throughMs)} / $time',
                style: t.typography.bodyMuted,
              ),
            if (audio.throughMs > 0 && !_transcribing && !_choosing)
              OxIconButton(
                icon: Icons.replay_rounded,
                semanticLabel: '重新转写',
                tooltip: '重新转写',
                onPressed: _resetTranscript,
              ),
          ],
        ),
        if (_error case final error?) ...[
          SizedBox(height: t.spacing.sm),
          Text(error, style: t.typography.bodyMuted),
        ],
        if (section != null) ...[
          SizedBox(height: t.spacing.sm),
          OxListTile(
            title: section.location,
            leading: const Icon(Icons.subtitles_outlined, size: 19),
            showChevron: _sections.length > 1,
            showDivider: false,
            onTap: _sections.length > 1 ? _pickSegment : null,
          ),
          OxTextPassage(
            key: ValueKey(section.audio!.startMs),
            text: section.text,
            query: widget.query,
            style: t.typography.body,
          ),
        ] else if (audio.complete)
          Text('这份录音未识别到语音。', style: t.typography.bodyMuted),
      ],
    );
  }
}
