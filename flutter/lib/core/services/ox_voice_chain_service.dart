import 'package:material_ui/material_ui.dart';

enum OxVoicePhase {
  idle,
  recording,
  recognizing,
  thinking,
  segmenting,
  synthesizing,
  playing,
  paused,
  interrupted,
  failed,
}

/// 语音链状态机：
/// idle -> recording -> recognizing -> thinking -> segmenting -> synthesizing -> playing <-> paused -> interrupted/failed。
class OxVoiceChainService extends ChangeNotifier {
  OxVoicePhase _phase = OxVoicePhase.idle;
  OxVoicePhase? _lastActivePhase;
  String? _errorMessage;
  final List<String> _audioBuffers = <String>[];

  OxVoicePhase get phase => _phase;
  OxVoicePhase? get lastActivePhase => _lastActivePhase;
  String? get errorMessage => _errorMessage;
  List<String> get audioBuffers => List<String>.unmodifiable(_audioBuffers);

  String get statusLabel {
    switch (_phase) {
      case OxVoicePhase.idle:
        return '待机';
      case OxVoicePhase.recording:
        return '正在录音';
      case OxVoicePhase.recognizing:
        return '正在识别语音';
      case OxVoicePhase.thinking:
        return '正在思考';
      case OxVoicePhase.segmenting:
        return '正在切句';
      case OxVoicePhase.synthesizing:
        return '正在合成语音';
      case OxVoicePhase.playing:
        return '正在播放';
      case OxVoicePhase.paused:
        return '已暂停';
      case OxVoicePhase.interrupted:
        return '已打断并清理缓冲';
      case OxVoicePhase.failed:
        return '语音链异常：${_errorMessage ?? '未知错误'}';
    }
  }

  static const Map<OxVoicePhase, Set<OxVoicePhase>> _allowedTransitions = {
    OxVoicePhase.idle: {OxVoicePhase.recording, OxVoicePhase.failed},
    OxVoicePhase.recording: {
      OxVoicePhase.recognizing,
      OxVoicePhase.interrupted,
      OxVoicePhase.failed,
    },
    OxVoicePhase.recognizing: {
      OxVoicePhase.thinking,
      OxVoicePhase.interrupted,
      OxVoicePhase.failed,
    },
    OxVoicePhase.thinking: {
      OxVoicePhase.idle,
      OxVoicePhase.segmenting,
      OxVoicePhase.interrupted,
      OxVoicePhase.failed,
    },
    OxVoicePhase.segmenting: {
      OxVoicePhase.synthesizing,
      OxVoicePhase.interrupted,
      OxVoicePhase.failed,
    },
    OxVoicePhase.synthesizing: {
      OxVoicePhase.playing,
      OxVoicePhase.interrupted,
      OxVoicePhase.failed,
    },
    OxVoicePhase.playing: {
      OxVoicePhase.synthesizing,
      OxVoicePhase.paused,
      OxVoicePhase.idle,
      OxVoicePhase.interrupted,
      OxVoicePhase.failed,
    },
    OxVoicePhase.paused: {
      OxVoicePhase.playing,
      OxVoicePhase.idle,
      OxVoicePhase.interrupted,
      OxVoicePhase.failed,
    },
    OxVoicePhase.interrupted: {OxVoicePhase.idle},
    OxVoicePhase.failed: {OxVoicePhase.idle, OxVoicePhase.recording},
  };

  bool transitionTo(OxVoicePhase next, {String? bufferChunk, String? error}) {
    final allowed = _allowedTransitions[_phase] ?? const <OxVoicePhase>{};
    if (!allowed.contains(next)) return false;

    if (next == OxVoicePhase.interrupted) {
      _audioBuffers.clear();
    } else if (bufferChunk != null && bufferChunk.isNotEmpty) {
      _audioBuffers.add(bufferChunk);
    }

    if (next == OxVoicePhase.failed) {
      _lastActivePhase = _phase;
      _errorMessage = error ?? '操作失败';
    } else if (next == OxVoicePhase.idle) {
      _errorMessage = null;
      _audioBuffers.clear();
    }

    _phase = next;
    notifyListeners();
    return true;
  }

  void interrupt() {
    if (_phase == OxVoicePhase.idle) return;
    transitionTo(OxVoicePhase.interrupted);
  }

  void recoverToIdle() {
    if (_phase == OxVoicePhase.failed || _phase == OxVoicePhase.interrupted) {
      transitionTo(OxVoicePhase.idle);
    }
  }

  bool retryFromFailure() {
    if (_phase != OxVoicePhase.failed) return false;
    _errorMessage = null;
    return transitionTo(OxVoicePhase.recording);
  }
}
