@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_ocr.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_desktop_ocr.dart';

typedef _Wire = Map<String, Object?>;
List<_Wire> _rows(Object? value) => (value as List).cast<_Wire>();

Future<bool> _hasTool(String name, String option) async {
  try {
    return (await Process.run(name, [option])).exitCode == 0;
  } on ProcessException {
    return false;
  }
}

Future<bool> _englishOcrAvailable() async {
  try {
    final result = await Process.run('tesseract', ['--list-langs']);
    return result.exitCode == 0 &&
        LineSplitter.split(result.stdout as String)
            .any((line) => line.trim() == 'eng');
  } on ProcessException {
    return false;
  }
}

Future<Uint8List> _image(int width, int height, {String? caption}) async {
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder);
  canvas.drawColor(const ui.Color(0xffffffff), ui.BlendMode.src);
  ui.Paragraph? paragraph;
  if (caption != null) {
    final font = FontLoader('WorkspaceOcrFixture');
    final fontBytes = File('assets/fonts/IBMPlexSans-Bold.ttf')
        .readAsBytesSync();
    font.addFont(Future.value(ByteData.sublistView(fontBytes)));
    await font.load();
    paragraph =
        (ui.ParagraphBuilder(
                ui.ParagraphStyle(
                  fontFamily: 'WorkspaceOcrFixture',
                  fontSize: 72,
                ),
              )
              ..pushStyle(ui.TextStyle(color: const ui.Color(0xff000000)))
              ..addText(caption))
            .build()
          ..layout(ui.ParagraphConstraints(width: width.toDouble()));
    canvas.drawParagraph(paragraph, const ui.Offset(112, 180));
  }
  final picture = recorder.endRecording();
  final image = await picture.toImage(width, height);
  try {
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
  } finally {
    image.dispose();
    picture.dispose();
    paragraph?.dispose();
  }
}

Future<Uint8List> _jpeg(Uint8List png) async {
  final process = await Process.start('ffmpeg', [
    '-v',
    'error',
    '-f',
    'image2pipe',
    '-c:v',
    'png',
    '-i',
    'pipe:0',
    '-frames:v',
    '1',
    '-c:v',
    'mjpeg',
    '-threads',
    '1',
    '-f',
    'image2pipe',
    'pipe:1',
  ]);
  final output = process.stdout.expand((bytes) => bytes).toList();
  final errors = process.stderr.transform(utf8.decoder).join();
  process.stdin.add(png);
  await process.stdin.close();
  expect(await process.exitCode, 0, reason: await errors);
  return Uint8List.fromList(await output);
}

Uint8List _pdf(int pages) {
  final references = List.generate(pages, (index) => '${index + 5} 0 R');
  const stream = 'BT /F1 42 Tf 80 220 Td (LOCAL REVIEW) Tj ET\n';
  final objects = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [${references.join(' ')}] /Count $pages >>',
    '<< /Length ${stream.length} >>\nstream\n${stream}endstream',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold >>',
    for (var page = 0; page < pages; page++)
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 600 400] '
          '/Resources << /Font << /F1 4 0 R >> >> /Contents 3 0 R >>',
  ];
  final output = StringBuffer('%PDF-1.4\n');
  final offsets = [
    for (var index = 0; index < objects.length; index++) output.length,
  ];
  for (var index = 0; index < objects.length; index++) {
    offsets[index] = output.length;
    output.write('${index + 1} 0 obj\n${objects[index]}\nendobj\n');
  }
  final xref = output.length;
  output.write('xref\n0 ${objects.length + 1}\n0000000000 65535 f \n');
  for (final offset in offsets) {
    output.writeln('${offset.toString().padLeft(10, '0')} 00000 n ');
  }
  output.write(
    'trailer\n<< /Size ${objects.length + 1} /Root 1 0 R >>\n'
    'startxref\n$xref\n%%EOF\n',
  );
  return Uint8List.fromList(ascii.encode(output.toString()));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('ox-workspace-ocr-'));
  tearDown(() => root.deleteSync(recursive: true));

  File original(Uint8List bytes) =>
      File('${root.path}/original')..writeAsBytesSync(bytes);

  test('实际截图识别生成原方向的整行和归一化框', () async {
    if (!await _englishOcrAvailable()) {
      markTestSkipped('Tesseract is unavailable');
      return;
    }
    final path = original(await _image(960, 440, caption: 'HARBOR REVIEW'))
        .path;
    final content = await OxWorkspaceDesktopOcr.read(path: path, pdf: false);
    expect(content['pageCount'], 1);
    final page = _rows(content['pages']).single;
    expect(page['page'], 1);
    expect(page['width'], 960);
    expect(page['height'], 440);
    final line = _rows(page['lines']).single;
    expect(line['text'], 'HARBOR REVIEW');
    expect(line['left'] as double, closeTo(112 / 960, 0.03));
    expect(line['right'] as double, greaterThan(0.55));
    expect(line['top'] as double, inInclusiveRange(0.40, 0.52));
    expect(line['bottom'] as double, inInclusiveRange(0.54, 0.65));
  });

  test('通过内存 JPEG 识别入口返回视频帧文字和归一化框', () async {
    if (!await _englishOcrAvailable() ||
        !await _hasTool('ffmpeg', '-version')) {
      markTestSkipped('Tesseract or FFmpeg is unavailable');
      return;
    }
    final jpeg = await _jpeg(await _image(960, 440, caption: 'HARBOR REVIEW'));
    final result = await OxWorkspaceOcr.readVideoJpeg(jpeg);
    expect(result.pageCount, 1);
    final page = result.pages.single;
    expect((page.number, page.width, page.height), (1, 960, 440));
    final line = page.lines.single;
    expect(line.text, 'HARBOR REVIEW');
    expect(line.left, closeTo(112 / 960, 0.03));
    expect(line.right, greaterThan(0.55));
    expect(line.top, inInclusiveRange(0.40, 0.52));
    expect(line.bottom, inInclusiveRange(0.54, 0.65));
  });

  test('无文字的 JPEG 视频帧返回一页空结果', () async {
    if (!await _englishOcrAvailable() ||
        !await _hasTool('ffmpeg', '-version')) {
      markTestSkipped('Tesseract or FFmpeg is unavailable');
      return;
    }
    final result = await OxWorkspaceOcr.readVideoJpeg(
      await _jpeg(await _image(960, 440)),
    );
    expect(result.pageCount, 1);
    final page = result.pages.single;
    expect((page.number, page.width, page.height), (1, 960, 440));
    expect(page.lines, isEmpty);
  });

  test('视频帧识别拒绝其他图像编码', () async {
    final png = await _image(16, 16);
    await expectLater(OxWorkspaceOcr.readVideoJpeg(png), throwsFormatException);
  });

  test('超限图片在调用识别工具前返回错误', () async {
    final path = original(await _image(6001, 1)).path;
    await expectLater(
      OxWorkspaceDesktopOcr.read(path: path, pdf: false),
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          contains('像素'),
        ),
      ),
    );
  });

  test('PDF 原件页数、续读范围和预览尺寸一致', () async {
    if (!await _hasTool('pdfinfo', '-v') ||
        !await _hasTool('pdftoppm', '-v') ||
        !await _englishOcrAvailable()) {
      markTestSkipped('Poppler or Tesseract is unavailable');
      return;
    }
    final path = original(_pdf(9)).path;
    final initial = await OxWorkspaceDesktopOcr.read(path: path, pdf: true);
    expect(initial['pageCount'], 9);
    expect(initial['partial'], isTrue);
    expect(_rows(initial['pages']).map((page) => page['page']), [1, 2, 3, 4]);
    final rest = await OxWorkspaceDesktopOcr.read(
      path: path,
      pdf: true,
      pages: [9, 10, 9],
    );
    expect(rest['partial'], isTrue);
    expect(rest['pageCount'], 9);
    final page = _rows(rest['pages']).single;
    expect(page['page'], 9);
    expect(_rows(page['lines']).single['text'], startsWith('LOCAL '));
    final preview = ByteData.sublistView(
      await OxWorkspaceDesktopOcr.renderPdfPage(path: path, page: 9),
    );
    expect(preview.getUint32(16), page['width']);
    expect(preview.getUint32(20), page['height']);
    await expectLater(
      OxWorkspaceDesktopOcr.renderPdfPage(path: path, page: 10),
      throwsFormatException,
    );
  });
}
