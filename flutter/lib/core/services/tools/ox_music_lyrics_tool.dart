import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:orionekox/core/services/attachments/ox_music_invitation.dart';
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

  static final _songId = RegExp(r'^[1-9]\d{0,19}$');
  static const _timeout = Duration(seconds: 10);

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

      final client = HttpClient()..connectionTimeout = _timeout;
      cancellation?.onCancel = () => client.close(force: true);
      try {
        checkCurrent();
        final request = await client
            .getUrl(
              Uri.https('music.163.com', '/api/song/lyric/v1', {
                'id': songId,
                'lv': '0',
                'tv': '0',
                'yv': '0',
              }),
            )
            .timeout(_timeout);
        checkCurrent();
        request.followRedirects = false;
        request.headers.set(HttpHeaders.acceptHeader, 'application/json');
        final response = await request.close().timeout(_timeout);
        if (response.statusCode != HttpStatus.ok) {
          throw OxToolExecutionError('歌词请求失败（HTTP ${response.statusCode}）。');
        }
        final buffer = BytesBuilder(copy: false);
        await for (final chunk in response.timeout(_timeout)) {
          checkCurrent();
          if (buffer.length + chunk.length > 1024 * 1024) {
            throw const OxToolExecutionError('歌词超过读取上限。');
          }
          buffer.add(chunk);
        }
        checkCurrent();
        final data = jsonDecode(utf8.decode(buffer.takeBytes()));
        if (data is! Map || data['code'] != 200) {
          throw const OxToolExecutionError('网易云音乐未返回可读取的歌词。');
        }
        final lyrics = OxTimedLyrics.fromNetease(data).read(
          positionMs: position as int?,
          query: query.trim(),
          offset: offset,
        );
        return (
          text: jsonEncode({'song_id': songId, ...lyrics}),
          memorySources: null,
          image: null,
        );
      } on TimeoutException {
        throw const OxToolExecutionError('歌词请求超时。');
      } on IOException {
        checkCurrent();
        throw const OxToolExecutionError('无法连接网易云音乐。');
      } on FormatException {
        throw const OxToolExecutionError('无法读取网易云音乐返回的歌词。');
      } finally {
        cancellation?.onCancel = null;
        client.close(force: true);
      }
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
    if (id == null || !_songId.hasMatch(id)) {
      throw const OxToolExecutionError('请提供网易云歌曲 ID 或带有曲目的有效一起听邀请。');
    }
    return id;
  }
}
