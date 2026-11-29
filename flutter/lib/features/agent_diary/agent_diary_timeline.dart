part of 'agent_diary_page.dart';

class _DiaryCover extends StatelessWidget {
  const _DiaryCover({
    required this.title,
    required this.icon,
    this.description,
    this.action,
  });

  final String title;
  final IconData icon;
  final String? description;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return OxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: t.colors.surfaceMuted,
              borderRadius: t.radius.controlBorderRadius,
            ),
            child: SizedBox.square(
              dimension: 44,
              child: Icon(icon, color: t.colors.brandPrimary, size: 22),
            ),
          ),
          SizedBox(height: t.spacing.md),
          Text(title, style: t.typography.cardTitle),
          if (description case final text?) ...[
            SizedBox(height: t.spacing.xs),
            Text(text, style: t.typography.bodyMuted),
          ],
          if (action case final button?) ...[
            SizedBox(height: t.spacing.md),
            button,
          ],
        ],
      ),
    );
  }
}

SliverChildBuilderDelegate _diaryTimeline({
  required List<OxAgentDiaryEntry> entries,
  required int limit,
  required String? expandedEntryId,
  required bool busy,
  required String? error,
  required Future<void> Function(String id) onRemove,
  required VoidCallback onLoadMore,
}) {
  final count = entries.length > limit ? limit : entries.length;
  final hasMore = entries.length > count;
  final start = error == null ? 0 : 1;
  return SliverChildBuilderDelegate(
    (context, index) {
      final t = OxThemeScope.of(context);
      final i = index - start;
      if (i < 0) {
        return Padding(
          padding: EdgeInsets.only(bottom: t.spacing.sm),
          child: Semantics(
            liveRegion: true,
            child: Text(error!, style: t.typography.bodyMuted),
          ),
        );
      }
      if (i == count) {
        return Align(
          alignment: Alignment.centerLeft,
          child: OxButton(
            label: '加载更早的日记',
            tone: OxButtonTone.secondary,
            busy: busy,
            onPressed: onLoadMore,
          ),
        );
      }
      final entry = entries[i];
      final date = DateTime.fromMillisecondsSinceEpoch(entry.createdAtMs);
      return _DiaryTimelineEntry(
        key: ValueKey(entry.id),
        entry: entry,
        date: date,
        initiallyExpanded: entry.id == expandedEntryId,
        startsDay:
            i == 0 ||
            !DateUtils.isSameDay(
              date,
              DateTime.fromMillisecondsSinceEpoch(entries[i - 1].createdAtMs),
            ),
        busy: busy,
        onRemove: onRemove,
      );
    },
    childCount: start + count + (hasMore ? 1 : 0),
    findChildIndexCallback: (key) {
      if (key is! ValueKey<String>) return null;
      final i = entries.indexWhere((entry) => entry.id == key.value);
      return i < 0 || i >= count ? null : i + start;
    },
  );
}

class _DiaryTimelineEntry extends StatefulWidget {
  const _DiaryTimelineEntry({
    super.key,
    required this.entry,
    required this.date,
    required this.startsDay,
    required this.initiallyExpanded,
    required this.busy,
    required this.onRemove,
  });

  final OxAgentDiaryEntry entry;
  final DateTime date;
  final bool startsDay;
  final bool initiallyExpanded;
  final bool busy;
  final Future<void> Function(String id) onRemove;

  @override
  State<_DiaryTimelineEntry> createState() => _DiaryTimelineEntryState();
}

class _DiaryTimelineEntryState extends State<_DiaryTimelineEntry> {
  late bool _expanded = widget.initiallyExpanded;
  bool _confirming = false;

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final date = widget.date;
    final time = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(date),
      alwaysUse24HourFormat: true,
    );
    return Padding(
      padding: EdgeInsets.only(bottom: sp.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.startsDay)
            Padding(
              padding: EdgeInsets.only(bottom: sp.xs, top: sp.xs),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      '${date.year}年${date.month}月${date.day}日',
                      style: t.typography.label,
                    ),
                  ),
                  SizedBox(height: sp.xs),
                  Divider(height: 1, color: t.colors.borderSubtle),
                ],
              ),
            ),
          OxCard(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  button: true,
                  expanded: _expanded,
                  child: InkWell(
                    borderRadius: t.radius.cardBorderRadius,
                    onTap: () => setState(() {
                      _expanded = !_expanded;
                      _confirming = false;
                    }),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: sp.md,
                        vertical: sp.sm,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(time, style: t.typography.bodyMuted),
                                SizedBox(height: sp.xs),
                                Text(
                                  widget.entry.title.isEmpty
                                      ? '无标题'
                                      : widget.entry.title,
                                  style: t.typography.cardTitle,
                                  maxLines: _expanded ? null : 2,
                                  overflow: _expanded
                                      ? null
                                      : TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          SizedBox(width: sp.xs),
                          Icon(
                            _expanded
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            color: t.colors.contentSecondary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_expanded) _buildReading(context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReading(BuildContext context) {
    final t = OxThemeScope.of(context);
    final sp = t.spacing;
    final motion = OxMotionScope.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: motion.isReduced ? Duration.zero : motion.microDuration,
      curve: OxMotionSpec.standardCurve,
      builder: (_, opacity, child) => Opacity(opacity: opacity, child: child),
      child: Padding(
        padding: EdgeInsets.fromLTRB(sp.md, 0, sp.md, sp.sm),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Divider(height: sp.md, color: t.colors.borderSubtle),
            SelectionContainer.disabled(
              child: OxEditorialMarkdown(
                text: widget.entry.markdown,
                theme: buildOxReplyMarkdownTheme(t),
                canOpenLink: (_) => false,
                showCopyButton: false,
              ),
            ),
            SizedBox(height: sp.sm),
            if (_confirming) ...[
              Text('删除这条日记？', style: t.typography.body),
              SizedBox(height: sp.xs),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: sp.xs,
                runSpacing: sp.xs,
                children: [
                  OxButton(
                    label: '取消',
                    tone: OxButtonTone.secondary,
                    onPressed: () => setState(() => _confirming = false),
                  ),
                  OxButton(
                    label: '删除',
                    tone: OxButtonTone.danger,
                    busy: widget.busy,
                    onPressed: () async {
                      await widget.onRemove(widget.entry.id);
                      if (mounted) setState(() => _confirming = false);
                    },
                  ),
                ],
              ),
            ] else
              Align(
                alignment: Alignment.centerRight,
                child: OxIconButton(
                  icon: Icons.delete_outline_rounded,
                  semanticLabel: '删除日记',
                  tooltip: '删除日记',
                  onPressed: widget.busy
                      ? null
                      : () => setState(() => _confirming = true),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
