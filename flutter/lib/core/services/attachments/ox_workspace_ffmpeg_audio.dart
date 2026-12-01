import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'ox_workspace_desktop_tools.dart';
import 'ox_workspace_store.dart' show OxWorkspaceOriginal;

/// 通过 FFmpeg 读取桌面工作区录音。Linux 输出使用 PulseAudio。
abstract final class OxWorkspaceFfmpegAudio {
  static Future<int> durationMs(String path) async {
    final source = await OxWorkspaceMediaSource.open(path);
    return (await _inspect(source)).durationMs;
  }

  static Future<Uint8List> pcm(
    String path, {
    required int startMs,
    required int endMs,
  }) async {
    final length = endMs - startMs;
    if (startMs < 0 || length <= 0 || length > 30000) {
      throw const FormatException('请选择 30 秒以内的有效录音片段。');
    }
    final source = await OxWorkspaceMediaSource.open(path);
    final audio = await _inspect(source);
    if (startMs >= audio.durationMs || endMs > audio.durationMs + _tailMs) {
      throw _outside;
    }
    final expected = length * _pcmBytesPerMs;
    final data = await source.capture(
      'ffmpeg',
      _decode(audio, startMs, rate: 16000, channels: 1, limitMs: length),
      limit: expected,
      timeout: const Duration(seconds: 30),
      failure: '无法解码所选录音片段。',
    );
    if (data.length == expected) return data;
    if (data.isEmpty ||
        data.length.isOdd ||
        data.length + _tailMs * _pcmBytesPerMs < expected ||
        endMs < audio.durationMs - _tailMs) {
      throw const FormatException('录音片段缺少音频数据。');
    }
    return Uint8List(expected)..setAll(0, data);
  }

  static Future<OxWorkspaceAudioLinuxPlayback> play(
    String path, {
    required int startMs,
    required int durationMs,
  }) async {
    if (!Platform.isLinux) throw _playError;
    if (durationMs <= 0 || startMs < 0 || startMs >= durationMs) throw _outside;
    final source = await OxWorkspaceMediaSource.open(path);
    final audio = await _inspect(source);
    if (startMs >= audio.durationMs) throw _outside;
    final scratch = await Directory.systemTemp.createTemp('ox-audio-play-');
    Process? decoder;
    Process? player;
    OxWorkspaceAudioLinuxPlayback? handle;
    try {
      decoder = await _launch(
        'ffmpeg',
        _decode(audio, startMs, rate: _playRate, channels: _playChannels),
        scratch: scratch,
      );
      player = await _launch('pacat', [
        '--playback',
        '--raw',
        '--format=s16le',
        '--rate=$_playRate',
        '--channels=$_playChannels',
        '--latency-msec=100',
        '--process-time-msec=25',
        '--stream-name=OrionekoX workspace audio',
        '--verbose',
      ]);
      handle = OxWorkspaceAudioLinuxPlayback._(
        source,
        decoder,
        player,
        scratch,
        startMs,
        audio.durationMs,
      );
      await handle._ready.future.timeout(
        const Duration(seconds: 18),
        onTimeout: () => throw _timeout,
      );
      return handle;
    } catch (_) {
      if (handle != null) {
        await handle.stop();
      } else {
        await Future.wait([
          if (decoder != null) _reap(decoder),
          if (player != null) _reap(player),
        ]);
        await scratch.delete(recursive: true);
      }
      rethrow;
    }
  }
}

const _pcmBytesPerMs = 32;
const _tailMs = 64;
const _playRate = 48000;
const _playChannels = 2;
const _playBytesPerMs = _playRate * _playChannels * 2 ~/ 1000;
const _maxDurationMs = 0x7fffffff;
const _probeLimit = OxWorkspaceMediaSource.probeLimit;
const _formatWhitelist = 'wav,flac,mp3,aac,ogg,mov,mp4,m4a,3gp,3g2,mj2';
const _codecs = {
  'aac',
  'mp3',
  'flac',
  'vorbis',
  'opus',
  'alac',
  'pcm_u8',
  'pcm_s16le',
  'pcm_s16be',
  'pcm_s24le',
  'pcm_s24be',
  'pcm_s32le',
  'pcm_s32be',
  'pcm_f32le',
  'pcm_f32be',
  'pcm_f64le',
  'pcm_f64be',
  'pcm_alaw',
  'pcm_mulaw',
  'adpcm_ima_wav',
  'adpcm_ms',
};
const _outside = FormatException('播放或识别的时间超出录音范围。');
const _timeout = FormatException('本机音频处理超过等待时间。');
const _tooMuch = FormatException('本机音频工具的输出超过上限。');
const _invalid = FormatException('无法确认录音容器、音轨或有效时长。');
const _playError = FormatException('本机音频输出已中断。');

typedef OxWorkspaceMediaVersion = ({
  int bytes,
  DateTime changed,
  DateTime modified,
});
OxWorkspaceMediaVersion _version(FileStat stat) =>
    (bytes: stat.size, changed: stat.changed, modified: stat.modified);

/// 将受限的工作区原件送入 FFmpeg 标准输入，不将文件路径交给子进程。
final class OxWorkspaceMediaSource {
  const OxWorkspaceMediaSource._(this.file, this.version, this._kind);
  final File file;
  final OxWorkspaceMediaVersion version;
  final String _kind;

  static const probeLimit = 128 * 1024;
  static List<String> inputOptions(String formats) => [
    '-protocol_whitelist',
    'cache,pipe',
    '-format_whitelist',
    formats,
    '-probesize',
    '4194304',
    '-analyzeduration',
    '2000000',
    '-read_ahead_limit',
    '-1',
  ];

  static Future<OxWorkspaceMediaSource> open(
    String path, {
    String kind = '录音',
  }) async {
    if (!Platform.isLinux && !Platform.isWindows) {
      throw FormatException('当前平台没有桌面$kind解码组件。');
    }
    if (path.trim().isEmpty) throw FormatException('$kind原件已变更，请重新导入。');
    final file = File(path).absolute;
    if (!await _isCanonicalFile(file)) {
      throw FormatException('本机找不到可读取的$kind原件。');
    }
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file ||
        stat.size <= 0 ||
        stat.size > OxWorkspaceOriginal.documentFileLimit) {
      throw FormatException('请选择非空且不超过 128 MiB 的$kind原件。');
    }
    return OxWorkspaceMediaSource._(file, _version(stat), kind);
  }

  static Future<bool> _isCanonicalFile(File file) async {
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      return false;
    }
    try {
      final resolved = await file.resolveSymbolicLinks();
      return Platform.isWindows
          ? resolved.replaceAll('/', '\\').toLowerCase() ==
                file.path.replaceAll('/', '\\').toLowerCase()
          : resolved == file.path;
    } on FileSystemException {
      return false;
    }
  }

  FormatException get _changed => FormatException('$_kind原件已变更，请重新导入。');

  Future<void> verify() async {
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file ||
        _version(stat) != version ||
        !await _isCanonicalFile(file)) {
      throw _changed;
    }
  }

  Stream<List<int>> read() async* {
    await verify();
    var length = 0;
    await for (final chunk in file.openRead(0, version.bytes)) {
      length += chunk.length;
      yield chunk;
    }
    if (length != version.bytes) throw _changed;
    await verify();
  }

  Future<Uint8List> capture(
    String command,
    List<String> args, {
    required int limit,
    required Duration timeout,
    required String failure,
    BytesBuilder? diagnostics,
  }) async {
    final clock = Stopwatch()..start();
    final scratch = await Directory.systemTemp.createTemp('ox-media-extract-');
    Process? process;
    try {
      final child = process = await _launch(command, args, scratch: scratch);
      final remaining = timeout - clock.elapsed;
      final timeoutError = FormatException('本机$_kind处理超过等待时间。');
      if (remaining <= Duration.zero) throw timeoutError;
      final result = BytesBuilder(copy: false);
      final stdout = child.stdout.forEach((chunk) {
        if (result.length + chunk.length > limit) throw _tooMuch;
        result.add(chunk);
      });
      await Future.wait<void>(
        [
          stdout,
          _feed(child, read()),
          _drain(child.stderr, _probeLimit, diagnostics),
          _expectExit(child, FormatException(failure)),
        ],
        eagerError: true,
      ).timeout(remaining, onTimeout: () => throw timeoutError);
      await verify();
      return result.takeBytes();
    } finally {
      if (process != null) await _reap(process);
      await scratch.delete(recursive: true);
    }
  }
}

typedef _Audio = ({int index, int durationMs, String format});
final _inspections =
    <String, ({OxWorkspaceMediaVersion version, Future<_Audio> audio})>{};

final _inputOptions = OxWorkspaceMediaSource.inputOptions(_formatWhitelist);

Future<_Audio> _inspect(OxWorkspaceMediaSource source) async {
  final path = source.file.path;
  final previous = _inspections.remove(path);
  if (previous != null && previous.version == source.version) {
    _inspections[path] = previous;
    await source.verify();
    return previous.audio;
  }
  final pending = _probe(source);
  _inspections[path] = (version: source.version, audio: pending);
  if (_inspections.length > 8) _inspections.remove(_inspections.keys.first);
  try {
    return await pending;
  } catch (_) {
    if (identical(_inspections[path]?.audio, pending)) {
      _inspections.remove(path);
    }
    rethrow;
  }
}

Future<_Audio> _probe(OxWorkspaceMediaSource source) async {
  final result = await source.capture(
    'ffprobe',
    [
      '-v',
      'error',
      '-max_alloc',
      '67108864',
      ..._inputOptions,
      '-show_entries',
      'stream=index,codec_name,codec_type,sample_rate,channels,duration'
          ':stream_disposition=default,attached_pic:format=format_name,duration',
      '-of',
      'json',
      '-i',
      'cache:pipe:0',
    ],
    limit: _probeLimit,
    timeout: const Duration(seconds: 16),
    failure: _invalid.message,
  );
  final Object? data;
  try {
    data = jsonDecode(utf8.decode(result));
  } on FormatException {
    throw _invalid;
  }
  if (data case {'streams': final List streams, 'format': final Map format}) {
    if (streams.length > 32 || format['format_name'] is! String) throw _invalid;
    final container = (format['format_name'] as String).split(',').first;
    if (!const {
      'wav',
      'flac',
      'mp3',
      'aac',
      'ogg',
      'mov',
    }.contains(container)) {
      throw _invalid;
    }
    Map? audio;
    for (final stream in streams) {
      if (stream is! Map) throw _invalid;
      final flags = stream['disposition'];
      if (stream['codec_type'] == 'video' &&
          flags is Map &&
          flags['attached_pic'] == 1) {
        continue;
      }
      if (stream['codec_type'] != 'audio') throw _invalid;
      if (audio == null || flags is Map && flags['default'] == 1) {
        audio = stream;
      }
    }
    if (audio == null || !_codecs.contains(audio['codec_name'])) throw _invalid;
    final index = audio['index'];
    final rate = int.tryParse(audio['sample_rate']?.toString() ?? '');
    final channels = audio['channels'];
    final duration =
        _milliseconds(audio['duration']) ?? _milliseconds(format['duration']);
    if (index is! int ||
        index < 0 ||
        rate == null ||
        rate <= 0 ||
        rate > 384000 ||
        channels is! int ||
        channels <= 0 ||
        channels > 8) {
      throw _invalid;
    }
    if (const {'aac', 'mp3'}.contains(container)) {
      final measured = await _measure(source, index, container);
      return (index: index, durationMs: measured, format: container);
    }
    if (duration == null) throw _invalid;
    return (index: index, durationMs: duration, format: container);
  }
  throw _invalid;
}

Future<int> _measure(
  OxWorkspaceMediaSource source,
  int index,
  String format,
) async {
  final progress = await source.capture(
    'ffmpeg',
    _decode(
      (index: index, durationMs: 0, format: format),
      0,
      rate: 16000,
      channels: 1,
      measure: true,
    ),
    limit: _probeLimit,
    timeout: const Duration(seconds: 40),
    failure: '无法确认原件的实际音频时长。',
  );
  final output = ascii.decode(progress, allowInvalid: true).trimRight();
  final match = RegExp(
    r'^out_time_us=([0-9]+)$',
    multiLine: true,
  ).allMatches(output).lastOrNull;
  final micros = int.tryParse(match?.group(1) ?? '');
  if (!output.endsWith('progress=end') ||
      micros == null ||
      micros <= 0 ||
      micros > _maxDurationMs * 1000) {
    throw _invalid;
  }
  return math.max(1, (micros / 1000).round());
}

int? _milliseconds(Object? duration) {
  final seconds = double.tryParse(duration?.toString() ?? '');
  if (seconds == null ||
      !seconds.isFinite ||
      seconds <= 0 ||
      seconds > _maxDurationMs / 1000) {
    return null;
  }
  return math.max(1, (seconds * 1000).round());
}

String _seconds(int ms) =>
    '${ms ~/ 1000}.${(ms % 1000).toString().padLeft(3, '0')}';

List<String> _decode(
  _Audio audio,
  int startMs, {
  required int rate,
  required int channels,
  int? limitMs,
  bool measure = false,
}) {
  // ADTS 和 MP3 可能只有估算的字节索引。按样本数从头定位这两类音轨。
  final seek = const {'aac', 'mp3'}.contains(audio.format)
      ? 0
      : math.max(0, startMs - 1000);
  final samplesPerMs = rate ~/ 1000;
  final startSample = (startMs - seek) * samplesPerMs;
  final trim = [
    'start_sample=$startSample',
    if (limitMs != null) 'end_sample=${startSample + limitMs * samplesPerMs}',
  ].join(':');
  return [
    '-hide_banner',
    '-nostdin',
    '-v',
    'error',
    '-xerror',
    if (measure) ...['-progress', 'pipe:1', '-nostats'],
    '-max_alloc',
    '67108864',
    '-filter_threads',
    '1',
    '-threads',
    '1',
    ..._inputOptions,
    if (audio.format == 'mov') ...[
      '-enable_drefs',
      '0',
      '-use_absolute_path',
      '0',
    ],
    if (seek > 0) ...['-ss', _seconds(seek)],
    '-i',
    'cache:pipe:0',
    '-map',
    '0:${audio.index}',
    '-vn',
    '-sn',
    '-dn',
    '-af',
    measure ? 'aresample=$rate,asetpts=N/SR/TB' : 'aresample=$rate,atrim=$trim',
    '-ac',
    '$channels',
    '-c:a',
    'pcm_s16le',
    '-f',
    measure ? 'null' : 's16le',
    measure ? '-' : 'pipe:1',
  ];
}

Future<Process> _launch(
  String command,
  List<String> args, {
  Directory? scratch,
}) async {
  Future<Process>? started;
  try {
    started = Process.start(
      await workspaceDesktopTool(command),
      args,
      workingDirectory: scratch?.path,
      includeParentEnvironment: scratch == null,
      environment: {
        'LC_ALL': 'C',
        if (scratch != null) ...{
          'TMPDIR': scratch.path,
          'PATH': ?Platform.environment['PATH'],
          if (Platform.isWindows) ...{
            'TEMP': scratch.path,
            'TMP': scratch.path,
            'SystemRoot': ?Platform.environment['SystemRoot'],
          },
        },
      },
    );
    return await started.timeout(const Duration(seconds: 4));
  } on TimeoutException {
    unawaited(started?.then<void>(_reap, onError: (Object _, StackTrace _) {}));
    throw _timeout;
  } on ProcessException {
    throw FormatException('无法启动 $command，请检查本机音频组件。');
  }
}

Future<void> _reap(Process process) async {
  process.kill(ProcessSignal.sigkill);
  await process.exitCode.timeout(
    const Duration(seconds: 2),
    onTimeout: () => -1,
  );
}

Future<void> _feed(Process process, Stream<List<int>> input) async {
  unawaited(
    process.stdin.done.then<void>((_) {}, onError: (Object _, StackTrace _) {}),
  );
  try {
    await process.stdin.addStream(input);
  } on FileSystemException {
    // 探测或切片完成后，工具可能在读完整个输入之前关闭管道。
  } finally {
    try {
      await process.stdin.close();
    } on FileSystemException {
      // 退出状态和实际 PCM 长度统一校验结果。
    }
  }
}

Future<void> _expectExit(Process process, FormatException failure) async {
  if (await process.exitCode != 0) throw failure;
}

Future<void> _drain(
  Stream<List<int>> pipe,
  int limit, [
  BytesBuilder? output,
]) async {
  var bytes = 0;
  await for (final chunk in pipe) {
    bytes += chunk.length;
    if (bytes > limit) throw _tooMuch;
    output?.add(chunk);
  }
}

/// 已开始的 PulseAudio 播放。位置以原件毫秒和接收端流时钟为准。
final class OxWorkspaceAudioLinuxPlayback {
  OxWorkspaceAudioLinuxPlayback._(
    this._source,
    this._decoder,
    this._player,
    this._scratch,
    this._startMs,
    this._durationMs,
  ) : _positionMs = _startMs {
    _finished = _run();
  }

  final OxWorkspaceMediaSource _source;
  final Process _decoder;
  final Process _player;
  final Directory _scratch;
  final int _startMs;
  final int _durationMs;
  final Stopwatch _watch = Stopwatch()..start();
  final Completer<void> _ready = Completer<void>();
  final Completer<FormatException?> _interrupt = Completer<FormatException?>();
  late final Future<void> _finished;
  int _positionMs, _sent = 0;
  int? _pulseMs;
  var _consumedMs = 0;
  Duration _heartbeat = Duration.zero;
  bool _playing = false;

  Future<({int positionMs, int durationMs, bool playing})> status() async =>
      (positionMs: _positionMs, durationMs: _durationMs, playing: _playing);

  Future<void> stop() {
    _playing = false;
    if (!_interrupt.isCompleted) _interrupt.complete(null);
    return _finished;
  }

  int get _sentMs => _sent ~/ _playBytesPerMs;

  void _updatePosition() {
    final elapsed = _pulseMs;
    if (elapsed == null || _sent == 0 || _interrupt.isCompleted) return;
    final consumed = math.min<int>(elapsed, _sentMs);
    if (consumed > _consumedMs) {
      _consumedMs = consumed;
      _positionMs = math.min<int>(_durationMs, _startMs + consumed);
      _heartbeat = _watch.elapsed;
    }
    if (!_ready.isCompleted) {
      _playing = true;
      _heartbeat = _watch.elapsed;
      _ready.complete();
    }
  }

  void _log(String line) {
    final match = _clockPattern.firstMatch(line);
    if (match == null) return;
    final seconds = double.tryParse(match.group(1)!);
    if (seconds == null ||
        !seconds.isFinite ||
        seconds > _maxDurationMs / 1000) {
      return;
    }
    _pulseMs = (seconds * 1000).round();
    _updatePosition();
  }

  Future<void> _run() async {
    final timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_playing &&
          !_interrupt.isCompleted &&
          _watch.elapsed - _heartbeat > const Duration(seconds: 12)) {
        _interrupt.complete(_timeout);
      }
    });
    try {
      final samples = _decoder.stdout.map((chunk) {
        _sent += chunk.length;
        if (_sent > _maxDurationMs * _playBytesPerMs) throw _tooMuch;
        _updatePosition();
        return chunk;
      });
      final finished = Future.wait<void>([
        _feed(_decoder, _source.read()),
        _feed(_player, samples),
        _expectExit(_decoder, const FormatException('录音解码中断。')),
        _expectExit(_player, _playError),
        _drain(_decoder.stderr, _probeLimit),
        _drain(_player.stdout, _probeLimit),
        _listenClock(_player.stderr, _log),
      ], eagerError: true).then((_) => true);
      final completed = await Future.any<bool>([
        finished,
        _interrupt.future.then((failure) {
          if (failure != null) throw failure;
          return false;
        }),
      ]);
      if (completed) {
        await _source.verify();
        if (_sent == 0 || _sent % (_playChannels * 2) != 0) throw _playError;
        if (!_interrupt.isCompleted) {
          final end = _startMs + _sentMs;
          _positionMs = end >= _durationMs - _tailMs
              ? _durationMs
              : math.max(_positionMs, end);
        }
        if (!_ready.isCompleted) _ready.complete();
      }
    } catch (error) {
      if (!_ready.isCompleted) {
        _ready.completeError(error is FormatException ? error : _playError);
      }
    } finally {
      timer.cancel();
      _playing = false;
      await Future.wait([_reap(_decoder), _reap(_player)]);
      if (await _scratch.exists()) await _scratch.delete(recursive: true);
      if (!_ready.isCompleted) _ready.completeError(_playError);
    }
  }
}

final _clockPattern = RegExp(r'Time: ([0-9]{1,8}(?:\.[0-9]{1,6})?) sec');

Future<void> _listenClock(
  Stream<List<int>> input,
  void Function(String) line,
) async {
  final record = StringBuffer();
  final clock = Stopwatch()..start();
  var windowBytes = 0;
  await for (final bytes in input) {
    if (clock.elapsedMilliseconds >= 1000) {
      clock.reset();
      windowBytes = 0;
    }
    windowBytes += bytes.length;
    if (windowBytes > _probeLimit) throw _tooMuch;
    for (final byte in bytes) {
      if (byte == 10 || byte == 13) {
        if (record.isNotEmpty) line(record.toString());
        record.clear();
      } else {
        if (record.length >= 4096) throw _tooMuch;
        record.writeCharCode(byte);
      }
    }
  }
  if (record.isNotEmpty) line(record.toString());
}
