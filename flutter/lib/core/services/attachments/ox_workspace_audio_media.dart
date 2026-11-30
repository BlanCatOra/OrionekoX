import 'dart:io';

import 'package:flutter/services.dart';

import 'ox_workspace_audio_linux.dart';

typedef OxWorkspaceAudioPlaybackStatus = ({
  int positionMs,
  int durationMs,
  bool playing,
});

final class OxWorkspaceAudioPlayback {
  const OxWorkspaceAudioPlayback._(this.status, this.stop);

  final Future<OxWorkspaceAudioPlaybackStatus> Function() status;
  final Future<void> Function() stop;
}

/// 音频原件由工作区解析，Android 通道仅接收摘要和字节数。
final class OxWorkspaceAudioMedia {
  const OxWorkspaceAudioMedia({
    required this.path,
    required this.digest,
    required this.byteCount,
  });

  static const _channel = MethodChannel('orionekox/file_picker');
  static int _serial = 0;
  final String path, digest;
  final int byteCount;

  Map<String, Object> get _source => {'digest': digest, 'byteCount': byteCount};

  Future<int> durationMs() async {
    if (Platform.isLinux) return OxWorkspaceAudioLinux.durationMs(path);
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
        ? await OxWorkspaceAudioLinux.pcm(path, startMs: startMs, endMs: endMs)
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

  Future<OxWorkspaceAudioPlayback> play({
    required int startMs,
    required int durationMs,
  }) async {
    if (startMs < 0 || startMs >= durationMs) {
      throw const FormatException('播放位置超出原件时长。');
    }
    if (Platform.isLinux) {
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
    Future<void> stop() => _invoke<void>('stopWorkspaceAudio', owner);
    try {
      final started = _status(
        await _invoke<Map>('playWorkspaceAudio', {
          ..._source,
          ...owner,
          'startMs': startMs,
        }),
      );
      var latest = started;
      return OxWorkspaceAudioPlayback._(() async {
        final state = await _invoke<Map>('workspaceAudioPlayback', owner);
        if (state != null) {
          latest = _status(state);
          return latest;
        }
        return (
          positionMs: latest.positionMs,
          durationMs: latest.durationMs,
          playing: false,
        );
      }, stop);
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

  static Future<T?> _invoke<T>(String method, Map<String, Object> args) async {
    if (!Platform.isAndroid) {
      throw const FormatException('当前平台暂不支持工作区音频。');
    }
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (error) {
      throw FormatException(error.message ?? '无法读取音频原件。');
    } on MissingPluginException {
      throw const FormatException('当前应用没有本机音频组件。');
    }
  }
}
