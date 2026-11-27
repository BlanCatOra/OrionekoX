import 'dart:convert';

import 'package:material_ui/material_ui.dart' show StringCharacters;

typedef OxPromptPreview = ({String text, List<String> notes});

enum OxPromptSyntax { module, persona, roleCard }

class OxPromptBlock {
  const OxPromptBlock(this.text, this.notes);
  final String text;
  final List<String> notes;
  static final _tokens = RegExp(
    r'\\\{\\\{|\\\{\{|\{\{|`+|~{3,}|\{(?=\s*")|\[(?=\s*(?:[\[{"0-9-]|true\b|false\b|null\b))',
  );
  static final _braceTokens = RegExp(r'\{\{|\}\}|[\r\n]');
  static final _name = RegExp(r'^[\p{L}_][\p{L}\p{N}_-]*$', unicode: true);
  static const _optionalVariables = {'{{workspace_root}}', '{{memory_top}}'};

  static String _substitute(
    String source,
    Map<String, String> values,
    Set<String> missing, {
    required bool keepDate,
    required OxPromptSyntax syntax,
    void Function(String, int, int)? onSubstitution,
  }) {
    if (!source.contains('{{') && !source.contains(r'\{\{')) return source;
    final out = StringBuffer();
    var from = 0;
    var skipJsonUntil = 0;
    while (from < source.length) {
      final token = _tokens.allMatches(source, from).firstOrNull;
      if (token == null) break;
      out.write(source.substring(from, token.start));
      final marker = token[0]!;
      from = token.end;
      if (marker.startsWith('`') || marker.startsWith('~')) {
        final end = source.indexOf(marker, from);
        final next = end < 0
            ? (marker.length >= 3 ? source.length : from)
            : end + marker.length;
        out.write(source.substring(token.start, next));
        from = next;
        continue;
      }
      if (marker == '{' || marker == '[') {
        if (token.start >= skipJsonUntil) {
          final end = _structuredEnd(source, token.start);
          if (end > 0) {
            final example = source.substring(token.start, end);
            try {
              jsonDecode(example);
              out.write(example);
              from = end;
              continue;
            } on FormatException {
              // Markdown 链接标题也使用方括号，里面可包含变量或单独的 JSON 示例。
            }
          } else {
            skipJsonUntil = -end;
          }
        }
        out.write(marker);
        continue;
      }
      if (marker == r'\{\{') {
        final end = source.indexOf(r'\}\}', from);
        if (end < 0) {
          out.write(marker);
        } else {
          out.write('{{${source.substring(from, end)}}}');
          from = end + 4;
        }
        continue;
      }
      final start = from - 2;
      var depth = 1;
      var end = source.length;
      for (final brace in _braceTokens.allMatches(source, from)) {
        if (brace[0] == '{{') {
          depth++;
        } else if (brace[0] == '}}') {
          if (--depth == 0) {
            end = brace.end;
            break;
          }
        } else {
          end = brace.start;
          break;
        }
      }
      final raw = source.substring(start, end);
      if (marker.startsWith('\\') || depth != 0) {
        out.write(depth != 0 ? source.substring(token.start, end) : raw);
      } else {
        final name = raw.substring(2, raw.length - 2);
        final key = '{{$name}}';
        if (syntax == OxPromptSyntax.roleCard &&
            key != '{{char}}' &&
            key != '{{user}}') {
          out.write(raw);
        } else if (keepDate &&
            (key == '{{current_date}}' || key == '{{date}}')) {
          out.write(raw);
        } else if (values.containsKey(key)) {
          final start = out.length;
          out.write(values[key]);
          onSubstitution?.call(key, start, out.length);
        } else if (_optionalVariables.contains(key) ||
            (syntax == OxPromptSyntax.module && _name.hasMatch(name))) {
          missing.add(key);
        } else {
          out.write(raw);
        }
      }
      from = end;
    }
    out.write(source.substring(from));
    return out.toString();
  }

  // JSON 对象和数组中的字符串作为示例原文保留。负数记录已扫描到的位置。
  static int _structuredEnd(String text, int start) {
    final ends = <int>[];
    var quoted = false;
    for (var i = start; i < text.length; i++) {
      final c = text.codeUnitAt(i);
      if (quoted) {
        if (c == 92) {
          i++;
        } else if (c == 34) {
          quoted = false;
        }
      } else if (c == 34) {
        quoted = true;
      } else if (c == 123 || c == 91) {
        ends.add(c == 123 ? 125 : 93);
      } else if (c == 125 || c == 93) {
        if (ends.removeLast() != c) return -(i + 1);
        if (ends.isEmpty) return i + 1;
      }
    }
    return -text.length;
  }

  static int _units(int total, int rune) =>
      total + (rune >= 0x3400 && rune <= 0x9fff ? 4 : 1);
  static int estimateTokens(String text) =>
      (text.runes.fold<int>(0, _units) + 3) ~/ 4;

  static String limitText(String text, int budget) {
    final out = StringBuffer();
    var units = 0;
    for (final character in text.characters) {
      units += character.runes.fold<int>(0, _units);
      if (units > budget * 4) break;
      out.write(character);
    }
    return out.toString().trimRight();
  }

  static OxPromptBlock expand({
    required String title,
    required String source,
    required Map<String, String> values,
    int tokenBudget = 0,
    bool keepDate = false,
    OxPromptSyntax syntax = OxPromptSyntax.module,
    // 返回真正替换的变量和保留区间。负起点表示变量开头的空白已裁剪。
    void Function(String key, int start, int end)? onSubstitution,
  }) {
    final missing = <String>{};
    final substitutions = onSubstitution == null
        ? null
        : <(String, int, int)>[];
    final untrimmed = _substitute(
      source.trim(),
      values,
      missing,
      keepDate: keepDate,
      syntax: syntax,
      onSubstitution: substitutions == null
          ? null
          : (key, start, end) => substitutions.add((key, start, end)),
    );
    var body = untrimmed.trim();
    final notes = <String>[
      if (missing.isNotEmpty) '「$title」未提供 ${missing.join('、')}，已略去这些变量。',
    ];
    if (tokenBudget > 0) {
      final total = estimateTokens(body);
      if (total > tokenBudget) {
        body = limitText(body, tokenBudget);
        notes.add(
          '「$title」正文约 $total token，按 $tokenBudget 的预算保留了约 ${estimateTokens(body)} token。',
        );
      }
    }
    if (substitutions != null && substitutions.isNotEmpty) {
      final left = untrimmed.length - untrimmed.trimLeft().length;
      for (final (key, start, end) in substitutions) {
        final from = start - left;
        final to = (end - left).clamp(0, body.length);
        if (to > 0 && from < to) onSubstitution!(key, from, to);
      }
    }
    return OxPromptBlock(body, notes);
  }
}
