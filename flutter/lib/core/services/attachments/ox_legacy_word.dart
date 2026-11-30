import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart' show InputStream;

import 'ox_legacy_compound_file.dart';

typedef OxLegacyWordSection = ({int? page, String location, String text});
typedef OxLegacyWordDocument = ({
  List<OxLegacyWordSection> sections,
  bool partial,
});

/// 读取 Word 97–2003 的正文、脚注、尾注、批注、页眉页脚和文本框文字。
abstract final class OxLegacyWord {
  static OxLegacyWordDocument read(InputStream input) {
    final compound = OxLegacyCompoundFile(input);
    if (compound.hasStream(const ['\x09DRMContent']) ||
        (compound.hasStream(const ['EncryptedPackage']) &&
            compound.hasStream(const ['EncryptionInfo']))) {
      throw _encrypted;
    }
    final document = compound.readStream(const [
      'WordDocument',
    ], maxBytes: _maxStreamBytes);
    if (document == null) throw _unsupported;

    final fib = _Fib.read(ByteData.sublistView(document));
    final table = compound.readStream([
      fib.tableName,
    ], maxBytes: _maxStreamBytes);
    if (table == null) throw _invalid;
    return _WordReader(fib, ByteData.sublistView(table)).read();
  }
}

const _invalid = FormatException('旧版 Word 的正文结构损坏。');
const _unsupported = FormatException('此文件不是可读取的 Word 97–2003 文档。');
const _encrypted = FormatException('此 Word 文件已加密。请另存一份未加密的副本。');
const _structureLimit = FormatException('旧版 Word 的文本结构超过读取上限。');

const _maxStreamBytes = 32 * 1024 * 1024;
const _maxPositions = 131072;
const _maxSourceCharacters = 4 * 1024 * 1024;
const _maxCharacters = 1024 * 1024;
const _maxSections = 2048;

int _u16(ByteData data, int offset) => data.getUint16(offset, Endian.little);
int _u32(ByteData data, int offset) => data.getUint32(offset, Endian.little);

enum _Part {
  main(3),
  footnotes(4, textPlc: 3, label: '脚注'),
  headers(5, textPlc: 11),
  comments(7, textPlc: 5, label: '批注'),
  endnotes(8, textPlc: 47, label: '尾注'),
  textboxes(9, textPlc: 56, label: '正文文本框'),
  headerTextboxes(10, textPlc: 58, label: '页眉页脚文本框');

  const _Part(this.countIndex, {this.textPlc = 0, this.label = ''});
  final int countIndex;
  final int textPlc;
  final String label;
}

final class _Fib {
  _Fib(
    this.document, {
    required this.tableName,
    required this.fibEnd,
    required this.endOfDocument,
    required this.partCharacters,
    required this.totalCharacters,
  });

  final ByteData document;
  final String tableName;
  final int fibEnd;
  final int endOfDocument;
  final List<int> partCharacters;
  final int totalCharacters;

  // [MS-DOC] §2.5：FibBase、FibRgW97、FibRgLw97 后接 fc/lcb 对。
  static const _rgLwOffset = 64;
  static const _pairsOffset = 154;
  static const _versionPairCounts = {
    0x00c0: 93,
    0x00c1: 93,
    0x00c2: 93,
    0x00d9: 108,
    0x0101: 136,
    0x010c: 164,
    0x0112: 183,
  };

  static _Fib read(ByteData document) {
    if (document.lengthInBytes < 32 || _u16(document, 0) != 0xa5ec) {
      throw _unsupported;
    }
    final flags = _u16(document, 10);
    if ((flags & 0x0100) != 0) throw _encrypted;
    final baseVersion = _u16(document, 2);
    if (!_versionPairCounts.containsKey(baseVersion)) throw _unsupported;
    if (document.lengthInBytes < _pairsOffset ||
        _u16(document, 32) != 14 ||
        _u16(document, 62) != 22) {
      throw _invalid;
    }
    final endOfDocument = _u32(document, _rgLwOffset);
    final pairCount = _u16(document, _pairsOffset - 2);
    final extension = _pairsOffset + pairCount * 8;
    if (endOfDocument > document.lengthInBytes ||
        extension + 2 > endOfDocument) {
      throw _invalid;
    }
    final extensionWords = _u16(document, extension);
    final fibEnd = extension + 2 + extensionWords * 2;
    if (fibEnd > endOfDocument) throw _invalid;
    final version = extensionWords == 0
        ? baseVersion
        : _u16(document, extension + 2);
    final expectedPairCount = _versionPairCounts[version];
    if (expectedPairCount == null) throw _unsupported;
    // 后续版本可写入更长的 FIB 扩展，文本索引沿用 Word 97 字段。
    if (pairCount < expectedPairCount ||
        !_versionPairCounts.containsValue(pairCount) ||
        extensionWords == 1) {
      throw _invalid;
    }

    final characters = <int>[];
    var total = 0;
    for (final part in _Part.values) {
      final count = document.getInt32(
        _rgLwOffset + part.countIndex * 4,
        Endian.little,
      );
      if (count < 0) throw _invalid;
      characters.add(count);
      total += count;
    }
    if (characters.first == 0 || total >= 0x7ffffffe) throw _invalid;
    // 有附属文档时，最后一段之后另有一个段落标记。
    if (total > characters.first) total++;

    return _Fib(
      document,
      tableName: (flags & 0x0200) != 0 ? '1Table' : '0Table',
      fibEnd: fibEnd,
      endOfDocument: endOfDocument,
      partCharacters: characters,
      totalCharacters: total,
    );
  }

  ByteData? range(ByteData table, int pairIndex) {
    final entry = _pairsOffset + pairIndex * 8;
    final size = _u32(document, entry + 4);
    if (size == 0) return null;
    final start = _u32(document, entry);
    if (size > table.lengthInBytes - start) throw _invalid;
    return ByteData.sublistView(
      Uint8List.sublistView(table, start, start + size),
    );
  }
}

final class _Plc {
  _Plc(this.data, int entryBytes)
    : count = (data.lengthInBytes - 4) ~/ (4 + entryBytes) {
    if (data.lengthInBytes < 4 ||
        (data.lengthInBytes - 4) % (4 + entryBytes) != 0) {
      throw _invalid;
    }
    if (count > _maxPositions) throw _structureLimit;
  }

  final ByteData data;
  final int count;

  int cp(int index) => _u32(data, index * 4);
  int get entriesStart => (count + 1) * 4;
}

final class _WordReader {
  _WordReader(this.fib, this.table);

  final _Fib fib;
  final ByteData table;
  late final _WordOutput _output;
  late final Uint16List _text;

  OxLegacyWordDocument read() {
    _text = _readText();
    _output = _WordOutput(_text)..partial = _text.length < fib.totalCharacters;
    final mainCharacters = fib.partCharacters.first;
    final boundaries = <int>{};
    final sectionCount = _mainSections(mainCharacters, boundaries);
    _output.add(0, mainCharacters, sectionBreaks: boundaries);

    var start = mainCharacters;
    for (final part in _Part.values.skip(1)) {
      final length = fib.partCharacters[part.index];
      if (length > 0 && start < _text.length && !_output.stopped) {
        try {
          _readStories(part, start, length, sectionCount);
        } on FormatException {
          _output.partial = true;
        }
      }
      start += length;
    }
    return (
      sections: List.unmodifiable(_output.sections),
      partial: _output.partial,
    );
  }

  Uint16List _readText() {
    // CLX 包含可选的 Prc 格式数据和一张由 CP 排序的文本片段表。
    final clx = fib.range(table, 33);
    if (clx == null) throw _invalid;
    var position = 0;
    var properties = 0;
    while (position < clx.lengthInBytes && clx.getUint8(position) == 1) {
      if (++properties > _maxPositions) throw _structureLimit;
      if (clx.lengthInBytes - position < 3) throw _invalid;
      final size = _u16(clx, position + 1);
      if (size > 0x3fa2 || size > clx.lengthInBytes - position - 3) {
        throw _invalid;
      }
      position += 3 + size;
    }
    if (clx.lengthInBytes - position < 5 || clx.getUint8(position) != 2) {
      throw _invalid;
    }
    final size = _u32(clx, position + 1);
    position += 5;
    if (size != clx.lengthInBytes - position) throw _invalid;
    final pieces = _Plc(
      ByteData.sublistView(Uint8List.sublistView(clx, position)),
      8,
    );
    if (pieces.count == 0 ||
        pieces.cp(0) != 0 ||
        pieces.cp(pieces.count) != fib.totalCharacters) {
      throw _invalid;
    }

    final text = Uint16List(
      math.min(fib.totalCharacters, _maxSourceCharacters),
    );
    final mainLast = fib.partCharacters.first - 1;
    final last = fib.totalCharacters - 1;
    var cp = 0;
    for (var index = 0; index < pieces.count; index++) {
      final nextCp = pieces.cp(index + 1);
      if (nextCp <= cp || nextCp > fib.totalCharacters) throw _invalid;
      final fc = _u32(pieces.data, pieces.entriesStart + 8 * index + 2);
      final compressed = (fc & 0x40000000) != 0;
      var offset = fc & 0x3fffffff;
      if (compressed) {
        if (offset.isOdd) throw _invalid;
        offset ~/= 2;
      }
      final width = compressed ? 1 : 2;
      if (offset < fib.fibEnd ||
          (nextCp - cp) * width > fib.endOfDocument - offset) {
        throw _invalid;
      }
      final document = fib.document;
      bool hasParagraphMarkAt(int position) {
        final at = offset + (position - cp) * width;
        return (compressed ? document.getUint8(at) : _u16(document, at)) ==
            0x0d;
      }

      if ((cp <= mainLast &&
              mainLast < nextCp &&
              !hasParagraphMarkAt(mainLast)) ||
          (nextCp == fib.totalCharacters &&
              last != mainLast &&
              !hasParagraphMarkAt(last))) {
        throw _invalid;
      }

      final end = math.min(nextCp, text.length);
      if (compressed) {
        for (var i = cp; i < end; i++) {
          final byte = document.getUint8(offset++);
          text[i] = _compressedCharacters[byte] ?? byte;
        }
      } else {
        for (var i = cp; i < end; i++) {
          text[i] = _u16(document, offset);
          offset += 2;
        }
      }
      cp = nextCp;
    }
    return text;
  }

  int? _mainSections(int mainCharacters, Set<int> breaks) {
    try {
      final data = fib.range(table, 6);
      if (data == null) return null;
      final plc = _Plc(data, 12);
      final end = plc.cp(plc.count);
      if (plc.count == 0 || plc.cp(0) != 0 || end < mainCharacters) {
        throw _invalid;
      }
      var previous = 0;
      for (var index = 1; index < plc.count; index++) {
        final cp = plc.cp(index);
        if (cp <= previous || cp >= mainCharacters) throw _invalid;
        if (cp <= _text.length) {
          if (_text[cp - 1] != 0x0c) throw _invalid;
          breaks.add(cp - 1);
        }
        previous = cp;
      }
      return plc.count;
    } on FormatException {
      breaks.clear();
      _output.partial = true;
      return null;
    }
  }

  void _readStories(_Part part, int start, int length, int? sectionCount) {
    final data = fib.range(table, part.textPlc);
    if (data == null) throw _invalid;
    final headers = part == _Part.headers;
    final textboxes = part == _Part.textboxes || part == _Part.headerTextboxes;
    final plc = _Plc(data, textboxes ? 22 : 0);
    // 最后一项是终止位置或文本框预留项。其 CP 可以超出本部分。
    final stories = plc.count - 1;
    if (stories < (textboxes ? 0 : 1) ||
        plc.cp(0) != 0 ||
        plc.cp(stories) != length - 1) {
      throw _invalid;
    }
    if (headers &&
        (stories < 12 ||
            (stories - 6) % 6 != 0 ||
            (sectionCount != null && stories != 6 + 6 * sectionCount))) {
      throw _invalid;
    }
    for (var index = 0; index < stories; index++) {
      final begin = plc.cp(index);
      final end = plc.cp(index + 1);
      if (end < begin || end >= length || (!headers && end == begin)) {
        throw _invalid;
      }
    }

    for (var index = 0; index < stories && !_output.stopped; index++) {
      final begin = start + plc.cp(index);
      final end = start + plc.cp(index + 1);
      if (begin == end) continue;
      if (begin >= _text.length) break;

      if (textboxes) {
        final flags = _u16(plc.data, plc.entriesStart + 22 * index + 8);
        if (flags != 0) {
          if ((flags & 1) == 0 || end - begin != 1) _output.partial = true;
          continue;
        }
        if (end - begin < 2) {
          _output.partial = true;
          continue;
        }
      }
      final terminator = end > _text.length || _text[end - 1] == 0x0d;
      if (!terminator || (part == _Part.comments && _text[begin] != 0x05)) {
        _output.partial = true;
      }

      final location = headers
          ? _headerLocation(index)
          : '${part.label} ${index + 1}';
      // 页眉页脚范围最后一个段落标记用于分隔 story。
      _output.add(
        begin,
        headers && terminator ? end - 1 : end,
        location: location,
      );
    }
  }

  static String _headerLocation(int index) {
    const separators = [
      '脚注分隔符',
      '脚注延续分隔符',
      '脚注延续提示',
      '尾注分隔符',
      '尾注延续分隔符',
      '尾注延续提示',
    ];
    const types = ['偶数页页眉', '页眉', '偶数页页脚', '页脚', '首页页眉', '首页页脚'];
    if (index < separators.length) return separators[index];
    final group = index - separators.length;
    return '第 ${group ~/ 6 + 1} 节 · ${types[group % 6]}';
  }
}

final class _WordOutput {
  _WordOutput(this.text);

  final Uint16List text;
  final sections = <OxLegacyWordSection>[];
  var _remaining = _maxCharacters;
  bool partial = false;
  bool stopped = false;

  void add(
    int start,
    int end, {
    String? location,
    Set<int> sectionBreaks = const {},
  }) {
    final limit = math.min(end, text.length);
    final buffer = StringBuffer();
    var paragraph = 1;
    var fieldDepth = 0;
    var instructionDepth = 0;

    void write(int code, {int width = 1}) {
      if (width > _remaining - buffer.length) {
        _truncate();
      } else {
        buffer.writeCharCode(code);
      }
    }

    for (var cp = start; cp < limit && !stopped; cp++) {
      final code = text[cp];
      switch (code) {
        case 0x13:
          fieldDepth++;
          if (instructionDepth == 0) instructionDepth = fieldDepth;
          continue;
        case 0x14:
          if (fieldDepth == 0) partial = true;
          if (instructionDepth == fieldDepth) instructionDepth = 0;
          continue;
        case 0x15:
          if (fieldDepth == 0) {
            partial = true;
          } else {
            if (instructionDepth == fieldDepth) instructionDepth = 0;
            fieldDepth--;
          }
          continue;
      }
      if (code == 0x0d ||
          code == 0x07 ||
          (code == 0x0c && sectionBreaks.contains(cp))) {
        if (location == null) {
          _emit('第 ${paragraph++} 段', buffer);
        } else if (instructionDepth == 0 && cp + 1 < limit) {
          write(0x0a);
        }
        continue;
      }
      if (instructionDepth != 0) continue;
      if (code >= 0xd800 && code <= 0xdfff) {
        final next = cp + 1 < limit ? text[cp + 1] : 0;
        if (code < 0xdc00 && next >= 0xdc00 && next <= 0xdfff) {
          write(0x10000 + ((code - 0xd800) << 10) + next - 0xdc00, width: 2);
          cp++;
        } else if (cp + 1 != limit || limit == end || code >= 0xdc00) {
          partial = true;
          write(0xfffd);
        }
        continue;
      }
      switch (code) {
        case 0x09 || 0x0a:
          write(code);
        case 0x0b || 0x0c || 0x0e:
          write(0x0a);
        case 0x1e:
          write(0x2011);
        case 0x1f:
          write(0x00ad);
        default:
          if (code >= 0x20 && code != 0x7f) write(code);
      }
    }
    if (fieldDepth != 0) partial = true;
    _emit(location ?? '第 $paragraph 段', buffer);
  }

  void _emit(String location, StringBuffer buffer) {
    if (buffer.isEmpty) return;
    final content = buffer.toString();
    buffer.clear();
    if (content.trim().isEmpty) return;
    if (sections.length == _maxSections) {
      _truncate();
      return;
    }
    sections.add((page: null, location: location, text: content));
    _remaining -= content.length;
  }

  void _truncate() {
    partial = true;
    stopped = true;
  }
}

// [MS-DOC] §2.9.73 FcCompressed：其余 8 位值直接转换为 Unicode。
const _compressedCharacters = <int, int>{
  0x82: 0x201a,
  0x83: 0x0192,
  0x84: 0x201e,
  0x85: 0x2026,
  0x86: 0x2020,
  0x87: 0x2021,
  0x88: 0x02c6,
  0x89: 0x2030,
  0x8a: 0x0160,
  0x8b: 0x2039,
  0x8c: 0x0152,
  0x91: 0x2018,
  0x92: 0x2019,
  0x93: 0x201c,
  0x94: 0x201d,
  0x95: 0x2022,
  0x96: 0x2013,
  0x97: 0x2014,
  0x98: 0x02dc,
  0x99: 0x2122,
  0x9a: 0x0161,
  0x9b: 0x203a,
  0x9c: 0x0153,
  0x9f: 0x0178,
};
