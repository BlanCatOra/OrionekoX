import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../network/ox_app_proxy_runtime.dart';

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

  static Future<OxChromiumSession> start(
    Directory profile, {
    Future<Process> Function(String, List<String>) launch = Process.start,
    Duration handshakeTimeout = const Duration(seconds: 8),
  }) async {
    await profile.create(recursive: true);
    final socketFile = File('${profile.path}/DevToolsActivePort');
    final arguments = [
      '--user-data-dir=${profile.path}',
      '--remote-debugging-port=0',
      '--remote-debugging-address=127.0.0.1',
      '--headless=new',
      '--no-first-run',
      '--no-default-browser-check',
      '--disable-background-networking',
      '--mute-audio',
      '--window-size=1120,760',
      ...OxAppProxyRuntime.instance.chromiumProxyArgs(),
      'about:blank',
    ];
    var failed = false;
    var timedOut = false;
    for (final program in _programs()) {
      // 保留工作区资料，并排除前一个进程留下的端口。
      final previous = await _endpoint(socketFile);
      final startedAt = DateTime.now();
      final Process process;
      try {
        process = await launch(program, arguments);
      } on ProcessException catch (error) {
        if (error.errorCode != 2 &&
            !(Platform.isWindows && error.errorCode == 3)) {
          failed = true;
        }
        continue;
      }

      unawaited(process.stdout.drain<void>());
      unawaited(process.stderr.drain<void>());
      var exited = false;
      unawaited(process.exitCode.then((_) => exited = true));
      final clock = Stopwatch()..start();
      var connected = false;
      try {
        while (!exited && clock.elapsed < handshakeTimeout) {
          final address = await _endpoint(socketFile, startedAt);
          if (!exited && address != null && address != previous) {
            final remaining = handshakeTimeout - clock.elapsed;
            if (remaining <= Duration.zero) break;
            final socket = await _connect(address, remaining);
            if (socket != null) {
              if (exited) {
                unawaited(socket.close());
                break;
              }
              connected = true;
              return OxChromiumSession._(process, socket);
            }
          }
          if (!exited) {
            await Future<void>.delayed(const Duration(milliseconds: 140));
          }
        }
        if (exited) {
          failed = true;
        } else {
          timedOut = true;
        }
      } finally {
        if (!connected && !exited) {
          process.kill();
          try {
            await process.exitCode.timeout(const Duration(seconds: 2));
          } on TimeoutException {
            // 上个进程仍可能写入工作区，避免两个引擎共用资料。
            throw const OxBrowserException('浏览器未能退出，请关闭此工作区的浏览器后重试。');
          }
        }
      }
    }
    if (timedOut) {
      throw const OxBrowserException('浏览器握手超时，请关闭此工作区的旧浏览器后重试。');
    }
    if (failed) {
      throw const OxBrowserException('浏览器启动失败，请检查浏览器安装和工作区权限。');
    }
    throw OxBrowserException(
      Platform.isWindows
          ? '安装 Edge 或 Chrome 后打开浏览器。'
          : '安装 Chromium 或 Chrome 后打开浏览器。',
    );
  }

  static Future<Uri?> _endpoint(File file, [DateTime? startedAt]) async {
    try {
      if (await FileSystemEntity.type(file.path, followLinks: false) !=
          FileSystemEntityType.file) {
        return null;
      }
      final stat = await file.stat();
      if (stat.size <= 0 ||
          stat.size > 256 ||
          (startedAt != null &&
              !stat.modified.isAfter(
                startedAt.subtract(const Duration(seconds: 1)),
              ))) {
        return null;
      }
      final lines = await file.readAsLines();
      final port = lines.length >= 2 ? int.tryParse(lines[0]) : null;
      if (port != null &&
          port > 0 &&
          port < 65536 &&
          RegExp(r'^/devtools/browser/[a-f0-9-]+$').hasMatch(lines[1])) {
        return Uri(scheme: 'ws', host: '127.0.0.1', port: port, path: lines[1]);
      }
    } on IOException {
      // 启动期间端口文件可能尚未写完。
    } on FormatException {
      // 忽略不完整的编码。
    }
    return null;
  }

  static Future<WebSocket?> _connect(Uri address, Duration remaining) async {
    const limit = Duration(seconds: 2);
    final client = HttpClient()..findProxy = (_) => 'DIRECT';
    try {
      return await WebSocket.connect(
        address.toString(),
        customClient: client,
      ).timeout(remaining < limit ? remaining : limit);
    } on IOException {
      return null;
    } on TimeoutException {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  static List<String> _programs() {
    final env = Platform.environment;
    return Platform.isWindows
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
            _pending
                .remove(id)
                ?.reply
                .completeError(const OxBrowserException('浏览器标签连接已断开，请稍后重试。'));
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
