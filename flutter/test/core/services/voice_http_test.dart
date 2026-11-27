import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/app/ox_providers.dart';
import 'package:orionekox/core/services/voice/ox_voice_http.dart';
import 'package:orionekox/core/services/voice/ox_voice_pcm.dart';

void main() {
  late HttpServer server;
  late OxSpeechSettings config;
  late OxVoiceHttp http;
  final clip = OxPcmAudio(
    Uint8List.fromList([1, 0, 3, 0, 0xff, 0xff]),
    rate: 16000,
  );

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    config = OxSpeechSettings(
      OxProviderConfig(
        id: 'voice',
        name: 'Local',
        endpoint: 'http://127.0.0.1:${server.port}/v1/chat/completions',
        models: const ['text-model'],
        selectedModel: 'text-model',
        protocol: 'openai',
        authType: 'header',
        authHeaderName: 'x-local-sample',
        apiKey: 'test-value',
      ),
      sttModel: 'stt-local',
      ttsModel: 'tts-local',
      voice: 'stock',
    );
    http = OxVoiceHttp();
  });
  tearDown(() async {
    http.close();
    await server.close(force: true);
  });

  test('uploads real PCM as multipart WAV and requests the original service voice with WAV response', () async {
    var count = 0;
    server.listen((request) async {
      final body = await request.fold<List<int>>(
        [],
        (all, chunk) => all..addAll(chunk),
      );
      expect(request.headers.value('x-local-sample'), 'test-value');
      if (++count == 1) {
        expect(request.uri.path, '/v1/audio/transcriptions');
        final boundary = request.headers.contentType!.parameters['boundary'];
        final fields = latin1.decode(body).split('--$boundary');
        expect(fields[1], contains('name="model"\r\n\r\nstt-local'));
        final file = fields.singleWhere(
          (s) => s.contains('filename="speech.wav"'),
        );
        final bytes = latin1.encode(
          file.substring(file.indexOf('\r\n\r\n') + 4, file.length - 2),
        );
        expect(OxPcmAudio.readWav(bytes).samples, clip.samples);
        request.response.write('{"text":"actual transcript"}');
      } else {
        expect(request.uri.path, '/v1/audio/speech');
        expect(jsonDecode(utf8.decode(body)), {
          'model': 'tts-local',
          'voice': 'stock',
          'input': 'Speak this.',
          'response_format': 'wav',
        });
        request.response.add(clip.toWav());
      }
      await request.response.close();
    });
    expect(await http.transcribe(config, clip), 'actual transcript');
    expect(
      (await http.synthesize(config, 'Speak this.')).samples,
      clip.samples,
    );
    expect(count, 2);
  });

  test('HTTP 409 remains visible and the next request can recover; a refused connection fails', () async {
    var attempts = 0;
    server.listen((request) async {
      await request.drain<void>();
      if (++attempts == 1) {
        request.response.statusCode = 409;
      } else {
        request.response.write('{"text":"recovered"}');
      }
      await request.response.close();
    });
    await expectLater(
      http.transcribe(config, clip),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'status',
          contains('HTTP 409'),
        ),
      ),
    );
    expect(await http.transcribe(config, clip), 'recovered');
    await server.close(force: true);
    await expectLater(
      OxVoiceHttp().transcribe(config, clip),
      throwsA(isA<SocketException>()),
    );
  });

  test('does not forward audio or headers on redirect and rejects unplayable audio', () async {
    final other = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var forwarded = 0;
    other.listen((r) async {
      forwarded++;
      await r.drain<void>();
      await r.response.close();
    });
    var seen = 0;
    server.listen((r) async {
      await r.drain<void>();
      if (++seen == 1) {
        r.response.statusCode = 307;
        r.response.headers.set(
          HttpHeaders.locationHeader,
          'http://127.0.0.1:${other.port}/other',
        );
      } else {
        r.response.add([0, 1, 2, 3]);
      }
      await r.response.close();
    });
    await expectLater(http.transcribe(config, clip), throwsFormatException);
    await expectLater(
      http.synthesize(config, 'a sentence'),
      throwsFormatException,
    );
    expect(forwarded, 0);
    await other.close(force: true);
  });

  test('cancel closes an in-flight speech request before a delayed server response', () async {
    final started = Completer<void>(), release = Completer<void>();
    server.listen((r) async {
      await r.drain<void>();
      started.complete();
      await release.future;
      r.response.add(clip.toWav());
      try {
        await r.response.close();
      } on IOException {
        /* client cancelled */
      }
    });
    final stopped = expectLater(
      http.synthesize(config, 'cancelled'),
      throwsA(anything),
    );
    await started.future;
    http.close();
    release.complete();
    await stopped;
    await expectLater(http.transcribe(config, clip), throwsFormatException);
  });
}
