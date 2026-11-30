part of 'workspace_page.dart';

class _WorkspaceVideoFrameControls extends StatefulWidget {
  const _WorkspaceVideoFrameControls({
    required this.index,
    required this.file,
    required this.duration,
  });

  final OxWorkspaceVideoFrameIndex index;
  final OxWorkspaceFile file;
  final int duration;

  @override
  State<_WorkspaceVideoFrameControls> createState() =>
      _WorkspaceVideoFrameControlsState();
}

class _WorkspaceVideoFrameControlsState
    extends State<_WorkspaceVideoFrameControls> {
  late Future<OxWorkspaceVideoFrameProgress> _progress;
  late int _revision;

  @override
  void initState() {
    super.initState();
    final index = widget.index;
    _revision = index.revision;
    _progress = index.progress(widget.file);
    index.addListener(_changed);
    unawaited(
      index.loadModel().then((_) {
        if (mounted) setState(() {});
      }),
    );
  }

  void _changed() {
    if (!mounted) return;
    setState(() {
      if (widget.index.revision != _revision) {
        _revision = widget.index.revision;
        _progress = widget.index.progress(widget.file);
      }
    });
  }

  Future<void> _start() async {
    try {
      await widget.index.index(widget.file, widget.duration);
    } on FormatException catch (error) {
      if (mounted)
        OxToast.show(context, error.message, tone: OxToastTone.error);
    } on Exception {
      if (mounted)
        OxToast.show(context, '画面识别中断，请重试。', tone: OxToastTone.error);
    }
  }

  @override
  void dispose() {
    widget.index.removeListener(_changed);
    widget.index.pause(widget.file);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return FutureBuilder<OxWorkspaceVideoFrameProgress>(
      future: _progress,
      builder: (context, snapshot) {
        final state = snapshot.data ?? OxWorkspaceVideoFrameIndex.empty;
        final extra =
            widget.index.modelReady && state.visualMs < widget.duration;
        final busy = widget.index.indexing(widget.file);
        final pausing = widget.index.pausing(widget.file);
        final complete = state.textMs >= widget.duration && !extra;
        final processed = extra
            ? math.min(state.textMs, state.visualMs)
            : state.textMs;
        return Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: t.spacing.sm,
          runSpacing: t.spacing.xs,
          children: [
            if (!complete || busy)
              OxButton(
                label: pausing
                    ? '正在暂停'
                    : busy
                    ? '暂停画面识别'
                    : state.textMs >= widget.duration
                    ? '补充画面内容'
                    : processed > 0
                    ? '继续识别画面'
                    : '识别画面',
                icon: busy ? null : Icons.image_search_rounded,
                tone: OxButtonTone.secondary,
                size: OxButtonSize.compact,
                busy: pausing,
                onPressed: pausing
                    ? null
                    : busy
                    ? () => widget.index.pause(widget.file)
                    : _start,
              ),
            if (complete || busy || state.textMs > 0)
              Text(
                complete
                    ? '画面已索引'
                    : '画面索引 ${formatWorkspaceAudioTime(processed)} / '
                          '${formatWorkspaceAudioTime(widget.duration)}',
                style: t.typography.bodyMuted,
              ),
          ],
        );
      },
    );
  }
}
