import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orionekox/core/services/desktop/ox_chromium_session.dart';

class _Process implements Process {
  final exit = Completer<int>();
  bool stopped = false;
  bool ignoreStop = false;

  @override
  Future<int> get exitCode => exit.future;
  @override
  Stream<List<int>> get stdout => const Stream.empty();
  @override
  Stream<List<int>> get stderr => const Stream.empty();
  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    stopped = true;
    if (!ignoreStop) {
      Timer(const Duration(milliseconds: 25), () => exit.complete(1));
    }
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory profile;
  late File portFile;

  setUp(() async {
    profile = await Directory.systemTemp.createTemp('ox-browser-test-');
    portFile = File('${profile.path}/DevToolsActivePort');
  });
  tearDown(() => profile.delete(recursive: true));

  Matcher error(String text) => throwsA(
    isA<OxBrowserException>().having(
      (e) => e.message,
      'message',
      contains(text),
    ),
  );

  test('提前退出或握手超时后顺序回退，旧端口和资料保持隔离', () async {
    final marker = File('${profile.path}/keep');
    await marker.writeAsString('保留资料');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <String>[];
    final success = _Process();
    final methods = <String>[];
    server.listen((request) async {
      requests.add(request.uri.path);
      final socket = await WebSocketTransformer.upgrade(request);
      socket.listen((raw) {
        final message = jsonDecode(raw as String) as Map;
        methods.add(message['method'] as String);
        socket.add(jsonEncode({'id': message['id'], 'result': {}}));
        success.exit.complete(0);
        unawaited(socket.close());
      });
    });
    await portFile.writeAsString('${server.port}\n/devtools/browser/abcd');
    final early = _Process()..exit.complete(42);
    final stalled = _Process();
    final seen = <String>[];
    final session = await OxChromiumSession.start(
      profile,
      handshakeTimeout: const Duration(milliseconds: 600),
      launch: (program, args) async {
        seen.add(program);
        expect(
          args,
          containsAll([
            '--user-data-dir=${profile.path}',
            '--remote-debugging-address=127.0.0.1',
            '--remote-debugging-port=0',
            '--headless=new',
            '--disable-background-networking',
            'about:blank',
          ]),
        );
        switch (seen.length) {
          case 1:
            return early;
          case 2:
            return stalled;
          default:
            expect(stalled.exit.isCompleted, isTrue);
            await portFile.writeAsString(
              '${server.port}\n/devtools/browser/ef01',
            );
            return success;
        }
      },
    );
    expect(session.connected, isTrue);
    await session.close();
    expect(requests, ['/devtools/browser/ef01']);
    expect(methods, ['Browser.close']);
    expect(seen, ['chromium', 'chromium-browser', 'google-chrome-stable']);
    expect(stalled.stopped, isTrue);
    expect(early.stopped, isFalse);
    expect(success.stopped, isFalse);
    expect(await marker.readAsString(), '保留资料');
  }, skip: !Platform.isLinux);

  test('区分未安装、启动失败和握手超时', () async {
    Future<OxChromiumSession> run(int? errno) {
      var first = true;
      return OxChromiumSession.start(
        profile,
        handshakeTimeout: const Duration(milliseconds: 80),
        launch: (program, args) async {
          if (!first) throw ProcessException(program, args, '', 2);
          first = false;
          if (errno != null) throw ProcessException(program, args, '', errno);
          await portFile.writeAsString('65536\n/devtools/browser/abcd');
          return _Process();
        },
      );
    }

    await expectLater(run(2), error('安装'));
    await expectLater(run(13), error('启动失败'));
    await expectLater(run(null), error('握手超时'));
  });

  test('未确认进程退出时不让另一引擎共用资料', () async {
    final stuck = _Process()..ignoreStop = true;
    var attempts = 0;
    await expectLater(
      OxChromiumSession.start(
        profile,
        handshakeTimeout: Duration.zero,
        launch: (_, _) async {
          attempts++;
          return stuck;
        },
      ),
      error('未能退出'),
    );
    expect(attempts, 1);
    expect(stuck.stopped, isTrue);
    stuck.exit.complete(0);
  });
}
