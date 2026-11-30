import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart' show Digest, sha256;
import 'package:xml/xml.dart';
import 'package:xml/xml_events.dart';

import 'ox_legacy_excel.dart';
import 'ox_legacy_powerpoint.dart';
import 'ox_legacy_word.dart';
import 'ox_native_archive.dart';
import 'ox_workspace_store.dart' show OxWorkspaceFileKind, OxWorkspaceOriginal;

final class OxDocumentSection {
  const OxDocumentSection({
    required this.location,
    required this.text,
    this.memberPath,
    this.page,
  });

  final String location;
  final String text;
  final String? memberPath;
  final int? page;
}

final class OxExtractedDocument {
  OxExtractedDocument({
    required Iterable<OxDocumentSection> sections,
    required this.partial,
  }) : sections = List.unmodifiable(sections);

  final List<OxDocumentSection> sections;
  final bool partial;
}

/// 从已选附件提取正文和位置。同步读取适合在 isolate 中执行。
abstract final class OxDocumentExtract {
  static bool supportsName(String name) => _DocumentKind.of(name) != null;

  static OxExtractedDocument read({
    required String path,
    required String name,
    int expectedBytes = -1,
    String expectedSha = '',
  }) {
    final kind = _DocumentKind.of(name);
    if (kind == null) throw const FormatException('无法预览这种文档格式。');
    final file = File(path);
    final before = file.statSync();
    if (before.type != FileSystemEntityType.file) {
      throw const FormatException('本机找不到可预览的文件。');
    }
    if (before.size > OxWorkspaceOriginal.documentFileLimit) {
      throw const FormatException('文档提取上限为 128 MiB。');
    }
    if (expectedBytes >= 0 && expectedBytes != before.size) throw _changed;
    final input = InputFileStream(path, bufferSize: _fileChunkBytes);
    try {
      if (input.length != before.size) throw _changed;
      if (expectedSha.isNotEmpty) _verifyDigest(input, expectedSha);
      final extraction = _Extraction();
      if (kind.nativeFormat case final format?) {
        extraction.readNative(
          (budget, timeout) => OxNativeArchive.openPath(
            file.absolute.path,
            expectedBytes: before.size,
            format: format,
            byteBudget: budget,
            timeoutMs: timeout,
          ),
        );
      } else {
        extraction.extract(input, kind);
      }
      final after = file.statSync();
      if (after.type != before.type ||
          after.size != before.size ||
          after.changed != before.changed ||
          after.modified != before.modified) {
        throw _changed;
      }
      return OxExtractedDocument(
        sections: extraction.sections,
        partial: extraction.partial,
      );
    } finally {
      input.closeSync();
    }
  }

  static void _verifyDigest(InputFileStream input, String expected) {
    String? actual;
    final sink = sha256.startChunkedConversion(
      ChunkedConversionSink<Digest>.withCallback(
        (digests) => actual = digests.single.toString(),
      ),
    );
    final buffer = Uint8List(_fileChunkBytes);
    while (!input.isEOS) {
      final count = input.readInto(buffer, 0, buffer.length);
      if (count <= 0) throw _changed;
      sink.add(Uint8List.sublistView(buffer, 0, count));
    }
    sink.close();
    if (actual != expected) throw _changed;
    input.reset();
  }
}

enum _DocumentKind {
  doc,
  docx,
  ppt,
  pptx,
  xls,
  xlsx,
  odt,
  odp,
  ods,
  zip,
  tar,
  tgz,
  txz,
  tbz2,
  sevenZip,
  rar;

  bool get office => switch (this) {
    doc || docx || ppt || pptx || xls || xlsx || odt || odp || ods => true,
    _ => false,
  };

  OxNativeArchiveFormat? get nativeFormat => switch (this) {
    sevenZip => OxNativeArchiveFormat.sevenZip,
    rar => OxNativeArchiveFormat.rar,
    _ => null,
  };

  static _DocumentKind? of(String name) {
    final lower = name.toLowerCase();
    switch (OxWorkspaceFileKind.archiveSuffix(lower)) {
      case 'zip':
        return zip;
      case 'tar':
        return tar;
      case 'tar.gz' || 'tgz':
        return tgz;
      case 'tar.xz' || 'txz':
        return txz;
      case 'tar.bz2' || 'tbz' || 'tbz2':
        return tbz2;
      case '7z':
        return sevenZip;
      case 'rar':
        return rar;
    }
    return switch (_extension(lower)) {
      'doc' => doc,
      'docx' => docx,
      'ppt' => ppt,
      'pptx' => pptx,
      'xls' => xls,
      'xlsx' => xlsx,
      'odt' => odt,
      'odp' => odp,
      'ods' => ods,
      _ => null,
    };
  }
}

String _extension(String name) {
  final dot = name.lastIndexOf('.');
  return dot > name.lastIndexOf('/') ? name.substring(dot + 1) : '';
}

const _fileChunkBytes = 256 * 1024;
const _maxExpandedBytes = 32 * 1024 * 1024;
const _maxOfficeBytes = 8 * 1024 * 1024;
const _maxXmlBytes = 4 * 1024 * 1024;
const _maxPlainBytes = 2 * 1024 * 1024;
const _maxArchiveEntries = 8192;
const _maxArchiveDepth = 4;
const _maxMemberPath = 512;
const _maxSections = 2048;
const _maxCharacters = 1024 * 1024;
const _nativeTimeoutMs = 30000;
const _entryLimit = FormatException('文档归档成员超过读取上限。');
const _readLimit = FormatException('归档已达到本次读取上限。');
const _invalidArchive = FormatException('文件归档结构损坏或格式不符。');
const _invalidOffice = FormatException('Office 文档缺少有效的正文数据。');
const _changed = FormatException('本机文件已更改，请重新选择附件。');
final _unsafePath = RegExp(r'[:\\\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]');
final _nonText = RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]');
final _cellAddress = RegExp(r'^([A-Z]{1,3})([1-9][0-9]{0,6})$');
final _sheetEscapes = RegExp(r'_x([0-9A-Fa-f]{4})_');

final class _Extraction {
  final sections = <OxDocumentSection>[];
  bool partial = false;
  int _availableBytes = _maxExpandedBytes;
  int _availableCharacters = _maxCharacters;
  int _availableOdfSpaces = _maxCharacters;
  int _entries = 0;
  final _elapsed = Stopwatch()..start();

  bool get full => sections.length >= _maxSections || _availableCharacters == 0;
  int get availableCharacters => _availableCharacters;

  String spaces(int count) {
    final length = count.clamp(0, _availableOdfSpaces);
    _availableOdfSpaces -= length;
    if (length != count) partial = true;
    return ' ' * length;
  }

  void recordEntry() {
    if (_entries == _maxArchiveEntries) throw _entryLimit;
    _entries++;
  }

  void add(String location, String text, {String? member, int? page}) {
    if (full) {
      partial = true;
      return;
    }
    var content = text.replaceAll(_nonText, '\uFFFD');
    if (content.length > _availableCharacters) {
      var end = _availableCharacters;
      if ((content.codeUnitAt(end - 1) & 0xfc00) == 0xd800) end--;
      content = content.substring(0, end);
      partial = true;
      _availableCharacters = 0;
    } else {
      _availableCharacters -= content.length;
    }
    sections.add(
      OxDocumentSection(
        location: location,
        text: content,
        memberPath: member,
        page: page,
      ),
    );
  }

  Uint8List readMember(_Member member, int maxBytes) {
    final load = member.load;
    if (load == null ||
        member.bytes < 0 ||
        member.bytes > maxBytes ||
        (!member.reserved && member.bytes > _availableBytes)) {
      throw const FormatException('文档归档成员不可读取或超过读取上限。');
    }
    if (!member.reserved) _availableBytes -= member.bytes;
    try {
      final bytes = load();
      if (bytes.length != member.bytes) throw _invalidArchive;
      return bytes;
    } on FormatException {
      throw _invalidArchive;
    } on RangeError {
      throw _invalidArchive;
    }
  }

  void extract(
    InputStream input,
    _DocumentKind kind, {
    String? member,
    int depth = 1,
  }) {
    if (kind.nativeFormat case final format?) {
      readNative(
        (budget, timeout) => OxNativeArchive.openBytes(
          input.toUint8List(),
          format: format,
          byteBudget: budget,
          timeoutMs: timeout,
        ),
        member: member,
        depth: depth,
      );
      return;
    }
    final legacy = switch (kind) {
      _DocumentKind.doc => OxLegacyWord.read(input),
      _DocumentKind.ppt => OxLegacyPowerPoint.read(input),
      _DocumentKind.xls => OxLegacyExcel.read(input),
      _ => null,
    };
    if (legacy != null) {
      partial |= legacy.partial;
      for (final section in legacy.sections) {
        add(section.location, section.text, member: member, page: section.page);
      }
      return;
    }
    final package = _Package(this);
    if (kind.office || kind == _DocumentKind.zip) {
      package.readZip(input);
    } else {
      package.readTar(kind == _DocumentKind.tar ? input : _unwrap(input, kind));
    }
    if (!kind.office) {
      for (final entry in package.members.entries) {
        if (full) {
          partial = true;
          break;
        }
        final path = _childPath(member, entry.key);
        if (path != null) _archiveSection(entry.key, path, entry.value, depth);
      }
      return;
    }

    final office = _Office(this, package, member);
    switch (kind) {
      case _DocumentKind.docx:
        office.word();
      case _DocumentKind.pptx:
        office.presentation();
      case _DocumentKind.xlsx:
        office.workbook();
      case _DocumentKind.odt || _DocumentKind.odp || _DocumentKind.ods:
        office.openDocument(kind);
      case _DocumentKind.doc ||
          _DocumentKind.ppt ||
          _DocumentKind.xls ||
          _DocumentKind.zip ||
          _DocumentKind.tar ||
          _DocumentKind.tgz ||
          _DocumentKind.txz ||
          _DocumentKind.tbz2 ||
          _DocumentKind.sevenZip ||
          _DocumentKind.rar:
        break;
    }
  }

  String? _childPath(String? parent, String name) {
    final path = parent == null ? name : '$parent :: $name';
    if (path.length <= _maxMemberPath) return path;
    partial = true;
    return null;
  }

  void readNative(
    OxNativeArchive Function(int budget, int timeout) open, {
    String? member,
    int depth = 1,
  }) {
    final timeout = _nativeTimeoutMs - _elapsed.elapsedMilliseconds;
    if (_availableBytes <= 0 || timeout <= 0) throw _readLimit;
    final OxNativeArchive reader;
    try {
      reader = open(_availableBytes, timeout);
    } on OxNativeArchiveException catch (error) {
      throw _nativeFailure(error);
    }
    final sectionCount = sections.length;
    OxNativeArchiveException? stopped;
    try {
      try {
        _scanNative(reader, member, depth);
      } on OxNativeArchiveException catch (error) {
        stopped = error;
      }
      try {
        reader.verifySource();
      } on OxNativeArchiveException catch (error) {
        if (error.code == OxNativeArchiveError.changed) throw _changed;
        stopped ??= error;
      }
    } finally {
      reader.close();
    }
    if (stopped != null) {
      if (stopped.code == OxNativeArchiveError.changed ||
          sections.length == sectionCount) {
        throw _nativeFailure(stopped);
      }
      partial = true;
    }
  }

  void _scanNative(OxNativeArchive reader, String? parent, int depth) {
    final names = <String>{};
    final duplicates = <String>{};
    while (!full && _entries < _maxArchiveEntries) {
      final entry = reader.next();
      if (entry == null) return;
      recordEntry();
      if (entry.size > _availableBytes) break;
      // 固实归档会读过略去的成员，统一从全树的展开额度中扣除。
      _availableBytes -= entry.size;
      final directory = entry.kind == OxNativeArchiveEntryKind.directory;
      if (directory && const {'.', './'}.contains(entry.name)) continue;
      final name = _memberPath(entry.name, folder: directory);
      if (name == null) {
        partial = true;
        continue;
      }
      final path = _childPath(parent, name);
      if (path == null) continue;
      if (!names.add(path)) {
        if (duplicates.add(path)) {
          sections.removeWhere(
            (section) =>
                section.memberPath == path ||
                section.memberPath?.startsWith('$path :: ') == true,
          );
        }
        partial = true;
        continue;
      }
      final regular = entry.kind == OxNativeArchiveEntryKind.regular;
      _archiveSection(
        name,
        path,
        _Member(
          entry.size,
          regular ? () => reader.readCurrent(byteBudget: entry.size) : null,
          reserved: true,
        ),
        depth,
      );
    }
    partial = true;
  }

  static FormatException _nativeFailure(OxNativeArchiveException error) =>
      error.code == OxNativeArchiveError.changed
      ? _changed
      : FormatException(error.message);

  InputStream _unwrap(InputStream input, _DocumentKind kind) {
    final limit = _availableBytes;
    if (limit == 0) throw _invalidArchive;
    final output = OutputMemoryStream();
    try {
      final valid = switch (kind) {
        _DocumentKind.tgz => const GZipDecoder().decodeStream(
          input,
          output,
          verify: true,
          maxOutputSize: limit,
        ),
        _DocumentKind.txz =>
          XZDecoder(
            maxDictionarySize: _maxExpandedBytes,
            maxPreallocateSize: 0,
          ).decodeStream(
            _XzInput(input),
            output,
            verify: true,
            maxOutputSize: limit,
          ),
        _DocumentKind.tbz2 => BZip2Decoder().decodeStream(
          input,
          output,
          verify: true,
          maxOutputSize: limit,
        ),
        _ => false,
      };
      if (!valid || !input.isEOS) throw _invalidArchive;
      return InputMemoryStream(output.getBytes());
    } on FormatException {
      throw _invalidArchive;
    } on RangeError {
      throw _invalidArchive;
    } finally {
      // 损坏的数据也可能已解出内容，占用本次提取的共同额度。
      _availableBytes -= output.length;
    }
  }

  void _archiveSection(String name, String path, _Member entry, int depth) {
    final kind = _DocumentKind.of(name);
    if (kind != null && (kind.office || entry.load != null)) {
      if (!kind.office) add(path, '', member: path);
      if (full ||
          _entries == _maxArchiveEntries ||
          (!kind.office && depth == _maxArchiveDepth)) {
        partial = true;
        if (kind.office) add(path, '', member: path);
        return;
      }
      final previousCount = sections.length;
      try {
        extract(
          InputMemoryStream(
            readMember(
              entry,
              kind.office ? _maxOfficeBytes : _maxExpandedBytes,
            ),
          ),
          kind,
          member: path,
          depth: depth + 1,
        );
      } on FormatException {
        partial = true;
      }
      if (kind.office && sections.length == previousCount) {
        add(path, '', member: path);
      }
      return;
    }

    final lower = name.toLowerCase();
    final extension = _extension(lower);
    final knownText =
        _textExtensions.contains(extension) ||
        _textNames.contains(lower.split('/').last);
    final inspect =
        entry.load != null &&
        kind == null &&
        !_binaryExtensions.contains(extension) &&
        (knownText || entry.bytes <= 64 * 1024);
    var text = '';
    if (inspect) {
      try {
        final decoded = _decode(readMember(entry, _maxPlainBytes));
        if (_nonText.hasMatch(decoded)) {
          if (knownText) partial = true;
        } else {
          text = decoded;
        }
      } on FormatException {
        if (knownText) partial = true;
      }
    }
    add(path, text, member: path);
  }
}

// archive 4.7.1 的同步 XZ 解码器在每块前探测一字节，并保留块大小到流末尾。
// 限制探测次数，使零输出块和填充也受限。
final class _XzInput extends InputStream {
  _XzInput(this._input) : super(byteOrder: _input.byteOrder);

  final InputStream _input;
  int _probes = 0;

  @override
  InputStream peekBytes(int count, {int offset = 0}) {
    if (++_probes > 4 * _maxArchiveEntries) throw _entryLimit;
    return super.peekBytes(count, offset: offset);
  }

  @override
  int get position => _input.position;
  @override
  set position(int value) => _input.position = value;
  @override
  int get length => _input.length;
  @override
  bool get isEOS => _input.isEOS;
  @override
  bool open() => _input.open();
  @override
  Future<void> close() => _input.close();
  @override
  void closeSync() => _input.closeSync();
  @override
  void reset() => _input.reset();
  @override
  void setPosition(int value) => _input.setPosition(value);
  @override
  void rewind([int length = 1]) => _input.rewind(length);
  @override
  void skip(int length) => _input.skip(length);
  @override
  int readByte() => _input.readByte();
  @override
  Uint8List toUint8List() => _input.toUint8List();
  @override
  InputStream subset({int? position, int? length, int? bufferSize}) =>
      _input.subset(position: position, length: length, bufferSize: bufferSize)
        ..byteOrder = byteOrder;
}

const _textNames = {
  'readme',
  'license',
  'licence',
  'notice',
  'changes',
  'makefile',
  'dockerfile',
};

const _textExtensions = {
  'txt',
  'log',
  'md',
  'markdown',
  'rst',
  'adoc',
  'csv',
  'tsv',
  'json',
  'jsonl',
  'ndjson',
  'yaml',
  'yml',
  'toml',
  'ini',
  'conf',
  'cfg',
  'xml',
  'html',
  'htm',
  'css',
  'svg',
  'tex',
  'sql',
  'py',
  'sh',
  'bash',
  'zsh',
  'c',
  'cpp',
  'h',
  'hpp',
  'rs',
  'go',
  'java',
  'kt',
  'js',
  'ts',
  'dart',
  'swift',
  'properties',
  'gitignore',
  'editorconfig',
  'env',
};

const _binaryExtensions = {
  'png',
  'jpg',
  'jpeg',
  'gif',
  'webp',
  'bmp',
  'ico',
  'avif',
  'heic',
  'tiff',
  'pdf',
  'bin',
  'exe',
  'dll',
  'so',
  'jar',
  'class',
  'ttf',
  'otf',
  'woff',
  'woff2',
  'gz',
  'xz',
  'bz2',
  'zst',
  'rar',
  '7z',
  'mp3',
  'wav',
  'flac',
  'ogg',
  'mp4',
  'mkv',
  'mov',
  'iso',
};

final class _Member {
  const _Member(this.bytes, this.load, {this.reserved = false});

  final int bytes;
  final Uint8List Function()? load;
  final bool reserved;
}

final class _Package {
  _Package(this.extraction);

  final _Extraction extraction;
  final members = <String, _Member>{};
  final _duplicates = <String>{};

  void _add(String name, _Member member) {
    if (_duplicates.contains(name)) return;
    if (members.containsKey(name)) {
      _duplicates.add(name);
      members.remove(name);
      extraction.partial = true;
    } else {
      members[name] = member;
    }
  }

  void readZip(InputStream input) {
    final directory = ZipDirectory();
    final localOffsets = <int, String>{};
    try {
      for (final header in directory.headers(input, verify: true)) {
        extraction.recordEntry();
        final mode = (header.externalFileAttributes >> 16) & 0xf000;
        final folder =
            mode == 0x4000 ||
            (header.externalFileAttributes & 0x10) != 0 ||
            header.filename.endsWith('/');
        final name = _memberPath(header.filename, folder: folder);
        if (name == null || header.diskNumberStart != 0) {
          extraction.partial = true;
          continue;
        }
        final earlier = localOffsets[header.localHeaderOffset];
        if (earlier != null) {
          _duplicates.add(earlier);
          _duplicates.add(name);
          members.remove(earlier);
          members.remove(name);
          extraction.partial = true;
          continue;
        }
        localOffsets[header.localHeaderOffset] = name;
        if (folder || (mode != 0 && mode != 0x8000)) {
          _add(name, const _Member(0, null));
        } else {
          _add(name, _Member(header.uncompressedSize, () => _zipData(header)));
        }
      }
    } on FormatException catch (error) {
      _stop(error);
    } on RangeError catch (error) {
      _stop(error);
    }
    if (directory.filePosition < 0 ||
        directory.numberOfThisDisk != 0 ||
        directory.diskWithTheStartOfTheCentralDirectory != 0 ||
        directory.totalCentralDirectoryEntries !=
            directory.totalCentralDirectoryEntriesOnThisDisk) {
      throw _invalidArchive;
    }
  }

  static Uint8List _zipData(ZipFileHeader header) {
    if ((header.generalPurposeBitFlag & 0x41) != 0 ||
        !const {0, 8}.contains(header.compressionMethod)) {
      throw _invalidArchive;
    }
    final file = header.file;
    if (file == null ||
        file.flags != header.generalPurposeBitFlag ||
        file.crc32 != header.crc32 ||
        file.compressedSize != header.compressedSize ||
        file.uncompressedSize != header.uncompressedSize ||
        file.compressionMethod !=
            (header.compressionMethod == 0
                ? CompressionType.none
                : CompressionType.deflate)) {
      throw _invalidArchive;
    }
    file.verify = true;
    file.throwOnError = true;
    final output = OutputMemoryStream(size: file.uncompressedSize);
    file.decompress(output);
    return output.getBytes();
  }

  void readTar(InputStream input) {
    try {
      TarDecoder().decodeStream(
        input,
        verify: true,
        keepEntries: false,
        callback: (file) {
          extraction.recordEntry();
          if (file.isDirectory && const {'.', './'}.contains(file.name)) return;
          final name = _memberPath(file.name, folder: file.isDirectory);
          if (name == null) {
            extraction.partial = true;
            return;
          }
          final readable =
              file.isFile && !file.isSymbolicLink && !file.isHardLink;
          _add(name, _Member(file.size, readable ? () => file.content : null));
        },
      );
    } on FormatException catch (error) {
      _stop(error);
    } on RangeError catch (error) {
      _stop(error);
    }
  }

  void _stop(Object error) {
    if (members.isEmpty && !identical(error, _entryLimit)) {
      throw _invalidArchive;
    }
    extraction.partial = true;
  }
}

String? _memberPath(String raw, {required bool folder}) {
  var name = raw;
  if (name.startsWith('./')) name = name.substring(2);
  if (folder && name.endsWith('/')) name = name.substring(0, name.length - 1);
  if (name.isEmpty ||
      name.length > _maxMemberPath ||
      _unsafePath.hasMatch(name)) {
    return null;
  }
  final parts = name.split('/');
  if (parts.length > 64 ||
      parts.any((part) => const {'', '.', '..'}.contains(part))) {
    return null;
  }
  return folder ? '$name/' : name;
}

String _decode(Uint8List bytes) {
  if (bytes.length < 2) return utf8.decode(bytes);
  final bom = (bytes[0] << 8) | bytes[1];
  if (bom != 0xfffe && bom != 0xfeff) return utf8.decode(bytes);
  if (bytes.length.isOdd) throw const FormatException('文档文本编码无效。');
  final order = bom == 0xfffe ? Endian.little : Endian.big;
  final data = ByteData.sublistView(bytes);
  final text = StringBuffer();
  for (var offset = 2; offset < bytes.length; offset += 2) {
    final unit = data.getUint16(offset, order);
    if (unit >= 0xd800 && unit <= 0xdbff) {
      offset += 2;
      if (offset >= bytes.length) throw const FormatException('文档文本编码无效。');
      final low = data.getUint16(offset, order);
      if (low < 0xdc00 || low > 0xdfff) {
        throw const FormatException('文档文本编码无效。');
      }
      text.writeCharCode(0x10000 + ((unit - 0xd800) << 10) + (low - 0xdc00));
    } else {
      if (unit >= 0xdc00 && unit <= 0xdfff) {
        throw const FormatException('文档文本编码无效。');
      }
      text.writeCharCode(unit);
    }
  }
  return text.toString();
}

Iterable<XmlEvent> _xmlEvents(String text) sync* {
  var count = 0;
  var depth = 0;
  for (final event in parseEvents(
    text,
    validateDocument: true,
    validateNesting: true,
    withNamespace: true,
  )) {
    if (++count > 160000 || event is XmlDoctypeEvent) throw _invalidOffice;
    if (event is XmlStartElementEvent) {
      if (depth >= 64 || event.attributes.length > 128) throw _invalidOffice;
      if (!event.isSelfClosing) depth++;
    } else if (event is XmlEndElementEvent) {
      depth--;
    }
    yield event;
  }
}

final class _XmlTree implements Sink<List<XmlNode>> {
  final nodes = <XmlNode>[];

  @override
  void add(List<XmlNode> data) => nodes.addAll(data);

  @override
  void close() {}
}

XmlElement _parseXml(String source) {
  final tree = _XmlTree();
  final decoder = const XmlNodeDecoder().startChunkedConversion(tree);
  final batch = <XmlEvent>[];
  for (final event in _xmlEvents(source)) {
    batch.add(event);
    if (batch.length == 256) {
      decoder.add(batch);
      batch.clear();
    }
  }
  decoder.add(batch);
  decoder.close();
  return XmlDocument(tree.nodes).rootElement;
}

const _transitional = 'http://schemas.openxmlformats.org';
const _strict = 'http://purl.oclc.org/ooxml';
const _word = {
  '$_transitional/wordprocessingml/2006/main',
  '$_strict/wordprocessingml/main',
};
const _presentation = {
  '$_transitional/presentationml/2006/main',
  '$_strict/presentationml/main',
};
const _drawing = {
  '$_transitional/drawingml/2006/main',
  '$_strict/drawingml/main',
};
const _spreadsheet = {
  '$_transitional/spreadsheetml/2006/main',
  '$_strict/spreadsheetml/main',
};
const _relationships = {
  '$_transitional/package/2006/relationships',
  '$_strict/package/relationships',
};
const _officeRelationships = {
  '$_transitional/officeDocument/2006/relationships',
  '$_strict/officeDocument/relationships',
};
const _odf = 'urn:oasis:names:tc:opendocument:xmlns';
const _odfOffice = {'$_odf:office:1.0'};
const _odfText = {'$_odf:text:1.0'};
const _odfDrawing = {'$_odf:drawing:1.0'};
const _odfPresentation = {'$_odf:presentation:1.0'};
const _odfTable = {'$_odf:table:1.0'};
const _odfManifest = {'$_odf:manifest:1.0'};

bool _is(XmlElement node, String name, Set<String> namespaces) =>
    node.localName == name && namespaces.contains(node.name.namespaceUri);

XmlElement? _child(XmlElement node, String name, Set<String> namespaces) =>
    node.childElements.where((item) => _is(item, name, namespaces)).firstOrNull;

String? _relationshipId(XmlElement node) => node.attributes
    .where(
      (attribute) =>
          attribute.localName == 'id' &&
          _officeRelationships.contains(attribute.name.namespaceUri),
    )
    .firstOrNull
    ?.value;

final class _Office {
  _Office(this.extraction, this.package, this.member);

  final _Extraction extraction;
  final _Package package;
  final String? member;

  void _add(String location, String text, {int? page}) =>
      extraction.add(location, text, member: member, page: page);

  XmlElement _xml(String path, String name, Set<String> namespaces) {
    final part = package.members[path];
    if (part == null) throw _invalidOffice;
    final source = _decode(extraction.readMember(part, _maxXmlBytes));
    try {
      final root = _parseXml(source);
      if (!_is(root, name, namespaces)) throw _invalidOffice;
      return root;
    } on XmlException {
      throw _invalidOffice;
    } on StateError {
      throw _invalidOffice;
    }
  }

  T? _recover<T>(T Function() body) {
    try {
      return body();
    } on FormatException {
      extraction.partial = true;
      return null;
    }
  }

  Map<String, _Relation> _relations([String source = '']) {
    final slash = source.lastIndexOf('/');
    final path =
        '${source.substring(0, slash + 1)}_rels/${source.substring(slash + 1)}.rels';
    if (!package.members.containsKey(path)) return const {};
    final root = _xml(path, 'Relationships', _relationships);
    final result = <String, _Relation>{};
    final duplicate = <String>{};
    for (final item in root.childElements.where(
      (item) => _is(item, 'Relationship', _relationships),
    )) {
      final id = item.getAttribute('Id');
      final rawType = item.getAttribute('Type');
      if (id == null ||
          id.isEmpty ||
          rawType == null ||
          duplicate.contains(id)) {
        continue;
      }
      if (result.containsKey(id)) {
        result.remove(id);
        duplicate.add(id);
        extraction.partial = true;
        continue;
      }
      final type = _officeRelationships
          .where((prefix) => rawType.startsWith('$prefix/'))
          .map((prefix) => rawType.substring(prefix.length + 1))
          .firstOrNull;
      final mode = item.getAttribute('TargetMode');
      final target = item.getAttribute('Target');
      result[id] = _Relation(
        type,
        (mode == null || mode == 'Internal') && target != null
            ? _resolvePart(source, target, package)
            : null,
      );
    }
    return result;
  }

  String _mainPart(String conventional) {
    if (!package.members.containsKey('_rels/.rels') &&
        !package._duplicates.contains('_rels/.rels')) {
      if (!package.members.containsKey(conventional)) throw _invalidOffice;
      extraction.partial = true;
      return conventional;
    }
    final paths = _relations().values
        .where((item) => item.type == 'officeDocument')
        .toList();
    if (paths.length != 1 || paths.single.path == null) throw _invalidOffice;
    return paths.single.path!;
  }

  void word() {
    final root = _xml(_mainPart('word/document.xml'), 'document', _word);
    final body = _child(root, 'body', _word);
    if (body == null) throw _invalidOffice;
    var paragraph = 0;
    for (final node in _visibleWordElements(body)) {
      if (!_is(node, 'p', _word)) continue;
      paragraph++;
      if (extraction.full) {
        extraction.partial = true;
        break;
      }
      final buffer = StringBuffer();
      for (final run in _visibleWordElements(node, nestedParagraphs: false)) {
        if (!_word.contains(run.name.namespaceUri)) continue;
        switch (run.localName) {
          case 't':
            buffer.write(run.innerText);
          case 'tab':
            buffer.write('\t');
          case 'br' || 'cr':
            buffer.write('\n');
          case 'noBreakHyphen':
            buffer.write('\u2011');
          case 'softHyphen':
            buffer.write('\u00ad');
        }
      }
      final text = buffer.toString();
      if (text.trim().isNotEmpty) _add('第 $paragraph 段', text);
    }
  }

  void presentation() {
    final path = _mainPart('ppt/presentation.xml');
    final root = _xml(path, 'presentation', _presentation);
    final slides = _child(root, 'sldIdLst', _presentation);
    if (slides == null) return;
    final relations = _relations(path);
    final read = <String>{};
    var page = 0;
    for (final item in slides.childElements.where(
      (node) => _is(node, 'sldId', _presentation),
    )) {
      page++;
      if (extraction.full) {
        extraction.partial = true;
        break;
      }
      final relation = relations[_relationshipId(item)];
      final slidePath = relation?.type == 'slide' ? relation?.path : null;
      if (slidePath == null || !read.add(slidePath)) {
        extraction.partial = true;
        continue;
      }
      final slide = _recover(() => _xml(slidePath, 'sld', _presentation));
      if (slide == null) continue;
      _add('第 $page 张幻灯片', _drawingText(slide), page: page);
      final related = _recover(() => _relations(slidePath));
      final notes = related?.values
          .where((item) => item.type == 'notesSlide')
          .toList();
      if (notes == null || notes.isEmpty) continue;
      if (extraction.full) {
        extraction.partial = true;
        break;
      }
      final notePath = notes.length == 1 ? notes.single.path : null;
      if (notePath == null) {
        extraction.partial = true;
        continue;
      }
      final note = _recover(() => _xml(notePath, 'notes', _presentation));
      if (note == null) continue;
      final text = _drawingText(note, notes: true);
      if (text.trim().isNotEmpty) _add('第 $page 张幻灯片 · 备注', text, page: page);
    }
  }

  void workbook() {
    final path = _mainPart('xl/workbook.xml');
    final root = _xml(path, 'workbook', _spreadsheet);
    final sheets = _child(root, 'sheets', _spreadsheet);
    if (sheets == null) throw _invalidOffice;
    final relations = _relations(path);
    List<String>? shared;
    List<String> loadShared() => shared ??=
        _recover(() {
          final targets = relations.values
              .where((row) => row.type == 'sharedStrings')
              .toList();
          if (targets.length != 1 || targets.single.path == null) {
            throw _invalidOffice;
          }
          final root = _xml(targets.single.path!, 'sst', _spreadsheet);
          return root.childElements
              .where((item) => _is(item, 'si', _spreadsheet))
              .map(_sheetString)
              .toList(growable: false);
        }) ??
        const [];
    final read = <String>{};
    for (final item in sheets.childElements.where(
      (node) => _is(node, 'sheet', _spreadsheet),
    )) {
      if (extraction.full) {
        extraction.partial = true;
        break;
      }
      final name = item.getAttribute('name');
      final relation = relations[_relationshipId(item)];
      final sheetPath = relation?.type == 'worksheet' ? relation?.path : null;
      if (sheetPath == null ||
          !read.add(sheetPath) ||
          name == null ||
          name.isEmpty ||
          name.length > 128) {
        extraction.partial = true;
        continue;
      }
      final sheet = _recover(() => _xml(sheetPath, 'worksheet', _spreadsheet));
      if (sheet == null) continue;
      final data = _child(sheet, 'sheetData', _spreadsheet);
      if (data == null) {
        extraction.partial = true;
        continue;
      }
      _sheetRows(data, name, loadShared);
    }
  }

  void _sheetRows(
    XmlElement data,
    String name,
    List<String> Function() shared,
  ) {
    final before = extraction.sections.length;
    var previousRow = 0;
    for (final row in data.childElements.where(
      (node) => _is(node, 'row', _spreadsheet),
    )) {
      if (extraction.full) {
        extraction.partial = true;
        return;
      }
      final rawRow = row.getAttribute('r');
      final number = rawRow == null ? previousRow + 1 : int.tryParse(rawRow);
      if (number == null || number <= previousRow || number > 1048576) {
        extraction.partial = true;
        continue;
      }
      previousRow = number;
      var previousColumn = 0;
      final cells = StringBuffer();
      for (final cell in row.childElements.where(
        (node) => _is(node, 'c', _spreadsheet),
      )) {
        final reference = cell.getAttribute('r');
        final address = reference == null
            ? null
            : _cellAddress.firstMatch(reference);
        final index = reference == null
            ? previousColumn + 1
            : address == null || int.parse(address.group(2)!) != number
            ? null
            : _columnNumber(address.group(1)!);
        if (index == null || index <= previousColumn || index > 16384) {
          extraction.partial = true;
          continue;
        }
        previousColumn = index;
        final value = _cellValue(cell, shared);
        if (value == null || value.isEmpty) continue;
        if (cells.isNotEmpty) cells.write('\t');
        cells.write('${reference ?? '${_columnName(index)}$number'}: $value');
        if (cells.length > extraction.availableCharacters) break;
      }
      if (cells.isNotEmpty) _add('工作表 $name · 第 $number 行', cells.toString());
    }
    if (extraction.sections.length == before) _add('工作表 $name', '');
  }

  String? _cellValue(XmlElement cell, List<String> Function() shared) {
    final raw = _child(cell, 'v', _spreadsheet)?.innerText;
    switch (cell.getAttribute('t')) {
      case 'inlineStr':
        final inline = _child(cell, 'is', _spreadsheet);
        return inline == null ? null : _sheetString(inline);
      case 's':
        final index = int.tryParse(raw?.trim() ?? '');
        final table = shared();
        if (index == null || index < 0 || index >= table.length) {
          extraction.partial = true;
          return null;
        }
        return table[index];
      case 'b':
        if (raw == '0') return 'FALSE';
        if (raw == '1') return 'TRUE';
        extraction.partial = true;
        return null;
      case 'str':
        if (raw != null && raw.isNotEmpty) return _unescapeSheet(raw);
    }
    if (raw != null && raw.isNotEmpty) return raw;
    final formula = _child(cell, 'f', _spreadsheet)?.innerText;
    return formula == null || formula.isEmpty ? null : '=$formula';
  }

  void openDocument(_DocumentKind kind) {
    final bodyName = switch (kind) {
      _DocumentKind.odt => 'text',
      _DocumentKind.odp => 'presentation',
      _DocumentKind.ods => 'spreadsheet',
      _ => throw _invalidOffice,
    };
    if (_odfMime() != 'application/vnd.oasis.opendocument.$bodyName') {
      throw _invalidOffice;
    }
    final root = _xml('content.xml', 'document-content', _odfOffice);
    final body = _child(root, 'body', _odfOffice);
    final content = body == null ? null : _child(body, bodyName, _odfOffice);
    if (content == null) throw _invalidOffice;
    switch (kind) {
      case _DocumentKind.odt:
        _odfDocument(content);
      case _DocumentKind.odp:
        _odfSlides(content);
      case _DocumentKind.ods:
        _odfWorkbook(content);
      default:
        break;
    }
  }

  String? _odfMime() {
    final mime = package.members['mimetype'];
    if (mime != null) return ascii.decode(extraction.readMember(mime, 128));
    if (package._duplicates.contains('mimetype')) return null;
    final manifest = _xml('META-INF/manifest.xml', 'manifest', _odfManifest);
    final roots = manifest.childElements.where(
      (entry) =>
          _is(entry, 'file-entry', _odfManifest) &&
          _odfAttribute(entry, 'full-path', _odfManifest) == '/',
    );
    return roots.length == 1
        ? _odfAttribute(roots.single, 'media-type', _odfManifest)
        : null;
  }

  void _odfDocument(XmlElement body) {
    var position = 0;
    for (final paragraph in _odfParagraphs(body)) {
      if (extraction.full) {
        extraction.partial = true;
        break;
      }
      position++;
      final text = _odfInline(paragraph);
      if (text.trim().isNotEmpty) _add('第 $position 段', text);
    }
  }

  void _odfSlides(XmlElement body) {
    var page = 0;
    for (final slide in body.childElements.where(
      (node) => _is(node, 'page', _odfDrawing),
    )) {
      if (extraction.full) {
        extraction.partial = true;
        break;
      }
      page++;
      _add('第 $page 张幻灯片', _odfTextBlocks(slide), page: page);
      final notes = _child(slide, 'notes', _odfPresentation);
      if (notes != null) {
        final text = _odfTextBlocks(notes, notes: true);
        if (text.isNotEmpty) _add('第 $page 张幻灯片 · 备注', text, page: page);
      }
    }
  }

  void _odfWorkbook(XmlElement body) {
    for (final sheet in body.childElements.where(
      (node) => _is(node, 'table', _odfTable),
    )) {
      if (extraction.full) {
        extraction.partial = true;
        break;
      }
      final name = _odfAttribute(sheet, 'name', _odfTable);
      if (name == null || name.isEmpty || name.length > 128) {
        extraction.partial = true;
        continue;
      }
      final before = extraction.sections.length;
      var rowStart = 1;
      for (final row in _odfRows(sheet)) {
        if (extraction.full) {
          extraction.partial = true;
          break;
        }
        final rowEnd = _odfRepeatedEnd(row, 'number-rows-repeated', rowStart);
        if (rowEnd == null) break;
        final text = _odfCells(row, rowStart, rowEnd);
        if (text.isNotEmpty) {
          final rows = rowStart == rowEnd ? '$rowStart' : '$rowStart–$rowEnd';
          _add('工作表 $name · 第 $rows 行', text);
        }
        rowStart = rowEnd + 1;
      }
      if (extraction.sections.length == before) _add('工作表 $name', '');
    }
  }

  int? _odfRepeatedEnd(XmlElement node, String attr, int start) {
    final raw = _odfAttribute(node, attr, _odfTable);
    final count = raw == null ? 1 : int.tryParse(raw.trim());
    if (count == null || count <= 0 || count > 1000000000 - start + 1) {
      extraction.partial = true;
      return null;
    }
    return start + count - 1;
  }

  String _odfCells(XmlElement row, int top, int bottom) {
    var left = 1;
    final cells = StringBuffer();
    for (final cell in row.childElements) {
      final covered = _is(cell, 'covered-table-cell', _odfTable);
      if (!covered && !_is(cell, 'table-cell', _odfTable)) continue;
      final right = _odfRepeatedEnd(cell, 'number-columns-repeated', left);
      if (right == null) break;
      if (!covered) {
        final value = _odfValue(cell);
        if (value != null && value.isNotEmpty) {
          final first = '${_columnName(left)}$top';
          final last = '${_columnName(right)}$bottom';
          if (cells.isNotEmpty) cells.write('\t');
          cells.write('${first == last ? first : '$first:$last'}: $value');
          if (cells.length > extraction.availableCharacters) break;
        }
      }
      left = right + 1;
    }
    return cells.toString();
  }

  String? _odfValue(XmlElement cell) {
    final display = _odfTextBlocks(cell);
    if (display.isNotEmpty) return display;
    final type = _odfAttribute(cell, 'value-type', _odfOffice);
    final attr = switch (type) {
      'boolean' => 'boolean-value',
      'date' => 'date-value',
      'time' => 'time-value',
      'string' => 'string-value',
      'float' || 'percentage' || 'currency' => 'value',
      _ => null,
    };
    final raw = attr == null ? null : _odfAttribute(cell, attr, _odfOffice);
    return raw ?? _odfAttribute(cell, 'formula', _odfTable);
  }

  String _odfTextBlocks(XmlElement container, {bool notes = false}) =>
      _odfParagraphs(
        container,
        notes: notes,
      ).map(_odfInline).where((text) => text.trim().isNotEmpty).join('\n');

  String _odfInline(XmlElement paragraph) {
    final text = StringBuffer();
    void visit(XmlNode node) {
      if (node is XmlText || node is XmlCDATA) {
        text.write(node.value);
      } else if (node is XmlElement &&
          !_odfExcluded(node) &&
          !_isOdfParagraph(node)) {
        if (_is(node, 's', _odfText)) {
          final raw = _odfAttribute(node, 'c', _odfText);
          final count = raw == null ? 1 : int.tryParse(raw.trim());
          if (count == null || count <= 0) {
            extraction.partial = true;
          } else {
            text.write(extraction.spaces(count));
          }
        } else if (_is(node, 'tab', _odfText)) {
          text.write('\t');
        } else if (_is(node, 'line-break', _odfText)) {
          text.write('\n');
        } else {
          node.children.forEach(visit);
        }
      }
    }

    paragraph.children.forEach(visit);
    return text.toString();
  }
}

final class _Relation {
  const _Relation(this.type, this.path);

  final String? type;
  final String? path;
}

String? _resolvePart(String source, String target, _Package package) {
  if (target.isEmpty ||
      target.length > 1536 ||
      target.contains('#') ||
      target.contains('?') ||
      _unsafePath.hasMatch(target)) {
    return null;
  }
  final absolute = target.startsWith('/');
  final base = source.split('/')..removeLast();
  final rawParts = absolute ? <String>[] : [...base];
  final decodedParts = [...rawParts];
  for (final part in (absolute ? target.substring(1) : target).split('/')) {
    String decoded;
    try {
      decoded = Uri.decodeComponent(part);
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
    if (decoded.isEmpty ||
        decoded.contains('/') ||
        _unsafePath.hasMatch(decoded)) {
      return null;
    }
    if (decoded == '.') continue;
    if (decoded == '..') {
      if (rawParts.isEmpty) return null;
      rawParts.removeLast();
      decodedParts.removeLast();
      continue;
    }
    rawParts.add(part);
    decodedParts.add(decoded);
  }
  final paths = {rawParts.join('/'), decodedParts.join('/')};
  if (paths.any(package._duplicates.contains)) return null;
  final options = paths.where(package.members.containsKey);
  return options.length == 1 ? options.single : null;
}

String? _odfAttribute(XmlElement node, String name, Set<String> namespace) =>
    node.getAttribute(name, namespaceUri: namespace.single);

bool _odfExcluded(XmlElement node) =>
    _is(node, 'annotation', _odfOffice) ||
    _is(node, 'tracked-changes', _odfText) ||
    _is(node, 'note-body', _odfText) ||
    _is(node, 'notes', _odfPresentation);

bool _isOdfParagraph(XmlElement node) =>
    _odfText.contains(node.name.namespaceUri) &&
    const {'p', 'h'}.contains(node.localName);

Iterable<XmlElement> _odfParagraphs(
  XmlElement root, {
  bool notes = false,
}) sync* {
  for (final child in root.childElements) {
    if (_odfExcluded(child)) continue;
    if (notes &&
        const {
          'page',
          'page-number',
          'header',
          'footer',
          'date-time',
        }.contains(_odfAttribute(child, 'class', _odfPresentation))) {
      continue;
    }
    if (_isOdfParagraph(child)) yield child;
    yield* _odfParagraphs(child, notes: notes);
  }
}

Iterable<XmlElement> _odfRows(XmlElement root) sync* {
  for (final child in root.childElements) {
    if (!_odfTable.contains(child.name.namespaceUri)) continue;
    switch (child.localName) {
      case 'table-row':
        yield child;
      case 'table-header-rows' || 'table-rows' || 'table-row-group':
        yield* _odfRows(child);
    }
  }
}

Iterable<XmlElement> _visibleWordElements(
  XmlElement root, {
  bool nestedParagraphs = true,
}) sync* {
  for (final child in root.childElements) {
    if (_word.contains(child.name.namespaceUri) &&
        (const {'del', 'moveFrom'}.contains(child.localName) ||
            (!nestedParagraphs && child.localName == 'p'))) {
      continue;
    }
    yield child;
    yield* _visibleWordElements(child, nestedParagraphs: nestedParagraphs);
  }
}

String _drawingText(XmlElement root, {bool notes = false}) {
  final content = _child(root, 'cSld', _presentation);
  final tree = content == null
      ? null
      : _child(content, 'spTree', _presentation);
  if (tree == null) return '';
  final lines = <String>[];
  for (final paragraph in tree.descendantElements.where(
    (item) => _is(item, 'p', _drawing),
  )) {
    if (notes &&
        paragraph.ancestors.whereType<XmlElement>().any(_noteMetadataShape)) {
      continue;
    }
    final buffer = StringBuffer();
    for (final run in paragraph.descendantElements) {
      if (_is(run, 't', _drawing)) buffer.write(run.innerText);
      if (_is(run, 'br', _drawing)) buffer.write('\n');
    }
    final text = buffer.toString();
    if (text.trim().isNotEmpty) lines.add(text);
  }
  return lines.join('\n');
}

bool _noteMetadataShape(XmlElement shape) {
  if (!_is(shape, 'sp', _presentation)) return false;
  final props = _child(shape, 'nvSpPr', _presentation);
  final app = props == null ? null : _child(props, 'nvPr', _presentation);
  final placeholder = app == null ? null : _child(app, 'ph', _presentation);
  return const {
    'sldImg',
    'sldNum',
    'hdr',
    'ftr',
    'dt',
  }.contains(placeholder?.getAttribute('type'));
}

String _unescapeSheet(String text) =>
    text.replaceAllMapped(_sheetEscapes, (match) {
      final unit = int.parse(match.group(1)!, radix: 16);
      return String.fromCharCode(unit);
    });

String _sheetString(XmlElement item) {
  final buffer = StringBuffer();
  for (final child in item.childElements) {
    final text = _is(child, 't', _spreadsheet)
        ? child
        : _is(child, 'r', _spreadsheet)
        ? _child(child, 't', _spreadsheet)
        : null;
    if (text != null) buffer.write(_unescapeSheet(text.innerText));
  }
  return buffer.toString();
}

int _columnNumber(String letters) {
  var value = 0;
  for (final letter in letters.codeUnits) {
    value = value * 26 + letter - 64;
  }
  return value;
}

String _columnName(int column) {
  final letters = <int>[];
  while (column > 0) {
    column--;
    letters.add(65 + (column % 26));
    column ~/= 26;
  }
  return String.fromCharCodes(letters.reversed);
}
