import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart' show InputMemoryStream;
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/attachments/ox_legacy_word.dart';

void main() {
  test('按 CP 顺序读取快速保存片段，保留压缩标点和跨片段的 Unicode 字符', () {
    final result = _read(
      _document(
        [
          _ansi([0x93, ...'Café'.codeUnits, 0x94, 0x96, 0x85, 0x0d, 0x0d]),
          _unicode('第二段🙂'.substring(0, 4)),
          _unicode('${'🙂'.substring(1)}\u000b第三行\r'),
        ],
        tableOne: true,
        quickSave: true,
      ),
    );
    expect(result.partial, isFalse);
    expect(result.sections, [
      (page: null, location: '第 1 段', text: '“Café”–…'),
      (page: null, location: '第 3 段', text: '第二段🙂\n第三行'),
    ]);
  });

  test('正文、节页眉、脚注、批注、尾注与文本框使用各自的 CP 范围', () {
    const body = '正文\r\u000c下一节\r';
    const footnote = '\u0002脚注内容\r\r';
    const header = '第 2 节的页眉\r\r\r';
    const comment = '\u0005批注内容\r\r';
    const endnote = '尾注内容\r\r';
    const textbox = '框内文字\r\r';
    const headerTextbox = '页眉框文字\r\r';
    final sections = _read(
      _document(
        [
          _unicode(
            '$body$footnote$header$comment$endnote$textbox$headerTextbox\r',
          ),
        ],
        counts: [
          body.length,
          footnote.length,
          header.length,
          comment.length,
          endnote.length,
          textbox.length,
          headerTextbox.length,
        ],
        positions: {
          3: _Positions([0, footnote.length - 1, 0x7fffffff]),
          5: _Positions([0, comment.length - 1, 0x7fffffff]),
          6: const _Positions([0, 4, 99], bytesPerEntry: 12),
          11: _Positions([
            ...List.filled(14, 0),
            ...List.filled(5, header.length - 1),
            0x7fffffff,
          ]),
          47: _Positions([0, endnote.length - 1, 0x7fffffff]),
          56: _Positions([
            0,
            textbox.length - 1,
            0x7fffffff,
          ], bytesPerEntry: 22),
          58: _Positions([
            0,
            headerTextbox.length - 1,
            0x7fffffff,
          ], bytesPerEntry: 22),
        },
      ),
    );
    expect(sections.partial, isFalse);
    expect(sections.sections, [
      (page: null, location: '第 1 段', text: '正文'),
      (page: null, location: '第 3 段', text: '下一节'),
      (page: null, location: '脚注 1', text: '脚注内容'),
      (page: null, location: '第 2 节 · 页眉', text: '第 2 节的页眉'),
      (page: null, location: '批注 1', text: '批注内容'),
      (page: null, location: '尾注 1', text: '尾注内容'),
      (page: null, location: '正文文本框 1', text: '框内文字'),
      (page: null, location: '页眉页脚文本框 1', text: '页眉框文字'),
    ]);
  });

  test('只读取正在使用的文本框范围', () {
    const main = '正文\r';
    const frames = 'X有效框文字\r\r';
    final parsed = _read(
      _document(
        [_unicode('$main$frames\r')],
        counts: [main.length, 0, 0, 0, 0, frames.length, 0],
        positions: {
          56: _Positions(
            [0, 1, frames.length - 1, 0x7fffffff],
            bytesPerEntry: 22,
            reusableTextboxes: const {0},
          ),
        },
      ),
    );
    expect(parsed.partial, isFalse);
    expect(parsed.sections.map((section) => section.text), ['正文', '有效框文字']);
    expect(parsed.sections.last.location, '正文文本框 2');
  });

  test('保留域的保存结果，忽略指令、隐藏的内层结果和锚点字符', () {
    final result = _read(
      _document([
        _unicode(
          '前\u0013 HYPERLINK '
          '\u0013内部指令\u0014内部结果\u0015 '
          '\u0014显示\u0013下一层\u0014文字\u0015\u0015'
          '\u0001\u0002\u0005\u0008'
          '\t后\u001e续\u001f\u0007邻格\r',
        ),
      ]),
    );
    expect(result.partial, isFalse);
    expect(result.sections, [
      (page: null, location: '第 1 段', text: '前显示文字\t后\u2011续\u00ad'),
      (page: null, location: '第 2 段', text: '邻格'),
    ]);
  });

  test('附属部分边界损坏时仍返回正文并标明部分读取', () {
    final result = _read(
      _document(
        [_unicode('正文\r不应并入正文\r\r')],
        counts: const [3, 7, 0, 0, 0, 0, 0],
        positions: {
          3: const _Positions([0, 0xffff, 0xffffffff]),
        },
      ),
    );
    expect(result.partial, isTrue);
    expect(result.sections.single.text, '正文');
  });

  test('无效正文、超界偏移和加密文档返回可识别的格式错误', () {
    final ordinary = [_unicode('正文\r')];
    for (final mutate in <void Function(ByteData, ByteData)>[
      (word, _) => _u32(word, 154 + 33 * 8, 0xffffffff),
      (_, table) => _u32(table, 1, 0xffffffff),
      (_, table) => _u32(table, 5, 1),
      (_, table) => _u32(table, 9, 0x7fffffff),
      (_, table) => _u32(table, 15, 0x3fffffff),
      (_, table) => _u32(table, 15, 0x40000801),
      (word, _) => _u32(word, 64, 1029),
      (word, _) => _u32(word, 76, 0xffffffff),
      (word, _) => _u16(word, 1028, 0x10d),
    ]) {
      expect(
        () => _read(_document(ordinary, mutate: mutate)),
        throwsFormatException,
      );
    }
    for (final flags in [0x0100, 0x8100]) {
      expect(
        () => _read(
          _document(ordinary, mutate: (word, _) => _u16(word, 10, flags)),
        ),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains('已加密'),
          ),
        ),
      );
    }
  });

  test('保留带有较长 FIB 扩展的 Word 2003 兼容内容', () {
    final result = _read(
      _document(
        [_unicode('兼容文档\r')],
        firstTextByte: 2048,
        mutate: (word, _) {
          _u16(word, 152, 183);
          _u16(word, 154 + 183 * 8, 7);
          _u16(word, 154 + 183 * 8 + 2, 0x010c);
        },
      ),
    );
    expect(result.partial, isFalse);
    expect(result.sections.single.text, '兼容文档');
  });

  test('段落超限保留前 2048 段，正文上限不拆分 UTF-16 代理项', () {
    final exact = _read(_document([_ansi(('X\r' * 2048).codeUnits)]));
    expect(exact.sections.length, 2048);
    expect(exact.partial, isFalse);

    final overflow = _read(_document([_ansi(('X\r' * 2049).codeUnits)]));
    expect(overflow.sections.length, 2048);
    expect(overflow.partial, isTrue);

    const maxChars = 1024 * 1024;
    final large = _read(
      _document([
        _ansi(Uint8List(maxChars - 1)..fillRange(0, maxChars - 1, 0x61)),
        _unicode('🙂尾\r'),
      ]),
    );
    expect(large.sections.single.text.length, maxChars - 1);
    expect(large.partial, isTrue);
  });
}

OxLegacyWordDocument _read(Uint8List bytes) =>
    OxLegacyWord.read(InputMemoryStream(bytes));

typedef _Piece = ({List<int> units, bool compressed});

_Piece _ansi(List<int> units) => (units: units, compressed: true);
_Piece _unicode(String value) => (units: value.codeUnits, compressed: false);

final class _Positions {
  const _Positions(
    this.cps, {
    this.bytesPerEntry = 0,
    this.reusableTextboxes = const {},
  });

  final List<int> cps;
  final int bytesPerEntry;
  final Set<int> reusableTextboxes;
  int get size => cps.length * 4 + (cps.length - 1) * bytesPerEntry;

  void write(ByteData data, int offset) {
    for (final (index, cp) in cps.indexed) {
      _u32(data, offset + index * 4, cp);
    }
    for (final index in reusableTextboxes) {
      _u16(data, offset + cps.length * 4 + index * bytesPerEntry + 8, 1);
    }
  }
}

Uint8List _document(
  List<_Piece> pieces, {
  bool tableOne = false,
  bool quickSave = false,
  int firstTextByte = 1024,
  List<int>? counts,
  Map<int, _Positions> positions = const {},
  void Function(ByteData document, ByteData table)? mutate,
}) {
  final wordBytes = math.max(
    4096,
    firstTextByte + pieces.fold<int>(0, (n, p) => n + p.units.length * 2 + 8),
  );
  final document = ByteData(wordBytes);
  _u16(document, 0, 0xa5ec);
  _u16(document, 2, 0x00c1);
  _u16(
    document,
    10,
    0x1000 | (quickSave ? 0x0014 : 0) | (tableOne ? 0x0200 : 0),
  );
  _u16(document, 32, 14);
  _u16(document, 62, 22);
  _u32(document, 64, wordBytes);
  _u16(document, 152, 93);

  final cp = [0];
  for (final piece in pieces) {
    cp.add(cp.last + piece.units.length);
  }
  final storyLengths = counts ?? [cp.last, 0, 0, 0, 0, 0, 0];
  for (final (index, entry) in [3, 4, 5, 7, 8, 9, 10].indexed) {
    _u32(document, 64 + entry * 4, storyLengths[index]);
  }

  final table = ByteData(4096);
  final fc = List.filled(pieces.length, 0);
  final indexes = List.generate(pieces.length, (i) => i);
  var textOffset = firstTextByte;
  for (final index in quickSave ? indexes.reversed : indexes) {
    final piece = pieces[index];
    fc[index] = piece.compressed ? 0x40000000 | textOffset * 2 : textOffset;
    for (final unit in piece.units) {
      if (piece.compressed) {
        document.setUint8(textOffset++, unit);
      } else {
        _u16(document, textOffset, unit);
        textOffset += 2;
      }
    }
    // 片段之间保留未被当前 CLX 引用的数据。
    document.setUint8(textOffset++, 0x58);
  }

  var clxOffset = 0;
  if (quickSave) {
    table.setUint8(0, 1);
    _u16(table, 1, 3);
    _u16(table, 3, 0x0835);
    table.setUint8(5, 1);
    clxOffset = 6;
  }
  final plcSize = 4 + 12 * pieces.length;
  table.setUint8(clxOffset, 2);
  _u32(table, clxOffset + 1, plcSize);
  final plcOffset = clxOffset + 5;
  for (final (index, entry) in cp.indexed) {
    _u32(table, plcOffset + index * 4, entry);
  }
  for (final (index, entry) in fc.indexed) {
    _u32(table, plcOffset + cp.length * 4 + index * 8 + 2, entry);
  }
  var nextTable = plcOffset + plcSize;
  _u32(document, 154 + 33 * 8 + 4, nextTable);
  for (final entry in positions.entries) {
    _u32(document, 154 + entry.key * 8, nextTable);
    _u32(document, 154 + entry.key * 8 + 4, entry.value.size);
    entry.value.write(table, nextTable);
    nextTable += entry.value.size;
  }

  mutate?.call(document, table);
  return _compound([
    (name: 'WordDocument', data: Uint8List.sublistView(document)),
    (name: tableOne ? '1Table' : '0Table', data: Uint8List.sublistView(table)),
    (name: tableOne ? '0Table' : '1Table', data: Uint8List(4096)),
  ]);
}

Uint8List _compound(List<({String name, Uint8List data})> streams) {
  const sectorBytes = 512;
  const end = 0xfffffffe;
  const unused = 0xffffffff;
  final streamSectors = [
    for (final stream in streams)
      (stream.data.length + sectorBytes - 1) ~/ sectorBytes,
  ];
  final nonFatSectors = streamSectors.fold(1, (total, size) => total + size);
  final fatCount = (nonFatSectors + 126) ~/ 127;
  final bytes = Uint8List((1 + nonFatSectors + fatCount) * sectorBytes);
  final data = ByteData.sublistView(bytes);
  bytes.setAll(0, [0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]);
  _u16(data, 26, 3);
  _u16(data, 28, 0xfffe);
  _u16(data, 30, 9);
  _u16(data, 32, 6);
  _u32(data, 44, fatCount);
  _u32(data, 48, 0);
  _u32(data, 56, 4096);
  _u32(data, 60, end);
  _u32(data, 68, end);
  bytes.fillRange(76, sectorBytes, 0xff);

  final fatStart = (nonFatSectors + 1) * sectorBytes;
  bytes.fillRange(fatStart, bytes.length, 0xff);
  _u32(data, fatStart, end);
  for (var i = 0; i < fatCount; i++) {
    _u32(data, 76 + i * 4, nonFatSectors + i);
    _u32(data, fatStart + (nonFatSectors + i) * 4, 0xfffffffd);
  }

  void directory(
    int index,
    String name, {
    required int sector,
    int length = 0,
  }) {
    final offset = sectorBytes + index * 128;
    for (final (i, unit) in name.codeUnits.indexed) {
      _u16(data, offset + i * 2, unit);
    }
    _u16(data, offset + 64, (name.length + 1) * 2);
    data.setUint8(offset + 66, index == 0 ? 5 : 2);
    _u32(data, offset + 68, unused);
    _u32(
      data,
      offset + 72,
      index > 0 && index < streams.length ? index + 1 : unused,
    );
    _u32(data, offset + 76, index == 0 ? 1 : unused);
    _u32(data, offset + 116, sector);
    _u32(data, offset + 120, length);
  }

  directory(0, 'Root Entry', sector: end);
  var sector = 1;
  for (final (index, stream) in streams.indexed) {
    final next = sector + streamSectors[index];
    directory(
      index + 1,
      stream.name,
      sector: sector,
      length: stream.data.length,
    );
    bytes.setAll((sector + 1) * sectorBytes, stream.data);
    for (; sector < next; sector++) {
      _u32(data, fatStart + sector * 4, sector + 1 == next ? end : sector + 1);
    }
  }
  return bytes;
}

void _u16(ByteData data, int offset, int value) =>
    data.setUint16(offset, value, Endian.little);

void _u32(ByteData data, int offset, int value) =>
    data.setUint32(offset, value, Endian.little);
