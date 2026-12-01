import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/music/ox_timed_lyrics.dart';
import 'package:orionekox/core/services/tools/ox_music_lyrics_tool.dart';
import 'package:orionekox/core/services/tools/ox_tool_executor.dart';
import 'package:orionekox/core/services/tools/ox_tool_registry.dart';

void main() {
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
    final allowed = HttpClient();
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
}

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
