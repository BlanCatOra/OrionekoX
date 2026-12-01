import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'ox_workspace_desktop_tools.dart';
import 'ox_workspace_store.dart' show OxWorkspaceOriginal;
import 'ox_workspace_vision_pixels.dart' show decodeWorkspaceVideoJpeg;

/// 桌面本地文字识别。页图和文字框共用同一光栅方向。
abstract final class OxWorkspaceDesktopOcr {
  static Future<Map<String, Object?>> read({
    required String path,
    required bool pdf,
    List<int>? pages,
  }) async {
    final file = await _openOriginal(path, pdf: pdf);
    final work = _OcrWork();
    final pageCount = pdf ? await work.pdfCount(file.path) : 1;
    final selection = _selectPages(pageCount, pages);
    var partial = selection.partial;
    final results = <Map<String, Object?>>[];
    if (selection.pages.isNotEmpty) {
      final image = pdf ? null : await _readImage(file);
      final languages = await work.languages();
      partial |= languages.partial;
      FormatException? firstFailure;
      for (final page in selection.pages) {
        if (work.expired) {
          partial = true;
          firstFailure ??= _elapsed;
          break;
        }
        try {
          final bitmap = image ?? await work.render(file.path, page);
          final recognized = await work.recognize(
            bitmap,
            language: languages.language,
            pdf: pdf,
          );
          partial |= bitmap.partial || recognized.partial;
          results.add(bitmap.pageResult(page, recognized.lines));
        } on FormatException catch (error) {
          firstFailure ??= error;
          partial = true;
        }
      }
      if (results.isEmpty && firstFailure != null) throw firstFailure;
    }
    await file.verify();
    return {'pages': results, 'partial': partial, 'pageCount': pageCount};
  }

  static Future<Map<String, Object?>> readVideoJpeg(Uint8List jpeg) async {
    final work = _OcrWork();
    final image = await decodeWorkspaceVideoJpeg(jpeg);
    final _Bitmap bitmap;
    try {
      bitmap = await _pngBitmap(image);
    } finally {
      image.dispose();
    }
    final languages = await work.languages();
    final recognized = await work.recognize(
      bitmap,
      language: languages.language,
      pdf: false,
      video: true,
    );
    return {
      'pages': [bitmap.pageResult(1, recognized.lines)],
      'partial': languages.partial || recognized.partial,
      'pageCount': 1,
    };
  }

  /// 渲染与识别采用相同的 PDF 页图，无需保留本机临时副本。
  static Future<Uint8List> renderPdfPage({
    required String path,
    required int page,
  }) async {
    if (page < 1) throw _badPage;
    final file = await _openOriginal(path, pdf: true);
    final work = _OcrWork();
    if (page > await work.pdfCount(file.path)) throw _badPage;
    final bitmap = await work.render(file.path, page);
    await file.verify();
    return bitmap.png;
  }
}

const _defaultPages = 4;
const _batchPages = 8;
const _pageSide = 2200;
const _maxImageSide = 6000;
const _maxImagePixels = 12 * 1000 * 1000;
const _maxImageBytes = 24 * 1024 * 1024;
const _maxRenderBytes = 16 * 1024 * 1024;
const _maxTsvBytes = 2 * 1024 * 1024;
const _maxTsvWords = 12000;
const _maxPageLines = 2000;
const _maxLineCharacters = 2048;
const _batchTime = Duration(seconds: 65);
const _elapsed = FormatException('本次文字识别超过处理时间。');
const _badPage = FormatException('PDF 页码超出原件范围。');
const _badImage = FormatException('无法读取用于文字识别的图像。');
const _badTsv = FormatException('文字识别工具返回的位置数据无效。');
const _changed = FormatException('本机原件已变更，请重新导入。');

typedef _FileVersion = ({int size, DateTime modified, DateTime changed});

final class _Original {
  const _Original(this.file, this.version);

  final File file;
  final _FileVersion version;
  String get path => file.path;

  Future<void> verify() async {
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file ||
        await FileSystemEntity.type(path, followLinks: false) !=
            FileSystemEntityType.file ||
        _version(stat) != version) {
      throw _changed;
    }
  }
}

_FileVersion _version(FileStat stat) =>
    (size: stat.size, modified: stat.modified, changed: stat.changed);

Future<_Original> _openOriginal(String path, {required bool pdf}) async {
  if (!Platform.isLinux && !Platform.isWindows) {
    throw const FormatException('当前平台没有桌面文字识别组件。');
  }
  if (path.trim().isEmpty) throw _changed;
  final file = File(path).absolute;
  if (await FileSystemEntity.type(file.path, followLinks: false) !=
      FileSystemEntityType.file) {
    throw const FormatException('本机找不到可识别的原件。');
  }
  final stat = await file.stat();
  if (stat.type != FileSystemEntityType.file || stat.size <= 0) {
    throw const FormatException('请选择可读取的非空原件。');
  }
  if (pdf && stat.size > OxWorkspaceOriginal.documentFileLimit) {
    throw const FormatException('PDF 原件不能超过 128 MiB。');
  }
  if (!pdf && stat.size > _maxImageBytes) {
    throw const FormatException('文字识别的图片不能超过 24 MiB。');
  }
  return _Original(file, _version(stat));
}

({List<int> pages, bool partial}) _selectPages(
  int count,
  List<int>? requested,
) {
  if (requested == null) {
    final length = math.min(count, _defaultPages);
    return (
      pages: List.generate(length, (index) => index + 1),
      partial: count > length,
    );
  }
  final selected = <int>{};
  var partial = false;
  for (final page in requested) {
    if (page < 1 || page > count) {
      partial = true;
    } else if (!selected.contains(page)) {
      if (selected.length >= _batchPages) {
        partial = true;
      } else {
        selected.add(page);
      }
    }
  }
  return (pages: selected.toList()..sort(), partial: partial);
}

final class _Bitmap {
  const _Bitmap(this.png, this.width, this.height, {this.partial = false});

  final Uint8List png;
  final int width;
  final int height;
  final bool partial;

  Map<String, Object?> pageResult(
    int number,
    List<Map<String, Object?>> lines,
  ) => {'page': number, 'width': width, 'height': height, 'lines': lines};
}

void _checkPixels(int width, int height, int maxSide, int maxPixels) {
  if (width <= 0 ||
      height <= 0 ||
      width > maxSide ||
      height > maxSide ||
      width * height > maxPixels) {
    throw const FormatException('图像像素超过文字识别上限。');
  }
}

Future<_Bitmap> _readImage(_Original source) async {
  final handle = await source.file.open();
  final Uint8List bytes;
  try {
    bytes = await handle.read(source.version.size + 1);
    if (bytes.length != source.version.size) throw _changed;
    await source.verify();
  } finally {
    await handle.close();
  }
  ui.ImmutableBuffer? buffer;
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? image;
  try {
    buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    _checkPixels(
      descriptor.width,
      descriptor.height,
      _maxImageSide,
      _maxImagePixels,
    );
    codec = await descriptor.instantiateCodec();
    image = (await codec.getNextFrame()).image;
    _checkPixels(image.width, image.height, _maxImageSide, _maxImagePixels);
    // 以 Flutter 解出的显示方向输出，保留照片的 EXIF 方向。
    return await _pngBitmap(image, partial: codec.frameCount > 1);
  } on FormatException {
    rethrow;
  } on Exception {
    throw _badImage;
  } finally {
    image?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer?.dispose();
  }
}

Future<_Bitmap> _pngBitmap(ui.Image image, {bool partial = false}) async {
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) throw _badImage;
    return _Bitmap(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      image.width,
      image.height,
      partial: partial,
    );
  } on Exception {
    throw _badImage;
  }
}

const _pngHeader = [
  137,
  80,
  78,
  71,
  13,
  10,
  26,
  10,
  0,
  0,
  0,
  13,
  73,
  72,
  68,
  82,
];

_Bitmap _renderedBitmap(Uint8List png) {
  if (png.length < 45) throw _badImage;
  for (var index = 0; index < _pngHeader.length; index++) {
    if (png[index] != _pngHeader[index]) throw _badImage;
  }
  final header = ByteData.sublistView(png);
  final width = header.getUint32(16);
  final height = header.getUint32(20);
  _checkPixels(width, height, _pageSide + 1, (_pageSide + 1) * (_pageSide + 1));
  return _Bitmap(png, width, height);
}

final class _OcrWork {
  final _clock = Stopwatch()..start();

  bool get expired => _clock.elapsed >= _batchTime;

  Duration _time(int seconds) {
    final remaining = _batchTime - _clock.elapsed;
    if (remaining <= Duration.zero) throw _elapsed;
    final operation = Duration(seconds: seconds);
    return remaining < operation ? remaining : operation;
  }

  Future<int> pdfCount(String path) async {
    final result = await _run(
      'pdfinfo',
      [path],
      outputLimit: 128 * 1024,
      timeout: _time(8),
      failed: '无法读取 PDF 原件的页数。',
    );
    final output = utf8.decode(result, allowMalformed: true);
    final counts = RegExp(
      r'^Pages:[ \t]*([0-9]+)[ \t]*$',
      multiLine: true,
    ).allMatches(output);
    final pageCount = counts.length == 1
        ? int.tryParse(counts.single.group(1)!)
        : null;
    if (pageCount == null || pageCount <= 0 || pageCount > 0x7fffffff) {
      throw const FormatException('无法确认 PDF 原件的有效页数。');
    }
    return pageCount;
  }

  Future<_Bitmap> render(String path, int page) async {
    final image = await _run(
      'pdftoppm',
      [
        '-png',
        '-f',
        '$page',
        '-l',
        '$page',
        '-singlefile',
        '-scale-to',
        '$_pageSide',
        path,
      ],
      outputLimit: _maxRenderBytes,
      timeout: _time(14),
      failed: '无法渲染 PDF 的第 $page 页。',
    );
    return _renderedBitmap(image);
  }

  Future<({String language, bool partial})> languages() async {
    final bytes = await _run(
      'tesseract',
      ['--list-langs'],
      outputLimit: 128 * 1024,
      timeout: _time(6),
      failed: '无法读取 Tesseract 的本地识别语言。',
    );
    final available = const LineSplitter()
        .convert(utf8.decode(bytes, allowMalformed: true))
        .map((line) => line.trim())
        .toSet();
    final selected = ['chi_sim', 'eng'].where(available.contains).toList();
    if (selected.isEmpty) {
      throw const FormatException('请安装 Tesseract 的简体中文或英文识别模型。');
    }
    return (language: selected.join('+'), partial: selected.length < 2);
  }

  Future<({List<Map<String, Object?>> lines, bool partial})> recognize(
    _Bitmap bitmap, {
    required String language,
    required bool pdf,
    bool video = false,
  }) async {
    Future<({List<Map<String, Object?>> lines, bool partial})> withMode(
      int mode,
    ) async {
      final output = await _run(
        'tesseract',
        ['stdin', 'stdout', '-l', language, '--psm', '$mode', 'tsv'],
        input: bitmap.png,
        outputLimit: _maxTsvBytes,
        timeout: _time(20),
        failed: '本机文字识别未能读完此页。',
      );
      return _parseTsv(
        utf8.decode(output),
        bitmap.width,
        bitmap.height,
        minimumConfidence: video ? (mode == 11 ? 76 : 60) : null,
      );
    }

    final result = await withMode(pdf || video ? 3 : 11);
    if ((pdf || video) && result.lines.isEmpty && !result.partial && !expired) {
      return withMode(11);
    }
    return result;
  }
}

Future<Uint8List> _run(
  String executable,
  List<String> arguments, {
  Uint8List? input,
  required int outputLimit,
  required Duration timeout,
  required String failed,
}) async {
  final Process process;
  try {
    process = await Process.start(
      await workspaceDesktopTool(executable),
      arguments,
      environment: {'LC_ALL': 'C', 'OMP_THREAD_LIMIT': '1'},
    );
  } on ProcessException {
    final tool = executable == 'tesseract' ? 'Tesseract' : 'Poppler';
    throw FormatException('无法启动 $tool，请检查本机安装。');
  }

  final output = BytesBuilder(copy: false);
  var errorBytes = 0;
  final interrupted = Completer<void>();
  final stdoutDone = Completer<void>();
  final stderrDone = Completer<void>();
  const limit = FormatException('文字识别的进程输出超过上限。');

  void stop(FormatException error) {
    if (interrupted.isCompleted) return;
    process.kill(ProcessSignal.sigkill);
    interrupted.completeError(error);
  }

  void broken(Object _, StackTrace _) => stop(FormatException(failed));

  final stdout = process.stdout.listen(
    (chunk) {
      if (interrupted.isCompleted) return;
      if (output.length + chunk.length > outputLimit) {
        stop(limit);
      } else {
        output.add(chunk);
      }
    },
    onError: broken,
    onDone: stdoutDone.complete,
  );
  final stderr = process.stderr.listen(
    (chunk) {
      errorBytes += chunk.length;
      if (errorBytes > 128 * 1024) stop(limit);
    },
    onError: broken,
    onDone: stderrDone.complete,
  );

  Future<void> send() async {
    try {
      if (input != null) process.stdin.add(input);
      await process.stdin.close();
    } on Exception {
      // 进程可能已退出，统一由退出状态处理失败。
    }
  }

  final timer = Timer(timeout, () => stop(_elapsed));
  try {
    final finished = Future.wait<void>([
      process.exitCode.then((code) {
        if (code != 0) throw FormatException(failed);
      }),
      stdoutDone.future,
      stderrDone.future,
      send(),
    ], eagerError: true);
    await Future.any<void>([finished.then((_) {}), interrupted.future]);
    return output.takeBytes();
  } finally {
    timer.cancel();
    await stdout.cancel();
    await stderr.cancel();
  }
}

final _han = RegExp(
  r'[\u{3001}-\u{303f}\u{3400}-\u{9fff}\u{f900}-\u{faff}\u{ff01}-\u{ff65}\u{20000}-\u{323af}]',
  unicode: true,
);
final _tokenSpaces = RegExp(r'[\s\x00-\x1f\x7f]+');
const _tsvHeader =
    'level\tpage_num\tblock_num\tpar_num\tline_num\tword_num\tleft\ttop\twidth\theight\tconf\ttext';

typedef _LineId = ({int block, int paragraph, int line});

final class _Word {
  const _Word(this.text, this.left, this.top, this.right, this.bottom);

  final String text;
  final int left;
  final int top;
  final int right;
  final int bottom;

  bool followsWithoutSpace(_Word prior) {
    if (!_han.hasMatch(String.fromCharCode(prior.text.runes.last)) ||
        !_han.hasMatch(String.fromCharCode(text.runes.first))) {
      return false;
    }
    final horizontal = (left - prior.left).abs() >= (top - prior.top).abs();
    final gap = horizontal
        ? math.max(left, prior.left) - math.min(right, prior.right)
        : math.max(top, prior.top) - math.min(bottom, prior.bottom);
    final size = horizontal
        ? math.max(bottom - top, prior.bottom - prior.top)
        : math.max(right - left, prior.right - prior.left);
    return gap <= size * 0.9;
  }
}

final class _Line {
  final text = StringBuffer();
  _Word? _last;
  var _left = 0;
  var _top = 0;
  var _right = 0;
  var _bottom = 0;

  bool add(_Word word) {
    final last = _last;
    final gap = last == null || word.followsWithoutSpace(last) ? '' : ' ';
    if (text.length + gap.length + word.text.length > _maxLineCharacters) {
      return false;
    }
    text
      ..write(gap)
      ..write(word.text);
    _left = last == null ? word.left : math.min(_left, word.left);
    _top = last == null ? word.top : math.min(_top, word.top);
    _right = math.max(_right, word.right);
    _bottom = math.max(_bottom, word.bottom);
    _last = word;
    return true;
  }

  Map<String, Object?> toWire(int width, int height) => {
    'text': text.toString(),
    'left': _left / width,
    'top': _top / height,
    'right': _right / width,
    'bottom': _bottom / height,
  };
}

({List<Map<String, Object?>> lines, bool partial}) _parseTsv(
  String text,
  int width,
  int height, {
  int? minimumConfidence,
}) {
  final input = LineSplitter.split(text).iterator;
  if (!input.moveNext() || input.current != _tsvHeader) throw _badTsv;
  if (!input.moveNext()) throw _badTsv;
  final page = input.current.split('\t');
  if (page.length < 12 ||
      page[0] != '1' ||
      page[1] != '1' ||
      page[6] != '0' ||
      page[7] != '0' ||
      int.tryParse(page[8]) != width ||
      int.tryParse(page[9]) != height) {
    throw _badTsv;
  }
  final lines = <_LineId, _Line>{};
  var count = 0;
  var partial = false;
  while (input.moveNext()) {
    final row = input.current;
    if (!row.startsWith('5\t')) continue;
    if (++count > _maxTsvWords) {
      partial = true;
      break;
    }
    final fields = row.split('\t');
    if (fields.length < 12 || fields[1] != '1') {
      partial = true;
      continue;
    }
    if (minimumConfidence != null) {
      final confidence = double.tryParse(fields[10]);
      if (confidence == null ||
          !confidence.isFinite ||
          confidence < minimumConfidence) {
        continue;
      }
    }
    final token = fields
        .skip(11)
        .join(' ')
        .replaceAll(_tokenSpaces, ' ')
        .trim();
    if (token.isEmpty) continue;
    final block = int.tryParse(fields[2]);
    final paragraph = int.tryParse(fields[3]);
    final line = int.tryParse(fields[4]);
    final left = int.tryParse(fields[6]);
    final top = int.tryParse(fields[7]);
    final boxWidth = int.tryParse(fields[8]);
    final boxHeight = int.tryParse(fields[9]);
    if (block == null ||
        block <= 0 ||
        paragraph == null ||
        paragraph <= 0 ||
        line == null ||
        line <= 0 ||
        left == null ||
        left < 0 ||
        top == null ||
        top < 0 ||
        boxWidth == null ||
        boxWidth <= 0 ||
        boxWidth > width - left ||
        boxHeight == null ||
        boxHeight <= 0 ||
        boxHeight > height - top) {
      partial = true;
      continue;
    }
    final key = (block: block, paragraph: paragraph, line: line);
    if (lines.length >= _maxPageLines && !lines.containsKey(key)) {
      partial = true;
      break;
    }
    final target = lines.putIfAbsent(key, _Line.new);
    if (!target.add(
      _Word(token, left, top, left + boxWidth, top + boxHeight),
    )) {
      partial = true;
    }
  }
  return (
    lines: [
      for (final line in lines.values)
        if (line.text.isNotEmpty) line.toWire(width, height),
    ],
    partial: partial,
  );
}
