import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import '../voice/ox_local_speech.dart';
import '../voice/ox_voice_http.dart';
import '../voice/ox_voice_pcm.dart';

typedef OxWorkspaceAudioTranscript = ({int startMs, int endMs, String text});

abstract interface class OxWorkspaceAudioTranscriber {
  factory OxWorkspaceAudioTranscriber.local() =>
      _WorkspaceAudioTranscriber(null);

  factory OxWorkspaceAudioTranscriber.remote(OxSpeechSettings settings) =>
      _WorkspaceAudioTranscriber(settings);

  String get label;

  /// 读取一段不超过 30 秒的 16 kHz 单声道 S16LE PCM。
  /// [startMs] 是这段 PCM 在原音频中的起点。
  Future<List<OxWorkspaceAudioTranscript>> transcribe(
    Uint8List pcm, {
    required int startMs,
  });

  void close();
}

class _WorkspaceAudioTranscriber implements OxWorkspaceAudioTranscriber {
  _WorkspaceAudioTranscriber(this._settings)
    : _http = _settings == null ? null : OxVoiceHttp();

  static const _cancelled = FormatException('音频转写已取消。');
  static const _maxBytes = _sampleRate * 30 * 2;
  static int _sequence = 0;

  final OxSpeechSettings? _settings;
  final OxVoiceHttp? _http;
  Completer<void>? _interrupted;
  String? _ticket;
  bool _closed = false;

  @override
  String get label {
    final settings = _settings;
    if (settings == null) return '本机 SenseVoice';
    return [
      settings.provider.name,
      settings.sttModel,
    ].where((part) => part.trim().isNotEmpty).join(' · ');
  }

  @override
  Future<List<OxWorkspaceAudioTranscript>> transcribe(
    Uint8List pcm, {
    required int startMs,
  }) async {
    _checkOpen();
    if (_interrupted != null) {
      throw const FormatException('已有音频正在转写。');
    }
    if (pcm.length.isOdd ||
        pcm.length > _maxBytes ||
        startMs < 0 ||
        startMs > 0x7fffffffffffffff - 30000) {
      throw const FormatException('音频转写需要有效的 16 kHz 单声道 PCM，每段最长 30 秒。');
    }

    final interrupted = _interrupted = Completer<void>();
    try {
      return await Future.any([
        _readSpans(Uint8List.fromList(pcm), startMs),
        interrupted.future.then<List<OxWorkspaceAudioTranscript>>(
          (_) => throw _cancelled,
        ),
      ]);
    } catch (_) {
      _checkOpen();
      rethrow;
    } finally {
      _interrupted = null;
    }
  }

  Future<List<OxWorkspaceAudioTranscript>> _readSpans(
    Uint8List pcm,
    int originMs,
  ) async {
    final result = <OxWorkspaceAudioTranscript>[];
    final settings = _settings;
    for (final span in _voicedSpans(pcm)) {
      _checkOpen();
      final startMs = originMs + span.first * 1000 ~/ _sampleRate;
      final endMs =
          originMs + (span.end * 1000 + _sampleRate - 1) ~/ _sampleRate;
      final audio = OxPcmAudio(
        Uint8List.sublistView(pcm, span.first * 2, span.end * 2),
      );
      if (settings == null) {
        final ticket = _ticket = 'workspace-audio-${++_sequence}';
        try {
          final transcript = await OxLocalSpeech.recognizeTimed(ticket, audio);
          _checkOpen();
          result.addAll(_timedRanges(transcript, startMs, endMs));
        } finally {
          _ticket = null;
        }
      } else {
        final text = await _http!.transcribeSegment(settings, audio);
        _checkOpen();
        if (text.isNotEmpty) {
          result.add((startMs: startMs, endMs: endMs, text: text));
        }
      }
    }
    return result;
  }

  void _checkOpen() {
    if (_closed) throw _cancelled;
  }

  @override
  void close() {
    if (_closed) return;
    _closed = true;
    _http?.close();
    if (_ticket case final ticket?) OxLocalSpeech.cancel(ticket).ignore();
    _interrupted?.complete();
  }
}

const _sampleRate = 16000;
const _windowFrames = _sampleRate ~/ 50;
const _pauseFrames = _sampleRate ~/ 2;
// 沿用语音录制约 0.012 的 RMS 门限。
const _amplitudeSquared = 393 * 393;

Iterable<({int first, int end})> _voicedSpans(Uint8List pcm) sync* {
  final samples = ByteData.sublistView(pcm);
  final frames = pcm.length ~/ 2;
  int? first;
  var end = 0;
  for (var at = 0; at < frames; at += _windowFrames) {
    final limit = math.min(frames, at + _windowFrames);
    var energy = 0;
    var loudFirst = -1;
    var loudEnd = 0;
    for (var frame = at; frame < limit; frame++) {
      final amplitude = samples.getInt16(frame * 2, Endian.little);
      final power = amplitude * amplitude;
      energy += power;
      if (power >= _amplitudeSquared) {
        if (loudFirst == -1) loudFirst = frame;
        loudEnd = frame + 1;
      }
    }
    if (energy < _amplitudeSquared * (limit - at)) continue;
    if (first != null && loudFirst - end >= _pauseFrames) {
      yield (first: first, end: end);
      first = loudFirst;
    }
    first ??= loudFirst;
    end = loudEnd;
  }
  if (first != null) yield (first: first, end: end);
}

final _separators = RegExp(r'^[\s\p{P}]*$', unicode: true);
final _sentenceEnd = RegExp(r'[。？！!?.][\s”’」』）》)\]]*$');

List<OxWorkspaceAudioTranscript> _timedRanges(
  OxLocalSpeechTiming transcript,
  int startMs,
  int endMs,
) {
  final text = transcript.text;
  if (text.isEmpty) return const [];
  List<OxWorkspaceAudioTranscript> whole(int from) => [
    (startMs: from, endMs: endMs, text: text),
  ];

  final tokens = transcript.tokens;
  final timestamps = transcript.timestamps;
  if (tokens.length != timestamps.length) return whole(startMs);
  final meaningful = <({String value, int time})>[];
  var lastTime = -1;
  for (var i = 0; i < tokens.length; i++) {
    final token = tokens[i].replaceAll('▁', ' ').trim();
    if (_separators.hasMatch(token) ||
        (token.startsWith('<|') && token.endsWith('|>'))) {
      continue;
    }
    final seconds = timestamps[i];
    if (!seconds.isFinite || seconds < 0 || seconds > 30) return whole(startMs);
    final time = startMs + (seconds * 1000).round();
    if (time < lastTime || time >= endMs) return whole(startMs);
    meaningful.add((value: token, time: time));
    lastTime = time;
  }
  if (meaningful.isEmpty) return whole(startMs);

  final firstTime = meaningful.first.time;
  final ranges = <OxWorkspaceAudioTranscript>[];
  var fromText = 0;
  var fromTime = firstTime;
  var previousToken = 0;
  var previousTime = firstTime;
  var cursor = 0;
  for (final (value: token, :time) in meaningful) {
    final match = text.indexOf(token, cursor);
    if (match < 0 || !_separators.hasMatch(text.substring(cursor, match))) {
      // 逆文本归一化可能改写数字。保留整句及其首个有效时间锚点。
      return whole(firstTime);
    }
    if (cursor > 0 &&
        time > fromTime &&
        (time - previousTime >= 600 ||
            _sentenceEnd.hasMatch(text.substring(previousToken, match)))) {
      ranges.add((
        startMs: fromTime,
        endMs: time,
        text: text.substring(fromText, match).trim(),
      ));
      fromText = match;
      fromTime = time;
    }
    previousToken = match;
    previousTime = time;
    cursor = match + token.length;
  }
  if (!_separators.hasMatch(text.substring(cursor))) return whole(firstTime);
  ranges.add((
    startMs: fromTime,
    endMs: endMs,
    text: text.substring(fromText).trim(),
  ));
  return ranges;
}
