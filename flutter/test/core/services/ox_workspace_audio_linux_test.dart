@TestOn('linux')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_ffmpeg_audio.dart';

Uint8List _wave(int durationMs) {
  final bytes = Uint8List(44 + durationMs * 32);
  final header = ByteData.sublistView(bytes);
  bytes.setRange(0, 4, ascii.encode('RIFF'));
  header.setUint32(4, bytes.length - 8, Endian.little);
  bytes.setRange(8, 16, ascii.encode('WAVEfmt '));
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little);
  header.setUint16(22, 1, Endian.little);
  header.setUint32(24, 16000, Endian.little);
  header.setUint32(28, 32000, Endian.little);
  header.setUint16(32, 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  bytes.setRange(36, 40, ascii.encode('data'));
  header.setUint32(40, bytes.length - 44, Endian.little);
  for (var frame = 0; frame < durationMs * 16; frame++) {
    header.setInt16(
      44 + 2 * frame,
      (frame * 431) % 20000 - 10000,
      Endian.little,
    );
  }
  return bytes;
}

Future<bool> _toolsPresent() async {
  try {
    for (final command in ['ffprobe', 'ffmpeg']) {
      if ((await Process.run(command, ['-version'])).exitCode != 0) {
        return false;
      }
    }
    return true;
  } on ProcessException {
    return false;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  var toolsPresent = false;
  setUpAll(() async => toolsPresent = await _toolsPresent());
  setUp(() => dir = Directory.systemTemp.createTempSync('ox-audio-linux-'));
  tearDown(() => dir.deleteSync(recursive: true));

  String put(String name, List<int> bytes) =>
      (File('${dir.path}/$name')..writeAsBytesSync(bytes)).path;

  test('无后缀录音按内容定位，PCM 与源线性样本逐字节对应', () async {
    if (!toolsPresent) {
      markTestSkipped('FFmpeg tools are unavailable');
      return;
    }
    const duration = 4207;
    final wave = _wave(duration);
    final path = put('original', wave);
    expect(await OxWorkspaceFfmpegAudio.durationMs(path), duration);
    final pcm = await OxWorkspaceFfmpegAudio.pcm(
      path,
      startMs: 1379,
      endMs: 1831,
    );
    expect(pcm, Uint8List.sublistView(wave, 44 + 1379 * 32, 44 + 1831 * 32));

    final tail = await OxWorkspaceFfmpegAudio.pcm(
      path,
      startMs: duration - 37,
      endMs: duration + 5,
    );
    expect(tail.length, 42 * 32);
    expect(tail.sublist(0, 37 * 32), wave.sublist(wave.length - 37 * 32));
    expect(tail.sublist(37 * 32), everyElement(0));

    await expectLater(
      OxWorkspaceFfmpegAudio.pcm(
        path,
        startMs: duration - 50,
        endMs: duration + 500,
      ),
      throwsFormatException,
    );
    await expectLater(
      OxWorkspaceFfmpegAudio.pcm(path, startMs: 0, endMs: 30001),
      throwsFormatException,
    );
  });

  test('含文件引用的清单和外部协议格式不可作为录音容器', () async {
    if (!toolsPresent) {
      markTestSkipped('FFmpeg tools are unavailable');
      return;
    }
    put('outside.wav', _wave(100));
    final local = put(
      'local-reference',
      ascii.encode("ffconcat version 1.0\nfile 'outside.wav'\n"),
    );
    final http = put(
      'network-reference',
      ascii.encode(
        '#EXTM3U\n#EXT-X-TARGETDURATION:3\n#EXTINF:3,\n'
        'http://127.0.0.1:9/outside.aac\n#EXT-X-ENDLIST\n',
      ),
    );
    await expectLater(
      OxWorkspaceFfmpegAudio.durationMs(local),
      throwsFormatException,
    );
    await expectLater(
      OxWorkspaceFfmpegAudio.durationMs(http),
      throwsFormatException,
    );
  });
}
