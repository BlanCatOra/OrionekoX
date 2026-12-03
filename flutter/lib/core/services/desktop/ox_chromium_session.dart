import 'dart:async';
import 'dart:convert';
import 'dart:io';

class OxBrowserException implements Exception {
  const OxBrowserException(this.message);
  final String message;
}

/// 由 Ox 持有的 Chromium 进程及调试连接。
class OxChromiumSession {
  OxChromiumSession._(this._process, this._socket) {
    _socket.listen(
      _receive,
      onDone: _disconnect,
      onError: (_) => _disconnect(),
    );
  }

  final Process _process;
  final WebSocket _socket;
  final _pending =
      <int, ({String? session, Completer<Map<String, dynamic>> reply})>{};
  final _events = StreamController<Map<String, dynamic>>.broadcast();
  int _next = 0;
  bool _disconnected = false;
  Future<void>? _closing;

  Stream<Map<String, dynamic>> get events => _events.stream;
  bool get connected => !_disconnected;

  static Future<OxChromiumSession> start(Directory profile) async {
    await profile.create(recursive: true);
    final socketFile = File('${profile.path}/DevToolsActivePort');
    final startedAt = DateTime.now();
    final process = await _launch([
      '--user-data-dir=${profile.path}',
      '--remote-debugging-port=0',
      '--remote-debugging-address=127.0.0.1',
      '--headless=new',
      '--no-first-run',
      '--no-default-browser-check',
      '--disable-background-networking',
      '--mute-audio',
      '--window-size=1120,760',
      'about:blank',
    ]);
    unawaited(process.stdout.drain<void>());
    unawaited(process.stderr.drain<void>());
    var exited = false;
    unawaited(process.exitCode.then((_) => exited = true));
    final clock = Stopwatch()..start();
    try {
      while (!exited && clock.elapsed < const Duration(seconds: 8)) {
        try {
          final stat = await socketFile.stat();
          if (stat.modified.isAfter(
                startedAt.subtract(const Duration(seconds: 1)),
              ) &&
              stat.size > 0 &&
              stat.size <= 256) {
            final lines = await socketFile.readAsLines();
            final port = lines.length >= 2 ? int.tryParse(lines[0]) : null;
            if (port != null && port > 0 && port < 65536) {
              final path = lines[1];
              if (RegExp(r'^/devtools/browser/[a-f0-9-]+$').hasMatch(path)) {
                final address = Uri(
                  scheme: 'ws',
                  host: '127.0.0.1',
                  port: port,
                  path: path,
                );
                final socket = await WebSocket.connect(address.toString())
                    .timeout(const Duration(seconds: 2));
                if (exited) {
                  await socket.close();
                  break;
                }
                return OxChromiumSession._(process, socket);
              }
            }
          }
        } on IOException {
          // 启动期间端口文件可能尚未写完。
        } on TimeoutException {
          // 引擎就绪前轮询本机监听端口。
        }
        await Future<void>.delayed(const Duration(milliseconds: 140));
      }
    } catch (_) {
      process.kill();
      rethrow;
    }
    process.kill();
    throw const OxBrowserException('浏览器启动失败，请关闭此工作区的旧浏览器后重试。');
  }

  static Future<Process> _launch(List<String> arguments) async {
    final env = Platform.environment;
    final programs = Platform.isWindows
        ? [
            for (final folder in {
              env['ProgramFiles(x86)'],
              env['ProgramFiles'],
              env['LOCALAPPDATA'],
            })
              if (folder != null)
                ...[
                  r'@folder\Microsoft\Edge\Application\msedge.exe',
                  r'@folder\Google\Chrome\Application\chrome.exe',
                ].map((path) => path.replaceFirst(r'@folder', folder)),
          ]
        : [
            'chromium',
            'chromium-browser',
            'google-chrome-stable',
            'google-chrome',
          ];
    for (final program in programs) {
      try {
        return await Process.start(program, arguments);
      } on ProcessException {
        // 检查下一个系统浏览器。
      }
    }
    throw OxBrowserException(
      Platform.isWindows
          ? '安装 Edge 或 Chrome 后打开浏览器。'
          : '安装 Chromium 或 Chrome 后打开浏览器。',
    );
  }

  Future<Map<String, dynamic>> command(
    String method, [
    Map<String, dynamic> params = const {},
    String? sessionId,
  ]) async {
    if (_disconnected) throw const OxBrowserException('浏览器连接已关闭。');
    final id = ++_next;
    final pending = Completer<Map<String, dynamic>>();
    _pending[id] = (session: sessionId, reply: pending);
    try {
      _socket.add(
        jsonEncode({
          'id': id,
          'method': method,
          'params': params,
          'sessionId': ?sessionId,
        }),
      );
      return await pending.future.timeout(
        const Duration(seconds: 12),
        onTimeout: () => throw const OxBrowserException('浏览器响应超时，请重试。'),
      );
    } finally {
      _pending.remove(id);
    }
  }

  void _receive(dynamic event) {
    if (event is! String) return;
    try {
      final message = jsonDecode(event);
      if (message is! Map<String, dynamic>) return;
      final id = message['id'];
      if (id is! int) {
        if (!_events.isClosed) _events.add(message);
        if (message['params'] case {'sessionId': final String session}
            when message['method'] == 'Target.detachedFromTarget') {
          final detached = [
            for (final entry in _pending.entries)
              if (entry.value.session == session) entry.key,
          ];
          for (final id in detached) {
            _pending.remove(id)?.reply.completeError(
              const OxBrowserException('浏览器标签连接已断开，请稍后重试。'),
            );
          }
        }
        return;
      }
      final response = _pending.remove(id)?.reply;
      if (response == null) return;
      if (message['error'] != null) {
        response.completeError(const OxBrowserException('页面状态已改变，请刷新后再操作。'));
      } else {
        response.complete(
          message['result'] is Map<String, dynamic>
              ? message['result'] as Map<String, dynamic>
              : {},
        );
      }
    } on FormatException {
      _disconnect();
    }
  }

  void _disconnect() {
    if (_disconnected) return;
    _disconnected = true;
    for (final item in _pending.values) {
      item.reply.completeError(const OxBrowserException('浏览器连接已关闭。'));
    }
    _pending.clear();
    unawaited(_events.close());
  }

  Future<void> close() => _closing ??= _close();

  Future<void> _close() async {
    if (!_disconnected) {
      try {
        await command('Browser.close').timeout(const Duration(seconds: 2));
      } on Exception {
        // 引擎退出时会关闭调试通道。
      }
    }
    _disconnect();
    unawaited(_socket.close());
    try {
      await _process.exitCode.timeout(const Duration(seconds: 2));
    } on TimeoutException {
      _process.kill();
    }
  }
}
