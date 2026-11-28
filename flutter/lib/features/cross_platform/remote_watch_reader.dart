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

/// 独立的只读投影，退出视图时连同正文和游标一并释放。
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
  bool _closed = false;
  bool finished = false;
  bool completed = false;
  bool canRetry = false;
  String status = '正在连接主机';
  String get answer => _answer.toString();
  bool get hasThinking => _thinking.isNotEmpty;
  String get thinking => _thinking.toString();
  OxHarnessCall? _call;
  Timer? _retry;

  void start() {
    if (_closed || finished || _call != null || _retry != null) return;
    canRetry = false;
    _attempts = 0;
    unawaited(_connect());
  }

  Future<void> _connect() async {
    if (_closed) return;
    final call = OxHarnessCall();
    _call = call;
    status = lastSeen == 0 ? '正在连接主机' : '正在续看';
    notifyListeners();
    try {
      await _read(
        after: lastSeen,
        call: call,
        onConnected: () {
          if (_closed) return;
          status = '正在观看';
          notifyListeners();
        },
        onEvent: _receive,
      );
    } on OxWatchException catch (error) {
      if (!_closed) {
        finished = true;
        status = error.message;
      }
    } on OxHarnessCancelledException {
      return;
    } on Exception catch (error) {
      if (_closed) return;
      if (error is IOException || error is TimeoutException) {
        if (_attempts < 5) {
          status = '连接中断，正在重连';
          final pause = retryDelay * (1 << _attempts++);
          _retry = Timer(pause, () {
            _retry = null;
            unawaited(_connect());
          });
        } else {
          status = '仍未连接到主机';
          canRetry = true;
        }
      } else {
        status = '无法读取此主机的观看流。';
        finished = true;
      }
    } finally {
      if (identical(_call, call)) _call = null;
      if (!_closed) notifyListeners();
    }
  }

  void _receive(OxWatchEvent event) {
    if (_closed) return;
    final replacing =
        event.kind == OxWatchEventKind.done && event.text.isNotEmpty;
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
        if (replacing) {
          _answer.clear();
          _answer.write(event.text);
        }
        finished = true;
        completed = true;
        status = '回复已结束';
      case OxWatchEventKind.error:
        finished = true;
        status = '源端回复失败';
      case OxWatchEventKind.update:
        return;
    }
    notifyListeners();
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _retry?.cancel();
    _call?.detach();
  }

  @override
  void dispose() {
    close();
    super.dispose();
  }
}
