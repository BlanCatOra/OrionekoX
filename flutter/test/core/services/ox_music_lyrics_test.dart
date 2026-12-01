import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/music/ox_timed_lyrics.dart';
import 'package:orionekox/core/services/tools/ox_music_lyrics_tool.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('歌词按时间排序，重复时标、翻译与间奏都能定位', () {
    final lyrics = OxTimedLyrics.fromNetease({
      'lrc': {
        'lyric':
            '[offset:100]\r\n[ti:练习]\r\n'
            '[00:04.12][00:10.500]重复的一句\r\n'
            '[00:02.5]第一句\r\n[00:07.000]\r\n',
      },
      'tlyric': {'lyric': '[offset:100]\n[00:04.12]Repeat'},
    });
    expect(lyrics.lines.map((line) => line.startMs), [2400, 4020, 6900, 10400]);
    expect(
      lyrics.read(positionMs: 2399),
      isNot(contains('current_line_start_ms')),
    );
    expect(lyrics.read(positionMs: 4020)['current_line_start_ms'], 4020);
    expect(
      lyrics.read(positionMs: 7150),
      isNot(contains('current_line_start_ms')),
    );
    expect(lyrics.read(query: 'repeat')['lines'], [
      {'start_ms': 4020, 'text': '重复的一句', 'translation': 'Repeat'},
    ]);
  });

  test('逐字歌词可回退到按句查询，分页连续且精确', () {
    final lyrics = OxTimedLyrics.fromNetease({
      'yrc': {
        'lyric': List.generate(
          10,
          (index) => '[${index * 1000},1000](${index * 1000},1000,0)段落 $index',
        ).join('\n'),
      },
    });
    final first = lyrics.read();
    expect((first['lines'] as List).length, 7);
    expect(first['next_offset'], 7);
    final next = lyrics.read(offset: first['next_offset']! as int);
    expect((next['lines'] as List).first, {'start_ms': 7000, 'text': '段落 7'});
    expect(next, isNot(contains('next_offset')));
    expect(OxTimedLyrics.fromNetease({'lrc': {}}).read()['state'], 'no_lyrics');
  });

  test('工具通过验证过的邀请码读取曲目歌词，只把歌曲 ID 发到上游', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final allowed = HttpOverrides.runWithHttpOverrides(
      HttpClient.new,
      _LoopbackHttpOverrides(),
    );
    addTearDown(() => allowed.close(force: true));
    Uri? upstream;
    final received = <Uri>[];
    server.listen((request) async {
      received.add(request.uri);
      request.response.headers.contentType = ContentType.json;
      request.response.write(
        jsonEncode({
          'code': 200,
          'lrc': {'lyric': '[00:01.000]开头\n[00:02.500]下一句'},
        }),
      );
      await request.response.close();
    });
    final registry = OxToolRegistry()..upsert(OxMusicLyricsTool.spec);
    final executor = OxToolExecutor(registry: registry);
    OxMusicLyricsTool.bind(executor);

    Future<OxToolExecutionResult> invoke(String invitation) =>
        HttpOverrides.runZoned(
          () => executor.execute(
            callId: 'lyrics',
            toolName: OxMusicLyricsTool.name,
            arguments: {'invite_url': invitation, 'position_ms': 3000},
          ),
          createHttpClient: (_) => _LyricsFixtureClient(allowed, (uri) {
            upstream = uri;
            return uri.replace(
              scheme: 'http',
              host: server.address.address,
              port: server.port,
            );
          }),
        );

    final response = await invoke(
      'https://st.music.163.com/listen-together/share/?roomId=room-qa&inviterId=42&songId=1234',
    );
    expect(response.ok, isTrue, reason: response.error);
    final output = jsonDecode(response.output) as Map;
    expect(output['current_line_start_ms'], 2500);
    expect(output['song_id'], '1234');
    expect(upstream?.host, 'music.163.com');
    expect(upstream?.path, '/api/song/lyric/v1');
    expect(received.single.queryParameters['id'], '1234');
    expect(received.single.queryParameters, isNot(contains('roomId')));
    expect(received.single.queryParameters, isNot(contains('inviterId')));

    final invalid = await invoke(
      'https://st.music.163.com/listen-together/share/?roomId=room-qa&inviterId=42&songId=1234&songId=555',
    );
    expect(invalid.ok, isFalse);
    expect(received, hasLength(1));
  });

  test('播放器歌词用当前版本进度定位，切歌时丢弃上一首歌词', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final client = HttpOverrides.runWithHttpOverrides(
      HttpClient.new,
      _LoopbackHttpOverrides(),
    );
    addTearDown(() => client.close(force: true));
    final paths = <String>[];
    server.listen((request) async {
      paths.add(request.uri.path);
      if (request.uri.path == '/api/search/get/web') {
        expect(request.uri.queryParameters['s'], '晨光 林晓');
        request.response.write(
          jsonEncode({
            'code': 200,
            'result': {
              'songs': [
                for (final (id, duration) in [(123, 120000), (456, 180000)])
                  {
                    'id': id,
                    'name': '晨光',
                    'artists': [
                      {'name': '林晓'},
                    ],
                    'duration': duration,
                  },
              ],
            },
          }),
        );
      } else {
        expect(request.uri.queryParameters['id'], '123');
        request.response.write(
          jsonEncode({
            'code': 200,
            'lrc': {'lyric': '[00:01]第一句\n[00:04]第二句'},
          }),
        );
      }
      await request.response.close();
    });

    const channel = MethodChannel('orionekox/music_playback');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var reads = 0;
    var changeTrack = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'snapshot');
      final first = reads++ % 2 == 0;
      final switched = !first && changeTrack;
      return {
        'status': 'ready',
        'track_key': switched ? 'another-song' : 'song',
        'title': switched ? '落日' : '晨光',
        'artist': '林晓',
        'position_ms': first ? 3600 : 4300,
        'duration_ms': 120000,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final registry = OxToolRegistry()..upsert(OxMusicPlaybackTool.spec);
    final executor = OxToolExecutor(registry: registry);
    OxMusicPlaybackTool.bind(executor);
    Future<OxToolExecutionResult> invoke({required bool confirmed}) =>
        HttpOverrides.runZoned(
          () => executor.execute(
            callId: 'now-playing',
            toolName: OxMusicPlaybackTool.name,
            arguments: {'view': 'lyrics'},
            confirmed: confirmed,
          ),
          createHttpClient: (_) => _LyricsFixtureClient(client, (uri) {
            expect(uri.host, 'music.163.com');
            return uri.replace(
              scheme: 'http',
              host: server.address.address,
              port: server.port,
            );
          }),
        );

    expect((await invoke(confirmed: false)).needsConfirmation, isTrue);
    expect(reads, 0);
    final result = await invoke(confirmed: true);
    expect(result.ok, isTrue, reason: result.error);
    final output = jsonDecode(result.output) as Map;
    expect(output['song_id'], '123');
    expect(output['position_ms'], 4300);
    expect((output['lyrics'] as Map)['current_line_start_ms'], 4000);
    expect(paths, ['/api/search/get/web', '/api/song/lyric/v1']);

    changeTrack = true;
    final switched = await invoke(confirmed: true);
    expect(switched.ok, isTrue, reason: switched.error);
    final newer = jsonDecode(switched.output) as Map;
    expect(newer['title'], '落日');
    expect(newer['lyrics'], {'state': 'track_changed'});
    expect(newer, isNot(contains('song_id')));
  });
}

class _LoopbackHttpOverrides extends HttpOverrides {}

class _LyricsFixtureClient implements HttpClient {
  _LyricsFixtureClient(this.client, this.redirect);

  final HttpClient client;
  final Uri Function(Uri) redirect;

  @override
  set connectionTimeout(Duration? value) => client.connectionTimeout = value;

  @override
  Future<HttpClientRequest> getUrl(Uri url) => client.getUrl(redirect(url));

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
