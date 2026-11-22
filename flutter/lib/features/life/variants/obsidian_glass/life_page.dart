import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/features/life/life_state.dart';
import 'package:ox_glass/ox_glass.dart';

class ObsidianGlassLifePage extends StatefulWidget {
  const ObsidianGlassLifePage({
    super.key,
    this.onOpenJournal,
    this.onOpenNotes,
  });

  final VoidCallback? onOpenJournal;
  final VoidCallback? onOpenNotes;

  @override
  State<ObsidianGlassLifePage> createState() => _ObsidianGlassLifePageState();
}

class _ObsidianGlassLifePageState extends State<ObsidianGlassLifePage> {
  final LifeController _controller = LifeController();
  final TextEditingController _quickTodoController = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    _quickTodoController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final c = t.colors;
    final sp = t.spacing;

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        return Scaffold(
          backgroundColor: c.canvas,
          body: Stack(
            children: [
              Positioned(
                top: -100,
                right: -70,
                child: IgnorePointer(
                  child: Container(
                    width: 320,
                    height: 320,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: <Color>[
                          c.accent.withValues(alpha: 0.22),
                          c.accent.withValues(alpha: 0.06),
                          const Color(0x00000000),
                        ],
                        stops: const <double>[0.0, 0.52, 1.0],
                      ),
                    ),
                  ),
                ),
              ),
              SafeArea(
                child: Column(
                  children: [
                    _buildTopBar(t),
                    Expanded(
                      child: ListView(
                        padding: EdgeInsets.all(sp.pageHorizontal),
                        children: [
                          _buildHeroRow(t),
                          SizedBox(height: sp.sectionGap),
                          _buildTodoGlass(t),
                          SizedBox(height: sp.sectionGap),
                          _buildJournalGlass(t),
                          SizedBox(height: sp.sectionGap),
                          _buildNotesSection(t),
                          SizedBox(height: sp.sectionGap),
                          _buildListeningStrip(t),
                          SizedBox(height: sp.lg),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTopBar(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final ty = t.typography;

    return OxGlassSurface(
      blurSigma: t.glass.blurSigma,
      saturation: t.glass.saturation,
      borderRadius: BorderRadius.zero,
      tintColor: c.glassTint,
      fallbackColor: c.glassFallback,
      borderColor: c.glassBorder,
      borderWidth: t.glass.borderWidth,
      innerHighlightColor: c.glassHighlight,
      tier: OxGlassBlurTier.live,
      padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
      child: SizedBox(
        height: sp.topBarHeight,
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '日常 · 深色玻璃',
                    style: ty.topBarTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    _controller.journal.dateLabel,
                    style: ty.topBarSubtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            SizedBox(width: sp.sm),
            Text(
              _controller.weather.city,
              style: ty.topBarSubtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroRow(OxThemeTokens t) {
    final sp = t.spacing;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 6,
          child: _buildWeatherGlass(t),
        ),
        SizedBox(width: sp.sm),
        Expanded(
          flex: 4,
          child: _buildTogetherGlass(t),
        ),
      ],
    );
  }

  Widget _buildWeatherGlass(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final w = _controller.weather;

    return OxGlassSurface(
      blurSigma: t.glass.blurSigma,
      saturation: t.glass.saturation,
      borderRadius: t.radius.cardBorderRadius,
      tintColor: c.glassTint,
      fallbackColor: c.glassFallback,
      borderColor: c.glassBorder,
      borderWidth: t.glass.borderWidth,
      innerHighlightColor: c.glassHighlight,
      tier: OxGlassBlurTier.live,
      padding: EdgeInsets.all(sp.cardPadding),
      child: SizedBox(
        height: 84,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(Icons.nights_stay_outlined, size: 20, color: c.accent),
                SizedBox(width: sp.xs),
                Expanded(
                  child: Text(
                    w.condition,
                    style: t.typography.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text('${w.tempC}°', style: t.typography.display),
                SizedBox(width: sp.sm),
                Expanded(
                  child: Text(
                    '${w.lowC}° / ${w.highC}°',
                    style: t.typography.bodyMuted,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTogetherGlass(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;

    return OxGlassSurface(
      blurSigma: t.glass.blurSigma,
      saturation: t.glass.saturation,
      borderRadius: t.radius.cardBorderRadius,
      tintColor: c.glassTint,
      fallbackColor: c.glassFallback,
      borderColor: c.glassBorder,
      borderWidth: t.glass.borderWidth,
      innerHighlightColor: c.glassHighlight,
      tier: OxGlassBlurTier.staticBlur,
      padding: EdgeInsets.all(sp.cardPadding),
      child: SizedBox(
        height: 84,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '在一起',
              style: t.typography.label.copyWith(color: c.inkMuted),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${_controller.togetherDays}',
                  style: t.typography.display.copyWith(color: c.accent),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '天',
                  style: t.typography.topBarSubtitle,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTodoGlass(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final todos = _controller.todos;

    return OxGlassSurface(
      blurSigma: t.glass.blurSigma,
      saturation: t.glass.saturation,
      borderRadius: t.radius.cardBorderRadius,
      tintColor: c.glassTint,
      fallbackColor: c.glassFallback,
      borderColor: c.glassBorder,
      borderWidth: t.glass.borderWidth,
      innerHighlightColor: c.glassHighlight,
      tier: OxGlassBlurTier.staticBlur,
      padding: EdgeInsets.all(sp.cardPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('待办事项', style: t.typography.sectionTitle),
              ),
              Text(
                '${_controller.completedTodoCount}/${todos.length}',
                style: t.typography.label.copyWith(color: c.accent),
              ),
            ],
          ),
          SizedBox(height: sp.sm),
          ...todos.map((item) => _buildTodoRow(t, item)),
          SizedBox(height: sp.sm),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _quickTodoController,
                  style: t.typography.body,
                  decoration: InputDecoration(
                    hintText: '添加待办…',
                    hintStyle: t.typography.bodyMuted,
                    isDense: true,
                    filled: true,
                    fillColor: c.surfaceSubtle,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: sp.md,
                      vertical: sp.sm,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: t.radius.controlBorderRadius,
                      borderSide: BorderSide.none,
                    ),
                  ),
                  onSubmitted: (v) {
                    _controller.addQuickTodo(v);
                    _quickTodoController.clear();
                  },
                ),
              ),
              SizedBox(width: sp.sm),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  _controller.addQuickTodo(_quickTodoController.text);
                  _quickTodoController.clear();
                },
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: sp.md,
                    vertical: sp.sm + 2,
                  ),
                  decoration: BoxDecoration(
                    color: c.accent,
                    borderRadius: t.radius.controlBorderRadius,
                  ),
                  child: Text(
                    '添加',
                    style: t.typography.label.copyWith(color: c.accentOn),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTodoRow(OxThemeTokens t, LifeTodoItem item) {
    final c = t.colors;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: t.radius.chipBorderRadius,
        onTap: () => _controller.toggleTodo(item.id),
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: t.spacing.xs + 2),
          child: Row(
            children: [
              Icon(
                item.done ? Icons.check_circle : Icons.radio_button_unchecked,
                size: 18,
                color: item.done ? c.accent : c.inkMuted,
              ),
              SizedBox(width: t.spacing.sm),
              Expanded(
                child: Text(
                  item.title,
                  style: t.typography.body.copyWith(
                    color: item.done ? c.inkMuted : c.inkPrimary,
                    decoration:
                        item.done ? TextDecoration.lineThrough : TextDecoration.none,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (item.dueLabel != null) ...[
                SizedBox(width: t.spacing.sm),
                Text(item.dueLabel!, style: t.typography.topBarSubtitle),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildJournalGlass(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final j = _controller.journal;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onOpenJournal,
      child: OxGlassSurface(
        blurSigma: t.glass.blurSigma,
        saturation: t.glass.saturation,
        borderRadius: t.radius.cardBorderRadius,
        tintColor: c.glassTint,
        fallbackColor: c.glassFallback,
        borderColor: c.borderStrong,
        borderWidth: t.glass.borderWidth,
        innerHighlightColor: c.glassHighlight,
        tier: OxGlassBlurTier.live,
        padding: EdgeInsets.all(sp.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '日记 · ${j.dateLabel}',
                    style: t.typography.label.copyWith(color: c.accent),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text('续写 →', style: t.typography.label),
              ],
            ),
            SizedBox(height: sp.sm),
            Text(j.title, style: t.typography.cardTitle),
            SizedBox(height: sp.sm),
            Text(
              j.body,
              style: t.typography.body,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNotesSection(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('随手便签', style: t.typography.sectionTitle),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onOpenNotes,
              child: Text(
                '全部',
                style: t.typography.label.copyWith(color: c.inkMuted),
              ),
            ),
          ],
        ),
        SizedBox(height: sp.sm),
        ..._controller.notes.map(
          (note) => Padding(
            padding: EdgeInsets.only(bottom: sp.sm),
            child: OxGlassSurface(
              blurSigma: t.glass.blurSigma,
              saturation: t.glass.saturation,
              borderRadius: t.radius.chipBorderRadius,
              tintColor: c.glassTint,
              fallbackColor: c.glassFallback,
              borderColor: c.glassBorder,
              borderWidth: t.glass.borderWidth,
              innerHighlightColor: c.glassHighlight,
              tier: OxGlassBlurTier.none,
              padding: EdgeInsets.symmetric(
                horizontal: sp.md,
                vertical: sp.sm + 2,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(note.text, style: t.typography.bodyMuted),
                  ),
                  SizedBox(width: sp.sm),
                  Text(note.tag, style: t.typography.topBarSubtitle),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildListeningStrip(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final track = _controller.listening;

    return Container(
      padding: EdgeInsets.symmetric(horizontal: sp.md, vertical: sp.sm + 2),
      decoration: BoxDecoration(
        color: c.surfaceSubtle,
        borderRadius: t.radius.chipBorderRadius,
        border: Border.all(color: c.border),
      ),
      child: Row(
        children: [
          Icon(Icons.graphic_eq, size: 16, color: c.inkMuted),
          SizedBox(width: sp.sm),
          Expanded(
            child: Text(
              '最近在听：${track.title} · ${track.artist}',
              style: t.typography.topBarSubtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          SizedBox(width: sp.sm),
          Text(
            track.isPlaying ? '播放中' : '已暂停',
            style: t.typography.topBarSubtitle.copyWith(color: c.accent),
          ),
        ],
      ),
    );
  }
}
