import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:orionekox/core/services/harness/harness.dart';

typedef _ReadWatch = Future<void> Function({
  required int after,
  required OxHarnessCall call,
  required void Function() onConnected,
  required void Function(OxWatchEvent) onEvent,
});

enum OxRemoteWatchState {
  connecting,
  watching,
  reconnecting,
  waitingToRetry,
  completed,
  sourceFailed,
  unavailable,
  closed,
}

/// 按观看游标接收本轮正文。关闭连接后，已收到的正文可读至视图释放。
class OxRemoteWatchReader extends ChangeNotifier {
  OxRemoteWatchReader(
    OxHarnessService service,
    OxHarnessConnectionConfig config,
    String code, {
    this.retryDelay = const Duration(milliseconds: 500),
  }) : _read = (({required after, required call, required onConnected, required onEvent}) =>
            service.readWatch(config, code: code, after: after, call: call,
              onConnected: onConnected, onEvent: onEvent));

  OxRemoteWatchReader.fromStream(
    this._read, {
    this.retryDelay = const Duration(milliseconds: 500),
  });

  final _ReadWatch _read;
  final Duration retryDelay;
  final _answer = StringBuffer();
  final _thinking = StringBuffer();
  final activities = <String>[];
  int lastSeen = 0;
  int _attempts = 0;
  OxRemoteWatchState _state = OxRemoteWatchState.connecting;
  String _unavailableMessage = '';
  OxHarnessCall? _call;
  Timer? _retry;

  OxRemoteWatchState get state => _state;
  bool get finished => switch (_state) {
    OxRemoteWatchState.completed ||
    OxRemoteWatchState.sourceFailed ||
    OxRemoteWatchState.unavailable ||
    OxRemoteWatchState.closed => true,
    _ => false,
  };
  bool get completed => _state == OxRemoteWatchState.completed;
  bool get canRetry => _state == OxRemoteWatchState.waitingToRetry;
  String get status => switch (_state) {
    OxRemoteWatchState.connecting => lastSeen == 0 ? '正在连接主机' : '正在续看',
    OxRemoteWatchState.watching => '正在观看',
    OxRemoteWatchState.reconnecting => '连接中断，正在重连',
    OxRemoteWatchState.waitingToRetry => '仍未连接到主机',
    OxRemoteWatchState.completed => '回复已结束',
    OxRemoteWatchState.sourceFailed => '源端回复失败',
    OxRemoteWatchState.unavailable => _unavailableMessage,
    OxRemoteWatchState.closed => '观看已结束',
  };
  String get answer => _answer.toString();
  bool get hasThinking => _thinking.isNotEmpty;
  String get thinking => _thinking.toString();

  void start() {
    if (finished || _call != null || _retry != null) return;
    _attempts = 0;
    unawaited(_connect());
  }

  Future<void> _connect() async {
    if (finished) return;
    final call = OxHarnessCall();
    _call = call;
    _state = OxRemoteWatchState.connecting;
    bool reading() => identical(_call, call) && !finished;
    notifyListeners();
    try {
      await _read(
        after: lastSeen,
        call: call,
        onConnected: () {
          if (!reading()) return;
          _state = OxRemoteWatchState.watching;
          notifyListeners();
        },
        onEvent: (event) {
          if (reading()) _receive(event);
        },
      );
    } on OxWatchException catch (error) {
      if (reading()) {
        _state = OxRemoteWatchState.unavailable;
        _unavailableMessage = error.message;
      }
    } on OxHarnessCancelledException {
      return;
    } on Exception catch (error) {
      if (!reading()) return;
      if (error is IOException || error is TimeoutException) {
        if (_attempts < 5) {
          _state = OxRemoteWatchState.reconnecting;
          final pause = retryDelay * (1 << _attempts++);
          _retry = Timer(pause, () {
            _retry = null;
            unawaited(_connect());
          });
        } else {
          _state = OxRemoteWatchState.waitingToRetry;
        }
      } else {
        _state = OxRemoteWatchState.unavailable;
        _unavailableMessage = '无法读取此主机的观看流。';
      }
    } finally {
      if (identical(_call, call)) _call = null;
      if (_state != OxRemoteWatchState.closed) notifyListeners();
    }
  }

  void _receive(OxWatchEvent event) {
    lastSeen = event.seq;
    _attempts = 0;
    final name = event.name.isEmpty ? '工具' : event.name;
    switch (event.kind) {
      case OxWatchEventKind.text:
        _answer.write(event.text);
      case OxWatchEventKind.thinking:
        _thinking.write(event.text);
      case OxWatchEventKind.toolCall:
        activities.add('调用 · $name');
      case OxWatchEventKind.toolResult:
        activities.add('${event.failed ? '失败' : '完成'} · $name');
      case OxWatchEventKind.permission:
        activities.add('已向源设备请求审批');
      case OxWatchEventKind.permissionResolved:
        activities.add('审批已结束');
      case OxWatchEventKind.done:
        if (event.text.isNotEmpty) {
          _answer.clear();
          _answer.write(event.text);
        }
        _state = OxRemoteWatchState.completed;
      case OxWatchEventKind.error:
        _state = OxRemoteWatchState.sourceFailed;
      case OxWatchEventKind.update:
        return;
    }
    notifyListeners();
  }

  void close() {
    if (_state == OxRemoteWatchState.closed) return;
    _state = OxRemoteWatchState.closed;
    _retry?.cancel();
    _call?.detach();
    notifyListeners();
  }

  @override
  void dispose() {
    close();
    super.dispose();
  }
}
