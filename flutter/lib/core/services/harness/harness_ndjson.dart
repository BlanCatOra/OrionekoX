import 'dart:convert';

import 'harness_types.dart';

/// 逐行解析 NDJSON 的增量解码器。
///
/// 网络分片不保证落在字符或行的边界上，因此这里做两件事：
/// 1. 把不完整的 UTF-8 尾部字节留在缓冲里，等下一片补齐再解码，避免一个
///    多字节字符被切成两个替换字符；
/// 2. 只把完整的行交出去，最后一行没有换行符时由 [flush] 收尾。
class OxNdjsonLineDecoder {
  final List<int> _byteBuffer = <int>[];
  final StringBuffer _lineBuffer = StringBuffer();

  /// 追加一片字节，返回本次凑齐的完整行（不含换行符）。
  List<String> addBytes(List<int> chunk) {
    if (chunk.isEmpty) return const <String>[];
    _byteBuffer.addAll(chunk);
    final complete = _completeUtf8Length(_byteBuffer);
    if (complete <= 0) return const <String>[];
    final text = utf8.decode(
      _byteBuffer.sublist(0, complete),
      allowMalformed: true,
    );
    _byteBuffer.removeRange(0, complete);
    return _splitLines(text);
  }

  /// 追加一段已解码文本，返回本次凑齐的完整行。
  List<String> addString(String chunk) => _splitLines(chunk);

  /// 流结束时取出剩余内容；没有换行符结尾的最后一行也交出去。
  List<String> flush() {
    final rest = <String>[];
    if (_byteBuffer.isNotEmpty) {
      final text = utf8.decode(_byteBuffer, allowMalformed: true);
      _byteBuffer.clear();
      rest.addAll(_splitLines(text));
    }
    if (_lineBuffer.isNotEmpty) {
      final line = _lineBuffer.toString();
      _lineBuffer.clear();
      if (line.trim().isNotEmpty) rest.add(line);
    }
    return rest;
  }

  List<String> _splitLines(String text) {
    if (text.isEmpty) return const <String>[];
    final lines = <String>[];
    var start = 0;
    for (var i = 0; i < text.length; i++) {
      final unit = text.codeUnitAt(i);
      if (unit == 0x0A) {
        final line = _lineBuffer.toString() + text.substring(start, i);
        _lineBuffer.clear();
        lines.add(line);
        start = i + 1;
      }
    }
    if (start < text.length) {
      _lineBuffer.write(text.substring(start));
    }
    return lines;
  }

  /// 缓冲区末尾有多少字节构成完整的 UTF-8 序列。
  static int _completeUtf8Length(List<int> bytes) {
    var index = 0;
    while (index < bytes.length) {
      final lead = bytes[index];
      int needed;
      if (lead < 0x80) {
        needed = 1;
      } else if (lead >= 0xC2 && lead <= 0xDF) {
        needed = 2;
      } else if (lead >= 0xE0 && lead <= 0xEF) {
        needed = 3;
      } else if (lead >= 0xF0 && lead <= 0xF4) {
        needed = 4;
      } else {
        // 非法起始字节：按单字节前进，交给 allowMalformed 处理。
        index += 1;
        continue;
      }
      if (index + needed > bytes.length) {
        // 序列被截断，保留尾部等待下一片。
        return index;
      }
      index += needed;
    }
    return index;
  }
}

/// 事件流解析结果。
enum OxHarnessStreamOutcome {
  /// 收到 done，本轮正常结束。
  done,

  /// 收到 error 事件。
  failed,

  /// 连接在 done 之前结束。
  truncated,
}

/// NDJSON 事件流解析器。
///
/// 与原生实现一致的三条硬规则：
/// - 畸形事件直接失败，不静默丢弃（否则工具历史会少一条）；
/// - 事件里的 `session_id` 与本轮会话不一致即失败，避免串台；
/// - 收到 done 立刻返回，即使对端还保持连接。
class OxHarnessEventStream {
  OxHarnessEventStream({
    required this.sessionId,
    required this.callbacks,
    this.onNativeSession,
    this.sequenced = false,
  });

  /// 本轮所属桥接会话标识。
  final String sessionId;

  final OxHarnessTurnCallbacks callbacks;

  /// 原生会话标识变化时的持久化回调（可为空）。
  final void Function(String nativeSession)? onNativeSession;
  final bool sequenced;

  OxNdjsonLineDecoder _decoder = OxNdjsonLineDecoder();
  int _lastEvent = 0;
  int get lastSequence => _lastEvent;

  /// 补收从最后一条完整事件之后开始，丢弃断线时留下的半行。
  int resetInputForReconnect() {
    _decoder = OxNdjsonLineDecoder();
    return _lastEvent;
  }

  String _nativeSession = '';
  bool _finished = false;
  OxHarnessStreamOutcome? _outcome;
  bool _terminalRetry = false;

  bool get terminalRetry => _terminalRetry;

  /// 本轮结束方式；未结束时为 null。
  OxHarnessStreamOutcome? get outcome => _outcome;

  /// 已解析到的原生会话标识。
  String get nativeSession => _nativeSession;

  /// 是否已经结束（done、error 或断流）。
  bool get isFinished => _finished;

  /// 追加一片原始字节。
  void addBytes(List<int> chunk) {
    if (_finished) return;
    for (final line in _decoder.addBytes(chunk)) {
      _handleLine(line);
      if (_finished) return;
    }
  }

  /// 追加一段已解码文本。
  void addString(String chunk) {
    if (_finished) return;
    for (final line in _decoder.addString(chunk)) {
      _handleLine(line);
      if (_finished) return;
    }
  }

  /// 连接正常关闭：处理残留行，未收到 done 则判为断流。
  void close() {
    if (_finished) return;
    for (final line in _decoder.flush()) {
      _handleLine(line);
      if (_finished) return;
    }
    if (_finished) return;
    _finished = true;
    _outcome = OxHarnessStreamOutcome.truncated;
    callbacks.onError('Harness 事件流在 done 之前结束');
  }

  void _handleLine(String line) {
    if (line.trim().isEmpty) {
      if (sequenced) callbacks.onHeartbeat?.call();
      return;
    }
    final Map<String, dynamic> decoded;
    try {
      final value = jsonDecode(line);
      if (value is! Map) {
        throw const FormatException('事件不是 JSON 对象');
      }
      decoded = Map<String, dynamic>.from(value);
    } catch (error) {
      // 畸形事件不能静默跳过：跳过会让工具历史缺一条，回放时对不上。
      _finished = true;
      _outcome = OxHarnessStreamOutcome.failed;
      callbacks.onError('Harness 事件格式无效：${oxHarnessClip(line, 200)}');
      return;
    }

    final event = OxHarnessEvent(decoded);
    final eventSession = event.sessionId;
    if (eventSession != null &&
        eventSession.isNotEmpty &&
        eventSession != sessionId) {
      _finished = true;
      _outcome = OxHarnessStreamOutcome.failed;
      callbacks.onError('Harness 事件会话归属不匹配');
      return;
    }

    if (sequenced) {
      if (eventSession != sessionId || decoded['event_seq'] != _lastEvent + 1) {
        _finished = true;
        _outcome = OxHarnessStreamOutcome.failed;
        callbacks.onError('Harness 事件顺序或会话归属不匹配');
        return;
      }
      _lastEvent++;
    }

    _dispatch(event);
    if (sequenced) callbacks.onSequence?.call(_lastEvent);
  }

  void _dispatch(OxHarnessEvent event) {
    switch (event.type) {
      case 'session':
        if (event.nativeSession.isNotEmpty) {
          _nativeSession = event.nativeSession;
          onNativeSession?.call(_nativeSession);
        }
        callbacks.onSession?.call(_nativeSession);
        return;
      case 'text':
      case 'delta':
        if (event.text.isNotEmpty) callbacks.onText?.call(event.text);
        return;
      case 'tool_call':
        callbacks.onEvent?.call(event);
        callbacks.onToolCall?.call(
          event.name.isEmpty ? 'tool' : event.name,
          event.arguments,
        );
        return;
      case 'tool_result':
        callbacks.onEvent?.call(event);
        callbacks.onToolResult?.call(
          event.name.isEmpty ? 'tool' : event.name,
          event.content,
          event.isError,
        );
        return;
      case 'command_output':
      case 'attachment':
        if (event.type == 'attachment') {
          callbacks.onAttachment?.call(event.url, event.kind);
        }
        callbacks.onEvent?.call(event);
        return;
      case 'status':
        callbacks.onStatus?.call(event.state, event.message);
        return;
      case 'error':
        _finished = true;
        _outcome = OxHarnessStreamOutcome.failed;
        _terminalRetry = sequenced && event.raw['terminal_retry'] == true;
        callbacks.onError(
          event.message.isEmpty ? 'harness error' : event.message,
        );
        return;
      case 'done':
        if (event.nativeSession.isNotEmpty) {
          _nativeSession = event.nativeSession;
          onNativeSession?.call(_nativeSession);
        }
        final context = event.context;
        if (context != null) callbacks.onContext?.call(context);
        final metrics = event.turnMetrics;
        if (metrics != null) callbacks.onTurnMetrics?.call(metrics);
        _finished = true;
        _outcome = OxHarnessStreamOutcome.done;
        callbacks.onDone(event.text, _nativeSession);
        return;
      default:
        // 未知类型保留原始事件，交给上层决定如何展示。
        callbacks.onEvent?.call(event);
        return;
    }
  }
}
