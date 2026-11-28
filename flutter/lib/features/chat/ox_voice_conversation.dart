import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

import '../../app/ox_providers.dart';
import '../../core/services/chat_features/ox_protected_reply.dart';
import '../../core/services/ox_voice_chain_service.dart';
import '../../core/services/voice/ox_local_speech.dart';
import '../../core/services/voice/ox_voice_audio.dart';
import '../../core/services/voice/ox_voice_http.dart';
import '../../core/services/voice/ox_voice_pcm.dart';
import 'chat_runtime_state.dart';

/// 回复完成且音频释放后记录回复轮次。结束于取消或失败时没有回复轮次。
typedef OxVoiceTurnEnd = ({String ticket, int? replyRevision});

/// 先保留完整句子。很长的段落或代码块按空白和字形拆成服务可接收的片段。
Iterable<String> splitForSpeech(String reply) sync* {
  const limit = 2000;
  for (final sentence in splitProtectedReply(
    reply,
    short: false,
    preserve: true,
  ).parts) {
    final text = sentence.trim();
    if (text.isEmpty) continue;
    if (text.length <= limit) {
      yield text;
      continue;
    }
    final chunk = StringBuffer();
    for (final glyph in text.characters) {
      if (chunk.isNotEmpty &&
          (chunk.length + glyph.length > limit ||
              chunk.length >= 1600 && glyph.trim().isEmpty)) {
        final part = chunk.toString().trim();
        if (part.isNotEmpty) yield part;
        chunk.clear();
      }
      if (glyph.length > limit) {
        // 极长的组合字形仍按完整 Unicode 码点传递。
        for (final code in glyph.runes) {
          final unit = String.fromCharCode(code);
          if (chunk.length + unit.length > limit) {
            yield chunk.toString();
            chunk.clear();
          }
          chunk.write(unit);
        }
      } else {
        chunk.write(glyph);
      }
    }
    final tail = chunk.toString().trim();
    if (tail.isNotEmpty) yield tail;
  }
}

class OxVoiceConversation extends OxVoiceChainService {
  OxVoiceConversation(
    this.chat,
    this.providers, {
    OxVoiceAudio? audio,
    OxSpeechTransport Function()? transport,
  }) : audio = audio ?? OxVoiceAudio.platform(),
       transport = transport ?? OxVoiceHttp.new,
       session = chat.activeSessionId,
       agent = chat.activeSession.agentId {
    chat.addListener(_chatChanged);
    providers.addListener(_chatChanged);
  }
  final OxChatRuntimeController chat;
  final OxAppProviders providers;
  final OxVoiceAudio audio;
  final OxSpeechTransport Function() transport;
  final String session, agent;
  static int _serial = 0;
  String? _ticket;
  String? _recognizingLocally;
  int _turnRevision = 0;
  int _localStatusRevision = 0;
  OxLocalSpeechStatus? _localSpeechStatus;
  OxLocalSpeechStatus? get localSpeechStatus => _localSpeechStatus;
  OxVoiceTurnEnd? _lastTurnEnd;
  OxVoiceTurnEnd? get lastTurnEnd => _lastTurnEnd;
  OxVoiceCapture? _capture;
  OxSpeechTransport? _http;
  OxSpeechSettings? _settings;
  OxAgentVoiceProfile? _voiceProfile;
  ({String model, String harness, OxProviderConfig? provider})?
  _chatDestination;
  OxChatMessage? _reply;
  Object? _chatOperation;
  Completer<bool>? _answer;
  ({String ticket, Future<void> done})? _closing;
  bool _disposed = false, _opening = false, _ending = false;
  bool _audioInterrupted = false;
  bool get opening => _opening;
  bool get active => _ticket != null;
  bool get audioInterrupted => _audioInterrupted;
  int get recordedMs => _capture?.milliseconds ?? 0;
  String heard = '', replyText = '', notice = '';
  final meter = ValueNotifier<(int, List<double>)>((0, const []));
  bool get ownsSession =>
      chat.activeSessionId == session &&
      chat.sessions.any((s) => s.id == session && s.agentId == agent) &&
      providers.activeAgentById(agent) != null;
  String? get chatBusy => chat.inputBusyReason(session);
  bool get localTranscription =>
      providers.activeAgentById(agent)?.voiceProfile?.localTranscription == true;

  Future<OxLocalSpeechStatus> refreshLocalSpeech() async {
    final revision = ++_localStatusRevision;
    final status = await OxLocalSpeech.status();
    if (!_disposed && _localStatusRevision == revision) {
      _localSpeechStatus = status;
      _update();
    }
    return status;
  }

  String? get chatUnavailable {
    if (!ownsSession) return '原会话已关闭或切换，请返回聊天。';
    final current = providers.resolveAgent(agent);
    if (providers.agentUsesHarness(current)) {
      return providers.resolveHarnessConfig(current).isConfigured
          ? null
          : '请先为当前 Agent 配置 Harness 地址。';
    }
    return providers.resolveProviderForAgent(current)?.isConfigured == true &&
            chat.activeEffectiveModel.isNotEmpty
        ? null
        : '请先为当前 Agent 选择可用的聊天服务商和模型。';
  }

  bool _live(String t) => !_disposed && t == _ticket;
  int _lastMeter = 0;
  void _update() {
    if (!_disposed) notifyListeners();
  }

  void _onAudioLost(String ticket, String reason) {
    if (!_live(ticket)) return;
    _audioInterrupted = true;
    unawaited(cancel(reason));
  }

  bool _sameProvider(OxProviderConfig? live, OxProviderConfig? old) {
    if (live == null || old == null) return live == old;
    return live.id == old.id &&
        live.protocol == old.protocol &&
        live.endpoint == old.endpoint &&
        live.apiKey == old.apiKey &&
        live.authType == old.authType &&
        live.authHeaderName == old.authHeaderName &&
        mapEquals(live.customHeaders, old.customHeaders);
  }

  bool _destinationsCurrent(OxSpeechSettings? config) {
    if (config != null) {
      final live = providers.providers
          .where((p) => p.id == config.provider.id)
          .firstOrNull;
      if (live == null ||
          !OxSpeechSettings.supports(live) ||
          !_sameProvider(live, config.provider)) {
        return false;
      }
    }
    final expected = _chatDestination;
    if (expected == null) return true;
    final current = _currentChatDestination();
    return current.model == expected.model &&
        current.harness == expected.harness &&
        _sameProvider(current.provider, expected.provider);
  }

  ({String model, String harness, OxProviderConfig? provider})
  _currentChatDestination() {
    final current = providers.resolveAgent(agent);
    final harness = providers.agentUsesHarness(current);
    return (
      model: chat.activeEffectiveModel,
      harness: harness
          ? providers.resolveHarnessConfig(current).memoryBinding
          : '',
      provider: harness ? null : providers.resolveProviderForAgent(current),
    );
  }

  void _chatChanged() {
    if (_disposed || _ticket == null) return;
    if (!ownsSession ||
        providers.activeAgentById(agent)?.voiceProfile != _voiceProfile ||
        !_destinationsCurrent(_settings)) {
      unawaited(cancel('会话或语音服务已更改。'));
      return;
    }
    final bound = _reply, answer = _answer;
    if (bound != null &&
        answer != null &&
        !answer.isCompleted &&
        bound.deliveryState != 'streaming') {
      answer.complete(bound.deliveryState == 'sent');
    }
  }

  Future<void> start(
    OxSpeechSettings? settings, {
    bool Function()? canRecord,
  }) async {
    if (active || _disposed) return;
    final unavailable = chatUnavailable;
    final profile = providers.activeAgentById(agent)?.voiceProfile;
    final local = profile?.localTranscription == true;
    if (unavailable != null ||
        (!local && settings == null) ||
        !_destinationsCurrent(settings)) {
      notice = unavailable ?? '当前语音服务不可用。';
      _update();
      return;
    }
    if (chatBusy case final busy?) {
      notice = busy;
      _update();
      return;
    }
    recoverToIdle();
    _turnRevision++;
    final t = 'voice-${DateTime.now().microsecondsSinceEpoch}-${++_serial}';
    final capture = OxVoiceCapture();
    _capture = capture;
    _ticket = t;
    _settings = settings;
    _voiceProfile = profile;
    _chatDestination = _currentChatDestination();
    _opening = true;
    _ending = false;
    _audioInterrupted = false;
    _lastMeter = 0;
    meter.value = (0, const []);
    heard = '';
    replyText = '';
    notice = '';
    _update();
    try {
      await _closing?.done;
      if (!_live(t)) return;
      if (local) {
        final status = await refreshLocalSpeech();
        if (!_live(t)) return;
        if (status.issue case final issue?) throw FormatException(issue);
      }
      if (canRecord?.call() == false) {
        await cancel(local ? '录音已停止。' : '连续对话已停止。');
        return;
      }
      if (chatBusy case final busy?) throw FormatException(busy);
      await audio.capture(t, (pcm) {
        if (!_live(t) || _ending) return;
        capture.add(pcm);
        if (!_opening && capture.finished) {
          unawaited(finish());
        } else if (capture.milliseconds - _lastMeter >= 80) {
          _lastMeter = capture.milliseconds;
          meter.value = (_lastMeter, capture.recentLevels);
        }
      }, (reason) => _onAudioLost(t, reason));
      if (!_live(t)) return;
      _opening = false;
      transitionTo(OxVoicePhase.recording);
      if (capture.finished) unawaited(finish());
    } catch (error) {
      if (_live(t)) await _fail(t, error);
    }
  }

  Future<void> finish() async {
    final t = _ticket, capture = _capture, settings = _settings;
    final local = _voiceProfile?.localTranscription == true;
    if (t == null ||
        capture == null ||
        _opening ||
        _ending ||
        phase != OxVoicePhase.recording) {
      return;
    }
    _ending = true;
    transitionTo(OxVoicePhase.recognizing);
    try {
      await audio.endCapture(t);
      if (!_live(t)) return;
      if (!capture.hasSpeech) throw const FormatException('没有检测到清晰的语音，请再说一次。');
      final microphone = capture.take();
      final transcript = local
          ? await _recognizeLocally(t, microphone)
          : await (_http = transport()).transcribe(settings!, microphone);
      if (!_live(t)) return;
      _capture = null;
      heard = transcript;
      if (chatBusy case final busy?) throw FormatException(busy);
      transitionTo(OxVoicePhase.thinking);
      if (!_live(t)) return;
      final answer = Completer<bool>();
      int? replyRevision;
      _answer = answer;
      final accepted = await chat.sendVoiceMessage(
        transcript,
        sessionId: session,
        agentId: agent,
        onBound: (reply, op) {
          if (!_live(t)) return;
          _reply = reply;
          _chatOperation = op;
          replyRevision = chat.requestRevision;
        },
      );
      if (!_live(t)) return;
      if (!accepted || _reply == null) {
        throw FormatException(chat.lastErrorMessage ?? '当前会话没有接受这次发送。');
      }
      _chatChanged();
      if (!await answer.future || !_live(t)) {
        if (_live(t)) throw const FormatException('模型回复已停止或未完成。');
        return;
      }
      final reply = _reply!.text.trim();
      replyText = reply;
      if (settings != null) {
        if (reply.isEmpty) {
          throw const FormatException('模型没有返回可朗读的正文。');
        }
        final client = _http ??= transport();
        transitionTo(OxVoicePhase.segmenting);
        for (final sentence in splitForSpeech(reply)) {
          if (!_live(t)) return;
          transitionTo(OxVoicePhase.synthesizing);
          if (!_live(t)) return;
          final clip = await client.synthesize(settings, sentence);
          if (!_live(t)) return;
          transitionTo(OxVoicePhase.playing);
          if (!_live(t)) return;
          await audio.play(t, clip, (reason) => _onAudioLost(t, reason));
        }
      }
      if (!_live(t)) return;
      // 原生确认释放前仍可能上报本轮的音频中断。
      await _closeTurn(t);
      if (!_live(t)) return;
      final turnRevision = _turnRevision;
      transitionTo(OxVoicePhase.idle);
      if (!_live(t)) return;
      await _release(t);
      if (!_disposed && _turnRevision == turnRevision) {
        _lastTurnEnd = (ticket: t, replyRevision: replyRevision);
        _update();
      }
    } catch (error) {
      if (_live(t)) await _fail(t, error);
    }
  }

  Future<String> _recognizeLocally(String ticket, OxPcmAudio audio) async {
    _recognizingLocally = ticket;
    try {
      return await OxLocalSpeech.recognize(ticket, audio);
    } on PlatformException catch (error) {
      if (_live(ticket)) unawaited(refreshLocalSpeech());
      throw FormatException(OxLocalSpeech.describeError(error));
    } finally {
      if (_recognizingLocally == ticket) _recognizingLocally = null;
    }
  }

  String _describe(Object e) {
    if (e is FormatException) return e.message;
    if (e is PlatformException) return e.message ?? '系统音频操作失败。';
    if (e is MissingPluginException) return '当前设备没有可用的录音与播放后端。';
    if (e is ProcessException) return '缺少可用的系统录音或播放程序。';
    if (e is TimeoutException) return '语音服务响应超时，请重试。';
    if (e is SocketException || e is HttpException || e is TlsException) {
      return '语音服务连接失败，请检查地址和网络。';
    }
    return '音频处理失败，请重试。';
  }

  Future<void> _fail(String t, Object e) async {
    notice = _describe(e);
    _lastTurnEnd = (ticket: t, replyRevision: null);
    _opening = false;
    transitionTo(OxVoicePhase.failed, error: notice);
    await _release(t);
  }

  Future<void> _closeTurn(String ticket) {
    final closing = _closing;
    if (closing != null && closing.ticket == ticket) return closing.done;
    final previous = closing?.done ?? Future<void>.value();
    final local = _recognizingLocally == ticket;
    if (local) _recognizingLocally = null;
    final done = previous
        .then(
          (_) => Future.wait<void>([
            Future.sync(() => audio.cancel(ticket)),
            if (local) OxLocalSpeech.cancel(ticket),
          ]),
        )
        .then<void>((_) {})
        .catchError((Object _) {});
    _closing = (ticket: ticket, done: done);
    return done;
  }

  Future<void> _release(String t) {
    if (_ticket != t) return _closing?.done ?? Future.value();
    _ticket = null;
    _capture = null;
    _settings = null;
    _voiceProfile = null;
    _chatDestination = null;
    _opening = false;
    _ending = false;
    _http?.close();
    _http = null;
    if (_answer != null && !_answer!.isCompleted) _answer!.complete(false);
    _answer = null;
    _reply = null;
    final operation = _chatOperation;
    _chatOperation = null;
    final closing = _closeTurn(t);
    meter.value = (0, const []);
    if (operation != null && identical(chat.activeOperationToken, operation)) {
      chat.stopStream();
    }
    _update();
    return closing;
  }

  Future<void> cancel([String reason = '已打断。']) {
    _turnRevision++;
    final t = _ticket;
    if (t == null) {
      if (_lastTurnEnd case (
        ticket: final completed,
        replyRevision: final int _,
      )) {
        _lastTurnEnd = (ticket: completed, replyRevision: null);
        _update();
      }
      return _closing?.done ?? Future.value();
    }
    notice = reason;
    _lastTurnEnd = (ticket: t, replyRevision: null);
    interrupt();
    return _release(t);
  }

  @override
  void dispose() {
    _disposed = true;
    chat.removeListener(_chatChanged);
    providers.removeListener(_chatChanged);
    unawaited(cancel().whenComplete(audio.dispose));
    meter.dispose();
    super.dispose();
  }
}
