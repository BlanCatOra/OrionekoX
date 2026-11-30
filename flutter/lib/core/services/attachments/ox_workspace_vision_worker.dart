import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'ox_workspace_vision_encoder.dart';

// 持有同一套推理会话，按顺序处理当前图片或查询。
final class OxWorkspaceVisionWorker {
  OxWorkspaceVisionWorker(String directory) {
    _messages.listen(_receive);
    Isolate.spawn(
      _serve,
      (directory, _messages.sendPort),
      debugName: 'workspace-vision',
      onExit: _messages.sendPort,
      onError: _messages.sendPort,
    ).then((isolate) {
      _isolate = isolate;
      if (_closed && _commands == null) isolate.kill();
    }, onError: (Object _) => close(terminated: true));
  }

  final _messages = ReceivePort();
  final _ready = Completer<SendPort?>();
  final _requests = <int, Completer<Float32List>>{};
  SendPort? _commands;
  Isolate? _isolate;
  Timer? _idle;
  int _nextId = 0;
  bool _closed = false;
  bool get closed => _closed;

  Future<Float32List> encode(Object input) async {
    _idle?.cancel();
    final commands = await _ready.future;
    if (_closed || commands == null) throw _unavailable;
    _idle?.cancel();
    final id = _nextId++;
    final pending = _requests[id] = Completer<Float32List>();
    commands.send((
      id,
      input is Float32List
          ? TransferableTypedData.fromList([
              input.buffer.asUint8List(
                input.offsetInBytes,
                input.lengthInBytes,
              ),
            ])
          : input,
    ));
    try {
      return await pending.future;
    } finally {
      if (!_closed && _requests.isEmpty) {
        _idle = Timer(const Duration(seconds: 30), close);
      }
    }
  }

  void _receive(Object? message) {
    switch (message) {
      case final SendPort port:
        _commands = port;
        if (_closed) {
          port.send(null);
        } else {
          _ready.complete(port);
        }
      case (final int id, final TransferableTypedData data):
        _requests.remove(id)?.complete(data.materialize().asFloat32List());
      case (final int id, false):
        _requests.remove(id)?.completeError(_unavailable);
      default:
        close(terminated: true);
    }
  }

  void close({bool terminated = false}) {
    if (_closed && !terminated) return;
    _closed = true;
    _idle?.cancel();
    if (!_ready.isCompleted) _ready.complete(null);
    for (final request in _requests.values) {
      request.completeError(_unavailable);
    }
    _requests.clear();
    if (terminated) {
      _messages.close();
    } else if (_commands case final port?) {
      port.send(null);
    } else {
      _isolate?.kill();
    }
  }

  static const _unavailable = FormatException('图片模型暂不可用，请重新校验。');

  static void _serve((String, SendPort) configuration) {
    final (directory, results) = configuration;
    final commands = ReceivePort();
    OxWorkspaceVisionEncoder? encoder;
    results.send(commands.sendPort);
    commands.listen((message) {
      if (message is! (int, Object)) {
        commands.close();
        encoder?.close();
        return;
      }
      final (id, input) = message;
      try {
        final model = encoder ??= OxWorkspaceVisionEncoder.open(directory);
        final vector = switch (input) {
          final String text => model.embedText(text),
          final TransferableTypedData pixels => model.embedImage(
            pixels.materialize().asFloat32List(),
          ),
          _ => throw _unavailable,
        };
        results.send((
          id,
          TransferableTypedData.fromList([
            vector.buffer.asUint8List(
              vector.offsetInBytes,
              vector.lengthInBytes,
            ),
          ]),
        ));
      } catch (_) {
        results.send((id, false));
      }
    });
  }
}
