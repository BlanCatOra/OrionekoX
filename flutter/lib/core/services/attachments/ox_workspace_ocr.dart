import 'dart:io';

import 'package:flutter/services.dart';

import 'ox_workspace_desktop_ocr.dart';
import 'ox_workspace_vision_pixels.dart' show checkWorkspaceVideoJpeg;

final class OxWorkspaceOcrLine {
  const OxWorkspaceOcrLine._({
    required this.text,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  final String text;
  final double left, top, right, bottom;
  static final _hanSpaces = RegExp(
    r'(?<=\p{Script=Han})[ \t]+(?=\p{Script=Han})',
    unicode: true,
  );

  static OxWorkspaceOcrLine read(Object? raw) {
    if (raw
        case {
          'text': final String text,
          'left': final num left,
          'top': final num top,
          'right': final num right,
          'bottom': final num bottom,
        }
        when text.trim().isNotEmpty &&
            left.isFinite &&
            top.isFinite &&
            right.isFinite &&
            bottom.isFinite &&
            left >= 0 &&
            top >= 0 &&
            right <= 1 &&
            bottom <= 1 &&
            right > left &&
            bottom > top) {
      return OxWorkspaceOcrLine._(
        text: text.trim().replaceAll(_hanSpaces, ''),
        left: left.toDouble(),
        top: top.toDouble(),
        right: right.toDouble(),
        bottom: bottom.toDouble(),
      );
    }
    throw const FormatException('识别文字的位置无效。');
  }

  Map<String, Object> toJson() => {
    'text': text,
    'left': left,
    'top': top,
    'right': right,
    'bottom': bottom,
  };
}

final class OxWorkspaceOcrPage {
  OxWorkspaceOcrPage._(
    this.number,
    this.width,
    this.height,
    List<OxWorkspaceOcrLine> lines,
  ) : lines = List.unmodifiable(lines);

  final int number, width, height;
  final List<OxWorkspaceOcrLine> lines;
  String get text => lines.map((line) => line.text).join('\n');

  static OxWorkspaceOcrPage read(Object? raw) {
    if (raw
        case {
          'page': final int number,
          'width': final int width,
          'height': final int height,
          'lines': final List lines,
        }
        when number > 0 && width > 0 && height > 0 && lines.length <= 4096) {
      return OxWorkspaceOcrPage._(
        number,
        width,
        height,
        lines.map(OxWorkspaceOcrLine.read).toList(growable: false),
      );
    }
    throw const FormatException('识别页面的信息无效。');
  }

  Map<String, Object> toJson() => {
    'page': number,
    'width': width,
    'height': height,
    'lines': [for (final line in lines) line.toJson()],
  };
}

typedef OxWorkspaceOcrResult = ({
  List<OxWorkspaceOcrPage> pages,
  int pageCount,
  bool partial,
});

/// 读取本机 OCR 框。坐标以原图正向显示为基准，范围为 0 至 1。
abstract final class OxWorkspaceOcr {
  static const _channel = MethodChannel('orionekox/file_picker');

  static Future<OxWorkspaceOcrResult> read({
    required String path,
    required String digest,
    required int byteCount,
    required bool pdf,
    List<int>? pages,
  }) async {
    final Map? result;
    if (Platform.isAndroid) {
      result = await _invoke<Map>('readWorkspaceOcr', {
        'digest': digest,
        'byteCount': byteCount,
        'pdf': pdf,
        'pages': ?pages,
      });
    } else if (Platform.isLinux || Platform.isWindows) {
      result = await OxWorkspaceDesktopOcr.read(
        path: path,
        pdf: pdf,
        pages: pages,
      );
    } else {
      throw const FormatException('当前平台没有本机文字识别组件。');
    }
    return _decodeResult(result, pdf: pdf, pages: pages);
  }

  /// 识别本机提取的 JPEG 帧，返回以可见帧为基准的文字框。
  static Future<OxWorkspaceOcrResult> readVideoJpeg(Uint8List jpeg) async {
    final Map? result;
    if (Platform.isAndroid) {
      checkWorkspaceVideoJpeg(jpeg);
      result = await _invoke<Map>('readWorkspaceFrameOcr', {'jpeg': jpeg});
    } else if (Platform.isLinux || Platform.isWindows) {
      result = await OxWorkspaceDesktopOcr.readVideoJpeg(jpeg);
    } else {
      throw const FormatException('当前平台没有本机文字识别组件。');
    }
    return _decodeResult(result, pdf: false);
  }

  static OxWorkspaceOcrResult _decodeResult(
    Map? result, {
    required bool pdf,
    List<int>? pages,
  }) {
    if (result
        case {
          'pages': final List values,
          'pageCount': final int pageCount,
          'partial': final bool partial,
        }
        when pageCount > 0 && (pdf || pageCount == 1)) {
      final seen = <int>{};
      final decoded = values
          .map(OxWorkspaceOcrPage.read)
          .toList(growable: false);
      if ((pdf || decoded.length == 1) &&
          decoded.every(
            (page) =>
                seen.add(page.number) &&
                page.number <= pageCount &&
                (pdf
                    ? (pages == null || pages.contains(page.number))
                    : page.number == 1),
          )) {
        return (pages: decoded, pageCount: pageCount, partial: partial);
      }
    }
    throw const FormatException('未取得有效的文字识别结果。');
  }

  static Future<Uint8List> renderPdfPage({
    required String path,
    required String digest,
    required int byteCount,
    required int page,
  }) async {
    if (Platform.isAndroid) {
      final bytes = await _invoke<Uint8List>('renderWorkspacePdfPage', {
        'digest': digest,
        'byteCount': byteCount,
        'page': page,
      });
      if (bytes != null && bytes.isNotEmpty) return bytes;
    } else if (Platform.isLinux || Platform.isWindows) {
      return OxWorkspaceDesktopOcr.renderPdfPage(path: path, page: page);
    }
    throw const FormatException('无法预览这一页原件。');
  }

  static Future<T?> _invoke<T>(
    String method,
    Map<String, Object> arguments,
  ) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException catch (error) {
      throw FormatException(error.message ?? '无法读取本机文字识别结果。');
    } on MissingPluginException {
      throw const FormatException('当前版本没有本机文字识别组件。');
    }
  }
}
