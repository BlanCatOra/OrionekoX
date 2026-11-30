import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart' show InputStream;

/// 读取 MS-CFB 的目录与具名数据流。调用方持有输入流。
final class OxLegacyCompoundFile {
  OxLegacyCompoundFile(this._input) : _length = _input.totalLength {
    final header = _slice(0, 512);
    const signature = [0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1];
    for (var i = 0; i < signature.length; i++) {
      if (header.getUint8(i) != signature[i]) throw _invalid;
    }
    _version = _word(header, 26);
    final shift = _word(header, 30);
    if (_length > maxFileBytes ||
        !((_version == 3 && shift == 9) || (_version == 4 && shift == 12)) ||
        _word(header, 28) != 0xfffe ||
        _word(header, 32) != 6 ||
        _dword(header, 56) != _miniCutoff) {
      throw _invalid;
    }
    _sectorBytes = 1 << shift;
    if (_length % _sectorBytes != 0 || _length < _sectorBytes * 3) {
      throw _invalid;
    }
    _sectorCount = _length ~/ _sectorBytes - 1;
    _used = Uint8List(_sectorCount);
    _fat = _readFat(header);
    final directoryCount = _dword(header, 40);
    if (_version == 3 && directoryCount != 0) throw _invalid;
    final directory = _chain(
      _dword(header, 48),
      _fat,
      _used,
      limit: _maxDirectoryEntries * 128 ~/ _sectorBytes,
      exact: _version == 4 ? directoryCount : null,
    );
    if (directory.isEmpty) throw _invalid;
    _entries = [
      for (final (index, id) in directory.indexed)
        ..._directoryEntries(_sector(id), index * (_sectorBytes ~/ 128)),
    ];
    _parents = Uint32List(_entries.length);
    final root = _entries.first;
    if (root == null ||
        root.type != _rootType ||
        root.left != _free ||
        root.right != _free) {
      throw _invalid;
    }
    _root = root;
    _miniFatStart = _dword(header, 60);
    _miniFatCount = _dword(header, 64);
    if (_miniFatCount > _sectorCount) throw _invalid;
  }

  static const maxFileBytes = 128 * 1024 * 1024;
  static const _maxDirectoryEntries = 65536;
  static const _miniSectorBytes = 64;
  static const _miniCutoff = 4096;
  static const _storageType = 1;
  static const _streamType = 2;
  static const _rootType = 5;
  static const _free = 0xffffffff;
  static const _end = 0xfffffffe;
  static const _fatSector = 0xfffffffd;
  static const _difatSector = 0xfffffffc;
  static const _invalid = FormatException('旧版 Office 复合文件的目录或数据流损坏。');

  final InputStream _input;
  final int _length;
  late final int _version, _sectorBytes, _sectorCount;
  late final int _miniFatStart, _miniFatCount;
  late final Uint8List _used;
  late final Uint32List _fat;
  late final Uint32List _parents;
  late final List<_Entry?> _entries;
  late final _Entry _root;
  final _children = <int, Map<String, _Entry>>{};
  final _streams = <int, List<int>>{};
  ({Uint32List fat, Uint8List used, List<int> root})? _mini;

  bool hasStream(List<String> path) => _stream(path) != null;

  /// 只读取指定存储路径下的流。流大小在分配输出缓冲区前校验。
  Uint8List? readStream(List<String> path, {required int maxBytes}) {
    final entry = _stream(path);
    if (entry == null) return null;
    if (entry.size > maxBytes) {
      throw const FormatException('旧版 Office 数据流超过读取上限。');
    }
    if (entry.size == 0) {
      if (entry.start != _end && entry.start != _free) throw _invalid;
      return Uint8List(0);
    }
    final mini = entry.size < _miniCutoff ? (_mini ??= _readMiniTable()) : null;
    final width = mini == null ? _sectorBytes : _miniSectorBytes;
    final count = (entry.size + width - 1) ~/ width;
    final ids = _streams.putIfAbsent(
      entry.index,
      () => _chain(
        entry.start,
        mini?.fat ?? _fat,
        mini?.used ?? _used,
        limit: count,
        exact: count,
      ),
    );

    final output = Uint8List(entry.size);
    var written = 0;
    for (final id in ids) {
      final amount = math.min(width, output.length - written);
      final int offset;
      if (mini == null) {
        offset = (id + 1) * _sectorBytes;
      } else {
        final start = id * _miniSectorBytes;
        final regular = mini.root[start ~/ _sectorBytes];
        offset = (regular + 1) * _sectorBytes + start % _sectorBytes;
      }
      final bytes = _slice(offset, amount);
      output.setRange(written, written + amount, Uint8List.sublistView(bytes));
      written += amount;
    }
    return output;
  }

  _Entry? _stream(List<String> path) {
    if (path.isEmpty || path.length > 32) return null;
    var parent = _root;
    final parents = <int>{0};
    for (final (index, component) in path.indexed) {
      final entries = _children.putIfAbsent(
        parent.index,
        () => _storageChildren(parent),
      );
      final entry = entries[component.toUpperCase()];
      if (entry == null) return null;
      if (index == path.length - 1) {
        return entry.type == _streamType ? entry : null;
      }
      if (entry.type != _storageType) return null;
      if (!parents.add(entry.index)) throw _invalid;
      parent = entry;
    }
    return null;
  }

  Map<String, _Entry> _storageChildren(_Entry parent) {
    final entries = <String, _Entry>{};
    final pending = [parent.child];
    final seen = <int>{};
    while (pending.isNotEmpty) {
      final index = pending.removeLast();
      if (index == _free) continue;
      if (index == 0 ||
          index == parent.index ||
          index >= _entries.length ||
          !seen.add(index)) {
        throw _invalid;
      }
      final entry = _entries[index];
      if (entry == null ||
          entry.type == _rootType ||
          (entry.type == _streamType && entry.child != _free) ||
          (_parents[index] != 0 && _parents[index] != parent.index + 1)) {
        throw _invalid;
      }
      _parents[index] = parent.index + 1;
      final name = entry.name.toUpperCase();
      if (entries.containsKey(name)) throw _invalid;
      entries[name] = entry;
      pending.addAll([entry.left, entry.right]);
    }
    return entries;
  }

  List<int> _chain(
    int first,
    Uint32List table,
    Uint8List used, {
    required int limit,
    int? exact,
  }) {
    final ids = <int>[];
    for (var id = first; id != _end; id = table[id]) {
      if (id >= used.length ||
          id >= table.length ||
          ids.length >= limit ||
          used[id] != 0) {
        throw _invalid;
      }
      used[id] = 1;
      ids.add(id);
    }
    if (exact != null && exact != ids.length) throw _invalid;
    return ids;
  }

  Uint32List _readFat(ByteData header) {
    final fatCount = _dword(header, 44);
    final difatCount = _dword(header, 72);
    final entriesPerSector = _sectorBytes ~/ 4;
    if (fatCount == 0 ||
        fatCount + difatCount > _sectorCount ||
        fatCount * entriesPerSector < _sectorCount) {
      throw _invalid;
    }

    final fatSectors = <int>[];
    final difatSectors = <int>[];
    void claim(int id, List<int> sectors) {
      if (id >= _sectorCount || _used[id] != 0) throw _invalid;
      _used[id] = 1;
      sectors.add(id);
    }

    void readIds(ByteData data, int start, int count) {
      for (var i = 0; i < count; i++) {
        final id = _dword(data, start + i * 4);
        if (id == _free) continue;
        if (fatSectors.length == fatCount) throw _invalid;
        claim(id, fatSectors);
      }
    }

    readIds(header, 76, 109);
    var nextDifat = _dword(header, 68);
    for (var i = 0; i < difatCount; i++) {
      claim(nextDifat, difatSectors);
      final data = _sector(nextDifat);
      readIds(data, 0, entriesPerSector - 1);
      nextDifat = _dword(data, _sectorBytes - 4);
    }
    // LibreOffice 在最后一个 DIFAT 扇区也写入 FREESECT；实际扇区数仍按头部校验。
    if (fatSectors.length != fatCount ||
        (nextDifat != _end && nextDifat != _free)) {
      throw _invalid;
    }

    final fat = _table(fatSectors, _sectorCount);
    for (final id in fatSectors) {
      if (fat[id] != _fatSector) throw _invalid;
    }
    for (final id in difatSectors) {
      if (fat[id] != _difatSector) throw _invalid;
    }
    return fat;
  }

  ({Uint32List fat, Uint8List used, List<int> root}) _readMiniTable() {
    if (_root.size == 0 ||
        _root.size % _miniSectorBytes != 0 ||
        _root.size > _length) {
      throw _invalid;
    }
    final miniCount = _root.size ~/ _miniSectorBytes;
    final count = (_root.size + _sectorBytes - 1) ~/ _sectorBytes;
    final root = _chain(_root.start, _fat, _used, limit: count, exact: count);
    final minifat = _chain(
      _miniFatStart,
      _fat,
      _used,
      limit: _miniFatCount,
      exact: _miniFatCount,
    );
    if (minifat.length * (_sectorBytes ~/ 4) < miniCount) throw _invalid;
    return (
      fat: _table(minifat, miniCount),
      used: Uint8List(miniCount),
      root: root,
    );
  }

  Uint32List _table(List<int> ids, int count) {
    final result = Uint32List(count);
    var offset = 0;
    for (final id in ids) {
      if (offset == count) break;
      final data = _sector(id);
      for (var p = 0; p < _sectorBytes && offset < count; p += 4) {
        result[offset++] = _dword(data, p);
      }
    }
    return result;
  }

  Iterable<_Entry?> _directoryEntries(ByteData data, int firstIndex) sync* {
    for (var p = 0; p < _sectorBytes; p += 128) {
      final index = firstIndex + p ~/ 128;
      final type = data.getUint8(p + 66);
      if (type == 0) {
        yield null;
        continue;
      }
      final size = _word(data, p + 64);
      if (!const {_storageType, _streamType, _rootType}.contains(type) ||
          size < 2 ||
          size > 64 ||
          size.isOdd ||
          _word(data, p + size - 2) != 0) {
        throw _invalid;
      }
      final name = String.fromCharCodes([
        for (var i = 0; i < size - 2; i += 2) _word(data, p + i),
      ]);
      if (name.isEmpty || _unsafeName.hasMatch(name)) throw _invalid;
      final low = _dword(data, p + 120);
      final high = _version == 4 ? _dword(data, p + 124) : 0;
      // 文件上限小于 4 GiB，过大的 64 位长度统一交给读流的限额校验。
      yield (
        index: index,
        name: name,
        type: type,
        left: _dword(data, p + 68),
        right: _dword(data, p + 72),
        child: _dword(data, p + 76),
        start: _dword(data, p + 116),
        size: high == 0 ? low : maxFileBytes + 1,
      );
    }
  }

  ByteData _sector(int id) => _slice((id + 1) * _sectorBytes, _sectorBytes);

  ByteData _slice(int offset, int size) {
    if (offset < 0 || size > _length - offset) throw _invalid;
    final bytes = _input.subset(position: offset, length: size).toUint8List();
    if (bytes.length != size) throw _invalid;
    return ByteData.sublistView(bytes);
  }

  static final _unsafeName = RegExp(r'[/\\:!\x00]');
  static int _word(ByteData data, int p) => data.getUint16(p, Endian.little);
  static int _dword(ByteData data, int p) => data.getUint32(p, Endian.little);
}

typedef _Entry = ({
  int index,
  String name,
  int type,
  int left,
  int right,
  int child,
  int start,
  int size,
});
