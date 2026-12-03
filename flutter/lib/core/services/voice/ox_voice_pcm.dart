import 'dart:math' as math;
import 'dart:typed_data';

class OxPcmAudio {
  const OxPcmAudio(this.samples, {this.rate = 16000, this.channels = 1});
  final Uint8List samples;
  final int rate, channels;
  static const maxWavBytes = 16 * 1024 * 1024;
  int get frames => samples.length ~/ (channels * 2);

  Uint8List toWav() {
    final output = Uint8List(44 + samples.length);
    final header = ByteData.sublistView(output);
    void tag(int offset, String value) =>
        output.setAll(offset, value.codeUnits);
    tag(0, 'RIFF');
    header.setUint32(4, output.length - 8, Endian.little);
    tag(8, 'WAVE');
    tag(12, 'fmt ');
    header.setUint32(16, 16, Endian.little);
    header.setUint16(20, 1, Endian.little);
    header.setUint16(22, channels, Endian.little);
    header.setUint32(24, rate, Endian.little);
    header.setUint32(28, rate * channels * 2, Endian.little);
    header.setUint16(32, channels * 2, Endian.little);
    header.setUint16(34, 16, Endian.little);
    tag(36, 'data');
    header.setUint32(40, samples.length, Endian.little);
    output.setAll(44, samples);
    return output;
  }

  static OxPcmAudio readWav(Uint8List bytes) {
    const invalid = FormatException('合成服务没有返回可播放的 16 位 PCM WAV。');
    if (bytes.length < 44 || bytes.length > maxWavBytes) throw invalid;
    final data = ByteData.sublistView(bytes);
    String tag(int offset) => String.fromCharCodes(bytes, offset, offset + 4);
    int u16(int at) => data.getUint16(at, Endian.little);
    int u32(int at) => data.getUint32(at, Endian.little);
    if (tag(0) != 'RIFF' || tag(8) != 'WAVE') throw invalid;
    final riffLength = u32(4);
    if (riffLength != 0xffffffff && riffLength + 8 != bytes.length) {
      throw invalid;
    }
    var rate = 0, channels = 0;
    Uint8List? sampleData;
    for (var at = 12; at + 8 <= bytes.length;) {
      final name = tag(at);
      final start = at + 8;
      final declared = u32(at + 4);
      final size = declared == 0xffffffff && name == 'data'
          ? bytes.length - start
          : declared;
      if (start + size > bytes.length) throw invalid;
      if (name == 'fmt ') {
        if (size < 16 || u16(start) != 1 || u16(start + 14) != 16) {
          throw invalid;
        }
        channels = u16(start + 2);
        rate = u32(start + 4);
        if ((channels != 1 && channels != 2) ||
            rate < 8000 ||
            rate > 96000 ||
            u16(start + 12) != channels * 2 ||
            u32(start + 8) != rate * channels * 2) {
          throw invalid;
        }
      } else if (name == 'data') {
        if (sampleData != null) throw invalid;
        sampleData = Uint8List.sublistView(bytes, start, start + size);
      }
      at = start + size + (size.isOdd ? 1 : 0);
    }
    if (rate == 0 ||
        channels == 0 ||
        sampleData == null ||
        sampleData.isEmpty ||
        sampleData.length % (2 * channels) != 0) {
      throw invalid;
    }
    return OxPcmAudio(sampleData, rate: rate, channels: channels);
  }
}

/// 分别按已录制的声音和连续静音时长判断一句是否结束。
class OxVoiceCapture {
  OxVoiceCapture({int pauseMs = 1000, int waitSeconds = 60})
      : _pauseFrames = pauseMs * rate ~/ 1000,
        _waitFrames = waitSeconds * rate;

  static const rate = 16000;
  static const maxFrames = rate * 60;
  static const _window = rate ~/ 50;
  final int _pauseFrames, _waitFrames;
  final _samples = BytesBuilder(copy: true);
  int _frames = 0, _quiet = 0, _loud = 0;
  int _windowFrames = 0;
  int _sum = 0, _energy = 0;
  int _audibleWindows = 0;
  bool _hasSound = false;
  bool get hasSound => _hasSound;
  int? _dangling;
  bool hasSpeech = false;
  bool get manual => _pauseFrames == 0;
  bool get finished =>
      _frames >= maxFrames ||
      (!hasSound && _frames >= _waitFrames) ||
      (!manual && hasSpeech && _quiet >= _pauseFrames);
  int get milliseconds => _frames * 1000 ~/ rate;
  double level = 0;
  static const meterBars = 23;
  final _levels = <double>[];
  double _peak = 0;
  int _meterWindows = 0;
  List<double> get recentLevels => List.unmodifiable(_levels);

  void add(Uint8List raw) {
    if (raw.isEmpty || finished) return;
    var input = raw;
    if (_dangling != null) {
      input = Uint8List(raw.length + 1)
        ..[0] = _dangling!
        ..setAll(1, raw);
      _dangling = null;
    }
    if (input.length.isOdd) {
      _dangling = input.last;
      input = Uint8List.sublistView(input, 0, input.length - 1);
    }
    final n = math.min(input.length ~/ 2, maxFrames - _frames);
    if (n == 0) return;
    final chunk = Uint8List.sublistView(input, 0, n * 2);
    final sample = ByteData.sublistView(chunk);
    var consumed = 0;
    while (consumed < chunk.length && !finished) {
      final x = sample.getInt16(consumed, Endian.little);
      consumed += 2;
      _frames++;
      _sum += x;
      _energy += x * x;
      if (++_windowFrames != _window) continue;
      // 扣除窗口均值，只计算波动的能量。原始 PCM 不作修改。
      final rms = math.sqrt(_window * _energy - _sum * _sum) / _window;
      level = rms / 32768;
      // 手动提交允许 40 ms 的轻声，排除孤立脉冲和几个量化级的抖动。
      _audibleWindows = rms >= 16 ? _audibleWindows + 1 : 0;
      if (_audibleWindows >= 2) _hasSound = true;
      _peak = math.max(_peak, level);
      if (++_meterWindows == 4) {
        if (_levels.length == meterBars) _levels.removeAt(0);
        _levels.add(_peak);
        _peak = 0;
        _meterWindows = 0;
      }
      _windowFrames = 0;
      _sum = 0;
      _energy = 0;
      if (level >= .012) {
        _loud += _window;
        _quiet = 0;
        if (_loud >= _window * 3) hasSpeech = true;
      } else {
        _quiet += _window;
        if (!hasSpeech) _loud = 0;
      }
    }
    _samples.add(Uint8List.sublistView(chunk, 0, consumed));
  }

  OxPcmAudio take() => OxPcmAudio(_samples.takeBytes());
}
