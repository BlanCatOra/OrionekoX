import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;

import '../ox_file_picker_service.dart';

typedef _FileVersion = ({int bytes, DateTime modified, DateTime changed});

class OxAttachmentText {
  OxAttachmentText._(
    this._file,
    this._version,
    this._sha,
    this._sample,
    this.excerpt,
  );
  final File _file;
  final _FileVersion _version;
  final String _sha;
  final Uint8List _sample;
  final String? excerpt;

  static const sampleBytes = 8192;
  static const limit = OxFilePickerService.maxAttachmentBytes;
  int get bytes => _version.bytes;
  bool get truncated => bytes > sampleBytes;

  static const _changed = FormatException('本机文件已更改，请重新选择附件。');
  static const _binary = FormatException('文件含有二进制数据或非 UTF-8 内容。');
  static final _controls = RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1a\x1c-\x1f\x7f]');

  static Future<_FileVersion> _versionOf(File file) async {
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file) {
      throw const FormatException('本机找不到可预览的文件。');
    }
    return (bytes: stat.size, modified: stat.modified, changed: stat.changed);
  }

  static String? _decodeExcerpt(Uint8List sample, bool truncated) {
    var end = math.min(sample.length, sampleBytes);
    if (truncated) {
      while (end > 0 && sample[end] & 0xc0 == 0x80) {
        end--;
      }
    }
    try {
      final text = utf8.decode(Uint8List.sublistView(sample, 0, end));
      return _controls.hasMatch(text) ? null : text;
    } on FormatException {
      return null;
    }
  }

  static void _checkActive(bool Function() active) {
    if (!active()) throw const FormatException('已关闭附件。');
  }

  static Future<OxAttachmentText> inspect({
    required String path,
    required int expectedBytes,
    required String expectedSha,
    required bool textCandidate,
    required bool Function() active,
  }) async {
    if (path.trim().isEmpty) throw const FormatException('本机找不到可预览的文件。');
    final file = File(path);
    final version = await _versionOf(file);
    if (expectedBytes >= 0 && version.bytes != expectedBytes) throw _changed;
    _checkActive(active);
    final verify = expectedSha.isNotEmpty && version.bytes <= limit;
    Uint8List sample = Uint8List(0);
    if (textCandidate || verify) {
      final handle = await file.open();
      try {
        sample = await handle.read(math.min(sampleBytes + 1, version.bytes));
        if (sample.length != math.min(sampleBytes + 1, version.bytes)) {
          throw _changed;
        }
        if (verify) {
          Stream<List<int>> chunks() async* {
            yield sample;
            yield* _rest(handle, version.bytes - sample.length, active);
          }

          if ((await sha256.bind(chunks()).single).toString() != expectedSha) {
            throw _changed;
          }
        }
      } finally {
        await handle.close();
      }
      if (await _versionOf(file) != version) throw _changed;
    }
    _checkActive(active);
    return OxAttachmentText._(
      file,
      version,
      expectedSha,
      sample,
      textCandidate && (expectedSha.isEmpty || version.bytes <= limit)
          ? _decodeExcerpt(sample, version.bytes > sampleBytes)
          : null,
    );
  }

  static Stream<Uint8List> _rest(
    RandomAccessFile handle,
    int remaining,
    bool Function() active,
  ) async* {
    while (remaining > 0) {
      _checkActive(active);
      final chunk = await handle.read(math.min(remaining, 64 * 1024));
      if (chunk.isEmpty) throw _changed;
      remaining -= chunk.length;
      yield chunk;
    }
    _checkActive(active);
    if ((await handle.read(1)).isNotEmpty) throw _changed;
  }

  Future<String> read(bool Function() active) async {
    if (bytes > limit) throw const FormatException('全文阅读上限为 16 MiB。');
    if (await _versionOf(_file) != _version) throw _changed;
    _checkActive(active);
    final handle = await _file.open();
    try {
      final sample = await handle.read(_sample.length);
      if (sample.length != _sample.length) throw _changed;
      for (var i = 0; i < sample.length; i++) {
        if (sample[i] != _sample[i]) throw _changed;
      }
      final buffer = StringBuffer();
      final decoder = utf8.decoder.startChunkedConversion(
        StringConversionSink.fromStringSink(buffer),
      );
      Stream<List<int>> input() async* {
        yield sample;
        yield* _rest(handle, bytes - sample.length, active);
      }

      // 解码和校验消费同一批字节，读取过程中替换的文件不会混入正文。
      final chunks = input().map((chunk) {
        try {
          decoder.add(chunk);
        } on FormatException {
          throw _binary;
        }
        return chunk;
      });
      if (_sha.isEmpty) {
        await chunks.drain<void>();
      } else if ((await sha256.bind(chunks).single).toString() != _sha) {
        throw _changed;
      }
      try {
        decoder.close();
      } on FormatException {
        throw _binary;
      }
      if (await _versionOf(_file) != _version) throw _changed;
      _checkActive(active);
      final text = buffer.toString();
      if (_controls.hasMatch(text)) throw _binary;
      return text;
    } finally {
      await handle.close();
    }
  }
}
