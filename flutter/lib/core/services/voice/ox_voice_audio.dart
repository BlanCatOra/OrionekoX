import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';

import 'ox_voice_pcm.dart';

abstract interface class OxVoiceAudio {
  factory OxVoiceAudio.platform() =>
      Platform.isAndroid ? OxAndroidVoiceAudio() : OxDesktopVoiceAudio();
  String? get inputDescription;
  Future<void> capture(
    String ticket,
    void Function(Uint8List) frame,
    void Function(String) lost,
  );
  Future<void> endCapture(String ticket);
  Future<void> play(
    String ticket,
    OxPcmAudio audio,
    void Function(String) lost,
  );
  Future<void> cancel(String ticket);
  void dispose();
}

/// 单次音色试听。沿用语音播放器，独立于已绑定的录音轮次。
class OxVoiceSample {
  static int _serial = 0;

  final _useAndroid = defaultTargetPlatform == TargetPlatform.android;
  final _ticket =
      'voice-sample-${DateTime.now().microsecondsSinceEpoch}-${++_serial}';
  OxDesktopVoiceAudio? _desktop;
  Future<void>? _stopping;

  Future<void> play(OxPcmAudio audio) async {
    if (_stopping != null) return;
    if (_useAndroid) {
      String? interruption;
      OxAndroidVoiceAudio._watchSample(
        _ticket,
        (reason) => interruption ??= reason,
      );
      try {
        await OxAndroidVoiceAudio._channel.invokeMethod<void>('preview', {
          'ticket': _ticket,
          'pcm': audio.samples,
          'rate': audio.rate,
          'channels': audio.channels,
        });
      } on PlatformException {
        if (interruption == null) rethrow;
      } finally {
        OxAndroidVoiceAudio._unwatchSample(_ticket);
      }
      if (_stopping == null && interruption != null) {
        throw FormatException('$interruption 请重新试听。');
      }
    } else {
      final output = _desktop = OxDesktopVoiceAudio().._ticket = _ticket;
      await output.play(_ticket, audio, (_) {});
    }
  }

  Future<void> stop() => _stopping ??= _stop();

  Future<void> _stop() async {
    if (_useAndroid) {
      OxAndroidVoiceAudio._unwatchSample(_ticket);
      await OxAndroidVoiceAudio._channel.invokeMethod<void>('cancel', {
        'ticket': _ticket,
      });
    } else {
      final output = _desktop;
      _desktop = null;
      await output?.cancel(_ticket);
      output?.dispose();
    }
  }
}

class OxAndroidVoiceAudio implements OxVoiceAudio {
  static const _channel = MethodChannel('orionekox/voice-audio');
  static const _assistantChannel = MethodChannel(
    'orionekox/assistant-voice-audio',
  );
  static final _handlers = <MethodChannel, OxAndroidVoiceAudio>{};
  static final _sampleListeners = <String, void Function(String)>{};
  final MethodChannel _audioChannel;
  @override
  String? inputDescription;
  String? _ticket;
  void Function(Uint8List)? _frame;
  void Function(String)? _lost;
  OxAndroidVoiceAudio({bool assistant = false})
    : _audioChannel = assistant ? _assistantChannel : _channel {
    _handlers[_audioChannel] = this;
    _updateHandler(_audioChannel);
  }

  static void _watchSample(String ticket, void Function(String) lost) {
    _sampleListeners[ticket] = lost;
    _updateHandler(_channel);
  }

  static void _unwatchSample(String ticket) {
    if (_sampleListeners.remove(ticket) != null) _updateHandler(_channel);
  }

  static void _updateHandler(MethodChannel channel) {
    if (!_handlers.containsKey(channel) &&
        (channel != _channel || _sampleListeners.isEmpty)) {
      channel.setMethodCallHandler(null);
      return;
    }
    channel.setMethodCallHandler((call) async {
      final args = call.arguments;
      if (args is! Map || args['ticket'] is! String) return;
      final ticket = args['ticket'] as String;
      final receiver = _handlers[channel];
      if (call.method == 'frame' &&
          receiver?._ticket == ticket &&
          args['pcm'] is Uint8List) {
        receiver?._frame?.call(args['pcm'] as Uint8List);
      }
      if (call.method == 'lost') {
        final reason = args['reason'] as String? ?? '音频设备已断开。';
        if (channel == _channel) _sampleListeners[ticket]?.call(reason);
        if (receiver?._ticket == ticket) receiver?._lost?.call(reason);
      }
    });
  }
  @override
  Future<void> capture(
    String ticket,
    void Function(Uint8List) frame,
    void Function(String) lost,
  ) async {
    _ticket = ticket;
    _frame = frame;
    _lost = lost;
    final info = await _audioChannel.invokeMapMethod<String, dynamic>(
      'capture',
      {'ticket': ticket},
    );
    if (_ticket == ticket) {
      inputDescription = info?['aec'] == true
          ? '16 kHz 单声道 PCM · 系统回声消除已启用'
          : '16 kHz 单声道 PCM · 系统回声消除未启用';
    }
  }

  @override
  Future<void> endCapture(String ticket) async {
    await _audioChannel.invokeMethod<void>('endCapture', {'ticket': ticket});
    if (_ticket == ticket) _frame = null;
  }

  @override
  Future<void> play(
    String ticket,
    OxPcmAudio audio,
    void Function(String) lost,
  ) async {
    _ticket = ticket;
    _lost = lost;
    await _audioChannel.invokeMethod<void>('play', {
      'ticket': ticket,
      'pcm': audio.samples,
      'rate': audio.rate,
      'channels': audio.channels,
    });
  }

  @override
  Future<void> cancel(String ticket) async {
    if (_ticket == ticket) _frame = null;
    // 释放确认前仍接收该轮次的中断原因。
    try {
      await _audioChannel.invokeMethod<void>('cancel', {'ticket': ticket});
    } finally {
      if (_ticket == ticket) {
        _ticket = null;
        _lost = null;
      }
    }
  }

  @override
  void dispose() {
    if (identical(_handlers[_audioChannel], this)) {
      _handlers.remove(_audioChannel);
      _updateHandler(_audioChannel);
    }
  }
}

class OxDesktopVoiceAudio implements OxVoiceAudio {
  @override
  String? get inputDescription => Platform.isWindows
      ? '16 kHz 单声道 PCM · Windows 默认通信设备'
      : '16 kHz 单声道 PCM · 系统输入';
  String? _ticket;
  Process? _record, _play;
  Future<void>? _drain;
  final _closes = <String, Future<void>>{};

  static Future<Process> _startWindows(List<String> arguments) async {
    final executable = File(Platform.resolvedExecutable).parent.uri
        .resolve('libexec/ox-voice-audio.exe')
        .toFilePath(windows: true);
    try {
      return await Process.start(executable, arguments);
    } on ProcessException {
      throw const FormatException('无法启动语音组件，请重新解压桌面发行包。');
    }
  }

  static Future<Process> _startLinux(
    String tool,
    List<String> arguments,
  ) async {
    if (!Platform.isLinux) {
      throw const FormatException('当前平台没有可用的录音与播放后端。');
    }
    try {
      return await Process.start(tool, arguments);
    } on ProcessException {
      throw FormatException('找不到 $tool，请安装 PulseAudio 客户端工具。');
    }
  }

  static String _deviceError(int code, {required bool capture}) {
    if (Platform.isWindows) {
      if (capture && code == 11) {
        return '请在 Windows 的麦克风隐私设置中允许桌面应用访问。';
      }
      if (code == 10) {
        return capture ? '请选择可用的麦克风。' : '请选择可用的扬声器或耳机。';
      }
    }
    return capture ? '录音设备已断开，请检查系统输入设备。' : '播放设备不可用。';
  }

  @override
  Future<void> capture(
    String ticket,
    void Function(Uint8List) frame,
    void Function(String) lost,
  ) async {
    _ticket = ticket;
    final proc = Platform.isWindows
        ? await _startWindows(['capture', '$pid'])
        : await _startLinux('parec', [
            '--raw',
            '--format=s16le',
            '--rate=16000',
            '--channels=1',
            '--latency-msec=40',
            '--stream-name=OrionekoX voice',
          ]);
    if (_ticket != ticket) {
      await _stop(proc);
      return;
    }
    _record = proc;
    final ready = Completer<void>();
    unawaited(proc.stderr.drain<void>());
    _drain = proc.stdout.forEach((chunk) {
      if (_ticket == ticket && chunk.isNotEmpty) {
        if (!ready.isCompleted) ready.complete();
        frame(Uint8List.fromList(chunk));
      }
    });
    unawaited(
      proc.exitCode.then((code) {
        final reason = _deviceError(code, capture: true);
        final current = _ticket == ticket && identical(_record, proc);
        if (!ready.isCompleted) {
          if (current) {
            ready.completeError(FormatException(reason));
          } else {
            ready.complete();
          }
        } else if (current) {
          lost(reason);
        }
      }),
    );
    try {
      await ready.future.timeout(const Duration(seconds: 8));
    } on TimeoutException {
      if (_ticket == ticket && identical(_record, proc)) {
        await endCapture(ticket);
      }
      throw const FormatException('系统输入设备尚未提供音频，请检查麦克风。');
    }
  }

  @override
  Future<void> endCapture(String ticket) async {
    if (_ticket != ticket) return;
    final proc = _record, drain = _drain;
    _record = null;
    _drain = null;
    if (proc != null) await _stop(proc);
    await drain;
  }

  @override
  Future<void> play(
    String ticket,
    OxPcmAudio audio,
    void Function(String) lost,
  ) async {
    if (_ticket != ticket) return;
    final proc = Platform.isWindows
        ? await _startWindows([
            'play',
            '$pid',
            '${audio.rate}',
            '${audio.channels}',
          ])
        : await _startLinux('paplay', [
            '--raw',
            '--format=s16le',
            '--rate=${audio.rate}',
            '--channels=${audio.channels}',
            '--stream-name=OrionekoX voice',
          ]);
    if (_ticket != ticket) {
      await _stop(proc);
      return;
    }
    _play = proc;
    unawaited(proc.stderr.drain<void>());
    unawaited(proc.stdout.drain<void>());
    try {
      proc.stdin.add(audio.samples);
      await proc.stdin.close();
      final exit = await proc.exitCode;
      if (_ticket == ticket && exit != 0) {
        throw FormatException(_deviceError(exit, capture: false));
      }
    } finally {
      if (identical(_play, proc)) _play = null;
    }
  }

  static Future<void> _stop(Process p) async {
    p.kill();
    try {
      await p.exitCode.timeout(const Duration(milliseconds: 600));
    } on TimeoutException {
      p.kill(ProcessSignal.sigkill);
      await p.exitCode;
    }
  }

  @override
  Future<void> cancel(String ticket) {
    if (_ticket != ticket) return _closes[ticket] ?? Future.value();
    _ticket = null;
    final record = _record, player = _play, drain = _drain;
    _record = null;
    _play = null;
    _drain = null;
    final closing = Future.wait<void>([
      if (record != null) _stop(record),
      if (player != null) _stop(player),
      ?drain,
    ]);
    final done = closing.then<void>((_) {}).whenComplete(() {
      _closes.remove(ticket);
    });
    _closes[ticket] = done;
    return done;
  }

  @override
  void dispose() {
    if (_ticket case final ticket?) unawaited(cancel(ticket));
  }
}
