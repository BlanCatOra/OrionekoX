import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart' show InputStream;

import 'ox_legacy_compound_file.dart';

typedef OxLegacyPptSection = ({int page, String location, String text});
typedef OxLegacyPptDocument = ({
  List<OxLegacyPptSection> sections,
  bool partial,
});

/// 读取 PowerPoint 97–2003 演示文稿的幻灯片文字与备注。
abstract final class OxLegacyPowerPoint {
  static OxLegacyPptDocument read(InputStream input) {
    final compound = OxLegacyCompoundFile(input);
    final user = compound.readStream(const ['Current User'], maxBytes: 4096);
    if (user == null) {
      if (compound.hasStream(const ['EncryptedPackage']) &&
          compound.hasStream(const ['EncryptionInfo'])) {
        throw _encrypted;
      }
      throw const FormatException('未找到可读取的 PowerPoint 97–2003 演示文稿数据。');
    }
    final current = _currentEdit(user);
    final document = compound.readStream(const [
      'PowerPoint Document',
    ], maxBytes: 32 * 1024 * 1024);
    if (document == null) throw _invalid;
    return _Presentation(ByteData.sublistView(document)).read(current);
  }

  static int _currentEdit(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    final record = _record(data, 0, data.lengthInBytes);
    if (record.type != 0x0ff6 ||
        !_atom(record, version: 0) ||
        record.length < 24 ||
        _uint32(data, 8) != 20) {
      throw _invalid;
    }
    final token = _uint32(data, 12);
    if (token == 0xf3d1c4df) throw _encrypted;
    if (token != 0xe391c05f ||
        _uint16(data, 22) != 0x03f4 ||
        data.getUint8(24) != 3 ||
        data.getUint8(25) != 0) {
      throw _invalid;
    }
    return _uint32(data, 16);
  }
}

const _invalid = FormatException('旧版 PowerPoint 的幻灯片目录或文本记录损坏。');
const _encrypted = FormatException('此 PowerPoint 文件已加密。请另存一份未加密的副本。');
const _limit = FormatException('旧版 PowerPoint 的文本结构超过读取上限。');

const _document = 0x03e8;
const _documentAtom = 0x03e9;
const _slide = 0x03ee;
const _slideAtom = 0x03ef;
const _notes = 0x03f0;
const _notesAtom = 0x03f1;
const _slidePersist = 0x03f3;
const _drawing = 0x040c;
const _outlineRef = 0x0f9e;
const _textHeader = 0x0f9f;
const _textChars = 0x0fa0;
const _textBytes = 0x0fa8;
const _slideList = 0x0ff0;
const _userEdit = 0x0ff5;
const _persistDirectory = 0x1772;
const _artDrawing = 0xf002;
const _artGroup = 0xf003;
const _artShape = 0xf004;
const _artOptions = 0xf00b;
const _artTextbox = 0xf00d;

const _maxSections = 2048;
const _maxRecords = 131072;
const _maxEdits = 2048;
const _maxCharacters = 1024 * 1024;
const _maxDrawingDepth = 32;

typedef _Record = ({
  int offset,
  int start,
  int end,
  int length,
  int type,
  int version,
  int instance,
});

_Record _record(ByteData data, int offset, int end) {
  if (offset < 0 || end - offset < 8) throw _invalid;
  final start = offset + 8;
  final length = _uint32(data, offset + 4);
  if (length > end - start) throw _invalid;
  final flags = _uint16(data, offset);
  return (
    offset: offset,
    start: start,
    end: start + length,
    length: length,
    type: _uint16(data, offset + 2),
    version: flags & 15,
    instance: flags >> 4,
  );
}

bool _atom(_Record record, {required int version, int? length}) =>
    record.version == version &&
    record.instance == 0 &&
    (length == null || record.length == length);

int _uint16(ByteData data, int offset) => data.getUint16(offset, Endian.little);
int _uint32(ByteData data, int offset) => data.getUint32(offset, Endian.little);

final class _SlideRef {
  _SlideRef(this.persist, this.id);
  final int? persist, id;
  final outline = <_Record?>[];
}

final class _Presentation {
  _Presentation(this.data);

  final ByteData data;
  final _top = <int, _Record>{};
  final _persisted = <int, int>{};
  final _sections = <OxLegacyPptSection>[];
  var _records = 0;
  var _remainingText = _maxCharacters;
  var _partial = false;

  OxLegacyPptDocument read(int currentOffset) {
    final latest = _record(data, currentOffset, data.lengthInBytes);
    _verifyEdit(latest);
    for (final record in _scan(0, latest.end)) {
      _top[record.offset] = record;
    }
    _readPersisted(latest);
    final document = _object(1, _document);
    _Record? slideList, notesList;
    final children = _children(document).iterator;
    if (!children.moveNext() ||
        children.current.type != _documentAtom ||
        children.current.length != 40) {
      throw _invalid;
    }
    while (children.moveNext()) {
      final record = children.current;
      if (record.type != _slideList) continue;
      if (record.version != 15) throw _invalid;
      switch (record.instance) {
        case 0:
          if (slideList != null) throw _invalid;
          slideList = record;
        case 2:
          if (notesList != null) throw _invalid;
          notesList = record;
      }
    }
    final slides = slideList == null ? <_SlideRef>[] : _slideRefs(slideList);
    final notes = notesList == null ? <int, int>{} : _noteRefs(notesList);
    for (final (index, slide) in slides.indexed) {
      if (_sections.length == _maxSections) {
        _partial = true;
        break;
      }
      _readSlide(slide, index + 1, notes);
    }
    return (sections: List.unmodifiable(_sections), partial: _partial);
  }

  Iterable<_Record> _scan(int start, int end) sync* {
    var offset = start;
    while (offset < end) {
      if (++_records > _maxRecords) throw _limit;
      final record = _record(data, offset, end);
      offset = record.end;
      yield record;
    }
  }

  Iterable<_Record> _children(_Record parent) =>
      _scan(parent.start, parent.end);

  int _field(_Record r, int offset) => _uint32(data, r.start + offset);

  void _verifyEdit(_Record record) {
    if (record.type != _userEdit ||
        !_atom(record, version: 0) ||
        (record.length != 28 && record.length != 32)) {
      throw _invalid;
    }
    if (record.length == 32 &&
        !const {0, 0xffffffff}.contains(_field(record, 28))) {
      throw _encrypted;
    }
    if (data.getUint8(record.start + 6) != 0 ||
        data.getUint8(record.start + 7) != 3 ||
        _field(record, 16) != 1) {
      throw _invalid;
    }
  }

  void _readPersisted(_Record latest) {
    var offset = latest.offset;
    var revisions = 0;
    var references = 0;
    while (true) {
      if (++revisions > _maxEdits) throw _limit;
      final edit = _top[offset];
      if (edit == null) throw _invalid;
      _verifyEdit(edit);
      final previous = _field(edit, 8);
      final directoryOffset = _field(edit, 12);
      final directory = _top[directoryOffset];
      if (directoryOffset <= previous ||
          directoryOffset >= offset ||
          directory == null ||
          directory.type != _persistDirectory ||
          !_atom(directory, version: 0)) {
        throw _invalid;
      }
      final seen = <int>{};
      for (var at = directory.start; at < directory.end;) {
        if (directory.end - at < 4) throw _invalid;
        final item = _uint32(data, at);
        final first = item & 0xfffff;
        final count = item >> 20;
        at += 4;
        if (count == 0 ||
            first == 0 ||
            first + count - 1 > 0xffffe ||
            count > (directory.end - at) ~/ 4) {
          throw _invalid;
        }
        references += count;
        if (references > _maxRecords) throw _limit;
        for (var i = 0; i < count; i++, at += 4) {
          final objectOffset = _uint32(data, at);
          final object = _top[objectOffset];
          final id = first + i;
          if (!seen.add(id) ||
              objectOffset < previous ||
              objectOffset >= directoryOffset ||
              object == null ||
              object.end > directoryOffset ||
              object.type == _userEdit ||
              object.type == _persistDirectory) {
            throw _invalid;
          }
          // 新版本先读，同一持久对象保留其最新地址。
          _persisted.putIfAbsent(id, () => objectOffset);
        }
      }
      if (previous == 0) return;
      offset = previous;
    }
  }

  _Record _object(int persist, int type) {
    final record = _top[_persisted[persist]];
    if (record == null ||
        record.type != type ||
        record.version != 15 ||
        record.instance != 0) {
      throw _invalid;
    }
    return record;
  }

  List<_SlideRef> _slideRefs(_Record list) {
    final slides = <_SlideRef>[];
    final seenIds = <int>{};
    final seenObjects = <int>{};
    _SlideRef? active;
    var textSlotOpen = false;
    try {
      for (final record in _children(list)) {
        if (record.type == _slidePersist) {
          if (slides.length == _maxSections) throw _limit;
          if (_atom(record, version: 0, length: 20)) {
            final id = _field(record, 12);
            final persist = _field(record, 0);
            if (id != 0 && seenIds.add(id) && seenObjects.add(persist)) {
              active = _SlideRef(persist, id);
              slides.add(active);
              textSlotOpen = false;
              continue;
            }
          }
          _partial = true;
          slides.add(_SlideRef(null, null));
          active = null;
          textSlotOpen = false;
        } else if (record.type == _textHeader && active != null) {
          if (active.outline.length == 8) {
            _partial = true;
            textSlotOpen = false;
            continue;
          }
          textSlotOpen =
              record.version == 0 && record.instance <= 5 && record.length == 4;
          if (!textSlotOpen) _partial = true;
          active.outline.add(null);
        } else if (record.type == _textChars || record.type == _textBytes) {
          if (!textSlotOpen || active == null) {
            _partial = true;
            continue;
          }
          active.outline[active.outline.length - 1] = record;
          textSlotOpen = false;
        }
      }
    } on FormatException {
      if (slides.isEmpty) rethrow;
      _partial = true;
    }
    return slides;
  }

  Map<int, int> _noteRefs(_Record list) {
    final notes = <int, int>{};
    final seen = <int>{};
    try {
      for (final record in _children(list)) {
        if (record.type != _slidePersist) continue;
        if (!_atom(record, version: 0, length: 20)) {
          _partial = true;
          continue;
        }
        if (notes.length == _maxSections) throw _limit;
        final id = _field(record, 12);
        if (id == 0 || !seen.add(id)) {
          notes.remove(id);
          _partial = true;
          continue;
        }
        notes[id] = _field(record, 0);
      }
    } on FormatException {
      _partial = true;
    }
    return notes;
  }

  void _readSlide(_SlideRef reference, int page, Map<int, int> notes) {
    final outline = [
      for (final entry in reference.outline)
        if (entry == null) '' else _optionalText(entry),
    ];
    final usedOutline = <int>{};
    final lines = <String>[];
    int? notesId;
    if (reference.persist case final persist?) {
      try {
        final slide = _object(persist, _slide);
        final children = _children(slide).iterator;
        if (!children.moveNext() ||
            children.current.type != _slideAtom ||
            !_atom(children.current, version: 2, length: 24)) {
          throw _invalid;
        }
        notesId = _field(children.current, 16);
        while (children.moveNext()) {
          final record = children.current;
          if (record.type == _drawing) {
            _drawingText(record, outline, usedOutline, lines, 0);
          }
        }
      } on FormatException {
        _partial = true;
      }
    }
    for (final (index, text) in outline.indexed) {
      if (!usedOutline.contains(index) && text.isNotEmpty) lines.add(text);
    }
    _sections.add((
      page: page,
      location: '第 $page 张幻灯片',
      text: lines.join('\n'),
    ));
    if (notesId == null || notesId == 0) return;
    final notesLines = <String>[];
    try {
      final persist = notes[notesId];
      if (persist == null) throw _invalid;
      final note = _object(persist, _notes);
      final children = _children(note).iterator;
      if (!children.moveNext() ||
          children.current.type != _notesAtom ||
          !_atom(children.current, version: 1, length: 8) ||
          _field(children.current, 0) != reference.id) {
        throw _invalid;
      }
      while (children.moveNext()) {
        final record = children.current;
        if (record.type == _drawing) {
          _drawingText(record, const [], <int>{}, notesLines, 0);
        }
      }
    } on FormatException {
      _partial = true;
    }
    if (notesLines.isEmpty) return;
    if (_sections.length == _maxSections) {
      _partial = true;
      return;
    }
    _sections.add((
      page: page,
      location: '第 $page 张幻灯片 · 备注',
      text: notesLines.join('\n'),
    ));
  }

  void _drawingText(
    _Record parent,
    List<String> outline,
    Set<int> usedOutline,
    List<String> lines,
    int depth,
  ) {
    if (depth >= _maxDrawingDepth) throw _limit;
    // 一些写入器以 atom 的版本位保存 RT_Drawing 包装，子记录仍是 OfficeArt。
    if (parent.type != _drawing && parent.version != 15) throw _invalid;
    final previous = lines.length;
    var geometryText = '';
    for (final record in _children(parent)) {
      try {
        switch ((parent.type, record.type)) {
          case (_drawing, _artDrawing) ||
              (_artDrawing, _artGroup || _artShape) ||
              (_artGroup, _artGroup || _artShape):
            _drawingText(record, outline, usedOutline, lines, depth + 1);
          case (_artShape, _artTextbox):
            _textbox(record, outline, usedOutline, lines);
          case (_artShape, _artOptions):
            geometryText = _wordArt(record);
        }
      } on FormatException {
        _partial = true;
      }
    }
    if (geometryText.isNotEmpty &&
        !lines.skip(previous).contains(geometryText)) {
      lines.add(geometryText);
    }
  }

  String _wordArt(_Record properties) {
    if (properties.version != 3 ||
        properties.instance > properties.length ~/ 6) {
      throw _invalid;
    }
    final tableEnd = properties.start + properties.instance * 6;
    int? textProperty;
    for (var at = properties.start; at < tableEnd; at += 6) {
      final flags = _uint16(data, at);
      if (flags & 0xbfff == 0x80c0) {
        if (textProperty != null) throw _invalid;
        textProperty = at;
      }
    }
    if (textProperty == null) return '';
    var cursor = tableEnd;
    for (var at = properties.start; at <= textProperty; at += 6) {
      if (_uint16(data, at) & 0x8000 == 0) continue;
      final length = _uint32(data, at + 2);
      if (length > properties.end - cursor) throw _invalid;
      if (at == textProperty) {
        if (length < 2 ||
            length.isOdd ||
            _uint16(data, cursor + length - 2) != 0) {
          throw _invalid;
        }
        return _decodeText(cursor, length ~/ 2 - 1, wide: true);
      }
      cursor += length;
    }
    return '';
  }

  void _textbox(
    _Record box,
    List<String> outline,
    Set<int> usedOutline,
    List<String> lines,
  ) {
    if (box.instance != 0 || box.version != 15) throw _invalid;
    var textSlotOpen = false;
    for (final record in _children(box)) {
      switch (record.type) {
        case _outlineRef:
          if (!_atom(record, version: 0, length: 4)) throw _invalid;
          final index = _field(record, 0);
          if (index >= outline.length) throw _invalid;
          if (usedOutline.add(index) && outline[index].isNotEmpty) {
            lines.add(outline[index]);
          }
        case _textHeader:
          if (!_atom(record, version: 0, length: 4)) throw _invalid;
          textSlotOpen = true;
        case _textChars || _textBytes:
          if (!textSlotOpen) throw _invalid;
          final text = _optionalText(record);
          if (text.isNotEmpty) lines.add(text);
          textSlotOpen = false;
      }
    }
  }

  String _optionalText(_Record record) {
    try {
      if (!_atom(record, version: 0) ||
          (record.type == _textChars && record.length.isOdd)) {
        throw _invalid;
      }
      final wide = record.type == _textChars;
      return _decodeText(
        record.start,
        wide ? record.length ~/ 2 : record.length,
        wide: wide,
      );
    } on FormatException {
      _partial = true;
      return '';
    }
  }

  String _decodeText(int start, int units, {required bool wide}) {
    int charAt(int i) =>
        wide ? _uint16(data, start + i * 2) : data.getUint8(start + i);
    var size = math.min(_remainingText, units);
    if (size < units) {
      _partial = true;
      if (wide && size > 0 && (charAt(size - 1) & 0xfc00) == 0xd800) {
        size--;
      }
    }
    _remainingText -= size;
    final out = StringBuffer();
    var previous = -1;
    for (var i = 0; i < size; i++) {
      final code = charAt(i);
      if (code >= 0xd800 && code <= 0xdfff) {
        final low = i + 1 < size ? charAt(i + 1) : 0;
        if (code <= 0xdbff && low >= 0xdc00 && low <= 0xdfff) {
          out.writeCharCode(0x10000 + ((code - 0xd800) << 10) + low - 0xdc00);
          i++;
        } else {
          _partial = true;
          out.writeCharCode(0xfffd);
        }
      } else if (code == 13 || code == 11) {
        out.writeCharCode(10);
      } else if (code == 10 || code == 9 || code >= 32) {
        if (code != 10 || previous != 13) out.writeCharCode(code);
      } else if (code != 0) {
        out.writeCharCode(0xfffd);
      }
      previous = code;
    }
    return out.toString().trim();
  }
}
