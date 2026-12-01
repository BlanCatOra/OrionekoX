part of 'workspace_page.dart';

typedef _SpeechChoice = ({String id, String title, OxSpeechSettings? remote});

class _WorkspaceMediaPreview extends StatefulWidget {
  const _WorkspaceMediaPreview({
    super.key,
    required this.file,
    required this.providers,
    this.initialMs,
    this.initialSubtitleTrackId,
    this.query = '',
    this.frameMatch,
  });

  final OxWorkspaceFile file;
  final OxAppProviders providers;
  final int? initialMs, initialSubtitleTrackId;
  final String query;
  final OxWorkspaceSearchHit? frameMatch;

  @override
  State<_WorkspaceMediaPreview> createState() => _WorkspaceMediaPreviewState();
}

class _WorkspaceMediaPreviewState extends State<_WorkspaceMediaPreview>
    with WidgetsBindingObserver {
  static const _localId = 'sensevoice-android';
  OxWorkspaceAudioIndexProgress? _audio;
  OxWorkspaceVideoInfo? _video;
  List<OxWorkspaceDocumentSection> _sections = [];
  OxWorkspaceAudioPlayback? _playback;
  Timer? _tick;
  VoidCallback? _checkTranscription;
  String? _error;
  int _positionMs = 0, _playGeneration = 0;
  int? _selectedMs, _selectedTrackId, _scrubMs;
  bool _reading = true, _starting = false, _polling = false, _playing = false;
  bool _partialSubtitles = false;
  bool _choosing = false, _transcribing = false;

  OxWorkspaceDocumentIndex get _index =>
      widget.providers.workspaceDocumentIndex!;
  int? get _durationMs => _video?.durationMs ?? _audio?.durationMs;
  bool get _isVideo => widget.file.displayKind == OxWorkspaceFileKind.video;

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
    if (_isVideo) widget.providers.workspaceVideoFrames?.pause(widget.file);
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
    if (!_current) throw const FormatException('工作区文件已变化。');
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
        _video = preview.video;
        _partialSubtitles = preview.video != null && preview.partial;
        _sections = preview.sections;
        if (autoplay) {
          _selectedMs = widget.initialMs;
          _selectedTrackId = widget.initialSubtitleTrackId;
          _positionMs = widget.initialMs!;
        }
      });
    } catch (_) {
      failure = '无法读取媒体原件。';
    }
    if (!mounted || !_current) return;
    setState(() {
      _reading = false;
      _error = failure;
    });
    if (autoplay &&
        _durationMs != null &&
        ModalRoute.of(context)?.isCurrent != false) {
      await _playAt(_positionMs);
    }
  }

  void _pause() {
    _playGeneration++;
    final player = _playback;
    _playback = null;
    _tick?.cancel();
    if (mounted) {
      setState(() {
        _starting = false;
        _playing = false;
      });
    }
    if (player != null) unawaited(player.stop().onError((_, _) {}));
  }

  Future<void> _playAt(int position) async {
    final duration = _durationMs;
    if (!_current || !_foreground || duration == null) return;
    final generation = ++_playGeneration;
    final previous = _playback;
    _playback = null;
    _tick?.cancel();
    final start = position.clamp(0, duration - 1);
    setState(() {
      _positionMs = start;
      _starting = true;
      _playing = false;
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
        durationMs: duration,
        checkCurrent: checkCurrent,
      );
      _playback = handle;
      _playing = true;
      _watchPlayback(handle);
    } on FormatException catch (error) {
      if (_current && generation == _playGeneration) _error = error.message;
    } catch (_) {
      if (_current && generation == _playGeneration) _error = '无法播放此文件。';
    } finally {
      if (_current && generation == _playGeneration) {
        setState(() => _starting = false);
      }
    }
  }

  void _watchPlayback(OxWorkspaceAudioPlayback handle) {
    _tick?.cancel();
    _tick = Timer.periodic(
      const Duration(milliseconds: 250),
      (_) => unawaited(_samplePlayer(handle)),
    );
  }

  Future<void> _togglePlayback(int position, int duration) async {
    final handle = _playback;
    final pauseVideo = handle?.setPaused;
    if (_starting || (_playing && pauseVideo == null)) {
      _pause();
      return;
    }
    if (pauseVideo == null || position >= duration) {
      await _playAt(position >= duration ? 0 : position);
      return;
    }
    final generation = ++_playGeneration;
    _tick?.cancel();
    try {
      final state = await pauseVideo(_playing);
      if (!_current || generation != _playGeneration) return;
      setState(() {
        _positionMs = state.positionMs;
        _playing = state.playing;
      });
      if (state.playing) _watchPlayback(handle!);
    } catch (_) {
      if (_current && generation == _playGeneration) {
        _pause();
        setState(() => _error = '视频播放已中断。');
      }
    }
  }

  Future<void> _samplePlayer(OxWorkspaceAudioPlayback handle) async {
    if (_polling || !identical(handle, _playback)) return;
    final generation = _playGeneration;
    _polling = true;
    try {
      final status = await handle.status();
      if (!mounted ||
          !identical(handle, _playback) ||
          generation != _playGeneration) {
        return;
      }
      if (!_current || (!status.playing && handle.textureId == null)) _pause();
      if (!status.playing) _tick?.cancel();
      if (_current) {
        setState(() {
          _positionMs = status.positionMs;
          _playing = status.playing;
        });
      }
    } catch (_) {
      if (mounted &&
          identical(handle, _playback) &&
          generation == _playGeneration) {
        _pause();
        setState(() => _error = '播放已中断。');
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
              item.id == profile.providerId &&
              OxSpeechSettings.supports(item, protocol: profile.speechProtocol),
        )
        .firstOrNull;
    if (provider == null || profile.sttModel.trim().isEmpty) return null;
    final config = OxSpeechSettings(
      provider,
      sttModel: profile.sttModel.trim(),
      protocol: profile.speechProtocol,
    );
    final fingerprint = sha256.convert(
      utf8.encode(
        jsonEncode([
          provider.id,
          provider.protocol,
          provider.endpoint.trim(),
          config.effectiveProtocol.name,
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
      title: _isVideo ? '音轨转写' : '录音转写',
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
          message: '这份文件的语音片段将发送到 ${remote.destination}。',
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
        _error = '转写未完成，请重试。';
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
      message: '将清除这份文件已有的转写文字。',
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
    final selected = await OxSheet.show<OxWorkspaceDocumentSection>(
      context,
      title: _isVideo ? '字幕与转写' : '转写片段',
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
            title: _isVideo ? item.location : formatWorkspaceAudioTime(start),
            subtitle: item.text,
            selected:
                start == _selectedMs &&
                item.subtitleTrackId == _selectedTrackId,
            onTap: () => Navigator.of(sheet).pop(item),
          );
        },
      ),
    );
    if (_current && selected != null) {
      final start = selected.audio!.startMs;
      setState(() {
        _selectedMs = start;
        _selectedTrackId = selected.subtitleTrackId;
      });
      await _playAt(start);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final audio = _audio;
    final video = _video;
    final duration = _durationMs;
    if (duration == null) {
      return Text(
        _reading ? '正在打开文件' : _error ?? '此文件无法预览。',
        style: t.typography.bodyMuted,
      );
    }
    final playing = _playing || _starting;
    final position = (_scrubMs ?? _positionMs).clamp(0, duration);
    final section =
        _sections
            .where(
              (item) =>
                  item.audio?.startMs == _selectedMs &&
                  item.subtitleTrackId == _selectedTrackId,
            )
            .firstOrNull ??
        _sections.firstOrNull;
    final time = formatWorkspaceAudioTime(duration);
    final frameMatch = _selectedMs == widget.initialMs
        ? widget.frameMatch
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (video != null) ...[
          _videoFrame(video, t),
          SizedBox(height: t.spacing.sm),
        ],
        Row(
          children: [
            OxIconButton(
              icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
              semanticLabel: playing
                  ? '暂停播放'
                  : video != null
                  ? '播放视频'
                  : '播放音频',
              tone: OxIconButtonTone.tinted,
              circular: true,
              onPressed: () => _togglePlayback(position, duration),
            ),
            Expanded(
              child: Slider(
                value: position.toDouble(),
                max: duration.toDouble(),
                activeColor: t.colors.accent,
                onChanged: (value) => setState(() => _scrubMs = value.round()),
                onChangeEnd: (value) {
                  final cursor = value.round();
                  setState(() {
                    _scrubMs = null;
                    _positionMs = cursor;
                  });
                  if (playing || (video != null && _playback != null)) {
                    unawaited(_playAt(cursor));
                  }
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
        if (audio != null) ...[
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
                      : video == null
                      ? '转写录音'
                      : '转写音轨',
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
                      : '已转写 ${formatWorkspaceAudioTime(audio.throughMs)} / '
                            '${formatWorkspaceAudioTime(audio.durationMs)}',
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
        ],
        if (video != null)
          if (widget.providers.workspaceVideoFrames case final index?) ...[
            SizedBox(height: t.spacing.sm),
            _WorkspaceVideoFrameControls(
              index: index,
              file: widget.file,
              duration: duration,
            ),
          ],
        if (_partialSubtitles) Text('部分字幕已索引', style: t.typography.bodyMuted),
        if (_error case final error?) ...[
          SizedBox(height: t.spacing.sm),
          Text(error, style: t.typography.bodyMuted),
        ],
        if (frameMatch != null) ...[
          SizedBox(height: t.spacing.sm),
          OxListTile(
            title: frameMatch.location,
            leading: const Icon(Icons.image_outlined, size: 19),
            showDivider: false,
          ),
          if (frameMatch.snippet.isNotEmpty)
            OxTextPassage(
              text: frameMatch.snippet,
              query: widget.query,
              style: t.typography.body,
            ),
        ] else if (section != null) ...[
          SizedBox(height: t.spacing.sm),
          OxListTile(
            title: section.location,
            leading: const Icon(Icons.subtitles_outlined, size: 19),
            showChevron: _sections.length > 1,
            showDivider: false,
            onTap: _sections.length > 1 ? _pickSegment : null,
          ),
          OxTextPassage(
            key: ValueKey((section.audio!.startMs, section.subtitleTrackId)),
            text: section.text,
            query: widget.query,
            style: t.typography.body,
          ),
        ] else if (audio?.complete == true)
          Text('未识别到语音。', style: t.typography.bodyMuted),
      ],
    );
  }

  Widget _videoFrame(OxWorkspaceVideoInfo video, OxThemeTokens t) {
    final player = _playback;
    final aspect = player?.aspectRatio ?? video.aspectRatio;
    final track = _selectedTrackId ?? video.tracks.firstOrNull?.id;
    final caption = track == null || player?.textureId == null
        ? null
        : _sections
              .where(
                (section) =>
                    section.subtitleTrackId == track &&
                    section.audio!.startMs <= _positionMs &&
                    section.audio!.endMs > _positionMs,
              )
              .firstOrNull
              ?.text;
    return LayoutBuilder(
      builder: (context, limits) {
        final width = math.min(limits.maxWidth, 360 * aspect);
        return Center(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(t.radius.md),
            child: SizedBox(
              width: width,
              height: width / aspect,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  const ColoredBox(color: Color(0xff171514)),
                  if (player?.textureId case final texture?)
                    RotatedBox(
                      quarterTurns: player!.quarterTurns,
                      child: Texture(textureId: texture),
                    )
                  else
                    const Center(
                      child: Icon(
                        Icons.movie_outlined,
                        color: Colors.white54,
                        size: 28,
                      ),
                    ),
                  if (caption != null)
                    Positioned(
                      left: t.spacing.sm,
                      right: t.spacing.sm,
                      bottom: t.spacing.sm,
                      child: Center(
                        child: ColoredBox(
                          color: const Color(0xc9000000),
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: t.spacing.sm,
                              vertical: t.spacing.xs,
                            ),
                            child: Text(
                              caption,
                              style: t.typography.label.copyWith(
                                color: Colors.white,
                              ),
                              textAlign: TextAlign.center,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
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
    );
  }
}
