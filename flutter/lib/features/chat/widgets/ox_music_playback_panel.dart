import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/music/ox_music_playback.dart';
import 'package:orionekox/core/widgets/ox_image_tint.dart';
import 'package:orionekox/core/widgets/ox_motion.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

class OxMusicPlaybackPanel extends StatefulWidget {
  const OxMusicPlaybackPanel({super.key, this.showQueue = true});

  final bool showQueue;

  @override
  State<OxMusicPlaybackPanel> createState() => _OxMusicPlaybackPanelState();
}

class _OxMusicPlaybackPanelState extends State<OxMusicPlaybackPanel>
    with WidgetsBindingObserver {
  OxMusicPlayback? _track;
  ImageProvider<Object>? _artwork;
  OxMusicPlayback? _queuePage;
  List<OxMusicQueueItem> _queue = const [];
  final _timing = ValueNotifier<(int?, int?, String?)>((null, null, null));
  late final Timer _ticker;
  bool _reading = false;
  bool _queueOpen = false;
  bool _queueLoading = false;
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    binding.addObserver(this);
    _visible =
        binding.lifecycleState == null ||
        binding.lifecycleState == AppLifecycleState.resumed;
    binding.addPostFrameCallback((_) {
      if (mounted) unawaited(_refresh());
    });
    _ticker = Timer.periodic(
      const Duration(seconds: 1),
      (_) => unawaited(_refresh()),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _visible = state == AppLifecycleState.resumed;
    if (_visible) unawaited(_refresh());
  }

  @override
  void dispose() {
    _ticker.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _timing.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_reading || !_visible || ModalRoute.isCurrentOf(context) == false) {
      return;
    }
    _reading = true;
    try {
      final track = await OxMusicPlayback.read(
        artworkKey: _track?.trackKey ?? '',
      );
      if (!mounted || !_visible) return;
      final changed = track.trackKey != _track?.trackKey;
      _timing.value = (track.positionMs, track.durationMs, track.playback);
      if (!changed && _track?.status == track.status) return;
      setState(() {
        _track = track;
        if (changed) {
          final art = track.artwork;
          _artwork = art == null ? null : MemoryImage(art);
          _queuePage = null;
          _queue = const [];
          _queueOpen = false;
        }
      });
    } finally {
      _reading = false;
    }
  }

  Future<void> _openSettings() async {
    if (!await OxMusicPlayback.openSettings() && mounted) {
      OxToast.show(context, '无法打开系统授权');
    }
  }

  Future<void> _loadQueue(int offset) async {
    if (_queueLoading) return;
    final owner = _track?.trackKey;
    if (owner == null) return;
    setState(() {
      _queueOpen = true;
      _queueLoading = true;
    });
    try {
      final page = await OxMusicPlayback.read(queueOffset: offset);
      if (!mounted ||
          _track?.trackKey != owner ||
          !_queueOpen ||
          (page.trackKey != null && page.trackKey != owner)) {
        return;
      }
      setState(() {
        _queuePage = page;
        _queue = [if (offset > 0) ..._queue, ...?page.queue];
      });
    } finally {
      if (mounted) setState(() => _queueLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final track = _track;
    final t = OxThemeScope.of(context);
    final colors = t.colors;
    final spacing = t.spacing;
    final queueTotal = _queuePage?.queueTotal;
    if (track?.status == OxMusicPlaybackStatus.unsupported) {
      return const SizedBox.shrink();
    }
    if (track == null || track.status != OxMusicPlaybackStatus.ready) {
      final status = track?.status;
      final needsPermission =
          status == OxMusicPlaybackStatus.permissionRequired;
      return OxListTile(
        title: switch (status) {
          OxMusicPlaybackStatus.permissionRequired => '连接播放状态',
          OxMusicPlaybackStatus.noTrack => '网易云暂无播放',
          OxMusicPlaybackStatus.unavailable => '播放状态暂不可用',
          _ => '读取播放状态',
        },
        subtitle: needsPermission ? '在 Android 设置授权' : null,
        leading: Icon(
          Icons.headphones_rounded,
          size: 20,
          color: colors.contentSecondary,
        ),
        onTap: needsPermission ? _openSettings : null,
        showChevron: needsPermission,
        showDivider: false,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: spacing.sm,
      children: [
        OxImageTint(
          image: _artwork,
          child: Builder(builder: (context) => _buildTrack(context, track)),
        ),
        if (widget.showQueue) ...[
          OxListTile(
            title: _queuePage?.queueName ?? '播放队列',
            subtitle: _queuePage != null && _queuePage?.queue == null
                ? '播放器未提供队列'
                : queueTotal == null
                ? null
                : '$queueTotal 首',
            leading: Icon(
              Icons.queue_music_rounded,
              size: 20,
              color: colors.contentSecondary,
            ),
            trailing: Icon(
              _queueOpen
                  ? Icons.expand_less_rounded
                  : Icons.expand_more_rounded,
              color: colors.contentSecondary,
            ),
            onTap: () {
              if (_queueOpen) {
                setState(() => _queueOpen = false);
              } else {
                unawaited(_loadQueue(0));
              }
            },
            showDivider: false,
            showChevron: false,
          ),
          if (_queueOpen) ...[
            if (_queueLoading && _queue.isEmpty)
              const LinearProgressIndicator(minHeight: 2),
            for (final item in _queue)
              OxListTile(
                title: item.title,
                subtitle: item.artist,
                leading: SizedBox.square(
                  dimension: 18,
                  child: item.current
                      ? Icon(
                          Icons.graphic_eq_rounded,
                          size: 18,
                          color: colors.brandPrimary,
                        )
                      : null,
                ),
                showChevron: false,
              ),
            if (_queuePage?.nextOffset case final offset?)
              OxButton(
                label: '更多曲目',
                tone: OxButtonTone.secondary,
                expanded: true,
                busy: _queueLoading,
                onPressed: () => _loadQueue(offset),
              ),
          ],
        ],
      ],
    );
  }

  Widget _buildTrack(BuildContext context, OxMusicPlayback track) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;
    final motion = OxMotionScope.of(context);
    final cover = _artwork;
    return AnimatedContainer(
      duration: motion.microDuration,
      curve: OxMotionSpec.microCurve,
      padding: EdgeInsets.all(sp.md),
      decoration: BoxDecoration(
        color: OxImageTint.surface(
          context,
          c.surface,
          ink: c.contentSecondary,
          strength: 0.20,
        ),
        border: Border.all(color: c.borderSubtle),
        borderRadius: t.radius.cardBorderRadius,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: t.radius.controlBorderRadius,
                child: SizedBox.square(
                  dimension: 60,
                  child: cover == null
                      ? ColoredBox(
                          color: c.surfaceTinted,
                          child: Icon(
                            Icons.album_outlined,
                            color: c.brandPrimary,
                            size: 28,
                          ),
                        )
                      : Image(
                          image: cover,
                          fit: BoxFit.cover,
                          excludeFromSemantics: true,
                        ),
                ),
              ),
              SizedBox(width: sp.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: sp.xs,
                  children: [
                    Text(
                      track.title!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: t.typography.cardTitle.copyWith(
                        color: c.contentPrimary,
                      ),
                    ),
                    if (track.artist case final artist?)
                      Text(
                        artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.typography.bodyMuted.copyWith(
                          color: c.contentSecondary,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          ValueListenableBuilder(
            valueListenable: _timing,
            builder: (context, timing, _) {
              final (position, duration, playback) = timing;
              final progress =
                  position != null && duration != null && duration > 0
                  ? (position / duration).clamp(0.0, 1.0)
                  : null;
              final status = switch (playback) {
                'paused' => '已暂停',
                'buffering' => '缓冲中',
                'seeking' => '正在切换',
                _ => null,
              };
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (progress != null) ...[
                    SizedBox(height: sp.md),
                    LinearProgressIndicator(
                      value: progress,
                      minHeight: 3,
                      color: c.brandPrimary,
                      backgroundColor: c.controlTrack,
                      borderRadius: t.radius.controlBorderRadius,
                      semanticsLabel: '播放进度',
                    ),
                  ],
                  if (position != null || status != null) ...[
                    SizedBox(height: sp.sm),
                    Wrap(
                      spacing: sp.sm,
                      alignment: WrapAlignment.spaceBetween,
                      children: [
                        if (status != null)
                          Text(
                            status,
                            style: t.typography.label.copyWith(
                              color: c.contentSecondary,
                            ),
                          ),
                        if (position != null)
                          Text(
                            [
                              _time(position),
                              if (duration != null) _time(duration),
                            ].join(' / '),
                            style: t.typography.mono.copyWith(
                              color: c.contentSecondary,
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  String _time(int milliseconds) {
    final seconds = milliseconds ~/ 1000;
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }
}
