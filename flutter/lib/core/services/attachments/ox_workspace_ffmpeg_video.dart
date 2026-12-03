import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'ox_workspace_ffmpeg_audio.dart';
import 'ox_workspace_subtitles.dart';

abstract final class OxWorkspaceFfmpegVideo {
  static Future<Map<String, Object?>> info(String path) async {
    final source = await OxWorkspaceMediaSource.open(path, kind: '视频');
    final video = await _inspect(source);
    return {
      'durationMs': video.durationMs,
      'hasAudio': video.audioIndex != null,
      'audioDurationMs': ?video.audioEndMs,
      if (video.size case final size?) ...{
        'width': size.width,
        'height': size.height,
      },
      'tracks': [
        for (final track in video.tracks)
          {'id': track.id, 'label': track.label},
      ],
    };
  }

  static Future<List<Map<String, Object?>>> subtitles(
    String path, {
    required int trackId,
  }) async {
    final source = await OxWorkspaceMediaSource.open(path, kind: '视频');
    final video = await _inspect(source);
    if (!video.tracks.any((track) => track.id == trackId)) {
      throw const FormatException('找不到可读取的文字字幕轨。');
    }
    final data = await source.capture(
      'ffmpeg',
      [
        ..._decodeOptions,
        ..._input(format: video.format),
        '-map',
        '0:$trackId',
        '-vn',
        '-an',
        '-dn',
        '-c:s',
        'srt',
        '-f',
        'srt',
        'pipe:1',
      ],
      limit: OxWorkspaceSubtitles.maxBytes,
      timeout: const Duration(seconds: 30),
      failure: '无法读取视频字幕轨。',
    );
    return [
      for (final cue in OxWorkspaceSubtitles.parse(utf8.decode(data)))
        if (cue.startMs < video.durationMs)
          {
            'startMs': cue.startMs,
            'endMs': math.min(cue.endMs, video.durationMs),
            'text': cue.text,
          },
    ];
  }

  static Future<Uint8List> pcm(
    String path, {
    required int startMs,
    required int endMs,
  }) async {
    if (startMs < 0 || endMs <= startMs || endMs - startMs > 30000) {
      throw const FormatException('请选择 30 秒以内的有效视频片段。');
    }
    final source = await OxWorkspaceMediaSource.open(path, kind: '视频');
    final video = await _inspect(source);
    if (endMs > video.durationMs) {
      throw const FormatException('所选片段超出视频范围。');
    }
    final audio = video.audioIndex;
    if (audio == null) throw const FormatException('此视频没有可读取的音轨。');
    final expected = (endMs - startMs) * 32;
    if (video.audioEndMs case final end? when startMs >= end) {
      return Uint8List(expected);
    }

    final seek = math.max(0, startMs - 1000);
    final first = (startMs - seek) * 16;
    final last = (endMs - seek) * 16;
    final result = await source.capture(
      'ffmpeg',
      [
        ..._decodeOptions,
        '-filter_threads', '1',
        ..._input(format: video.format, seekMs: seek),
        '-map', '0:$audio',
        '-vn', '-sn', '-dn',
        '-af',
        // 按原件时间轴保留静音和音轨偏移，再裁切精确样本数。
        'aresample=16000:async=1:min_hard_comp=0:first_pts=0,'
            'apad=whole_len=$last,atrim=start_sample=$first:end_sample=$last,'
            'asetpts=N/SR/TB',
        '-ac', '1',
        '-c:a', 'pcm_s16le',
        '-f', 's16le', 'pipe:1',
      ],
      limit: expected,
      timeout: const Duration(seconds: 30),
      failure: '无法解码所选视频音轨。',
    );
    if (result.length != expected) {
      throw const FormatException('视频音轨的样本数与所选时间不符。');
    }
    return result;
  }

  /// 按播放时间顺序读取 [startMs, endMs) 内的画面。
  static Future<List<({int timeMs, Uint8List jpeg})>> frames(
    String path, {
    required int startMs,
    required int endMs,
    required int limit,
  }) async {
    if (startMs < 0 || endMs <= startMs || endMs - startMs > 30000) {
      throw const FormatException('请选择 30 秒以内的有效视频片段。');
    }
    if (limit < 1 || limit > 8) {
      throw const FormatException('一次可读取 1 到 8 帧视频画面。');
    }
    final source = await OxWorkspaceMediaSource.open(path, kind: '视频');
    final video = await _inspect(source);
    if (endMs > video.durationMs) {
      throw const FormatException('所选片段超出视频范围。');
    }
    return _FrameWindow(source, video, startMs, endMs).read(limit);
  }
}

typedef _Video = ({
  String format,
  int durationMs,
  int videoIndex,
  int? audioIndex,
  int? audioEndMs,
  ({int width, int height})? size,
  List<({int id, String label})> tracks,
});

const _invalid = FormatException('无法确认视频容器、视频流或有效时长。');
const _maxDuration = 0x7fffffff;
const _formats = 'mov,mp4,m4a,3gp,3g2,mj2,matroska,webm';
const _textCodecs = {
  'mov_text',
  'subrip',
  'srt',
  'text',
  'webvtt',
  'ass',
  'ssa',
};
const _decodeOptions = [
  '-hide_banner',
  '-nostdin',
  '-v',
  'error',
  '-xerror',
  '-max_alloc',
  '67108864',
  '-threads',
  '1',
];

final _inputOptions = OxWorkspaceMediaSource.inputOptions(_formats);
final _inspections =
    <String, ({OxWorkspaceMediaVersion version, Future<_Video> video})>{};

List<String> _input({String? format, int seekMs = 0}) => [
  ..._inputOptions,
  if (format == 'mov') ...['-enable_drefs', '0', '-use_absolute_path', '0'],
  if (seekMs > 0) ...[
    '-ss',
    '${seekMs ~/ 1000}.${(seekMs % 1000).toString().padLeft(3, '0')}',
  ],
  '-i',
  'cache:pipe:0',
];

Future<_Video> _inspect(OxWorkspaceMediaSource source) async {
  final path = source.file.path;
  final previous = _inspections.remove(path);
  if (previous != null && previous.version == source.version) {
    _inspections[path] = previous;
    await source.verify();
    return previous.video;
  }
  final pending = _probe(source);
  _inspections[path] = (version: source.version, video: pending);
  if (_inspections.length > 8) _inspections.remove(_inspections.keys.first);
  try {
    return await pending;
  } catch (_) {
    if (identical(_inspections[path]?.video, pending)) {
      _inspections.remove(path);
    }
    rethrow;
  }
}

Future<_Video> _probe(OxWorkspaceMediaSource source) async {
  final data = await source.capture(
    'ffprobe',
    [
      '-v',
      'error',
      '-max_alloc',
      '67108864',
      '-show_entries',
      'stream=index,codec_name,codec_type,width,height,start_time,duration,sample_rate,channels'
          ':stream_disposition=default,attached_pic'
          ':stream_tags=language,title,DURATION,rotate'
          ':stream_side_data=rotation:format=format_name,start_time,duration',
      '-of',
      'json',
      ..._input(),
    ],
    limit: OxWorkspaceMediaSource.probeLimit,
    timeout: const Duration(seconds: 16),
    failure: _invalid.message,
  );
  final Object? decoded;
  try {
    decoded = jsonDecode(utf8.decode(data));
  } on FormatException {
    throw _invalid;
  }
  if (decoded case {
    'streams': final List streams,
    'format': final Map details,
  }) {
    final format = details['format_name']?.toString().split(',').first;
    if (streams.length > 64 || (format != 'mov' && format != 'matroska')) {
      throw _invalid;
    }
    final origin = _ms(details['start_time']) ?? 0;
    Map? video;
    Map? audio;
    final tracks = <({int id, String label})>[];
    final seen = <int>{};
    for (final stream in streams) {
      if (stream is! Map ||
          stream['index'] is! int ||
          (stream['index'] as int) < 0 ||
          !seen.add(stream['index'] as int)) {
        throw _invalid;
      }
      final id = stream['index'] as int;
      final flags = stream['disposition'];
      final isDefault = flags is Map && flags['default'] == 1;
      switch (stream['codec_type']) {
        case 'video':
          if ((flags is! Map || flags['attached_pic'] != 1) &&
              _dimensions(stream) != null &&
              stream['codec_name'] is String &&
              (video == null || isDefault)) {
            video = stream;
          }
        case 'audio':
          final rate = int.tryParse(stream['sample_rate']?.toString() ?? '');
          final channels = stream['channels'];
          if (rate != null &&
              rate > 0 &&
              rate <= 384000 &&
              channels is int &&
              channels > 0 &&
              channels <= 8 &&
              (audio == null || isDefault)) {
            audio = stream;
          }
        case 'subtitle':
          if (_textCodecs.contains(stream['codec_name'])) {
            tracks.add((id: id, label: _label(stream, id)));
          }
      }
    }
    if (video == null) throw _invalid;
    final audioId = audio?['index'] as int?;
    final audioEnd = audio == null ? null : _streamEnd(audio, origin);
    final videoEnd = _streamEnd(video, origin);
    final fromContainer = _ms(details['duration']);
    // Matroska 的容器时长可能包含起点偏移，播放器使用相对时间。
    final useContainer = (format != 'matroska' || origin == 0) &&
        fromContainer != null && fromContainer > 0;
    final trackEnd = videoEnd != null && (audioId == null || audioEnd != null)
        ? math.max(videoEnd, audioEnd ?? 0)
        : null;
    final duration = (useContainer ? fromContainer : null) ?? trackEnd ??
        await _measure(source, format!, video['index'] as int, audioId);
    return (
      format: format!,
      durationMs: duration,
      videoIndex: video['index'] as int,
      audioIndex: audioId,
      audioEndMs: audioEnd == null ? null : math.min(audioEnd, duration),
      size: _uprightSize(video),
      tracks: tracks,
    );
  }
  throw _invalid;
}

typedef _FramePacket = ({int pts, int bytes});
typedef _FrameImage = ({int pts, Uint8List jpeg});

const _frameError = FormatException('无法读取视频画面或核对它的时间。');
const _frameTimeout = Duration(seconds: 18);
const _maxFrameBytes = 262144;
const _maxCandidateJpegBytes = 2 * 1024 * 1024;
const _scanIntervalUs = 100000;
const _scanEdge = 96;
const _scanBytes = _scanEdge * _scanEdge * 3;
final _packetLine = RegExp(
  r'^\s*0\s*,\s*-?\d+\s*,\s*(-?\d+)\s*,\s*-?\d+\s*,\s*(\d+)\s*,',
);

final class _FrameWindow {
  _FrameWindow(this.source, this.video, int startMs, int endMs)
    : startUs = startMs * 1000,
      endUs = endMs * 1000,
      seekMs = math.max(0, startMs - 1000);

  final OxWorkspaceMediaSource source;
  final _Video video;
  final int startUs, endUs, seekMs;
  final _clock = Stopwatch()..start();

  Future<List<({int timeMs, Uint8List jpeg})>> read(int limit) async {
    final selected = limit == 1 ? null : await _select(limit);
    if (selected?.isEmpty ?? false) return [];
    final images = await _encode(selected, edge: 960, quality: 6);
    final oversized = [
      for (final image in images)
        if (image.jpeg.length > _maxFrameBytes) image.pts,
    ];
    final smaller = oversized.isEmpty
        ? const <_FrameImage>[]
        : await _encode(oversized, edge: 480, quality: 12);
    final replacements = {for (final image in smaller) image.pts: image.jpeg};
    return [
      for (final image in images)
        (
          timeMs: image.pts ~/ 1000,
          jpeg: _jpegBytes(replacements[image.pts] ?? image.jpeg),
        ),
    ];
  }

  Future<List<int>> _select(int limit) async {
    final maxFrames =
        (endUs - startUs + _scanIntervalUs - 1) ~/ _scanIntervalUs;
    final (bytes: bytes, packets: packets) = await _capture(
      filters:
          "select='isnan(prev_selected_pts)+gte(pts-prev_selected_pts,$_scanIntervalUs)',"
          'scale=$_scanEdge:$_scanEdge:flags=area',
      maxFrames: maxFrames,
      maxBytes: maxFrames * _scanBytes,
      output: const ['-c:v', 'rawvideo', '-pix_fmt', 'rgb24'],
      muxer: 'rawvideo',
    );
    if (packets.isEmpty) return [];
    if (packets.any((packet) => packet.bytes != _scanBytes)) throw _frameError;

    final changes = <({int pts, int score})>[];
    for (var index = 1; index < packets.length; index++) {
      final score = _changeScore(
        bytes,
        (index - 1) * _scanBytes,
        index * _scanBytes,
      );
      if (score >= 8) changes.add((pts: packets[index].pts, score: score));
    }
    changes.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      return byScore != 0 ? byScore : a.pts.compareTo(b.pts);
    });
    final scenes = <int>[];
    final sceneBudget = limit * 2 ~/ 3;
    final sceneSpacing = math.min(500000, (endUs - startUs) ~/ (limit * 4));
    for (final change in changes) {
      if (scenes.length == sceneBudget) break;
      if (scenes.every((pts) => (change.pts - pts).abs() >= sceneSpacing)) {
        scenes.add(change.pts);
      }
    }

    // 保留窗口首帧，再从已选画面覆盖最少的时间段补帧。
    final chosen = {packets.first.pts, ...scenes};
    final count = math.min(limit, packets.length);
    while (chosen.length < count) {
      var farthest = 0;
      var bestDistance = 0;
      for (final packet in packets) {
        final distance = chosen
            .map((pts) => (packet.pts - pts).abs())
            .reduce(math.min);
        if (distance > bestDistance) {
          farthest = packet.pts;
          bestDistance = distance;
        }
      }
      chosen.add(farthest);
    }
    return chosen.toList()..sort();
  }

  Future<List<_FrameImage>> _encode(
    List<int>? selected, {
    required int edge,
    required int quality,
  }) async {
    final count = selected?.length ?? 1;
    final points = selected?.map((pts) => 'eq(pts,$pts)').join('+');
    const displayWidth = 'iw*if(gt(sar,0),sar,1)';
    final ratio = 'min(1,$edge/max($displayWidth,ih))';
    final filters = [
      if (points != null)
        "select='(isnan(prev_selected_pts)+gt(pts,prev_selected_pts))*($points)'",
      "scale=w='max(1,round($displayWidth*$ratio))':"
          "h='max(1,round(ih*$ratio))':flags=area",
      'setsar=1',
    ];
    final (bytes: bytes, packets: packets) = await _capture(
      filters: filters.join(','),
      maxFrames: count,
      maxBytes: count * _maxCandidateJpegBytes,
      output: ['-c:v', 'mjpeg', '-q:v', '$quality', '-pix_fmt', 'yuvj420p'],
      muxer: 'image2pipe',
    );
    if (selected != null && packets.length != selected.length) {
      throw _frameError;
    }
    final images = <_FrameImage>[];
    var offset = 0;
    for (final (index, packet) in packets.indexed) {
      if (selected != null && packet.pts != selected[index]) throw _frameError;
      final end = offset + packet.bytes;
      images.add((
        pts: packet.pts,
        jpeg: Uint8List.sublistView(bytes, offset, end),
      ));
      offset = end;
    }
    return images;
  }

  Future<({Uint8List bytes, List<_FramePacket> packets})> _capture({
    required String filters,
    required int maxFrames,
    required int maxBytes,
    required List<String> output,
    required String muxer,
  }) async {
    final remaining = _frameTimeout - _clock.elapsed;
    if (remaining <= Duration.zero) {
      throw const FormatException('本机视频画面处理超过等待时间。');
    }
    final metadata = BytesBuilder(copy: false);
    final bytes = await source.capture(
      'ffmpeg',
      [
        ..._decodeOptions,
        '-filter_threads', '1',
        '-max_pixels', '16777216',
        '-copyts', '-start_at_zero',
        // 扫描阶段比较画面变化，输出 JPEG 时应用原件的显示旋转。
        if (muxer == 'rawvideo') '-noautorotate',
        ..._input(format: video.format, seekMs: seekMs),
        '-map', '0:${video.videoIndex}',
        '-an', '-sn', '-dn',
        '-vf', 'settb=AVTB,trim=start_pts=$startUs:end_pts=$endUs,$filters',
        '-frames:v', '$maxFrames',
        '-fps_mode', 'passthrough',
        '-enc_time_base', '1:1000000',
        '-avoid_negative_ts', 'disabled',
        '-threads:v', '1',
        ...output,
        '-f', 'tee', '[f=$muxer]pipe:1|[f=framecrc]pipe:2',
      ],
      limit: maxBytes,
      timeout: remaining,
      failure: _frameError.message,
      diagnostics: metadata,
    );

    // 两个输出共用编码数据包，framecrc 提供实际 PTS 和画面字节数。
    final packets = <_FramePacket>[];
    var previousMs = startUs ~/ 1000 - 1;
    var left = bytes.length;
    var micros = false;
    for (final line in const LineSplitter().convert(
      ascii.decode(metadata.takeBytes(), allowInvalid: true),
    )) {
      if (line == '#tb 0: 1/1000000') micros = true;
      final match = _packetLine.firstMatch(line);
      if (match == null) continue;
      final pts = int.tryParse(match.group(1)!);
      final length = int.tryParse(match.group(2)!);
      if (!micros ||
          pts == null ||
          pts < startUs ||
          pts >= endUs ||
          pts ~/ 1000 <= previousMs ||
          length == null ||
          length <= 0 ||
          length > left ||
          packets.length == maxFrames) {
        throw _frameError;
      }
      packets.add((pts: pts, bytes: length));
      previousMs = pts ~/ 1000;
      left -= length;
    }
    if (left != 0) throw _frameError;
    return (bytes: bytes, packets: packets);
  }
}

int _changeScore(Uint8List bytes, int before, int after) {
  const tile = 12;
  var total = 0;
  var peak = 0;
  for (var y = 0; y < _scanEdge; y += tile) {
    for (var x = 0; x < _scanEdge; x += tile) {
      var change = 0;
      for (var row = y; row < y + tile; row++) {
        final start = (row * _scanEdge + x) * 3;
        for (var pixel = start; pixel < start + tile * 3; pixel++) {
          change += (bytes[before + pixel] - bytes[after + pixel]).abs();
        }
      }
      peak = math.max(peak, change);
      total += change;
    }
  }
  // 局部变化也计入分数，用于发现只占画面一角的文字或图形。
  return math.max(total ~/ _scanBytes, peak ~/ (tile * tile * 3 * 2));
}

Uint8List _jpegBytes(Uint8List bytes) {
  final length = bytes.length;
  if (length < 4 ||
      length > _maxFrameBytes ||
      bytes[0] != 0xff ||
      bytes[1] != 0xd8 ||
      bytes[length - 2] != 0xff ||
      bytes[length - 1] != 0xd9) {
    throw _frameError;
  }
  return Uint8List.fromList(bytes);
}

Future<int> _measure(
  OxWorkspaceMediaSource source,
  String format,
  int video,
  int? audio,
) async {
  final data = await source.capture(
    'ffmpeg',
    [
      ..._decodeOptions,
      '-progress',
      'pipe:1',
      '-nostats',
      ..._input(format: format),
      '-map',
      '0:$video',
      if (audio != null) ...['-map', '0:$audio'],
      '-c',
      'copy',
      '-f',
      'null',
      '-',
    ],
    limit: OxWorkspaceMediaSource.probeLimit,
    timeout: const Duration(seconds: 30),
    failure: _invalid.message,
  );
  final progress = ascii.decode(data, allowInvalid: true).trimRight();
  final cursor = RegExp(
    r'^out_time_us=(\d+)$',
    multiLine: true,
  ).allMatches(progress).lastOrNull;
  final micros = int.tryParse(cursor?.group(1) ?? '');
  if (!progress.endsWith('progress=end') ||
      micros == null ||
      micros <= 0 ||
      micros > _maxDuration * 1000) {
    throw _invalid;
  }
  return (micros + 999) ~/ 1000;
}

int? _ms(Object? value) {
  final seconds = double.tryParse(value?.toString() ?? '');
  if (seconds == null ||
      !seconds.isFinite ||
      seconds.abs() > _maxDuration / 1000) {
    return null;
  }
  return (seconds * 1000).round();
}

int? _streamEnd(Map stream, int origin) {
  final duration = _ms(stream['duration']);
  if (duration != null && duration > 0) {
    final start = _ms(stream['start_time']) ?? origin;
    final end = duration + start - origin;
    return end > 0 && end <= _maxDuration ? end : null;
  }
  // Matroska 屏幕录制可能只在轨道标签中保存末尾时间。
  final tags = stream['tags'];
  final tag = tags is Map ? tags['DURATION'] : null;
  if (tag is! String || tag.length > 30) return null;
  final parts = tag.split(':');
  if (parts.length != 3) return null;
  final hours = int.tryParse(parts[0]);
  final minutes = int.tryParse(parts[1]);
  final seconds = _ms(parts[2]);
  if (hours == null ||
      hours < 0 ||
      hours > _maxDuration ~/ 3600000 ||
      minutes == null ||
      minutes < 0 ||
      minutes >= 60 ||
      seconds == null ||
      seconds < 0 ||
      seconds >= 60000) {
    return null;
  }
  final end = (hours * 60 + minutes) * 60000 + seconds - origin;
  return end > 0 && end <= _maxDuration ? end : null;
}

({int width, int height})? _dimensions(Map stream) {
  final width = stream['width'];
  final height = stream['height'];
  return width is int && width > 0 && height is int && height > 0
      ? (width: width, height: height)
      : null;
}

({int width, int height})? _uprightSize(Map stream) {
  final size = _dimensions(stream)!;
  final side = stream['side_data_list'];
  final tags = stream['tags'];
  final rotation =
      (side is List
          ? side
                .whereType<Map>()
                .map((item) => item['rotation'])
                .nonNulls
                .firstOrNull
          : null) ??
      (tags is Map ? tags['rotate'] : null);
  final angle = rotation == null ? 0 : int.tryParse(rotation.toString());
  if (angle == null || angle % 90 != 0) return null;
  return angle % 180 == 0 ? size : (width: size.height, height: size.width);
}

final _controls = RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]');

String _label(Map stream, int id) {
  final tags = stream['tags'];
  String clean(String key, int limit) {
    final value = tags is Map ? tags[key] : null;
    if (value is! String) return '';
    return String.fromCharCodes(
      value.replaceAll(_controls, ' ').trim().runes.take(limit),
    );
  }

  final title = clean('title', 96);
  if (title.isNotEmpty) return title;
  final language = clean('language', 16);
  return '字幕轨 ${id + 1}${language.isNotEmpty && language != 'und' ? ' · $language' : ''}';
}
