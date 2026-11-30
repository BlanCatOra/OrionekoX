import 'dart:convert';

typedef OxWorkspaceSubtitle = ({int startMs, int endMs, String text});

/// 读取 SubRip 和 WebVTT 的文字与时间，不处理外部资源和排版。
abstract final class OxWorkspaceSubtitles {
  static const maxBytes = 2 * 1024 * 1024;
  static const _maxCues = 8192;
  static const _maxCueUnits = 8192;
  static const _maxTime = 0x7fffffff;
  static final _vttHeader = RegExp(r'^WEBVTT(?:[ \t]|$)');
  static final _vttNote = RegExp(r'^NOTE(?:[ \t]|$)');
  static final _srtIndex = RegExp(r'^\d+$');
  static final _timing = RegExp(r'^(\S+?)[ \t]*-->[ \t]*(\S+)(?:[ \t].*)?$');
  static final _timestamp = RegExp(
    r'^(?:(\d{1,4}):)?(\d{2}):(\d{2})[,.](\d{1,3})$',
  );
  static final _lineBreak = RegExp(r'<br[ \t]*/?>', caseSensitive: false);
  static final _formatting = RegExp(
    r'</?(?:b|i|u|s|font|span|v|lang|ruby|rt|c)(?:[. \t][^<>\r\n]{0,96})?>'
    r'|<(?:\d{2,4}:)?\d{2}:\d{2}\.\d{3}>'
    r'|\{\\[a-z][^{}\r\n]{0,96}\}',
    caseSensitive: false,
  );
  static final _entities = RegExp(
    r'&(amp|lt|gt|quot|apos|nbsp|lrm|rlm|#(?:\d{1,7}|[xX][0-9a-fA-F]{1,6}));',
  );
  static final _controls = RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]');

  static List<OxWorkspaceSubtitle> parse(String text) {
    if (text.length > maxBytes) {
      throw const FormatException('字幕文件超过读取上限。');
    }
    final source = text.startsWith('\ufeff') ? text.substring(1) : text;
    final lines = LineSplitter.split(source).iterator;
    if (!lines.moveNext()) return const [];

    final vtt = _vttHeader.hasMatch(lines.current);
    final cues = <OxWorkspaceSubtitle>[];
    final block = <String>[];
    if (vtt) {
      // WEBVTT 标题可以带描述和元数据，空行后开始读取字幕。
      while (lines.current.trim().isNotEmpty) {
        if (!lines.moveNext()) return const [];
      }
    }
    do {
      final line = lines.current;
      if (line.trim().isNotEmpty) {
        block.add(line);
      } else if (block.isNotEmpty) {
        _add(block, cues, vtt);
        block.clear();
      }
    } while (lines.moveNext());
    if (block.isNotEmpty) _add(block, cues, vtt);
    return cues;
  }

  static void _add(
    List<String> block,
    List<OxWorkspaceSubtitle> cues,
    bool vtt,
  ) {
    final head = block.first.trim();
    if (vtt &&
        (head == 'STYLE' || head == 'REGION' || _vttNote.hasMatch(head))) {
      return;
    }
    var timingIndex = 0;
    var timing = _timing.firstMatch(head);
    if (timing == null &&
        block.length > 1 &&
        (vtt || _srtIndex.hasMatch(head))) {
      timingIndex = 1;
      timing = _timing.firstMatch(block[1].trim());
    }
    if (timing == null) return;
    final start = _time(timing.group(1)!);
    final end = _time(timing.group(2)!);
    if (start == null || end == null || end <= start) return;
    final payload = block.skip(timingIndex + 1).join('\n');
    if (payload.length > _maxCueUnits) {
      throw const FormatException('单条字幕超过文字上限。');
    }
    final readable = payload
        .replaceAll(_lineBreak, '\n')
        .replaceAll(_formatting, '')
        .replaceAllMapped(_entities, _entity)
        .replaceAll(_controls, '')
        .trim();
    if (readable.isEmpty) return;
    if (cues.length >= _maxCues) {
      throw const FormatException('字幕条数超过读取上限。');
    }
    cues.add((startMs: start, endMs: end, text: readable));
  }

  static int? _time(String value) {
    final stamp = _timestamp.firstMatch(value);
    if (stamp == null) return null;
    final hours = int.parse(stamp.group(1) ?? '0');
    final minutes = int.parse(stamp.group(2)!);
    final seconds = int.parse(stamp.group(3)!);
    if (minutes > 59 || seconds > 59) return null;
    final fraction = int.parse(stamp.group(4)!.padRight(3, '0'));
    final ms = ((hours * 60 + minutes) * 60 + seconds) * 1000 + fraction;
    return ms <= _maxTime ? ms : null;
  }

  static String _entity(Match match) {
    final name = match.group(1)!;
    if (!name.startsWith('#')) {
      return const {
        'amp': '&',
        'lt': '<',
        'gt': '>',
        'quot': '"',
        'apos': "'",
        'nbsp': '\u00a0',
        'lrm': '\u200e',
        'rlm': '\u200f',
      }[name]!;
    }
    final hexadecimal = name[1].toLowerCase() == 'x';
    final scalar = int.parse(
      name.substring(hexadecimal ? 2 : 1),
      radix: hexadecimal ? 16 : 10,
    );
    if (scalar == 0 ||
        scalar > 0x10ffff ||
        (scalar >= 0xd800 && scalar <= 0xdfff)) {
      return '\ufffd';
    }
    return String.fromCharCode(scalar);
  }
}
