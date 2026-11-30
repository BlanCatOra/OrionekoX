import 'dart:io';

import 'package:flutter/services.dart';

import 'ox_workspace_audio_linux.dart';
import 'ox_workspace_video_linux.dart';

typedef OxWorkspaceAudioPlaybackStatus = ({
  int positionMs,
  int durationMs,
  bool playing,
});

final class OxWorkspaceAudioPlayback {
  const OxWorkspaceAudioPlayback._(
    this.status,
    this.stop, {
    this.setPaused,
    this.textureId,
    this.aspectRatio,
    this.quarterTurns = 0,
  });

  final Future<OxWorkspaceAudioPlaybackStatus> Function() status;
  final Future<void> Function() stop;
  final Future<OxWorkspaceAudioPlaybackStatus> Function(bool paused)? setPaused;
  final int? textureId;
  final double? aspectRatio;
  final int quarterTurns;
}

typedef OxWorkspaceSubtitleTrack = ({int id, String label});
typedef OxWorkspaceVideoCue = ({int startMs, int endMs, String text});

final class OxWorkspaceVideoInfo {
  const OxWorkspaceVideoInfo({
    required this.durationMs,
    required this.hasAudio,
    required this.tracks,
    this.audioDurationMs,
    this.width,
    this.height,
  });

  final int durationMs;
  final bool hasAudio;
  final List<OxWorkspaceSubtitleTrack> tracks;
  final int? audioDurationMs, width, height;

  double get aspectRatio =>
      width != null && height != null ? width! / height! : 16 / 9;

  static OxWorkspaceVideoInfo read(Object? raw) {
    if (raw
        case {
          'durationMs': final int duration,
          'hasAudio': final bool hasAudio,
          'tracks': final List tracks,
        }
        when duration > 0 && tracks.length <= 64) {
      final map = raw as Map;
      int? positive(String key) => switch (map[key]) {
        final int value when value > 0 => value,
        _ => null,
      };
      final found = <OxWorkspaceSubtitleTrack>[];
      final seen = <int>{};
      for (final track in tracks) {
        if (track case {'id': final int id, 'label': final String label}
            when id >= 0 &&
                label.isNotEmpty &&
                label.length <= 256 &&
                seen.add(id)) {
          found.add((id: id, label: label));
        } else {
          throw const FormatException('视频字幕轨信息无效。');
        }
      }
      return OxWorkspaceVideoInfo(
        durationMs: duration,
        hasAudio: hasAudio,
        tracks: List.unmodifiable(found),
        audioDurationMs: positive('audioDurationMs'),
        width: positive('width'),
        height: positive('height'),
      );
    }
    throw const FormatException('无法读取视频信息。');
  }

  Map<String, Object> toJson() => {
    'durationMs': durationMs,
    'hasAudio': hasAudio,
    'tracks': [
      for (final track in tracks) {'id': track.id, 'label': track.label},
    ],
    'audioDurationMs': ?audioDurationMs,
    'width': ?width,
    'height': ?height,
  };
}

/// 媒体原件由工作区解析，Android 通道仅接收摘要和字节数。
final class OxWorkspaceAudioMedia {
  const OxWorkspaceAudioMedia({
    required this.path,
    required this.digest,
    required this.byteCount,
    this.video = false,
  });

  static const _channel = MethodChannel('orionekox/file_picker');
  static const _linuxVideo = MethodChannel('orionekox/workspace-video');
  static int _serial = 0;
  final String path, digest;
  final int byteCount;
  final bool video;

  Map<String, Object> get _source => {'digest': digest, 'byteCount': byteCount};

  Future<int> durationMs() async {
    if (Platform.isLinux) {
      if (!video) return OxWorkspaceAudioLinux.durationMs(path);
      final info = await videoInfo();
      if (!info.hasAudio) throw const FormatException('视频没有可转写的音轨。');
      return info.audioDurationMs ?? info.durationMs;
    }
    final value = await _invoke<Map>('workspaceAudioInfo', _source);
    if (value?['durationMs'] case final int length when length > 0) {
      return length;
    }
    throw const FormatException('无法读取音频时长。');
  }

  Future<Uint8List> pcm({required int startMs, required int endMs}) async {
    if (startMs < 0 || endMs <= startMs || endMs - startMs > 30000) {
      throw const FormatException('音频片段超出转写范围。');
    }
    final data = Platform.isLinux
        ? await (video
              ? OxWorkspaceVideoLinux.pcm(path, startMs: startMs, endMs: endMs)
              : OxWorkspaceAudioLinux.pcm(path, startMs: startMs, endMs: endMs))
        : await _invoke<Uint8List>('workspaceAudioPcm', {
            ..._source,
            'startMs': startMs,
            'endMs': endMs,
          });
    if (data == null || data.length != 32 * (endMs - startMs)) {
      throw const FormatException('音频片段长度与原件时间不一致。');
    }
    return data;
  }

  Future<OxWorkspaceVideoInfo> videoInfo() async => OxWorkspaceVideoInfo.read(
    Platform.isLinux
        ? await OxWorkspaceVideoLinux.info(path)
        : await _invoke<Map>('workspaceVideoInfo', _source),
  );

  Future<List<OxWorkspaceVideoCue>> subtitles(int trackId) async {
    final values = Platform.isLinux
        ? await OxWorkspaceVideoLinux.subtitles(path, trackId: trackId)
        : await _invoke<List>('workspaceVideoSubtitles', {
            ..._source,
            'trackId': trackId,
          });
    if (values == null || values.length > 18000) {
      throw const FormatException('视频字幕超过读取上限。');
    }
    final cues = <OxWorkspaceVideoCue>[];
    var units = 0;
    for (final value in values) {
      if (value
          case {
            'startMs': final int from,
            'endMs': final int to,
            'text': final String text,
          }
          when from >= 0 &&
              to > from &&
              text.length <= 32768 &&
              !text.contains('\u0000')) {
        units += text.length;
        if (units > 2 * 1024 * 1024) {
          throw const FormatException('视频字幕超过读取上限。');
        }
        if (text.trim().isNotEmpty) {
          cues.add((startMs: from, endMs: to, text: text.trim()));
        }
      } else {
        throw const FormatException('视频字幕时间或正文无效。');
      }
    }
    return cues;
  }

  Future<OxWorkspaceAudioPlayback> play({
    required int startMs,
    required int durationMs,
  }) async {
    if (startMs < 0 || startMs >= durationMs) {
      throw const FormatException('播放位置超出原件时长。');
    }
    if (Platform.isLinux && !video) {
      final handle = await OxWorkspaceAudioLinux.play(
        path,
        startMs: startMs,
        durationMs: durationMs,
      );
      return OxWorkspaceAudioPlayback._(handle.status, handle.stop);
    }
    final ticket =
        'workspace-${DateTime.now().microsecondsSinceEpoch}-${++_serial}';
    final owner = {'ticket': ticket};
    final linux = Platform.isLinux;
    final channel = linux ? _linuxVideo : _channel;
    Future<void> stop() => _invoke<void>(
      linux ? 'stop' : 'stopWorkspaceAudio',
      owner,
      channel: channel,
    );
    try {
      final started = await _invoke<Map>(
        linux
            ? 'play'
            : video
            ? 'playWorkspaceVideo'
            : 'playWorkspaceAudio',
        {..._source, ...owner, if (linux) 'path': path, 'startMs': startMs},
        channel: channel,
      );
      var latest = _status(started);
      int? texture;
      double? ratio;
      var quarterTurns = 0;
      if (video) {
        if (started
            case {
              'textureId': final int textureId,
              'width': final int width,
              'height': final int height,
            }
            when textureId >= 0 && width > 0 && height > 0) {
          texture = textureId;
          ratio = width / height;
          if (started['rotationDegrees'] case final int rotation
              when const {90, 180, 270}.contains(rotation)) {
            quarterTurns = rotation ~/ 90;
          }
        } else {
          throw const FormatException('无法读取视频画面。');
        }
      }
      Future<OxWorkspaceAudioPlaybackStatus> status() async {
        final state = await _invoke<Map>(
          linux ? 'status' : 'workspaceAudioPlayback',
          owner,
          channel: channel,
        );
        if (state != null) {
          latest = _status(state);
          return latest;
        }
        return (
          positionMs: latest.positionMs,
          durationMs: latest.durationMs,
          playing: false,
        );
      }

      return OxWorkspaceAudioPlayback._(
        status,
        stop,
        textureId: texture,
        aspectRatio: ratio,
        quarterTurns: quarterTurns,
        setPaused: !video
            ? null
            : (paused) async {
                final state = await _invoke<Map>(
                  linux ? 'setPaused' : 'setWorkspaceVideoPaused',
                  {...owner, 'paused': paused},
                  channel: channel,
                );
                if (state == null) return status();
                latest = _status(state);
                return latest;
              },
      );
    } catch (_) {
      await stop().onError((_, _) {});
      rethrow;
    }
  }

  static OxWorkspaceAudioPlaybackStatus _status(Map? value) {
    if (value
        case {
          'positionMs': final int position,
          'durationMs': final int duration,
          'playing': final bool playing,
        }
        when position >= 0 && duration > 0 && position <= duration) {
      return (positionMs: position, durationMs: duration, playing: playing);
    }
    throw const FormatException('无法读取音频播放位置。');
  }

  static Future<T?> _invoke<T>(
    String method,
    Map<String, Object> args, {
    MethodChannel channel = _channel,
  }) async {
    if (!Platform.isAndroid && !Platform.isLinux) {
      throw const FormatException('当前平台暂不支持工作区媒体。');
    }
    try {
      return await channel.invokeMethod<T>(method, args);
    } on PlatformException catch (error) {
      throw FormatException(error.message ?? '无法读取媒体原件。');
    } on MissingPluginException {
      throw const FormatException('当前应用没有本机媒体组件。');
    }
  }
}
