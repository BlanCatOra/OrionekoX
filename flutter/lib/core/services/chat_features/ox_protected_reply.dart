import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:ox_chat/ox_markdown_syntax.dart';

typedef _Span = ({int start, int end, bool block});
typedef _Line = ({int start, int end, String text});

final _list = RegExp(r'^ {0,3}(?:[-+*]|[0-9]{1,9}[.)])[ \t]+');
final _quote = RegExp(r'^ {0,3}>');
final _heading = RegExp(r'^ {0,3}#{1,6}[ \t]+');
final _rule = RegExp(r'^ {0,3}([-*_])(?:[ \t]*\1){2,}[ \t]*$');
final _tableSeparator = RegExp(r'^:?-+:?$');
final _pipe = RegExp(r'\\.|\|');
final _mail = RegExp(r'[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}');
final _mailChar = RegExp(r'[a-zA-Z0-9._%+-]');
final _mention = RegExp(r'@[\p{L}\p{N}_-]+', unicode: true);
final _url = RegExp(r'''https?://[^\s<>"，。！？；、」』）》】]+''', caseSensitive: false);
final _autolink = RegExp(
  r'<(?:https?://[^\s<>]+|[^\s<>@]+@[^\s<>@]+)>',
  caseSensitive: false,
);
final _space = RegExp(r'\s');
final _han = RegExp(r'\p{Script=Han}', unicode: true);
final _abbrev = RegExp(
  r'(?:e\.g|i\.e|mr|mrs|dr|prof|vs)\.$',
  caseSensitive: false,
);
final _emotion = RegExp(
  r'！！|？？|！？|？！|……|~|～|——|\.\.\.|谢谢|抱歉|对不起|麻烦|辛苦|感谢|担心|着急|难受|不舒服|累|烦|太好了|终于|竟然|居然|没想到|等我|稍等|马上|尽快',
);

bool _indent(String s) => s.startsWith('    ') || s.startsWith('\t');
bool _startsBlock(String s) =>
    OxMarkdownFence.open(s) != null ||
    OxMarkdownPlanAskBlock.starts(s) ||
    _list.hasMatch(s) ||
    _quote.hasMatch(s) ||
    _heading.hasMatch(s) ||
    _rule.hasMatch(s) ||
    _indent(s) ||
    s.trimLeft().startsWith(r'$$') ||
    s.trimLeft().startsWith(r'\[');

List<String> _cells(String line) {
  final cells = <String>[];
  var from = 0;
  for (final mark in _pipe.allMatches(line)) {
    if (mark[0] != '|') continue;
    cells.add(line.substring(from, mark.start).trim());
    from = mark.end;
  }
  cells.add(line.substring(from).trim());
  if (cells.length > 1 && cells.first.isEmpty) cells.removeAt(0);
  if (cells.length > 1 && cells.last.isEmpty) cells.removeLast();
  return cells;
}

int _blockEnd(List<_Line> lines, int at) {
  final first = lines[at].text;
  final fence = OxMarkdownFence.open(first);
  if (fence != null) {
    var i = at + 1;
    while (i < lines.length) {
      if (fence.closes(lines[i++].text)) break;
    }
    return i;
  }
  if (first.trimLeft().startsWith('<')) {
    final plan = OxMarkdownPlanBlock.at(at, lines.length, (i) => lines[i].text);
    if (plan != null) return plan.nextLine;
    final questions = OxMarkdownPlanAskBlock.at(at, lines.length, (i) => lines[i].text);
    if (questions != null) return questions.nextLine;
  }
  var end = at + 1;
  if (_indent(first) && first.trim().isNotEmpty) {
    while (end < lines.length &&
        (_indent(lines[end].text) || lines[end].text.trim().isEmpty)) {
      end++;
    }
    return end;
  }
  if (end < lines.length &&
      (first.contains('|') || lines[end].text.contains('|'))) {
    final sep = _cells(lines[end].text);
    if (sep.every(_tableSeparator.hasMatch) &&
        sep.length == _cells(first).length &&
        [
          first,
          lines[end].text,
        ].any((row) => _pipe.allMatches(row).any((m) => m[0] == '|'))) {
      end++;
      while (end < lines.length &&
          lines[end].text.trim().isNotEmpty &&
          !_startsBlock(lines[end].text)) {
        end++;
      }
      return end;
    }
  }
  if (_quote.hasMatch(first)) {
    while (end < lines.length && _quote.hasMatch(lines[end].text)) {
      end++;
    }
    return end;
  }
  if (_list.hasMatch(first)) {
    while (end < lines.length) {
      final next = lines[end].text;
      if (OxMarkdownPlanAskBlock.starts(next)) break;
      if (!_list.hasMatch(next) &&
          !next.startsWith('  ') &&
          !next.startsWith('\t') &&
          next.trim().isNotEmpty) {
        break;
      }
      end++;
    }
    return end;
  }
  return at;
}

/// 所有位置都指向原文。成对标记按起点缓存，未闭合的链接也只扫描一次。
class _MarkdownRanges {
  _MarkdownRanges(this.text);
  final String text;
  late final _syntax = OxMarkdownInlineSyntax(text);
  int _lastUnclosedDollar = -1;

  bool _escaped(int at) {
    var i = at - 1;
    while (i >= 0 && text[i] == r'\') {
      i--;
    }
    return (at - i - 1).isOdd;
  }

  int _inline(int i) {
    final c = text[i], n = text.length;
    if (c == '*' || c == '~') return _syntax.emphasisEnd(i);
    if (c == '`') {
      final next = _syntax.codeEnd(i);
      return next < 0 ? n : next;
    }
    if (c == r'\' && (text.startsWith(r'\(', i) || text.startsWith(r'\[', i))) {
      final closer = text[i + 1] == '[' ? r'\]' : r'\)';
      var at = i + 2;
      while ((at = text.indexOf(closer, at)) >= 0) {
        if (!_escaped(at)) return at + 2;
        at += 2;
      }
      return n;
    }
    if (c == r'$') {
      final display = text.startsWith(r'$$', i);
      if (!display &&
          (i + 1 == n ||
              _space.hasMatch(text[i + 1]) ||
              _lastUnclosedDollar >= 0 && i > _lastUnclosedDollar)) {
        return -1;
      }
      final mark = display ? r'$$' : r'$';
      var at = i + mark.length;
      while ((at = text.indexOf(mark, at)) >= 0) {
        if (!_escaped(at) &&
            (display || at > i + 1 && !_space.hasMatch(text[at - 1]))) {
          return at + mark.length;
        }
        at += mark.length;
      }
      if (display) return n;
      _lastUnclosedDollar = i;
    }
    if (c == '[' || c == '!' && text.startsWith('![', i)) {
      final end = _syntax.labelEnd(c == '!' ? i + 1 : i);
      if (end > 0 && end < n) {
        if (text[end] == '(') {
          final dest = _syntax.destinationEnd(end);
          return dest < 0 ? n : dest;
        }
        if (text[end] == '[') {
          final ref = _syntax.labelEnd(end);
          if (ref > 0) return ref;
        }
      }
      return end;
    }
    if (c == '<') return _autolink.matchAsPrefix(text, i)?.end ?? -1;
    if (c == 'h' || c == 'H') {
      final match = _url.matchAsPrefix(text, i);
      if (match != null) {
        var end = match.end;
        while (end > i && '.,;:!?'.contains(text[end - 1])) {
          end--;
        }
        for (final (open, close) in [('(', ')'), ('[', ']'), ('{', '}')]) {
          if (end == i || text[end - 1] != close) continue;
          final current = text.substring(i, end);
          var surplus =
              close.allMatches(current).length -
              open.allMatches(current).length;
          while (surplus > 0 && text[end - 1] == close) {
            end--;
            surplus--;
          }
        }
        return end;
      }
    }
    if (c == '@') return _mention.matchAsPrefix(text, i)?.end ?? -1;
    if ((i == 0 || !_mailChar.hasMatch(text[i - 1])) && _mailChar.hasMatch(c)) {
      return _mail.matchAsPrefix(text, i)?.end ?? -1;
    }
    return -1;
  }

  List<_Span> scan() {
    final lines = <_Line>[];
    var start = 0;
    for (final end in RegExp(r'\r\n?|\n').allMatches(text)) {
      lines.add((
        start: start,
        end: end.end,
        text: text.substring(start, end.start),
      ));
      start = end.end;
    }
    if (start < text.length) {
      lines.add((start: start, end: text.length, text: text.substring(start)));
    }
    final spans = <_Span>[];
    var line = 0, i = 0, slashes = 0;
    while (i < text.length) {
      while (line < lines.length && lines[line].start < i) {
        line++;
      }
      if (line < lines.length && lines[line].start == i) {
        final end = _blockEnd(lines, line);
        final heading = _heading.hasMatch(lines[line].text);
        if (end > line || heading) {
          final last = end > line ? end - 1 : line;
          final next = lines[last].end;
          spans.add((start: i, end: next, block: !heading));
          i = next;
          line = last + 1;
          slashes = 0;
          continue;
        }
      }
      final end = slashes.isOdd ? -1 : _inline(i);
      if (end > i) {
        spans.add((
          start: i,
          end: end,
          block: text.startsWith(r'$$', i) || text.startsWith(r'\[', i),
        ));
        i = end;
        slashes = 0;
      } else {
        slashes = text[i] == r'\' ? slashes + 1 : 0;
        i++;
      }
    }
    return spans;
  }
}

/// 旧的展示计划可能在强调内部断句。为每个气泡补齐自己的格式标记，
/// 保留原来的到期时刻、分段原文和消息复制内容。
List<String> formatScheduledReplyParts(List<String> parts) {
  final markers = RegExp(r'[*~]');
  if (parts.where(markers.hasMatch).take(2).length < 2) return parts;
  final text = parts.join();
  final formatted = List.of(parts);
  var index = parts.length - 1;
  var end = text.length;
  // 从末端修补，同一个气泡中的其他原文位置仍然有效。
  for (final span in _MarkdownRanges(text).scan().reversed) {
    if (span.block || !markers.hasMatch(text[span.start])) continue;
    while (index > 0 && end - parts[index].length >= span.end) {
      end -= parts[index--].length;
    }
    if (end - parts[index].length <= span.start) continue;
    final width =
        text.startsWith('**', span.start) || text.startsWith('~~', span.start)
        ? 2
        : 1;
    final mark = text.substring(span.start, span.start + width);
    var right = end;
    for (var i = index; right > span.start; i--) {
      final left = right - parts[i].length;
      final first = span.start.clamp(left, right);
      final last = span.end.clamp(left, right);
      final content = text.substring(
        (span.start + width).clamp(first, last),
        (span.end - width).clamp(first, last),
      );
      formatted[i] = formatted[i].replaceRange(
        first - left,
        last - left,
        content.isEmpty ? '' : '$mark$content$mark',
      );
      right = left;
    }
  }
  return formatted;
}

bool _sentence(String s, int i, int limit) {
  final c = s[i];
  if ('。！？!?…'.contains(c)) return true;
  if (c != '.') return false;
  if (i + 1 < limit && s[i + 1] == '.') return i + 2 < limit && s[i + 2] == '.';
  if (i + 1 < limit &&
      !_space.hasMatch(s[i + 1]) &&
      !_closers.contains(s[i + 1])) {
    return false;
  }
  return !_abbrev.hasMatch(s.substring(i >= 5 ? i - 5 : 0, i + 1));
}

const _closers = '\'"”’」』）)]】》';

String _legacyPlain(String s, {required bool first, required bool last}) {
  var normalized = s.replaceAll(RegExp('[。，、,]'), ' ');
  if (!_emotion.hasMatch(s)) {
    normalized = normalized.replaceFirst(RegExp(r'[！!]+\s*$'), '');
  }
  normalized = normalized.replaceAll(RegExp(r'\s+'), ' ');
  if (first) normalized = normalized.trimLeft();
  return last ? normalized.trimRight() : normalized;
}

({List<String> parts, bool hasBlocks}) splitProtectedReply(
  String text, {
  required bool short,
  required bool preserve,
}) {
  final spans = _MarkdownRanges(text).scan();
  final slices = <({int start, int end})>[];
  var start = 0;
  void emit(int end) {
    if (end == start) return;
    if (text.substring(start, end).trim().isEmpty && slices.isNotEmpty) {
      slices.last = (start: slices.last.start, end: end);
    } else {
      slices.add((start: start, end: end));
    }
    start = end;
  }

  // 在一个普通片段内逐个扩展字形前进，避免截断 emoji、组合重音或变体选择符。
  void plain(int from, int limit) {
    if (from >= limit) return;
    final clusters = text.substring(from, limit).characters.iterator;
    var i = from;
    var has = clusters.moveNext();
    while (has) {
      final cluster = clusters.current;
      var end = i + cluster.length;
      final sentence = _sentence(text, i, limit);
      final newline = cluster.startsWith('\n') || cluster.startsWith('\r');
      final long = short && end - start >= 15;
      has = clusters.moveNext();
      final spaceOrComma =
          _space.hasMatch(cluster) || ',，、;；'.contains(cluster);
      if (sentence || newline || long && spaceOrComma) {
        if (sentence) {
          while (has && '。！？!?….'.contains(clusters.current[0])) {
            end += clusters.current.length;
            has = clusters.moveNext();
          }
          while (has && _closers.contains(clusters.current[0])) {
            end += clusters.current.length;
            has = clusters.moveNext();
          }
        }
        while (has && _space.hasMatch(clusters.current[0])) {
          end += clusters.current.length;
          has = clusters.moveNext();
        }
        emit(end);
      } else if (long &&
          has &&
          _han.hasMatch(cluster) &&
          _han.hasMatch(clusters.current)) {
        emit(end);
      }
      i = end;
    }
  }

  var cursor = 0;
  for (final span in spans) {
    plain(cursor, span.start);
    if ((span.block || short && span.end - start > 15) &&
        text.substring(start, span.start).trim().isNotEmpty) {
      emit(span.start);
    }
    if (span.block) emit(span.end);
    cursor = span.end;
  }
  plain(cursor, text.length);
  emit(text.length);
  if (slices.length > 1 &&
      text.substring(slices.first.start, slices.first.end).trim().isEmpty) {
    final head = slices.removeAt(0);
    slices.first = (start: head.start, end: slices.first.end);
  }
  final result = <String>[];
  var spanIndex = 0;
  for (final slice in slices) {
    if (preserve || !short) {
      result.add(text.substring(slice.start, slice.end));
      continue;
    }
    final output = StringBuffer();
    var pos = slice.start;
    while (spanIndex < spans.length && spans[spanIndex].start < slice.end) {
      final span = spans[spanIndex++];
      output.write(
        _legacyPlain(
          text.substring(pos, span.start),
          first: pos == slice.start,
          last: false,
        ),
      );
      output.write(text.substring(span.start, span.end));
      pos = span.end;
    }
    output.write(
      _legacyPlain(
        text.substring(pos, slice.end),
        first: pos == slice.start,
        last: true,
      ),
    );
    if (output.isNotEmpty) result.add(output.toString());
  }
  return (parts: result, hasBlocks: spans.any((span) => span.block));
}
