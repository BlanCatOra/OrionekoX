import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'ox_workspace_audio_linux.dart';
import 'ox_workspace_subtitles.dart';

abstract final class OxWorkspaceVideoLinux {
  static Future<Map<String, Object?>> info(String path) async {
    final source = await OxWorkspaceLinuxMediaSource.open(path, kind: '视频');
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
    final source = await OxWorkspaceLinuxMediaSource.open(path, kind: '视频');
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
    final source = await OxWorkspaceLinuxMediaSource.open(path, kind: '视频');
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
}

typedef _Video = ({
  String format,
  int durationMs,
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

final _inputOptions = OxWorkspaceLinuxMediaSource.inputOptions(_formats);
final _inspections =
    <String, ({OxWorkspaceLinuxMediaVersion version, Future<_Video> video})>{};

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

Future<_Video> _inspect(OxWorkspaceLinuxMediaSource source) async {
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

Future<_Video> _probe(OxWorkspaceLinuxMediaSource source) async {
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
    limit: OxWorkspaceLinuxMediaSource.probeLimit,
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
    final duration = fromContainer != null && fromContainer > 0
        ? fromContainer
        : videoEnd != null && (audioId == null || audioEnd != null)
        ? math.max(videoEnd, audioEnd ?? 0)
        : await _measure(source, format!, video['index'] as int, audioId);
    return (
      format: format!,
      durationMs: duration,
      audioIndex: audioId,
      audioEndMs: audioEnd == null ? null : math.min(audioEnd, duration),
      size: _uprightSize(video),
      tracks: tracks,
    );
  }
  throw _invalid;
}

Future<int> _measure(
  OxWorkspaceLinuxMediaSource source,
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
    limit: OxWorkspaceLinuxMediaSource.probeLimit,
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
