import 'dart:async';

import 'package:flutter/foundation.dart' show compute, mapEquals;
import 'package:material_ui/material_ui.dart';
import 'package:orionekox/core/design_tokens/ox_theme_scope.dart';
import 'package:orionekox/core/services/chat_features/ox_search_text.dart';
import 'package:orionekox/core/services/memory/ox_memory_record.dart';
import 'package:orionekox/core/widgets/ox_widgets.dart';

import 'memory_labels.dart';

typedef _Line = ({int index, String text, String source});
typedef _Hit = ({int index, String excerpt, bool matchedBody});

String _source(OxMemoryRecord record, Map<String, String> titles) =>
    record.javaSource?.file ??
    (record.sourceSession.isEmpty
        ? ''
        : memorySourceLabel(record.sourceSession, titles));

List<_Hit> _find(({String query, List<_Line> rows}) input) {
  final pattern = OxSearchText.literal(input.query);
  final found = <_Hit>[];
  for (final row in input.rows) {
    final match = pattern.firstMatch(row.text);
    if (match == null && !pattern.hasMatch(row.source)) continue;
    if (match == null) {
      found.add((
        index: row.index,
        excerpt: OxSearchText.snippet(row.text),
        matchedBody: false,
      ));
    } else {
      final range = OxSearchText.window(
        row.text,
        match.start,
        match.end,
        before: 10,
      );
      found.add((
        index: row.index,
        excerpt:
            '${range.start == 0 ? '' : '…'}${row.text.substring(range.start, range.end)}${range.end == row.text.length ? '' : '…'}',
        matchedBody: true,
      ));
    }
  }
  return found;
}

class MemoryLibraryRows extends StatefulWidget {
  const MemoryLibraryRows({
    super.key,
    required this.records,
    required this.titles,
    required this.revision,
    required this.query,
    required this.layer,
    required this.limit,
    required this.layerLabel,
    required this.onEdit,
    required this.onShowMore,
    this.onSource,
    this.sourcesNeedingReview = const {},
  });
  final List<OxMemoryRecord> records;
  final Set<OxMemoryRecord> sourcesNeedingReview;
  final Map<String, String> titles;
  final int revision, limit;
  final String query, layer;
  final String Function(OxMemoryLayer) layerLabel;
  final ValueChanged<OxMemoryRecord> onEdit;
  final void Function(OxMemoryRecord, String)? onSource;
  final VoidCallback onShowMore;
  @override
  State<MemoryLibraryRows> createState() => _MemoryLibraryRowsState();
}

class _MemoryLibraryRowsState extends State<MemoryLibraryRows> {
  List<_Hit>? _hits;
  int _revision = 0;
  bool _running = false;
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void didUpdateWidget(covariant MemoryLibraryRows oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query != widget.query ||
        oldWidget.layer != widget.layer ||
        oldWidget.revision != widget.revision ||
        (widget.layer == memorySourceReviewFilter &&
            oldWidget.sourcesNeedingReview != widget.sourcesNeedingReview) ||
        !mapEquals(widget.titles, oldWidget.titles)) {
      _refresh();
    }
  }

  void _refresh() {
    _revision++;
    _hits = null;
    _debounce?.cancel();
    if (widget.query.isEmpty || _running) return;
    _debounce = Timer(const Duration(milliseconds: 110), _scan);
  }

  Future<void> _scan() async {
    _running = true;
    try {
      while (mounted && widget.query.isNotEmpty) {
        final version = _revision;
        final rows = <_Line>[];
        var size = 0;
        for (final (index, record) in widget.records.indexed) {
          final source = _source(record, widget.titles);
          rows.add((index: index, text: record.content, source: source));
          size += record.content.length + source.length;
        }
        final input = (query: widget.query, rows: rows);
        final hits = size >= OxTextMatches.backgroundThreshold
            ? await compute(_find, input)
            : _find(input);
        if (!mounted) return;
        if (_revision != version) continue;
        setState(() => _hits = hits);
        break;
      }
    } finally {
      _running = false;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context), query = widget.query;
    final hits = _hits;
    if (query.isNotEmpty && hits == null) {
      return const OxLoadingTrack(label: '正在筛选记忆');
    }
    final count = query.isEmpty ? widget.records.length : hits!.length;
    if (count == 0) {
      return OxCard(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Center(
            child: Text(
              query.isNotEmpty
                  ? '没有匹配的记忆'
                  : widget.layer == memorySourceReviewFilter
                  ? '暂无来源待核对的记忆'
                  : '当前分类暂无记忆条目',
              style: t.typography.bodyMuted,
            ),
          ),
        ),
      );
    }
    final shown = count < widget.limit ? count : widget.limit;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OxCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < shown; i++)
                _row(
                  context,
                  query.isEmpty
                      ? widget.records[i]
                      : widget.records[hits![i].index],
                  query.isEmpty ? null : hits![i],
                  i < shown - 1,
                ),
            ],
          ),
        ),
        if (shown < count)
          OxButton(
            label: '显示更多（$shown / $count）',
            tone: OxButtonTone.ghost,
            onPressed: widget.onShowMore,
          ),
      ],
    );
  }

  Widget _row(
    BuildContext context,
    OxMemoryRecord record,
    _Hit? hit,
    bool divider,
  ) {
    final source = _source(record, widget.titles);
    final open = widget.onSource;
    final reviewing = widget.layer == memorySourceReviewFilter;
    final matchQuery = hit?.matchedBody == true ? widget.query : '';
    final details = [
      if (widget.layer == 'all' || reviewing) widget.layerLabel(record.layer),
      if (widget.sourcesNeedingReview.contains(record)) memorySourceReviewLabel,
      if (record.isLongTerm && record.effectiveSection != OxMemorySection.general)
        record.effectiveSection.label,
      if (record.sourceDeleted)
        memorySourceDeletedLabel
      else if (record.recallPaused)
        memoryRecallPausedLabel,
      if (source.isNotEmpty) source,
      if (record.updatedAt.isNotEmpty)
        memoryDateLabel(context, record.updatedAt),
    ].join(' · ');
    return OxListTile(
      key: ValueKey((record.layer, record.id)),
      title: hit?.excerpt ?? OxSearchText.snippet(record.content),
      matchQuery: hit == null ? '' : widget.query,
      subtitle: details.isEmpty ? null : details,
      showDivider: divider,
      showChevron: open == null || reviewing,
      trailing: open == null || reviewing
          ? null
          : IconButton(
              tooltip: '查看来源',
              icon: const Icon(Icons.manage_search_rounded),
              onPressed: () => open(record, matchQuery),
            ),
      onTap: reviewing && open != null
          ? () => open(record, matchQuery)
          : () => widget.onEdit(record),
    );
  }
}
