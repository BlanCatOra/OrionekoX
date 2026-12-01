import 'dart:io';

import 'package:flutter/services.dart';

import 'ox_workspace_ffmpeg_video.dart';

typedef OxWorkspaceVideoFrame = ({int timeMs, Uint8List jpeg});

abstract final class OxWorkspaceVideoFrames {
  static const _channel = MethodChannel('orionekox/file_picker');
  static const _maxBytes = 262144;

  static Future<List<OxWorkspaceVideoFrame>> read({
    required File file,
    required String digest,
    required int byteCount,
    required int startMs,
    required int endMs,
    required int limit,
  }) async {
    final List<OxWorkspaceVideoFrame> values;
    if (Platform.isLinux || Platform.isWindows) {
      values = await OxWorkspaceFfmpegVideo.frames(
        file.path,
        startMs: startMs,
        endMs: endMs,
        limit: limit,
      );
    } else if (Platform.isAndroid) {
      try {
        final data = await _channel.invokeListMethod<Object?>(
          'workspaceVideoFrames',
          {
            'digest': digest,
            'byteCount': byteCount,
            'startMs': startMs,
            'endMs': endMs,
            'limit': limit,
          },
        );
        if (data == null || data.length > limit) throw _invalid;
        values = [
          for (final row in data)
            switch (row) {
              {'timeMs': final int time, 'jpeg': final Uint8List jpeg} => (
                timeMs: time,
                jpeg: jpeg,
              ),
              _ => throw _invalid,
            },
        ];
      } on PlatformException catch (error) {
        throw FormatException(error.message ?? _invalid.message);
      }
    } else {
      throw const FormatException('当前平台无法读取视频画面。');
    }
    if (values.length > limit) throw _invalid;
    var previous = startMs - 1;
    for (final frame in values) {
      final bytes = frame.jpeg;
      if (frame.timeMs <= previous ||
          frame.timeMs >= endMs ||
          bytes.length < 4 ||
          bytes.length > _maxBytes ||
          bytes[0] != 0xff ||
          bytes[1] != 0xd8) {
        throw _invalid;
      }
      previous = frame.timeMs;
    }
    return values;
  }

  static const _invalid = FormatException('无法读取视频画面或核对它的时间。');
}
