import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

part 'ox_granite_unicode.dart';

typedef _JsonReviver = Object? Function(Object? key, Object? value);

/// IBM Granite Embedding 97M Multilingual R2 的 ByteLevel BPE 分词器。
class OxGraniteTokenizer {
  OxGraniteTokenizer(String source)
    : this._((reviver) => jsonDecode(source, reviver: reviver));

  /// 分块读取 tokenizer.json，避免在内存中保留完整的 UTF-16 副本。
  OxGraniteTokenizer.fromFile(File file)
    : this._((reviver) {
        late Object? data;
        final sink = utf8.decoder
            .fuse(JsonDecoder(reviver))
            .startChunkedConversion(
              ChunkedConversionSink<Object?>.withCallback(
                (values) => data = values.single,
              ),
            );
        final input = file.openSync();
        try {
          final bytes = Uint8List(64 * 1024);
          while (true) {
            final length = input.readIntoSync(bytes);
            if (length == 0) break;
            sink.add(Uint8List.sublistView(bytes, 0, length));
          }
          sink.close();
        } finally {
          input.closeSync();
        }
        return data;
      });

  OxGraniteTokenizer._(Object? Function(_JsonReviver) decode) {
    Map<String, Object?>? vocabulary;
    var mergeCount = 0;
    // 解析到一对合并符号时即写入索引，避免保留全部合并字符串。
    final data = decode((key, value) {
      if (key == 'vocab' && value is Map<String, Object?>) {
        vocabulary = value;
      }
      if ((key, value) case (
        final int rank,
        [final String left, final String right],
      )) {
        final leftId = vocabulary?[left];
        final rightId = vocabulary?[right];
        final mergedId = vocabulary?['$left$right'];
        if (leftId is! int ||
            rightId is! int ||
            mergedId is! int ||
            rank != mergeCount ||
            !_merges.add(rank, leftId, rightId, mergedId)) {
          throw _invalidTokenizer;
        }
        mergeCount++;
        return null;
      }
      return value;
    });
    if (data
        case {
          'version': '1.0',
          'normalizer': null,
          'truncation': {
            'direction': 'Right',
            'max_length': modelMaxTokens,
            'strategy': 'LongestFirst',
            'stride': 0,
          },
          'padding': {'pad_id': paddingId},
          'pre_tokenizer': {
            'type': 'Sequence',
            'pretokenizers': [
              {
                'type': 'Split',
                'pattern': {'Regex': _graniteSplitPattern},
                'behavior': 'Isolated',
                'invert': false,
              },
              {
                'type': 'ByteLevel',
                'add_prefix_space': false,
                'use_regex': false,
              },
            ],
          },
          'post_processor': {
            'type': 'TemplateProcessing',
            'single': [
              {'SpecialToken': {'id': '<|startoftext|>', 'type_id': 0}},
              {'Sequence': {'id': 'A', 'type_id': 0}},
              {'SpecialToken': {'id': '<|return|>', 'type_id': 0}},
            ],
            'special_tokens': {
              '<|startoftext|>': {'ids': [startId]},
              '<|return|>': {'ids': [endId]},
            },
          },
          'model': {
            'type': 'BPE',
            'dropout': null,
            'unk_token': null,
            'continuing_subword_prefix': null,
            'end_of_word_suffix': null,
            'fuse_unk': false,
            'byte_fallback': false,
            'ignore_merges': true,
            'vocab': final Map<String, Object?> vocab,
            'merges': final List<Object?> merges,
          },
          'added_tokens': final List<Object?> added,
        }
        when merges.length == mergeCount && identical(vocab, vocabulary)) {
      _vocab = vocab;
      var longest = 0;
      for (final piece in vocab.keys) {
        if (piece.length > longest) longest = piece.length;
      }
      _longestPiece = longest;
      for (var byte = 0; byte < 256; byte++) {
        final id = vocab[String.fromCharCode(_graniteByteAlphabet[byte])];
        if (id != null && (id is! int || id < 0 || id >= _vocabSize)) {
          throw _invalidTokenizer;
        }
        _byteIds[byte] = (id as int?) ?? -1;
      }
      for (final entry in added) {
        if (entry
            case {
              'id': final int id,
              'content': final String content,
              'single_word': final bool singleWord,
              'lstrip': false,
              'rstrip': false,
              'normalized': false,
            }
            when id >= _vocabSize && id < 180000 && content.isNotEmpty) {
          _addedTokens[content] = (id: id, singleWord: singleWord);
        } else {
          throw _invalidTokenizer;
        }
      }
      if (_addedTokens['<|startoftext|>']?.id != startId ||
          _addedTokens['<|endoftext|>']?.id != paddingId ||
          _addedTokens['<|return|>']?.id != endId) {
        throw _invalidTokenizer;
      }
      _addedPattern = RegExp(_addedTokens.keys.map(RegExp.escape).join('|'));
    } else {
      throw _invalidTokenizer;
    }
  }

  static const modelMaxTokens = 32768;
  static const startId = 179934;
  static const paddingId = 179935;
  static const endId = 179938;
  static const _vocabSize = 179934;
  static const _invalidTokenizer = FormatException('Granite 分词器文件格式无效。');

  late final Map<String, Object?> _vocab;
  late final int _longestPiece;
  final _byteIds = Int32List(256);
  final _merges = _GraniteMerges();
  final _addedTokens = <String, ({int id, bool singleWord})>{};
  late final RegExp _addedPattern;

  /// 返回含起止标记的单序列，正文从右侧截断。
  List<int> encode(String text, {int maxTokens = modelMaxTokens}) {
    RangeError.checkValueInInterval(maxTokens, 2, modelMaxTokens, 'maxTokens');
    final ids = <int>[startId];
    final contentEnd = maxTokens - 1;
    if (ids.length == contentEnd) return ids..add(endId);

    var offset = 0;
    for (final match in _addedPattern.allMatches(text)) {
      final added = _addedTokens[match[0]]!;
      if (added.singleWord && _touchesWord(text, match.start, match.end)) {
        continue;
      }
      _appendSection(text, offset, match.start, ids, contentEnd);
      if (ids.length == contentEnd) return ids..add(endId);
      ids.add(added.id);
      if (ids.length == contentEnd) return ids..add(endId);
      offset = match.end;
    }
    _appendSection(text, offset, text.length, ids, contentEnd);
    return ids..add(endId);
  }

  void _appendSection(
    String text,
    int start,
    int end,
    List<int> output,
    int limit,
  ) {
    while (start < end && output.length < limit) {
      final pieceEnd = _pieceEnd(text, start, end);
      final bytes = utf8.encode(text.substring(start, pieceEnd));
      _appendPiece(bytes, output, limit);
      start = pieceEnd;
    }
  }

  void _appendPiece(Uint8List bytes, List<int> output, int limit) {
    final length = bytes.length;
    if (length <= _longestPiece) {
      final alphabetPiece = String.fromCharCodes(
        bytes.map((byte) => _graniteByteAlphabet[byte]),
      );
      final direct = _vocab[alphabetPiece] as int?;
      if (direct != null) {
        output.add(direct);
        return;
      }
    }

    final tokens = Uint32List(length);
    final previous = Int32List(length);
    final next = Int32List(length);
    final queue = _GraniteMergeQueue();
    var count = 0;
    for (final byte in bytes) {
      final id = _byteIds[byte];
      // 词表缺失的字节按 BPE 的无 unk_token 配置跳过。
      if (id < 0) continue;
      final i = count++;
      tokens[i] = id;
      previous[i] = i - 1;
      next[i] = i + 1;
      if (i != 0) {
        final rank = _merges.rank(tokens[i - 1], id);
        if (rank >= 0) queue.add(rank * length + i - 1);
      }
    }
    if (count == 0) return;
    next[count - 1] = -1;

    while (queue.isNotEmpty) {
      final pair = queue.removeFirst();
      final left = pair % length;
      final right = next[left];
      if (right < 0) continue;
      final rank = _merges.rank(tokens[left], tokens[right]);
      final replacement = _merges.replacement(pair ~/ length);
      // 按参考实现的合并结果检查候选项，兼容同一 token 的多个合并路径。
      if (rank < 0 || _merges.replacement(rank) != replacement) continue;
      tokens[left] = replacement;
      final after = next[right];
      next[left] = after;
      next[right] = -1;

      final before = previous[left];
      if (before >= 0) {
        final rank = _merges.rank(tokens[before], replacement);
        if (rank >= 0) queue.add(rank * length + before);
      }
      if (after >= 0) {
        previous[after] = left;
        final rank = _merges.rank(replacement, tokens[after]);
        if (rank >= 0) queue.add(rank * length + left);
      }
    }
    for (var i = 0; i >= 0 && output.length < limit; i = next[i]) {
      output.add(tokens[i]);
    }
  }
}

const _graniteSplitPattern =
    r"[^\r\n\p{L}\p{N}]?[\p{Lu}\p{Lt}\p{Lm}\p{Lo}\p{M}]*[\p{Ll}\p{Lm}\p{Lo}\p{M}]+(?i:'s|'t|'re|'ve|'m|'ll|'d)?"
    r"|[^\r\n\p{L}\p{N}]?[\p{Lu}\p{Lt}\p{Lm}\p{Lo}\p{M}]+[\p{Ll}\p{Lm}\p{Lo}\p{M}]*(?i:'s|'t|'re|'ve|'m|'ll|'d)?"
    r'|\p{N}{1,3}| ?[^\s\p{L}\p{N}]+[\r\n/]*|\s*[\r\n]+|\s+(?!\S)|\s+';

const _letter = 1;
const _upper = 2;
const _lower = 4;
const _number = 8;
const _word = 16;
const _space = 32;

final _asciiFlags = Uint8List.fromList([
  for (var point = 0; point < 128; point++) _unicodeFlags(point),
]);

int _unicodeFlags(int point) {
  var lower = 0;
  var upper = _graniteUnicodeRuns.length;
  while (upper - lower > 1) {
    final middle = (lower + upper) ~/ 2;
    if ((_graniteUnicodeRuns[middle] >> 6) <= point) {
      lower = middle;
    } else {
      upper = middle;
    }
  }
  return _graniteUnicodeRuns[lower] & 63;
}

int _flags(int point) =>
    point < 128 ? _asciiFlags[point] : _unicodeFlags(point);

int _pointAt(String text, int index, int end) {
  final first = text.codeUnitAt(index);
  if (first < 0xd800 || first > 0xdbff || index + 1 == end) return first;
  final second = text.codeUnitAt(index + 1);
  if (second < 0xdc00 || second > 0xdfff) return first;
  return 0x10000 + ((first - 0xd800) << 10) + second - 0xdc00;
}

int _nextPoint(int index, int point) => index + (point > 0xffff ? 2 : 1);

bool _touchesWord(String text, int start, int end) {
  if (start > 0) {
    var before = start - 1;
    final unit = text.codeUnitAt(before);
    if (before > 0 && unit >= 0xdc00 && unit <= 0xdfff) {
      final lead = text.codeUnitAt(before - 1);
      if (lead >= 0xd800 && lead <= 0xdbff) before--;
    }
    if (_flags(_pointAt(text, before, start)) & _word != 0) return true;
  }
  return end < text.length &&
      _flags(_pointAt(text, end, text.length)) & _word != 0;
}

bool _lineBreak(int point) => point == 0x0a || point == 0x0d;

// 配置中的 Split 备选分支按原次序匹配，Unicode 16.0 分类独立于平台。
int _pieceEnd(String text, int start, int end) {
  final first = _pointAt(text, start, end);
  final firstFlags = _flags(first);
  final afterFirst = _nextPoint(start, first);
  final hasPrefix = firstFlags & (_letter | _number) == 0 && !_lineBreak(first);
  final letters = _letterEnds(text, hasPrefix ? afterFirst : start, end);
  if (letters.lowercase >= 0) {
    return _contractionEnd(text, letters.lowercase, end);
  }
  // 组合标记既可作前缀，也可满足首选分支的字母条件。
  if (hasPrefix && firstFlags & _lower != 0) {
    return _contractionEnd(text, _letterEnds(text, start, end).lowercase, end);
  }
  if (letters.uppercase >= 0) {
    return _contractionEnd(text, letters.uppercase, end);
  }

  if (firstFlags & _number != 0) {
    var cursor = afterFirst;
    for (var count = 1; count < 3 && cursor < end; count++) {
      final point = _pointAt(text, cursor, end);
      if (_flags(point) & _number == 0) break;
      cursor = _nextPoint(cursor, point);
    }
    return cursor;
  }

  final symbolStart = first == 0x20 ? afterFirst : start;
  var cursor = symbolStart;
  while (cursor < end) {
    final point = _pointAt(text, cursor, end);
    if (_flags(point) & (_space | _letter | _number) != 0) break;
    cursor = _nextPoint(cursor, point);
  }
  if (cursor > symbolStart) {
    while (cursor < end) {
      final unit = text.codeUnitAt(cursor);
      if (!_lineBreak(unit) && unit != 0x2f) break;
      cursor++;
    }
    return cursor;
  }

  cursor = afterFirst;
  var lastLineBreak = _lineBreak(first) ? cursor : -1;
  var lastSpaceStart = start;
  while (cursor < end) {
    final point = _pointAt(text, cursor, end);
    if (_flags(point) & _space == 0) break;
    lastSpaceStart = cursor;
    cursor = _nextPoint(cursor, point);
    if (_lineBreak(point)) lastLineBreak = cursor;
  }
  if (lastLineBreak >= 0) return lastLineBreak;
  if (cursor < end && lastSpaceStart > start) return lastSpaceStart;
  return cursor;
}

({int lowercase, int uppercase}) _letterEnds(String text, int start, int end) {
  var cursor = start;
  var lastLowerEnd = -1;
  while (cursor < end) {
    final point = _pointAt(text, cursor, end);
    final flags = _flags(point);
    if (flags & _upper == 0) break;
    cursor = _nextPoint(cursor, point);
    if (flags & _lower != 0) lastLowerEnd = cursor;
  }
  final upperEnd = cursor;
  while (cursor < end) {
    final point = _pointAt(text, cursor, end);
    if (_flags(point) & _lower == 0) break;
    cursor = _nextPoint(cursor, point);
  }
  return (
    lowercase: cursor > upperEnd ? cursor : lastLowerEnd,
    uppercase: upperEnd > start ? cursor : -1,
  );
}

int _contractionEnd(String text, int start, int end) {
  if (start + 1 >= end || text.codeUnitAt(start) != 0x27) return start;
  final first = text.codeUnitAt(start + 1);
  switch (first | 0x20) {
    case 0x73: // s
    case 0x74: // t
    case 0x6d: // m
    case 0x64: // d
    case 0x17f: // ſ
      return start + 2;
    case 0x72: // re
    case 0x76: // ve
      if (start + 2 < end && (text.codeUnitAt(start + 2) | 0x20) == 0x65) {
        return start + 3;
      }
    case 0x6c: // ll
      if (start + 2 < end && (text.codeUnitAt(start + 2) | 0x20) == 0x6c) {
        return start + 3;
      }
  }
  return start;
}

final _graniteByteAlphabet = _buildByteAlphabet();

Uint16List _buildByteAlphabet() {
  final alphabet = Uint16List(256);
  var escaped = 256;
  for (var byte = 0; byte < alphabet.length; byte++) {
    final unchanged =
        (byte >= 0x21 && byte <= 0x7e) ||
        (byte >= 0xa1 && byte <= 0xac) ||
        byte >= 0xae;
    alphabet[byte] = unchanged ? byte : escaped++;
  }
  return alphabet;
}

/// 开放寻址表按符号 ID 对查找合并优先级，行号即 JSON 中的合并顺序。
class _GraniteMerges {
  static const _total = 413540;
  static const _bucketCount = 1 << 20;
  final _left = Uint32List(_total);
  final _right = Uint32List(_total);
  final _merged = Uint32List(_total);
  final _ranks = Uint32List(_bucketCount);

  bool add(int rank, int left, int right, int merged) {
    if (rank >= _total ||
        left < 0 ||
        left >= OxGraniteTokenizer._vocabSize ||
        right < 0 ||
        right >= OxGraniteTokenizer._vocabSize ||
        merged < 0 ||
        merged >= OxGraniteTokenizer._vocabSize) {
      return false;
    }
    final slot = _slot(left, right);
    _left[rank] = left;
    _right[rank] = right;
    _merged[rank] = merged;
    _ranks[slot] = rank + 1;
    return true;
  }

  int rank(int left, int right) => _ranks[_slot(left, right)] - 1;
  int replacement(int rank) => _merged[rank];

  int _slot(int left, int right) {
    const mask = _bucketCount - 1;
    var slot = (left * 0x9e3779b1 + right * 0x85ebca6b) & mask;
    while (true) {
      final rank = _ranks[slot] - 1;
      if (rank < 0 || (_left[rank] == left && _right[rank] == right)) {
        return slot;
      }
      slot = (slot + 1) & mask;
    }
  }
}

/// 合并候选按优先级和从左到右的位置排列。
class _GraniteMergeQueue {
  final _entries = <int>[];

  bool get isNotEmpty => _entries.isNotEmpty;

  void add(int priority) {
    var index = _entries.length;
    _entries.add(priority);
    while (index > 0) {
      final parent = (index - 1) ~/ 2;
      if (_entries[parent] <= priority) break;
      _entries[index] = _entries[parent];
      index = parent;
    }
    _entries[index] = priority;
  }

  int removeFirst() {
    final first = _entries.first;
    final last = _entries.removeLast();
    if (_entries.isEmpty) return first;
    var parent = 0;
    var child = 1;
    while (child < _entries.length) {
      final right = child + 1;
      if (right < _entries.length && _entries[right] < _entries[child]) {
        child = right;
      }
      if (last <= _entries[child]) break;
      _entries[parent] = _entries[child];
      parent = child;
      child = parent * 2 + 1;
    }
    _entries[parent] = last;
    return first;
  }
}
