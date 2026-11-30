@TestOn('linux')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_video_linux.dart';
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

void main() {
  late Directory dir;
  late String mp4, mkv, silent;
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
  });

  bool needTools() {
    if (!available) markTestSkipped('FFmpeg tools are unavailable');
    return available;
  }

  test('从内容识别 MP4、AAC、MovText 以及无声音轨的视频', () async {
    if (!needTools()) return;
    final info = await OxWorkspaceVideoLinux.info(mp4);
    expect(info['durationMs'], 4000);
    expect(info['hasAudio'], isTrue);
    expect(info['audioDurationMs'] as int, closeTo(2750, 64));
    expect((info['width'], info['height']), (160, 96));
    expect(info['tracks'], [
      {'id': 2, 'label': '字幕轨 3 · eng'},
    ]);
    expect(await OxWorkspaceVideoLinux.subtitles(mp4, trackId: 2), [
      {'startMs': 1125, 'endMs': 2500, 'text': 'Harbor signal'},
    ]);
    final onlyVideo = await OxWorkspaceVideoLinux.info(silent);
    expect(onlyVideo['hasAudio'], isFalse);
    expect(onlyVideo['durationMs'], 4000);
    expect((onlyVideo['tracks'] as List).single['id'], 1);
    expect(
      await OxWorkspaceVideoLinux.subtitles(silent, trackId: 1),
      hasLength(1),
    );
    await expectLater(
      OxWorkspaceVideoLinux.pcm(silent, startMs: 0, endMs: 100),
      throwsFormatException,
    );
  });

  test('Matroska 两条字幕保持各自位置，PCM 保留音轨偏移和尾部静音', () async {
    if (!needTools()) return;
    final info = await OxWorkspaceVideoLinux.info(mkv);
    expect(info['durationMs'], 4000);
    expect(info['audioDurationMs'], 2750);
    expect(info['tracks'], [
      {'id': 2, 'label': '字幕轨 3'},
      {'id': 3, 'label': '中文'},
    ]);
    expect(await OxWorkspaceVideoLinux.subtitles(mkv, trackId: 2), [
      {'startMs': 1125, 'endMs': 2500, 'text': 'Harbor signal'},
    ]);
    expect(await OxWorkspaceVideoLinux.subtitles(mkv, trackId: 3), [
      {'startMs': 1310, 'endMs': 2900, 'text': '航道信号'},
    ]);
    await expectLater(
      OxWorkspaceVideoLinux.subtitles(mkv, trackId: 1),
      throwsFormatException,
    );

    Uint8List expected(int start, int end) =>
        sourcePcm.sublist(start * _bytesPerMs, end * _bytesPerMs);
    final onset = await OxWorkspaceVideoLinux.pcm(
      mkv,
      startMs: 500,
      endMs: 850,
    );
    expect(onset, [...Uint8List(250 * _bytesPerMs), ...expected(0, 100)]);
    expect(
      await OxWorkspaceVideoLinux.pcm(mkv, startMs: 1379, endMs: 1831),
      expected(629, 1081),
    );
    expect(await OxWorkspaceVideoLinux.pcm(mkv, startMs: 2500, endMs: 3050), [
      ...expected(1750, 2000),
      ...Uint8List(300 * _bytesPerMs),
    ]);
    expect(
      await OxWorkspaceVideoLinux.pcm(mkv, startMs: 3500, endMs: 4000),
      Uint8List(500 * _bytesPerMs),
    );
    await expectLater(
      OxWorkspaceVideoLinux.pcm(mkv, startMs: 3500, endMs: 4001),
      throwsFormatException,
    );
    await expectLater(
      OxWorkspaceVideoLinux.pcm(mkv, startMs: 0, endMs: 30001),
      throwsFormatException,
    );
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
    final sound = File('${dir.path}/track.wav');
    final local = File('${dir.path}/local.mkv')
      ..writeAsStringSync("ffconcat version 1.0\nfile '$mp4'\n");
    final remote = File('${dir.path}/remote.mp4')
      ..writeAsStringSync(
        '#EXTM3U\n#EXT-X-TARGETDURATION:4\n#EXTINF:4,\n'
        'http://127.0.0.1:${server.port}/shared.mp4\n#EXT-X-ENDLIST\n',
      );
    for (final candidate in [outside, sound, local, remote]) {
      await expectLater(
        OxWorkspaceVideoLinux.info(candidate.path),
        throwsFormatException,
      );
    }
    expect(requests, 0);
  });
}
