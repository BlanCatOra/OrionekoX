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

typedef OxVoiceToolApproval = ({
  String id,
  String title,
  String detail,
  bool submitting,
  String? error,
  void Function(OxApprovalStatus) decide,
});

enum _ApprovalWait { streaming, paused }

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
    OxChatSessionMeta? target,
    this.assistantRequestId,
  }) : audio = audio ?? OxVoiceAudio.platform(),
       transport = transport ?? OxVoiceHttp.new,
       _owner = target ?? chat.activeSession,
       agent = (target ?? chat.activeSession).agentId {
    chat.addListener(_chatChanged);
    providers.addListener(_chatChanged);
  }
  final OxChatRuntimeController chat;
  final OxAppProviders providers;
  final OxVoiceAudio audio;
  final OxSpeechTransport Function() transport;
  final OxChatSessionMeta _owner;
  final String agent;
  final String? assistantRequestId;
  String get session => _owner.id;
  bool get _assistant => assistantRequestId != null;
  OxChatMessage? get boundReply => _reply;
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
  Timer? _waitTimer;
  bool _waitingHint = false, _awaitingSend = false;
  bool get awaitingSend => _awaitingSend;
  OxSpeechTransport? _http;
  OxSpeechSettings? _settings;
  OxAgentVoiceProfile? _voiceProfile;
  ({String model, String harness, OxProviderConfig? provider})?
  _chatDestination;
  OxChatMessage? _reply;
  int? _replyRevision;
  _ApprovalWait? _approvalWait;
  Completer<bool>? _answer;
  ({String ticket, Future<void> done})? _closing;
  bool _disposed = false, _opening = false, _ending = false;
  bool _audioInterrupted = false;
  bool get opening => _opening;
  bool get active => _ticket != null;
  bool get audioInterrupted => _audioInterrupted;
  int get recordedMs => _capture?.milliseconds ?? 0;
  String heard = '', replyText = '', notice = '';
  String? _deniedMicrophone;
  String? get deniedMicrophone => _deniedMicrophone;

  void microphoneRestored(String turn) {
    if (_disposed || turn != _deniedMicrophone || phase != OxVoicePhase.failed) return;
    _deniedMicrophone = null;
    notice = '';
    recoverToIdle();
  }

  final meter = ValueNotifier<(int, List<double>)>((0, const []));
  bool get ownsSession =>
      (_assistant || chat.activeSessionId == session) &&
      chat.sessions.contains(_owner) && _owner.agentId == agent &&
      providers.activeAgentById(agent) != null;
  String? get chatBusy => chat.inputBusyReason(session);
  bool get localTranscription =>
      providers.activeAgentById(agent)?.voiceProfile?.localTranscription == true;

  bool get waitingForToolConfirmation =>
      _approvalWait != null && phase == OxVoicePhase.thinking && ownsSession;

  @override
  String get statusLabel {
    if (waitingForToolConfirmation) return '等待工具确认';
    final capture = _capture;
    if (phase == OxVoicePhase.recording && capture != null) {
      if (awaitingSend) return '已录满 60 秒';
      if (_waitingHint && !capture.hasSpeech) {
        return capture.hasSound ? '声音较轻，可手动发送' : '还没听到声音，请靠近麦克风';
      }
    }
    return super.statusLabel;
  }

  OxVoiceToolApproval? get toolApproval {
    final reply = _reply;
    if (reply == null || !waitingForToolConfirmation) return null;
    final approval = chat.approvalFor(reply.id, sessionId: session);
    if (approval == null) return null;
    final tool = approval.tool;
    final harness = chat.harnessApprovalFor(reply.id, sessionId: session);
    final id = tool?.id ?? harness?.id;
    if (id == null) return null;
    return (
      id: id,
      title: tool?.toolName ?? harness!.title,
      detail: tool?.argsSummary ?? harness!.detail,
      submitting: harness?.submitting ?? false,
      error: tool == null ? harness?.error : chat.errorForSession(session),
      decide: (status) {
        if (waitingForToolConfirmation &&
            identical(_reply, reply) &&
            _destinationsCurrent(_settings)) {
          approval.decide(status);
        }
      },
    );
  }

  Future<OxLocalSpeechStatus> refreshLocalSpeech() async {
    final revision = ++_localStatusRevision;
    final status = await OxLocalSpeech.status(assistant: _assistant);
    if (!_disposed && _localStatusRevision == revision) {
      _localSpeechStatus = status;
      _update();
    }
    return status;
  }

  String? get chatUnavailable {
    if (!ownsSession) return '原会话已关闭或切换，请返回聊天。';
    if (chat.harnessConfigForSession(_owner) case final config?) {
      return config.isConfigured ? null : '请先为当前 Agent 配置 Harness 地址。';
    }
    if (chat.sessionApiModelNeedsSelection(_owner)) {
      return '此会话所选服务商或模型不可用，请在会话设置中重新选择。';
    }
    return chat.apiProviderOf(_owner)?.isConfigured == true &&
            chat.effectiveModelOf(_owner).isNotEmpty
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
          !OxSpeechSettings.supports(live, protocol: config.protocol) ||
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
    final harness = chat.harnessConfigForSession(_owner);
    return (
      model: chat.effectiveModelOf(_owner),
      harness: harness?.memoryBinding ?? '',
      provider: harness == null ? chat.apiProviderOf(_owner) : null,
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
    if (bound == null || answer == null || answer.isCompleted) return;
    if (!chat.messagesOf(session).contains(bound)) {
      unawaited(cancel('本轮回复已移除。'));
      return;
    }
    final streaming = bound.deliveryState == 'streaming';
    final sent = bound.deliveryState == 'sent';
    if (streaming && chat.requestRevision != _replyRevision) {
      final task = chat.runningNotificationTask;
      if (task != null &&
          task.session == session &&
          identical(chat.notificationMessage(task), bound)) {
        _replyRevision = chat.requestRevision;
      }
    }
    final previousWait = _approvalWait;
    _approvalWait = switch ((bound.approvalStatus, bound.deliveryState)) {
      (OxApprovalStatus.pending, 'streaming') => _ApprovalWait.streaming,
      (OxApprovalStatus.pending, 'sent') => _ApprovalWait.paused,
      _ => null,
    };
    if (!streaming && _approvalWait == null) {
      // 本地审批被撤销时，回复仍可能保留挂起时的正文和交付状态。
      answer.complete(sent && previousWait != _ApprovalWait.paused);
    }
    if (_approvalWait != null || previousWait != null) _update();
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
      notice = unavailable ?? '请在「语音档案」选择可用的语音服务。';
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
    final waitSeconds = profile?.waitSeconds ?? 60;
    final capture = OxVoiceCapture(
      pauseMs: profile?.pauseMs ?? 1000,
      waitSeconds: waitSeconds,
    );
    _waitingHint = false;
    _awaitingSend = false;
    _capture = capture;
    _ticket = t;
    _settings = settings;
    _voiceProfile = profile;
    _chatDestination = _currentChatDestination();
    _deniedMicrophone = null;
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
        if (!_live(t) || !identical(_capture, capture)) return;
        final oldHint = _waitingHint;
        final hadSound = capture.hasSound, hadSpeech = capture.hasSpeech;
        capture.add(pcm);
        if (_ending || _awaitingSend) return;
        if (capture.milliseconds >= 5000) _waitingHint = true;
        if (!_opening && _waitingHint && !hadSpeech &&
            (!oldHint || hadSound != capture.hasSound || capture.hasSpeech)) {
          _update();
        }
        if (!_opening && capture.finished) {
          unawaited(_finish(manual: false));
        } else if (capture.milliseconds - _lastMeter >= 80) {
          _lastMeter = capture.milliseconds;
          meter.value = (_lastMeter, capture.recentLevels);
        }
      }, (reason) => _onAudioLost(t, reason));
      if (!_live(t)) return;
      _opening = false;
      transitionTo(OxVoicePhase.recording);
      if (!_live(t)) return;
      if (capture.finished) {
        unawaited(_finish(manual: false));
      } else {
        // 设备可能打开成功却从未交付采样。
        _waitTimer = Timer(const Duration(seconds: 5), () {
          if (!_live(t) || _ending || capture.hasSpeech) return;
          if (!_waitingHint) {
            _waitingHint = true;
            _update();
          }
          if (!_live(t) || _ending || capture.hasSound) return;
          _waitTimer = Timer(Duration(seconds: waitSeconds - 5), () {
            if (_live(t) && !_ending && !capture.hasSound) {
              unawaited(_fail(t, const FormatException('没有检测到声音，请检查麦克风。')));
            }
          });
        });
      }
    } catch (error) {
      if (_live(t)) await _fail(t, error);
    }
  }

  Future<void> finish() => _finish(manual: true);

  Future<void> _finish({required bool manual}) async {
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
    _waitTimer?.cancel();
    final hold = !manual && capture.hasSound &&
        (capture.manual || !capture.hasSpeech);
    if (!hold) transitionTo(OxVoicePhase.recognizing);
    try {
      if (!_awaitingSend) await audio.endCapture(t);
      if (!_live(t)) return;
      if (hold) {
        _ending = false;
        _awaitingSend = true;
        meter.value = (capture.milliseconds, capture.recentLevels);
        _update();
        return;
      }
      _awaitingSend = false;
      _capture = null;
      if (!(manual ? capture.hasSound : capture.hasSpeech)) {
        throw const FormatException('没有检测到清晰的语音，请再说一次。');
      }
      final microphone = capture.take();
      final transcript = local
          ? await _recognizeLocally(t, microphone)
          : await (_http = transport()).transcribe(settings!, microphone);
      if (!_live(t)) return;
      heard = transcript;
      if (chatBusy case final busy?) throw FormatException(busy);
      transitionTo(OxVoicePhase.thinking);
      if (!_live(t)) return;
      final answer = Completer<bool>();
      _answer = answer;
      final routeAtSubmit = _owner.desktopProjectRoute;
      final accepted = await chat.sendVoiceMessage(
        transcript,
        sessionId: session,
        agentId: agent,
        assistantRequestId: assistantRequestId,
        isCurrent: () => _live(t),
        onBound: (reply, _) {
          if (!_live(t)) {
            chat.cancelVoiceReply(session, reply);
            return;
          }
          if (routeAtSubmit == null && _owner.desktopProjectRoute != null) {
            _chatDestination = _currentChatDestination();
          }
          _reply = reply;
          _replyRevision = chat.requestRevision;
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
      final replyRevision = _replyRevision;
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
      return await OxLocalSpeech.recognize(ticket, audio, assistant: _assistant);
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
    _deniedMicrophone = e is PlatformException && e.code == 'VOICE_PERMISSION'
        ? t : null;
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
            if (local) OxLocalSpeech.cancel(ticket, assistant: _assistant),
          ]),
        )
        .then<void>((_) {})
        .catchError((Object _) {});
    _closing = (ticket: ticket, done: done);
    return done;
  }

  Future<void> _release(String t, {bool cancelReply = true}) {
    if (_ticket != t) return _closing?.done ?? Future.value();
    _waitTimer?.cancel();
    _waitTimer = null;
    _awaitingSend = false;
    _ticket = null;
    _capture = null;
    _settings = null;
    _voiceProfile = null;
    _chatDestination = null;
    _opening = false;
    _ending = false;
    _http?.close();
    _http = null;
    final answer = _answer;
    _answer = null;
    final reply = _reply;
    _reply = null;
    _replyRevision = null;
    _approvalWait = null;
    final closing = _closeTurn(t);
    meter.value = (0, const []);
    if (answer != null && !answer.isCompleted) {
      answer.complete(false);
      if (cancelReply && reply != null) chat.cancelVoiceReply(session, reply);
    }
    _update();
    return closing;
  }

  /// 在完整聊天继续处理回复时，释放录音与播报并保留已提交的对话轮次。
  Future<void> handoff() {
    final ticket = _ticket;
    return ticket == null
        ? _closing?.done ?? Future.value()
        : _release(ticket, cancelReply: false);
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
    // 助手浮窗的语音会话关闭即封存：原文进冷库，归档页可回看与转普通会话。
    if (_assistant) {
      try {
        chat.archiveVoiceTranscript(session);
      } catch (_) {
        // 归档失败不能挡住退出；下次启动仍按活跃会话加载原文。
      }
    }
    chat.removeListener(_chatChanged);
    providers.removeListener(_chatChanged);
    unawaited(cancel().whenComplete(audio.dispose));
    meter.dispose();
    super.dispose();
  }
}
