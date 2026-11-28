import 'package:flutter/foundation.dart' show compute;
import 'package:material_ui/material_ui.dart';
import 'package:ox_chat/ox_chat.dart';

import '../design_tokens/ox_theme_scope.dart';
import 'ox_segmented_control.dart';
import 'ox_skeleton.dart';
import 'ox_text_passage.dart';

enum _ComparisonView { changes, previous, incoming }

typedef _TextDelta = ({String? diff, int offset, String? lineEndings});

String _lineEndings(String text) {
  final types = <String>{};
  for (final match in RegExp(r'\r\n?|\n').allMatches(text)) {
    types.add(switch (match[0]) {
      '\r\n' => 'CRLF',
      '\r' => 'CR',
      _ => 'LF',
    });
    if (types.length == 3) break;
  }
  if (types.isEmpty) return '无换行';
  return (types.toList()..sort()).join(' / ');
}

_TextDelta _compareText(({String before, String after}) texts) {
  final diff = oxUnifiedTextDiff(texts.before, texts.after);
  var first = 0;
  while (first < texts.before.length &&
      first < texts.after.length &&
      texts.before.codeUnitAt(first) == texts.after.codeUnitAt(first)) {
    first++;
  }
  final before = _lineEndings(texts.before), after = _lineEndings(texts.after);
  final wide =
      diff != null &&
      diff.split('\n').any((line) => line.length > OxTextPassage.pageLength);
  return (
    diff: wide ? null : diff,
    offset: first,
    lineEndings: before == after ? null : '换行  $before → $after',
  );
}

class OxDocumentComparison extends StatefulWidget {
  const OxDocumentComparison({
    super.key,
    this.beforeLabel = '本机原文',
    this.afterLabel = '导入原文',
    required this.section,
    required this.before,
    required this.after,
  });
  final String section, before, after, beforeLabel, afterLabel;

  @override
  State<OxDocumentComparison> createState() => _OxDocumentComparisonState();
}

class _OxDocumentComparisonState extends State<OxDocumentComparison> {
  late Future<_TextDelta> _comparison;
  _ComparisonView? _selected;

  @override
  void initState() {
    super.initState();
    _compare();
  }

  @override
  void didUpdateWidget(OxDocumentComparison oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.before != oldWidget.before || widget.after != oldWidget.after) {
      _selected = null;
      _compare();
    }
  }

  void _compare() {
    final texts = (before: widget.before, after: widget.after);
    _comparison = texts.before.length + texts.after.length > 65536
        ? compute(_compareText, texts)
        : Future.value(_compareText(texts));
  }

  @override
  Widget build(BuildContext context) {
    final t = OxThemeScope.of(context);
    return FutureBuilder(
      key: ObjectKey(_comparison),
      future: _comparison,
      builder: (context, snap) {
        if (snap.hasError) return const Text('无法读取文件差异，请重新打开。');
        final result = snap.data;
        if (result == null) {
          return const OxLoadingTrack(label: '正在对照');
        }
        final diff = result.diff;
        final hasDiff = diff != null && diff.isNotEmpty;
        final mode =
            _selected ??
            (hasDiff
                ? _ComparisonView.changes
                : widget.after.isEmpty
                ? _ComparisonView.previous
                : _ComparisonView.incoming);
        final old = mode == _ComparisonView.previous;
        final text = old ? widget.before : widget.after;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OxSegmentedControl<_ComparisonView>(
              items: [
                if (hasDiff)
                  const OxSegmentItem(
                    value: _ComparisonView.changes,
                    label: '差异',
                  ),
                OxSegmentItem(
                  value: _ComparisonView.previous,
                  label: widget.beforeLabel,
                ),
                OxSegmentItem(
                  value: _ComparisonView.incoming,
                  label: widget.afterLabel,
                ),
              ],
              selectedValue: mode,
              onChanged: (value) => setState(() => _selected = value),
            ),
            SizedBox(height: t.spacing.sm),
            if (result.lineEndings case final endings?)
              Text(endings, style: t.typography.bodyMuted),
            Flexible(
              child: mode == _ComparisonView.changes
                  ? SingleChildScrollView(
                      child: OxCodeDiffView.fromUnified(
                        diff!,
                        fileLabel: widget.section,
                        palette: OxCodeDiffPalette.resolve(
                          themeId: t.id,
                          brightness: t.brightness,
                        ),
                      ),
                    )
                  : text.isEmpty
                  ? Text('${old ? widget.beforeLabel : widget.afterLabel}为空')
                  : OxExcerptReader(
                      key: ValueKey(mode),
                      text: text,
                      style: t.typography.mono,
                      initialOffset: result.offset,
                      searchLabel:
                          '查找${old ? widget.beforeLabel : widget.afterLabel}',
                    ),
            ),
          ],
        );
      },
    );
  }
}
