import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:orionekox/core/services/attachments/ox_music_invitation.dart';
import 'package:orionekox/core/services/music/ox_music_playback.dart';
import 'package:orionekox/core/services/music/ox_timed_lyrics.dart';

import 'ox_tool_executor.dart';
import 'ox_tool_registry.dart';

abstract final class OxMusicLyricsTool {
  static const name = 'music_lyrics';
  static const spec = OxToolSpec(
    name: name,
    source: OxToolSource.builtin,
    policy: OxToolPolicy.auto,
    description: '按歌曲 ID 或网易云一起听邀请查询带时间戳的歌词。传入已知的播放位置可查该位置附近的歌词。',
    permissions: ['联网访问'],
    inputSchema: {
      'type': 'object',
      'properties': {
        'song_id': {'type': 'string', 'pattern': r'^[1-9]\d{0,19}$'},
        'invite_url': {'type': 'string', 'maxLength': 4096},
        'position_ms': {'type': 'integer', 'minimum': 0, 'maximum': 86400000},
        'query': {'type': 'string', 'maxLength': 100},
        'offset': {'type': 'integer', 'minimum': 0},
      },
      'oneOf': [
        {
          'required': ['song_id'],
        },
        {
          'required': ['invite_url'],
        },
      ],
      'additionalProperties': false,
    },
  );

  static void bind(OxToolExecutor executor) {
    executor.registerCancellableLocalHandler(name, (
      args,
      _,
      cancellation,
      checkCurrent,
      _,
    ) async {
      final songId = _resolveSong(args);
      final position = args['position_ms'];
      final query = args['query'] ?? '';
      final offset = args['offset'] ?? 0;
      if ((position != null &&
              (position is! int || position < 0 || position > 86400000)) ||
          query is! String ||
          query.length > 100 ||
          offset is! int ||
          offset < 0) {
        throw const OxToolExecutionError('请检查歌词位置、搜索词和分页参数。');
      }

      final lyrics = await _NeteaseMusic.request(
        cancellation,
        checkCurrent,
        (catalog) => catalog.lyrics(songId),
      );
      return (
        text: jsonEncode({
          'song_id': songId,
          ...lyrics.read(
            positionMs: position as int?,
            query: query.trim(),
            offset: offset,
          ),
        }),
        memorySources: null,
        image: null,
      );
    });
  }

  static String _resolveSong(Map<String, dynamic> args) {
    final rawId = args['song_id'];
    final url = args['invite_url'];
    final String? id;
    if (rawId is String && url == null) {
      id = rawId;
    } else if (rawId == null && url is String && url.length <= 4096) {
      final invite = OxMusicInvitation.fromShare(url);
      final ids = invite?.uri.queryParametersAll['songId'];
      id = ids?.singleOrNull;
    } else {
      id = null;
    }
    if (id == null || !_NeteaseMusic.songId.hasMatch(id)) {
      throw const OxToolExecutionError('请提供网易云歌曲 ID 或带有曲目的有效一起听邀请。');
    }
    return id;
  }
}

abstract final class OxMusicPlaybackTool {
  static const name = 'music_playback';
  static const spec = OxToolSpec(
    name: name,
    source: OxToolSource.builtin,
    policy: OxToolPolicy.ask,
    description: '读取 Android 网易云音乐的当前歌曲、播放进度、附近歌词或播放队列。',
    permissions: ['网易云音乐播放状态'],
    inputSchema: {
      'type': 'object',
      'properties': {
        'view': {
          'type': 'string',
          'enum': ['track', 'lyrics', 'queue'],
          'description': 'track 读取当前歌曲，lyrics 查询当前播放位置附近的歌词，queue 读取播放队列',
        },
        'query': {'type': 'string', 'maxLength': 100},
        'offset': {'type': 'integer', 'minimum': 0, 'maximum': 2147483647},
      },
      'additionalProperties': false,
    },
  );

  static void bind(OxToolExecutor executor) {
    executor.registerCancellableLocalHandler(name, (
      args,
      _,
      cancellation,
      checkCurrent,
      _,
    ) async {
      final view = args['view'] ?? 'track';
      final offset = args['offset'] ?? 0;
      final query = args['query'] ?? '';
      if (!const {'track', 'lyrics', 'queue'}.contains(view) ||
          offset is! int ||
          offset < 0 ||
          offset > 0x7fffffff ||
          query is! String ||
          query.length > 100) {
        throw const OxToolExecutionError('请检查播放查询类型、关键词和分页参数。');
      }
      checkCurrent();
      var track = await OxMusicPlayback.read(
        queueOffset: view == 'queue' ? offset : null,
      );
      checkCurrent();
      final snapshot = <String, Object?>{};
      if (track.status == OxMusicPlaybackStatus.ready && view == 'lyrics') {
        final result = await _NeteaseMusic.request(cancellation, checkCurrent, (
          catalog,
        ) async {
          final id = track.songId ?? await catalog.identify(track);
          return (id: id, lyrics: id == null ? null : await catalog.lyrics(id));
        });
        final current = await OxMusicPlayback.read();
        checkCurrent();
        if (current.status == OxMusicPlaybackStatus.ready &&
            current.trackKey == track.trackKey) {
          if (result.id case final id?) snapshot['song_id'] = id;
          snapshot['lyrics'] =
              result.lyrics?.read(
                positionMs: current.positionMs,
                query: query.trim(),
                offset: offset,
              ) ??
              {'state': 'track_unmatched'};
        } else if (current.status == OxMusicPlaybackStatus.ready) {
          snapshot['lyrics'] = {'state': 'track_changed'};
        }
        track = current;
      }
      return (
        text: jsonEncode({
          'status': track.status.name,
          'title': ?track.title,
          'artist': ?track.artist,
          'album': ?track.album,
          'song_id': ?track.songId,
          'playback': ?track.playback,
          'position_ms': ?track.positionMs,
          'duration_ms': ?track.durationMs,
          if (view == 'queue')
            'queue_state': track.queue == null ? 'unavailable' : 'available',
          if (track.queue case final queue?)
            'queue': [
              for (final item in queue)
                {
                  'title': item.title,
                  'artist': ?item.artist,
                  if (item.current) 'current': true,
                },
            ],
          'queue_name': ?track.queueName,
          'queue_total': ?track.queueTotal,
          'next_offset': ?track.nextOffset,
          ...snapshot,
        }),
        memorySources: null,
        image: null,
      );
    });
  }
}

class _NeteaseMusic {
  _NeteaseMusic(this._client, this._checkCurrent);

  final HttpClient _client;
  final void Function() _checkCurrent;
  static final songId = RegExp(r'^[1-9]\d{0,19}$');
  static const _timeout = Duration(seconds: 10);

  static Future<T> request<T>(
    OxToolCancellation? cancellation,
    void Function() checkCurrent,
    Future<T> Function(_NeteaseMusic) action,
  ) async {
    final client = HttpClient()..connectionTimeout = _timeout;
    cancellation?.onCancel = () => client.close(force: true);
    try {
      return await action(_NeteaseMusic(client, checkCurrent));
    } on TimeoutException {
      throw const OxToolExecutionError('网易云音乐请求超时。');
    } on IOException {
      checkCurrent();
      throw const OxToolExecutionError('无法连接网易云音乐。');
    } on FormatException {
      throw const OxToolExecutionError('无法读取网易云音乐返回的数据。');
    } finally {
      cancellation?.onCancel = null;
      client.close(force: true);
    }
  }

  Future<OxTimedLyrics> lyrics(String id) async {
    final data = await _get('/api/song/lyric/v1', {
      'id': id,
      'lv': '0',
      'tv': '0',
      'yv': '0',
    });
    return OxTimedLyrics.fromNetease(data);
  }

  Future<String?> identify(OxMusicPlayback track) async {
    final title = track.title;
    final artist = track.artist;
    if (title == null || artist == null) return null;
    final data = await _get('/api/search/get/web', {
      's': '$title $artist',
      'type': '1',
      'limit': '12',
      'offset': '0',
    });
    final result = data['result'];
    final songs = result is Map ? result['songs'] : null;
    if (songs is! List) return null;
    String normalize(String value) =>
        value.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final expectedArtist = normalize(artist);
    final expectedTitle = normalize(title);
    final matches = <String>{};
    for (final song in songs) {
      if (song is! Map ||
          song['name'] is! String ||
          normalize(song['name'] as String) != expectedTitle) {
        continue;
      }
      final artists = song['artists'];
      if (artists is! List) continue;
      final names = [
        for (final entry in artists)
          if (entry is Map)
            if (entry['name'] case final String name) normalize(name),
      ];
      if (names.isEmpty ||
          (names.length == 1
              ? names.single != expectedArtist
              : !['/', '、', ',', '&'].any(
                  (separator) => names.join(separator) == expectedArtist,
                ))) {
        continue;
      }
      final duration = song['duration'];
      final reported = track.durationMs;
      if (reported != null &&
          duration is num &&
          (duration - reported).abs() > 2000) {
        continue;
      }
      final id = song['id'].toString();
      if (songId.hasMatch(id)) matches.add(id);
    }
    return matches.singleOrNull;
  }

  Future<Map<dynamic, dynamic>> _get(
    String path,
    Map<String, String> query,
  ) async {
    _checkCurrent();
    final request = await _client
        .getUrl(Uri.https('music.163.com', path, query))
        .timeout(_timeout);
    _checkCurrent();
    request.followRedirects = false;
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    final response = await request.close().timeout(_timeout);
    if (response.statusCode != HttpStatus.ok) {
      throw OxToolExecutionError('网易云音乐请求失败（HTTP ${response.statusCode}）。');
    }
    final buffer = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(_timeout)) {
      _checkCurrent();
      if (buffer.length + chunk.length > 1024 * 1024) {
        throw const OxToolExecutionError('网易云音乐响应超过读取上限。');
      }
      buffer.add(chunk);
    }
    _checkCurrent();
    final data = jsonDecode(utf8.decode(buffer.takeBytes()));
    if (data is! Map || data['code'] != 200) {
      throw const OxToolExecutionError('网易云音乐未返回查询结果。');
    }
    return data;
  }
}
