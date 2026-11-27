import 'dart:typed_data';

final _lines = RegExp(r'[^\n]*\n|[^\n]+$');
enum _Edit { keep, remove, add }

/// 返回三个上下文行的 unified diff。原文相同返回空串，超出预览预算返回 null。
String? oxUnifiedTextDiff(String previous, String current) {
  if (previous == current) return '';
  if (previous.length > 65536 || current.length > 65536) return null;
  List<String> split(String s) => [for (final m in _lines.allMatches(s)) m[0]!];
  final a = split(previous), b = split(current);
  var start = 0, endA = a.length, endB = b.length;
  while (start < endA && start < endB && a[start] == b[start]) {
    start++;
  }
  while (endA > start && endB > start && a[endA - 1] == b[endB - 1]) {
    endA--;
    endB--;
  }

  final width = endB - start + 1;
  final cells = (endA - start + 1) * width;
  if (cells > 1024 * 1024) return null;
  final lengths = Uint16List(cells);
  for (var i = endA - 1; i >= start; i--) {
    final row = (i - start) * width;
    for (var j = endB - 1; j >= start; j--) {
      final at = row + j - start;
      final below = lengths[at + width], right = lengths[at + 1];
      lengths[at] = a[i] == b[j]
          ? lengths[at + width + 1] + 1
          : (below >= right ? below : right);
    }
  }

  // 头尾只保留可能进入变更区块的上下文。
  const context = 3;
  final offset = start > context ? start - context : 0;
  final edits = List.filled(start - offset, _Edit.keep, growable: true);
  var i = start, j = start, changes = 0;
  while (i < endA || j < endB) {
    final at = (i - start) * width + j - start;
    if (i < endA && j < endB && a[i] == b[j]) {
      edits.add(_Edit.keep);
      i++;
      j++;
      continue;
    }
    if (++changes > 384) return null;
    if (j == endB || (i < endA && lengths[at + width] >= lengths[at + 1])) {
      edits.add(_Edit.remove);
      i++;
    } else {
      edits.add(_Edit.add);
      j++;
    }
  }
  edits.addAll(List.filled((a.length - endA).clamp(0, context), _Edit.keep));

  final hunks = <({int first, int end})>[];
  for (var k = 0; k < edits.length; k++) {
    if (edits[k] == _Edit.keep) continue;
    final first = (k - context).clamp(0, edits.length);
    final end = (k + context + 1).clamp(0, edits.length);
    if (hunks.isNotEmpty && hunks.last.end >= first) {
      hunks.last = (first: hunks.last.first, end: end);
    } else {
      hunks.add((first: first, end: end));
    }
  }
  final out = StringBuffer();
  var pos = 0;
  i = j = offset;
  for (final h in hunks) {
    final skipped = h.first - pos;
    i += skipped;
    j += skipped;
    final oldStart = i, newStart = j;
    final body = StringBuffer();
    for (pos = h.first; pos < h.end; pos++) {
      final kind = edits[pos];
      final line = kind == _Edit.add ? b[j] : a[i];
      if (kind != _Edit.add) i++;
      if (kind != _Edit.remove) j++;
      body.write(switch (kind) {
        _Edit.keep => ' ',
        _Edit.remove => '-',
        _Edit.add => '+',
      });
      body.write(line);
      if (!line.endsWith('\n')) body.write('\n\\ No newline at end of file\n');
    }
    final left = oldStart + (i > oldStart ? 1 : 0);
    final right = newStart + (j > newStart ? 1 : 0);
    out.writeln('@@ -$left,${i - oldStart} +$right,${j - newStart} @@');
    out.write(body);
  }
  return out.toString();
}
