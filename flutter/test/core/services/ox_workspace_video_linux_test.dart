@TestOn('linux')
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_ffmpeg_video.dart';
import 'package:orionekox/core/services/voice/ox_voice_pcm.dart';

const _framesPerMs = 16;
const _bytesPerMs = _framesPerMs * 2;

Future<void> _ffmpeg(List<String> arguments) async {
  final result = await Process.run('ffmpeg', [
    '-hide_banner',
    '-nostdin',
    '-v',
    'error',
    ...arguments,
  ]);
  expect(result.exitCode, 0, reason: result.stderr.toString());
}

Future<({int width, int height, int rgb})> _pixel(
  Uint8List jpeg,
  int x,
  int y,
) async {
  final codec = await ui.instantiateImageCodec(jpeg);
  try {
    final image = (await codec.getNextFrame()).image;
    try {
      final data = (await image.toByteData())!;
      final offset = (y * image.width + x) * 4;
      return (
        width: image.width,
        height: image.height,
        rgb: data.getUint32(offset) >> 8,
      );
    } finally {
      image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

void main() {
  late Directory dir;
  late String mp4, mkv, silent, scenes, shifted;
  late Uint8List sourcePcm;
  var available = false;

  setUpAll(() async {
    try {
      for (final tool in ['ffprobe', 'ffmpeg']) {
        if ((await Process.run(tool, ['-version'])).exitCode != 0) return;
      }
    } on ProcessException {
      return;
    }
    available = true;
    dir = await Directory.systemTemp.createTemp('ox-video-linux-test-');
    addTearDown(() => dir.delete(recursive: true));
    String at(String name) => '${dir.path}/$name';

    sourcePcm = Uint8List(2000 * _bytesPerMs);
    final samples = ByteData.sublistView(sourcePcm);
    for (var i = 0; i < sourcePcm.length ~/ 2; i++) {
      samples.setInt16(i * 2, (i * 37) % 30001 - 15000, Endian.little);
    }
    final wav = at('track.wav');
    final english = at('en.srt');
    final chinese = at('zh.srt');
    await File(wav).writeAsBytes(OxPcmAudio(sourcePcm).toWav());
    await File(english)
        .writeAsString('1\n00:00:01,125 --> 00:00:02,500\nHarbor signal\n');
    await File(chinese)
        .writeAsString('1\n00:00:01,310 --> 00:00:02,900\n航道信号\n');
    mp4 = at('selected-audio.wav');
    silent = at('without-sound.mp4');
    mkv = at('dual-captions');
    await _ffmpeg([
      '-f',
      'lavfi',
      '-i',
      'color=c=red:s=160x96:r=10:d=4',
      '-itsoffset',
      '0.750',
      '-i',
      wav,
      '-i',
      english,
      '-map',
      '0:v',
      '-map',
      '1:a',
      '-map',
      '2:s',
      '-c:v',
      'mpeg4',
      '-threads',
      '1',
      '-c:a',
      'aac',
      '-c:s',
      'mov_text',
      '-metadata:s:s:0',
      'language=eng',
      '-f',
      'mp4',
      mp4,
    ]);
    await _ffmpeg([
      '-i',
      mp4,
      '-map',
      '0:v',
      '-map',
      '0:s',
      '-c',
      'copy',
      silent,
    ]);
    await _ffmpeg([
      '-i',
      mp4,
      '-itsoffset',
      '0.750',
      '-i',
      wav,
      '-i',
      english,
      '-i',
      chinese,
      '-map',
      '0:v',
      '-map',
      '1:a',
      '-map',
      '2:s',
      '-map',
      '3:s',
      '-c:v',
      'copy',
      '-c:a',
      'pcm_s16le',
      '-c:s',
      'srt',
      '-metadata:s:s:1',
      'title=中文',
      '-f',
      'matroska',
      mkv,
    ]);
    scenes = at('scenes.mp4');
    shifted = at('scenes-offset.mkv');
    await _ffmpeg([
      '-f',
      'lavfi',
      '-i',
      'color=c=red:s=160x96:r=20:d=4',
      '-vf',
      "drawbox=x=0:y=0:w=iw:h=ih:c=blue:t=fill:enable='gte(t,1.7)',"
          "drawbox=x=30:y=22:w=19:h=10:c=white:t=fill:enable='between(t,2.6,2.75)'",
      '-c:v',
      'mpeg4',
      '-bf',
      '2',
      '-threads',
      '1',
      scenes,
    ]);
    await _ffmpeg([
      '-i',
      scenes,
      '-c',
      'copy',
      '-output_ts_offset',
      '5',
      shifted,
    ]);
  });

  bool needTools() {
    if (!available) markTestSkipped('FFmpeg tools are unavailable');
    return available;
  }

  test('非零起点的 MKV 和 MP4 共用从零起算的时间条及取帧边界', () async {
    if (!needTools()) return;
    final shiftedMp4 = '${dir.path}/timestamp.mp4';
    final shiftedAudio = '${dir.path}/timestamp-audio.mkv';
    for (final pair in [(scenes, shiftedMp4), (mkv, shiftedAudio)]) {
      await _ffmpeg(['-i', pair.$1, '-map', '0', '-c', 'copy', '-output_ts_offset', '5', pair.$2]);
    }
    for (final file in [scenes, shifted, shiftedMp4, shiftedAudio]) {
      final info = await OxWorkspaceFfmpegVideo.info(file);
      expect(info['durationMs'], 4000, reason: File(file).uri.pathSegments.last);
      final last = await OxWorkspaceFfmpegVideo.frames(file, startMs: 3900, endMs: 4000, limit: 1);
      expect(last.single.timeMs, inInclusiveRange(3900, 3999));
      await expectLater(
        OxWorkspaceFfmpegVideo.frames(file, startMs: 4500, endMs: 5500, limit: 1),
        throwsFormatException,
      );
    }
    final info = await OxWorkspaceFfmpegVideo.info(shiftedAudio);
    expect(info['audioDurationMs'], 2750);
    expect(
      await OxWorkspaceFfmpegVideo.pcm(shiftedAudio, startMs: 1379, endMs: 1531),
      await OxWorkspaceFfmpegVideo.pcm(mkv, startMs: 1379, endMs: 1531),
    );
    expect(await OxWorkspaceFfmpegVideo.subtitles(shiftedAudio, trackId: 2),
        await OxWorkspaceFfmpegVideo.subtitles(mkv, trackId: 2));
  });

  test('从内容识别 MP4、AAC、MovText 以及无声音轨的视频', () async {
    if (!needTools()) return;
    final info = await OxWorkspaceFfmpegVideo.info(mp4);
    expect(info['durationMs'], 4000);
    expect(info['hasAudio'], isTrue);
    expect(info['audioDurationMs'] as int, closeTo(2750, 64));
    expect((info['width'], info['height']), (160, 96));
    expect(info['tracks'], [
      {'id': 2, 'label': '字幕轨 3 · eng'},
    ]);
    expect(await OxWorkspaceFfmpegVideo.subtitles(mp4, trackId: 2), [
      {'startMs': 1125, 'endMs': 2500, 'text': 'Harbor signal'},
    ]);
    final onlyVideo = await OxWorkspaceFfmpegVideo.info(silent);
    expect(onlyVideo['hasAudio'], isFalse);
    expect(onlyVideo['durationMs'], 4000);
    expect((onlyVideo['tracks'] as List).single['id'], 1);
    expect(
      await OxWorkspaceFfmpegVideo.subtitles(silent, trackId: 1),
      hasLength(1),
    );
    await expectLater(
      OxWorkspaceFfmpegVideo.pcm(silent, startMs: 0, endMs: 100),
      throwsFormatException,
    );
  });

  test('Matroska 两条字幕保持各自位置，PCM 保留音轨偏移和尾部静音', () async {
    if (!needTools()) return;
    final info = await OxWorkspaceFfmpegVideo.info(mkv);
    expect(info['durationMs'], 4000);
    expect(info['audioDurationMs'], 2750);
    expect(info['tracks'], [
      {'id': 2, 'label': '字幕轨 3'},
      {'id': 3, 'label': '中文'},
    ]);
    expect(await OxWorkspaceFfmpegVideo.subtitles(mkv, trackId: 2), [
      {'startMs': 1125, 'endMs': 2500, 'text': 'Harbor signal'},
    ]);
    expect(await OxWorkspaceFfmpegVideo.subtitles(mkv, trackId: 3), [
      {'startMs': 1310, 'endMs': 2900, 'text': '航道信号'},
    ]);
    await expectLater(
      OxWorkspaceFfmpegVideo.subtitles(mkv, trackId: 1),
      throwsFormatException,
    );

    Uint8List expected(int start, int end) =>
        sourcePcm.sublist(start * _bytesPerMs, end * _bytesPerMs);
    final onset = await OxWorkspaceFfmpegVideo.pcm(
      mkv,
      startMs: 500,
      endMs: 850,
    );
    expect(onset, [...Uint8List(250 * _bytesPerMs), ...expected(0, 100)]);
    expect(
      await OxWorkspaceFfmpegVideo.pcm(mkv, startMs: 1379, endMs: 1831),
      expected(629, 1081),
    );
    expect(await OxWorkspaceFfmpegVideo.pcm(mkv, startMs: 2500, endMs: 3050), [
      ...expected(1750, 2000),
      ...Uint8List(300 * _bytesPerMs),
    ]);
    expect(
      await OxWorkspaceFfmpegVideo.pcm(mkv, startMs: 3500, endMs: 4000),
      Uint8List(500 * _bytesPerMs),
    );
    await expectLater(
      OxWorkspaceFfmpegVideo.pcm(mkv, startMs: 3500, endMs: 4001),
      throwsFormatException,
    );
    await expectLater(
      OxWorkspaceFfmpegVideo.pcm(mkv, startMs: 0, endMs: 30001),
      throwsFormatException,
    );
  });

  test('无音轨视频选取首帧、改色、短时局部变化与稀疏样本', () async {
    if (!needTools()) return;
    final frames = await OxWorkspaceFfmpegVideo.frames(
      scenes,
      startMs: 0,
      endMs: 4000,
      limit: 5,
    );
    expect(frames.map((frame) => frame.timeMs), [0, 1700, 2600, 2800, 3900]);
    expect(
      frames.map((frame) => frame.jpeg.length),
      everyElement(inInclusiveRange(4, 262144)),
    );
    final red = await _pixel(frames[0].jpeg, 80, 48);
    final blue = await _pixel(frames[1].jpeg, 80, 48);
    final white = await _pixel(frames[2].jpeg, 38, 26);
    expect((red.width, red.height), (160, 96));
    expect(red.rgb & 0xff0000, greaterThan(0xe00000));
    expect(red.rgb & 0xff, lessThan(0x20));
    expect(blue.rgb & 0x0000ff, greaterThan(0xe0));
    expect(blue.rgb >> 16, lessThan(0x20));
    expect([
      for (final shift in [16, 8, 0]) (white.rgb >> shift) & 0xff,
    ], everyElement(greaterThan(0xf0)));
  });

  test('非零容器起点与 seek 均保持原播放轴，窗口末点排除', () async {
    if (!needTools()) return;
    final frames = await OxWorkspaceFfmpegVideo.frames(
      shifted,
      startMs: 1176,
      endMs: 3000,
      limit: 4,
    );
    final times = frames.map((frame) => frame.timeMs);
    expect(times, hasLength(4));
    expect(times.first, 1200);
    expect(times, containsAllInOrder([1700, 2600]));
    expect(times, everyElement(inInclusiveRange(1176, 2999)));
    final first = await OxWorkspaceFfmpegVideo.frames(
      shifted,
      startMs: 1176,
      endMs: 1250,
      limit: 1,
    );
    expect(first.single.timeMs, 1200);
    final empty = await OxWorkspaceFfmpegVideo.frames(
      shifted,
      startMs: 1201,
      endMs: 1250,
      limit: 8,
    );
    expect(empty, isEmpty);
  });

  test('拒绝倒序、越界、超过 30 秒或帧数超限的画面请求', () async {
    if (!needTools()) return;
    for (final range in [
      (start: -1, end: 1000, limit: 2),
      (start: 1000, end: 1000, limit: 2),
      (start: 1000, end: 4001, limit: 2),
      (start: 0, end: 30001, limit: 2),
      (start: 0, end: 1000, limit: 0),
      (start: 0, end: 1000, limit: 9),
    ]) {
      await expectLater(
        OxWorkspaceFfmpegVideo.frames(
          scenes,
          startMs: range.start,
          endMs: range.end,
          limit: range.limit,
        ),
        throwsFormatException,
      );
    }
  });

  test('JPEG 应用显示旋转，按显示比例限制最长边', () async {
    if (!needTools()) return;
    final landscape = '${dir.path}/landscape.mp4';
    final portrait = '${dir.path}/portrait.mp4';
    await _ffmpeg([
      '-f',
      'lavfi',
      '-i',
      'color=c=red:s=1280x640:r=1:d=1',
      '-vf',
      'drawbox=x=0:y=320:w=iw:h=320:c=blue:t=fill,setsar=4/3',
      '-c:v',
      'mpeg4',
      '-threads',
      '1',
      landscape,
    ]);
    final help = (await Process.run('ffmpeg', ['-h', 'full'])).stdout as String;
    final displayRotation = help.contains('-display_rotation');
    await _ffmpeg([
      if (displayRotation) ...['-display_rotation', '90'],
      '-i',
      landscape,
      '-c',
      'copy',
      if (!displayRotation) ...['-metadata:s:v:0', 'rotate=90'],
      portrait,
    ]);
    final frames = await OxWorkspaceFfmpegVideo.frames(
      portrait,
      startMs: 0,
      endMs: 1000,
      limit: 8,
    );
    final jpeg = frames.single.jpeg;
    expect(frames.single.timeMs, 0);
    final left = await _pixel(jpeg, 25, 480);
    final right = await _pixel(jpeg, 335, 480);
    expect((left.width, left.height), (360, 960));
    expect(left.rgb & 0xff0000, greaterThan(0xe00000));
    expect(left.rgb & 0xff, lessThan(0x20));
    expect(right.rgb & 0x0000ff, greaterThan(0xe0));
    expect(right.rgb >> 16, lessThan(0x20));
  });

  test('复杂画面的 JPEG 压缩结果满足单帧上限', () async {
    if (!needTools()) return;
    final noise = '${dir.path}/noise.mkv';
    await _ffmpeg([
      '-filter_threads',
      '1',
      '-f',
      'lavfi',
      '-i',
      "nullsrc=s=960x960:r=1:d=1,geq=lum='random(1)*255':cb='random(1)*255':cr='random(1)*255'",
      '-c:v',
      'ffv1',
      '-threads',
      '1',
      noise,
    ]);
    final frames = await OxWorkspaceFfmpegVideo.frames(
      noise,
      startMs: 0,
      endMs: 1000,
      limit: 1,
    );
    expect(frames.single.timeMs, 0);
    expect(frames.single.jpeg.length, lessThanOrEqualTo(262144));
    final first = await _pixel(frames.single.jpeg, 0, 0);
    expect((first.width, first.height), (480, 480));
  });

  test('拒绝非视频、链接和引用其他文件或 HTTP URL 的清单', () async {
    if (!needTools()) return;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var requests = 0;
    server.listen((request) async {
      requests++;
      await request.response.close();
    });
    final outside = Link('${dir.path}/other.mp4')..createSync(mp4);
    final alias = Link('${dir.path}/alias')..createSync(dir.path);
    final throughAlias = File('${alias.path}/without-sound.mp4');
    final sound = File('${dir.path}/track.wav');
    final local = File('${dir.path}/local.mkv')
      ..writeAsStringSync("ffconcat version 1.0\nfile '$mp4'\n");
    final remote = File('${dir.path}/remote.mp4')
      ..writeAsStringSync(
        '#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXTINF:4,\n'
        'http://127.0.0.1:${server.port}/shared.mp4\n#EXT-X-ENDLIST\n',
      );
    for (final candidate in [outside, throughAlias, sound, local, remote]) {
      await expectLater(
        OxWorkspaceFfmpegVideo.info(candidate.path),
        throwsFormatException,
      );
      await expectLater(
        OxWorkspaceFfmpegVideo.frames(
          candidate.path,
          startMs: 0,
          endMs: 1000,
          limit: 2,
        ),
        throwsFormatException,
      );
    }
    expect(requests, 0);
  });
}
