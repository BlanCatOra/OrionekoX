import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/features/life/life_state.dart';

class TerminalMonoLifePage extends StatefulWidget {
  const TerminalMonoLifePage({
    super.key,
    this.onOpenJournal,
    this.onOpenNotes,
  });

  final VoidCallback? onOpenJournal;
  final VoidCallback? onOpenNotes;

  @override
  State<TerminalMonoLifePage> createState() => _TerminalMonoLifePageState();
}

class _TerminalMonoLifePageState extends State<TerminalMonoLifePage> {
  final LifeController _controller = LifeController();
  final TextEditingController _todoInputController = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    _todoInputController.dispose();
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
          body: SafeArea(
            child: Column(
              children: [
                _buildTopBar(t),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.all(sp.pageHorizontal),
                    children: [
                      _buildTelemetryRow(t),
                      SizedBox(height: sp.sectionGap),
                      _buildTodoPanel(t),
                      SizedBox(height: sp.sectionGap),
                      _buildJournalPanel(t),
                      SizedBox(height: sp.sectionGap),
                      _buildNotesPanel(t),
                      SizedBox(height: sp.sectionGap),
                      _buildAudioFooter(t),
                      SizedBox(height: sp.lg),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTopBar(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final ty = t.typography;

    // 用最小高度而非固定高度，标题字号调大后不会撑破。
    return Container(
      constraints: BoxConstraints(minHeight: sp.topBarHeight),
      padding: EdgeInsets.symmetric(
        horizontal: sp.pageHorizontal,
        vertical: sp.xs,
      ),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.borderStrong)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'LIFE_TELEMETRY.LOG',
                  style: ty.topBarTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  '${_controller.weather.city} // ${_controller.journal.dateLabel}',
                  style: ty.topBarSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          SizedBox(width: sp.sm),
          Text(
            '[LIVE]',
            style: ty.label.copyWith(color: c.accent),
          ),
        ],
      ),
    );
  }

  Widget _buildTelemetryRow(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final w = _controller.weather;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 6,
          child: Container(
            constraints: const BoxConstraints(minHeight: 108),
            padding: EdgeInsets.all(sp.cardPadding),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: t.radius.cardBorderRadius,
              border: Border.all(color: c.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(Icons.thermostat, size: 18, color: c.accent),
                    SizedBox(width: sp.xs),
                    Expanded(
                      child: Text(
                        'WX: ${w.condition}',
                        style: t.typography.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                Text('${w.tempC}°C', style: t.typography.display),
                Text(
                  'RANGE ${w.lowC}°..${w.highC}°',
                  style: t.typography.topBarSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
        SizedBox(width: sp.sm),
        Expanded(
          flex: 4,
          child: Container(
            constraints: const BoxConstraints(minHeight: 108),
            padding: EdgeInsets.all(sp.cardPadding),
            decoration: BoxDecoration(
              color: c.surfaceElevated,
              borderRadius: t.radius.cardBorderRadius,
              border: Border.all(color: c.borderStrong),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('DAYS_TOGETHER', style: t.typography.topBarSubtitle),
                SizedBox(height: sp.xxs),
                Text(
                  '${_controller.togetherDays}d',
                  style: t.typography.display.copyWith(color: c.accent),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                SizedBox(height: sp.xxs),
                Text(
                  _controller.togetherSince,
                  style: t.typography.topBarSubtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTodoPanel(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final todos = _controller.todos;

    return Container(
      padding: EdgeInsets.all(sp.cardPadding),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: t.radius.cardBorderRadius,
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '[QUEUE] TASKS',
                  style: t.typography.sectionTitle.copyWith(color: c.accent),
                ),
              ),
              Text(
                '${_controller.completedTodoCount}/${todos.length}',
                style: t.typography.label,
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
                  controller: _todoInputController,
                  style: t.typography.mono,
                  decoration: InputDecoration(
                    hintText: '> add_task...',
                    hintStyle: t.typography.bodyMuted,
                    isDense: true,
                    filled: true,
                    fillColor: c.surfaceSubtle,
                    contentPadding: EdgeInsets.all(sp.sm + 2),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: t.radius.controlBorderRadius,
                      borderSide: BorderSide(color: c.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: t.radius.controlBorderRadius,
                      borderSide: BorderSide(color: c.accent),
                    ),
                  ),
                  onSubmitted: (v) {
                    _controller.addQuickTodo(v);
                    _todoInputController.clear();
                  },
                ),
              ),
              SizedBox(width: sp.sm),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  _controller.addQuickTodo(_todoInputController.text);
                  _todoInputController.clear();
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
                    'PUSH',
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
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _controller.toggleTodo(item.id),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: t.spacing.xs + 2),
        child: Row(
          children: [
            Text(
              item.done ? '[x]' : '[ ]',
              style: t.typography.mono.copyWith(
                color: item.done ? c.accent : c.inkMuted,
              ),
            ),
            SizedBox(width: t.spacing.sm),
            Expanded(
              child: Text(
                item.title,
                style: t.typography.mono.copyWith(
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
    );
  }

  Widget _buildJournalPanel(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final j = _controller.journal;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onOpenJournal,
      child: Container(
        padding: EdgeInsets.all(sp.cardPadding),
        decoration: BoxDecoration(
          color: c.surfaceElevated,
          borderRadius: t.radius.cardBorderRadius,
          border: Border.all(color: c.borderStrong),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '[JOURNAL] ${j.title}',
                    style: t.typography.cardTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text('OPEN >>', style: t.typography.label.copyWith(color: c.accent)),
              ],
            ),
            SizedBox(height: sp.sm),
            Text(
              j.body,
              style: t.typography.bodyMuted,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNotesPanel(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('[SCRATCHPAD]', style: t.typography.sectionTitle),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onOpenNotes,
              child: Text('ALL', style: t.typography.label),
            ),
          ],
        ),
        SizedBox(height: sp.sm),
        ..._controller.notes.map(
          (note) => Padding(
            padding: EdgeInsets.only(bottom: sp.xs + 2),
            child: Container(
              width: double.infinity,
              padding: EdgeInsets.all(sp.md),
              decoration: BoxDecoration(
                color: c.surfaceSubtle,
                borderRadius: t.radius.chipBorderRadius,
                border: Border.all(color: c.border),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('# ', style: t.typography.mono.copyWith(color: c.accent)),
                  Expanded(
                    child: Text(note.text, style: t.typography.bodyMuted),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAudioFooter(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final track = _controller.listening;

    return Container(
      padding: EdgeInsets.symmetric(horizontal: sp.md, vertical: sp.sm),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: t.radius.chipBorderRadius,
        border: Border.all(color: c.border),
      ),
      child: Row(
        children: [
          Text('AUDIO:', style: t.typography.topBarSubtitle),
          SizedBox(width: sp.sm),
          Expanded(
            child: Text(
              '${track.title} - ${track.artist}',
              style: t.typography.topBarSubtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          SizedBox(width: sp.sm),
          Text(
            track.isPlaying ? 'PLAY' : 'PAUSE',
            style: t.typography.topBarSubtitle.copyWith(color: c.accent),
          ),
        ],
      ),
    );
  }
}
