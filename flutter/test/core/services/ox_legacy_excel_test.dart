import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart' show InputMemoryStream;
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/attachments/ox_legacy_excel.dart';

List<int> _word(int value) => [value & 0xff, (value >> 8) & 0xff];
List<int> _dword(int value) => [..._word(value), ..._word(value >> 16)];

Uint8List _join(Iterable<List<int>> parts) {
  final bytes = BytesBuilder(copy: false);
  for (final part in parts) {
    bytes.add(part);
  }
  return bytes.takeBytes();
}

Uint8List _record(int id, List<int> data) =>
    _join([_word(id), _word(data.length), data]);

Uint8List _bof(int type, {int version = 0x0600}) =>
    _record(0x0809, [..._word(version), ..._word(type), ...Uint8List(12)]);

Uint8List _sheet(
  List<List<int>> records, {
  bool hasEof = true,
  bool dialog = false,
}) => _join([
  _bof(0x0010),
  _record(0x0081, [dialog ? 0x10 : 0, 0]),
  ...records,
  if (hasEof) _record(0x000a, []),
]);

List<int> _wide(String text) => [
  for (final unit in text.codeUnits) ..._word(unit),
];

Uint8List _boundSheet(String name, int offset) =>
    _record(0x0085, [..._dword(offset), 0, 0, name.length, 1, ..._wide(name)]);

Uint8List _workbook(
  Map<String, Uint8List> sheets, {
  List<String>? tabOrder,
  List<List<int>> globalRecords = const [],
  int version = 0x0600,
}) {
  final bof = _bof(0x0005, version: version);
  final order = tabOrder ?? sheets.keys.toList();
  final eof = _record(0x000a, []);
  final globals = _join(globalRecords);
  var next = bof.length + globals.length + eof.length;
  for (final name in order) {
    next += _boundSheet(name, 0).length;
  }
  final offsets = <String, int>{};
  for (final sheet in sheets.entries) {
    offsets[sheet.key] = next;
    next += sheet.value.length;
  }
  return _join([
    bof,
    for (final name in order) _boundSheet(name, offsets[name]!),
    globals,
    eof,
    ...sheets.values,
  ]);
}

Uint8List _compound(
  Uint8List workbook, {
  String stream = 'Workbook',
  int? declaredBytes,
}) {
  const width = 512;
  const free = 0xffffffff;
  const end = 0xfffffffe;
  final sectors = math.max(8, (workbook.length + width - 1) ~/ width);
  assert(sectors + 2 <= width ~/ 4);
  final bytes = Uint8List((sectors + 3) * width);
  final data = ByteData.sublistView(bytes);
  void u16(int at, int value) => data.setUint16(at, value, Endian.little);
  void u32(int at, int value) => data.setUint32(at, value, Endian.little);

  bytes.setAll(0, [0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]);
  u16(24, 0x003e);
  u16(26, 3);
  u16(28, 0xfffe);
  u16(30, 9);
  u16(32, 6);
  u32(44, 1);
  u32(48, 1);
  u32(56, 4096);
  u32(60, end);
  u32(68, end);
  for (var index = 0; index < 109; index++) {
    u32(76 + index * 4, index == 0 ? 0 : free);
  }
  for (var sector = 0; sector < width ~/ 4; sector++) {
    u32(width + sector * 4, switch (sector) {
      0 => 0xfffffffd,
      1 => end,
      _ when sector < sectors + 1 => sector + 1,
      _ when sector == sectors + 1 => end,
      _ => free,
    });
  }

  void entry(int at, String name, int type, int child, int first, int size) {
    bytes.setAll(at, _wide(name));
    u16(at + 64, (name.length + 1) * 2);
    bytes[at + 66] = type;
    bytes[at + 67] = 1;
    u32(at + 68, free);
    u32(at + 72, free);
    u32(at + 76, child);
    u32(at + 116, first);
    u32(at + 120, size);
  }

  entry(2 * width, 'Root Entry', 5, 1, end, 0);
  entry(2 * width + 128, stream, 2, free, 2, declaredBytes ?? sectors * width);
  bytes.setAll(3 * width, workbook);
  return bytes;
}

List<int> _cell(int row, int col) => [..._word(row), ..._word(col), 0, 0];

Uint8List _label(int row, int col, int index) =>
    _record(0x00fd, [..._cell(row, col), ..._dword(index)]);

Uint8List _double(double value) =>
    (ByteData(8)..setFloat64(0, value, Endian.little)).buffer.asUint8List();

Uint8List _number(int row, int col, double value) =>
    _record(0x0203, [..._cell(row, col), ..._double(value)]);

Uint8List _formula(int row, int col, List<int> cached) => _record(0x0006, [
  ..._cell(row, col),
  ...cached,
  ...Uint8List(6),
  3,
  0,
  0x1e,
  1,
  0,
]);

List<int> _specialCache(int kind, [int value = 0]) => [
  kind,
  0,
  value,
  0,
  0,
  0,
  0xff,
  0xff,
];

OxLegacyExcelDocument _read(Uint8List workbook) =>
    OxLegacyExcel.read(InputMemoryStream(_compound(workbook)));

List<(String, String)> _rows(OxLegacyExcelDocument result) =>
    result.sections.map((row) => (row.location, row.text)).toList();

Matcher _formatError(String message) => throwsA(
  isA<FormatException>().having(
    (error) => error.message,
    'message',
    contains(message),
  ),
);

void main() {
  test('按标签顺序读取工作表和真实的稀疏单元格地址', () {
    final result = _read(
      _workbook(
        {
          'Summary': _sheet([_number(9, 1, 12)]),
          '计划': _sheet([_number(1, 26, 42), _number(65535, 255, 3)]),
          'Empty': _sheet([]),
        },
        tabOrder: ['计划', 'Summary', 'Empty'],
      ),
    );
    expect(result.partial, isFalse);
    expect(result.sections.every((row) => row.page == null), isTrue);
    expect(_rows(result), [
      ('工作表 计划 · 第 2 行', 'AA2: 42'),
      ('工作表 计划 · 第 65536 行', 'IV65536: 3'),
      ('工作表 Summary · 第 10 行', 'B10: 12'),
      ('工作表 Empty', ''),
    ]);
  });

  test('跨 Continue 读取共享字符串并跳过格式和注音数据', () {
    final result = _read(
      _workbook(
        {
          '数据': _sheet([_label(0, 0, 0), _label(0, 2, 1), _label(1, 1, 2)]),
        },
        globalRecords: [
          _record(0x00fc, [..._dword(3), ..._dword(3), 3, 0, 0, 0xe9, 0x58]),
          _record(0x003c, [
            1,
            ..._wide('桥'),
            2,
            0,
            0x0c,
            ..._word(2),
            ..._dword(4),
            0x72,
            0x69,
            0,
            0,
            1,
            0,
          ]),
          _record(0x003c, [1, 0, 2, 0, 0, 0, 0, 0]),
          _record(0x003c, [2, 0, 1, ..._wide('终点')]),
        ],
      ),
    );
    expect(result.partial, isFalse);
    expect(_rows(result), [
      ('工作表 数据 · 第 1 行', 'A1: éX桥\tC1: ri'),
      ('工作表 数据 · 第 2 行', 'B2: 终点'),
    ]);
  });

  test('读取 Number、RK、MulRk、BoolErr 和不同类型的公式缓存', () {
    final result = _read(
      _workbook({
        'Calc': _sheet([
          _number(0, 0, 0.125),
          _record(0x027e, [..._cell(0, 1), ..._dword((-5 << 2) | 2)]),
          _record(0x00bd, [
            ..._word(0),
            ..._word(2),
            0,
            0,
            ..._dword((1234 << 2) | 3),
            0,
            0,
            ..._dword(0xc0080000),
            ..._word(3),
          ]),
          _record(0x0205, [..._cell(0, 4), 1, 0]),
          _record(0x0205, [..._cell(0, 5), 0x2a, 1]),
          _formula(1, 0, _double(19.5)),
          _formula(1, 1, _specialCache(0)),
          _record(0x04bc, Uint8List(10)),
          _record(0x0207, [3, 0, 1, ..._wide('缓存')]),
          _record(0x003c, [0, 0x21]),
          _formula(1, 2, _specialCache(1, 0)),
          _formula(1, 3, _specialCache(2, 7)),
          _formula(1, 4, _specialCache(3)),
        ]),
      }),
    );
    expect(result.partial, isFalse);
    expect(_rows(result), [
      (
        '工作表 Calc · 第 1 行',
        'A1: 0.125\tB1: -5\tC1: 12.34\tD1: -3\tE1: TRUE\tF1: #N/A',
      ),
      ('工作表 Calc · 第 2 行', 'A2: 19.5\tB2: 缓存!\tC2: FALSE\tD2: #DIV/0!'),
    ]);
  });

  test('单元格损坏和子流截断时保留有独立位置的结果', () {
    final result = _read(
      _workbook(
        {
          '计划': _sheet([
            _label(0, 0, 0),
            _label(0, 1, 42),
            _number(0, 2, 7),
            _formula(1, 0, _specialCache(0)),
            _number(2, 0, 19),
            [0x03, 0x02, 0x20, 0x00, 0x00],
          ], hasEof: false),
          'Summary': _sheet([_number(0, 0, 123)]),
        },
        globalRecords: [
          _record(0x00fc, [
            ..._dword(1),
            ..._dword(1),
            2,
            0,
            1,
            ..._wide('青桥'),
          ]),
        ],
      ),
    );
    expect(result.partial, isTrue);
    expect(_rows(result), [
      ('工作表 计划 · 第 1 行', 'A1: 青桥\tC1: 7'),
      ('工作表 计划 · 第 3 行', 'A3: 19'),
      ('工作表 Summary · 第 1 行', 'A1: 123'),
    ]);
  });

  test('共享字符串中途损坏时保留已解析前缀和其他类型的值', () {
    final result = _read(
      _workbook(
        {
          'A': _sheet([_label(0, 0, 0), _label(0, 1, 1), _number(0, 2, 9)]),
        },
        globalRecords: [
          _record(0x00fc, [
            ..._dword(2),
            ..._dword(2),
            4,
            0,
            0,
            ...'Safe'.codeUnits,
            2,
            0,
            1,
            ..._wide('截'),
            0x00,
          ]),
        ],
      ),
    );
    expect(result.partial, isTrue);
    expect(_rows(result), [('工作表 A · 第 1 行', 'A1: Safe\tC1: 9')]);
  });

  test('嵌入图表和对话表的记录不出现在工作表正文中', () {
    final result = _read(
      _workbook({
        'Grid': _sheet([
          _number(0, 0, 1),
          _bof(0x0020),
          _number(1, 0, 99),
          _record(0x000a, []),
          _number(2, 0, 3),
        ]),
        'Dialog': _sheet([_number(0, 0, 99)], dialog: true),
      }),
    );
    expect(result.partial, isTrue);
    expect(_rows(result), [
      ('工作表 Grid · 第 1 行', 'A1: 1'),
      ('工作表 Grid · 第 3 行', 'A3: 3'),
    ]);
  });

  test('工作表正文行超过上限时保留前 2048 行', () {
    final result = _read(
      _workbook({
        'Large': _sheet([
          for (var row = 0; row < 2049; row++) _number(row, 0, 1),
        ]),
      }),
    );
    expect(result.partial, isTrue);
    expect(result.sections, hasLength(2048));
    expect(result.sections.last.text, 'A2048: 1');
  });

  test('正文超过 UTF-16 预算时保留可用内容和完整代理对', () {
    final text = '🚀' * 10000;
    final parts = <List<int>>[];
    for (var start = 0; start < text.length; start += 4000) {
      final payload = _wide(text.substring(start, start + 4000));
      parts.add(
        start == 0
            ? _record(0x00fc, [
                ..._dword(53),
                ..._dword(1),
                ..._word(text.length),
                1,
                ...payload,
              ])
            : _record(0x003c, [1, ...payload]),
      );
    }
    final result = _read(
      _workbook({
        'Large': _sheet([
          for (var row = 0; row < 52; row++) _label(row, 0, 0),
          _label(52, 26, 0),
        ]),
      }, globalRecords: parts),
    );
    expect(result.partial, isTrue);
    expect(result.sections, hasLength(53));
    expect(result.sections.first.text, 'A1: $text');
    expect(result.sections.last.text, startsWith('AA53: 🚀'));
    expect(result.sections.last.text, endsWith('🚀'));
    final units = result.sections.fold(0, (sum, row) => sum + row.text.length);
    expect(units, 1048575);
  });

  test('拒绝加密、旧 BIFF 版本及超过上限的 Workbook 流', () {
    final workbook = _workbook({
      'A': _sheet([_number(0, 0, 1)]),
    });
    final encrypted = _workbook(
      {
        'A': _sheet([_number(0, 0, 1)]),
      },
      globalRecords: [
        _record(0x002f, [0, 0, 0, 0, 0, 0]),
      ],
    );
    expect(() => _read(encrypted), _formatError('已加密'));
    final earlier = _workbook({'A': _sheet([])}, version: 0x0500);
    expect(() => _read(earlier), _formatError('版本'));
    expect(
      () => OxLegacyExcel.read(
        InputMemoryStream(_compound(earlier, stream: 'Book')),
      ),
      _formatError('版本'),
    );
    expect(
      () => OxLegacyExcel.read(
        InputMemoryStream(_compound(workbook, declaredBytes: 33554433)),
      ),
      _formatError('超过读取上限'),
    );
  });
}
