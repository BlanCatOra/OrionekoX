class OxLyricLine {
  const OxLyricLine({
    required this.startMs,
    required this.text,
    this.translation,
  });

  final int startMs;
  final String text;
  final String? translation;

  Map<String, Object> toJson() => {
    'start_ms': startMs,
    'text': text,
    'translation': ?translation,
  };
}

/// 曲目中的歌词时间轴，按播放位置或文本查询。
class OxTimedLyrics {
  OxTimedLyrics._(this.lines);

  final List<OxLyricLine> lines;

  static final _lineTime = RegExp(r'\[(\d{1,5}):([0-5]\d)(?:[.:](\d{1,3}))?\]');
  static final _offset = RegExp(
    r'^\[offset:([+-]?\d{1,7})\]$',
    multiLine: true,
  );
  static final _wordLine = RegExp(r'^\[(\d{1,10}),\d+\](.*)$');
  static final _wordTime = RegExp(r'\(\d+,\d+,\d+\)');

  factory OxTimedLyrics.fromNetease(Map<dynamic, dynamic> result) {
    String lyricOf(String key) {
      final entry = result[key];
      final body = entry is Map ? entry['lyric'] : null;
      return body is String ? body : '';
    }

    final original = _fromLrc(lyricOf('lrc'));
    final translation = _fromLrc(lyricOf('tlyric'));
    final words = <int, String>{};
    for (final line in lyricOf('yrc').split('\n')) {
      final match = _wordLine.firstMatch(line);
      if (match == null) continue;
      final body = match[2]!;
      if (!_wordTime.hasMatch(body)) continue;
      words[int.parse(match[1]!)] = body.replaceAll(_wordTime, '').trim();
    }

    final timed = original.values.any((text) => text.isNotEmpty)
        ? original
        : words;
    final times = timed.keys.toList()..sort();
    return OxTimedLyrics._(
      List.unmodifiable([
        for (final start in times)
          OxLyricLine(
            startMs: start,
            text: timed[start]!,
            translation: translation[start],
          ),
      ]),
    );
  }

  static Map<int, String> _fromLrc(String lyric) {
    final normalized = lyric.replaceAll('\r\n', '\n');
    final offset = int.tryParse(_offset.firstMatch(normalized)?[1] ?? '') ?? 0;
    final timed = <int, String>{};
    for (final line in normalized.split('\n')) {
      final stamps = <int>[];
      var index = 0;
      while (true) {
        final match = _lineTime.matchAsPrefix(line, index);
        if (match == null) break;
        final fraction = (match[3] ?? '').padRight(3, '0');
        final time =
            int.parse(match[1]!) * 60000 +
            int.parse(match[2]!) * 1000 +
            int.parse(fraction);
        stamps.add((time - offset).clamp(0, 0x7fffffff));
        index = match.end;
      }
      final body = line.substring(index).trim();
      for (final stamp in stamps) {
        timed[stamp] = body;
      }
    }
    return timed;
  }

  int _indexAt(int positionMs) {
    var first = 0;
    var end = lines.length;
    while (first < end) {
      final mid = (first + end) ~/ 2;
      if (lines[mid].startMs <= positionMs) {
        first = mid + 1;
      } else {
        end = mid;
      }
    }
    return first - 1;
  }

  Map<String, Object> read({
    int? positionMs,
    String query = '',
    int offset = 0,
  }) {
    final current = positionMs == null ? -1 : _indexAt(positionMs);
    final lowercase = query.toLowerCase();
    final matches = lines
        .skip(query.isEmpty ? (current - 2).clamp(0, lines.length) : 0)
        .where(
          (line) =>
              line.text.isNotEmpty &&
              (line.text.toLowerCase().contains(lowercase) ||
                  line.translation?.toLowerCase().contains(lowercase) == true),
        )
        .skip(offset)
        .take(8)
        .toList();
    return {
      'state': lines.any((line) => line.text.isNotEmpty)
          ? 'available'
          : 'no_lyrics',
      'requested_position_ms': ?positionMs,
      if (current >= 0 && lines[current].text.isNotEmpty)
        'current_line_start_ms': lines[current].startMs,
      'lines': [for (final line in matches.take(7)) line.toJson()],
      if (matches.length == 8) 'next_offset': offset + 7,
    };
  }
}
