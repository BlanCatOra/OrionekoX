import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// SigLIP 2 固定 Gemma 词表的 SentencePiece BPE 分词器。
final class OxSiglip2Tokenizer {
  factory OxSiglip2Tokenizer.fromFile(File file) {
    final input = file.openSync();
    try {
      if (input.lengthSync() != _modelBytes) throw _invalidTokenizer;
      final bytes = input.readSync(_modelBytes);
      if (bytes.length != _modelBytes) throw _invalidTokenizer;
      return OxSiglip2Tokenizer._(bytes);
    } finally {
      input.closeSync();
    }
  }

  OxSiglip2Tokenizer._(Uint8List bytes) {
    final model = _ProtoReader(bytes);
    var hasTrainer = false;
    var hasNormalizer = false;
    var id = 0;
    var userDefinedCount = 0;
    while (!model.isDone) {
      final tag = model.tag();
      switch ((tag >> 3, tag & 7)) {
        case (1, 2):
          if (id >= _vocabSize) throw _invalidTokenizer;
          final piece = _readPiece(model.message());
          final text = piece.text;
          switch (piece.type) {
            case 1: // NORMAL
              if (!piece.score.isFinite ||
                  piece.score <= -_vocabSize ||
                  piece.score > 0 ||
                  piece.score != piece.score.truncateToDouble()) {
                throw _invalidTokenizer;
              }
              _pieces[text] = (id: id, priority: -piece.score.toInt());
              if (text.length > _longestPiece) _longestPiece = text.length;
            case 2: // UNKNOWN
              if (id != 3 || text != '<unk>') throw _invalidTokenizer;
            case 3: // CONTROL
              if (id >= _controlPieces.length || text != _controlPieces[id]) {
                throw _invalidTokenizer;
              }
            case 4: // USER_DEFINED
              _userDefined.putIfAbsent(text.codeUnitAt(0), () => []).add((
                text: text,
                id: id,
              ));
              userDefinedCount++;
            case 6: // BYTE
              if (text.length != 6 ||
                  !text.startsWith('<0x') ||
                  !text.endsWith('>')) {
                throw _invalidTokenizer;
              }
              final byte = int.tryParse(text.substring(3, 5), radix: 16);
              if (byte == null || byte < 0 || _byteIds[byte] != 0 || id < 4) {
                throw _invalidTokenizer;
              }
              _byteIds[byte] = id;
            default:
              throw _invalidTokenizer;
          }
          id++;
        case (2, 2):
          if (hasTrainer) throw _invalidTokenizer;
          _checkTrainer(model.message());
          hasTrainer = true;
        case (3, 2):
          if (hasNormalizer) throw _invalidTokenizer;
          _checkNormalizer(model.message());
          hasNormalizer = true;
        default:
          model.skip(tag);
      }
    }
    if (!hasTrainer ||
        !hasNormalizer ||
        id != _vocabSize ||
        _pieces.length != 255495 ||
        userDefinedCount != 245 ||
        _byteIds.contains(0)) {
      throw _invalidTokenizer;
    }
    for (final entries in _userDefined.values) {
      entries.sort((a, b) => b.text.length.compareTo(a.text.length));
    }
  }

  static const tokenCount = 64;
  static const _modelBytes = 4241003;
  static const _vocabSize = 256000;
  static const _endId = 1;
  static const _controlPieces = ['<pad>', '<eos>', '<bos>'];
  static const _invalidTokenizer = FormatException('SigLIP 2 分词器文件格式无效。');

  final _pieces = <String, ({int id, int priority})>{};
  final _userDefined = <int, List<({String text, int id})>>{};
  final _byteIds = Int32List(256);
  var _longestPiece = 0;

  /// 按 64 个位置编码，预留 EOS，余下位置向右填入 PAD。
  Int64List encode(String text) {
    // Unicode 小写规范将 İ 展开为 i 和组合点。模型仅替换 ASCII 空格。
    final normalized = text
        .replaceAll('\u0130', 'i\u0307')
        .toLowerCase()
        .replaceAll(' ', '▁');
    final symbols = <_Symbol>[];
    for (var start = 0; start < normalized.length;) {
      final prefix = _userDefinedAt(normalized, start);
      final end = prefix == null
          ? _characterEnd(normalized, start)
          : start + prefix.text.length;
      final index = symbols.length;
      symbols.add(_Symbol(start, end, index - 1, index + 1, prefix?.id));
      start = end;
    }
    final result = Int64List(tokenCount);
    if (symbols.isEmpty) {
      result[0] = _endId;
      return result;
    }

    final count = symbols.length;
    symbols.last.next = -1;
    // 优先合并分数最高的词片，同分时从左往右。
    final queue = SplayTreeSet<int>();
    void addCandidate(int index) {
      if (index < 0) return;
      final priority = _mergePriority(normalized, symbols, index);
      if (priority != null) queue.add(priority * count + index);
    }

    for (var i = 0; i < count - 1; i++) {
      addCandidate(i);
    }
    while (queue.isNotEmpty) {
      final candidate = queue.first;
      queue.remove(candidate);
      final index = candidate % count;
      if (_mergePriority(normalized, symbols, index) != candidate ~/ count) {
        continue;
      }
      final left = symbols[index];
      final right = symbols[left.next];
      left.end = right.end;
      left.next = right.next;
      right.next = -1;
      if (left.next >= 0) symbols[left.next].previous = index;
      addCandidate(left.previous);
      addCandidate(index);
    }

    const contentLimit = tokenCount - 1;
    var length = 0;
    for (var i = 0; i >= 0 && length < contentLimit; i = symbols[i].next) {
      final symbol = symbols[i];
      final spelling = normalized.substring(symbol.start, symbol.end);
      final id = symbol.userDefinedId ?? _pieces[spelling]?.id;
      if (id != null) {
        result[length++] = id;
      } else {
        for (final byte in utf8.encode(spelling)) {
          if (length == contentLimit) break;
          result[length++] = _byteIds[byte];
        }
      }
    }
    result[length] = _endId;
    return result;
  }

  ({String text, int id})? _userDefinedAt(String text, int offset) {
    final candidates = _userDefined[text.codeUnitAt(offset)];
    if (candidates == null) return null;
    for (final prefix in candidates) {
      if (text.startsWith(prefix.text, offset)) return prefix;
    }
    return null;
  }

  int? _mergePriority(String text, List<_Symbol> symbols, int index) {
    final left = symbols[index];
    if (left.next < 0 || left.userDefinedId != null) return null;
    final right = symbols[left.next];
    if (right.userDefinedId != null || right.end - left.start > _longestPiece) {
      return null;
    }
    return _pieces[text.substring(left.start, right.end)]?.priority;
  }
}

final class _Symbol {
  _Symbol(this.start, this.end, this.previous, this.next, this.userDefinedId);

  final int start;
  int end;
  int previous;
  int next;
  final int? userDefinedId;
}

int _characterEnd(String text, int start) {
  final first = text.codeUnitAt(start);
  final next = start + 1;
  if ((first & 0xfc00) == 0xd800 &&
      next < text.length &&
      (text.codeUnitAt(next) & 0xfc00) == 0xdc00) {
    return start + 2;
  }
  return next;
}

({String text, double score, int type}) _readPiece(_ProtoReader reader) {
  var text = '';
  var score = 0.0;
  var type = 1;
  while (!reader.isDone) {
    final tag = reader.tag();
    switch ((tag >> 3, tag & 7)) {
      case (1, 2):
        text = reader.text();
      case (2, 5):
        score = reader.float32();
      case (3, 0):
        type = reader.varint();
      default:
        reader.skip(tag);
    }
  }
  if (text.isEmpty) throw OxSiglip2Tokenizer._invalidTokenizer;
  return (text: text, score: score, type: type);
}

void _checkTrainer(_ProtoReader reader) {
  final expected = {
    3: 2, // BPE
    4: OxSiglip2Tokenizer._vocabSize,
    35: 1, // byte_fallback
    40: 3, // UNK
    41: 2, // BOS
    42: OxSiglip2Tokenizer._endId,
    43: 0, // PAD
  };
  while (!reader.isDone) {
    final tag = reader.tag();
    final value = expected[tag >> 3];
    if (value == null || tag & 7 != 0) {
      reader.skip(tag);
    } else {
      if (reader.varint() != value) throw OxSiglip2Tokenizer._invalidTokenizer;
      expected.remove(tag >> 3);
    }
  }
  if (expected.isNotEmpty) throw OxSiglip2Tokenizer._invalidTokenizer;
}

void _checkNormalizer(_ProtoReader reader) {
  var name = '';
  var dummyPrefix = 1;
  var removeSpaces = 1;
  var escapeSpaces = 1;
  while (!reader.isDone) {
    final tag = reader.tag();
    switch ((tag >> 3, tag & 7)) {
      case (1, 2):
        name = reader.text();
      case (2, 2):
        if (!reader.message().isDone) {
          throw OxSiglip2Tokenizer._invalidTokenizer;
        }
      case (3, 0):
        dummyPrefix = reader.varint();
      case (4, 0):
        removeSpaces = reader.varint();
      case (5, 0):
        escapeSpaces = reader.varint();
      default:
        reader.skip(tag);
    }
  }
  if (name != 'identity' ||
      dummyPrefix != 0 ||
      removeSpaces != 0 ||
      escapeSpaces != 1) {
    throw OxSiglip2Tokenizer._invalidTokenizer;
  }
}

// 读取 SentencePiece ModelProto 使用的 protobuf 字段。
final class _ProtoReader {
  _ProtoReader(Uint8List bytes)
    : this._(bytes, ByteData.sublistView(bytes), 0, bytes.length);

  _ProtoReader._(this._bytes, this._numbers, this._offset, this._end);

  final Uint8List _bytes;
  final ByteData _numbers;
  final int _end;
  int _offset;

  bool get isDone => _offset == _end;

  int tag() {
    final value = varint();
    if (value < 8 || value > 0xffffffff) {
      throw OxSiglip2Tokenizer._invalidTokenizer;
    }
    return value;
  }

  int varint() {
    var value = 0;
    for (var shift = 0; shift <= 63 && !isDone; shift += 7) {
      final byte = _bytes[_offset++];
      if (shift == 63 && byte > 1) break;
      value |= (byte & 0x7f) << shift;
      if (byte < 0x80) return value;
    }
    throw OxSiglip2Tokenizer._invalidTokenizer;
  }

  _ProtoReader message() {
    final start = _advance(varint());
    return _ProtoReader._(_bytes, _numbers, start, _offset);
  }

  String text() {
    final start = _advance(varint());
    final decoded = utf8.decoder.convert(_bytes, start, _offset);
    // UTF-8 解码器会跳过开头的 BOM。词片里的 U+FEFF 属于词表内容。
    if (_offset - start >= 3 &&
        _bytes[start] == 0xef &&
        _bytes[start + 1] == 0xbb &&
        _bytes[start + 2] == 0xbf) {
      return '\uFEFF$decoded';
    }
    return decoded;
  }

  double float32() => _numbers.getFloat32(_advance(4), Endian.little);

  void skip(int tag) {
    switch (tag & 7) {
      case 0:
        varint();
      case 1:
        _advance(8);
      case 2:
        _advance(varint());
      case 5:
        _advance(4);
      default:
        throw OxSiglip2Tokenizer._invalidTokenizer;
    }
  }

  int _advance(int length) {
    if (length < 0 || length > _end - _offset) {
      throw OxSiglip2Tokenizer._invalidTokenizer;
    }
    final start = _offset;
    _offset += length;
    return start;
  }
}
