import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/attachments/ox_document_extract.dart';
import 'package:orionekox/core/services/attachments/ox_legacy_compound_file.dart';
import 'package:orionekox/core/services/attachments/ox_legacy_powerpoint.dart';

const _free = 0xffffffff;
const _end = 0xfffffffe;

void _u16(ByteData bytes, int at, int value) =>
    bytes.setUint16(at, value, Endian.little);
void _u32(ByteData bytes, int at, int value) =>
    bytes.setUint32(at, value, Endian.little);

Uint8List _words(List<int> values) {
  final bytes = ByteData(values.length * 4);
  for (final (i, value) in values.indexed) {
    _u32(bytes, i * 4, value);
  }
  return bytes.buffer.asUint8List();
}

Uint8List _join(Iterable<List<int>> parts) =>
    Uint8List.fromList([for (final part in parts) ...part]);

Uint8List _record(
  int type,
  List<int> data, {
  int version = 0,
  int instance = 0,
}) {
  final header = ByteData(8);
  _u16(header, 0, version | (instance << 4));
  _u16(header, 2, type);
  _u32(header, 4, data.length);
  return _join([header.buffer.asUint8List(), data]);
}

Uint8List _container(
  int type,
  Iterable<List<int>> children, {
  int instance = 0,
}) => _record(type, _join(children), version: 15, instance: instance);

Uint8List _chars(String text) {
  final bytes = ByteData(text.length * 2);
  for (final (i, value) in text.codeUnits.indexed) {
    _u16(bytes, i * 2, value);
  }
  return _record(0x0fa0, bytes.buffer.asUint8List());
}

Uint8List _drawing(List<List<int>> boxes) => _container(0x040c, [
  _container(0xf002, [
    _container(0xf003, [
      for (final box in boxes) _container(0xf004, [box]),
    ]),
  ]),
]);

Uint8List _textBox(String text) => _container(0xf00d, [
  _record(0x0f9f, _words([4])),
  _chars(text),
]);

Uint8List _slide(List<List<int>> boxes, {int note = 0}) => _container(0x03ee, [
  _record(0x03ef, _words([0, 0, 0, 0, note, 0]), version: 2),
  _drawing(boxes),
]);

Uint8List _persist(int persist, int slide) =>
    _record(0x03f3, _words([persist, 0, 0, slide, 0]));

Uint8List _document(
  List<List<int>> slideOrder, {
  List<List<int>> notes = const [],
}) => _container(0x03e8, [
  _record(0x03e9, Uint8List(40), version: 1),
  _container(0x0ff0, slideOrder),
  if (notes.isNotEmpty) _container(0x0ff0, notes, instance: 2),
  _record(0x03ea, const []),
]);

Uint8List _contents({
  bool wrongNotes = false,
  bool damagedSlide = false,
  bool encrypted = false,
  bool encryptedEdit = false,
  int version = 3,
}) {
  final books = BytesBuilder();
  int append(List<int> bytes) {
    final offset = books.length;
    books.add(bytes);
    return offset;
  }

  int editing(int last, Map<int, int> offsets, {bool protected = false}) {
    final directory = append(
      _record(
        0x1772,
        _words([
          for (final pair in offsets.entries) ...[
            (1 << 20) | pair.key,
            pair.value,
          ],
        ]),
      ),
    );
    return append(
      _record(
        0x0ff5,
        _words([0, 0x03000000, last, directory, 1, 6, 0, if (protected) 6]),
      ),
    );
  }

  final oldDocument = append(_document([_persist(2, 101), _persist(3, 102)]));
  final oldFirst = append(_slide([_textBox('Superseded heading')]));
  final omitted = append(_slide([_textBox('Deleted slide')]));
  final earlier = editing(0, {1: oldDocument, 2: oldFirst, 3: omitted});

  final liveDocument = append(
    _document(
      [
        _persist(4, 103),
        _record(0x0f9f, _words([0])),
        _record(0x0fa8, 'Outline café'.codeUnits),
        _persist(2, 101),
      ],
      notes: [_persist(5, 201)],
    ),
  );
  final newFirst = append(
    _slide([
      _container(0xf00d, [
        _record(0x0f9e, _words([0])),
      ]),
      if (damagedSlide)
        _textBox('Bad heading').sublist(0, 10)
      else
        _textBox('First current title'),
    ], note: 201),
  );
  final newLast = append(_slide([_textBox('第二张 青桥😀')]));
  final notes = append(
    _container(0x03f0, [
      _record(0x03f1, _words([wrongNotes ? 101 : 103, 0]), version: 1),
      _drawing([_textBox('Standalone speaker note')]),
    ]),
  );
  append(_record(0x0409, _chars('Unrelated object text')));
  final latest = editing(earlier, {
    1: liveDocument,
    2: newLast,
    4: newFirst,
    5: notes,
  }, protected: encryptedEdit);
  final user = _record(
    0x0ff6,
    _words([20, encrypted ? 0xf3d1c4df : 0xe391c05f, latest, 0x03f40000, 3, 8]),
  );
  return _miniCompound(user, books.takeBytes(), version: version);
}

Uint8List _miniCompound(
  Uint8List user,
  Uint8List document, {
  required int version,
}) {
  final width = version == 3 ? 512 : 4096;
  const directoryEntries = 5;
  final directorySectors = (directoryEntries * 128 + width - 1) ~/ width;
  final miniFatId = 1 + directorySectors;
  final miniStreamId = miniFatId + 1;
  final sources = [user, document, Uint8List.fromList('Nested user'.codeUnits)];
  final counts = [for (final part in sources) (part.length + 63) ~/ 64];
  final miniSize = counts.reduce((a, b) => a + b) * 64;
  final miniSectors = (miniSize + width - 1) ~/ width;
  final bytes = Uint8List((miniStreamId + miniSectors + 1) * width);
  final data = ByteData.sublistView(bytes);

  bytes.setRange(0, 8, [0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]);
  _u16(data, 24, 0x003e);
  _u16(data, 26, version);
  _u16(data, 28, 0xfffe);
  _u16(data, 30, version == 3 ? 9 : 12);
  _u16(data, 32, 6);
  _u32(data, 40, version == 4 ? directorySectors : 0);
  _u32(data, 44, 1);
  _u32(data, 48, 1);
  _u32(data, 56, 4096);
  _u32(data, 60, miniFatId);
  _u32(data, 64, 1);
  _u32(data, 68, _end);
  for (var i = 0; i < 109; i++) {
    _u32(data, 76 + 4 * i, i == 0 ? 0 : _free);
  }
  final fat = <int, int>{
    0: 0xfffffffd,
    for (var i = 1; i <= directorySectors; i++)
      i: i == directorySectors ? _end : i + 1,
    miniFatId: _end,
    for (var i = 0; i < miniSectors; i++)
      miniStreamId + i: i == miniSectors - 1 ? _end : miniStreamId + i + 1,
  };
  for (var i = 0; i < width ~/ 4; i++) {
    _u32(data, width + i * 4, fat[i] ?? _free);
    _u32(data, (miniFatId + 1) * width + i * 4, _free);
  }
  var firstMini = 0;
  final miniStarts = <int>[];
  for (final (index, body) in sources.indexed) {
    miniStarts.add(firstMini);
    final first = (miniStreamId + 1) * width + firstMini * 64;
    bytes.setRange(first, first + body.length, body);
    for (var i = 0; i < counts[index]; i++) {
      _u32(
        data,
        (miniFatId + 1) * width + (firstMini + i) * 4,
        i == counts[index] - 1 ? _end : firstMini + i + 1,
      );
    }
    firstMini += counts[index];
  }

  void entry(
    int id,
    String name,
    int type, {
    int left = _free,
    int right = _free,
    int child = _free,
    int start = 0,
    int size = 0,
    int color = 1,
  }) {
    final at = 2 * width + id * 128;
    for (final (i, value) in name.codeUnits.indexed) {
      _u16(data, at + i * 2, value);
    }
    _u16(data, at + 64, (name.length + 1) * 2);
    data.setUint8(at + 66, type);
    data.setUint8(at + 67, color);
    _u32(data, at + 68, left);
    _u32(data, at + 72, right);
    _u32(data, at + 76, child);
    _u32(data, at + 116, start);
    _u32(data, at + 120, size);
  }

  entry(0, 'Root Entry', 5, child: 1, start: miniStreamId, size: miniSize);
  entry(
    1,
    'Current User',
    2,
    left: 3,
    right: 2,
    start: miniStarts[0],
    size: user.length,
  );
  entry(
    2,
    'PowerPoint Document',
    2,
    start: miniStarts[1],
    size: document.length,
    color: 0,
  );
  entry(3, 'Owned', 1, child: 4, color: 0);
  entry(4, 'Current User', 2, start: miniStarts[2], size: sources[2].length);
  return bytes;
}

void main() {
  test('文件和归档成员都按原幻灯片位置提取，保留其他可读内容', () async {
    final root = await Directory.systemTemp.createTemp('ox-legacy-slides-');
    addTearDown(() => root.delete(recursive: true));
    final valid = _contents();
    final file = await File('${root.path}/Review.PPT').writeAsBytes(valid);
    final direct = OxDocumentExtract.read(path: file.path, name: 'Review.PPT');
    expect(direct.sections.last.page, 2);
    expect(direct.sections.last.text, '第二张 青桥😀');
    expect(direct.sections.last.memberPath, isNull);

    final archive = Archive()
      ..add(ArchiveFile.bytes('slides/Review.PPT', valid))
      ..add(ArchiveFile.bytes('slides/Sealed.ppt', _contents(encrypted: true)))
      ..add(ArchiveFile.string('summary.txt', 'Next meeting'));
    final zip = await File('${root.path}/Workshop.zip')
        .writeAsBytes(ZipEncoder().encodeBytes(archive));
    final nested = OxDocumentExtract.read(path: zip.path, name: 'Workshop.zip');
    expect(nested.partial, isTrue);
    expect(
      nested.sections.map((item) => (item.memberPath, item.page, item.text)),
      containsAll([
        ('slides/Review.PPT', 1, 'Standalone speaker note'),
        ('slides/Review.PPT', 2, '第二张 青桥😀'),
        ('slides/Sealed.ppt', null, ''),
        ('summary.txt', null, 'Next meeting'),
      ]),
    );
  });

  test('按最新编辑和幻灯片顺序提取文字及对应备注', () {
    final result = OxLegacyPowerPoint.read(InputMemoryStream(_contents()));
    expect(result.partial, isFalse);
    expect(result.sections.map((r) => (r.page, r.location, r.text)), [
      (1, '第 1 张幻灯片', 'Outline café\nFirst current title'),
      (1, '第 1 张幻灯片 · 备注', 'Standalone speaker note'),
      (2, '第 2 张幻灯片', '第二张 青桥😀'),
    ]);
  });

  test('跳过损坏图形和错误备注归属，保留文本与页序', () {
    final result = OxLegacyPowerPoint.read(
      InputMemoryStream(_contents(wrongNotes: true, damagedSlide: true)),
    );
    expect(result.partial, isTrue);
    expect(result.sections.map((r) => (r.page, r.text)), [
      (1, 'Outline café'),
      (2, '第二张 青桥😀'),
    ]);
  });

  test('文件令牌或当前编辑的加密标记返回明确错误', () {
    for (final bytes in [
      _contents(encrypted: true),
      _contents(encryptedEdit: true),
    ]) {
      expect(
        () => OxLegacyPowerPoint.read(InputMemoryStream(bytes)),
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

  test('目录路径区分根流与同名嵌套流，拒绝循环和超限', () {
    for (final version in [3, 4]) {
      final bytes = _contents(version: version);
      final compound = OxLegacyCompoundFile(InputMemoryStream(bytes));
      expect(
        compound.readStream(['owned', 'current user'], maxBytes: 20),
        'Nested user'.codeUnits,
      );
      expect(compound.readStream(['Current User'], maxBytes: 64), isNotNull);
      expect(
        () => compound.readStream(['Current User'], maxBytes: 1),
        throwsFormatException,
      );
      expect(
        OxLegacyPowerPoint.read(InputMemoryStream(bytes)).sections,
        hasLength(3),
      );
      final width = version == 3 ? 512 : 4096;
      _u32(ByteData.sublistView(bytes), 2 * width + 128 + 72, 1);
      final cyclic = OxLegacyCompoundFile(InputMemoryStream(bytes));
      expect(() => cyclic.hasStream(['Current User']), throwsFormatException);
    }
  });

  test('MiniFAT 越界或循环时中止读取', () {
    final bytes = _contents();
    final raw = ByteData.sublistView(bytes);
    final miniFat = raw.getUint32(60, Endian.little);
    for (final next in [0, 5000]) {
      _u32(raw, (miniFat + 1) * 512, next);
      final compound = OxLegacyCompoundFile(InputMemoryStream(bytes));
      expect(
        () => compound.readStream(['Current User'], maxBytes: 64),
        throwsFormatException,
      );
    }
  });
}
