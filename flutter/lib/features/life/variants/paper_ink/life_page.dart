import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/design_tokens/ox_tokens.dart';
import 'package:orionekox/features/life/life_state.dart';

class PaperInkLifePage extends StatefulWidget {
  const PaperInkLifePage({
    super.key,
    this.onOpenJournal,
    this.onOpenNotes,
  });

  final VoidCallback? onOpenJournal;
  final VoidCallback? onOpenNotes;

  @override
  State<PaperInkLifePage> createState() => _PaperInkLifePageState();
}

class _PaperInkLifePageState extends State<PaperInkLifePage> {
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
          body: SafeArea(
            child: Column(
              children: [
                _buildTopBar(t),
                Expanded(
                  child: ListView(
                    padding: EdgeInsets.all(sp.pageHorizontal),
                    children: [
                      _buildHeroRow(t),
                      SizedBox(height: sp.sectionGap),
                      _buildTodoSection(t),
                      SizedBox(height: sp.sectionGap),
                      _buildJournalSection(t),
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
        );
      },
    );
  }

  Widget _buildTopBar(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final ty = t.typography;

    return Container(
      height: sp.topBarHeight,
      padding: EdgeInsets.symmetric(horizontal: sp.pageHorizontal),
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '日常 · 纸墨版',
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
    );
  }

  Widget _buildHeroRow(OxThemeTokens t) {
    final sp = t.spacing;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 6,
          child: _buildWeatherCard(t),
        ),
        SizedBox(width: sp.sm),
        Expanded(
          flex: 4,
          child: _buildTogetherCard(t),
        ),
      ],
    );
  }

  Widget _buildWeatherCard(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final w = _controller.weather;

    return Container(
      height: 112,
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
              Icon(Icons.wb_sunny_outlined, size: 22, color: c.accent),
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
    );
  }

  Widget _buildTogetherCard(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;

    return Container(
      height: 112,
      padding: EdgeInsets.all(sp.cardPadding),
      decoration: BoxDecoration(
        color: c.surfaceElevated,
        borderRadius: t.radius.cardBorderRadius,
        border: Border.all(color: c.border),
      ),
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
                '天 · ${_controller.togetherSince}',
                style: t.typography.topBarSubtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTodoSection(OxThemeTokens t) {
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
                    hintText: '记一条新待办…',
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
                  onSubmitted: (value) {
                    _controller.addQuickTodo(value);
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
    final sp = t.spacing;

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: t.radius.chipBorderRadius,
        onTap: () => _controller.toggleTodo(item.id),
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: sp.xs + 2),
          child: Row(
            children: [
              Icon(
                item.done ? Icons.check_box : Icons.check_box_outline_blank,
                size: 18,
                color: item.done ? c.accent : c.inkMuted,
              ),
              SizedBox(width: sp.sm),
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
                SizedBox(width: sp.sm),
                Text(item.dueLabel!, style: t.typography.topBarSubtitle),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildJournalSection(OxThemeTokens t) {
    final c = t.colors;
    final sp = t.spacing;
    final j = _controller.journal;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onOpenJournal,
      child: Container(
        padding: EdgeInsets.all(sp.lg),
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
            child: Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(
                horizontal: sp.md,
                vertical: sp.sm + 2,
              ),
              decoration: BoxDecoration(
                color: c.surfaceSubtle,
                borderRadius: t.radius.chipBorderRadius,
                border: Border(
                  left: BorderSide(color: c.accent, width: 3),
                ),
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
        color: c.surface,
        borderRadius: t.radius.chipBorderRadius,
        border: Border.all(color: c.border),
      ),
      child: Row(
        children: [
          Icon(Icons.music_note, size: 16, color: c.inkMuted),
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
