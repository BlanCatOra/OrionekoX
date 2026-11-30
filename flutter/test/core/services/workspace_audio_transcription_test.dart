import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/attachments/ox_workspace_audio_transcription.dart';
import 'package:orionekox/core/services/voice/ox_local_speech.dart';
import 'package:orionekox/core/services/voice/ox_voice_http.dart';
import 'package:orionekox/core/services/voice/ox_voice_pcm.dart';

const _timeout = Duration(seconds: 5);
const _channel = MethodChannel('orionekox/local-speech');
const _bytesPerMs = 32;

Uint8List _pcm(int duration, List<(int, int)> spans) {
  final pcm = Uint8List(duration * _bytesPerMs);
  final data = ByteData.sublistView(pcm);
  for (final (start, end) in spans) {
    for (var i = start * 16; i < end * 16; i++) {
      data.setInt16(i * 2, i.isEven ? 4000 : -3000, Endian.little);
    }
  }
  return pcm;
}

OxSpeechSettings _settings(HttpServer server) => OxSpeechSettings(
  OxProviderConfig(
    id: 'speech',
    name: '语音服务',
    endpoint: 'http://127.0.0.1:${server.port}/v1/chat/completions',
    models: const ['model'],
    selectedModel: 'model',
    authType: 'header',
    authHeaderName: 'x-voice-test',
    apiKey: 'loopback-speech-test',
  ),
  sttModel: 'test-stt',
);

class _LoopbackHttp extends HttpOverrides {}

OxWorkspaceAudioTranscriber _remote(HttpServer server) =>
    HttpOverrides.runWithHttpOverrides(
      () => OxWorkspaceAudioTranscriber.remote(_settings(server)),
      _LoopbackHttp(),
    );

Future<OxPcmAudio> _readRequest(HttpRequest request) async {
  expect(request.uri.path, '/v1/audio/transcriptions');
  expect(request.headers.value('x-voice-test'), 'loopback-speech-test');
  final bytes = await request.fold<List<int>>(
    [],
    (out, part) => out..addAll(part),
  );
  final boundary = request.headers.contentType!.parameters['boundary'];
  final parts = latin1.decode(bytes).split('--$boundary');
  expect(parts[1], contains('name="model"\r\n\r\ntest-stt'));
  expect(parts[2], contains('name="response_format"\r\n\r\njson'));
  final file = parts.singleWhere(
    (part) => part.contains('filename="speech.wav"'),
  );
  final wav = latin1.encode(
    file.substring(file.indexOf('\r\n\r\n') + 4, file.length - 2),
  );
  return OxPcmAudio.readWav(wav);
}

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(_channel, null);
  });

  test('远端只上传实际声段并返回绝对时间，跳过无声和空白转写', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final transcriber = _remote(server);
    addTearDown(() async {
      transcriber.close();
      await server.close(force: true);
    });
    final uploads = <OxPcmAudio>[];
    const returned = ['短句', '  ', '末句', '短录音'];
    server.listen((request) async {
      uploads.add(await _readRequest(request));
      request.response.add(
        utf8.encode(jsonEncode({'text': returned[uploads.length - 1]})),
      );
      await request.response.close();
    });

    expect(transcriber.label, '语音服务 · test-stt');
    expect(await transcriber.transcribe(_pcm(600, []), startMs: 100), isEmpty);
    expect(uploads, isEmpty);
    const spans = [(1013, 1099), (5007, 5703), (29503, 30000)];
    final chunk = _pcm(30000, spans);
    expect(await transcriber.transcribe(chunk, startMs: 60000), [
      (startMs: 61013, endMs: 61099, text: '短句'),
      (startMs: 89503, endMs: 90000, text: '末句'),
    ]);
    final short = _pcm(9, [(3, 8)]);
    expect(await transcriber.transcribe(short, startMs: 123), [
      (startMs: 126, endMs: 131, text: '短录音'),
    ]);
    expect(uploads, hasLength(4));
    for (final (i, (start, end)) in spans.indexed) {
      expect(uploads[i].rate, 16000);
      expect(uploads[i].channels, 1);
      expect(
        uploads[i].samples,
        chunk.sublist(start * _bytesPerMs, end * _bytesPerMs),
      );
    }
    expect(
      uploads.last.samples,
      short.sublist(3 * _bytesPerMs, 8 * _bytesPerMs),
    );
    await expectLater(
      transcriber.transcribe(_pcm(30001, []), startMs: 0),
      throwsFormatException,
    );
  });

  test('关闭转写会断开进行中的 HTTP 连接，剩余声段不再上传', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final transcriber = _remote(server);
    final connected = Completer<void>();
    final disconnected = Completer<void>();
    Socket? socket;
    var requests = 0;
    addTearDown(() async {
      transcriber.close();
      socket?.destroy();
      await server.close(force: true);
    });
    server.listen((request) async {
      requests++;
      await request.drain<void>();
      socket = await request.response.detachSocket(writeHeaders: false);
      socket!.listen(
        (_) {},
        onDone: disconnected.complete,
        onError: (Object error) => disconnected.completeError(error),
      );
      connected.complete();
    });
    final stopped = expectLater(
      transcriber.transcribe(
        _pcm(2200, [(100, 500), (1400, 1800)]),
        startMs: 0,
      ),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('取消'),
        ),
      ),
    );
    await connected.future.timeout(_timeout);
    transcriber.close();
    await stopped.timeout(_timeout);
    await disconnected.future.timeout(_timeout);
    expect(requests, 1);
    await expectLater(
      transcriber.transcribe(_pcm(1, [(0, 1)]), startMs: 0),
      throwsFormatException,
    );
  });

  test('本机使用真实 token 时间，按句末和停顿分段，保留逆文本归一化后的正文', () async {
    final transcriber = OxWorkspaceAudioTranscriber.local();
    addTearDown(transcriber.close);
    final pcm = _pcm(2000, [(203, 1800)]);
    final timed = <Map<String, Object>>[
      {
        'text': '到达。随后离开 结束。',
        'tokens': ['到', '达', '随', '后', '离', '开', '结', '束'],
        'timestamps': [.04, .11, .27, .4, .5, .56, 1.3, 1.38],
      },
      {
        'text': '早上9点。',
        'tokens': ['早', '上', '九', '点', '。'],
        'timestamps': [.12, .3, .5, .68, .72],
      },
    ];
    final tickets = <String>{};
    messenger.setMockMethodCallHandler(_channel, (call) async {
      expect(call.method, 'recognizeTimed');
      final args = call.arguments as Map;
      expect(args['pcm'], pcm.sublist(203 * _bytesPerMs, 1800 * _bytesPerMs));
      expect(tickets.add(args['ticket'] as String), isTrue);
      return timed.removeAt(0);
    });
    expect(transcriber.label, '本机 SenseVoice');
    expect(await transcriber.transcribe(pcm, startMs: 10000), [
      (startMs: 10243, endMs: 10473, text: '到达。'),
      (startMs: 10473, endMs: 11503, text: '随后离开'),
      (startMs: 11503, endMs: 11800, text: '结束。'),
    ]);
    expect(await transcriber.transcribe(pcm, startMs: 10000), [
      (startMs: 10323, endMs: 11800, text: '早上9点。'),
    ]);
  });

  test('本机取消使用工作区票号且聊天识别继续走原方法', () async {
    final transcriber = OxWorkspaceAudioTranscriber.local();
    addTearDown(transcriber.close);
    final pending = Completer<void>(), cancelled = Completer<String>();
    final nativeResult = Completer<Object?>();
    String? ticket;
    messenger.setMockMethodCallHandler(_channel, (call) async {
      final args = call.arguments as Map;
      switch (call.method) {
        case 'recognizeTimed':
          ticket = args['ticket'] as String;
          pending.complete();
          return nativeResult.future;
        case 'cancel':
          cancelled.complete(args['ticket'] as String);
          return null;
        case 'recognize':
          expect(args['ticket'], 'voice-turn');
          return ' 原语音输入 ';
        default:
          fail('意外的方法 ${call.method}');
      }
    });
    final pcm = _pcm(100, [(0, 100)]);
    final stopped = expectLater(
      transcriber.transcribe(pcm, startMs: 0),
      throwsFormatException,
    );
    await pending.future.timeout(_timeout);
    transcriber.close();
    await stopped.timeout(_timeout);
    expect(await cancelled.future.timeout(_timeout), ticket);
    expect(ticket, startsWith('workspace-audio-'));
    nativeResult.complete({'text': '迟到结果'});
    expect(
      await OxLocalSpeech.recognize('voice-turn', OxPcmAudio(pcm)),
      '原语音输入',
    );
  });
}
