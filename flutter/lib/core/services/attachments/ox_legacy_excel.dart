import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart' show InputStream;

import 'ox_legacy_compound_file.dart';

typedef OxLegacyExcelSection = ({int? page, String location, String text});
typedef OxLegacyExcelDocument = ({
  List<OxLegacyExcelSection> sections,
  bool partial,
});

/// 读取 Excel 97–2003 BIFF8 工作簿的工作表单元格及已保存的公式结果。
abstract final class OxLegacyExcel {
  static OxLegacyExcelDocument read(InputStream input) {
    final compound = OxLegacyCompoundFile(input);
    final workbook = compound.readStream(const [
      'Workbook',
    ], maxBytes: 32 * 1024 * 1024);
    if (workbook == null) {
      if (compound.hasStream(const ['EncryptedPackage']) &&
          compound.hasStream(const ['EncryptionInfo'])) {
        throw _encrypted;
      }
      if (compound.hasStream(const ['Book'])) throw _unsupported;
      throw _invalid;
    }
    return _Workbook(workbook).read();
  }
}

const _invalid = FormatException('旧版 Excel 的工作表目录或单元格记录损坏。');
const _unsupported = FormatException('此 Excel 版本不可读取。请另存为 Excel 97–2003 工作簿。');
const _encrypted = FormatException('此 Excel 文件已加密。请另存一份未加密的副本。');
const _limit = FormatException('旧版 Excel 的工作簿结构超过读取上限。');

const _bof = 0x0809;
const _eof = 0x000a;
const _boundsheet = 0x0085;
const _continue = 0x003c;
const _filePass = 0x002f;
const _sst = 0x00fc;
const _wsBool = 0x0081;
const _labelSst = 0x00fd;
const _number = 0x0203;
const _rk = 0x027e;
const _mulRk = 0x00bd;
const _boolErr = 0x0205;
const _formula = 0x0006;
const _string = 0x0207;
const _formulaGroups = {0x0221, 0x0236, 0x04bc}; // Array、Table、ShrFmla
const _worksheets = 0x0010;
const _chart = 0x0020;
const _values = {_labelSst, _number, _rk, _mulRk, _boolErr, _formula};
const _errorValues = {
  0x00: '#NULL!',
  0x07: '#DIV/0!',
  0x0f: '#VALUE!',
  0x17: '#REF!',
  0x1d: '#NAME?',
  0x24: '#NUM!',
  0x2a: '#N/A',
};

const _maxRecordBytes = 8224;
const _maxRecords = 262144;
const _maxSheetReferences = 8192;
const _maxSharedStrings = 131072;
const _maxSharedCharacters = 4 * 1024 * 1024;
const _maxCellCharacters = 32767;
const _maxSections = 2048;
const _maxCharacters = 1024 * 1024;

typedef _Record = ({int type, int end, ByteData data});
typedef _SheetReference = ({String name, int offset, int type});
typedef _Sheet = ({String name, int offset, int start, int type});

int _word(ByteData data, int offset) => data.getUint16(offset, Endian.little);
int _dword(ByteData data, int offset) => data.getUint32(offset, Endian.little);

bool _isBof(_Record record, int type) =>
    record.type == _bof &&
    record.data.lengthInBytes == 16 &&
    _word(record.data, 0) == 0x0600 &&
    _word(record.data, 2) == type;

final class _Workbook {
  _Workbook(Uint8List bytes) : _data = ByteData.sublistView(bytes);

  final ByteData _data;
  final _references = <_SheetReference>[];
  final _sharedStrings = <String>[];
  final _sections = <OxLegacyExcelSection>[];
  var _seenSst = false;
  var _recordsRead = 0;
  var _remainingCharacters = _maxCharacters;
  var _partial = false;
  var _outputLimited = false;

  bool get _full =>
      _sections.length == _maxSections || _remainingCharacters == 0;

  OxLegacyExcelDocument read() {
    final globals = _RecordCursor(this, 0, _data.lengthInBytes);
    final bof = globals.read();
    if (bof.type != _bof || bof.data.lengthInBytes < 4) throw _invalid;
    if (_word(bof.data, 0) != 0x0600) throw _unsupported;
    if (!_isBof(bof, 0x0005)) throw _invalid;
    final globalsEnd = _readGlobals(globals);
    if (_references.isEmpty) throw _invalid;

    final sheets = <_Sheet>[];
    for (final reference in _references) {
      try {
        if (reference.offset < globalsEnd) throw _invalid;
        final start = _at(reference.offset, _data.lengthInBytes);
        if (!_isBof(start, reference.type)) throw _invalid;
        sheets.add((
          name: reference.name,
          offset: reference.offset,
          start: start.end,
          type: reference.type,
        ));
      } on FormatException {
        _partial = true;
      }
    }

    // 标签顺序来自 BoundSheet8。物理偏移只用于界定各子流的读取范围。
    final offsets = sheets.map((sheet) => sheet.offset).toSet().toList()
      ..sort();
    final ends = {
      for (final (index, offset) in offsets.indexed)
        offset: index + 1 < offsets.length
            ? offsets[index + 1]
            : _data.lengthInBytes,
    };
    final readOffsets = <int>{};
    final readNames = <String>{};
    for (final sheet in sheets) {
      if (_full || _outputLimited) {
        _partial = true;
        break;
      }
      if (!readOffsets.add(sheet.offset) ||
          !readNames.add(sheet.name.toUpperCase()) ||
          sheet.type != _worksheets ||
          sheet.start > ends[sheet.offset]!) {
        _partial = true;
        continue;
      }
      _readSheet(
        sheet.name,
        _RecordCursor(this, sheet.start, ends[sheet.offset]!),
      );
    }
    return (
      sections: List.unmodifiable(_sections),
      partial: _partial || _outputLimited,
    );
  }

  _Record _at(int offset, int end) {
    if (_recordsRead == _maxRecords) throw _limit;
    if (end - offset < 4) throw _invalid;
    final start = offset + 4;
    final size = _word(_data, offset + 2);
    if (size > _maxRecordBytes || size > end - start) throw _invalid;
    _recordsRead++;
    return (
      type: _word(_data, offset),
      end: start + size,
      data: ByteData.sublistView(_data, start, start + size),
    );
  }

  int _readGlobals(_RecordCursor records) {
    while (!records.done) {
      final offset = records.offset;
      if (records.nextType == _filePass) throw _encrypted;
      final _Record record;
      try {
        record = records.read();
      } on FormatException {
        _partial = true;
        return offset;
      }
      if (record.type == _eof) {
        if (record.data.lengthInBytes != 0) _partial = true;
        return records.offset;
      }
      if (record.type == _bof) {
        _partial = true;
        return offset;
      }
      try {
        switch (record.type) {
          case _boundsheet:
            if (_references.length == _maxSheetReferences) throw _limit;
            _references.add(_sheetReference(record.data));
          case _sst:
            if (_seenSst) throw _invalid;
            _seenSst = true;
            _readSst(records, record.data);
        }
      } on FormatException {
        _partial = true;
      }
    }
    _partial = true;
    return records.offset;
  }

  _SheetReference _sheetReference(ByteData data) {
    if (data.lengthInBytes < 8) throw _invalid;
    final type = switch (data.getUint8(5)) {
      0 => _worksheets,
      1 => 0x0040,
      2 => _chart,
      6 => 0x0006,
      _ => throw _invalid,
    };
    final count = data.getUint8(6);
    final wide = data.getUint8(7) & 1 != 0;
    if (count < 1 ||
        count > 31 ||
        data.lengthInBytes != 8 + count * (wide ? 2 : 1)) {
      throw _invalid;
    }
    final name = String.fromCharCodes([
      for (var index = 0; index < count; index++)
        if (wide) _word(data, 8 + index * 2) else data.getUint8(8 + index),
    ]);
    if (name.contains('\x00') || name.contains('\x03')) throw _invalid;
    return (name: name, offset: _dword(data, 0), type: type);
  }

  void _readSst(_RecordCursor records, ByteData data) {
    if (data.lengthInBytes < 8) throw _invalid;
    final references = data.getInt32(0, Endian.little);
    final unique = data.getInt32(4, Endian.little);
    if (unique < 0 || references < 0) throw _invalid;
    if (references < unique) _partial = true;
    final strings = _StringReader(records, data, 8);
    var remaining = _maxSharedCharacters;
    for (var index = 0; index < unique; index++) {
      if (index == _maxSharedStrings) throw _limit;
      final text = strings.read(rich: true, maxCharacters: remaining);
      _sharedStrings.add(text);
      remaining -= text.length;
    }
  }

  void _readSheet(String name, _RecordCursor records) {
    final rows = _SheetRows(this, name);
    final initialSections = _sections.length;
    var chartDepth = 0;
    var complete = false;
    while (!records.done && !_outputLimited) {
      if (records.nextType == _filePass) throw _encrypted;
      final _Record record;
      try {
        record = records.read();
      } on FormatException {
        break;
      }
      if (record.type == _bof) {
        if (!_isBof(record, _chart)) break;
        chartDepth++;
        continue;
      }
      if (record.type == _eof) {
        if (record.data.lengthInBytes != 0) _partial = true;
        if (chartDepth == 0) {
          complete = true;
          break;
        }
        chartDepth--;
        continue;
      }
      if (chartDepth != 0) continue;
      try {
        if (record.type == _wsBool) {
          if (record.data.lengthInBytes != 2) throw _invalid;
          if (_word(record.data, 0) & 0x0010 != 0) {
            _partial = true;
            return;
          }
        } else if (_values.contains(record.type)) {
          _cell(records, record, rows);
        } else if (record.type == _string ||
            record.type == 0x0204 || // Label
            record.type == 0x00d6) {
          // RString
          _partial = true;
        }
      } on FormatException {
        _partial = true;
      }
    }
    rows.finish();
    if (!complete) _partial = true;
    if (complete && initialSections == _sections.length) {
      _sections.add((page: null, location: '工作表 $name', text: ''));
    }
  }

  void _cell(_RecordCursor records, _Record record, _SheetRows rows) {
    final data = record.data;
    if (data.lengthInBytes < 6) throw _invalid;
    final row = _word(data, 0);
    final column = _word(data, 2);
    if (column > 255) throw _invalid;
    switch (record.type) {
      case _mulRk:
        final size = data.lengthInBytes;
        final last = _word(data, size - 2);
        if (last < column ||
            last > 255 ||
            size != 6 + 6 * (last - column + 1)) {
          throw _invalid;
        }
        for (var index = column; index <= last && !_outputLimited; index++) {
          try {
            rows.add(row, index, _rkValue(data, 6 + 6 * (index - column)));
          } on FormatException {
            _partial = true;
          }
        }
      case _labelSst:
        if (data.lengthInBytes != 10) throw _invalid;
        final index = _dword(data, 6);
        if (index >= _sharedStrings.length) throw _invalid;
        rows.add(row, column, _sharedStrings[index]);
      case _number:
        if (data.lengthInBytes != 14) throw _invalid;
        rows.add(row, column, _numericText(data.getFloat64(6, Endian.little)));
      case _rk:
        if (data.lengthInBytes != 10) throw _invalid;
        rows.add(row, column, _rkValue(data, 6));
      case _boolErr:
        if (data.lengthInBytes != 8) throw _invalid;
        final value = data.getUint8(6);
        final kind = data.getUint8(7);
        rows.add(row, column, switch (kind) {
          0 => _boolean(value),
          1 => _errorValues[value] ?? (throw _invalid),
          _ => throw _invalid,
        });
      case _formula:
        rows.add(row, column, _cachedFormula(records, data));
    }
  }

  String _cachedFormula(_RecordCursor records, ByteData data) {
    if (data.lengthInBytes < 22) throw _invalid;
    if (_word(data, 20) > data.lengthInBytes - 22) _partial = true;
    if (_word(data, 12) != 0xffff) {
      return _numericText(data.getFloat64(6, Endian.little));
    }
    final value = data.getUint8(8);
    return switch (data.getUint8(6)) {
      0 => _formulaString(records),
      1 => _boolean(value),
      2 => _errorValues[value] ?? (throw _invalid),
      3 => '',
      _ => throw _invalid,
    };
  }

  String _formulaString(_RecordCursor records) {
    if (_formulaGroups.contains(records.nextType)) records.read();
    if (records.nextType != _string) throw _invalid;
    return _StringReader(records, records.read().data).read();
  }
}

String _boolean(int value) => switch (value) {
  0 => 'FALSE',
  1 => 'TRUE',
  _ => throw _invalid,
};

String _rkValue(ByteData data, int offset) {
  final bits = data.getInt32(offset, Endian.little);
  final num value;
  if (bits & 2 != 0) {
    value = bits >> 2;
  } else {
    final ieee = ByteData(8)..setUint32(4, bits & 0xfffffffc, Endian.little);
    value = ieee.getFloat64(0, Endian.little);
  }
  return _numericText(bits & 1 == 0 ? value : value / 100);
}

String _numericText(num value) {
  if (!value.isFinite) throw _invalid;
  final text = value.toString();
  return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
}

final class _RecordCursor {
  _RecordCursor(this.workbook, this.offset, this.end);

  final _Workbook workbook;
  final int end;
  int offset;

  bool get done => offset == end;
  int? get nextType => end - offset < 4 ? null : _word(workbook._data, offset);

  _Record read() {
    final record = workbook._at(offset, end);
    offset = record.end;
    return record;
  }
}

final class _StringReader {
  _StringReader(this._records, this._data, [this._offset = 0]);

  final _RecordCursor _records;
  ByteData _data;
  int _offset;

  int get _remaining => _data.lengthInBytes - _offset;

  String read({bool rich = false, int maxCharacters = _maxCellCharacters}) {
    if (_remaining == 0) _advance();
    if (_remaining < 3) throw _invalid;
    final count = _word(_data, _offset);
    if (count > _maxCellCharacters) throw _invalid;
    if (count > maxCharacters) throw _limit;
    final flags = _data.getUint8(_offset + 2);
    _offset += 3;
    var wide = flags & 1 != 0;
    final hasRuns = rich && flags & 8 != 0;
    final hasPhonetics = rich && flags & 4 != 0;
    if (_remaining < (hasRuns ? 2 : 0) + (hasPhonetics ? 4 : 0)) throw _invalid;
    final runs = hasRuns ? _word(_data, _offset) : 0;
    if (hasRuns) _offset += 2;
    final phonetics = hasPhonetics ? _data.getInt32(_offset, Endian.little) : 0;
    if (phonetics < 0) throw _invalid;
    if (hasPhonetics) _offset += 4;

    final units = Uint16List(count);
    for (var index = 0; index < count; index++) {
      if (_remaining == 0) {
        _advance();
        final encoding = _data.getUint8(_offset++);
        if (encoding > 1) throw _invalid;
        wide = encoding == 1;
      }
      final width = wide ? 2 : 1;
      if (_remaining < width) throw _invalid;
      units[index] = wide ? _word(_data, _offset) : _data.getUint8(_offset);
      _offset += width;
    }

    // 字符跨段时带编码标记，格式和注音数据的跨段按原字节跳过。
    var skip = runs * 4 + phonetics;
    while (skip != 0) {
      if (_remaining == 0) _advance();
      final step = math.min(skip, _remaining);
      _offset += step;
      skip -= step;
    }
    return String.fromCharCodes(units);
  }

  void _advance() {
    if (_records.nextType != _continue) throw _invalid;
    _data = _records.read().data;
    _offset = 0;
    if (_remaining == 0) throw _invalid;
  }
}

final class _SheetRows {
  _SheetRows(this._workbook, this._name);

  final _Workbook _workbook;
  final String _name;
  final _text = StringBuffer();
  var _row = -1;
  var _column = -1;

  void add(int row, int column, String value) {
    if (row < _row || (row == _row && column <= _column)) throw _invalid;
    if (row != _row) {
      finish();
      _row = row;
    }
    _column = column;
    if (value.isEmpty) return;

    final address = '${_columnName(column)}${row + 1}';
    final prefix = '${_text.isEmpty ? '' : '\t'}$address: ';
    final available =
        _workbook._remainingCharacters - _text.length - prefix.length;
    if (_workbook._full || available <= 0) {
      _workbook._outputLimited = true;
      return;
    }
    var text = value;
    if (value.length > available) {
      var end = available;
      if (value.codeUnitAt(end - 1) & 0xfc00 == 0xd800) end--;
      text = value.substring(0, end);
      _workbook._outputLimited = true;
    }
    if (text.isNotEmpty) {
      _text
        ..write(prefix)
        ..write(text);
    }
  }

  void finish() {
    if (_text.isEmpty) return;
    _workbook._remainingCharacters -= _text.length;
    _workbook._sections.add((
      page: null,
      location: '工作表 $_name · 第 ${_row + 1} 行',
      text: _text.toString(),
    ));
    _text.clear();
  }

  String _columnName(int column) {
    final last = String.fromCharCode(65 + column % 26);
    return column < 26
        ? last
        : '${String.fromCharCode(64 + column ~/ 26)}$last';
  }
}
