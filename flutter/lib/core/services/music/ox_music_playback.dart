import 'package:flutter/services.dart';

enum OxMusicPlaybackStatus {
  ready,
  permissionRequired,
  noTrack,
  unsupported,
  unavailable,
}

typedef OxMusicQueueItem = ({String title, String? artist, bool current});

/// 当前网易云媒体会话。封面与队列只在对应视图请求时读取。
class OxMusicPlayback {
  const OxMusicPlayback._({
    required this.status,
    this.trackKey,
    this.title,
    this.artist,
    this.album,
    this.songId,
    this.playback,
    this.positionMs,
    this.durationMs,
    this.artwork,
    this.queue,
    this.queueName,
    this.queueTotal,
    this.nextOffset,
  });

  final OxMusicPlaybackStatus status;
  final String? trackKey;
  final String? title;
  final String? artist;
  final String? album;
  final String? songId;
  final String? playback;
  final int? positionMs;
  final int? durationMs;
  final Uint8List? artwork;
  final List<OxMusicQueueItem>? queue;
  final String? queueName;
  final int? queueTotal;
  final int? nextOffset;

  static const _channel = MethodChannel('orionekox/music_playback');

  static Future<OxMusicPlayback> read({
    String? artworkKey,
    int? queueOffset,
  }) async {
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>('snapshot', {
        'artworkKey': ?artworkKey,
        'queueOffset': ?queueOffset,
      });
      if (raw == null) {
        return const OxMusicPlayback._(
          status: OxMusicPlaybackStatus.unavailable,
        );
      }
      final status = switch (raw['status']) {
        'ready' => OxMusicPlaybackStatus.ready,
        'permission_required' => OxMusicPlaybackStatus.permissionRequired,
        'no_track' => OxMusicPlaybackStatus.noTrack,
        'unsupported' => OxMusicPlaybackStatus.unsupported,
        _ => OxMusicPlaybackStatus.unavailable,
      };
      if (status != OxMusicPlaybackStatus.ready) {
        return OxMusicPlayback._(status: status);
      }
      final title = raw['title'];
      final key = raw['track_key'];
      if (title is! String || key is! String) {
        return const OxMusicPlayback._(
          status: OxMusicPlaybackStatus.unavailable,
        );
      }
      String? stringOf(String key) => switch (raw[key]) {
        final String value when value.isNotEmpty => value,
        _ => null,
      };
      int? intOf(String key) => switch (raw[key]) {
        final int value when value >= 0 => value,
        _ => null,
      };
      final queue = raw['queue'];
      final artwork = raw['artwork'];
      return OxMusicPlayback._(
        status: status,
        trackKey: key,
        title: title,
        artist: stringOf('artist'),
        album: stringOf('album'),
        songId: stringOf('song_id'),
        playback: stringOf('playback'),
        positionMs: intOf('position_ms'),
        durationMs: intOf('duration_ms'),
        artwork: artwork is Uint8List ? artwork : null,
        queue: queue is List
            ? List<OxMusicQueueItem>.unmodifiable([
                for (final item in queue)
                  if (item is Map)
                    if (item['title'] case final String title)
                      (
                        title: title,
                        artist: item['artist'] is String
                            ? item['artist'] as String
                            : null,
                        current: item['current'] == true,
                      ),
              ])
            : null,
        queueName: stringOf('queue_name'),
        queueTotal: intOf('queue_total'),
        nextOffset: intOf('next_offset'),
      );
    } on MissingPluginException {
      return const OxMusicPlayback._(status: OxMusicPlaybackStatus.unsupported);
    } on PlatformException {
      return const OxMusicPlayback._(status: OxMusicPlaybackStatus.unavailable);
    }
  }

  static Future<bool> openSettings() async {
    try {
      return await _channel.invokeMethod<bool>('openSettings') == true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
